-- Client-side unified NPC & Portrait Performance Pipeline.
-- Coordinates semantic voice playback (Core VoicePlayback), portrait gestures,
-- optional live-body sinks (ProjectHoomans / DTLive), and TTS arbitration
-- (PsychopatzVoiceGateway / PBrainZ) in one place.
-- Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
require "PsychopatzCore/Conversation/PsychopatzConversationChannel"
require "PsychopatzCore/Actors/PsychopatzFeeling"
require "PsychopatzCore/Voice/PsychopatzVoiceProfile"
require "PsychopatzCore/Voice/PsychopatzVoiceCatalog"
require "PsychopatzCore/Voice/PsychopatzVoicePlayback"
require "PsychopatzCore/Performance/PsychopatzPerformanceAnimations"
require "PsychopatzCore/Definitions/Animations/CoreGestures"
require "PsychopatzCore/Definitions/Animations/CoreEmotions"
require "PsychopatzCore/Performance/PsychopatzPerformanceCues"
local Facial = require "PsychopatzCore/Performance/PsychopatzPerformanceFacial"
local FacialCatalog = require "PsychopatzCore/Performance/PsychopatzFacialCatalog"
local Context = require "PsychopatzCore/Performance/PsychopatzPerformancePipeline_Context"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Performance = rawget(PsychopatzCore, "Performance") or {}

local Channel = PsychopatzCore.Conversation and PsychopatzCore.Conversation.Channel
local Performance = PsychopatzCore.Performance
local Animations = Performance.Animations
local Voice = PsychopatzCore.Voice
local Profile = Voice.Profile
local Catalog = Voice.Catalog
local Playback = Voice.Playback
local Cues = Performance.Cues
local Pipeline = Performance.Pipeline or {}
Performance.Pipeline = Pipeline

Pipeline.VERSION = 1
Pipeline.BuildMessageMeta = Context.BuildMessageMeta

local trim = Context.trim
local extractActorContext = Context.extractActorContext
local resolveCueFromMessage = Context.resolveCueFromMessage

local BODY_SINKS = {}
local BODY_SINK_ORDER = {}
local LAST_CUE_BY_ACTOR = {}
local LAST_CUE_ACTOR_COUNT = 0
local MAX_TRACKED_COOLDOWN_ACTORS = 256
local LOUD_DOWNGRADE_EVENTS = {
    ["social.greet"] = true,
    ["social.farewell"] = true,
    ["social.shout"] = true,
    ["social.shout_hey"] = true,
}
local NON_CALM_FEELINGS = {
    angry = true,
    disgust = true,
    afraid = true,
    annoyed = true,
    sad = true,
    guilty = true,
    suspicious = true,
    happy = true,
    grateful = true,
    flirty = true,
    proud = true,
}
local PLAYER_SPEECH_ACT_EMOTIONS = {
    INSULT = "emotion.angry",
    ANTAGONIZE = "emotion.angry",
    THREATEN = "emotion.angry",
    FLIRT = "emotion.flirty",
    APOLOGIZE = "emotion.guilty",
    COMFORT = "emotion.happy",
    THANK = "emotion.grateful",
    GREET = "emotion.happy",
    FAREWELL = "emotion.calm",
    DEPART = "emotion.calm",
    PRAISE = "emotion.proud",
}
local METRICS = {
    suppressedByTTS = 0,
    suppressedByCooldown = 0,
    stealthDowngraded = 0,
}

local function nowMs(explicit)
    if explicit ~= nil then return tonumber(explicit) or 0 end
    if getTimeInMillis then return tonumber(getTimeInMillis()) or 0 end
    if getTimestampMs then return tonumber(getTimestampMs()) or 0 end
    return 0
end

local function compareBodySinks(a, b)
    local pa = BODY_SINKS[a] and BODY_SINKS[a].priority or 0
    local pb = BODY_SINKS[b] and BODY_SINKS[b].priority or 0
    if pa ~= pb then return pa > pb end
    return a < b
end

-- Register a mod-specific live-body adapter (e.g., ProjectHoomans).
-- handler = {
--   priority = 50,
--   resolveBody = function(actorID, ctx) return IsoGameCharacter or nil end,
--   performBody = function(actorID, body, cue, ctx) return handledAnimBool end,
--   performChoreography = function(actorID, body, cue, ctx) return handledChoreoBool end,
-- }
function Pipeline.RegisterBodySink(sinkID, handler)
    sinkID = trim(sinkID)
    if sinkID == "" or type(handler) ~= "table" then return false, "invalid_sink" end
    handler.id = sinkID
    handler.priority = tonumber(handler.priority) or 50
    BODY_SINKS[sinkID] = handler
    local found = false
    for i = 1, #BODY_SINK_ORDER do
        if BODY_SINK_ORDER[i] == sinkID then found = true; break end
    end
    if not found then BODY_SINK_ORDER[#BODY_SINK_ORDER + 1] = sinkID end
    PC_Util.sort(BODY_SINK_ORDER, compareBodySinks)
    return true, sinkID
end

function Pipeline.UnregisterBodySink(sinkID)
    sinkID = trim(sinkID)
    if not BODY_SINKS[sinkID] then return false end
    BODY_SINKS[sinkID] = nil
    for i = #BODY_SINK_ORDER, 1, -1 do
        if BODY_SINK_ORDER[i] == sinkID then table.remove(BODY_SINK_ORDER, i) end
    end
    return true
end

local function resolveLiveBody(actorID, ctx)
    if type(ctx) == "table" and ctx.body then
        for i = 1, #BODY_SINK_ORDER do
            local sink = BODY_SINKS[BODY_SINK_ORDER[i]]
            if sink and (type(sink.performBody) == "function" or type(sink.performChoreography) == "function") then
                return ctx.body, sink
            end
        end
        return ctx.body, nil
    end
    if actorID == "" then return nil, nil end
    for i = 1, #BODY_SINK_ORDER do
        local sink = BODY_SINKS[BODY_SINK_ORDER[i]]
        if sink and type(sink.resolveBody) == "function" then
            local ok, body = pcall(sink.resolveBody, actorID, ctx)
            if ok and body ~= nil then return body, sink end
        end
    end
    return nil, nil
end

local function findRemoteBodySink()
    for i = 1, #BODY_SINK_ORDER do
        local sink = BODY_SINKS[BODY_SINK_ORDER[i]]
        if sink and sink.supportsRemoteCommand == true and type(sink.performBody) == "function" then
            return sink
        end
    end
    return nil
end

local function hasPhysicalContact(ctx)
    if type(ctx) ~= "table" then return false end
    if Channel and type(Channel.HasCapability) == "function" then
        local ch = ctx.channel or Channel.Resolve(ctx.channelMedium or "in_person")
        return Channel.HasCapability(ch, "physicalContact") == true
    end
    local medium = string.lower(tostring(ctx.channelMedium or "in_person"))
    return medium ~= "radio" and medium ~= "walkie"
end

local function dispatchChoreography(actorID, body, cue, ctx, preferredSink)
    if not cue or not cue.choreographyEvent or cue.choreographyEvent == "" then
        return false
    end
    if not hasPhysicalContact(ctx) then
        return false
    end
    if preferredSink and type(preferredSink.performChoreography) == "function" then
        local ok, handled = pcall(preferredSink.performChoreography, actorID, body, cue, ctx)
        if ok and handled == true then return true end
    end
    for i = 1, #BODY_SINK_ORDER do
        local sink = BODY_SINKS[BODY_SINK_ORDER[i]]
        if sink and sink ~= preferredSink and type(sink.performChoreography) == "function" then
            local ok, handled = pcall(sink.performChoreography, actorID, body, cue, ctx)
            if ok and handled == true then return true end
        end
    end
    return false
end

local function ttsWillHandle(message)
    if type(message) ~= "table" then return false end
    local gw = PsychopatzCore and PsychopatzCore.VoiceGateway or nil
    if gw and type(gw.WillHandle) == "function" then
        local ok, handled = pcall(gw.WillHandle, message)
        return ok and handled == true
    end
    return false
end

local function checkCooldown(actorID, eventID, policy, now)
    if actorID == "" or not policy then return true end
    local cdMs = math.max(0, math.floor((tonumber(policy.cooldown) or 0) * 1000))
    if cdMs <= 0 then return true end
    local actorMap = LAST_CUE_BY_ACTOR[actorID]
    local last = actorMap and actorMap[eventID] or nil
    if last and (now - last) < cdMs then return false end
    return true
end

local function markCooldown(actorID, eventID, now)
    if actorID == "" or not eventID then return end
    if not LAST_CUE_BY_ACTOR[actorID] then
        if LAST_CUE_ACTOR_COUNT >= MAX_TRACKED_COOLDOWN_ACTORS then
            LAST_CUE_BY_ACTOR = {}
            LAST_CUE_ACTOR_COUNT = 0
        end
        LAST_CUE_BY_ACTOR[actorID] = {}
        LAST_CUE_ACTOR_COUNT = LAST_CUE_ACTOR_COUNT + 1
    end
    LAST_CUE_BY_ACTOR[actorID][eventID] = now
end

local function animatePortraitPart(part, text, portraitAnim, durationMs, speechOpts)
    local portrait = part and part.portrait or nil
    if not portrait then return false end
    local played = false
    if portrait.pulseSpeech then
        pcall(portrait.pulseSpeech, portrait, text, portraitAnim, speechOpts)
        played = true
    end
    if portraitAnim and portrait.playAnimation then
        pcall(portrait.playAnimation, portrait, portraitAnim, durationMs)
        played = true
    end
    return played
end

local function handlePlayerConversationMessage(message, opts)
    local ctx = extractActorContext(message, opts)
    if not hasPhysicalContact(ctx) then
        return { actorID = ctx.actorID, playedVoice = false, playedAnim = false, reason = "player_remote_channel" }
    end
    local perf = type(message.performance) == "table" and message.performance or {}
    local prov = type(message.provenance) == "table" and message.provenance or {}
    local animID = perf.playerAnim or perf.anim or perf.bodyAnim
    if (not animID or animID == "") and type(perf.feeling) == "string" and trim(perf.feeling) ~= "" then
        animID = "emotion." .. string.lower(trim(perf.feeling))
    end
    if not animID or animID == "" then
        local act = string.upper(tostring(perf.speechAct or perf.act or prov.speechAct or prov.act or prov.intent or ""))
        if act ~= "" then
            animID = PLAYER_SPEECH_ACT_EMOTIONS[act]
        end
    end
    local playerObj = opts.player
    if not playerObj and type(getSpecificPlayer) == "function" then
        playerObj = getSpecificPlayer(0)
    end
    if not playerObj and type(getPlayer) == "function" then
        local okP, p = pcall(getPlayer)
        if okP then playerObj = p end
    end
    if playerObj and Facial then
        local pFeeling = perf.feeling or ctx.feeling
        if (not pFeeling or pFeeling == "") and type(animID) == "string" then
            pFeeling = string.match(string.lower(animID), "^emotion%.([^%.]+)")
        end
        local pIntensity = perf.feelingIntensity or ctx.feelingIntensity or "moderate"
        if pFeeling and pFeeling ~= "" then
            Facial.SetBodyFeeling(playerObj, pFeeling, pIntensity)
        end
        local spoken = tostring(message.text or "")
        if spoken ~= "" then
            Facial.StartBodySpeech(playerObj, spoken, {
                feeling = pFeeling,
                intensity = pIntensity,
                now = nowMs(opts.now),
            })
        end
        local pReflex = FacialCatalog.ResolveReflexForAnimation(animID)
        if pReflex then
            Facial.TriggerBodyReflex(playerObj, pReflex, { now = nowMs(opts.now) })
        end
    end
    if not animID or animID == "" then
        return { actorID = ctx.actorID, playedVoice = false, playedAnim = false, reason = "player_no_anim" }
    end
    local PlayerAnim = PsychopatzCore and PsychopatzCore.Animation and PsychopatzCore.Animation.Player or nil
    if not PlayerAnim then
        local okP, modP = pcall(require, "PsychopatzCore/Animation/PsychopatzPlayerAnimationController")
        if okP and type(modP) == "table" then PlayerAnim = modP end
    end
    if not PlayerAnim or type(PlayerAnim.PlayAnimVars) ~= "function" then
        return { actorID = ctx.actorID, playedVoice = false, playedAnim = false, reason = "player_anim_controller_unavailable" }
    end
    local okPlay, resolvedOrReason = PlayerAnim.PlayAnimVars(animID, {
        player = opts.player,
        actorID = ctx.actorID,
        intensity = perf.feelingIntensity or ctx.feelingIntensity,
        durationMs = perf.durationMs,
        now = opts.now,
    })
    return {
        actorID = ctx.actorID,
        playedVoice = false,
        playedAnim = okPlay == true,
        playerAnim = okPlay == true and resolvedOrReason or nil,
        reason = okPlay == true and "player_solo_anim" or tostring(resolvedOrReason or "player_anim_failed"),
    }
end

-- Unified entry point for any conversation message (PH, DTAbstract, DTLive, Core).
function Pipeline.HandleConversationMessage(message, opts)
    if type(message) ~= "table" then return { playedVoice = false, playedAnim = false } end
    opts = type(opts) == "table" and opts or {}
    local speakerKind = string.lower(tostring(message.speakerKind or message.speaker or "npc"))
    if speakerKind == "player" then
        return handlePlayerConversationMessage(message, opts)
    end
    if speakerKind ~= "npc" then
        return { playedVoice = false, playedAnim = false, reason = "non_npc_speaker" }
    end

    local ctx = extractActorContext(message, opts)
    local cue = resolveCueFromMessage(message, opts, ctx, Cues)
    local result = {
        actorID = ctx.actorID,
        cue = cue,
        playedVoice = false,
        playedAnim = false,
        playedChoreography = false,
        voiceSink = nil,
        suppressedByTTS = false,
    }

    local view = ctx.view
    local text = tostring(message.text or "")
    local portraitAnim = (cue and cue.portraitAnim) or message.portraitAnimation
    local durationMs = cue and cue.durationMs

    -- Smart feeling precedence:
    -- 1. If cue has deferToFeeling == true AND actor has a non-"calm" canonical feeling,
    --    let Animations.PickVariant("emotion." .. ctx.feeling) supply portrait & body anims
    --    while keeping the cue's voiceEvent unless the emotion variant overrides/fills it.
    -- 2. Otherwise, if no portraitAnim was resolved at all, fall back to feeling pool.
    local shouldPickFeeling = false
    if ctx.feeling and ctx.feeling ~= "" and Animations and type(Animations.PickVariant) == "function" then
        if cue and cue.deferToFeeling == true and NON_CALM_FEELINGS[ctx.feeling] == true then
            shouldPickFeeling = true
        elseif not portraitAnim or portraitAnim == "" then
            shouldPickFeeling = true
        end
    end

    if shouldPickFeeling then
        local picked = Animations.PickVariant("emotion." .. ctx.feeling, {
            actorID = ctx.actorID,
            intensity = ctx.feelingIntensity,
            requirePortrait = not ctx.overheadOnly,
            requireLive = ctx.overheadOnly == true,
        })
        if picked then
            portraitAnim = picked.id
            durationMs = picked.durationMs or durationMs
            cue = cue or {}
            cue.portraitAnim = picked.id
            cue.bodyAnim = picked.id
            cue.anim = picked.id
            cue.durationMs = durationMs or 2200
            cue.animDurationMs = cue.durationMs
            if (not cue.voiceEvent or cue.voiceEvent == "") and picked.voiceEvent then
                cue.voiceEvent = picked.voiceEvent
                cue.voice = picked.voiceEvent
            end
            result.cue = cue
            result.pickedVariant = picked.id
        end
    end

    local perf = type(message.performance) == "table" and message.performance or nil
    local explicitFacial = perf and type(perf.facial) == "table" and perf.facial or nil
    local explicitReflex = (perf and type(perf.reflex) == "string" and perf.reflex ~= "" and perf.reflex)
        or (explicitFacial and type(explicitFacial.reflex) == "string" and explicitFacial.reflex ~= "" and explicitFacial.reflex)
        or nil
    local explicitActivity = explicitFacial and type(explicitFacial.activity) == "string" and explicitFacial.activity ~= "" and explicitFacial.activity or nil
    local faceFeeling = (explicitFacial and explicitFacial.feeling) or ctx.feeling
    local faceIntensity = (explicitFacial and explicitFacial.intensity) or ctx.feelingIntensity

    -- 1. Portrait / SquadStage animation (skipped for overheadOnly world banter).
    local boundPortraitPanel = nil
    local historyPart = (view and view.historyPart) or nil
    local revealManaged = (historyPart ~= nil and historyPart._activeReveal ~= nil and not historyPart._activeReveal.complete)
    local speechOpts = revealManaged and { skipFacialSpeech = true } or {
        feeling = faceFeeling,
        feelingFamily = ctx.feelingFamily,
        intensity = faceIntensity,
        now = nowMs(opts.now),
    }
    if not ctx.overheadOnly then
        local overridePortraitPart = (view and view.host and view.host.activePortraitPart)
            or (view and view.activePortraitPart)
            or nil
        local activePortraitPart = (overridePortraitPart and overridePortraitPart.portrait) and overridePortraitPart
            or (view and view.portraitPart and view.portraitPart.portrait) and view.portraitPart
            or nil
        if activePortraitPart and activePortraitPart.portrait and (ctx.feelingFamily or faceFeeling)
            and type(activePortraitPart.portrait.setRestingMood) == "function"
        then
            pcall(
                activePortraitPart.portrait.setRestingMood,
                activePortraitPart.portrait,
                ctx.feelingFamily,
                faceFeeling,
                faceIntensity
            )
        end
        if overridePortraitPart and overridePortraitPart.portrait then
            boundPortraitPanel = overridePortraitPart.portrait
            if animatePortraitPart(overridePortraitPart, text, portraitAnim, durationMs, speechOpts) then
                result.playedAnim = true
            end
        elseif view and view.squadStage and type(view.squadStage.pulseSpeech) == "function" then
            if type(view.squadStage.slots) == "table" then
                for si = 1, #view.squadStage.slots do
                    local s = view.squadStage.slots[si]
                    if s and s.panel and tostring(s.actorID or "") == tostring(ctx.actorID or "") then
                        boundPortraitPanel = s.panel
                        break
                    end
                end
            end
            pcall(view.squadStage.pulseSpeech, view.squadStage, ctx.actorID, text, portraitAnim)
            result.playedAnim = true
        elseif view and view.portraitPart and view.portraitPart.portrait then
            boundPortraitPanel = view.portraitPart.portrait
            if animatePortraitPart(view.portraitPart, text, portraitAnim, durationMs, speechOpts) then
                result.playedAnim = true
            end
        end
        if boundPortraitPanel then
            if explicitReflex and type(boundPortraitPanel.triggerFacialReflex) == "function" then
                pcall(boundPortraitPanel.triggerFacialReflex, boundPortraitPanel, explicitReflex, { now = nowMs(opts.now) })
            end
            if explicitActivity and type(boundPortraitPanel.setFacialActivity) == "function" then
                pcall(boundPortraitPanel.setFacialActivity, boundPortraitPanel, explicitActivity, { now = nowMs(opts.now) })
            end
        end
    end

    -- 2. Live 3D body / paired choreography sink (PH / DTLive) when actor is materialized in world,
    --    or Dedicated MP client-only remote command sink when physicalContact is granted.
    local body, sink = resolveLiveBody(ctx.actorID, ctx)
    if revealManaged and historyPart and type(historyPart.bindActiveRevealTargets) == "function" then
        pcall(historyPart.bindActiveRevealTargets, historyPart, boundPortraitPanel, hasPhysicalContact(ctx) and body or nil)
    end
    if body and Facial then
        if faceFeeling or ctx.feelingFamily then
            Facial.SetBodyFeeling(body, faceFeeling or ctx.feelingFamily, faceIntensity)
        end
        if text ~= "" and hasPhysicalContact(ctx) and not revealManaged then
            Facial.StartBodySpeech(body, text, {
                feeling = faceFeeling,
                feelingFamily = ctx.feelingFamily,
                intensity = faceIntensity,
                now = nowMs(opts.now),
            })
        end
        local animReflex = explicitReflex or FacialCatalog.ResolveReflexForAnimation(portraitAnim or (cue and cue.bodyAnim))
        if animReflex then
            Facial.TriggerBodyReflex(body, animReflex, { now = nowMs(opts.now) })
        end
        if explicitActivity then
            Facial.SetBodyActivity(body, explicitActivity, { now = nowMs(opts.now) })
        end
    end
    local handledChoreo = dispatchChoreography(ctx.actorID, body, cue, ctx, sink)
    if handledChoreo then
        result.playedChoreography = true
        result.playedAnim = true
    elseif cue and hasPhysicalContact(ctx) then
        local targetSink = (body and sink and type(sink.performBody) == "function") and sink or findRemoteBodySink()
        if targetSink and type(targetSink.performBody) == "function" then
            local okAnim, animRan = pcall(targetSink.performBody, ctx.actorID, body, cue, ctx)
            if okAnim and animRan ~= false then result.playedAnim = true end
        end
    end

    -- 3. Voice playback with stealth auto-downgrade and automatic TTS arbitration.
    local voiceEvent = (cue and cue.voiceEvent)
        or (opts.defaultVoiceEvent)
        or "social.whisper"
    if (ctx.sneaking or ctx.nearbyZombieDanger) and LOUD_DOWNGRADE_EVENTS[voiceEvent] then
        voiceEvent = "social.whisper"
        METRICS.stealthDowngraded = METRICS.stealthDowngraded + 1
    end
    if ttsWillHandle(message) then
        METRICS.suppressedByTTS = METRICS.suppressedByTTS + 1
        result.suppressedByTTS = true
        return result
    end

    local policy = Catalog.Get(voiceEvent)
    local now = nowMs(opts.now)
    if not checkCooldown(ctx.actorID, voiceEvent, policy, now) then
        METRICS.suppressedByCooldown = METRICS.suppressedByCooldown + 1
        result.reason = "cooldown"
        return result
    end

    local playOpts = {
        actor = ctx,
        snapshot = ctx,
        actorID = ctx.actorID,
        surfaceID = ctx.surfaceID,
        conversationID = message.conversationID,
        channelMedium = ctx.channelMedium,
        signalQuality = ctx.signalQuality,
        isRadio = ctx.channelMedium == "radio" or ctx.channelMedium == "walkie",
        muffled = ctx.muffled,
        register = ctx.voiceRegister,
        voiceProfile = ctx.voiceProfile,
        companionSound = cue and cue.companionSound,
        durationMs = cue and cue.durationMs,
        now = now,
    }

    local handle = 0
    if body and not playOpts.isRadio then
        local mode = (policy and policy.mode) or Playback.MODE_LOCAL
        handle = Playback.Play(body, voiceEvent, mode, playOpts)
        if handle and handle ~= 0 then
            result.playedVoice = true
            result.voiceSink = "body"
        end
    else
        handle = Playback.PlayPortrait(ctx, voiceEvent, playOpts)
        if handle and handle ~= 0 then
            result.playedVoice = true
            result.voiceSink = "portrait"
        end
    end

    if result.playedVoice then
        markCooldown(ctx.actorID, voiceEvent, now)
    end
    return result
end

-- Direct non-conversation semantic performance API (e.g., trade button, bandage, death, emotes).
function Pipeline.Perform(actorCtx, cueOrEvent, opts)
    opts = type(opts) == "table" and opts or {}
    actorCtx = type(actorCtx) == "table" and actorCtx or {}
    local cue = type(cueOrEvent) == "table"
        and Cues.ResolveCue(cueOrEvent)
        or { voiceEvent = tostring(cueOrEvent or "") }
    if not cue then return false, "no_cue" end

    local actorID = trim(actorCtx.actorID or actorCtx.id or opts.actorID)
    local body, sink = resolveLiveBody(actorID, { body = opts.body or actorCtx.body })
    local played = false

    if cue.voiceEvent and cue.voiceEvent ~= "" then
        local policy = Catalog.Get(cue.voiceEvent)
        local now = nowMs(opts.now)
        if opts.ignoreCooldown == true or checkCooldown(actorID, cue.voiceEvent, policy, now) then
            local playOpts = {
                actor = actorCtx,
                snapshot = actorCtx,
                actorID = actorID,
                surfaceID = opts.surfaceID,
                channelMedium = opts.channelMedium or actorCtx.channelMedium,
                isRadio = opts.isRadio == true or opts.channelMedium == "radio",
                muffled = opts.muffled == true,
                register = opts.voiceRegister or actorCtx.voiceRegister,
                voiceProfile = opts.voiceProfile or actorCtx.voiceProfile,
                now = now,
            }
            local handle = 0
            if body and not playOpts.isRadio then
                handle = Playback.Play(body, cue.voiceEvent, (policy and policy.mode) or Playback.MODE_LOCAL, playOpts)
            elseif opts.worldPos or (actorCtx.x ~= nil and actorCtx.y ~= nil and (policy and policy.mode == Playback.MODE_WORLD)) then
                handle = Playback.PlayWorldAt(opts.worldPos or actorCtx, cue.voiceEvent, playOpts)
            else
                handle = Playback.PlayPortrait(actorCtx, cue.voiceEvent, playOpts)
            end
            if handle and handle ~= 0 then
                markCooldown(actorID, cue.voiceEvent, now)
                played = true
            end
        end
    end

    local perfCtx = {
        actorID = actorID,
        channelMedium = opts.channelMedium or actorCtx.channelMedium or (opts.isRadio == true and "radio" or "in_person"),
        channel = opts.channel or actorCtx.channel,
        body = body,
        view = opts.view,
    }
    if dispatchChoreography(actorID, body, cue, perfCtx, sink) then
        played = true
    elseif body and sink and type(sink.performBody) == "function" and cue.bodyAnim and hasPhysicalContact(perfCtx) then
        local okAnim, animRan = pcall(sink.performBody, actorID, body, cue, opts)
        if okAnim and animRan ~= false then played = true end
    end
    return played, cue
end

-- Actor-agnostic local player performance helper (emotes + parameterized voice).
function Pipeline.PerformForPlayer(player, specOrCue, opts)
    if not player or type(specOrCue) ~= "table" then return false, "invalid_args" end
    if player.isDead and pcall(player.isDead, player) and player:isDead() == true then
        return false, "player_dead"
    end
    local cue = Cues.ResolveCue(specOrCue)
    if not cue then return false, "no_cue" end
    local played = false
    if cue.voiceEvent then
        local profile = Profile.GetForPlayer(nil, player)
        local soundName = Catalog.ResolveSoundName(cue.voiceEvent, profile, opts)
        if soundName and player.playSound then
            pcall(player.playSound, player, soundName)
            played = true
        end
    end
    if cue.playerEmote and cue.playerEmote ~= "" and player.playEmote then
        local attacking = player.isAttacking and pcall(player.isAttacking, player) and player:isAttacking() == true
        if not attacking or cue.allowInCombat == true then
            pcall(player.playEmote, player, cue.playerEmote)
            played = true
        end
    end
    return played, cue.playerEmote or cue.voiceEvent or "none"
end

function Pipeline.StopSurface(surfaceID)
    local stopped = Playback.StopSurface(surfaceID)
    local gw = PsychopatzCore and PsychopatzCore.VoiceGateway or nil
    if gw and type(gw.Cancel) == "function" and trim(surfaceID) ~= "" then
        pcall(gw.Cancel, surfaceID)
    end
    return stopped
end

function Pipeline.GetMetrics()
    local pb = Playback.GetMetrics and Playback.GetMetrics() or {}
    return {
        suppressedByTTS = METRICS.suppressedByTTS,
        suppressedByCooldown = METRICS.suppressedByCooldown,
        stealthDowngraded = METRICS.stealthDowngraded,
        cooldownActors = LAST_CUE_ACTOR_COUNT,
        playback = pb,
    }
end

function Pipeline.Reset()
    LAST_CUE_BY_ACTOR = {}
    LAST_CUE_ACTOR_COUNT = 0
    METRICS.suppressedByTTS = 0
    METRICS.suppressedByCooldown = 0
    METRICS.stealthDowngraded = 0
    Playback.Reset()
end

if Events and Events.OnResetLua then
    Events.OnResetLua.Add(Pipeline.Reset)
end

return Pipeline
