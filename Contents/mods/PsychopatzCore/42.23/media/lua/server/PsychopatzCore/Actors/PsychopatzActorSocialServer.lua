-- Server-authoritative portable social act & gift handler.
-- Shared by ProjectHoomans and DynamicTrading (DTAbstract & DTLive) over
-- PsychopatzCore.Transport. Applies deltas via SocialActRegistry +
-- ActorSocialAuthority, selects transit-aware Dialogue reactions, wraps signal
-- flavor via Channel.WrapDelivery, and emits SocialActRegistry.EmitApplied.
-- Kahlua2-safe Lua 5.1.

require "PsychopatzCore/00_PsychopatzCore_Init"

local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
if not RuntimeRole.HasServerAuthority() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Transport = require "PsychopatzCore/Runtime/PC_Transport"
local SocialActRegistry = require "PsychopatzCore/ConvoEngine/Social/SocialActRegistry"
local SocialAuthority = require "PsychopatzCore/Actors/PsychopatzActorSocialAuthority"
local SocialConsequences = require "PsychopatzCore/Actors/PsychopatzSocialConsequences"
local SocialApology = require "PsychopatzCore/Actors/PsychopatzSocialApology"
local GiftService = require "PsychopatzCore/Actors/PsychopatzActorGiftService"
local Channel = require "PsychopatzCore/Conversation/PsychopatzConversationChannel"
local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
local Feeling = require "PsychopatzCore/Actors/PsychopatzFeeling"
local Personality = require "PsychopatzCore/Actors/PsychopatzActorPersonality"
require "PsychopatzCore/Dialogue/Social/social_acts"
require "PsychopatzCore/Dialogue/Social/social_profanity"
require "PsychopatzCore/Dialogue/Social/feeling_openers"
require "PsychopatzCore/Dialogue/Social/social_acts_emotional"
require "PsychopatzCore/Dialogue/Social/social_acts_love"
require "PsychopatzCore/Dialogue/Social/social_affection"

PsychopatzCore.ActorSocialServer = PsychopatzCore.ActorSocialServer or {}
local Server = PsychopatzCore.ActorSocialServer

Server.COMMAND_SOCIAL_ACT = "ActorSocialActRequest"
Server.COMMAND_SOCIAL_RESULT = "ActorSocialActResult"
Server.COMMAND_GIFT_OFFER = "ActorGiftOfferRequest"
Server.COMMAND_GIFT_RESULT = "ActorGiftOfferResult"
Server.COMMAND_SOCIAL_SNAPSHOT = "ActorSocialSnapshotRequest"
Server.COMMAND_SOCIAL_SNAPSHOT_RESULT = "ActorSocialSnapshotResult"
Server.FallbackSocial = Server.FallbackSocial or {}
Server.GiftHandlers = Server.GiftHandlers or {}
Server.GiftHandlerOrder = Server.GiftHandlerOrder or {}

local function compareGiftHandlers(a, b)
    local ha = Server.GiftHandlers[a]
    local hb = Server.GiftHandlers[b]
    local pa = ha and tonumber(ha.priority) or 50
    local pb = hb and tonumber(hb.priority) or 50
    if pa ~= pb then return pa > pb end
    return tostring(a) < tostring(b)
end

function Server.RegisterGiftHandler(id, spec)
    id = tostring(id or "")
    if id == "" or type(spec) ~= "table" or type(spec.execute) ~= "function" then
        return false, "invalid_gift_handler"
    end
    local existed = Server.GiftHandlers[id] ~= nil
    Server.GiftHandlers[id] = {
        id = id,
        priority = tonumber(spec.priority) or 50,
        matches = type(spec.matches) == "function" and spec.matches or nil,
        execute = spec.execute,
    }
    if not existed then
        Server.GiftHandlerOrder[#Server.GiftHandlerOrder + 1] = id
    end
    PC_Util.sort(Server.GiftHandlerOrder, compareGiftHandlers)
    return true, id
end

function Server.UnregisterGiftHandler(id)
    id = tostring(id or "")
    if id == "" or not Server.GiftHandlers[id] then return false end
    Server.GiftHandlers[id] = nil
    for i = #Server.GiftHandlerOrder, 1, -1 do
        if Server.GiftHandlerOrder[i] == id then
            table.remove(Server.GiftHandlerOrder, i)
        end
    end
    return true
end

local FALLBACK_REPLIES = {
    INSULT = {
        radio = "Watch your mouth over the airwaves, stranger.",
        radio_fed_up = "That's it. You're done on this frequency. *click*",
        in_person = "Watch how you talk to me.",
        in_person_fed_up = "I'm done listening to you. We're through here.",
    },
    HATE_SPEECH = {
        radio = "Don't bring that filth onto this frequency. We're done. *click*",
        radio_fed_up = "Don't bring that filth onto this frequency. We're done. *click*",
        in_person = "I don't stand for that kind of talk. We're done here.",
        in_person_fed_up = "I don't stand for that kind of talk. We're done here.",
    },
    SWEAR_VENT = {
        radio = "Copy - sounds like a hell of a day on your end.",
        in_person = "Rough day, huh?",
    },
    HOSTILE_REMARK = {
        radio = "Keep it civil on the band or switch off.",
        radio_fed_up = "Fine. Find another channel. *click*",
        in_person = "Easy. Nobody needs that kind of attitude.",
        in_person_fed_up = "Alright, enough. I'm walking away.",
    },
    THREATEN = {
        radio = "Big talk over a radio. Watch yourself out there.",
        radio_fed_up = "Threaten me again and I'll remember your signal. Channel closed. *click*",
        in_person = "Careful what you say next.",
        in_person_fed_up = "You just made a serious mistake. We're done talking.",
    },
    APOLOGIZE = {
        radio = "Copy that. Forget about it - what do you need?",
        in_person = "Alright, forget about it. Let's move on.",
    },
    COMPLIMENT = {
        radio = "Appreciate that. Nice to hear something decent on the band.",
        in_person = "Thanks, I appreciate that.",
    },
    THANK = {
        radio = "Anytime. Stay safe out there.",
        in_person = "No problem.",
    },
    GIFT = {
        radio = "Can't hand things through a radio - hold onto it until we meet up.",
        in_person = "Hey, I appreciate that.",
    },
    COMPLAIN = {
        radio = "Tell me about it. Rough out there on every frequency.",
        in_person = "Yeah, things have been rough lately.",
    },
    SELF_REFLECTION = {
        radio = "Don't beat yourself up. Everybody slips up out here.",
        in_person = "Hey, don't be too hard on yourself.",
    },
    FLIRT = {
        radio = "Easy there, smooth talker - folks might be listening on the band.",
        in_person = "Easy there - let's keep our heads on straight.",
    },
    COMFORT = {
        radio = "Appreciate hearing a steady voice on the band.",
        in_person = "Appreciate that. We'll pull through.",
    },
    JOKE = {
        radio = "Heh, needed a laugh on watch.",
        in_person = "Heh, not bad.",
    },
    BRAG = {
        radio = "Copy that - sounds like you're holding your own.",
        in_person = "Good for you - just don't get sloppy out there.",
    },
    MOCK = {
        radio = "Save the smart talk for another frequency.",
        radio_fed_up = "Done listening to you. *click*",
        in_person = "Knock it off. Nobody's laughing.",
        in_person_fed_up = "That's enough out of you. Take a hike.",
    },
    CONFESS = {
        radio = "Appreciate you saying it straight over the air.",
        in_person = "Fair enough - better out in the open.",
    },
    EXPRESS_LOVE = {
        radio = "Stay safe out there - I mean it.",
        in_person = "Appreciate you saying that. Means a lot out here.",
    },
    MISS_YOU = {
        radio = "Good to hear your voice on the band. Stay in one piece.",
        in_person = "Good to see you back in one piece.",
    },
}

local function commandModule()
    return PsychopatzCore.COMMAND_MODULE or "PsychopatzCore"
end

local function worldAgeHours()
    local signals = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if signals and type(signals.GetWorldAgeHours) == "function" then
        return tonumber(signals.GetWorldAgeHours()) or 0
    end
    local gt = getGameTime and getGameTime() or nil
    if gt and type(gt.getWorldAgeHours) == "function" then
        return tonumber(gt:getWorldAgeHours()) or 0
    end
    return 0
end

local function playerKeyCandidates(player)
    local out = {}
    local seen = {}
    local function push(k)
        if type(k) == "string" and k ~= "" and not seen[k] then
            seen[k] = true
            out[#out + 1] = k
        end
    end
    local actorsMod = rawget(PsychopatzCore, "Actors")
    local pi = type(actorsMod) == "table" and rawget(actorsMod, "PlayerIdentity") or nil
    if player and type(pi) == "table" and type(pi.GetTargetKey) == "function" then
        local okKey, canonical = pcall(pi.GetTargetKey, player)
        if okKey and type(canonical) == "string" and canonical ~= "" then
            push(canonical)
        end
    end
    if type(player) == "table" and type(player.characterUUID) == "string" and player.characterUUID ~= "" then
        push("player:" .. player.characterUUID)
    end
    if player then
        if type(player.getOnlineID) == "function" then
            local ok, oid = pcall(player.getOnlineID, player)
            if ok and tonumber(oid) ~= nil and tonumber(oid) >= 0 then
                local idStr = tostring(math.floor(tonumber(oid)))
                push("player:online_" .. idStr)
                push("player:online:" .. idStr)
            end
        end
        if type(player.getUsername) == "function" then
            local ok, uname = pcall(player.getUsername, player)
            if ok and type(uname) == "string" and uname ~= "" then
                push("player:" .. uname)
                push("player:user:" .. uname)
            end
        end
    end
    push("player:local")
    return out
end

local function playerKeyFor(player)
    local candidates = playerKeyCandidates(player)
    return candidates[1] or "player:local", candidates
end

Server.ResolvePlayerKey = playerKeyFor
Server.ResolvePlayerKeyCandidates = playerKeyCandidates

local function relTierFrom(approval)
    approval = tonumber(approval) or 0
    if approval <= -15 then return "hostile" end
    if approval < 0 then return "wary" end
    if approval >= 25 then return "friendly" end
    return "stranger"
end

local function sendResult(player, command, payload)
    return Transport.SendToClient(player, commandModule(), command, payload, {
        immediate = not Transport.HasTickLoop(),
    }) == true
end

local function resolveActorTable(actorID)
    local registry = PsychopatzCore.Actors and PsychopatzCore.Actors.DefaultRegistry or nil
    if registry and type(registry.Get) == "function" then
        local actor = registry:Get(actorID)
        if type(actor) == "table" then return actor end
    end
    local knowledgeSrv = PsychopatzCore.ActorKnowledgeServer
    local fbActor = knowledgeSrv and knowledgeSrv.FallbackActors and knowledgeSrv.FallbackActors[actorID] or nil
    if type(fbActor) == "table" then return fbActor end
    return { actorID = actorID }
end

local function selectReactionText(act, channel, result, args, seed, resolvedFeeling, extraFlags)
    extraFlags = type(extraFlags) == "table" and extraFlags or nil
    local hostility = tonumber(result and result.hostilityCount) or 0
    local threshold = tonumber(act.escalationThreshold) or 0
    local fedUp = (extraFlags and extraFlags.fedUp == true) or (threshold > 0 and hostility >= threshold)
    local aggro = extraFlags and extraFlags.aggro == true or false
    local annoyed = (not fedUp) and (not aggro) and threshold > 0 and hostility >= math.max(1, threshold - 1)

    local ctx = {
        npcID = tostring(args.actorID or ""),
        relTier = relTierFrom(result and result.approval),
        relationshipTier = relTierFrom(result and result.approval),
        actorRole = args.actorRole and string.lower(tostring(args.actorRole)) or nil,
        actorVoiceRegister = args.voiceRegister,
        npcAnnoyed = annoyed,
        npcFedUp = fedUp,
    }
    Channel.ToDSLContext(channel, ctx)

    local poolID = act.poolID
    local text = nil
    if Dialogue and type(Dialogue.HasPool) == "function" and Dialogue.HasPool(poolID) then
        local dlgCtx = {
            -- Keep actorID anchored on the real speaker (NOT per-request seed!)
            -- so Dialogue.Select's per-speaker LRU anti-repeat history actually works.
            actorID = tostring(args.actorID or "npc"),
            roleID = ctx.actorRole,
            role = ctx.actorRole,
            voiceRegister = ctx.actorVoiceRegister,
            channelMedium = channel.medium,
            channel = channel.medium,
            signalQuality = channel.signalQuality,
            stance = (ctx.relationshipTier == "hostile" or ctx.relationshipTier == "wary") and "negative"
                or ((ctx.relationshipTier == "friendly" or ctx.relationshipTier == "trusted" or ctx.relationshipTier == "ally") and "positive" or "neutral"),
            fed_up = fedUp == true,
            annoyed = annoyed == true,
            hostile = aggro == true or ctx.relationshipTier == "hostile",
            hostilityCount = hostility,
            insultCount = hostility,
            insultForm = args and args.insultForm or nil,
            insultKind = args and args.insultKind or nil,
            insultSeverity = args and args.insultSeverity or nil,
            insultMirrorable = (args and args.insultMirrorable == true and args.insultKind ~= "hate_speech") or nil,
            topic = (extraFlags and extraFlags.topic) or (aggro and "aggro" or nil),
            traits = args and args.traits or nil,
            bondClass = extraFlags and extraFlags.bondClass or nil,
            bondKind = extraFlags and extraFlags.bondKind or nil,
            isEstranged = extraFlags and extraFlags.isEstranged == true or false,
            relTier = ctx.relationshipTier,
            relationshipTier = ctx.relationshipTier,
        }
        if type(resolvedFeeling) == "table" then
            Feeling.ApplyToDialogueContext(dlgCtx, resolvedFeeling)
        end
        local actorTbl = resolveActorTable(args.actorID)
        if type(Personality.ApplyToDialogueContext) == "function" then
            Personality.ApplyToDialogueContext(dlgCtx, actorTbl)
        end
        local dlgTokens = nil
        local allowMirror = (args and args.insultMirrorable == true)
            and (args.insultKind ~= "hate_speech")
            and (hostility < 1)
            and (not (extraFlags and extraFlags.lastMirroredTurn == true))
            and (type(args.insultTerm) == "string" and args.insultTerm ~= "")
        if allowMirror then
            dlgTokens = { ["slot.insult_term"] = args.insultTerm }
        end
        if type(args and args.complaintTarget) == "string" and args.complaintTarget ~= "" then
            dlgTokens = dlgTokens or {}
            dlgTokens["slot.complaint_target"] = args.complaintTarget
        end
        text = Dialogue.Select(poolID, dlgCtx, dlgTokens, seed)
    end
    if not text then
        local fb = FALLBACK_REPLIES[act.id]
        if fb then
            local key = channel.isRemote and "radio" or "in_person"
            if (fedUp or aggro) and fb[key .. "_fed_up"] then
                text = fb[key .. "_fed_up"]
            else
                text = fb[key]
            end
        end
    end
    text = text or "Understood."
    return Channel.WrapDelivery(text, channel, seed), fedUp, annoyed
end

local function resolveSocialTable(actorID)
    local registry = PsychopatzCore.Actors and PsychopatzCore.Actors.DefaultRegistry or nil
    if registry and type(registry.Get) == "function" then
        local actor = registry:Get(actorID)
        if type(actor) == "table" and type(actor.social) == "table" then
            return actor.social, registry
        end
    end
    local knowledgeSrv = PsychopatzCore.ActorKnowledgeServer
    local fbActor = knowledgeSrv and knowledgeSrv.FallbackActors and knowledgeSrv.FallbackActors[actorID] or nil
    if type(fbActor) == "table" and type(fbActor.social) == "table" then
        return fbActor.social, registry
    end
    if type(Server.FallbackSocial[actorID]) == "table" then
        return Server.FallbackSocial[actorID], registry
    end
    return nil, registry
end

local function buildSnapshotFor(actorID, targetKey, fallbackKeys)
    local socialTbl, registry = resolveSocialTable(actorID)
    if type(SocialAuthority.BuildSocialSnapshotFromTable) == "function" then
        return SocialAuthority.BuildSocialSnapshotFromTable(socialTbl, targetKey, {
            registry = registry,
            fallbackKeys = fallbackKeys,
        })
    end
    return nil
end

local function resolveAndMutate(actorID, targetKey, spec)
    local registry = PsychopatzCore.Actors and PsychopatzCore.Actors.DefaultRegistry or nil
    if registry and type(registry.Get) == "function" and registry:Get(actorID) then
        local committed, status, res = SocialAuthority.ApplySocialEvent(actorID, targetKey, spec)
        if committed then return true, status, res end
    end
    local knowledgeSrv = PsychopatzCore.ActorKnowledgeServer
    local fbActor = knowledgeSrv and knowledgeSrv.FallbackActors and knowledgeSrv.FallbackActors[actorID] or nil
    if type(fbActor) == "table" then
        fbActor.social = type(fbActor.social) == "table" and fbActor.social or {}
        return SocialAuthority.ApplySocialEventOnTable(fbActor.social, targetKey, spec)
    end
    Server.FallbackSocial[actorID] = type(Server.FallbackSocial[actorID]) == "table"
        and Server.FallbackSocial[actorID] or {}
    return SocialAuthority.ApplySocialEventOnTable(Server.FallbackSocial[actorID], targetKey, spec)
end

function Server.HandleSocialAct(player, args)
    args = type(args) == "table" and args or {}
    local actorID = tostring(args.actorID or "")
    local act = SocialActRegistry.Get(args.actID)
    if actorID == "" or not act then
        return false, "invalid_social_act"
    end
    local channel = Channel.Resolve({
        mode = args.medium or args.mode or "in_person",
        signalQuality = args.signalQuality,
    })
    if act.requiredCapability and not Channel.HasCapability(channel, act.requiredCapability) then
        local blockedText = selectReactionText(act, channel, { approval = 0, hostilityCount = 0 }, args, args.requestID)
        sendResult(player, Server.COMMAND_SOCIAL_RESULT, {
            requestID = args.requestID,
            actorID = actorID,
            sourceActorID = args.sourceActorID,
            actID = act.id,
            accepted = false,
            reason = "capability_unavailable:" .. tostring(act.requiredCapability),
            responseText = blockedText,
            shouldClose = false,
        })
        return false, "capability_unavailable"
    end

    local nowHours = worldAgeHours()
    local targetKey, fallbackKeys = playerKeyFor(player)
    local actorTbl = resolveActorTable(actorID)
    local socialTbl = resolveSocialTable(actorID)
    local relBefore = (type(socialTbl) == "table" and type(socialTbl.relationships) == "table")
        and socialTbl.relationships[targetKey] or nil
    local approvalBefore = relBefore and (tonumber(relBefore.approval) or 0) or 0
    local cutoffThreshold = tonumber(SocialConsequences.CUTOFF) or -20
    local wasCutOff = (approvalBefore <= cutoffThreshold) or (args.fedUp == true)

    local effApproval = act.approvalDelta
    local effRespect = act.respectDelta
    local effResetsHostility = act.resetsHostility
    local apologyEval = nil
    local dialogueTopic = nil

    if act.id == "APOLOGIZE" then
        apologyEval = SocialApology.Evaluate(actorTbl, relBefore, args.apologyTopic, {
            actorSocial = socialTbl,
            targetKey = targetKey,
            rawText = args.rawText,
            fedUp = wasCutOff,
            baseApproval = act.approvalDelta,
            baseRespect = act.respectDelta,
        })
        effApproval = apologyEval.approvalDelta
        effRespect = apologyEval.respectDelta
        effResetsHostility = apologyEval.resetsHostility
        dialogueTopic = apologyEval.topic
    end

    local ok, status, res = resolveAndMutate(actorID, targetKey, {
        eventID = args.requestID,
        worldAgeHours = nowHours,
        memoryType = act.memoryType,
        approvalDelta = effApproval,
        respectDelta = effRespect,
        familiarityDelta = act.familiarityDelta,
        moraleDelta = act.moraleDelta,
        hostilityDelta = act.hostilityDelta,
        resetsHostility = effResetsHostility,
        cooldownHours = (apologyEval and (apologyEval.outcome == "no_grievance" or apologyEval.outcome == "unforgivable"))
            and 0 or act.cooldownHours,
        saturationMax = act.saturationMax,
    })
    if not ok then
        return false, status
    end

    local reconciled = false
    if act.id == "APOLOGIZE" and apologyEval then
        local stillCutOff = (tonumber(res.approval) or 0) <= cutoffThreshold
            or (wasCutOff and apologyEval.canClearFedUp ~= true)
        if wasCutOff and not stillCutOff and apologyEval.canClearFedUp == true then
            reconciled = true
        end
    end

    local relBond = (type(relBefore) == "table" and type(relBefore.bond) == "table") and relBefore.bond or nil
    local bondClass = relBond and relBond.class or args.bondClass
    local bondKind = relBond and relBond.kind or args.bondKind
    local isEstranged = (relBond and relBond.estranged == true) or (args.isEstranged == true)

    local preThreshold = tonumber(act.escalationThreshold) or 0
    local preHostility = tonumber(res and res.hostilityCount) or 0
    local preFedUp = (not reconciled) and (preThreshold > 0 and preHostility >= preThreshold)
    Feeling.RecordStimulus(actorTbl, targetKey, {
        actID = act.id,
        worldAgeHours = nowHours,
        approval = res.approval,
        respect = res.respect,
        familiarity = res.familiarity,
        state = res.state,
        bondClass = bondClass,
        bondKind = bondKind,
        isEstranged = isEstranged,
        hostilityCount = preHostility,
        fedUp = preFedUp,
        patienceLevel = args.patienceLevel,
    })
    local resolvedFeeling = Feeling.Resolve(actorTbl, {
        actorID = actorID,
        targetKey = targetKey,
        approval = res.approval,
        respect = res.respect,
        familiarity = res.familiarity,
        relationshipState = res.state,
        bondClass = bondClass,
        bondKind = bondKind,
        hostilityCount = preHostility,
        fedUp = preFedUp,
        patienceLevel = args.patienceLevel,
        worldAgeHours = nowHours,
    }, { worldAgeHours = nowHours })

    local seed = tostring(args.requestID or actorID) .. ":" .. tostring(act.id) .. ":" .. tostring(preHostility)
    local replyText, fedUp, annoyed = selectReactionText(act, channel, res, args, seed, resolvedFeeling, {
        topic = dialogueTopic,
        fedUp = preFedUp,
        bondClass = bondClass,
        bondKind = bondKind,
        isEstranged = isEstranged,
    })
    if reconciled then
        fedUp = false
        annoyed = false
    end
    local escalationExit = fedUp and Channel.GetEscalationExit(channel) or nil

    local event = {
        requestID = args.requestID,
        actorID = actorID,
        sourceActorID = args.sourceActorID,
        player = player,
        targetKey = targetKey,
        actID = act.id,
        valence = act.valence,
        channel = channel,
        approval = res.approval,
        respect = res.respect,
        familiarity = res.familiarity,
        state = res.state,
        hostilityCount = res.hostilityCount,
        appliedDelta = res.appliedDelta,
        fedUp = fedUp,
        annoyed = annoyed,
        reconciled = reconciled,
        apologyOutcome = apologyEval and apologyEval.outcome or nil,
        topGrievance = apologyEval and apologyEval.topGrievance or nil,
        needsGift = apologyEval and apologyEval.needsGift == true or false,
        escalationExit = escalationExit,
        shouldClose = fedUp == true,
        feeling = resolvedFeeling and resolvedFeeling.feeling or "calm",
        feelingFamily = resolvedFeeling and resolvedFeeling.feelingFamily or "baseline",
        feelingIntensity = resolvedFeeling and resolvedFeeling.feelingIntensity or "mild",
        secondaryFeeling = resolvedFeeling and resolvedFeeling.secondaryFeeling or nil,
        feelingSource = resolvedFeeling and resolvedFeeling.source or "baseline",
        feelingReasons = resolvedFeeling and resolvedFeeling.reasons or nil,
    }
    local hookOutcomes = SocialActRegistry.EmitApplied(event)
    local aggro = false
    local escalationAction = fedUp and "walk_away" or nil
    for i = 1, #(hookOutcomes or {}) do
        local ho = hookOutcomes[i]
        if type(ho) == "table" then
            if ho.aggro == true or ho.escalationAction == "aggro" then
                aggro = true
                escalationAction = "aggro"
                fedUp = true
            elseif ho.fedUp == true and not escalationAction then
                fedUp = true
                escalationAction = tostring(ho.escalationAction or "walk_away")
            end
        end
    end
    if aggro then
        escalationExit = "social_aggro"
        event.aggro = true
        event.fedUp = true
        event.shouldClose = true
        event.escalationExit = escalationExit
        event.escalationAction = "aggro"
        replyText = selectReactionText(act, channel, res, args, seed .. ":aggro", resolvedFeeling, {
            fedUp = true,
            aggro = true,
        })
    elseif fedUp and not event.fedUp then
        escalationExit = escalationExit or Channel.GetEscalationExit(channel)
        event.fedUp = true
        event.shouldClose = true
        event.escalationExit = escalationExit
        event.escalationAction = escalationAction or "walk_away"
        replyText = selectReactionText(act, channel, res, args, seed .. ":fedup", resolvedFeeling, {
            fedUp = true,
        })
    else
        event.escalationAction = escalationAction
    end

    local snap = buildSnapshotFor(actorID, targetKey, fallbackKeys)
    sendResult(player, Server.COMMAND_SOCIAL_RESULT, {
        requestID = args.requestID,
        actorID = actorID,
        sourceActorID = args.sourceActorID,
        actID = act.id,
        accepted = true,
        status = status,
        approval = res.approval,
        respect = res.respect,
        familiarity = res.familiarity,
        state = res.state,
        bond = snap and snap.bond or nil,
        topAnchorType = snap and snap.topAnchorType or nil,
        topAnchorTarget = snap and snap.topAnchorTarget or nil,
        memories = snap and snap.memories or nil,
        socialCircle = snap and snap.socialCircle or nil,
        revision = snap and snap.revision or res.revision,
        hostilityCount = res.hostilityCount,
        fedUp = fedUp,
        annoyed = annoyed,
        aggro = aggro,
        reconciled = reconciled,
        apologyOutcome = event.apologyOutcome,
        topGrievance = event.topGrievance,
        needsGift = event.needsGift,
        escalationAction = escalationAction,
        shouldClose = (fedUp == true or aggro == true),
        escalationExit = escalationExit,
        responseText = replyText,
        feeling = event.feeling,
        feelingFamily = event.feelingFamily,
        feelingIntensity = event.feelingIntensity,
        secondaryFeeling = event.secondaryFeeling,
        feelingSource = event.feelingSource,
        feelingReasons = event.feelingReasons,
    })
    return true, event
end

local function findPhysicalItem(player, itemID, fullType)
    if not player or type(player.getInventory) ~= "function" then return nil, nil end
    local okInv, rootInv = pcall(player.getInventory, player)
    if not okInv or not rootInv then return nil, nil end
    local queue = { { c = rootInv, d = 0 } }
    local visited = {}
    local head = 1
    local fallbackItem, fallbackContainer = nil, nil
    while head <= #queue do
        local node = queue[head]
        head = head + 1
        local c = node.c
        if c and not visited[c] then
            visited[c] = true
            local okL, list = pcall(c.getItems, c)
            local size = (okL and list and type(list.size) == "function") and tonumber(list:size()) or 0
            for i = 0, size - 1 do
                local it = list:get(i)
                if it then
                    local okSub, subInv = pcall(it.getInventory, it)
                    if okSub and subInv and node.d < 4 then
                        queue[#queue + 1] = { c = subInv, d = node.d + 1 }
                    end
                    local id = type(it.getID) == "function" and it:getID() or nil
                    local ft = type(it.getFullType) == "function" and tostring(it:getFullType() or "") or ""
                    if itemID ~= nil and id ~= nil and tostring(id) == tostring(itemID) then
                        return it, c
                    end
                    if not fallbackItem and fullType ~= "" and ft == fullType then
                        fallbackItem = it
                        fallbackContainer = c
                    end
                end
            end
        end
    end
    return fallbackItem, fallbackContainer
end

local function isSpoiledOrJunkItem(item)
    if not item then return false end
    local function chk(m)
        if type(item[m]) ~= "function" then return nil end
        local ok, v = pcall(item[m], item)
        return ok and v or nil
    end
    if chk("isRotten") == true then return true end
    if chk("isTaintedWater") == true or chk("isTainted") == true then return true end
    if (tonumber(chk("getPoisonPower")) or 0) > 0 or chk("isPoison") == true then return true end
    local cond = tonumber(chk("getCondition"))
    local cmax = tonumber(chk("getConditionMax"))
    if chk("isBroken") == true or (cond ~= nil and cmax ~= nil and cmax > 0 and cond <= 0) then
        return true
    end
    return false
end

local function removePhysicalItem(container, item)
    if not container or not item then return false end
    if type(container.Remove) == "function" then
        pcall(container.Remove, container, item)
    elseif type(container.DoRemoveItem) == "function" then
        pcall(container.DoRemoveItem, container, item)
    end
    if type(sendRemoveItemFromContainer) == "function" then
        pcall(sendRemoveItemFromContainer, container, item)
    end
    return true
end

function Server.HandleGiftOffer(player, args)
    args = type(args) == "table" and args or {}
    local actorID = tostring(args.actorID or "")
    local itemType = tostring(args.itemType or "")
    local itemID = args.itemID
    if actorID == "" or (itemType == "" and itemID == nil) then
        return false, "invalid_gift_offer"
    end
    local act = SocialActRegistry.Get("GIFT")
    local channel = Channel.Resolve({
        mode = args.medium or args.mode or "in_person",
        signalQuality = args.signalQuality,
    })
    if not Channel.HasCapability(channel, "physicalGift") then
        local blockedText = selectReactionText(act, channel, { approval = 0, hostilityCount = 0 }, args, args.requestID)
        sendResult(player, Server.COMMAND_GIFT_RESULT, {
            requestID = args.requestID,
            actorID = actorID,
            sourceActorID = args.sourceActorID,
            itemType = itemType,
            itemID = itemID,
            accepted = false,
            reconciled = false,
            reason = "physical_gift_unavailable",
            responseText = blockedText,
        })
        return false, "physical_gift_unavailable"
    end

    local nowHours = worldAgeHours()
    local targetKey, fallbackKeys = playerKeyFor(player)
    local actorTbl = resolveActorTable(actorID)
    local socialTbl = resolveSocialTable(actorID)

    -- Unforgivable kin-harm guard blocks gift bribery across all handlers
    local isUnforgivable = SocialApology.IsUnforgivable(socialTbl, targetKey, actorTbl)
    if isUnforgivable then
        local rejectText = selectReactionText(act, channel, { approval = -50, hostilityCount = 3 }, args, args.requestID, nil, {
            topic = "gift_unforgivable",
            fedUp = true,
        })
        sendResult(player, Server.COMMAND_GIFT_RESULT, {
            requestID = args.requestID,
            actorID = actorID,
            sourceActorID = args.sourceActorID,
            itemType = itemType,
            itemID = itemID,
            accepted = false,
            reconciled = false,
            reason = "unforgivable_kin_harm",
            responseText = rejectText,
        })
        return false, "unforgivable_kin_harm"
    end

    -- Pluggable domain gift handlers (DynamicTrading priority 100, ProjectHoomans priority 80, etc.)
    local handlerCtx = {
        channel = channel,
        targetKey = targetKey,
        fallbackKeys = fallbackKeys,
        worldAgeHours = nowHours,
        actor = actorTbl,
        social = socialTbl,
        isPeaceOffering = args.isPeaceOffering == true,
        apologyTopic = args.apologyTopic,
        itemID = itemID,
        itemType = itemType,
    }
    for i = 1, #Server.GiftHandlerOrder do
        local hid = Server.GiftHandlerOrder[i]
        local h = Server.GiftHandlers[hid]
        if h and (not h.matches or h.matches(actorID, player, args, handlerCtx) == true) then
            local okExec, hOk, hRes = pcall(h.execute, actorID, player, args, handlerCtx)
            if okExec and type(hRes) == "table" then
                local payload = {
                    requestID = args.requestID,
                    actorID = actorID,
                    sourceActorID = args.sourceActorID,
                    actID = "GIFT",
                    itemType = hRes.itemType or itemType,
                    itemID = hRes.itemID ~= nil and hRes.itemID or itemID,
                    disposition = hRes.disposition or "neutral",
                    accepted = hOk == true and hRes.accepted ~= false,
                    status = hRes.status or (hOk and "applied" or "rejected"),
                    reason = hRes.reason,
                    approval = hRes.approval,
                    respect = hRes.respect,
                    familiarity = hRes.familiarity,
                    state = hRes.state,
                    hostilityCount = hRes.hostilityCount,
                    fedUp = hRes.fedUp == true,
                    annoyed = hRes.annoyed == true,
                    reconciled = hRes.reconciled == true,
                    feeling = hRes.feeling,
                    feelingFamily = hRes.feelingFamily,
                    feelingIntensity = hRes.feelingIntensity,
                    secondaryFeeling = hRes.secondaryFeeling,
                    responseText = hRes.responseText,
                }
                if hRes.emitted ~= true and payload.accepted then
                    SocialActRegistry.EmitApplied({
                        requestID = args.requestID,
                        actorID = actorID,
                        sourceActorID = args.sourceActorID,
                        player = player,
                        targetKey = targetKey,
                        actID = "GIFT",
                        itemType = payload.itemType,
                        itemID = payload.itemID,
                        disposition = payload.disposition,
                        channel = channel,
                        approval = payload.approval,
                        respect = payload.respect,
                        familiarity = payload.familiarity,
                        state = payload.state,
                        hostilityCount = payload.hostilityCount,
                        fedUp = payload.fedUp,
                        reconciled = payload.reconciled,
                        isPeaceOffering = args.isPeaceOffering == true,
                    })
                end
                sendResult(player, Server.COMMAND_GIFT_RESULT, payload)
                return payload.accepted, payload
            elseif okExec and hOk == false then
                sendResult(player, Server.COMMAND_GIFT_RESULT, {
                    requestID = args.requestID,
                    actorID = actorID,
                    sourceActorID = args.sourceActorID,
                    itemType = itemType,
                    itemID = itemID,
                    accepted = false,
                    reconciled = false,
                    reason = tostring(hRes or "gift_rejected"),
                })
                return false, tostring(hRes or "gift_rejected")
            end
        end
    end

    -- Core fallback handler: locate exact physical item, guard against trash/spoiled bribes, remove item
    local matchedItem, matchedContainer = findPhysicalItem(player, itemID, itemType)
    if matchedItem and itemType == "" and type(matchedItem.getFullType) == "function" then
        itemType = tostring(matchedItem:getFullType() or "")
    end

    local relBefore = (type(socialTbl) == "table" and type(socialTbl.relationships) == "table")
        and socialTbl.relationships[targetKey] or nil
    local approvalBefore = relBefore and (tonumber(relBefore.approval) or 0) or 0
    local cutoffThreshold = tonumber(SocialConsequences.CUTOFF) or -20
    local wasCutOff = (approvalBefore <= cutoffThreshold) or (args.fedUp == true)

    local isBackfire = isSpoiledOrJunkItem(matchedItem)
    local eval
    local dialogueTopic = nil
    if isBackfire then
        eval = {
            disposition = "backfire",
            approvalDelta = -8,
            respectDelta = -6,
            familiarityDelta = 0,
            moraleDelta = -3,
        }
        dialogueTopic = "gift_spoiled_backfire"
    else
        eval = GiftService.EvaluateDisposition(itemType, args.actorProfile)
        if args.isPeaceOffering == true and (eval.approvalDelta or 0) > 0 then
            eval.approvalDelta = math.floor(eval.approvalDelta * 1.25 + 0.5)
        end
        if matchedItem and matchedContainer then
            removePhysicalItem(matchedContainer, matchedItem)
        end
    end

    local ok, status, res = resolveAndMutate(actorID, targetKey, {
        eventID = args.requestID,
        worldAgeHours = nowHours,
        memoryType = isBackfire and "social_gift_backfire" or "social_gift",
        approvalDelta = eval.approvalDelta,
        respectDelta = eval.respectDelta,
        familiarityDelta = eval.familiarityDelta,
        moraleDelta = eval.moraleDelta,
        resetsHostility = (not isBackfire) and (eval.approvalDelta or 0) > 0,
        cooldownHours = isBackfire and 0 or act.cooldownHours,
        saturationMax = act.saturationMax,
    })
    if not ok then return false, status end

    local reconciled = (not isBackfire) and wasCutOff and (tonumber(res.approval) or 0) > cutoffThreshold
    if reconciled then
        res.hostilityCount = 0
        local postSocial = resolveSocialTable(actorID)
        local postRel = postSocial and postSocial.relationships and postSocial.relationships[targetKey] or nil
        if type(postRel) == "table" then postRel.hostilityCount = 0 end
    end
    local isFedUp = (not reconciled) and ((tonumber(res.approval) or 0) <= cutoffThreshold or (isBackfire and wasCutOff))

    Feeling.RecordStimulus(actorTbl, targetKey, {
        actID = "GIFT",
        worldAgeHours = nowHours,
        approval = res.approval,
        respect = res.respect,
        familiarity = res.familiarity,
        state = res.state,
        hostilityCount = res.hostilityCount,
        fedUp = isFedUp,
    })
    local resolvedFeeling = Feeling.Resolve(actorTbl, {
        actorID = actorID,
        targetKey = targetKey,
        approval = res.approval,
        respect = res.respect,
        familiarity = res.familiarity,
        relationshipState = res.state,
        hostilityCount = res.hostilityCount,
        fedUp = isFedUp,
        worldAgeHours = nowHours,
    }, { worldAgeHours = nowHours })

    local replyText = selectReactionText(act, channel, res, args, tostring(args.requestID or itemType), resolvedFeeling, {
        topic = dialogueTopic,
        fedUp = isFedUp,
    })
    local event = {
        requestID = args.requestID,
        actorID = actorID,
        sourceActorID = args.sourceActorID,
        player = player,
        targetKey = targetKey,
        actID = "GIFT",
        itemType = itemType,
        itemID = itemID,
        disposition = eval.disposition,
        channel = channel,
        approval = res.approval,
        respect = res.respect,
        familiarity = res.familiarity,
        state = res.state,
        hostilityCount = res.hostilityCount,
        appliedDelta = res.appliedDelta,
        fedUp = isFedUp,
        reconciled = reconciled,
        isPeaceOffering = args.isPeaceOffering == true,
        feeling = resolvedFeeling and resolvedFeeling.feeling or "calm",
        feelingFamily = resolvedFeeling and resolvedFeeling.feelingFamily or "baseline",
        feelingIntensity = resolvedFeeling and resolvedFeeling.feelingIntensity or "mild",
        secondaryFeeling = resolvedFeeling and resolvedFeeling.secondaryFeeling or nil,
    }
    SocialActRegistry.EmitApplied(event)

    local snap = buildSnapshotFor(actorID, targetKey, fallbackKeys)
    sendResult(player, Server.COMMAND_GIFT_RESULT, {
        requestID = args.requestID,
        actorID = actorID,
        sourceActorID = args.sourceActorID,
        actID = "GIFT",
        itemType = itemType,
        itemID = itemID,
        disposition = eval.disposition,
        accepted = not isBackfire,
        status = isBackfire and "backfire" or status,
        approval = res.approval,
        respect = res.respect,
        familiarity = res.familiarity,
        state = res.state,
        bond = snap and snap.bond or nil,
        topAnchorType = snap and snap.topAnchorType or nil,
        topAnchorTarget = snap and snap.topAnchorTarget or nil,
        memories = snap and snap.memories or nil,
        socialCircle = snap and snap.socialCircle or nil,
        revision = snap and snap.revision or res.revision,
        hostilityCount = res.hostilityCount,
        fedUp = isFedUp,
        reconciled = reconciled,
        feeling = event.feeling,
        feelingFamily = event.feelingFamily,
        feelingIntensity = event.feelingIntensity,
        secondaryFeeling = event.secondaryFeeling,
        responseText = replyText,
    })
    return not isBackfire, event
end

function Server.HandleSocialSnapshot(player, args)
    args = type(args) == "table" and args or {}
    local actorID = tostring(args.actorID or "")
    if actorID == "" then return false, "actor_id_required" end
    local targetKey, fallbackKeys = playerKeyFor(player)
    local snap = buildSnapshotFor(actorID, targetKey, fallbackKeys) or {
        exists = false,
        targetKey = targetKey,
        approval = 0,
        respect = 0,
        familiarity = 0,
        state = "unknown",
        hostilityCount = 0,
        memories = {},
        socialCircle = {},
        revision = 0,
    }
    sendResult(player, Server.COMMAND_SOCIAL_SNAPSHOT_RESULT, {
        requestID = args.requestID,
        actorID = actorID,
        sourceActorID = args.sourceActorID,
        isSnapshot = true,
        exists = snap.exists == true,
        approval = snap.approval,
        respect = snap.respect,
        familiarity = snap.familiarity,
        state = snap.state,
        bond = snap.bond,
        topAnchorType = snap.topAnchorType,
        topAnchorTarget = snap.topAnchorTarget,
        memories = snap.memories,
        socialCircle = snap.socialCircle,
        revision = snap.revision,
        hostilityCount = snap.hostilityCount,
    })
    return true, snap
end

local function onClientCommand(module, command, player, args)
    if module ~= commandModule() then return end
    if command == Server.COMMAND_SOCIAL_ACT then
        Server.HandleSocialAct(player, args)
    elseif command == Server.COMMAND_GIFT_OFFER then
        Server.HandleGiftOffer(player, args)
    elseif command == Server.COMMAND_SOCIAL_SNAPSHOT then
        Server.HandleSocialSnapshot(player, args)
    end
end

if Events and Events.OnClientCommand and Events.OnClientCommand.Add and not Server._commandHook then
    Server._commandHook = true
    Events.OnClientCommand.Add(onClientCommand)
end

return Server
