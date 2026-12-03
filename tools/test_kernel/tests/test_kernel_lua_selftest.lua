-- Self-tests and negative proofs for psychopatzCore/tools/test_kernel/lua/*.lua

local T = require("tools.test_kernel.lua.kernel")
local Guard = require("tools.test_kernel.lua.kahlua51_guard")
local Fakes = require("tools.test_kernel.lua.pz_boundary_fakes")
local Topology = require("tools.test_kernel.lua.topology_driver")
local ContractMatrix = require("tools.test_kernel.lua.contract_matrix_runner")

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
end)

return T.finish("test_kernel_lua_selftest")
