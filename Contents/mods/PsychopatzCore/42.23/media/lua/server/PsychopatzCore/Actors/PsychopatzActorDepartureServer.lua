-- Authoritative server transport handler for PsychopatzCore.ActorDeparture.
-- Enforces MP server authority, player identity ownership, active-trade guards,
-- SocialConsequences commits, and flat MP schedule snapshot replication.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next(), <= 260 LOC).

require "PsychopatzCore/00_PsychopatzCore_Init"

local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
if not RuntimeRole.HasServerAuthority() then return end

local Transport = require "PsychopatzCore/Runtime/PC_Transport"
local Players = require "PsychopatzCore/Runtime/PC_Players"
local Departure = require "PsychopatzCore/Actors/PsychopatzActorDeparture"
local Format = require "PsychopatzCore/Actors/PsychopatzActorDeparture_Format"

PsychopatzCore.ActorDepartureServer = PsychopatzCore.ActorDepartureServer or {}
local Server = PsychopatzCore.ActorDepartureServer

Server.COMMAND_REQUEST = "ActorDepartureRequest"
Server.COMMAND_RESULT = "ActorDepartureResult"
Server.COMMAND_SNAPSHOT_REQUEST = "ActorDepartureSnapshotRequest"
Server.COMMAND_SNAPSHOT = "ActorDepartureSnapshot"

local function commandModule()
    return PsychopatzCore.COMMAND_MODULE or "PsychopatzCore"
end

local function playerKeyFor(player)
    if not player then return "player:local" end
    if type(player.getUsername) == "function" then
        local ok, u = pcall(player.getUsername, player)
        if ok and u and tostring(u) ~= "" then return "player:" .. tostring(u) end
    end
    return "player:local"
end

local function flattenSnapshot(snap)
    if type(snap) ~= "table" then return nil end
    return {
        scheduleID = snap.scheduleID,
        actorID = snap.actorID,
        groupKey = snap.groupKey,
        leaderActorID = snap.leaderActorID,
        providerID = snap.providerID,
        status = snap.status,
        stage = snap.stage,
        kind = snap.kind,
        startedAtHours = snap.startedAtHours,
        departAtHours = snap.departAtHours,
        totalHours = snap.totalHours,
        remainingHours = snap.remainingHours,
        nextDestination = snap.nextDestination,
        reason = snap.reason,
        turf = snap.turf,
        canExtend = snap.canExtend == true,
        extendedCount = tonumber(snap.extendedCount) or 0,
        canForceLeave = snap.canForceLeave == true,
        obligationsUnmet = snap.obligationsUnmet == true,
        inActiveTrade = snap.inActiveTrade == true,
        dialogueDomain = snap.dialogueDomain,
    }
end

local function commitSocialDelta(actorID, targetKey, res)
    local delta = type(res) == "table" and type(res.socialDelta) == "table" and res.socialDelta or nil
    if not delta or ((tonumber(delta.approval) or 0) == 0 and (tonumber(delta.respect) or 0) == 0) then
        return false
    end
    local actors = PsychopatzCore and PsychopatzCore.Actors or nil
    local auth = actors and actors.SocialAuthority or nil
    if not auth or type(auth.RecordAuthorizedEvent) ~= "function" then return false end
    local sig = PsychopatzCore.EngineSignals
    local at = (sig and type(sig.GetWorldAgeHours) == "function") and sig.GetWorldAgeHours() or 0
    local evType = tostring(res.consequenceEvent or "forced_out")
    local tags = { actor_departure = true, [evType] = true }
    if evType == "forced_out_weather" then tags.bad_host = true end
    pcall(auth.RecordAuthorizedEvent, actorID, PsychopatzCore, {
        targetKey = targetKey,
        eventID = "core:dep:" .. evType .. ":" .. tostring(actorID) .. ":" .. tostring(math.floor(at * 100)),
        type = evType,
        approvalDelta = delta.approval,
        respectDelta = delta.respect,
        familiarityDelta = delta.familiarity or 1,
        authority = "server",
        authorized = true,
        createdAt = at,
        worldAgeHours = at,
        tags = tags,
    })
    return true
end

local function sendToPlayer(player, command, payload)
    if Transport and type(Transport.SendToClient) == "function" then
        return Transport.SendToClient(player, commandModule(), command, payload)
    end
    return false
end

function Server.PushSnapshot(player, actorID, ctx)
    actorID = tostring(actorID or "")
    if actorID == "" then return false end
    local snap = Departure.ResolveSchedule(actorID, ctx)
    return sendToPlayer(player, Server.COMMAND_SNAPSHOT, {
        actorID = actorID,
        exists = snap ~= nil,
        snapshot = flattenSnapshot(snap),
    })
end

function Server.BroadcastSnapshot(actorID, ctx)
    actorID = tostring(actorID or "")
    if actorID == "" then return false end
    local snap = Departure.ResolveSchedule(actorID, ctx)
    local payload = { actorID = actorID, exists = snap ~= nil, snapshot = flattenSnapshot(snap) }
    if Players and type(Players.ForEachAuthorityPlayer) == "function" then
        Players.ForEachAuthorityPlayer(function(p)
            sendToPlayer(p, Server.COMMAND_SNAPSHOT, payload)
        end)
        return true
    end
    return sendToPlayer(nil, Server.COMMAND_SNAPSHOT, payload)
end

function Server.HandleSnapshotRequest(player, args)
    args = type(args) == "table" and args or {}
    local actorID = tostring(args.actorID or "")
    if actorID == "" then return false, "actor_id_required" end
    local snap = Departure.ResolveSchedule(actorID, { player = player, playerKey = playerKeyFor(player) })
    sendToPlayer(player, Server.COMMAND_SNAPSHOT, {
        requestID = args.requestID,
        actorID = actorID,
        exists = snap ~= nil,
        snapshot = flattenSnapshot(snap),
    })
    return true, snap
end

function Server.HandleRequest(player, args)
    args = type(args) == "table" and args or {}
    local actorID = tostring(args.actorID or "")
    local action = string.upper(tostring(args.action or ""))
    if actorID == "" or action == "" then return false, "invalid_departure_request" end
    local pKey = playerKeyFor(player)
    local ctx = {
        player = player,
        playerKey = pKey,
        mode = args.mode or "in_person",
        channel = args.channel or args.mode or "in_person",
        confirmed = args.confirmed == true,
        scopeKey = args.scopeKey,
        approval = args.approval,
        familiarity = args.familiarity,
        bondClass = args.bondClass,
        voiceRegister = args.voiceRegister,
        feeling = args.feeling,
        feelingFamily = args.feelingFamily,
    }
    local res
    if action == "ASK_DEPARTURE" then
        local snap = Departure.ResolveSchedule(actorID, ctx)
        local txt = snap and Format.SelectLine("ask_reply", snap, ctx, nil, nil, actorID .. ":ask") or nil
        res = { ok = snap ~= nil, status = snap and "schedule" or "unknown", text = txt, schedule = snap }
    elseif action == "EXTEND_STAY" then
        res = Departure.ExtendStay(actorID, args.addHours, ctx)
    elseif action == "DISMISS_POLITE" then
        res = Departure.DismissPolite(actorID, ctx)
    elseif action == "FORCE_LEAVE" then
        res = Departure.ForceDepart(actorID, "forced_out", ctx)
        if res and res.ok then
            commitSocialDelta(actorID, pKey, res)
        elseif res and res.recordHostileStrike == true then
            local socSrv = PsychopatzCore and PsychopatzCore.ActorSocialServer or nil
            if socSrv and type(socSrv.HandleSocialAct) == "function" then
                pcall(socSrv.HandleSocialAct, player, {
                    requestID = tostring(args.requestID or "dep") .. ":pub_strike",
                    actorID = actorID, actID = "HOSTILE_REMARK", mode = ctx.mode,
                })
            end
        end
    else
        return false, "unknown_departure_action"
    end

    local refreshed = Departure.ResolveSchedule(actorID, ctx)
    local payload = {
        requestID = args.requestID,
        actorID = actorID,
        action = action,
        ok = res and res.ok == true or false,
        accepted = res and res.accepted,
        refused = res and res.refused == true or false,
        needsConfirmation = res and res.needsConfirmation == true or false,
        status = res and res.status or nil,
        reason = res and res.reason or nil,
        text = res and res.text or nil,
        close = res and res.close == true or false,
        clearAutoRendezvousPin = res and res.clearAutoRendezvousPin == true or false,
        newDepartAtHours = res and res.newDepartAtHours or nil,
        snapshot = flattenSnapshot(refreshed or (res and res.schedule)),
    }
    sendToPlayer(player, Server.COMMAND_RESULT, payload)
    if action ~= "ASK_DEPARTURE" and payload.ok then
        Server.BroadcastSnapshot(actorID, ctx)
    end
    return payload.ok, payload
end

if Transport and type(Transport.RegisterServerHandler) == "function" and not Server._hooksInstalled then
    Server._hooksInstalled = true
    Transport.RegisterServerHandler(commandModule(), Server.COMMAND_REQUEST, Server.HandleRequest)
    Transport.RegisterServerHandler(commandModule(), Server.COMMAND_SNAPSHOT_REQUEST, Server.HandleSnapshotRequest)
end

return Server
