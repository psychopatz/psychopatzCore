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

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Performance = PsychopatzCore.Performance or {}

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

local function trim(value)
    local s = tostring(value or "")
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    return s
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

local function extractEventID(message)
    if type(message) ~= "table" then return "" end
    local value = message.messageID
    if value == nil or tostring(value) == "" then
        local convID = tostring(message.conversationID or "")
        if convID ~= "" or message.sequence ~= nil then
            value = convID .. ":" .. tostring(message.sequence or 0)
        end
    end
    return tostring(value or "")
end

local function extractConversationToken(message, viewCtx)
    local src = type(message and message.source) == "table" and message.source or nil
    local token = src and (src.conversationToken or src.conversation_token) or nil
    if token == nil or tostring(token) == "" then
        local state = type(viewCtx) == "table" and viewCtx.conversationLifecycleState or nil
        token = state and state.token or nil
    end
    if token == nil or tostring(token) == "" then return nil end
    return tostring(token)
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

local function unwrapFeelingFields(rawFeeling, rawIntensity, rawFamily)
    local feeling = nil
    local intensity = nil
    local family = nil
    if type(rawFeeling) == "table" then
        local f = rawFeeling.current or rawFeeling.primary or rawFeeling.feeling
        if type(f) == "string" and trim(f) ~= "" then
            feeling = string.lower(trim(f))
        end
        local inten = rawFeeling.intensity or rawFeeling.feelingIntensity
        if type(inten) == "string" and trim(inten) ~= "" then
            intensity = string.lower(trim(inten))
        end
        local fam = rawFeeling.family or rawFeeling.feelingFamily
        if type(fam) == "string" and trim(fam) ~= "" then
            family = string.lower(trim(fam))
        end
    elseif type(rawFeeling) == "string" and trim(rawFeeling) ~= "" then
        feeling = string.lower(trim(rawFeeling))
    end
    if not intensity and type(rawIntensity) == "string" and trim(rawIntensity) ~= "" then
        intensity = string.lower(trim(rawIntensity))
    end
    if not family and type(rawFamily) == "string" and trim(rawFamily) ~= "" then
        family = string.lower(trim(rawFamily))
    end
    return feeling, intensity, family
end

local function normalizePerformanceField(rawPerf)
    if type(rawPerf) == "string" then
        local s = trim(rawPerf)
        return s ~= "" and { anim = s } or nil
    end
    if type(rawPerf) == "table" then
        local copy = {}
        local any = false
        for k, v in pairs(rawPerf) do
            if v ~= nil then
                copy[k] = v
                any = true
            end
        end
        return any and copy or nil
    end
    return nil
end

-- Canonical lossless metadata builder for all ConvoEngine / UI / Adopter message queues.
function Pipeline.BuildMessageMeta(res, ctx, extra)
    res = type(res) == "table" and res or {}
    ctx = type(ctx) == "table" and ctx or {}
    extra = type(extra) == "table" and extra or {}

    local perf = normalizePerformanceField(extra.performance or res.performance)
    local portraitAnim = extra.portraitAnimation or res.portraitAnimation
        or (perf and (perf.portraitAnim or perf.anim)) or nil

    local f1, i1, fam1 = unwrapFeelingFields(
        extra.feeling or res.feeling or (perf and perf.feeling),
        extra.feelingIntensity or res.feelingIntensity or (perf and perf.feelingIntensity),
        extra.feelingFamily or res.feelingFamily or (perf and perf.feelingFamily)
    )
    local actorConvoCtx = type(ctx.actorConversationContext) == "table" and ctx.actorConversationContext or nil
    local f2, i2, fam2 = unwrapFeelingFields(
        (actorConvoCtx and actorConvoCtx.feeling) or ctx.feeling,
        (actorConvoCtx and actorConvoCtx.feelingIntensity) or ctx.feelingIntensity,
        (actorConvoCtx and actorConvoCtx.feelingFamily) or ctx.feelingFamily
    )
    local feeling = f1 or f2
    local feelingIntensity = i1 or i2
    local feelingFamily = fam1 or fam2
    if not feelingFamily and feeling then
        local Feeling = PsychopatzCore and PsychopatzCore.Feeling or nil
        if Feeling and type(Feeling.FamilyOf) == "function" then
            feelingFamily = Feeling.FamilyOf(feeling)
        end
    end

    local resProv = type(res.provenance) == "table" and res.provenance or {}
    local extraProv = type(extra.provenance) == "table" and extra.provenance or {}
    local branch = extraProv.branch or extra.branch or resProv.branch or res.branch or nil
    local act = extraProv.act or extraProv.speechAct or extra.act or extra.speechAct
        or resProv.act or resProv.speechAct or res.act or res.speechAct or res.intent or nil
    local poolID = extraProv.poolID or extra.poolID or resProv.poolID or res.poolID or nil
    local role = extraProv.role or extra.role or resProv.role or res.role or nil
    local storyID = extraProv.storyID or extra.storyID or resProv.storyID or res.storyID or nil

    local prov = {}
    for k, v in pairs(resProv) do prov[k] = v end
    for k, v in pairs(extraProv) do prov[k] = v end
    if branch ~= nil then prov.branch = branch end
    if act ~= nil then prov.act = act; prov.speechAct = act end
    if poolID ~= nil then prov.poolID = poolID end
    if role ~= nil then prov.role = role end
    if storyID ~= nil then prov.storyID = storyID end
    if feeling ~= nil and prov.feeling == nil then prov.feeling = feeling end
    if feelingIntensity ~= nil and prov.feelingIntensity == nil then prov.feelingIntensity = feelingIntensity end
    if feelingFamily ~= nil and prov.feelingFamily == nil then prov.feelingFamily = feelingFamily end

    local meta = {}
    for k, v in pairs(extra) do
        meta[k] = v
    end
    meta.performance = perf
    meta.portraitAnimation = portraitAnim
    meta.feeling = feeling
    meta.feelingIntensity = feelingIntensity
    meta.feelingFamily = feelingFamily
    meta.provenance = prov
    return meta
end

local function extractActorContext(message, opts)
    opts = type(opts) == "table" and opts or {}
    local perf = type(message and message.performance) == "table" and message.performance or {}
    local prov = type(message and message.provenance) == "table" and message.provenance or {}
    local src = type(message and message.source) == "table" and message.source or {}
    local view = opts.view
    local spec = view and view.spec or nil
    local viewCtx = spec and spec.context or nil
    local portraitSpec = spec and (spec.portrait or spec.actor or spec.npc) or nil

    local actorID = trim(
        opts.actorID
        or perf.actorID
        or (message and (message.speakerID or message.npcUUID))
        or (viewCtx and (viewCtx.actorID or viewCtx.npcID))
        or (portraitSpec and (portraitSpec.actorID or portraitSpec.id))
    )

    local isFemale = opts.isFemale
    if isFemale == nil then isFemale = perf.isFemale end
    if isFemale == nil and portraitSpec and portraitSpec.isFemale ~= nil then
        isFemale = portraitSpec.isFemale == true
    end
    if isFemale == nil and viewCtx and viewCtx.isFemale ~= nil then
        isFemale = viewCtx.isFemale == true
    end

    local identitySeed = opts.identitySeed or perf.identitySeed
        or (portraitSpec and portraitSpec.identitySeed)
        or (viewCtx and viewCtx.identitySeed)
    local register = opts.voiceRegister or perf.voiceRegister
        or prov.voiceRegister
        or (viewCtx and (viewCtx.voiceRegister or viewCtx.traderRole or viewCtx.role))
    local channelMedium = opts.channelMedium or perf.channelMedium
        or src.channelMedium or src.channel
        or (viewCtx and viewCtx.conversationMode)
        or "in_person"

    local signalInfo = (viewCtx and viewCtx.signalInfo) or (spec and spec.signalInfo)
    local signalQuality = opts.signalQuality or perf.signalQuality
        or (type(signalInfo) == "table" and tonumber(signalInfo.quality))
        or nil

    local normalizedMedium = string.lower(tostring(channelMedium or "in_person"))
    local resolvedChannel = nil
    if Channel and type(Channel.Resolve) == "function" then
        resolvedChannel = Channel.Resolve({
            channel = opts.channel or perf.channel or (spec and spec.channel) or (viewCtx and viewCtx.channel),
            medium = normalizedMedium,
            context = viewCtx,
        })
    end

    local actorConvoCtx = viewCtx and type(viewCtx.actorConversationContext) == "table"
        and viewCtx.actorConversationContext or nil
    local feelingSources = {
        { opts.feeling, opts.feelingIntensity, opts.feelingFamily },
        { perf.feeling, perf.feelingIntensity, perf.feelingFamily },
        { prov.feeling, prov.feelingIntensity, prov.feelingFamily },
        { message and message.feeling, message and message.feelingIntensity, message and message.feelingFamily },
        { actorConvoCtx and actorConvoCtx.feeling, actorConvoCtx and actorConvoCtx.feelingIntensity, actorConvoCtx and actorConvoCtx.feelingFamily },
        { viewCtx and viewCtx.feeling, viewCtx and viewCtx.feelingIntensity, viewCtx and viewCtx.feelingFamily },
    }
    local feeling, feelingIntensity, feelingFamily = nil, nil, nil
    for i = 1, #feelingSources do
        local srcEntry = feelingSources[i]
        local f, inten, fam = unwrapFeelingFields(srcEntry[1], srcEntry[2], srcEntry[3])
        if not feeling and f then feeling = f end
        if not feelingIntensity and inten then feelingIntensity = inten end
        if not feelingFamily and fam then feelingFamily = fam end
    end
    if not feeling then
        local Feeling = PsychopatzCore and PsychopatzCore.Feeling or nil
        if Feeling and type(Feeling.Resolve) == "function" then
            local liveCtx = actorConvoCtx or viewCtx
            if type(liveCtx) == "table" and (liveCtx.relationship or liveCtx.mood or liveCtx.actor or liveCtx.approval ~= nil) then
                local actorRef = type(liveCtx.actor) == "table" and liveCtx.actor or { actorID = actorID }
                local okF, resolved = pcall(Feeling.Resolve, actorRef, liveCtx)
                if okF and type(resolved) == "table" then
                    local f, inten, fam = unwrapFeelingFields(resolved)
                    feeling = f or feeling
                    feelingIntensity = feelingIntensity or inten
                    feelingFamily = feelingFamily or fam
                end
            end
        end
    end
    if not feelingFamily and feeling then
        local Feeling = PsychopatzCore and PsychopatzCore.Feeling or nil
        if Feeling and type(Feeling.FamilyOf) == "function" then
            feelingFamily = Feeling.FamilyOf(feeling)
        end
    end

    return {
        actorID = actorID,
        id = actorID,
        isFemale = isFemale,
        identitySeed = identitySeed,
        voiceRegister = register,
        voiceProfile = opts.voiceProfile or perf.voiceProfile
            or (portraitSpec and portraitSpec.voiceProfile),
        feeling = feeling,
        feelingIntensity = feelingIntensity,
        feelingFamily = feelingFamily,
        channelMedium = normalizedMedium,
        channel = resolvedChannel,
        signalQuality = signalQuality,
        muffled = opts.muffled == true or perf.muffled == true,
        sneaking = opts.sneaking == true or perf.sneaking == true,
        nearbyZombieDanger = opts.nearbyZombieDanger == true or perf.nearbyZombieDanger == true,
        surfaceID = trim(opts.surfaceID or (message and message.conversationID) or "portrait_default"),
        eventID = trim(opts.eventID or extractEventID(message)),
        conversationToken = opts.conversationToken or extractConversationToken(message, viewCtx),
        overheadOnly = opts.overheadOnly == true,
        body = opts.body,
        view = view,
        message = message,
    }
end

local function resolveCueFromMessage(message, opts, ctx)
    local perf = type(message and message.performance) == "table" and message.performance or {}
    local prov = type(message and message.provenance) == "table" and message.provenance or {}
    local src = type(message and message.source) == "table" and message.source or {}
    local pres = type(message and message.presentationState) == "table" and message.presentationState or {}
    local cue = Cues.ResolveCue({
        voiceEvent = perf.voiceEvent or perf.voice or (opts and opts.voiceEvent),
        bodyAnim = perf.bodyAnim or perf.anim or (message and message.liveAnimation) or pres.liveAnimation or (message and message.portraitAnimation) or pres.portraitAnimation,
        portraitAnim = (message and message.portraitAnimation) or pres.portraitAnimation or perf.portraitAnim or perf.anim or (message and message.liveAnimation) or pres.liveAnimation,
        playerAnim = perf.playerAnim,
        choreographyEvent = perf.choreographyEvent or (opts and opts.choreographyEvent),
        choreographyContext = perf.choreographyContext or (opts and opts.choreographyContext),
        requiresPhysicalContact = perf.requiresPhysicalContact,
        role = perf.role or prov.role or src.role,
        poolID = perf.poolID or prov.poolID or src.poolID,
        branch = perf.branch or prov.branch or src.branch,
        act = perf.act or perf.speechAct or prov.speechAct or prov.act or prov.intent,
        voiceRegister = ctx and ctx.voiceRegister,
        durationMs = perf.durationMs,
        allowInCombat = perf.allowInCombat,
    })
    return cue
end

local function animatePortraitPart(part, text, portraitAnim, durationMs)
    local portrait = part and part.portrait or nil
    if not portrait then return false end
    local played = false
    if portrait.pulseSpeech then
        pcall(portrait.pulseSpeech, portrait, text, portraitAnim)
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
    local cue = resolveCueFromMessage(message, opts, ctx)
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

    -- 1. Portrait / SquadStage animation (skipped for overheadOnly world banter).
    --    Any active secondary surface (e.g. TradeWindow) attached to the same host
    --    registers itself as `host.activePortraitPart` (or `view.activePortraitPart`)
    --    while open, keeping ONE single animation path with zero UI coupling.
    if not ctx.overheadOnly then
        local overridePortraitPart = (view and view.host and view.host.activePortraitPart)
            or (view and view.activePortraitPart)
            or nil
        local activePortraitPart = (overridePortraitPart and overridePortraitPart.portrait) and overridePortraitPart
            or (view and view.portraitPart and view.portraitPart.portrait) and view.portraitPart
            or nil
        if activePortraitPart and activePortraitPart.portrait and ctx.feelingFamily
            and type(activePortraitPart.portrait.setRestingMood) == "function"
        then
            pcall(activePortraitPart.portrait.setRestingMood, activePortraitPart.portrait, ctx.feelingFamily)
        end
        if overridePortraitPart and overridePortraitPart.portrait then
            if animatePortraitPart(overridePortraitPart, text, portraitAnim, durationMs) then
                result.playedAnim = true
            end
        elseif view and view.squadStage and type(view.squadStage.pulseSpeech) == "function" then
            pcall(view.squadStage.pulseSpeech, view.squadStage, ctx.actorID, text, portraitAnim)
            result.playedAnim = true
        elseif view and view.portraitPart and view.portraitPart.portrait then
            if animatePortraitPart(view.portraitPart, text, portraitAnim, durationMs) then
                result.playedAnim = true
            end
        end
    end

    -- 2. Live 3D body / paired choreography sink (PH / DTLive) when actor is materialized in world,
    --    or Dedicated MP client-only remote command sink when physicalContact is granted.
    local body, sink = resolveLiveBody(ctx.actorID, ctx)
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
    -- Rule: if a live body exists in world AND conversation is not remote radio,
    -- play on the 3D body (spatialized). Otherwise play on the Portrait sink (DTAbstract / Radio OS).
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
