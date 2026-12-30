-- Summon willingness, contact exchange, reputation, and persuasion fee calculation for ActorRendezvous.
-- Loaded by PsychopatzActorRendezvous.lua; attaches negotiation APIs to PsychopatzCore.ActorRendezvous.

local Graph = require "PsychopatzCore/Actors/PsychopatzRelationshipGraph"

PsychopatzCore = PsychopatzCore or {}
local Rendezvous = PsychopatzCore.ActorRendezvous or {}
PsychopatzCore.ActorRendezvous = Rendezvous
local I = Rendezvous.Internal

local finite = I.finite
local countMap = I.countMap
local repKey = I.repKey

function Rendezvous.RegisterRequirements()
    if Rendezvous._reqsRegistered then return true end
    if Graph and type(Graph.RegisterRequirement) == "function" then
        Graph.RegisterRequirement(Rendezvous.REQUIREMENT_ID, {
            id = Rendezvous.REQUIREMENT_ID,
            label = "Summon to Rendezvous",
            description = "Willingness to detour off current route to meet you at your coordinates.",
            approvalWeight = 0.60,
            respectWeight = 0.40,
            threshold = 0,
            minimumApproval = -35,
        })
        Graph.RegisterRequirement(Rendezvous.CONTACT_REQUIREMENT_ID, {
            id = Rendezvous.CONTACT_REQUIREMENT_ID,
            label = "Share Radio Frequency",
            description = "Willingness to share personal radio frequency as a saved contact.",
            approvalWeight = 0.60,
            respectWeight = 0.40,
            threshold = 5,
            minimumApproval = 0,
        })
        Rendezvous._reqsRegistered = true
        return true
    end
    return false
end

function Rendezvous.EvaluateContactExchange(spec)
    Rendezvous.RegisterRequirements()
    spec = type(spec) == "table" and spec or {}
    local rel = type(spec.relationship) == "table" and spec.relationship or {}
    local approval = finite(rel.approval, 0)
    local respect = finite(rel.respect, 0)
    local familiarity = math.max(0, finite(rel.familiarity, 0))
    local trades = math.max(0, math.floor(finite(spec.completedTrades, 0)))

    if spec.isOwnedCompanion == true then
        return { accepted = true, reason = "owned_companion", approval = approval, respect = respect }
    end
    if approval < 0 then
        return {
            accepted = false,
            reason = (approval <= -25) and "hostile" or "negative_approval",
            approval = approval,
            respect = respect,
        }
    end
    local modifiers = {}
    if familiarity >= 10 then
        modifiers[#modifiers + 1] = { id = "familiarity", label = "Familiarity", value = math.min(15, math.floor(familiarity * 0.5)) }
    end
    if trades > 0 then
        modifiers[#modifiers + 1] = { id = "trade_history", label = "Prior business", value = math.min(18, trades * 8) }
    end
    if spec.nameKnown == true then
        modifiers[#modifiers + 1] = { id = "introduced", label = "Introduced", value = 4 }
    end
    if tonumber(spec.extraBonus) and tonumber(spec.extraBonus) ~= 0 then
        modifiers[#modifiers + 1] = {
            id = "trait_modifier",
            label = tostring(spec.extraBonusLabel or "Temperament"),
            value = tonumber(spec.extraBonus),
        }
    end
    local eval = Graph.Evaluate(approval, respect, Rendezvous.CONTACT_REQUIREMENT_ID, {
        modifiers = modifiers,
    })
    if eval.insideSuccessRegion then
        return {
            accepted = true,
            reason = "accepted",
            score = eval.finalScore,
            threshold = eval.threshold,
            graphEval = eval,
        }
    end
    return {
        accepted = false,
        reason = "low_trust",
        score = eval.finalScore,
        threshold = eval.threshold,
        graphEval = eval,
    }
end

function Rendezvous.GetReputation(actorID, playerKey)
    local key = repKey(actorID, playerKey)
    local rec = Rendezvous._reputation[key]
    if type(rec) ~= "table" then
        return {
            timeWasterCount = 0,
            feeRenegedCount = 0,
            fulfilledCount = 0,
            summonBlockedUntil = 0,
            lastOutcomeAt = 0,
        }
    end
    return {
        timeWasterCount = math.max(0, math.floor(finite(rec.timeWasterCount, 0))),
        feeRenegedCount = math.max(0, math.floor(finite(rec.feeRenegedCount, 0))),
        fulfilledCount = math.max(0, math.floor(finite(rec.fulfilledCount, 0))),
        summonBlockedUntil = math.max(0, finite(rec.summonBlockedUntil, 0)),
        lastOutcomeAt = math.max(0, finite(rec.lastOutcomeAt, 0)),
    }
end

function I.ensureReputation(actorID, playerKey)
    local key = repKey(actorID, playerKey)
    local rec = Rendezvous._reputation[key]
    if type(rec) ~= "table" then
        if countMap(Rendezvous._reputation) >= Rendezvous.MAX_REPUTATION_ENTRIES then
            local oldestKey, oldestAt = nil, math.huge
            for k, v in pairs(Rendezvous._reputation) do
                local t = finite(v and v.lastOutcomeAt, 0)
                if t < oldestAt then oldestAt, oldestKey = t, k end
            end
            if oldestKey then Rendezvous._reputation[oldestKey] = nil end
        end
        rec = {
            timeWasterCount = 0,
            feeRenegedCount = 0,
            fulfilledCount = 0,
            summonBlockedUntil = 0,
            lastOutcomeAt = 0,
        }
        Rendezvous._reputation[key] = rec
    end
    return rec
end

function Rendezvous.CanAcceptVerbalPromise(actorID, playerKey, nowHours)
    local rep = Rendezvous.GetReputation(actorID, playerKey)
    local nowH = finite(nowHours, 0)
    if rep.feeRenegedCount > 0 then
        return false, "fee_reneged_distrust", rep
    end
    if rep.summonBlockedUntil > nowH then
        return false, "time_waster_cooldown", rep
    end
    local pSuffix = "|" .. tostring(playerKey or "player:local")
    for k, rec in pairs(Rendezvous._reputation) do
        if type(rec) == "table" and string.sub(tostring(k), -#pSuffix) == pSuffix
            and (tonumber(rec.feeRenegedCount) or 0) > 0
        then
            return false, "fee_reneged_distrust", rep
        end
    end
    return true, "ok", rep
end

local REFUSAL_FEE_MULTS = {
    low_trust = 1.00,
    too_far = 1.35,
    negative_approval = 1.50,
    time_waster_distrust = 1.75,
    busy_other_player = 1.15,
}

function Rendezvous.ComputePersuasionFee(distTiles, opts)
    opts = type(opts) == "table" and opts or {}
    local currentBid = math.max(0, math.floor(finite(opts.currentHighestBid, 0)))
    if currentBid > 0 then
        local inc = math.max(
            Rendezvous.BID_MIN_INCREMENT_FLAT,
            math.floor((currentBid * Rendezvous.BID_MIN_INCREMENT_RATIO) / 5 + 0.5) * 5
        )
        return currentBid + inc
    end
    local dist = math.max(50, finite(distTiles, 300))
    local scale = finite(opts.priceScale, 1.0)
    if scale <= 0 then scale = 1.0 end
    local reasonMult = REFUSAL_FEE_MULTS[tostring(opts.refusalReason or "low_trust")] or 1.0
    local traitMult = finite(opts.traitMult, 1.0)
    if traitMult <= 0.2 then traitMult = 1.0 end
    local base = math.max(50, 40 + math.sqrt(dist / 35) * 22)
    local raw = base * scale * reasonMult * traitMult
    return math.max(40, math.floor((raw / 5) + 0.5) * 5)
end

function Rendezvous.ComputeMinQuota(distTiles, opts)
    opts = type(opts) == "table" and opts or {}
    local bond = finite(opts.bond, 0)
    local isFriend = opts.isFriend == true or bond >= 20
    if isFriend and opts.forceQuota ~= true then
        return 0
    end
    local dist = math.max(0, finite(distTiles, 0))
    local scale = finite(opts.priceScale, 1.0)
    if scale <= 0 then scale = 1.0 end
    local strikes = math.max(0, math.floor(finite(opts.timeWasterCount, 0)))
    local base = math.max(30, math.floor(20 + math.sqrt(dist / 50) * 10))
    local strikeMult = 1.0 + (strikes * 0.50)
    local raw = base * scale * strikeMult
    return math.max(20, math.floor((raw / 5) + 0.5) * 5)
end

function Rendezvous.EvaluateSummon(spec)
    Rendezvous.RegisterRequirements()
    spec = type(spec) == "table" and spec or {}
    local actorID = tostring(spec.actorID or "")
    local playerKey = tostring(spec.playerKey or "player:local")
    local nowHours = finite(spec.nowHours, 0)
    local distance = math.max(0, finite(spec.distance, 0))
    local maxDetour = finite(spec.maxDetourTiles, Rendezvous.DEFAULT_MAX_DETOUR_TILES)
    local rel = type(spec.relationship) == "table" and spec.relationship or {}
    local approval = finite(rel.approval, 0)
    local respect = finite(rel.respect, 0)
    local familiarity = math.max(0, finite(rel.familiarity, 0))

    if spec.alive == false or spec.retired == true then
        return { accepted = false, reason = "actor_unavailable" }
    end
    if spec.busyReason and tostring(spec.busyReason) ~= "" then
        return { accepted = false, reason = tostring(spec.busyReason) }
    end

    local activeContract = actorID ~= "" and Rendezvous._contracts[actorID] or nil
    if type(activeContract) == "table"
        and (activeContract.state == "en_route" or activeContract.state == "waiting")
    then
        local ownerKey = tostring(activeContract.playerKey or "")
        if ownerKey ~= "" and ownerKey ~= playerKey then
            return {
                accepted = false,
                reason = "busy_other_player",
                ownerPlayerKey = ownerKey,
            }
        end
        if ownerKey == playerKey and spec.allowSamePlayerResummon ~= true then
            return {
                accepted = false,
                reason = "already_en_route",
                contractID = activeContract.contractID,
            }
        end
    end

    if spec.enforceWillingness == false then
        return {
            accepted = true,
            reason = "sandbox_always_accept",
            approval = approval,
            respect = respect,
            distance = distance,
        }
    end

    local rep = Rendezvous.GetReputation(actorID, playerKey)
    if rep.summonBlockedUntil > nowHours then
        return {
            accepted = false,
            reason = "time_waster_cooldown",
            blockedRemainingHours = math.ceil((rep.summonBlockedUntil - nowHours) * 10) / 10,
            timeWasterCount = rep.timeWasterCount,
        }
    end
    if maxDetour > 0 and distance > maxDetour then
        return {
            accepted = false,
            reason = "too_far",
            distance = distance,
            maxDetourTiles = maxDetour,
        }
    end

    if spec.isOwnedCompanion == true then
        local mutinyFloor = finite(spec.mutinyApprovalFloor, -50)
        if approval <= mutinyFloor then
            return { accepted = false, reason = "low_trust", approval = approval }
        end
        return {
            accepted = true,
            reason = "companion_obeyed",
            approval = approval,
            respect = respect,
            distance = distance,
        }
    end

    if approval < 0 then
        return {
            accepted = false,
            reason = (approval <= -35) and "hostile" or "negative_approval",
            approval = approval,
            respect = respect,
            distance = distance,
        }
    end

    local modifiers = {}
    local famBonus = math.min(10, math.floor(familiarity * 0.12))
    if famBonus > 0 then
        modifiers[#modifiers + 1] = { id = "familiarity", label = "Familiarity", value = famBonus }
    end
    if rep.fulfilledCount > 0 then
        local dealBonus = math.min(16, rep.fulfilledCount * 4)
        modifiers[#modifiers + 1] = { id = "good_customer", label = "Reliable customer", value = dealBonus }
    end
    local baseOpenness = finite(spec.baseOpenness, 12)
    if baseOpenness ~= 0 then
        modifiers[#modifiers + 1] = { id = "openness", label = "Open to business", value = baseOpenness }
    end
    local distPenalty = -math.min(10, math.floor((distance / 400) * 2))
    if distPenalty < 0 then
        modifiers[#modifiers + 1] = { id = "detour_distance", label = "Detour distance", value = distPenalty }
    end
    if spec.isEnRoute == true then
        modifiers[#modifiers + 1] = {
            id = "already_en_route",
            label = "Off active route",
            value = -Rendezvous.EN_ROUTE_PENALTY,
        }
    end
    if rep.timeWasterCount > 0 then
        modifiers[#modifiers + 1] = {
            id = "time_waster_history",
            label = "Past wasted trips",
            value = -(rep.timeWasterCount * Rendezvous.STRIKE_PENALTY),
        }
    end
    if spec.hasTimeWasterRumor == true then
        modifiers[#modifiers + 1] = {
            id = "time_waster_rumor",
            label = "Bad road reputation",
            value = -Rendezvous.RUMOR_PENALTY,
        }
    end
    if tonumber(spec.extraBonus) and tonumber(spec.extraBonus) ~= 0 then
        modifiers[#modifiers + 1] = {
            id = "domain_modifier",
            label = tostring(spec.extraBonusLabel or "Context"),
            value = tonumber(spec.extraBonus),
        }
    end

    local eval = Graph.Evaluate(approval, respect, Rendezvous.REQUIREMENT_ID, {
        modifiers = modifiers,
    })
    if eval.insideSuccessRegion then
        return {
            accepted = true,
            reason = "accepted",
            score = eval.finalScore,
            threshold = eval.threshold,
            margin = eval.margin,
            modifiers = eval.modifiers,
            graphEval = eval,
        }
    end

    local refuseReason = "low_trust"
    if approval <= -35 then
        refuseReason = "hostile"
    elseif rep.timeWasterCount > 0 or spec.hasTimeWasterRumor == true then
        refuseReason = "time_waster_distrust"
    elseif distPenalty <= -16 then
        refuseReason = "too_far"
    end
    return {
        accepted = false,
        reason = refuseReason,
        score = eval.finalScore,
        threshold = eval.threshold,
        margin = eval.margin,
        modifiers = eval.modifiers,
        graphEval = eval,
    }
end

return Rendezvous
