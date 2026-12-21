-- Client cache, transport dispatch, and listener hub for PsychopatzCore's
-- portable actor debug roster and relationship inspector.
-- Works identically in SP (sync local dispatch) and MP (PC_Transport).
-- Kahlua2-safe Lua 5.1.

require "PsychopatzCore/00_PsychopatzCore_Init"

PsychopatzCore.ActorDebugClient = PsychopatzCore.ActorDebugClient or {}
local Client = PsychopatzCore.ActorDebugClient

Client.COMMAND_ROSTER_REQ = "ActorDebugRosterRequest"
Client.COMMAND_ROSTER_RES = "ActorDebugRosterResult"
Client.COMMAND_REL_REQ = "ActorRelationshipDebugRequest"
Client.COMMAND_REL_RES = "ActorRelationshipDebugResult"
Client.COMMAND_REL_MUTATE = "ActorRelationshipDebugMutate"

Client.Roster = Client.Roster or {}
Client.TargetKey = Client.TargetKey or "player:local"
Client.Relationships = Client.Relationships or {}
Client.Revision = Client.Revision or 0
Client.Authorized = Client.Authorized
Client.Listeners = Client.Listeners or {}
Client._externalRosterProviders = Client._externalRosterProviders or {}

local function commandModule()
    return PsychopatzCore.COMMAND_MODULE or "PsychopatzCore"
end

local function localPlayer()
    return (getSpecificPlayer and getSpecificPlayer(0))
        or (getPlayer and getPlayer()) or nil
end

function Client.CanUseDebug()
    local player = localPlayer()
    if not player then return true end
    local dbg = PsychopatzCore and PsychopatzCore.Debug or nil
    if dbg and type(dbg.CanUse) == "function" then
        return dbg.CanUse(player) == true
    end
    return false
end

local function notify(kind, payload)
    Client.Revision = (tonumber(Client.Revision) or 0) + 1
    for i = 1, #Client.Listeners do
        local fn = Client.Listeners[i]
        if type(fn) == "function" then
            pcall(fn, kind, payload)
        end
    end
end

function Client.Subscribe(listener)
    if type(listener) ~= "function" then return function() end end
    Client.Listeners[#Client.Listeners + 1] = listener
    return function()
        for i = #Client.Listeners, 1, -1 do
            if Client.Listeners[i] == listener then
                table.remove(Client.Listeners, i)
            end
        end
    end
end

function Client.RegisterRosterProvider(id, fn)
    if type(id) ~= "string" or id == "" or type(fn) ~= "function" then return false end
    Client._externalRosterProviders[id] = fn
    return true
end

local function dispatchToServer(command, args, serverMethodName)
    local player = localPlayer()
    local role = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
    local isRemoteClient = role and type(role.HasServerAuthority) == "function"
        and (not role.HasServerAuthority())
        or (type(isClient) == "function" and isClient() == true and not (type(isServer) == "function" and isServer() == true))
    if not isRemoteClient then
        local server = PsychopatzCore and PsychopatzCore.ActorDebugServer or nil
        if server and type(server[serverMethodName]) == "function" then
            local ok, accepted, res = pcall(server[serverMethodName], player, args)
            if ok then return accepted == true, res end
            return false, "debug_server_dispatch_error"
        end
    end
    local transport = PsychopatzCore and PsychopatzCore.Transport or nil
    if transport and type(transport.SendToAuthority) == "function" then
        transport.SendToAuthority(commandModule(), command, args or {})
        return true, "dispatched"
    end
    if player and type(sendClientCommand) == "function" then
        sendClientCommand(player, commandModule(), command, args or {})
        return true, "dispatched"
    end
    return false, "client_transport_unavailable"
end

function Client.RequestRoster()
    return dispatchToServer(Client.COMMAND_ROSTER_REQ, {}, "HandleRosterRequest")
end

function Client.RequestRelationship(actorID, targetKey)
    actorID = tostring(actorID or "")
    if actorID == "" then return false, "actor_id_required" end
    return dispatchToServer(Client.COMMAND_REL_REQ, {
        actorID = actorID,
        targetKey = targetKey,
    }, "HandleRelationshipRequest")
end

function Client.MutateRelationship(actorID, op, payload)
    actorID = tostring(actorID or "")
    if actorID == "" then return false, "actor_id_required" end
    local args = type(payload) == "table" and {} or {}
    if type(payload) == "table" then
        for k, v in pairs(payload) do args[k] = v end
    end
    args.actorID = actorID
    args.op = tostring(op or "")
    return dispatchToServer(Client.COMMAND_REL_MUTATE, args, "HandleRelationshipMutate")
end

function Client.GetRoster()
    local merged = {}
    local seen = {}
    for i = 1, #(Client.Roster or {}) do
        local row = Client.Roster[i]
        if row and row.id then
            seen[tostring(row.id)] = true
            merged[#merged + 1] = row
        end
    end
    for _, fn in pairs(Client._externalRosterProviders) do
        local ok, extra = pcall(fn)
        if ok and type(extra) == "table" then
            for i = 1, #extra do
                local row = extra[i]
                if row and row.id and not seen[tostring(row.id)] then
                    seen[tostring(row.id)] = true
                    merged[#merged + 1] = row
                end
            end
        end
    end
    return merged
end

function Client.GetRelationship(actorID, targetKey)
    actorID = tostring(actorID or "")
    if actorID == "" then return nil end
    if targetKey and targetKey ~= "" then
        return Client.Relationships[actorID .. "|" .. tostring(targetKey)]
    end
    return Client.Relationships[actorID .. "|" .. tostring(Client.TargetKey)]
        or Client.Relationships[actorID]
end

function Client.ApplyRosterResult(args)
    if type(args) ~= "table" then return end
    Client.Authorized = args.authorized == true
    if args.targetKey then Client.TargetKey = tostring(args.targetKey) end
    if type(args.rows) == "table" then
        Client.Roster = args.rows
    end
    notify("roster", args)
end

function Client.ApplyRelationshipResult(args)
    if type(args) ~= "table" then return end
    if args.authorized ~= nil then Client.Authorized = args.authorized == true end
    local actorID = tostring(args.actorID or "")
    if actorID ~= "" then
        local tKey = tostring(args.targetKey or Client.TargetKey or "player:local")
        Client.Relationships[actorID .. "|" .. tKey] = args
        Client.Relationships[actorID] = args
    end
    notify("relationship", args)
end

local function onServerCommand(module, command, args)
    if module ~= commandModule() then return end
    if command == Client.COMMAND_ROSTER_RES then
        Client.ApplyRosterResult(args)
    elseif command == Client.COMMAND_REL_RES then
        Client.ApplyRelationshipResult(args)
    end
end

if Events and Events.OnServerCommand and Events.OnServerCommand.Add and not Client._serverHook then
    Client._serverHook = true
    Events.OnServerCommand.Add(onServerCommand)
end

return Client
