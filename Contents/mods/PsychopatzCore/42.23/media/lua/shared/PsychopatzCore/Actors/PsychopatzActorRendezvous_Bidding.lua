-- Cash-on-Arrival persuasion bidding, MP auction outbids, fee settlement, and disconnect fallback.
-- Loaded by PsychopatzActorRendezvous.lua; attaches bidding APIs to PsychopatzCore.ActorRendezvous.

PsychopatzCore = PsychopatzCore or {}
local Rendezvous = PsychopatzCore.ActorRendezvous or {}
PsychopatzCore.ActorRendezvous = Rendezvous
local I = Rendezvous.Internal

local finite = I.finite
local emitOutcome = I.emitOutcome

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
    local rep = I.ensureReputation(contract.actorID, contract.playerKey)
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
    local rep = I.ensureReputation(contract.actorID, contract.playerKey)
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

return Rendezvous
