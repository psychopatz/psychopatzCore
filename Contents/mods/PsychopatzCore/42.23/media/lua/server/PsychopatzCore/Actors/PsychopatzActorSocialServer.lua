-- Server-authoritative portable social act & gift handler.
-- Shared by ProjectHoomans and DynamicTrading (DTAbstract & DTLive) over
-- PsychopatzCore.Transport. Applies deltas via SocialActRegistry +
-- ActorSocialAuthority, selects transit-aware Dialogue reactions, wraps signal
-- flavor via Channel.WrapDelivery, and emits SocialActRegistry.EmitApplied.
-- Kahlua2-safe Lua 5.1.

require "PsychopatzCore/00_PsychopatzCore_Init"

local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
if not RuntimeRole.HasServerAuthority() then return end

local SocialActRegistry = require "PsychopatzCore/ConvoEngine/Social/SocialActRegistry"
local SocialConsequences = require "PsychopatzCore/Actors/PsychopatzSocialConsequences"
local SocialApology = require "PsychopatzCore/Actors/PsychopatzSocialApology"
local Channel = require "PsychopatzCore/Conversation/PsychopatzConversationChannel"
local Feeling = require "PsychopatzCore/Actors/PsychopatzFeeling"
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
Server.Internal = Server.Internal or {}

require "PsychopatzCore/Actors/PsychopatzActorSocialServer_Replies"
require "PsychopatzCore/Actors/PsychopatzActorSocialServer_Gifts"

local I = Server.Internal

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
        local blockedText = I.selectReactionText(act, channel, { approval = 0, hostilityCount = 0 }, args, args.requestID)
        I.sendResult(player, Server.COMMAND_SOCIAL_RESULT, {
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

    local nowHours = I.worldAgeHours()
    local targetKey, fallbackKeys = I.playerKeyFor(player)
    local actorTbl = I.resolveActorTable(actorID)
    local socialTbl = I.resolveSocialTable(actorID)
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

    local ok, status, res = I.resolveAndMutate(actorID, targetKey, {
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
    local replyText, fedUp, annoyed = I.selectReactionText(act, channel, res, args, seed, resolvedFeeling, {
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
        replyText = I.selectReactionText(act, channel, res, args, seed .. ":aggro", resolvedFeeling, {
            fedUp = true,
            aggro = true,
        })
    elseif fedUp and not event.fedUp then
        escalationExit = escalationExit or Channel.GetEscalationExit(channel)
        event.fedUp = true
        event.shouldClose = true
        event.escalationExit = escalationExit
        event.escalationAction = escalationAction or "walk_away"
        replyText = I.selectReactionText(act, channel, res, args, seed .. ":fedup", resolvedFeeling, {
            fedUp = true,
        })
    else
        event.escalationAction = escalationAction
    end

    local snap = I.buildSnapshotFor(actorID, targetKey, fallbackKeys)
    I.sendResult(player, Server.COMMAND_SOCIAL_RESULT, {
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

function Server.HandleSocialSnapshot(player, args)
    args = type(args) == "table" and args or {}
    local actorID = tostring(args.actorID or "")
    if actorID == "" then return false, "actor_id_required" end
    local targetKey, fallbackKeys = I.playerKeyFor(player)
    local snap = I.buildSnapshotFor(actorID, targetKey, fallbackKeys) or {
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
    I.sendResult(player, Server.COMMAND_SOCIAL_SNAPSHOT_RESULT, {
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
    if module ~= I.commandModule() then return end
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
