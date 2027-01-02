-- Built-in PsychopatzCore ActorDeparture providers:
--   1. "core.rendezvous" (priority 90): wraps PsychopatzActorRendezvous contracts.
--   2. "core.group_journey" (priority 30): exposes waiting pit-stop / weather-shelter
--      timers on SurvivorWorld group journeys for grounded schedule Q&A.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, <= 170 LOC).

local Rendezvous = require "PsychopatzCore/Actors/PsychopatzActorRendezvous"

local M = {}

local function finite(v, fallback)
    local n = tonumber(v)
    if n == nil or n ~= n or n == math.huge or n == -math.huge then return fallback or 0 end
    return n
end

local function findGroupForActor(actorID)
    local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
    if not sw or type(sw.GetRuntimeRegistry) ~= "function" then return nil end
    local world = sw.GetRuntimeRegistry()
    if type(world) ~= "table" then return nil end
    if type(world.FindGroupByActor) == "function" then
        local g = world:FindGroupByActor(actorID)
        if type(g) == "table" then return g, world end
    end
    local groups = type(world.groups) == "table" and world.groups or nil
    if type(groups) == "table" then
        for _, g in pairs(groups) do
            if type(g) == "table" and type(g.memberActorIDs) == "table" then
                for i = 1, #g.memberActorIDs do
                    if tostring(g.memberActorIDs[i]) == actorID then return g, world end
                end
            end
        end
    end
    return nil, world
end

function M.Attach(Departure)
    if type(Departure) ~= "table" or type(Departure.RegisterProvider) ~= "function" then return false end

    Departure.RegisterProvider("core.rendezvous", {
    owner = "PsychopatzCore",
    priority = 90,
    resolve = function(actorID, ctx, nowHours)
        local c = Rendezvous.FindContractByTarget(actorID)
        if type(c) ~= "table" or (c.state ~= "waiting" and c.state ~= "en_route") then
            return nil
        end
        local needsFee = ((tonumber(c.promisedFee) or 0) > 0 or c.promisedItemSelector ~= nil) and c.feePaid ~= true
        local unmetQuota = (tonumber(c.minExpectedValue) or 0) > 0
            and (tonumber(c.fulfilledValue) or 0) < (tonumber(c.minExpectedValue) or 0)
        local isWaiting = c.state == "waiting"
        local departAt = isWaiting and finite(c.waitUntilHours, nowHours + finite(c.waitDurationHours, Departure.GetRendezvousWaitHours())) or nil
        return {
            scheduleID = tostring(c.contractID or ("rv:" .. tostring(c.actorID))),
            actorID = tostring(c.actorID or actorID),
            groupKey = tostring(c.actorID or actorID),
            leaderActorID = tostring(c.actorID or actorID),
            status = isWaiting and "parked" or "en_route",
            kind = "rendezvous",
            startedAtHours = isWaiting and finite(c.arrivedAtHours, c.startedAtHours) or finite(c.startedAtHours, nowHours),
            departAtHours = departAt,
            totalHours = finite(c.waitDurationHours, Departure.GetRendezvousWaitHours()),
            remainingHours = isWaiting and (departAt - nowHours) or nil,
            nextDestination = type(ctx) == "table" and ctx.nextDestination or nil,
            reason = "waiting_for_deal",
            turf = "rendezvous",
            canExtend = (tonumber(c.extendedCount) or 0) < 1,
            extendedCount = tonumber(c.extendedCount) or 0,
            canForceLeave = true,
            isConversationHeld = type(ctx) == "table" and ctx.isConversationHeld == true or false,
            obligationsUnmet = needsFee or unmetQuota,
            summonerPlayerKey = c.playerKey,
            inActiveTrade = type(ctx) == "table" and ctx.inActiveTrade == true or false,
            dialogueDomain = (c.domain == "dynamic_trading") and "trader" or "actor",
        }
    end,
    extend = function(actorID, addHours, _ctx, nowHours)
        local c, status = Rendezvous.ExtendWait(actorID, addHours, nowHours)
        if not c then return false, nil, status end
        return true, c.waitUntilHours or (nowHours + finite(c.waitDurationHours, 1.0)), status
    end,
    depart = function(actorID, reason, _ctx, nowHours)
        local c = Rendezvous.FindContractByTarget(actorID)
        if not c then return false, "contract_not_found" end
        if reason == "timer_expired" then
            local resolved, status = Rendezvous.EvaluateExpiry(c.actorID, nowHours, { ignoreHold = true })
            return resolved ~= nil, { status = status }
        elseif reason == "released_polite" then
            local resolved, status = Rendezvous.CancelContract(c.actorID, nowHours, { polite = true })
            return resolved ~= nil, { status = status }
        elseif reason == "forced_out" then
            local needsFee = ((tonumber(c.promisedFee) or 0) > 0 or c.promisedItemSelector ~= nil) and c.feePaid ~= true
            local unmet = needsFee or ((tonumber(c.minExpectedValue) or 0) > 0 and (tonumber(c.fulfilledValue) or 0) < (tonumber(c.minExpectedValue) or 0))
            if unmet and c.state == "waiting" then
                local resolved, status = Rendezvous.ResolveWasted(c.actorID, nowHours, { reason = "forced_out" })
                return resolved ~= nil, { status = status }
            end
            local resolved, status = Rendezvous.CancelContract(c.actorID, nowHours, { polite = false, reason = "forced_out" })
            return resolved ~= nil, { status = status }
        elseif reason == "social_walkaway" then
            local resolved, status = Rendezvous.CancelContract(c.actorID, nowHours, { polite = false, reason = "social_walkaway" })
            return resolved ~= nil, { status = status }
        end
        return false, "unsupported_reason"
    end,
})

Departure.RegisterProvider("core.group_journey", {
    owner = "PsychopatzCore",
    priority = 30,
    resolve = function(actorID, _ctx, nowHours)
        local group = findGroupForActor(actorID)
        local j = type(group) == "table" and type(group.journey) == "table" and group.journey or nil
        if not j or j.state ~= "waiting" then return nil end
        local rem = finite(j.waitRemainingHours, 0)
        if rem <= 0 then return nil end
        local shelter = type(j.shelterAnchor) == "table" and j.shelterAnchor or nil
        local kind = shelter and "shelter" or "pit_stop"
        local destName = (type(j.destination) == "table" and j.destination.name) or j.destinationAnchorID or nil
        local leader = (type(group.memberActorIDs) == "table" and group.memberActorIDs[1]) or actorID
        return {
            scheduleID = tostring(j.journeyID or group.id or actorID) .. ":wait:" .. tostring(j.segmentIndex or 1),
            actorID = actorID,
            groupKey = tostring(group.id or actorID),
            leaderActorID = tostring(leader),
            status = "parked",
            kind = kind,
            startedAtHours = finite(j.lastAdvancedAt, nowHours),
            departAtHours = nowHours + rem,
            totalHours = math.max(rem, 1.5),
            remainingHours = rem,
            nextDestination = destName and tostring(destName) or nil,
            reason = shelter and "weather_shelter" or "rest",
            turf = "wilderness",
            canExtend = false,
            canForceLeave = false,
            dialogueDomain = "actor",
        }
    end,
    extend = function(actorID, addHours)
        local group, world = findGroupForActor(actorID)
        local j = type(group) == "table" and type(group.journey) == "table" and group.journey or nil
        if not j or j.state ~= "waiting" then return false, nil, "not_waiting" end
        local delta = math.max(0.25, finite(addHours, 1.0))
        j.waitRemainingHours = finite(j.waitRemainingHours, 0) + delta
        if world and type(world.UpsertGroup) == "function" then world:UpsertGroup(group) end
        return true, nil, "extended"
    end,
    })
    return true
end

return M
