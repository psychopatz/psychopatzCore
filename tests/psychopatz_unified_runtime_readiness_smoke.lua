local T = require "tests/support/test"
T.addPackagePaths()
T.installMemoryStorage()

local VERSIONED_SERVER = T.layerRoot("runtime_server")
local VERSIONED_SHARED = T.layerRoot("runtime_shared")
local COMMON_SHARED = T.layerRoot("common_shared")
package.path = VERSIONED_SERVER .. "?.lua;"
    .. VERSIONED_SHARED .. "?.lua;"
    .. COMMON_SHARED .. "?.lua;"
    .. package.path

local function assertEqual(actual, expected, msg)
    if actual ~= expected then
        error((msg or "mismatch") .. ": expected=" .. tostring(expected) .. " actual=" .. tostring(actual))
    end
end

-- Mock PZ event registry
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
                if list[i] == fn then
                    table.remove(list, i)
                end
            end
        end,
        Fire = function(...)
            local copy = {}
            for i = 1, #eventCallbacks[name] do
                copy[i] = eventCallbacks[name][i]
            end
            for i = 1, #copy do
                copy[i](...)
            end
        end,
        Count = function()
            return #eventCallbacks[name]
        end,
    }
end

Events = {
    OnInitGlobalModData = makeEvent("OnInitGlobalModData"),
    OnServerStarted = makeEvent("OnServerStarted"),
    OnGameStart = makeEvent("OnGameStart"),
    OnCreatePlayer = makeEvent("OnCreatePlayer"),
    OnClientCommand = makeEvent("OnClientCommand"),
    OnResetLua = makeEvent("OnResetLua"),
    OnSave = makeEvent("OnSave"),
    OnTick = makeEvent("OnTick"),
    OnPreUIDraw = makeEvent("OnPreUIDraw"),
    OnZombieUpdate = makeEvent("OnZombieUpdate"),
    OnWorldSound = makeEvent("OnWorldSound"),
    OnAmbientSound = makeEvent("OnAmbientSound"),
    OnDeviceText = makeEvent("OnDeviceText"),
    OnThunderEvent = makeEvent("OnThunderEvent"),
    LoadGridsquare = makeEvent("LoadGridsquare"),
}

local roots = {}
ModData = {
    getOrCreate = function(key)
        roots[key] = roots[key] or {}
        return roots[key]
    end,
    get = function(key) return roots[key] end,
}

local worldHours = 12.5
getGameTime = function()
    return { getWorldAgeHours = function() return worldHours end }
end

local mockClient = false
local mockServer = false
isClient = function() return mockClient end
isServer = function() return mockServer end

local localPlayers = {}
local onlinePlayers = {}
local getSpecificCalls = 0
getNumActivePlayers = function() return 1 end
getSpecificPlayer = function(idx)
    getSpecificCalls = getSpecificCalls + 1
    return localPlayers[idx or 0]
end
getOnlinePlayers = function()
    return {
        size = function() return #onlinePlayers end,
        get = function(_, i) return onlinePlayers[i + 1] end,
    }
end

local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
local Resolver = require "PsychopatzCore/Kernel/PC_CapabilityResolver"
local Util = require "PsychopatzCore/Collections/PC_Util"
local Players = require "PsychopatzCore/Runtime/PC_Players"
local TickBusMod = require "PsychopatzCore/Events/PC_TickBus"
local WorldReadiness = require "PsychopatzCore/Runtime/PC_WorldReadiness"
local EngineSignals = require "PsychopatzCore/Events/PC_EngineSignals"
local BootstrapServer = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldBootstrapServer"

local function makePlayer(id, x, y, z, isLocal)
    return {
        id = id,
        getX = function() return x end,
        getY = function() return y end,
        getZ = function() return z or 0 end,
        isLocalPlayer = isLocal ~= nil and function() return isLocal end or nil,
    }
end

-- 1. Verify all 4 topology modes and PC_CapabilityResolver SP fix
local hostP = makePlayer("host", 100, 200, 0)
local remoteP = makePlayer("remote", 300, 400, 0)

-- SINGLEPLAYER
mockClient, mockServer = false, false
localPlayers = { [0] = hostP }
onlinePlayers = {}
assertEqual(RuntimeRole.GetMode(), "SINGLEPLAYER", "SP mode")
assertEqual(RuntimeRole.HasServerAuthority(), true, "SP HasServerAuthority")
assertEqual(RuntimeRole.HasLocalClient(), true, "SP HasLocalClient")
assertEqual(RuntimeRole.HasRemoteClients(), false, "SP HasRemoteClients")
assertEqual(RuntimeRole.IsLocalPlayer(hostP), true, "SP local player")
assertEqual(RuntimeRole.IsLocalPlayer(remoteP), false, "SP non-local player")
assertEqual(Resolver.IsRoleEligible({ roles = { server = true } }), true,
    "PC_CapabilityResolver must admit server capabilities in SP")
assertEqual(Resolver.IsRoleEligible({ roles = { client = true } }), true,
    "PC_CapabilityResolver must admit client capabilities in SP")

-- LISTEN_HOST
mockClient, mockServer = true, true
localPlayers = { [0] = hostP }
onlinePlayers = { hostP, remoteP }
assertEqual(RuntimeRole.GetMode(), "LISTEN_HOST", "Listen-Host mode")
assertEqual(RuntimeRole.HasServerAuthority(), true, "Listen-Host HasServerAuthority")
assertEqual(RuntimeRole.HasLocalClient(), true, "Listen-Host HasLocalClient")
assertEqual(RuntimeRole.HasRemoteClients(), true, "Listen-Host HasRemoteClients")
assertEqual(RuntimeRole.IsLocalPlayer(hostP), true, "Listen-Host local host player")
assertEqual(RuntimeRole.IsLocalPlayer(remoteP), false, "Listen-Host remote player")
assertEqual(Players.GetOnlineCount(), 2, "Listen-Host deduplicates host + remote")

-- DEDICATED_SERVER
mockClient, mockServer = false, true
localPlayers = {}
onlinePlayers = { remoteP }
getSpecificCalls = 0
assertEqual(RuntimeRole.GetMode(), "DEDICATED_SERVER", "Dedicated mode")
assertEqual(RuntimeRole.HasServerAuthority(), true, "Dedicated HasServerAuthority")
assertEqual(RuntimeRole.HasLocalClient(), false, "Dedicated HasLocalClient")
assertEqual(RuntimeRole.HasRemoteClients(), true, "Dedicated HasRemoteClients")
assertEqual(RuntimeRole.IsLocalPlayer(remoteP), false, "Dedicated has no local player")
assertEqual(Players.GetOnlineCount(), 1, "Dedicated online count")
assertEqual(getSpecificCalls, 0, "Dedicated server must never call getSpecificPlayer(0)")
assertEqual(Resolver.IsRoleEligible({ roles = { server = true } }), true, "Dedicated server cap")
assertEqual(Resolver.IsRoleEligible({ roles = { client = true } }), false, "Dedicated rejects client cap")

-- REMOTE_CLIENT
mockClient, mockServer = true, false
localPlayers = { [0] = hostP }
onlinePlayers = { hostP, remoteP }
assertEqual(RuntimeRole.GetMode(), "REMOTE_CLIENT", "Remote client mode")
assertEqual(RuntimeRole.HasServerAuthority(), false, "Remote client HasServerAuthority")
assertEqual(RuntimeRole.HasLocalClient(), true, "Remote client HasLocalClient")
assertEqual(RuntimeRole.HasRemoteClients(), false, "Remote client HasRemoteClients")
assertEqual(Resolver.IsRoleEligible({ roles = { server = true } }), false, "Remote client rejects server cap")
assertEqual(Resolver.IsRoleEligible({ roles = { client = true } }), true, "Remote client admits client cap")

-- 2. Dedicated MP 0-player startup -> idle ticks -> delayed remote player join
mockClient, mockServer = false, true
localPlayers = {}
onlinePlayers = {}
WorldReadiness.Reset()
BootstrapServer.ResetForTests()

local stagesSeen = {}
local orderSeen = {}
WorldReadiness.OnPersistenceLoaded("test.persist", function(ctx)
    stagesSeen[#stagesSeen + 1] = "PERSISTENCE_LOADED"
    orderSeen[#orderSeen + 1] = "persist"
end, 10)
WorldReadiness.OnWorldAnchored("test.anchor_after_core", function(ctx)
    stagesSeen[#stagesSeen + 1] = "WORLD_ANCHORED"
    orderSeen[#orderSeen + 1] = "anchor_after_core"
    assert(BootstrapServer.Completed == true, "Core bootstrap must run before priority 50 adopters")
end, 50)
WorldReadiness.OnSimulationReady("test.sim", function(ctx)
    stagesSeen[#stagesSeen + 1] = "SIMULATION_ACTIVE"
    orderSeen[#orderSeen + 1] = "sim"
end, 10)

Events.OnServerStarted.Fire()
assertEqual(WorldReadiness.GetStage(), "PERSISTENCE_LOADED",
    "Dedicated MP with 0 players stays in PERSISTENCE_LOADED")
assertEqual(BootstrapServer.Completed == true, false,
    "SurvivorWorld bootstrap must NOT fail/run with 0 players")
assertEqual(BootstrapServer.LastStatus, nil,
    "Zero failed bootstrap attempts before anchor")

-- 50 idle ticks with 0 players: stays cleanly in PERSISTENCE_LOADED
for _ = 1, 50 do
    TickBusMod.TickBus.Pump()
end
assertEqual(WorldReadiness.GetStage(), "PERSISTENCE_LOADED",
    "50 idle ticks with 0 players stays in PERSISTENCE_LOADED")

-- Delayed remote player connects -> anchor probe picks up player
onlinePlayers = { makePlayer("mp_joiner", 10500, 9800, 0) }
for _ = 1, 20 do
    TickBusMod.TickBus.Pump()
end
assertEqual(WorldReadiness.GetStage(), "SIMULATION_ACTIVE",
    "Delayed MP player join advances readiness to SIMULATION_ACTIVE")
assertEqual(BootstrapServer.Completed, true,
    "SurvivorWorld bootstrapped exactly once on delayed MP join")
assert(BootstrapServer.LastStatus and BootstrapServer.LastStatus.active == true,
    "Bootstrap status active")
assert(BootstrapServer.LastStatus.counts.communities > 0, "Communities generated")
assert(BootstrapServer.LastStatus.counts.groups > 0, "Groups generated")
assertEqual(#orderSeen, 3, "All 3 readiness stages fired in order")
assertEqual(orderSeen[1], "persist", "stage 1")
assertEqual(orderSeen[2], "anchor_after_core", "stage 2")
assertEqual(orderSeen[3], "sim", "stage 3")

-- Late subscriber replays immediately
local lateReplayed = false
WorldReadiness.OnSimulationReady("test.late", function(ctx)
    lateReplayed = (ctx.stage == "SIMULATION_ACTIVE" and ctx.anchor and ctx.anchor.x == 10500)
end, 90)
assertEqual(lateReplayed, true, "Late OnSimulationReady subscriber must replay immediately")

-- Verify OnCreatePlayer(playerIndex, player) 2-argument signature:
-- In SP, OnCreatePlayer defers until OnGameStart (after IsoPlayer:updateUsername());
-- once persistence is loaded or in Listen-Host/MP, OnCreatePlayer(0, player) extracts 2nd arg.
mockClient, mockServer = false, false
local spPlayer = makePlayer("sp_hero", 420, 840, 0)
localPlayers = { [0] = spPlayer }
onlinePlayers = {}
WorldReadiness.Reset()
Events.OnCreatePlayer.Fire(0, spPlayer)
assertEqual(WorldReadiness.GetStage(), "BOOTING",
    "SP OnCreatePlayer defers until OnGameStart (after IsoPlayer:updateUsername)")
Events.OnGameStart.Fire()
assertEqual(WorldReadiness.GetStage(), "SIMULATION_ACTIVE",
    "SP OnGameStart anchors world cleanly")
assertEqual(WorldReadiness.GetAnchor().x, 420, "SP OnGameStart extracted local player anchor")

mockClient, mockServer = true, true
localPlayers = {}
onlinePlayers = {}
WorldReadiness.Reset()
local lhPlayer = makePlayer("lh_hero", 512, 768, 0)
Events.OnCreatePlayer.Fire(0, lhPlayer)
assertEqual(WorldReadiness.GetStage(), "SIMULATION_ACTIVE",
    "OnCreatePlayer(0, player) anchors Listen-Host world cleanly")
assertEqual(WorldReadiness.GetAnchor().x, 512, "OnCreatePlayer extracted 2nd arg player anchor")

-- 3. PC_EngineSignals SP OnWorldSound(Alarm) vs MP OnAmbientSound("burglar2") parity + dedupe
EngineSignals.Reset({ clearSubscribers = true })
local alarms = {}
local metas = {}
EngineSignals.Subscribe("HOUSE_ALARM", "test.alarm", function(sig)
    alarms[#alarms + 1] = sig
end, 10)
EngineSignals.Subscribe("AMBIENT_META", "test.meta", function(sig)
    metas[#metas + 1] = sig
end, 10)

local fakeAlarmSource = { __class = "zombie.iso.Alarm" }
Events.OnWorldSound.Fire(1000, 2000, 0, 80, 100, fakeAlarmSource)
assertEqual(#alarms, 1, "SP OnWorldSound(Alarm) emitted HOUSE_ALARM")
assertEqual(alarms[1].category, "house_alarm", "SP alarm category")

-- Same quantized location & minute via MP OnAmbientSound("burglar2") is deduplicated
Events.OnAmbientSound.Fire("burglar2", 1002, 2001)
assertEqual(#alarms, 1, "Duplicate same-window HOUSE_ALARM deduplicated")

-- Ongoing SP OnWorldSound pulse after >= 1.5s advances to subscribers for retry/silence tracking
local fakeNowMs = 10000
getTimestampMs = function() return fakeNowMs end
EngineSignals.Reset()
Events.OnWorldSound.Fire(1000, 2000, 0, 80, 100, fakeAlarmSource)
assertEqual(#alarms, 2, "Initial timed SP OnWorldSound(Alarm) emitted HOUSE_ALARM")
Events.OnWorldSound.Fire(1000, 2000, 0, 80, 100, fakeAlarmSource)
assertEqual(#alarms, 2, "Immediate same-origin burst deduplicated")
fakeNowMs = fakeNowMs + 2000
Events.OnWorldSound.Fire(1000, 2000, 0, 80, 100, fakeAlarmSource)
assertEqual(#alarms, 3, "Ongoing SP OnWorldSound pulse after 2s forwarded for retry/end tracking")
getTimestampMs = nil

-- Different location MP OnAmbientSound("burglar2") emits identical HOUSE_ALARM signal
Events.OnAmbientSound.Fire("burglar2", 1500, 2500)
assertEqual(#alarms, 4, "MP OnAmbientSound('burglar2') emitted HOUSE_ALARM")
assertEqual(alarms[4].type, "HOUSE_ALARM", "MP alarm type")
assertEqual(alarms[4].category, "house_alarm", "MP alarm category")

-- Meta sound
Events.OnAmbientSound.Fire("GunshotDistant", 1100, 2100)
assertEqual(#metas, 1, "Meta ambient sound emitted")
assertEqual(metas[1].category, "gunshot", "Meta ambient category")

-- 4. PC_Util Kahlua2 safety: sort 2,500 items, sortedKeys, assertFlatPayload, safeBoundary
local bigList = {}
for i = 1, 2500 do
    bigList[i] = (i % 50 == 0) and 42 or (2501 - i)
end
Util.sort(bigList)
for i = 2, #bigList do
    assert(bigList[i - 1] <= bigList[i], "Util.sort ordering broken at " .. tostring(i))
end

local keys = Util.sortedKeys({ z = 1, a = 2, m = 3 })
assertEqual(keys[1], "a", "sortedKeys[1]")
assertEqual(keys[2], "m", "sortedKeys[2]")
assertEqual(keys[3], "z", "sortedKeys[3]")

assertEqual(Util.hasMethod(spPlayer, "getX"), true, "hasMethod true")
assertEqual(Util.hasMethod(spPlayer, "missingFn"), false, "hasMethod false")
assertEqual(Util.isClass(fakeAlarmSource, "Alarm"), true, "isClass suffix match")

local flatOk = Util.assertFlatPayload({ a = 1, b = "ok", c = { 1, 2, 3 } })
assertEqual(flatOk, true, "flat payload valid")

local cyclic = { a = 1 }
cyclic.self = cyclic
local cycOk, cycErr = Util.assertFlatPayload(cyclic)
assertEqual(cycOk, false, "cyclic payload rejected")
assertEqual(cycErr, "payload_cycle_detected", "cycle reason")

local fnOk, fnErr = Util.assertFlatPayload({ cb = function() end })
assertEqual(fnOk, false, "function payload rejected")
assertEqual(fnErr, "payload_invalid_value_type:function", "function reason")

local sparseOk, sparseErr = Util.assertFlatPayload({ [1] = "a", [4] = "b" })
assertEqual(sparseOk, false, "sparse array rejected")
assertEqual(sparseErr, "payload_sparse_array", "sparse reason")

local mixedOk, mixedErr = Util.assertFlatPayload({ [1] = "a", foo = "b" })
assertEqual(mixedOk, false, "mixed keys rejected")
assertEqual(mixedErr, "payload_mixed_key_types", "mixed reason")

Util.ResetBoundariesForTests()
local bOk, bVal = Util.safeBoundary("test.ok_boundary", function(x, y) return x + y end, 3, 4)
assertEqual(bOk, true, "safeBoundary happy path")
assertEqual(bVal, 7, "safeBoundary return value")
assertEqual(Util.GetBoundaryStatus("test.ok_boundary").status, "OK", "boundary OK")

local fOk, fErr = Util.safeBoundary("test.bad_boundary", function() error("boom_injected") end)
assertEqual(fOk, false, "safeBoundary contains error")
assert(string.find(tostring(fErr), "boom_injected", 1, true), "safeBoundary preserves error text")
local st = Util.GetBoundaryStatus("test.bad_boundary")
assertEqual(st.status, "DEGRADED", "boundary marked DEGRADED")
assertEqual(st.errorCount, 1, "boundary errorCount")

-- 5. PC_TickBus ZombieUpdateBus and ChunkLoadBus
local zCalls, cCalls = 0, 0
TickBusMod.ZombieUpdateBus.Subscribe("test.z", function() zCalls = zCalls + 1 end, { priority = 10 })
TickBusMod.ChunkLoadBus.Subscribe("test.c", function() cCalls = cCalls + 1 end, { priority = 10 })
assertEqual(Events.OnZombieUpdate.Count(), 1, "ZombieUpdateBus attached")
assertEqual(Events.LoadGridsquare.Count(), 1, "ChunkLoadBus attached")
Events.OnZombieUpdate.Fire({})
Events.LoadGridsquare.Fire({})
assertEqual(zCalls, 1, "ZombieUpdateBus dispatched")
assertEqual(cCalls, 1, "ChunkLoadBus dispatched")
TickBusMod.ZombieUpdateBus.Unsubscribe("test.z")
TickBusMod.ChunkLoadBus.Unsubscribe("test.c")
assertEqual(Events.OnZombieUpdate.Count(), 0, "ZombieUpdateBus detached when empty")
assertEqual(Events.LoadGridsquare.Count(), 0, "ChunkLoadBus detached when empty")

print("psychopatz_unified_runtime_readiness_smoke: PASS")
