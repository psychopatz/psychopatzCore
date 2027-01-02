-- Client transport dispatcher and replicated schedule snapshot cache for
-- PsychopatzCore.ActorDeparture. Ensures pure MP clients share exact schedule
-- Q&A, packing_up chip promotion, and auto_rendezvous pin cleanup parity.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next(), <= 200 LOC).

require "PsychopatzCore/00_PsychopatzCore_Init"

local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
local Transport = require "PsychopatzCore/Runtime/PC_Transport"
local RingCache = require "PsychopatzCore/Collections/PC_RingCache"
local Departure = require "PsychopatzCore/Actors/PsychopatzActorDeparture"

PsychopatzCore.ActorDepartureClient = PsychopatzCore.ActorDepartureClient or {}
local Client = PsychopatzCore.ActorDepartureClient

Client.COMMAND_REQUEST = "ActorDepartureRequest"
Client.COMMAND_RESULT = "ActorDepartureResult"
Client.COMMAND_SNAPSHOT_REQUEST = "ActorDepartureSnapshotRequest"
Client.COMMAND_SNAPSHOT = "ActorDepartureSnapshot"

Client._snapshots = Client._snapshots or RingCache.NewMap(128)
Client._listeners = Client._listeners or {}
Client._reqSeq = tonumber(Client._reqSeq) or 0

local function commandModule()
    return PsychopatzCore.COMMAND_MODULE or "PsychopatzCore"
end

local function localPlayer()
    return (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (type(getPlayer) == "function" and getPlayer()) or nil
end

local function worldAge(override)
    if override ~= nil then return math.max(0, tonumber(override) or 0) end
    local sig = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if sig and type(sig.GetWorldAgeHours) == "function" then
        return math.max(0, tonumber(sig.GetWorldAgeHours()) or 0)
    end
    local gt = type(getGameTime) == "function" and getGameTime() or nil
    if gt and type(gt.getWorldAgeHours) == "function" then
        return math.max(0, tonumber(gt:getWorldAgeHours()) or 0)
    end
    return 0
end

local function nextReqID(prefix)
    Client._reqSeq = Client._reqSeq + 1
    return tostring(prefix or "dep") .. ":" .. tostring(Client._reqSeq)
end

local function notify(kind, payload)
    for i = 1, #Client._listeners do
        local fn = Client._listeners[i]
        if type(fn) == "function" then pcall(fn, kind, payload) end
    end
end

local function clearAutoRendezvousPin(actorID)
    actorID = tostring(actorID or "")
    if actorID == "" then return false end
    local swc = PsychopatzCore and PsychopatzCore.SurvivorWorldClient or nil
    if swc and type(swc.RemoveTracked) == "function" then
        pcall(swc.RemoveTracked, actorID, { onlyPinnedBy = "auto_rendezvous" })
        return true
    end
    local mt = PsychopatzCore and PsychopatzCore.MapTracking or nil
    if mt and type(mt.Unpin) == "function" then
        pcall(mt.Unpin, actorID, { onlyPinnedBy = "auto_rendezvous" })
        return true
    end
    return false
end

function Client.Subscribe(listener)
    if type(listener) ~= "function" then return function() end end
    Client._listeners[#Client._listeners + 1] = listener
    return function()
        for i = #Client._listeners, 1, -1 do
            if Client._listeners[i] == listener then table.remove(Client._listeners, i) end
        end
    end
end

function Client.GetSchedule(actorID, ctx, nowHours)
    actorID = tostring(actorID or "")
    if actorID == "" then return nil end
    local nowH = worldAge(nowHours)
    if RuntimeRole.HasServerAuthority() then
        local live = Departure.ResolveSchedule(actorID, ctx, nowH)
        if live then return live end
    end
    local cached = Client._snapshots:Get(actorID)
    if type(cached) ~= "table" then return nil end
    local copy = {}
    for k, v in pairs(cached) do copy[k] = v end
    if copy.departAtHours ~= nil then
        copy.remainingHours = tonumber(copy.departAtHours) - nowH
        copy.stage = Departure.ComputeStage(copy.remainingHours, copy.totalHours)
    end
    return copy
end

function Client.RequestSnapshot(actorID)
    actorID = tostring(actorID or "")
    if actorID == "" then return false end
    local args = { requestID = nextReqID("dep_snap"), actorID = actorID }
    if RuntimeRole.HasServerAuthority() then
        local srv = PsychopatzCore and PsychopatzCore.ActorDepartureServer or nil
        if srv and type(srv.HandleSnapshotRequest) == "function" then
            local ok, res = pcall(srv.HandleSnapshotRequest, localPlayer(), args)
            return ok and res ~= false
        end
    end
    return Transport.SendToAuthority(commandModule(), Client.COMMAND_SNAPSHOT_REQUEST, args, localPlayer()) == true
end

function Client.RequestAction(actorID, action, options)
    actorID = tostring(actorID or "")
    action = string.upper(tostring(action or ""))
    if actorID == "" or action == "" then return false, "invalid_departure_action" end
    options = type(options) == "table" and options or {}
    local args = {
        requestID = options.requestID or nextReqID("dep_act"),
        actorID = actorID,
        action = action,
        addHours = options.addHours,
        confirmed = options.confirmed == true,
        mode = options.mode or options.channel or "in_person",
        channel = options.channel or options.mode or "in_person",
        scopeKey = options.scopeKey,
        approval = options.approval,
        familiarity = options.familiarity,
        bondClass = options.bondClass,
        voiceRegister = options.voiceRegister,
        feeling = options.feeling,
        feelingFamily = options.feelingFamily,
    }
    if RuntimeRole.HasServerAuthority() then
        local srv = PsychopatzCore and PsychopatzCore.ActorDepartureServer or nil
        if srv and type(srv.HandleRequest) == "function" then
            local ok, accepted, payload = pcall(srv.HandleRequest, localPlayer(), args)
            if ok then return accepted == true, payload end
            return false, "departure_server_error"
        end
    end
    local sent, err = Transport.SendToAuthority(commandModule(), Client.COMMAND_REQUEST, args, localPlayer())
    return sent == true, sent and "dispatched" or (err or "transport_unavailable")
end

function Client.HandleSnapshot(payload)
    if type(payload) ~= "table" then return end
    local aid = tostring(payload.actorID or "")
    if aid == "" then return end
    if payload.exists == true and type(payload.snapshot) == "table" then
        Client._snapshots:Put(aid, payload.snapshot)
    else
        Client._snapshots:Delete(aid)
    end
    notify("snapshot", payload)
end

function Client.HandleResult(payload)
    if type(payload) ~= "table" then return end
    local aid = tostring(payload.actorID or "")
    if aid ~= "" then
        if type(payload.snapshot) == "table" then
            Client._snapshots:Put(aid, payload.snapshot)
        elseif payload.ok and (payload.action == "DISMISS_POLITE" or payload.action == "FORCE_LEAVE") then
            Client._snapshots:Delete(aid)
        end
        if payload.clearAutoRendezvousPin == true then
            clearAutoRendezvousPin(aid)
        end
    end
    notify("result", payload)
end

function Client.Reset()
    Client._snapshots:Clear()
    Client._reqSeq = 0
    return true
end

if Transport and type(Transport.RegisterClientHandler) == "function" and not Client._hooksInstalled then
    Client._hooksInstalled = true
    Transport.RegisterClientHandler(commandModule(), Client.COMMAND_SNAPSHOT, Client.HandleSnapshot)
    Transport.RegisterClientHandler(commandModule(), Client.COMMAND_RESULT, Client.HandleResult)
end

return Client
