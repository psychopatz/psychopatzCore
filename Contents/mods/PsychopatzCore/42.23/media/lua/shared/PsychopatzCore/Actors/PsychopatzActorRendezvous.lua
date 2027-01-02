-- Reusable Core Actor Rendezvous Summon & Fulfillment Contract Engine.
--
-- Shared across DynamicTrading (DTAbstract + DTLive), ProjectHoomans, and any
-- future addon mod so summoning, refusal, arrival waiting, polite early cancel,
-- and "wasted my time" reputation consequences run through ONE authoritative
-- Core contract (zero split systems, zero OnTick polling loops).
-- Kahlua2-safe Lua 5.1 (zero bare table.sort).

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
Rendezvous.INTERCEPT_MIN_DETOUR_TILES = 150
Rendezvous.INTERCEPT_MIN_SAVED_TILES = 85
Rendezvous.INTERCEPT_MIN_SAVED_RATIO = 0.25
Rendezvous.INTERCEPT_MIN_QUOTA_RATIO = 0.35
Rendezvous.INTERCEPT_MIN_QUOTA_FLOOR = 20
Rendezvous.BID_LOCK_DISTANCE = 100
Rendezvous.BID_WINDOW_SECONDS = 25
Rendezvous.MAX_OUTBIDS_PER_JOURNEY = 3
Rendezvous.BID_MIN_INCREMENT_RATIO = 0.15
Rendezvous.BID_MIN_INCREMENT_FLAT = 20
Rendezvous.BID_MAX_STEP_MULT = 3.0
Rendezvous.BID_COOLDOWN_SECONDS = 5
Rendezvous.INTEL_PIN_HOURS = 5.0
Rendezvous.MAX_RESERVED_ITEMS = 3

Rendezvous._contracts = Rendezvous._contracts or {}
Rendezvous._reputation = Rendezvous._reputation or {}
Rendezvous._listeners = Rendezvous._listeners or {}
Rendezvous._lastBidAtSec = Rendezvous._lastBidAtSec or {}
Rendezvous._holdChecks = Rendezvous._holdChecks or {}
Rendezvous._serial = tonumber(Rendezvous._serial) or 0

function Rendezvous.GetDefaultWaitHours()
    local dep = PsychopatzCore and rawget(PsychopatzCore, "ActorDeparture") or nil
    if type(dep) == "table" and type(dep.GetRendezvousWaitHours) == "function" then
        return dep.GetRendezvousWaitHours()
    end
    local sv = rawget(_G, "SandboxVars")
    local raw = type(sv) == "table" and type(sv.PsychopatzCore) == "table"
        and tonumber(sv.PsychopatzCore.RendezvousWaitHours) or nil
    if raw ~= nil and raw == raw then
        return clamp(raw, 0.5, 24.0)
    end
    return Rendezvous.DEFAULT_WAIT_HOURS
end

function Rendezvous.RegisterHoldCheck(id, fn)
    local key = tostring(id or "")
    if key == "" or type(fn) ~= "function" then return false end
    Rendezvous._holdChecks[key] = fn
    return true
end

function Rendezvous.IsConversationOrTradeHeld(actorOrTargetID, nowHours)
    for _, fn in pairs(Rendezvous._holdChecks) do
        if type(fn) == "function" then
            local ok, held = pcall(fn, actorOrTargetID, nowHours)
            if ok and held == true then return true end
        end
    end
    return false
end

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

local function sanitizeReservedItems(rawList)
    if type(rawList) ~= "table" or #rawList == 0 then return nil end
    local out, seen = {}, {}
    local cap = math.min(#rawList, Rendezvous.MAX_RESERVED_ITEMS)
    for i = 1, cap do
        local row = rawList[i]
        if type(row) == "table" then
            local ft = tostring(row.fullType or "")
            local qty = math.floor(finite(row.qty or row.quantity, 1))
            if ft ~= "" and qty >= 1 and not seen[ft] then
                seen[ft] = true
                out[#out + 1] = {
                    fullType = ft,
                    displayName = tostring(row.displayName or row.name or ft),
                    qty = qty,
                }
            end
        end
    end
    return #out > 0 and out or nil
end

local function emitOutcome(outcomeKind, contract, details)
    for _, fn in pairs(Rendezvous._listeners) do
        if type(fn) == "function" then
            pcall(fn, outcomeKind, contract, details)
        end
    end
end

local I = Rendezvous.Internal or {}
Rendezvous.Internal = I
I.clamp = clamp
I.finite = finite
I.countMap = countMap
I.repKey = repKey
I.emitOutcome = emitOutcome

require "PsychopatzCore/Actors/PsychopatzActorRendezvous_Negotiation"
require "PsychopatzCore/Actors/PsychopatzActorRendezvous_Bidding"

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
        waitDurationHours = math.max(0.25, finite(spec.waitDurationHours, Rendezvous.GetDefaultWaitHours())),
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
        reservedItems = sanitizeReservedItems(spec.reservedItems),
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

function Rendezvous.SetReservedItems(actorOrTargetID, items)
    local contract = Rendezvous.FindContractByTarget(actorOrTargetID)
    if not contract then return false, "contract_not_found" end
    if contract.state ~= "en_route" and contract.state ~= "waiting" then
        return false, "contract_not_active"
    end
    contract.reservedItems = sanitizeReservedItems(items)
    return true, contract.reservedItems
end

function Rendezvous.GetReservedItems(actorOrTargetID)
    local contract = Rendezvous.FindContractByTarget(actorOrTargetID)
    if not contract or (contract.state ~= "en_route" and contract.state ~= "waiting") then
        return nil
    end
    return contract.reservedItems
end

function Rendezvous.GetReservedQty(actorOrTargetID, fullType, excludePlayerKey)
    local contract = Rendezvous.FindContractByTarget(actorOrTargetID)
    if not contract or (contract.state ~= "en_route" and contract.state ~= "waiting") then
        return 0
    end
    if type(contract.reservedItems) ~= "table" then return 0 end
    if excludePlayerKey ~= nil and tostring(excludePlayerKey) ~= "" then
        local owner = tostring(contract.playerKey or "player:local")
        local ex = tostring(excludePlayerKey)
        if owner == ex or owner == "player:local" or ex == "player:local" then
            if owner == ex then return 0 end
        end
    end
    local want = tostring(fullType or "")
    for i = 1, #contract.reservedItems do
        local row = contract.reservedItems[i]
        if row and row.fullType == want then
            return math.max(0, math.floor(tonumber(row.qty) or 0))
        end
    end
    return 0
end

function Rendezvous.IsItemReserved(actorOrTargetID, fullType, excludePlayerKey)
    return Rendezvous.GetReservedQty(actorOrTargetID, fullType, excludePlayerKey) > 0
end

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
        local rep = I.ensureReputation(contract.actorID, contract.playerKey)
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

    local rep = I.ensureReputation(contract.actorID, contract.playerKey)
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
        reservedItems = contract.reservedItems,
    }
end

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

function Rendezvous.ExtendWait(actorOrTargetID, addHours, nowHours)
    local contract = Rendezvous.FindContractByTarget(actorOrTargetID)
    if not contract then return nil, "contract_not_found" end
    if contract.state ~= "waiting" and contract.state ~= "en_route" then
        return nil, "contract_not_active"
    end
    if (tonumber(contract.extendedCount) or 0) >= 1 then
        return nil, "already_extended"
    end
    local delta = clamp(finite(addHours, 1.0), 0.25, 6.0)
    contract.extendedCount = 1
    if contract.state == "waiting" then
        local base = finite(contract.waitUntilHours, finite(nowHours, 0))
        contract.waitUntilHours = math.max(finite(nowHours, 0), base) + delta
        contract.waitDurationHours = finite(contract.waitDurationHours, Rendezvous.GetDefaultWaitHours()) + delta
    else
        contract.waitDurationHours = math.min(24.0, finite(contract.waitDurationHours, Rendezvous.GetDefaultWaitHours()) + delta)
    end
    emitOutcome("extended", contract, { addHours = delta, waitUntilHours = contract.waitUntilHours })
    return contract, "extended"
end

function Rendezvous.EvaluateExpiry(actorOrTargetID, nowHours, opts)
    local contract = Rendezvous.FindContractByTarget(actorOrTargetID)
    if not contract or contract.state ~= "waiting" then return nil, "not_waiting" end
    nowHours = finite(nowHours, 0)
    if contract.waitUntilHours and nowHours >= contract.waitUntilHours then
        local ignoreHold = type(opts) == "table" and opts.ignoreHold == true
        if not ignoreHold and Rendezvous.IsConversationOrTradeHeld(contract.actorID, nowHours) then
            return contract, "held_grace"
        end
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
    Rendezvous._holdChecks = {}
    Rendezvous._lastBidAtSec = {}
    Rendezvous._serial = 0
    return true
end

Rendezvous.RegisterRequirements()

return Rendezvous
