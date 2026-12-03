local T = require "tests/support/test"
T.addPackagePaths()

local COMMON_SHARED = T.layerRoot("common_shared")
local VERSIONED_SHARED = T.layerRoot("runtime_shared")
package.path = COMMON_SHARED .. "?.lua;"
    .. VERSIONED_SHARED .. "?.lua;"
    .. package.path

local function assertEqual(actual, expected, msg)
    if actual ~= expected then
        error((msg or "mismatch") .. ": expected=" .. tostring(expected) .. " actual=" .. tostring(actual))
    end
end

local eventCallbacks = {}
local function makeEvent(name)
    eventCallbacks[name] = {}
    return {
        Add = function(fn)
            eventCallbacks[name][#eventCallbacks[name] + 1] = fn
        end,
        Remove = function(fn)
            local list = eventCallbacks[name]
            for i = #list, 1, -1 do
                if list[i] == fn then table.remove(list, i) end
            end
        end,
        Fire = function(...)
            local copy = {}
            for i = 1, #eventCallbacks[name] do copy[i] = eventCallbacks[name][i] end
            for i = 1, #copy do copy[i](...) end
        end,
    }
end

Events = {
    OnClientCommand = makeEvent("OnClientCommand"),
    OnServerCommand = makeEvent("OnServerCommand"),
    OnTick = makeEvent("OnTick"),
    OnPreUIDraw = makeEvent("OnPreUIDraw"),
}

local socketServerCommands = {}
local socketClientCommands = {}
local triggerEvents = {}

sendServerCommand = function(arg1, arg2, arg3, arg4)
    if arg4 ~= nil then
        socketServerCommands[#socketServerCommands + 1] = {
            player = arg1, moduleId = arg2, command = arg3, payload = arg4,
        }
    else
        socketServerCommands[#socketServerCommands + 1] = {
            player = nil, moduleId = arg1, command = arg2, payload = arg3,
        }
    end
end

sendClientCommand = function(player, moduleId, command, payload)
    socketClientCommands[#socketClientCommands + 1] = {
        player = player, moduleId = moduleId, command = command, payload = payload,
    }
end

triggerEvent = function(eventName, moduleId, command, payload)
    triggerEvents[#triggerEvents + 1] = {
        eventName = eventName, moduleId = moduleId, command = command, payload = payload,
    }
    if Events[eventName] then
        Events[eventName].Fire(moduleId, command, payload)
    end
end

local mockClient, mockServer = false, false
isClient = function() return mockClient end
isServer = function() return mockServer end

local hostP = { id = "host", getX = function() return 10 end, getY = function() return 20 end }
local remoteP = { id = "remote", getX = function() return 30 end, getY = function() return 40 end }
local localPlayers = { [0] = hostP }
local onlinePlayers = {}

getNumActivePlayers = function() return 1 end
getSpecificPlayer = function(idx) return localPlayers[idx or 0] end
getOnlinePlayers = function()
    return {
        size = function() return #onlinePlayers end,
        get = function(_, i) return onlinePlayers[i + 1] end,
    }
end

local Util = require "PsychopatzCore/Collections/PC_Util"
local TickBusMod = require "PsychopatzCore/Events/PC_TickBus"
local Transport = require "PsychopatzCore/Runtime/PC_Transport"
Transport.ValidatePayloads = true

local function clearMocks()
    socketServerCommands = {}
    socketClientCommands = {}
    triggerEvents = {}
end

-- 1. SINGLEPLAYER: non-reentrant loopback, exact-once delivery, zero sockets
mockClient, mockServer = false, false
localPlayers = { [0] = hostP }
onlinePlayers = {}
Transport.ResetForTests({ clearHandlers = true })
clearMocks()

local spServerCalls = {}
local spClientCalls = {}
local inServerTick = true

Transport.RegisterServerHandler("TestMod", "Ping", function(player, payload, meta)
    assertEqual(inServerTick, false, "SP authority loopback must not re-enter mid-tick")
    spServerCalls[#spServerCalls + 1] = { player = player, payload = payload, origin = meta.origin }
    -- Replying from inside a server handler queues onto client loopback
    Transport.SendToClient(player, "TestMod", "Pong", { echo = payload.seq })
end)

Transport.RegisterClientHandler("TestMod", "Pong", function(payload, meta)
    spClientCalls[#spClientCalls + 1] = { payload = payload, origin = meta.origin }
end)

local ok1, r1 = Transport.SendToAuthority("TestMod", "Ping", { seq = 1 }, hostP)
assertEqual(ok1, true, "SP SendToAuthority succeeded")
assertEqual(r1, "loopback_queued", "SP SendToAuthority queued")
assertEqual(#spServerCalls, 0, "Zero mid-tick synchronous re-entrancy")
assertEqual(#socketClientCommands, 0, "Zero client socket calls in SP")

-- End of server tick: TickBus drains loopback
inServerTick = false
TickBusMod.TickBus.Pump()
assertEqual(#spServerCalls, 1, "SP server handler invoked exactly once")
assertEqual(spServerCalls[1].origin, "loopback", "SP server origin")
assertEqual(#spClientCalls, 1, "SP client reply handler invoked exactly once")
assertEqual(spClientCalls[1].payload.echo, 1, "SP echo value matched")
assertEqual(spClientCalls[1].origin, "loopback", "SP client origin")
assertEqual(#socketServerCommands, 0, "Zero server socket calls in SP")
assertEqual(#triggerEvents, 0, "Zero fallback triggerEvent calls when client handler is registered")

-- 2. LISTEN_HOST: host gets loopback ONLY, remote gets sendServerCommand ONLY (zero double delivery)
mockClient, mockServer = true, true
localPlayers = { [0] = hostP }
onlinePlayers = { hostP, remoteP }
Transport.ResetForTests({ clearHandlers = true })
clearMocks()

local hostClientDeliveries = {}
Transport.RegisterClientHandler("TestMod", "StateSync", function(payload)
    hostClientDeliveries[#hostClientDeliveries + 1] = payload
end)

local sentCount = Transport.BroadcastToPlayers(nil, "TestMod", "StateSync", { rev = 42 })
assertEqual(sentCount, 2, "Listen-Host broadcast reached host + remote")
assertEqual(#hostClientDeliveries, 0, "Host loopback deferred until drain")
assertEqual(#socketServerCommands, 1, "Exactly 1 socket sendServerCommand for remote player only")
assertEqual(socketServerCommands[1].player, remoteP, "Socket targeted remote player only")

Transport.FlushLoopback()
assertEqual(#hostClientDeliveries, 1, "Host received loopback exactly once")
assertEqual(hostClientDeliveries[1].rev, 42, "Host received rev=42")
assertEqual(#socketServerCommands, 1, "Still exactly 1 socket command (zero double delivery)")

-- 3. DEDICATED_SERVER + REMOTE_CLIENT full socket round-trip
Transport.ResetForTests({ clearHandlers = true })
clearMocks()

local dedServerReceived = {}
local remClientReceived = {}
Transport.RegisterServerHandler("TestMod", "TradeReq", function(player, payload, meta)
    dedServerReceived[#dedServerReceived + 1] = { player = player, payload = payload, origin = meta.origin }
end)
Transport.RegisterClientHandler("TestMod", "TradeRes", function(payload, meta)
    remClientReceived[#remClientReceived + 1] = { payload = payload, origin = meta.origin }
end)

-- Remote client sends request -> socket
mockClient, mockServer = true, false
localPlayers = { [0] = remoteP }
onlinePlayers = { remoteP }
local cOk, cReason = Transport.SendToAuthority("TestMod", "TradeReq", { item = "Bandage" }, remoteP)
assertEqual(cOk, true, "Remote client SendToAuthority ok")
assertEqual(cReason, "socket_sent", "Remote client used socket")
assertEqual(#socketClientCommands, 1, "1 client socket packet")

-- Dedicated server receives OnClientCommand and replies -> socket
mockClient, mockServer = false, true
localPlayers = {}
onlinePlayers = { remoteP }
local reqPkt = socketClientCommands[1]
Events.OnClientCommand.Fire(reqPkt.moduleId, reqPkt.command, reqPkt.player, reqPkt.payload)
assertEqual(#dedServerReceived, 1, "Dedicated server received client packet")
assertEqual(dedServerReceived[1].origin, "socket", "Dedicated server origin")

local sOk, sReason = Transport.SendToClient(remoteP, "TestMod", "TradeRes", { accepted = true })
assertEqual(sOk, true, "Dedicated server SendToClient ok")
assertEqual(sReason, "socket_sent", "Dedicated server used socket")
assertEqual(#socketServerCommands, 1, "1 server socket packet")

-- Remote client receives OnServerCommand
mockClient, mockServer = true, false
local resPkt = socketServerCommands[1]
Events.OnServerCommand.Fire(resPkt.moduleId, resPkt.command, resPkt.payload)
assertEqual(#remClientReceived, 1, "Remote client received server packet")
assertEqual(remClientReceived[1].payload.accepted, true, "Remote client payload matched")
assertEqual(remClientReceived[1].origin, "socket", "Remote client origin")

-- 4. Flat-payload rejection & safeBoundary fault containment
mockClient, mockServer = false, false
localPlayers = { [0] = hostP }
onlinePlayers = {}
Transport.ResetForTests({ clearHandlers = true })
Util.ResetBoundariesForTests()
clearMocks()

local badOk, badErr = Transport.SendToClient(hostP, "TestMod", "Bad", { fn = function() end })
assertEqual(badOk, false, "Function payload rejected")
assertEqual(badErr, "payload_invalid_value_type:function", "Rejection reason")

local siblingRan = false
Transport.RegisterClientHandler("TestMod", "Broken", function()
    error("injected_transport_fault")
end)
Transport.RegisterClientHandler("TestMod", "Healthy", function(payload)
    siblingRan = (payload.ok == true)
end)

Transport.SendToClient(hostP, "TestMod", "Broken", { a = 1 })
Transport.SendToClient(hostP, "TestMod", "Healthy", { ok = true })
local flushed = Transport.FlushLoopback()
assertEqual(flushed, 2, "Both packets drained despite first handler throwing")
assertEqual(siblingRan, true, "Sibling packet still delivered after handler fault")
assertEqual(Transport.GetStats().handlerErrors, 1, "Handler error counted")
assertEqual(Util.GetBoundaryStatus("Transport.Client:TestMod:Broken").status, "DEGRADED",
    "Broken handler boundary marked DEGRADED")

print("psychopatz_unified_transport_smoke: PASS")
