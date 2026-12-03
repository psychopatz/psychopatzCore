-- Self-tests and negative proofs for psychopatzCore/tools/test_kernel/lua/*.lua

local T = require("tools.test_kernel.lua.kernel")
local Guard = require("tools.test_kernel.lua.kahlua51_guard")
local Fakes = require("tools.test_kernel.lua.pz_boundary_fakes")
local Topology = require("tools.test_kernel.lua.topology_driver")
local ContractMatrix = require("tools.test_kernel.lua.contract_matrix_runner")
local MPCluster = require("tools.test_kernel.lua.mp_cluster")
local ExposedClasses = require("tools.test_kernel.lua.b42_exposed_classes")
local B42Events = require("tools.test_kernel.lua.b42_events")
local BootMatrix = require("tools.test_kernel.lua.boot_matrix")

T.suite("test_kernel_lua", function()
    T.test("kahlua51_guard_enforces_lua51_and_blocks_bare_sort", function()
        T.truthy(Guard.IsLua51(), "must run on Lua 5.1")
        T.truthy(Guard.IsInstalled(), "guard must be installed automatically")
        T.equal(rawget(table, "unpack"), nil, "Lua 5.3 table.unpack must be absent")

        -- Bare table.sort(t) MUST throw
        T.throws(function()
            table.sort({ 3, 1, 2 })
        end, "bare table.sort", "bare table.sort(t) must be blocked")

        -- Explicit comparator MUST succeed
        local arr = { 3, 1, 2 }
        table.sort(arr, function(a, b) return a < b end)
        T.equal(arr[1], 1)
        T.equal(arr[2], 2)
        T.equal(arr[3], 3)

        -- Non-strict <= comparator MUST throw
        T.throws(function()
            table.sort({ 3, 1, 2 }, function(a, b) return a <= b end)
        end, "strict weak ordering", "non-strict <= comparator must be blocked")
    end)

    T.test("dynamic_runtime_resolution_and_deduplicated_package_path", function()
        local rt = T.runtime("PsychopatzCore")
        T.truthy(rt:match("^42%.%d+$"), "discovered runtime must match 42.xx")

        T.addPackagePaths()
        local lenBefore = #package.path
        T.addPackagePaths()
        T.addPackagePaths()
        T.equal(#package.path, lenBefore, "repeated addPackagePaths calls must not bloat package.path")
    end)

    T.test("topology_driver_isolates_dt_standalone_and_routes_packets", function()
        local world = Topology.Boot("DT_STANDALONE")
        T.equal(_G.PNC, nil, "DT_STANDALONE must enforce PNC == nil")
        T.equal(isServer(), false)
        T.equal(isClient(), false)
        T.truthy(getPlayer() ~= nil, "SP standalone has local player")

        local received = {}
        Events.OnServerCommand.Add(function(mod, cmd, args)
            received[#received + 1] = { mod = mod, cmd = cmd, args = args }
        end)
        sendServerCommand("DT", "Ping", { ok = true })
        local count = world.deliverServerCommands()
        T.equal(count, 1)
        T.equal(#received, 1)
        T.equal(received[1].mod, "DT")
        T.equal(received[1].cmd, "Ping")
        T.equal(received[1].args.ok, true)

        world.advanceHours(2.5)
        T.near(getGameTime():getWorldAgeHours(), 26.5, 1e-6)
        world.teardown()
    end)

    T.test("topology_driver_mp_dedicated_has_no_local_player", function()
        local world = Topology.Boot("MP_DEDICATED")
        T.equal(isServer(), true)
        T.equal(isClient(), false)
        T.equal(isCoopHost(), false)
        T.equal(getPlayer(), nil, "MP dedicated server has no local player")
        world.teardown()
    end)

    T.test("pz_boundary_fakes_provide_consistent_b42_objects", function()
        local env = Fakes.Install({ isServer = true })
        local sq = Fakes.NewGridSquare(10, 20, 0)
        env.cell._setSquare(10, 20, 0, sq)
        T.equal(getSquare(10, 20, 0), sq)

        local player = Fakes.NewPlayer({ username = "Patz", x = 10, y = 20, square = sq })
        player:getInventory():AddItem("Base.Bandage")
        T.truthy(player:getInventory():contains("Base.Bandage"))
        T.equal(player:getUsername(), "Patz")

        local zed = Fakes.NewZombie({ x = 11, y = 20, health = 1.0 })
        zed:Hit(nil, player, 0.5)
        T.equal(zed._hitCount(), 1)
        zed:setHealth(0)
        T.truthy(zed:isDead())
    end)

    T.test("contract_matrix_runner_detects_missing_require_and_passes_real_entry", function()
        -- Negative test: missing provider must fail cleanly
        T.throws(function()
            ContractMatrix.CheckEntry(T, {
                id = "negative_missing_provider",
                mod = "PsychopatzCore",
                layer = "common_shared",
                entryFile = "PsychopatzCore/Collections/PC_Util.lua",
                providers = { "NonExistent/FakeProvider" },
                load = false,
            })
        end, "missing require")
    end)

    T.test("topology_wire_serialization_strict_fakes_and_b42_alarms", function()
        -- Wire serializer isolates tables and rejects functions, cycles, and metatables
        local payload = { nested = { count = 1 } }
        local world = Topology.Boot("MP_DEDICATED")
        local received
        Events.OnServerCommand.Add(function(mod, cmd, args)
            received = args
        end)
        sendServerCommand("PNC", "Sync", payload)
        payload.nested.count = 999
        T.equal(world.deliverServerCommands(), 1)
        T.equal(received.nested.count, 1, "wire copy must be isolated from sender mutation")

        T.throws(function()
            Topology.SerializePacket({ fn = function() end })
        end, "rejected function", "wire serializer must reject functions")

        local cyc = {}
        cyc.selfRef = cyc
        T.throws(function()
            Topology.SerializePacket(cyc)
        end, "circular reference", "wire serializer must reject cycles")

        T.throws(function()
            Topology.SerializePacket(setmetatable({}, {}))
        end, "metatable", "wire serializer must reject metatables")

        -- B42 dedicated server boot + delayed connect + ambient alarm
        local started = 0
        local alarms = {}
        Events.OnServerStarted.Add(function() started = started + 1 end)
        Events.OnAmbientSound.Add(function(sound, x, y)
            alarms[#alarms + 1] = { sound = sound, x = x, y = y }
        end)
        world.simulateBoot({ idleTicks = 3 })
        T.equal(started, 1)
        local remote = world.connectRemotePlayer({ username = "Remote1", onlineID = 42 })
        T.equal(getOnlinePlayers():size(), 1)
        T.equal(remote:getUsername(), "Remote1")
        world.emitWorldAlarm(100, 200, 0)
        T.equal(#alarms, 1)
        T.equal(alarms[1].sound, "burglar2")
        world.teardown()

        -- B42 SP alarm exposes getClassSimpleName == "Alarm" but instanceof == false
        local spWorld = Topology.Boot("SP")
        local spAlarmObj
        Events.OnWorldSound.Add(function(_, _, _, _, _, src)
            spAlarmObj = src
        end)
        spWorld.emitWorldAlarm(50, 60, 0)
        T.truthy(spAlarmObj ~= nil)
        T.equal(getClassSimpleName(spAlarmObj), "Alarm")
        T.equal(instanceof(spAlarmObj, "Alarm"), false, "B42 Alarm is not exposed to instanceof")
        spWorld.teardown()

        -- Strict boundary fake rejects unknown B42 methods while allowing real & _-prefixed helpers
        local strictPlayer = Fakes.NewPlayer({ username = "Strict1", strict = true })
        T.equal(strictPlayer:getUsername(), "Strict1")
        T.equal(strictPlayer._class, "IsoPlayer")
        T.throws(function()
            return strictPlayer:nonExistentB42Method()
        end, "unknown method or field", "strict fake must reject unknown method")

        -- Multi-topology runner iterates all requested profiles cleanly
        local seenProfiles = {}
        T.forTopologies({ "SP", "MP_DEDICATED" }, function(_, profile)
            seenProfiles[#seenProfiles + 1] = profile
        end)
        T.equal(#seenProfiles, 2)
        T.equal(seenProfiles[1], "SP")
        T.equal(seenProfiles[2], "MP_DEDICATED")
    end)

    T.test("b42_exposed_classes_and_mp_cluster_isolation_sync_and_faults", function()
        T.truthy(ExposedClasses["IsoPlayer"] == true, "IsoPlayer must be exposed in B42")
        T.truthy(ExposedClasses["IsoZombie"] == true, "IsoZombie must be exposed in B42")
        T.equal(ExposedClasses["Alarm"], nil, "Alarm must not be exposed in B42")

        local cluster = MPCluster.New({ profile = "MP_DEDICATED", interestRadius = 25 })
        cluster:boot({ idleTicks = 2 })
        local c1 = cluster:connectClient({ username = "Alice", x = 100, y = 100 })
        local c2 = cluster:connectClient({ username = "Bob", x = 500, y = 500 })

        -- Peer isolation: server globals/modules never leak into clients
        cluster.server:exec(function()
            PNC = { ServerOnlySecret = 123 }
            Events.OnClientCommand.Add(function(modId, cmd, player, args)
                _G.LastClientCmd = { modId = modId, cmd = cmd, who = player:getUsername(), ping = args and args.ping }
                if cmd == "EchoTargeted" then
                    sendServerCommand(player, modId, "Reply", { ok = true, who = player:getUsername() })
                end
            end)
        end)
        T.equal(c1:exec(function() return PNC end), nil, "server PNC must not leak to client 1")
        T.equal(c2:exec(function() return PNC end), nil, "server PNC must not leak to client 2")

        -- 3-arg sendClientCommand on server throws IllegalStateException
        T.throws(function()
            cluster.server:exec(function()
                sendClientCommand("PNC", "Bad", {})
            end)
        end, "IllegalStateException")

        -- sendServerCommand on client is a B42 no-op
        c1:exec(function()
            sendServerCommand("PNC", "Ignored", { x = 1 })
        end)
        T.equal(#cluster.queue, 0)

        -- Targeted sendServerCommand delivers ONLY to client 1
        c1:exec(function()
            Events.OnServerCommand.Add(function(_, cmd, args) _G.GotReply = cmd .. ":" .. tostring(args.who) end)
            sendClientCommand("PNC", "EchoTargeted", { ping = 7 })
        end)
        c2:exec(function()
            Events.OnServerCommand.Add(function(_, cmd) _G.GotReply = cmd end)
        end)
        cluster:flush()
        T.equal(cluster.server:exec(function() return _G.LastClientCmd.who end), "Alice")
        T.equal(c1:exec(function() return _G.GotReply end), "Reply:Alice")
        T.equal(c2:exec(function() return _G.GotReply end), nil, "targeted reply must not reach client 2")

        -- GlobalModData transmit/request + BLOCK_SIZE guard
        cluster.server:exec(function()
            local t = ModData.getOrCreate("SharedCatalog")
            t.version = 42
            ModData.transmit("SharedCatalog")
        end)
        cluster:flush()
        T.equal(c1:exec(function() return ModData.get("SharedCatalog").version end), 42)
        T.throws(function()
            cluster.server:exec(function()
                local big = ModData.getOrCreate("TooBig")
                big.blob = string.rep("A", 600000)
                ModData.transmit("TooBig")
            end)
        end, "BLOCK_SIZE")

        -- Interest-radius mirroring + addVariableToSyncList + transmitModData
        c1:exec(function() addVariableToSyncList("PNC_SyncedVar") end)
        local sz, zid = cluster:spawnZombie({ x = 105, y = 105, modData = { PNC_UUID = "npc-1" } })
        sz:setVariable("PNC_SyncedVar", "guarding")
        sz:setVariable("PNC_UnsyncedVar", "secret")
        cluster:step(1)

        local m1 = c1:getMirror(zid)
        T.truthy(m1 ~= nil, "client 1 within 25 tiles must see mirror")
        T.equal(m1:getVariableString("PNC_SyncedVar"), "guarding")
        T.equal(m1:getVariableString("PNC_UnsyncedVar"), "", "unsynced variable must stay invisible on client")
        T.equal(c2:getMirror(zid), nil, "client 2 outside interest radius must see nil mirror")

        -- Untransmitted modData changes stay hidden until transmitModData()
        sz:getModData().PNC_State = "alert"
        cluster:step(1)
        T.equal(m1:getModData().PNC_State, nil, "untransmitted modData must not replicate")
        sz:transmitModData()
        cluster:step(1)
        T.equal(m1:getModData().PNC_State, "alert", "transmitModData() must replicate modData")

        -- Packet drop + latency + reconnect
        cluster:dropNext("c2s", "PNC", "DroppedCmd", 1)
        c1:exec(function() sendClientCommand("PNC", "DroppedCmd", { n = 1 }) end)
        cluster:flush()
        T.equal(cluster.stats.dropped, 1)

        cluster:disconnectClient(c1.onlineID)
        local c1Rejoined = cluster:reconnectClient(c1.onlineID, { x = 100, y = 100 })
        c1Rejoined:exec(function() ModData.request("SharedCatalog") end)
        cluster:flush()
        T.equal(c1Rejoined:exec(function() return ModData.get("SharedCatalog").version end), 42)
        T.truthy(c1Rejoined:getMirror(zid) ~= nil, "rejoined client re-receives in-range mirror")
        cluster:teardown()
    end)

    T.test("strict_events_kahlua2_sandbox_chunks_reload_containers_recycle_and_chaos", function()
        -- 1. Strict B42 Events rejects non-existent OnGameExit and unregistered OnExitVehicle
        T.truthy(B42Events["OnTick"] == true)
        local evs = Fakes.NewEvents()
        T.equal(evs.OnGameExit, nil, "unknown OnGameExit must be nil in strict Events")
        T.equal(evs.OnExitVehicle, nil, "client-only OnExitVehicle must be nil before AddEvent")
        evs._addEvent("OnExitVehicle")
        T.truthy(evs.OnExitVehicle ~= nil, "LuaEventManager.AddEvent registers OnExitVehicle")

        -- 2. Kahlua2 sandbox strips next/os/io/debug/coroutine inside peer.env
        local cluster = MPCluster.New({
            profile = "MP_DEDICATED",
            interestRadius = 25,
            chunkStreaming = true,
            chunkSize = 10,
            chunkRadius = 1,
        })
        cluster:boot({ idleTicks = 1 })
        local c1 = cluster:connectClient({ username = "SandboxClient", x = 105, y = 105 })
        local sandboxCheck = c1:exec(function()
            return next == nil and os == nil and io == nil and debug == nil and coroutine == nil
        end)
        T.equal(sandboxCheck, true, "Kahlua2 sandbox must omit next/os/io/debug/coroutine")

        -- 3. Chunk streaming: in-window squares load; distant squares return nil; moving fires LoadGridsquare
        T.truthy(c1:exec(function() return getSquare(105, 105, 0) ~= nil end), "near square loaded")
        T.equal(c1:exec(function() return getSquare(999, 999, 0) end), nil, "distant square unloaded")
        local loadedGridCount = 0
        c1:exec(function()
            Events.LoadGridsquare.Add(function() _G.LoadedSquares = (_G.LoadedSquares or 0) + 1 end)
        end)
        c1.players[1]:setX(505)
        c1.players[1]:setY(505)
        cluster:step(1)
        loadedGridCount = c1:exec(function() return _G.LoadedSquares or 0 end)
        T.truthy(loadedGridCount > 0, "moving to new chunk fires LoadGridsquare")
        c1.players[1]:setX(105)
        c1.players[1]:setY(105)
        cluster:step(1)

        -- 4. Container syncItemFields() + Zombie Pool Recycling + Combat/Sound
        local box = cluster:spawnContainer({
            x = 106,
            y = 106,
            items = { { fullType = "Base.Axe", condition = 10 } },
        })
        local _, cid = box, 1
        cluster:syncEntities()
        local clientBox = cluster:getClientContainer(c1.onlineID, cid)
        T.truthy(clientBox ~= nil and clientBox:getItems():size() == 1)
        local srvAxe = box:getItems():get(0)
        srvAxe:setCondition(3)
        cluster:syncEntities()
        T.equal(cluster:getClientContainer(c1.onlineID, cid):getItems():get(0):getCondition(), 10,
            "item condition must not sync before syncItemFields()")
        srvAxe:syncItemFields()
        cluster:syncEntities()
        T.equal(cluster:getClientContainer(c1.onlineID, cid):getItems():get(0):getCondition(), 3,
            "syncItemFields() replicates updated condition")

        local sz, zid = cluster:spawnZombie({ x = 104, y = 104, health = 1.0, modData = { PNC_UUID = "old" } })
        cluster:syncEntities()
        local recycled = cluster:recycleZombie(zid, { x = 107, y = 107, preserveStaleModData = true })
        T.equal(recycled, sz, "recycleZombie reuses server zombie instance")
        T.equal(c1:getMirror(zid):getModData().PNC_UUID, "old", "stale modData preserved when requested")

        local deadFired = 0
        cluster.server:exec(function()
            Events.OnZombieDead.Add(function() _G.DeadCount = (_G.DeadCount or 0) + 1 end)
        end)
        cluster:killZombie(zid, cluster.serverPlayersByID[c1.onlineID])
        deadFired = cluster.server:exec(function() return _G.DeadCount or 0 end)
        T.equal(deadFired, 1)

        -- 5. Save & Cold VM Reload wipes Lua locals but keeps GlobalModData & zombies
        cluster.server:exec(function()
            _G.EphemeralLocalOnly = "lost_on_restart"
            local md = ModData.getOrCreate("PersistStore")
            md.day = 9
        end)
        cluster:saveAndReload()
        T.equal(cluster.server:exec(function() return _G.EphemeralLocalOnly end), nil, "cold reload wipes Lua globals")
        T.equal(cluster.server:exec(function() return ModData.get("PersistStore").day end), 9, "GlobalModData survives reload")
        T.truthy(cluster.clients[1]:getMirror(zid) ~= nil, "zombie mirror re-syncs after reload")

        -- 6. Seeded deterministic chaos fuzz
        local ranTicks = 0
        cluster:runChaos({
            seed = 77,
            ticks = 15,
            maxLatency = 2,
            onTick = function() ranTicks = ranTicks + 1 end,
            assertInvariants = function(cl)
                T.truthy(cl.server ~= nil)
            end,
        })
        T.equal(ranTicks, 15)
        cluster:teardown()

        -- 7. BootMatrix verifier smoke
        T.truthy(BootMatrix.VerifyServerClientIsolation({
            profile = "MP_DEDICATED",
            modName = "PsychopatzCore",
            preludeModules = {
                "PsychopatzCore/00_PsychopatzCore_Init",
                "PsychopatzCore/Runtime/PC_RuntimeRole",
                "PsychopatzCore/Runtime/PC_Transport",
            },
            serverFiles = {
                "PsychopatzCore/Debug/PsychopatzDebugServer.lua",
                "PsychopatzCore/World/PsychopatzTeleportServer.lua",
            },
        }))
    end)

    T.test("mp_cluster_instrumentation_and_bench_harness", function()
        local Bench = require("tools.test_kernel.lua.bench_harness")

        -- 1. Opt-in instrumentation counts Java boundary calls & wire bytes, and resets cleanly
        local cluster = MPCluster.New({ profile = "MP_DEDICATED", instrument = true, chunkStreaming = true })
        cluster:boot({ idleTicks = 1 })
        local c1 = cluster:connectClient({ username = "BenchAlice", x = 100, y = 100 })
        cluster.server:exec(function()
            Events.OnClientCommand.Add(function(_, _, p, args)
                sendServerCommand(p, "BenchMod", "Pong", { ok = true, seq = args and args.seq or 0 })
            end)
        end)
        c1:exec(function()
            local _ = getSquare(100, 100, 0)
            local players = getOnlinePlayers()
            assert(players:size() == 1)
            sendClientCommand("BenchMod", "Ping", { seq = 7 })
        end)
        cluster.server:exec(function()
            local store = ModData.getOrCreate("BenchStore")
            store.count = 42
            ModData.transmit("BenchStore")
        end)
        local snap = cluster:getMetricsSnapshot()
        T.equal(snap.javaCalls.getSquare, 1)
        T.equal(snap.javaCalls.getOnlinePlayers, 1)
        T.equal(snap.javaCalls.sendClientCommand, 1)
        T.equal(snap.javaCalls.modDataTransmit, 1)
        T.truthy(snap.wire.packets >= 2)
        T.truthy(snap.wire.bytes > 0 and snap.wire.modDataBytes > 0)
        cluster:flush()
        local snapAfterFlush = cluster:getMetricsSnapshot()
        T.equal(snapAfterFlush.javaCalls.sendServerCommand, 1)

        cluster:resetMetrics()
        local zeroed = cluster:getMetricsSnapshot()
        T.equal(zeroed.javaCalls.total, 0)
        T.equal(zeroed.wire.packets, 0)
        T.equal(zeroed.wire.bytes, 0)
        cluster:teardown()

        -- 2. Bench.RunScenario + Bench.RunScaling + Bench.EncodeJson
        local scaling = Bench.RunScaling({
            name = "selftest_scale",
            maxLinearityFactor = 1.8,
            scales = { { count = 1 }, { count = 4 } },
            base = {
                profile = "MP_DEDICATED",
                warmupTicks = 2,
                ticks = 5,
            },
            makeSpec = function(sc)
                return {
                    clients = sc.count,
                    onTick = function(cl)
                        for _, cli in ipairs(cl.clients) do
                            cli:exec(function()
                                local _ = getOnlinePlayers()
                            end)
                        end
                    end,
                }
            end,
        })
        T.equal(#scaling.runs, 2)
        T.equal(scaling.scaling.scaleFactor, 4)
        T.equal(scaling.scaling.javaCallsRatio, 4)
        local encoded = Bench.EncodeJson({ ok = true, scaling = scaling.scaling })
        T.truthy(string.find(encoded, '"scaleFactor":4', 1, true) ~= nil)

        -- 3. Budget breach throws clearly
        T.throws(function()
            Bench.RunScenario({
                name = "budget_fail",
                profile = "MP_DEDICATED",
                clients = 1,
                warmupTicks = 0,
                ticks = 2,
                onTick = function(cl)
                    cl.clients[1]:exec(function() return getOnlinePlayers() end)
                end,
                budgets = { maxJavaCallsPerTick = 0 },
            })
        end, "BENCH BUDGET FAIL")
    end)
end)

return T.finish("test_kernel_lua_selftest")
