-- Unified Server <-> Client Transport & Bounded Non-Reentrant Loopback.
-- Replaces scattered triggerEvent("OnServerCommand"), sendServerCommand,
-- sendClientCommand, and isLocalPlayer branching across all 3 repositories.
-- Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}

local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
local Players = require "PsychopatzCore/Runtime/PC_Players"
local Util = require "PsychopatzCore/Collections/PC_Util"
local TickBusMod = require "PsychopatzCore/Events/PC_TickBus"

local Transport = rawget(PsychopatzCore, "Transport") or {}
PsychopatzCore.Transport = Transport

Transport.MAX_QUEUE_DEPTH = Transport.MAX_QUEUE_DEPTH or 512
Transport.DEFAULT_FLUSH_BUDGET = Transport.DEFAULT_FLUSH_BUDGET or 64
Transport.ValidatePayloads = Transport.ValidatePayloads == true

Transport._serverHandlers = Transport._serverHandlers or {}
Transport._clientHandlers = Transport._clientHandlers or {}
Transport._authorityQueue = Transport._authorityQueue or {}
Transport._authorityHead = Transport._authorityHead or 1
Transport._authorityTail = Transport._authorityTail or 0
Transport._clientQueue = Transport._clientQueue or {}
Transport._clientHead = Transport._clientHead or 1
Transport._clientTail = Transport._clientTail or 0
Transport._flushing = false
Transport._inFallbackTrigger = false
Transport._inFallbackServerTrigger = false
Transport._hooksInstalled = Transport._hooksInstalled == true
Transport._tickSubscribed = Transport._tickSubscribed == true

local function defaultStats()
    return {
        authorityLoopbackQueued = 0,
        authorityLoopbackDelivered = 0,
        clientLoopbackQueued = 0,
        clientLoopbackDelivered = 0,
        socketSentToAuthority = 0,
        socketSentToClient = 0,
        socketReceivedByAuthority = 0,
        socketReceivedByClient = 0,
        droppedQueueFull = 0,
        rejectedInvalidPayload = 0,
        handlerErrors = 0,
        fallbackEventDispatches = 0,
    }
end

Transport._stats = Transport._stats or defaultStats()

local function hasPendingLoopback()
    return (Transport._authorityHead <= Transport._authorityTail)
        or (Transport._clientHead <= Transport._clientTail)
end

function Transport.HasTickLoop()
    return type(Events) == "table"
        and type(Events.OnTick) == "table"
        and type(Events.OnTick.Add) == "function"
end

local function onTickDrain()
    if hasPendingLoopback() then
        Transport.FlushLoopback(Transport.DEFAULT_FLUSH_BUDGET)
    end
end

local function ensureTickDrainSubscribed()
    if Transport._tickSubscribed then return end
    if TickBusMod and TickBusMod.TickBus and Transport.HasTickLoop() then
        TickBusMod.TickBus.Subscribe("core.transport.loopback_drain", onTickDrain, {
            priority = 900,
            isActive = hasPendingLoopback,
        })
        Transport._tickSubscribed = true
    end
end

local function getHandler(map, moduleId, command)
    local byMod = map[moduleId]
    if not byMod then return nil end
    return byMod[command]
end

local function setHandler(map, moduleId, command, fn)
    moduleId = tostring(moduleId or "")
    command = tostring(command or "")
    if moduleId == "" or command == "" or type(fn) ~= "function" then
        return false, "invalid_transport_handler"
    end
    local byMod = map[moduleId]
    if not byMod then
        byMod = {}
        map[moduleId] = byMod
    end
    byMod[command] = fn
    return true
end

local function removeHandler(map, moduleId, command)
    local byMod = map[tostring(moduleId or "")]
    if not byMod then return false end
    command = tostring(command or "")
    if not byMod[command] then return false end
    byMod[command] = nil
    return true
end

local function validatePayload(payload, opts)
    local shouldValidate = Transport.ValidatePayloads == true
        or (type(opts) == "table" and opts.validatePayload == true)
    if not shouldValidate or payload == nil then
        return true, nil
    end
    local ok, reason = Util.assertFlatPayload(payload)
    if not ok then
        Transport._stats.rejectedInvalidPayload = Transport._stats.rejectedInvalidPayload + 1
        return false, reason
    end
    return true, nil
end

local function dispatchServerHandler(moduleId, command, player, payload, origin, fallbackTriggerEvent)
    local handler = getHandler(Transport._serverHandlers, moduleId, command)
    if handler then
        local boundaryId = "Transport.Server:" .. moduleId .. ":" .. command
        local ok, err = Util.safeBoundary(boundaryId, handler, player, payload, {
            moduleId = moduleId,
            command = command,
            origin = origin,
        })
        if not ok then
            Transport._stats.handlerErrors = Transport._stats.handlerErrors + 1
            return false, err
        end
        return true, nil
    end
    if fallbackTriggerEvent ~= false and type(triggerEvent) == "function" then
        Transport._stats.fallbackEventDispatches = Transport._stats.fallbackEventDispatches + 1
        local prev = Transport._inFallbackServerTrigger
        Transport._inFallbackServerTrigger = true
        local ok, err = Util.safeBoundary(
            "Transport.FallbackServerEvent:" .. moduleId .. ":" .. command,
            triggerEvent,
            "OnClientCommand",
            moduleId,
            command,
            player,
            payload
        )
        Transport._inFallbackServerTrigger = prev
        if not ok then
            Transport._stats.handlerErrors = Transport._stats.handlerErrors + 1
            return false, err
        end
        return true, nil
    end
    return false, "no_server_handler"
end

local function dispatchClientHandler(moduleId, command, payload, origin, fallbackTriggerEvent)
    local handler = getHandler(Transport._clientHandlers, moduleId, command)
    if handler then
        local boundaryId = "Transport.Client:" .. moduleId .. ":" .. command
        local ok, err = Util.safeBoundary(boundaryId, handler, payload, {
            moduleId = moduleId,
            command = command,
            origin = origin,
        })
        if not ok then
            Transport._stats.handlerErrors = Transport._stats.handlerErrors + 1
            return false, err
        end
        return true, nil
    end
    if fallbackTriggerEvent ~= false and type(triggerEvent) == "function" then
        Transport._stats.fallbackEventDispatches = Transport._stats.fallbackEventDispatches + 1
        local prev = Transport._inFallbackTrigger
        Transport._inFallbackTrigger = true
        local ok, err = Util.safeBoundary(
            "Transport.FallbackEvent:" .. moduleId .. ":" .. command,
            triggerEvent,
            "OnServerCommand",
            moduleId,
            command,
            payload
        )
        Transport._inFallbackTrigger = prev
        if not ok then
            Transport._stats.handlerErrors = Transport._stats.handlerErrors + 1
            return false, err
        end
        return true, nil
    end
    return false, "no_client_handler"
end

local function onEngineClientCommand(moduleId, command, player, payload)
    if Transport._inFallbackServerTrigger then return end
    if not RuntimeRole.HasServerAuthority() then return end
    if getHandler(Transport._serverHandlers, moduleId, command) then
        Transport._stats.socketReceivedByAuthority = Transport._stats.socketReceivedByAuthority + 1
        dispatchServerHandler(moduleId, command, player, payload, "socket", false)
    end
end

local function onEngineServerCommand(moduleId, command, payload)
    if Transport._inFallbackTrigger then return end
    if not RuntimeRole.HasLocalClient() then return end
    if getHandler(Transport._clientHandlers, moduleId, command) then
        Transport._stats.socketReceivedByClient = Transport._stats.socketReceivedByClient + 1
        dispatchClientHandler(moduleId, command, payload, "socket", false)
    end
end

function Transport.InstallHooks()
    if Transport._hooksInstalled then return true end
    if type(Events) ~= "table" then return false end
    Transport._hooksInstalled = true
    if type(Events.OnClientCommand) == "table" and type(Events.OnClientCommand.Add) == "function" then
        Events.OnClientCommand.Add(onEngineClientCommand)
    end
    if type(Events.OnServerCommand) == "table" and type(Events.OnServerCommand.Add) == "function" then
        Events.OnServerCommand.Add(onEngineServerCommand)
    end
    ensureTickDrainSubscribed()
    return true
end

function Transport.RegisterServerHandler(moduleId, command, handlerFn)
    Transport.InstallHooks()
    return setHandler(Transport._serverHandlers, moduleId, command, handlerFn)
end

function Transport.UnregisterServerHandler(moduleId, command)
    return removeHandler(Transport._serverHandlers, moduleId, command)
end

function Transport.RegisterClientHandler(moduleId, command, handlerFn)
    Transport.InstallHooks()
    return setHandler(Transport._clientHandlers, moduleId, command, handlerFn)
end

function Transport.UnregisterClientHandler(moduleId, command)
    return removeHandler(Transport._clientHandlers, moduleId, command)
end

local function enqueueAuthority(item)
    local depth = (Transport._authorityTail - Transport._authorityHead) + 1
    if depth >= Transport.MAX_QUEUE_DEPTH then
        Transport._stats.droppedQueueFull = Transport._stats.droppedQueueFull + 1
        return false, "authority_loopback_queue_full"
    end
    Transport._authorityTail = Transport._authorityTail + 1
    Transport._authorityQueue[Transport._authorityTail] = item
    Transport._stats.authorityLoopbackQueued = Transport._stats.authorityLoopbackQueued + 1
    ensureTickDrainSubscribed()
    return true, "loopback_queued"
end

local function enqueueClient(item)
    local depth = (Transport._clientTail - Transport._clientHead) + 1
    if depth >= Transport.MAX_QUEUE_DEPTH then
        Transport._stats.droppedQueueFull = Transport._stats.droppedQueueFull + 1
        return false, "client_loopback_queue_full"
    end
    Transport._clientTail = Transport._clientTail + 1
    Transport._clientQueue[Transport._clientTail] = item
    Transport._stats.clientLoopbackQueued = Transport._stats.clientLoopbackQueued + 1
    ensureTickDrainSubscribed()
    return true, "loopback_queued"
end

function Transport.CanSendToAuthority(moduleId, command)
    if RuntimeRole.HasServerAuthority() then
        if moduleId and command and getHandler(Transport._serverHandlers, tostring(moduleId), tostring(command)) ~= nil then
            return true
        end
        if type(triggerEvent) == "function" then
            return true
        end
    end
    return type(sendClientCommand) == "function"
end

function Transport.SendToAuthority(moduleId, command, payload, player, opts)
    moduleId = tostring(moduleId or "")
    command = tostring(command or "")
    if moduleId == "" or command == "" then
        return false, "invalid_command"
    end
    opts = type(opts) == "table" and opts or nil
    local valid, vErr = validatePayload(payload, opts)
    if not valid then return false, vErr end

    local resolvedPlayer = (opts and opts.omitPlayer == true) and nil
        or (player or Players.GetLocalClientPlayer(0))

    if RuntimeRole.HasServerAuthority() then
        local hasHandler = getHandler(Transport._serverHandlers, moduleId, command) ~= nil
        local canFallback = not (opts and opts.fallbackTriggerEvent == false)
            and type(triggerEvent) == "function"
        if hasHandler or canFallback then
            local ok, reason = enqueueAuthority({
                moduleId = moduleId,
                command = command,
                payload = payload or {},
                player = resolvedPlayer,
                fallbackTriggerEvent = not (opts and opts.fallbackTriggerEvent == false),
            })
            if not ok then return false, reason end
            if opts and opts.immediate == true then
                Transport.FlushLoopback(Transport.DEFAULT_FLUSH_BUDGET)
            end
            return true, reason
        end
    end

    if type(sendClientCommand) == "function" then
        if resolvedPlayer ~= nil then
            sendClientCommand(resolvedPlayer, moduleId, command, payload or {})
        else
            sendClientCommand(moduleId, command, payload or {})
        end
        Transport._stats.socketSentToAuthority = Transport._stats.socketSentToAuthority + 1
        return true, "socket_sent"
    end

    return false, "send_client_command_unavailable"
end

function Transport.SendToClient(player, moduleId, command, payload, opts)
    moduleId = tostring(moduleId or "")
    command = tostring(command or "")
    if moduleId == "" or command == "" then
        return false, "invalid_command"
    end
    opts = type(opts) == "table" and opts or nil
    local valid, vErr = validatePayload(payload, opts)
    if not valid then return false, vErr end

    local isLocalTarget = false
    if RuntimeRole.HasLocalClient() then
        if player ~= nil then
            isLocalTarget = RuntimeRole.IsLocalPlayer(player)
        elseif not RuntimeRole.HasRemoteClients() then
            isLocalTarget = true
        end
    end

    if isLocalTarget then
        local ok, reason = enqueueClient({
            moduleId = moduleId,
            command = command,
            payload = payload or {},
            fallbackTriggerEvent = not (opts and opts.fallbackTriggerEvent == false),
        })
        if not ok then return false, reason end
        if opts and opts.immediate == true then
            Transport.FlushLoopback(Transport.DEFAULT_FLUSH_BUDGET)
        end
        return true, reason
    end

    if RuntimeRole.HasRemoteClients() then
        if opts and type(opts.customSender) == "function" then
            local ok, res = Util.safeBoundary(
                "Transport.CustomSender:" .. moduleId .. ":" .. command,
                opts.customSender,
                player,
                moduleId,
                command,
                payload or {},
                opts
            )
            if ok and res ~= false then
                Transport._stats.socketSentToClient = Transport._stats.socketSentToClient + 1
                return true, "socket_sent"
            end
            return false, res or "custom_sender_failed"
        end
        if type(sendServerCommand) == "function" then
            if player ~= nil then
                sendServerCommand(player, moduleId, command, payload or {})
            else
                sendServerCommand(moduleId, command, payload or {})
            end
            Transport._stats.socketSentToClient = Transport._stats.socketSentToClient + 1
            return true, "socket_sent"
        end
        return false, "send_server_command_unavailable"
    end

    return false, "no_client_delivery_path"
end

function Transport.BroadcastToPlayers(playersOrFilter, moduleId, command, payload, opts)
    local sent = 0
    if type(playersOrFilter) == "table" then
        for i = 1, #playersOrFilter do
            local p = playersOrFilter[i]
            if p ~= nil then
                local ok = Transport.SendToClient(p, moduleId, command, payload, opts)
                if ok then sent = sent + 1 end
            end
        end
        return sent
    end

    local filterFn = type(playersOrFilter) == "function" and playersOrFilter or nil
    Players.ForEachAuthorityPlayer(function(player)
        if not filterFn or filterFn(player) == true then
            local ok = Transport.SendToClient(player, moduleId, command, payload, opts)
            if ok then sent = sent + 1 end
        end
    end)
    return sent
end

function Transport.FlushLoopback(budget)
    if Transport._flushing then
        return 0
    end
    local limit = tonumber(budget) or Transport.DEFAULT_FLUSH_BUDGET
    if limit < 1 then return 0 end

    Transport._flushing = true
    local processed = 0

    while processed < limit and Transport._authorityHead <= Transport._authorityTail do
        local idx = Transport._authorityHead
        local item = Transport._authorityQueue[idx]
        Transport._authorityQueue[idx] = nil
        Transport._authorityHead = idx + 1
        if item then
            Transport._stats.authorityLoopbackDelivered =
                Transport._stats.authorityLoopbackDelivered + 1
            dispatchServerHandler(
                item.moduleId,
                item.command,
                item.player,
                item.payload,
                "loopback",
                item.fallbackTriggerEvent
            )
            processed = processed + 1
        end
    end
    if Transport._authorityHead > Transport._authorityTail then
        Transport._authorityHead = 1
        Transport._authorityTail = 0
    end

    while processed < limit and Transport._clientHead <= Transport._clientTail do
        local idx = Transport._clientHead
        local item = Transport._clientQueue[idx]
        Transport._clientQueue[idx] = nil
        Transport._clientHead = idx + 1
        if item then
            Transport._stats.clientLoopbackDelivered =
                Transport._stats.clientLoopbackDelivered + 1
            dispatchClientHandler(
                item.moduleId,
                item.command,
                item.payload,
                "loopback",
                item.fallbackTriggerEvent
            )
            processed = processed + 1
        end
    end
    if Transport._clientHead > Transport._clientTail then
        Transport._clientHead = 1
        Transport._clientTail = 0
    end

    Transport._flushing = false
    return processed
end

function Transport.PendingCount()
    local authPending = math.max(0, (Transport._authorityTail - Transport._authorityHead) + 1)
    local clientPending = math.max(0, (Transport._clientTail - Transport._clientHead) + 1)
    return authPending + clientPending, authPending, clientPending
end

function Transport.GetStats()
    return Transport._stats
end

function Transport.ResetForTests(opts)
    opts = type(opts) == "table" and opts or nil
    Util.clearTable(Transport._authorityQueue)
    Transport._authorityHead = 1
    Transport._authorityTail = 0
    Util.clearTable(Transport._clientQueue)
    Transport._clientHead = 1
    Transport._clientTail = 0
    Transport._flushing = false
    Transport._inFallbackTrigger = false
    Transport._inFallbackServerTrigger = false
    Transport._stats = defaultStats()
    if opts and opts.clearHandlers == true then
        Util.clearTable(Transport._serverHandlers)
        Util.clearTable(Transport._clientHandlers)
    end
    if opts and opts.resetHooks == true then
        Transport._hooksInstalled = false
        Transport._tickSubscribed = false
    end
    return true
end

Transport.InstallHooks()

return Transport
