-- Reusable Core Actor Rendezvous Summon & Fulfillment Contract Engine.
--
-- Shared across DynamicTrading (DTAbstract + DTLive), ProjectHoomans, and any
-- future addon mod so summoning, refusal, arrival waiting, polite early cancel,
-- and "wasted my time" reputation consequences run through ONE authoritative
-- Core contract (zero split systems, zero OnTick polling loops).
--
-- Core never moves actors directly: it evaluates willingness via Core's
-- RelationshipGraph, tracks active contracts, provides IsActorHeld(), and
-- invokes mod-supplied outcome callbacks when contracts fulfill or expire.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort).

local Graph = require "PsychopatzCore/Actors/PsychopatzRelationshipGraph"
local PCUtil = require "PsychopatzCore/Collections/PC_Util"

PsychopatzCore = PsychopatzCore or {}
local Rendezvous = PsychopatzCore.ActorRendezvous or {}
PsychopatzCore.ActorRendezvous = Rendezvous

Rendezvous.SCHEMA_VERSION = 1
Rendezvous.REQUIREMENT_ID = "rendezvous_summon"
Rendezvous.CONTACT_REQUIREMENT_ID = "radio_contact_exchange"
Rendezvous.MAX_ACTIVE_CONTRACTS = 32
Rendezvous.MAX_REPUTATION_ENTRIES = 128
Rendezvous.DEFAULT_WAIT_HOURS = 3.0
Rendezvous.DEFAULT_MAX_DETOUR_TILES = 0
Rendezvous.STRIKE_PENALTY = 22
Rendezvous.RUMOR_PENALTY = 15
Rendezvous.EN_ROUTE_PENALTY = 8
Rendezvous.STRIKE_COOLDOWN_HOURS = 24
-- Anti-cheese mid-route interception thresholds (yard-edge / short-hop proof)
Rendezvous.INTERCEPT_MIN_DETOUR_TILES = 150
Rendezvous.INTERCEPT_MIN_SAVED_TILES = 85
Rendezvous.INTERCEPT_MIN_SAVED_RATIO = 0.25
Rendezvous.INTERCEPT_MIN_QUOTA_RATIO = 0.35
Rendezvous.INTERCEPT_MIN_QUOTA_FLOOR = 20
-- Cash-on-Arrival Persuasion & MP Highest-Bidder Auction guardrails
Rendezvous.BID_LOCK_DISTANCE = 100
Rendezvous.BID_WINDOW_SECONDS = 25
Rendezvous.MAX_OUTBIDS_PER_JOURNEY = 3
Rendezvous.BID_MIN_INCREMENT_RATIO = 0.15
Rendezvous.BID_MIN_INCREMENT_FLAT = 20
Rendezvous.BID_MAX_STEP_MULT = 3.0
Rendezvous.BID_COOLDOWN_SECONDS = 5
Rendezvous.INTEL_PIN_HOURS = 5.0

Rendezvous._contracts = Rendezvous._contracts or {}
Rendezvous._reputation = Rendezvous._reputation or {}
Rendezvous._listeners = Rendezvous._listeners or {}
Rendezvous._lastBidAtSec = Rendezvous._lastBidAtSec or {}
Rendezvous._serial = tonumber(Rendezvous._serial) or 0

local clamp = PCUtil.clamp

local function finite(v, fallback)
    local n = tonumber(v)
    if n == nil or n ~= n or n == math.huge or n == -math.huge then
        return fallback or 0
    end
    return n
end

local function countMap(tbl)
    local n = 0
    for _ in pairs(tbl) do n = n + 1 end
    return n
end

local function repKey(actorID, playerKey)
    return tostring(actorID or "") .. "|" .. tostring(playerKey or "player:local")
end

local function sortContractByStart(a, b)
    return (tonumber(a.startedAtHours) or 0) < (tonumber(b.startedAtHours) or 0)
end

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

-- Relationship-gated radio contact exchange evaluator (prevents contact hoarding
-- from hostile or completely unacquainted strangers; shared across DT and PH).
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

local function ensureReputation(actorID, playerKey)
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

-- Checks whether a player's verbal Cash-on-Arrival / Wanted-Item promise is
-- trusted (blocks chronic scammers who previously reneged on a promised fee).
function Rendezvous.CanAcceptVerbalPromise(actorID, playerKey, nowHours)
    local rep = Rendezvous.GetReputation(actorID, playerKey)
    local nowH = finite(nowHours, 0)
    if rep.feeRenegedCount > 0 then
        return false, "fee_reneged_distrust", rep
    end
    if rep.summonBlockedUntil > nowH then
        return false, "time_waster_cooldown", rep
    end
    -- Also check global reneged reputation across any actor for this player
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

-- Computes starting Cash-on-Arrival detour persuasion fee (or min MP outbid).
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

-- Evaluates whether an actor accepts a radio rendezvous summon.
-- Works uniformly for traders (DTAbstract + DTLive) and companions/factions (ProjectHoomans).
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

    -- MP exclusive rendezvous lease check: never let Player B hijack a trader
    -- or NPC who is already en route to or waiting for Player A.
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

    -- Companion/owned-squad policy: obeys unless severely mutinous (still reuses
    -- busyReason / alive checks above so there is zero split logic).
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

    -- Negative approval (< 0) straight-up declines a detour request so players
    -- must mend fences first when willingness gating is enabled.
    if approval < 0 then
        return {
            accepted = false,
            reason = (approval <= -35) and "hostile" or "negative_approval",
            approval = approval,
            respect = respect,
            distance = distance,
        }
    end

    -- Build RelationshipGraph context modifiers for non-owned actors (traders,
    -- neutral contacts, future mod factions).
    local modifiers = {}
    -- Friendly familiarity & prior fulfilled deals warm up willingness
    local famBonus = math.min(10, math.floor(familiarity * 0.12))
    if famBonus > 0 then
        modifiers[#modifiers + 1] = { id = "familiarity", label = "Familiarity", value = famBonus }
    end
    if rep.fulfilledCount > 0 then
        local dealBonus = math.min(16, rep.fulfilledCount * 4)
        modifiers[#modifiers + 1] = { id = "good_customer", label = "Reliable customer", value = dealBonus }
    end
    -- Base baseline bonus so neutral strangers nearby (<= 350 tiles) accept cleanly
    -- while distant or en-route strangers require decent rapport or prior deals.
    local baseOpenness = finite(spec.baseOpenness, 12)
    if baseOpenness ~= 0 then
        modifiers[#modifiers + 1] = { id = "openness", label = "Open to business", value = baseOpenness }
    end
    -- Smooth, bounded distance scaling so distant players aren't artificially
    -- blocked by a hard cutoff (cost/ETA scales with distance instead).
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

function Rendezvous.SubscribeOutcomes(listenerID, fn)
    local id = tostring(listenerID or "")
    if id == "" or type(fn) ~= "function" then return false end
    Rendezvous._listeners[id] = fn
    return true
end

function Rendezvous.UnsubscribeOutcomes(listenerID)
    Rendezvous._listeners[tostring(listenerID or "")] = nil
    return true
end

local function emitOutcome(outcomeKind, contract, details)
    for _, fn in pairs(Rendezvous._listeners) do
        if type(fn) == "function" then
            pcall(fn, outcomeKind, contract, details)
        end
    end
end

function Rendezvous.StartContract(spec)
    if type(spec) ~= "table" then return nil, "contract_spec_required" end
    local actorID = tostring(spec.actorID or "")
    if actorID == "" then return nil, "actor_id_required" end
    local reqPlayerKey = tostring(spec.playerKey or "player:local")
    local existing = Rendezvous._contracts[actorID]
    if type(existing) == "table"
        and (existing.state == "en_route" or existing.state == "waiting")
        and tostring(existing.playerKey or "") ~= reqPlayerKey
        and spec.force ~= true
    then
        return nil, "busy_other_player"
    end

    if not Rendezvous._contracts[actorID]
        and countMap(Rendezvous._contracts) >= Rendezvous.MAX_ACTIVE_CONTRACTS
    then
        local list = {}
        for _, c in pairs(Rendezvous._contracts) do list[#list + 1] = c end
        PCUtil.sort(list, sortContractByStart)
        if list[1] then Rendezvous._contracts[list[1].actorID] = nil end
    end

    Rendezvous._serial = (tonumber(Rendezvous._serial) or 0) + 1
    local nowHours = finite(spec.nowHours, 0)
    local dist = math.max(0, finite(spec.detourDistance or spec.distance, 0))
    local contract = {
        schemaVersion = Rendezvous.SCHEMA_VERSION,
        contractID = tostring(spec.contractID or ("rv:" .. actorID .. ":" .. tostring(Rendezvous._serial))),
        actorID = actorID,
        targetID = tostring(spec.targetID or actorID),
        playerKey = tostring(spec.playerKey or "player:local"),
        playerName = spec.playerName and tostring(spec.playerName) or nil,
        domain = tostring(spec.domain or "core"),
        destination = type(spec.destination) == "table" and {
            x = finite(spec.destination.x, 0),
            y = finite(spec.destination.y, 0),
            z = finite(spec.destination.z, 0),
        } or nil,
        detourDistance = dist,
        startedAtHours = nowHours,
        waitDurationHours = math.max(0.25, finite(spec.waitDurationHours, Rendezvous.DEFAULT_WAIT_HOURS)),
        waitUntilHours = nil,
        state = "en_route",
        fulfilledValue = 0,
        minExpectedValue = math.max(0, finite(spec.minExpectedValue, 0)),
        promisedFee = math.max(0, math.floor(finite(spec.promisedFee, 0))),
        originalPromisedFee = math.max(0, math.floor(finite(spec.promisedFee, 0))),
        promisedItemSelector = spec.promisedItemSelector and tostring(spec.promisedItemSelector) or nil,
        promisedItemLabel = spec.promisedItemLabel and tostring(spec.promisedItemLabel) or nil,
        feePaid = (math.max(0, math.floor(finite(spec.promisedFee, 0))) <= 0 and not spec.promisedItemSelector),
        outbidCount = math.max(0, math.floor(finite(spec.outbidCount, 0))),
        runnerUp = type(spec.runnerUp) == "table" and spec.runnerUp or nil,
        pendingOutbid = nil,
        playerMet = false,
        approachNotified = false,
        arrivalNotified = false,
    }
    Rendezvous._contracts[actorID] = contract
    return contract
end

function Rendezvous.GetContract(actorID)
    return Rendezvous._contracts[tostring(actorID or "")]
end

function Rendezvous.FindContractByTarget(targetID)
    local want = tostring(targetID or "")
    if want == "" then return nil end
    if Rendezvous._contracts[want] then return Rendezvous._contracts[want] end
    for _, c in pairs(Rendezvous._contracts) do
        if c.targetID == want then return c end
    end
    return nil
end

function Rendezvous.IsSummoner(actorOrTargetID, playerKey)
    local contract = Rendezvous.FindContractByTarget(actorOrTargetID)
    if not contract then return false end
    local want = tostring(playerKey or "player:local")
    local owner = tostring(contract.playerKey or "player:local")
    if owner == want then return true end
    if owner == "player:local" or want == "player:local" then
        return true
    end
    return false
end

-- Pure 4-layer anti-cheese mid-route intercept quota evaluator.
-- Returns { qualified, newQuota, originalQuota, savedDistance, savedRatio, walkedRatio, reduced }.
function Rendezvous.EvaluateInterceptQuota(originalQuota, detourDistance, remainingDistance)
    local origQ = math.max(0, math.floor(finite(originalQuota, 0)))
    local detour = math.max(0, finite(detourDistance, 0))
    local remaining = math.max(0, finite(remainingDistance, 0))
    local saved = math.min(detour, remaining)
    local savedRatio = detour > 0 and clamp(saved / detour, 0, 1) or 0
    local walkedRatio = clamp(1 - savedRatio, 0, 1)
    local qualified = detour >= Rendezvous.INTERCEPT_MIN_DETOUR_TILES
        and saved >= Rendezvous.INTERCEPT_MIN_SAVED_TILES
        and savedRatio >= Rendezvous.INTERCEPT_MIN_SAVED_RATIO
    if not qualified then
        return {
            qualified = false,
            newQuota = origQ,
            originalQuota = origQ,
            savedDistance = math.floor(saved + 0.5),
            savedRatio = savedRatio,
            walkedRatio = walkedRatio,
            reduced = false,
        }
    end
    if origQ <= 0 then
        return {
            qualified = true,
            newQuota = 0,
            originalQuota = 0,
            savedDistance = math.floor(saved + 0.5),
            savedRatio = savedRatio,
            walkedRatio = walkedRatio,
            reduced = false,
        }
    end
    local effRatio = math.max(Rendezvous.INTERCEPT_MIN_QUOTA_RATIO, walkedRatio)
    local scaled = math.floor((origQ * effRatio) / 5 + 0.5) * 5
    local floorVal = math.min(origQ, Rendezvous.INTERCEPT_MIN_QUOTA_FLOOR)
    local newQ = math.max(floorVal, math.min(origQ, scaled))
    return {
        qualified = true,
        newQuota = newQ,
        originalQuota = origQ,
        savedDistance = math.floor(saved + 0.5),
        savedRatio = savedRatio,
        walkedRatio = walkedRatio,
        reduced = newQ < origQ,
    }
end

function Rendezvous.MarkArrived(actorOrTargetID, nowHours, opts)
    local contract = Rendezvous.FindContractByTarget(actorOrTargetID)
    if not contract then return nil, "contract_not_found" end
    if contract.state == "waiting" then return contract, "already_waiting" end
    if contract.state ~= "en_route" then return nil, "contract_not_en_route" end
    opts = type(opts) == "table" and opts or {}
    nowHours = finite(nowHours, contract.startedAtHours)
    contract.state = "waiting"
    contract.arrivedAtHours = nowHours
    contract.waitUntilHours = nowHours + contract.waitDurationHours
    if opts.met == true then
        contract.playerMet = true
    end
    local interceptInfo = nil
    if opts.intercepted == true then
        local eval = Rendezvous.EvaluateInterceptQuota(
            contract.minExpectedValue,
            contract.detourDistance,
            opts.remainingDistance
        )
        interceptInfo = eval
        if eval.qualified then
            contract.intercepted = true
            contract.distanceSaved = eval.savedDistance
            contract.originalMinExpectedValue = eval.originalQuota
            contract.minExpectedValue = eval.newQuota
            -- Apply the exact same anti-cheese proportional relief to promised cash fees
            if (tonumber(contract.promisedFee) or 0) > 0 and contract.feePaid ~= true then
                local feeEval = Rendezvous.EvaluateInterceptQuota(
                    contract.promisedFee,
                    contract.detourDistance,
                    opts.remainingDistance
                )
                if feeEval.qualified then
                    contract.originalPromisedFee = feeEval.originalQuota
                    contract.promisedFee = feeEval.newQuota
                end
            end
            if type(opts.interceptPos) == "table"
                and tonumber(opts.interceptPos.x) ~= nil
                and tonumber(opts.interceptPos.y) ~= nil
            then
                contract.destination = {
                    x = finite(opts.interceptPos.x, 0),
                    y = finite(opts.interceptPos.y, 0),
                    z = finite(opts.interceptPos.z, 0),
                }
            end
        end
    end
    emitOutcome("arrived", contract, opts)
    return contract, "waiting", interceptInfo
end

function Rendezvous.MarkPlayerMet(actorOrTargetID)
    local contract = Rendezvous.FindContractByTarget(actorOrTargetID)
    if not contract then return false end
    contract.playerMet = true
    return true
end

-- Records gross trade volume (`buyTotal + sellTotal`) or interaction progress.
-- Pure barter ($200 buy + $200 sell = $400 gross, $0 net cash) counts fully!
function Rendezvous.RecordProgress(actorOrTargetID, grossValue, nowHours, opts)
    local contract = Rendezvous.FindContractByTarget(actorOrTargetID)
    if not contract then return nil, "contract_not_found" end
    if contract.state ~= "en_route" and contract.state ~= "waiting" then
        return contract, contract.state
    end
    contract.playerMet = true
    contract.fulfilledValue = math.max(0, finite(contract.fulfilledValue, 0))
        + math.max(0, finite(grossValue, 0))
    if contract.fulfilledValue >= contract.minExpectedValue then
        local minReq = math.max(0, finite(contract.minExpectedValue, 0))
        local generous = minReq > 0 and contract.fulfilledValue >= math.max(100, minReq * 2)
        contract.state = "fulfilled"
        contract.generous = generous
        contract.resolvedAtHours = finite(nowHours, contract.startedAtHours)
        local rep = ensureReputation(contract.actorID, contract.playerKey)
        rep.fulfilledCount = (tonumber(rep.fulfilledCount) or 0) + 1
        rep.timeWasterCount = math.max(0, (tonumber(rep.timeWasterCount) or 0) - 1)
        rep.summonBlockedUntil = 0
        rep.lastOutcomeAt = contract.resolvedAtHours
        Rendezvous._contracts[contract.actorID] = nil
        local details = {}
        if type(opts) == "table" then
            for k, v in pairs(opts) do details[k] = v end
        end
        details.generous = generous
        details.fulfilledValue = contract.fulfilledValue
        details.minExpectedValue = minReq
        emitOutcome("fulfilled", contract, details)
        return contract, "fulfilled", details
    end
    return contract, "partial", {
        fulfilledValue = contract.fulfilledValue,
        minExpectedValue = math.max(0, finite(contract.minExpectedValue, 0)),
        remaining = math.max(0, math.floor(finite(contract.minExpectedValue, 0) - contract.fulfilledValue)),
    }
end

-- Polite early cancel while EN ROUTE: avoids time-waster strike & lockout!
-- Cancelling AFTER they already arrived & waited without meaningful trade counts as wasted.
function Rendezvous.CancelContract(actorOrTargetID, nowHours, opts)
    local contract = Rendezvous.FindContractByTarget(actorOrTargetID)
    if not contract then return nil, "contract_not_found" end
    nowHours = finite(nowHours, contract.startedAtHours)
    local wasWaiting = contract.state == "waiting"
    if wasWaiting and contract.minExpectedValue > 0
        and contract.fulfilledValue < contract.minExpectedValue
    then
        return Rendezvous.ResolveWasted(contract.actorID, nowHours, {
            reason = contract.playerMet and "insufficient_trade" or "cancelled_after_arrival",
        })
    end
    contract.state = "cancelled"
    contract.resolvedAtHours = nowHours
    Rendezvous._contracts[contract.actorID] = nil
    emitOutcome("cancelled_polite", contract, opts)
    return contract, "cancelled_polite"
end

function Rendezvous.ResolveWasted(actorOrTargetID, nowHours, opts)
    local contract = Rendezvous.FindContractByTarget(actorOrTargetID)
    if not contract then return nil, "contract_not_found" end
    nowHours = finite(nowHours, contract.waitUntilHours or contract.startedAtHours)
    local reason = (type(opts) == "table" and opts.reason)
        or (contract.playerMet and "insufficient_trade" or "no_show")
    local fulfilledVal = math.max(0, finite(contract.fulfilledValue, 0))
    local isPartial = (reason == "insufficient_trade" and fulfilledVal > 0)
    contract.state = "wasted"
    contract.wastedReason = tostring(reason)
    contract.partialShortfall = isPartial
    contract.resolvedAtHours = nowHours

    local rep = ensureReputation(contract.actorID, contract.playerKey)
    if not isPartial then
        rep.timeWasterCount = (tonumber(rep.timeWasterCount) or 0) + 1
        rep.summonBlockedUntil = nowHours + (Rendezvous.STRIKE_COOLDOWN_HOURS * rep.timeWasterCount)
    end
    rep.lastOutcomeAt = nowHours

    Rendezvous._contracts[contract.actorID] = nil
    emitOutcome("wasted", contract, {
        reason = contract.wastedReason,
        partial = isPartial,
        fulfilledValue = fulfilledVal,
        minExpectedValue = math.max(0, finite(contract.minExpectedValue, 0)),
        timeWasterCount = rep.timeWasterCount,
        summonBlockedUntil = rep.summonBlockedUntil,
    })
    return contract, "wasted"
end

-- Reusable distance/strike-scaled minimum business quota for any rendezvous caller.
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

-- Places a Cash-on-Arrival / Wanted-Item persuasion bid or MP outbid.
-- Zero magic remote money deduction: verifies solvency (`spec.playerCash`)
-- and verbal credit (`CanAcceptVerbalPromise`), enforces <= 100-tile lock-in,
-- max 3 route flips, +15%/$20 min increment, 3x max step, and 5s cooldown.
function Rendezvous.PlaceBid(actorOrTargetID, spec)
    spec = type(spec) == "table" and spec or {}
    local actorID = tostring(actorOrTargetID or spec.actorID or "")
    if actorID == "" then return nil, "actor_id_required" end
    local playerKey = tostring(spec.playerKey or "player:local")
    local nowHours = finite(spec.nowHours, 0)
    local nowSec = finite(spec.nowSec, 0)

    local okCredit, creditReason = Rendezvous.CanAcceptVerbalPromise(actorID, playerKey, nowHours)
    if not okCredit then
        return nil, creditReason
    end

    if nowSec > 0 then
        local lastAt = tonumber(Rendezvous._lastBidAtSec[playerKey]) or 0
        if lastAt > 0 and (nowSec - lastAt) < Rendezvous.BID_COOLDOWN_SECONDS then
            return nil, "bid_cooldown"
        end
    end

    local bidAmount = math.max(0, math.floor(finite(spec.bidAmount, 0)))
    local isWantedOffer = spec.promisedItemSelector ~= nil and tostring(spec.promisedItemSelector) ~= ""
    if not isWantedOffer then
        if bidAmount <= 0 then return nil, "bid_amount_required" end
        if spec.playerCash ~= nil and finite(spec.playerCash, 0) < bidAmount then
            return nil, "insufficient_cash_on_hand"
        end
    end

    local existing = Rendezvous.FindContractByTarget(actorID)
    if type(existing) == "table" and existing.state == "waiting" then
        return nil, "already_arrived_locked"
    end

    if type(existing) == "table" and existing.state == "en_route" then
        if tostring(existing.playerKey or "") == playerKey then
            if type(existing.pendingOutbid) == "table" then
                local minCounter = Rendezvous.ComputePersuasionFee(0, { currentHighestBid = existing.pendingOutbid.bidAmount })
                if bidAmount < minCounter then
                    return nil, "bid_too_low", { minNextBid = minCounter }
                end
                local maxCounter = math.max(minCounter, math.floor(existing.pendingOutbid.bidAmount * Rendezvous.BID_MAX_STEP_MULT))
                if bidAmount > maxCounter then
                    return nil, "bid_too_high", { maxBid = maxCounter }
                end
                existing.runnerUp = {
                    playerKey = existing.pendingOutbid.playerKey,
                    playerName = existing.pendingOutbid.playerName,
                    bidAmount = existing.pendingOutbid.bidAmount,
                    destination = existing.pendingOutbid.destination,
                }
                existing.promisedFee = bidAmount
                existing.originalPromisedFee = bidAmount
                existing.feePaid = false
                existing.pendingOutbid = nil
                if nowSec > 0 then Rendezvous._lastBidAtSec[playerKey] = nowSec end
                return {
                    status = "counter_won",
                    contract = existing,
                    bidAmount = bidAmount,
                    outbidChallengerKey = existing.runnerUp.playerKey,
                }, "counter_won"
            end
            return nil, "already_winning_bidder"
        end

        local remaining = finite(spec.remainingDistance, existing.detourDistance)
        if remaining <= Rendezvous.BID_LOCK_DISTANCE then
            return nil, "route_locked_near_destination"
        end
        if (tonumber(existing.outbidCount) or 0) >= Rendezvous.MAX_OUTBIDS_PER_JOURNEY then
            return nil, "outbid_limit_reached"
        end
        local activeFloor = math.max(
            tonumber(existing.promisedFee) or 0,
            tonumber(existing.minExpectedValue) or 0,
            tonumber(existing.pendingOutbid and existing.pendingOutbid.bidAmount) or 0,
            40
        )
        local minNext = Rendezvous.ComputePersuasionFee(0, { currentHighestBid = activeFloor })
        if bidAmount < minNext then
            return nil, "bid_too_low", { minNextBid = minNext, currentBid = activeFloor }
        end
        local maxBid = math.max(minNext, math.floor(activeFloor * Rendezvous.BID_MAX_STEP_MULT))
        if bidAmount > maxBid then
            return nil, "bid_too_high", { maxBid = maxBid }
        end

        if nowSec > 0 then Rendezvous._lastBidAtSec[playerKey] = nowSec end
        local prevOwner = existing.playerKey
        local prevName = existing.playerName
        local prevBid = math.max(tonumber(existing.promisedFee) or 0, tonumber(existing.minExpectedValue) or 0)
        local pending = {
            playerKey = playerKey,
            playerName = spec.playerName and tostring(spec.playerName) or nil,
            bidAmount = bidAmount,
            destination = type(spec.destination) == "table" and {
                x = finite(spec.destination.x, 0),
                y = finite(spec.destination.y, 0),
                z = finite(spec.destination.z, 0),
            } or nil,
            detourDistance = math.max(0, finite(spec.detourDistance, 0)),
            placedAtSec = nowSec,
            expiresAtSec = nowSec + Rendezvous.BID_WINDOW_SECONDS,
        }
        existing.pendingOutbid = pending

        if spec.isMultiplayer ~= true or spec.ownerOnline == false then
            local promoted = Rendezvous.ResolvePendingOutbid(existing.actorID, pending.expiresAtSec, { force = true })
            return {
                status = "accepted",
                rerouted = true,
                contract = promoted,
                bidAmount = bidAmount,
                previousOwnerKey = prevOwner,
                previousOwnerName = prevName,
                previousBid = prevBid,
            }, "accepted"
        end

        local minCounter = Rendezvous.ComputePersuasionFee(0, { currentHighestBid = bidAmount })
        return {
            status = "outbid_pending",
            contract = existing,
            bidAmount = bidAmount,
            notifyOwnerKey = prevOwner,
            minCounterBid = minCounter,
            windowSeconds = Rendezvous.BID_WINDOW_SECONDS,
            expiresAtSec = pending.expiresAtSec,
        }, "outbid_pending"
    end

    local minAsk = math.max(0, math.floor(finite(spec.minAsk, 0)))
    if not isWantedOffer and minAsk > 0 and bidAmount < minAsk then
        return nil, "bid_too_low", { minNextBid = minAsk }
    end
    if nowSec > 0 then Rendezvous._lastBidAtSec[playerKey] = nowSec end
    return {
        status = "accepted",
        rerouted = false,
        bidAmount = bidAmount,
        promisedItemSelector = isWantedOffer and tostring(spec.promisedItemSelector) or nil,
        promisedItemLabel = isWantedOffer and tostring(spec.promisedItemLabel or spec.promisedItemSelector) or nil,
    }, "accepted"
end

function Rendezvous.ResolvePendingOutbid(actorOrTargetID, nowSec, opts)
    opts = type(opts) == "table" and opts or {}
    local contract = Rendezvous.FindContractByTarget(actorOrTargetID)
    if not contract or type(contract.pendingOutbid) ~= "table" then
        return nil, "no_pending_outbid"
    end
    local pending = contract.pendingOutbid
    nowSec = finite(nowSec, 0)
    if opts.force ~= true and opts.declined ~= true and nowSec < (tonumber(pending.expiresAtSec) or 0) then
        return nil, "window_still_open"
    end
    contract.runnerUp = {
        playerKey = contract.playerKey,
        playerName = contract.playerName,
        bidAmount = math.max(tonumber(contract.promisedFee) or 0, tonumber(contract.minExpectedValue) or 0),
        destination = contract.destination,
    }
    contract.playerKey = pending.playerKey
    contract.playerName = pending.playerName
    contract.promisedFee = pending.bidAmount
    contract.originalPromisedFee = pending.bidAmount
    contract.minExpectedValue = 0
    contract.feePaid = false
    contract.destination = pending.destination or contract.destination
    if pending.detourDistance and pending.detourDistance > 0 then
        contract.detourDistance = pending.detourDistance
    end
    contract.outbidCount = (tonumber(contract.outbidCount) or 0) + 1
    contract.pendingOutbid = nil
    emitOutcome("outbid_promoted", contract, { runnerUp = contract.runnerUp })
    return contract, "promoted"
end

function Rendezvous.SettlePromisedFee(actorOrTargetID, nowHours, opts)
    local contract = Rendezvous.FindContractByTarget(actorOrTargetID)
    if not contract then return nil, "contract_not_found" end
    contract.feePaid = true
    contract.playerMet = true
    local paidFee = math.max(0, math.floor(finite(contract.promisedFee, 0)))
    contract.state = "fulfilled"
    contract.resolvedAtHours = finite(nowHours, contract.startedAtHours)
    local rep = ensureReputation(contract.actorID, contract.playerKey)
    rep.fulfilledCount = (tonumber(rep.fulfilledCount) or 0) + 1
    rep.timeWasterCount = math.max(0, (tonumber(rep.timeWasterCount) or 0) - 1)
    rep.feeRenegedCount = math.max(0, (tonumber(rep.feeRenegedCount) or 0) - 1)
    rep.summonBlockedUntil = 0
    rep.lastOutcomeAt = contract.resolvedAtHours
    Rendezvous._contracts[contract.actorID] = nil
    local details = {}
    if type(opts) == "table" then
        for k, v in pairs(opts) do details[k] = v end
    end
    details.feeSettled = true
    details.paidFee = paidFee
    details.approvalDelta = 8
    details.respectDelta = 4
    emitOutcome("fulfilled", contract, details)
    return contract, "fee_settled", details
end

function Rendezvous.ResolveFeeReneged(actorOrTargetID, nowHours, opts)
    local contract = Rendezvous.FindContractByTarget(actorOrTargetID)
    if not contract then return nil, "contract_not_found" end
    nowHours = finite(nowHours, contract.waitUntilHours or contract.startedAtHours)
    contract.state = "wasted"
    contract.wastedReason = "fee_reneged"
    contract.resolvedAtHours = nowHours
    local rep = ensureReputation(contract.actorID, contract.playerKey)
    rep.feeRenegedCount = (tonumber(rep.feeRenegedCount) or 0) + 1
    rep.timeWasterCount = (tonumber(rep.timeWasterCount) or 0) + 2
    rep.summonBlockedUntil = nowHours + (Rendezvous.STRIKE_COOLDOWN_HOURS * math.max(2, rep.timeWasterCount))
    rep.lastOutcomeAt = nowHours
    Rendezvous._contracts[contract.actorID] = nil
    emitOutcome("wasted", contract, {
        reason = "fee_reneged",
        partial = false,
        promisedFee = math.max(0, math.floor(finite(contract.promisedFee, 0))),
        approvalDelta = -15,
        respectDelta = -10,
        timeWasterCount = rep.timeWasterCount,
        feeRenegedCount = rep.feeRenegedCount,
        summonBlockedUntil = rep.summonBlockedUntil,
    })
    return contract, "fee_reneged"
end

function Rendezvous.FallbackOnDisconnect(actorOrTargetID, disconnectedPlayerKey, nowHours)
    local contract = Rendezvous.FindContractByTarget(actorOrTargetID)
    if not contract or contract.state ~= "en_route" then return nil, "not_en_route" end
    if tostring(contract.playerKey or "") ~= tostring(disconnectedPlayerKey or "") then
        return nil, "not_owner"
    end
    if type(contract.runnerUp) == "table" and contract.runnerUp.playerKey then
        local ru = contract.runnerUp
        contract.runnerUp = nil
        contract.playerKey = ru.playerKey
        contract.playerName = ru.playerName
        contract.promisedFee = math.max(0, math.floor(finite(ru.bidAmount, 0)))
        contract.originalPromisedFee = contract.promisedFee
        contract.destination = ru.destination or contract.destination
        contract.pendingOutbid = nil
        emitOutcome("runner_up_promoted", contract, { disconnected = disconnectedPlayerKey })
        return contract, "runner_up_promoted"
    end
    return Rendezvous.CancelContract(contract.actorID, nowHours, { reason = "bidder_disconnected" })
end

-- Reusable live contract progress summary for UIs (TradeWindow, HUD, dialogue).
function Rendezvous.GetContractProgress(actorOrTargetID)
    local contract = Rendezvous.FindContractByTarget(actorOrTargetID)
    if not contract then return nil end
    local required = math.max(0, math.floor(finite(contract.minExpectedValue, 0)))
    local fulfilled = math.max(0, math.floor(finite(contract.fulfilledValue, 0)))
    local remaining = math.max(0, required - fulfilled)
    local promisedFee = math.max(0, math.floor(finite(contract.promisedFee, 0)))
    local needsFee = (promisedFee > 0 or contract.promisedItemSelector ~= nil) and contract.feePaid ~= true
    return {
        active = contract.state == "en_route" or contract.state == "waiting",
        state = tostring(contract.state or ""),
        required = required,
        fulfilled = fulfilled,
        remaining = remaining,
        met = (not needsFee) and (required <= 0 or fulfilled >= required),
        intercepted = contract.intercepted == true,
        distanceSaved = tonumber(contract.distanceSaved) or 0,
        promisedFee = promisedFee,
        originalPromisedFee = math.max(0, math.floor(finite(contract.originalPromisedFee, promisedFee))),
        promisedItemSelector = contract.promisedItemSelector,
        promisedItemLabel = contract.promisedItemLabel,
        feePaid = contract.feePaid == true,
        needsFeeSettlement = needsFee,
        outbidCount = tonumber(contract.outbidCount) or 0,
        pendingOutbid = contract.pendingOutbid,
    }
end

-- Called when a player finishes talking/browsing a waiting trader and closes
-- without meeting the expected minimum business (or on wait timeout).
function Rendezvous.FinalizeAfterMeeting(actorOrTargetID, nowHours)
    local contract = Rendezvous.FindContractByTarget(actorOrTargetID)
    if not contract or contract.state ~= "waiting" then return nil, "not_waiting" end
    local needsFee = ((tonumber(contract.promisedFee) or 0) > 0 or contract.promisedItemSelector ~= nil)
        and contract.feePaid ~= true
    if needsFee then
        if contract.playerMet == true then
            return Rendezvous.ResolveFeeReneged(contract.actorID, nowHours)
        end
        return contract, "still_waiting"
    end
    if contract.minExpectedValue <= 0 or contract.fulfilledValue >= contract.minExpectedValue then
        return Rendezvous.RecordProgress(contract.actorID, 0, nowHours)
    end
    if contract.playerMet == true then
        return Rendezvous.ResolveWasted(contract.actorID, nowHours, {
            reason = "insufficient_trade",
        })
    end
    return contract, "still_waiting"
end

function Rendezvous.EvaluateExpiry(actorOrTargetID, nowHours)
    local contract = Rendezvous.FindContractByTarget(actorOrTargetID)
    if not contract or contract.state ~= "waiting" then return nil, "not_waiting" end
    nowHours = finite(nowHours, 0)
    if contract.waitUntilHours and nowHours >= contract.waitUntilHours then
        local needsFee = ((tonumber(contract.promisedFee) or 0) > 0 or contract.promisedItemSelector ~= nil)
            and contract.feePaid ~= true
        if needsFee then
            return Rendezvous.ResolveFeeReneged(contract.actorID, nowHours)
        end
        if contract.minExpectedValue <= 0 or contract.fulfilledValue >= contract.minExpectedValue then
            return Rendezvous.RecordProgress(contract.actorID, 0, nowHours)
        end
        return Rendezvous.ResolveWasted(contract.actorID, nowHours, {
            reason = contract.playerMet and "insufficient_trade" or "no_show",
        })
    end
    return contract, "waiting"
end

-- Bounded lazy sweep called from TraderWorld.Tick (zero OnTick loops).
function Rendezvous.EvaluateAllExpiries(nowHours)
    nowHours = finite(nowHours, 0)
    local ids = {}
    for actorID in pairs(Rendezvous._contracts) do
        ids[#ids + 1] = actorID
    end
    local resolved = 0
    for i = 1, #ids do
        local _, status = Rendezvous.EvaluateExpiry(ids[i], nowHours)
        if status == "wasted" or status == "fulfilled" then
            resolved = resolved + 1
        end
    end
    return resolved
end

-- Single hold check consulted by BOTH DTCommon.TraderWorld.AdvanceTrader AND
-- ProjectHoomans PNC_CommercialMobilityService.Pump so a waiting caravan stays
-- parked until the player meets them or the wait window expires.
function Rendezvous.IsActorHeld(actorOrTargetID, nowHours)
    local contract = Rendezvous.FindContractByTarget(actorOrTargetID)
    if not contract then return false end
    if contract.state == "waiting" then
        if nowHours ~= nil and contract.waitUntilHours and finite(nowHours, 0) >= contract.waitUntilHours then
            return false
        end
        return true, "rendezvous_waiting"
    end
    return false
end

function Rendezvous.ExportState()
    return {
        schemaVersion = Rendezvous.SCHEMA_VERSION,
        contracts = Rendezvous._contracts,
        reputation = Rendezvous._reputation,
    }
end

function Rendezvous.ImportState(raw)
    if type(raw) ~= "table" then return false end
    Rendezvous._contracts = type(raw.contracts) == "table" and raw.contracts or {}
    Rendezvous._reputation = type(raw.reputation) == "table" and raw.reputation or {}
    return true
end

function Rendezvous.ResetForTests()
    Rendezvous._contracts = {}
    Rendezvous._reputation = {}
    Rendezvous._listeners = {}
    Rendezvous._lastBidAtSec = {}
    Rendezvous._serial = 0
    return true
end

Rendezvous.RegisterRequirements()

return Rendezvous
