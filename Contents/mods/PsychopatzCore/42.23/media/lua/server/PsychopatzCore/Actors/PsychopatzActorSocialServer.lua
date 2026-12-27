-- Server-authoritative portable social act & gift handler.
-- Shared by ProjectHoomans and DynamicTrading (DTAbstract & DTLive) over
-- PsychopatzCore.Transport. Applies deltas via SocialActRegistry +
-- ActorSocialAuthority, selects transit-aware Dialogue reactions, wraps signal
-- flavor via Channel.WrapDelivery, and emits SocialActRegistry.EmitApplied.
-- Kahlua2-safe Lua 5.1.

require "PsychopatzCore/00_PsychopatzCore_Init"

local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
if not RuntimeRole.HasServerAuthority() then return end

local Transport = require "PsychopatzCore/Runtime/PC_Transport"
local SocialActRegistry = require "PsychopatzCore/ConvoEngine/Social/SocialActRegistry"
local SocialAuthority = require "PsychopatzCore/Actors/PsychopatzActorSocialAuthority"
local GiftService = require "PsychopatzCore/Actors/PsychopatzActorGiftService"
local Channel = require "PsychopatzCore/Conversation/PsychopatzConversationChannel"
local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
local Feeling = require "PsychopatzCore/Actors/PsychopatzFeeling"
local Personality = require "PsychopatzCore/Actors/PsychopatzActorPersonality"
require "PsychopatzCore/Dialogue/Social/social_acts"
require "PsychopatzCore/Dialogue/Social/feeling_openers"
require "PsychopatzCore/Dialogue/Social/social_acts_emotional"

PsychopatzCore.ActorSocialServer = PsychopatzCore.ActorSocialServer or {}
local Server = PsychopatzCore.ActorSocialServer

Server.COMMAND_SOCIAL_ACT = "ActorSocialActRequest"
Server.COMMAND_SOCIAL_RESULT = "ActorSocialActResult"
Server.COMMAND_GIFT_OFFER = "ActorGiftOfferRequest"
Server.COMMAND_GIFT_RESULT = "ActorGiftOfferResult"
Server.COMMAND_SOCIAL_SNAPSHOT = "ActorSocialSnapshotRequest"
Server.COMMAND_SOCIAL_SNAPSHOT_RESULT = "ActorSocialSnapshotResult"
Server.FallbackSocial = Server.FallbackSocial or {}

local FALLBACK_REPLIES = {
    INSULT = {
        radio = "Watch your mouth over the airwaves, stranger.",
        radio_fed_up = "That's it. You're done on this frequency. *click*",
        in_person = "Watch how you talk to me.",
        in_person_fed_up = "I'm done listening to you. We're through here.",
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
            topic = aggro and "aggro" or nil,
            traits = args and args.traits or nil,
        }
        if type(resolvedFeeling) == "table" then
            Feeling.ApplyToDialogueContext(dlgCtx, resolvedFeeling)
        end
        local actorTbl = resolveActorTable(args.actorID)
        if type(Personality.ApplyToDialogueContext) == "function" then
            Personality.ApplyToDialogueContext(dlgCtx, actorTbl)
        end
        text = Dialogue.Select(poolID, dlgCtx, nil, seed)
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
    local ok, status, res = resolveAndMutate(actorID, targetKey, {
        eventID = args.requestID,
        worldAgeHours = nowHours,
        memoryType = act.memoryType,
        approvalDelta = act.approvalDelta,
        respectDelta = act.respectDelta,
        familiarityDelta = act.familiarityDelta,
        moraleDelta = act.moraleDelta,
        hostilityDelta = act.hostilityDelta,
        resetsHostility = act.resetsHostility,
        cooldownHours = act.cooldownHours,
        saturationMax = act.saturationMax,
    })
    if not ok then
        return false, status
    end

    local actorTbl = resolveActorTable(actorID)
    local preThreshold = tonumber(act.escalationThreshold) or 0
    local preHostility = tonumber(res and res.hostilityCount) or 0
    local preFedUp = preThreshold > 0 and preHostility >= preThreshold
    Feeling.RecordStimulus(actorTbl, targetKey, {
        actID = act.id,
        worldAgeHours = nowHours,
        approval = res.approval,
        respect = res.respect,
        familiarity = res.familiarity,
        state = res.state,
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
        hostilityCount = preHostility,
        fedUp = preFedUp,
        patienceLevel = args.patienceLevel,
        worldAgeHours = nowHours,
    }, { worldAgeHours = nowHours })

    local seed = tostring(args.requestID or actorID) .. ":" .. tostring(act.id) .. ":" .. tostring(preHostility)
    local replyText, fedUp, annoyed = selectReactionText(act, channel, res, args, seed, resolvedFeeling)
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

function Server.HandleGiftOffer(player, args)
    args = type(args) == "table" and args or {}
    local actorID = tostring(args.actorID or "")
    local itemType = tostring(args.itemType or "")
    if actorID == "" or itemType == "" then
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
            accepted = false,
            reason = "physical_gift_unavailable",
            responseText = blockedText,
        })
        return false, "physical_gift_unavailable"
    end

    local eval = GiftService.EvaluateDisposition(itemType, args.actorProfile)
    local targetKey, fallbackKeys = playerKeyFor(player)
    local ok, status, res = resolveAndMutate(actorID, targetKey, {
        eventID = args.requestID,
        worldAgeHours = worldAgeHours(),
        memoryType = "social_gift",
        approvalDelta = eval.approvalDelta,
        respectDelta = eval.respectDelta,
        familiarityDelta = eval.familiarityDelta,
        moraleDelta = eval.moraleDelta,
        cooldownHours = act.cooldownHours,
        saturationMax = act.saturationMax,
    })
    if not ok then return false, status end

    local replyText = selectReactionText(act, channel, res, args, tostring(args.requestID or itemType))
    local event = {
        requestID = args.requestID,
        actorID = actorID,
        sourceActorID = args.sourceActorID,
        targetKey = targetKey,
        actID = "GIFT",
        itemType = itemType,
        disposition = eval.disposition,
        channel = channel,
        approval = res.approval,
        respect = res.respect,
        familiarity = res.familiarity,
        state = res.state,
        hostilityCount = res.hostilityCount,
        appliedDelta = res.appliedDelta,
    }
    SocialActRegistry.EmitApplied(event)

    local snap = buildSnapshotFor(actorID, targetKey, fallbackKeys)
    sendResult(player, Server.COMMAND_GIFT_RESULT, {
        requestID = args.requestID,
        actorID = actorID,
        sourceActorID = args.sourceActorID,
        itemType = itemType,
        disposition = eval.disposition,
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
        responseText = replyText,
    })
    return true, event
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
