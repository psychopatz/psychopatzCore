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
Rendezvous.MAX_ACTIVE_CONTRACTS = 32
Rendezvous.MAX_REPUTATION_ENTRIES = 128
Rendezvous.DEFAULT_WAIT_HOURS = 3.0
Rendezvous.DEFAULT_MAX_DETOUR_TILES = 0
Rendezvous.STRIKE_PENALTY = 22
Rendezvous.RUMOR_PENALTY = 15
Rendezvous.EN_ROUTE_PENALTY = 8
Rendezvous.STRIKE_COOLDOWN_HOURS = 24

Rendezvous._contracts = Rendezvous._contracts or {}
Rendezvous._reputation = Rendezvous._reputation or {}
Rendezvous._listeners = Rendezvous._listeners or {}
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
        Rendezvous._reqsRegistered = true
        return true
    end
    return false
end

function Rendezvous.GetReputation(actorID, playerKey)
    local key = repKey(actorID, playerKey)
    local rec = Rendezvous._reputation[key]
    if type(rec) ~= "table" then
        return {
            timeWasterCount = 0,
            fulfilledCount = 0,
            summonBlockedUntil = 0,
            lastOutcomeAt = 0,
        }
    end
    return {
        timeWasterCount = math.max(0, math.floor(finite(rec.timeWasterCount, 0))),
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
            fulfilledCount = 0,
            summonBlockedUntil = 0,
            lastOutcomeAt = 0,
        }
        Rendezvous._reputation[key] = rec
    end
    return rec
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
        playerMet = false,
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

function Rendezvous.MarkArrived(actorOrTargetID, nowHours, opts)
    local contract = Rendezvous.FindContractByTarget(actorOrTargetID)
    if not contract then return nil, "contract_not_found" end
    if contract.state == "waiting" then return contract, "already_waiting" end
    if contract.state ~= "en_route" then return nil, "contract_not_en_route" end
    nowHours = finite(nowHours, contract.startedAtHours)
    contract.state = "waiting"
    contract.arrivedAtHours = nowHours
    contract.waitUntilHours = nowHours + contract.waitDurationHours
    if type(opts) == "table" and opts.met == true then
        contract.playerMet = true
    end
    emitOutcome("arrived", contract, opts)
    return contract, "waiting"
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

-- Reusable live contract progress summary for UIs (TradeWindow, HUD, dialogue).
function Rendezvous.GetContractProgress(actorOrTargetID)
    local contract = Rendezvous.FindContractByTarget(actorOrTargetID)
    if not contract then return nil end
    local required = math.max(0, math.floor(finite(contract.minExpectedValue, 0)))
    local fulfilled = math.max(0, math.floor(finite(contract.fulfilledValue, 0)))
    local remaining = math.max(0, required - fulfilled)
    return {
        active = contract.state == "en_route" or contract.state == "waiting",
        state = tostring(contract.state or ""),
        required = required,
        fulfilled = fulfilled,
        remaining = remaining,
        met = required <= 0 or fulfilled >= required,
    }
end

-- Called when a player finishes talking/browsing a waiting trader and closes
-- without meeting the expected minimum business (or on wait timeout).
function Rendezvous.FinalizeAfterMeeting(actorOrTargetID, nowHours)
    local contract = Rendezvous.FindContractByTarget(actorOrTargetID)
    if not contract or contract.state ~= "waiting" then return nil, "not_waiting" end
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
    Rendezvous._serial = 0
    return true
end

Rendezvous.RegisterRequirements()

return Rendezvous
