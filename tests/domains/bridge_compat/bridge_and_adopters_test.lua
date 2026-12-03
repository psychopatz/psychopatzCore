-- Consolidated PsychopatzCore domain test suite: bridge_compat/bridge_and_adopters (6 cases)
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("bridge_compat.bridge_and_adopters", function()
    T.test("bridge_bootstrap_off", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local callbackCount = 0
        package.path = table.concat({
            (T.layerRoot("common_shared") .. "?.lua"),
            (T.layerRoot("runtime_shared") .. "?.lua"), package.path,
        }, ";")
        Events = { OnTick = { Add = function() callbackCount = callbackCount + 1 end } }
        getFileReader = function(name)
            if name ~= "PsychopatzCore_Bridge.txt" then return nil end
            local lines, index = { "config_version=1", "bridge_enabled=false" }, 0
            return { readLine = function() index = index + 1; return lines[index] end,
                close = function() end }
        end
        PsychopatzCore = {}
        local Bootstrap = require "PsychopatzCore/Bridge/PsychopatzBridgeBootstrap"
        assert(Bootstrap.Initialize() == false, "disabled bridge initialized")
        assert(callbackCount == 0, "disabled bridge registered update callback")
        assert(package.loaded["PsychopatzCore/Bridge/PsychopatzBridge"] == nil,
            "disabled bridge loaded runtime backend")
        print("psychopatz bridge OFF gate: ok")
    end)

    T.test("bridge_live_activation", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function equal(actual, expected, message)
            if actual ~= expected then error((message or "mismatch") .. ": expected="
                .. tostring(expected) .. " actual=" .. tostring(actual)) end
        end

        package.path = table.concat({
            (T.layerRoot("common_shared") .. "?.lua"),
            (T.layerRoot("runtime_shared") .. "?.lua"), package.path,
        }, ";")

        local mem = T.installMemoryStorage()
        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"

        local function setBridgeEnabled(flag)
            mem.files["local/core/bridge_config.json"] = assert(Json.Encode({
                config_version = 1,
                enabled = flag == true,
            }))
        end
        setBridgeEnabled(false)
        getTimeInMillis = function() return 5000 end
        Events = {
            OnTick = { Add = function() end, Remove = function() end },
            OnMainMenuEnter = { Add = function() end, Remove = function() end },
            OnResetLua = { Add = function() end, Remove = function() end },
        }

        -- The bridge must be hosted by the local client in multiplayer. This test
        -- intentionally exercises the pure-client role rather than single-player.
        isClient = function() return true end
        isServer = function() return false end

        local activationCallback = nil
        local unregistered = nil
        local Profiler = {
            IsRunning = function() return true end,
            IsSectionEnabled = function(section) return section == "performance" end,
            RegisterSampler = function(id, callback)
                activationCallback = callback
                return id == "PsychopatzCore.bridgeActivation"
            end,
            UnregisterSampler = function(id) unregistered = id return true end,
        }
        local Runtime = { GetRuntimeMetadata = function() return { id = "live-runtime" } end,
            ApplyCaptureConfig = function() return { applied = true } end }
        local Transport = { SLOT_COUNT = 16, WriteRuntime = function() return true end,
            ReadRequest = function() return nil end, WriteResponse = function() return true end }

        PsychopatzCore = { Profiler = Profiler, ProfilerBootstrap = Runtime }
        package.loaded["PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"] = Runtime
        package.loaded["PsychopatzCore/Bridge/PsychopatzBridgeFileTransport"] = Transport

        local Bootstrap = require "PsychopatzCore/Bridge/PsychopatzBridgeBootstrap"
        equal(Bootstrap.Initialize(), false, "disabled bridge activated")
        equal(type(activationCallback), "function", "active profiler did not install bridge probe")

        setBridgeEnabled(true)
        activationCallback()
        equal(Bootstrap.IsEnabled(), true, "bridge did not activate after config change")
        equal(unregistered, "PsychopatzCore.bridgeActivation", "activation probe remained registered")
        local capabilities = PsychopatzCore.Bridge.GetCapabilities()
        equal(capabilities["psychopatzcore.profiler"] ~= nil, true,
            "profiler live configuration command was not composed")
        equal(PsychopatzCore.Bridge.GetRuntimeInfo().authority, "multiplayer_client",
            "pure multiplayer client did not publish client bridge authority")

        print("psychopatz bridge pure-client live activation: ok")
    end)

    T.test("bridge", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function equal(actual, expected, message)
            if actual ~= expected then error((message or "mismatch") .. ": expected="
                .. tostring(expected) .. " actual=" .. tostring(actual)) end
        end

        package.path = table.concat({
            (T.layerRoot("common_shared") .. "?.lua"),
            (T.layerRoot("runtime_shared") .. "?.lua"), package.path,
        }, ";")

        local tickCallback
        local mainMenuCallback
        Events = {
            OnTick = { Add = function(callback) tickCallback = callback end,
                Remove = function(callback) if tickCallback == callback then tickCallback = nil end end },
            OnMainMenuEnter = {
                Add = function(callback) mainMenuCallback = callback end,
                Remove = function(callback) if mainMenuCallback == callback then mainMenuCallback = nil end end,
            },
            OnResetLua = { Add = function() end, Remove = function() end },
        }
        local now = 1000
        getTimeInMillis = function() return now end
        PsychopatzCore = {}
        local printed = {}
        local originalPrint = print
        print = function(message) printed[#printed + 1] = tostring(message) end

        local Protocol = require "PsychopatzCore/Bridge/PsychopatzBridgeProtocol"
        local valid = Protocol.Decode('{"protocol_version":1,"request_id":"request01","namespace":"psychopatzcore.bridge","command":"ping","arguments":{}}')
        equal(valid.command, "ping", "valid JSON request")
        equal(Protocol.Decode("{"), nil, "malformed JSON accepted")
        local ok, code = Protocol.ValidateRequest({ protocol_version = 2, request_id = "request02",
            namespace = "psychopatzcore.bridge", command = "ping", arguments = {} })
        equal(ok, nil, "unsupported protocol accepted")
        equal(code, "UNSUPPORTED_PROTOCOL", "unsupported protocol code")

        local requests, responses = {}, {}
        local transport
        transport = {
            SLOT_COUNT = 16,
            ReadRequest = function(slot) local request = requests[slot]; requests[slot] = nil; return request end,
            WriteResponse = function(slot, response) responses[slot] = response; return true end,
            WriteRuntime = function(runtime) transport.runtime = runtime; return true end,
        }
        local Bridge = require "PsychopatzCore/Bridge/PsychopatzBridge"
        equal(Bridge.Initialize({ runtimeID = "runtime-new", configFingerprint = "v1|true|file|250",
            pollIntervalMs = 250, transport = transport, authority = "server" }), true, "bridge init")
        equal(type(tickCallback), "function", "enabled bridge did not register tick")
        equal(transport.runtime.lifecycle, "READY", "runtime state")

        requests[0] = { message_type = "request", protocol_version = 1, request_id = "request03",
            namespace = "psychopatzcore.bridge", command = "ping",
            arguments = { console_marker = "desktop-test-42" } }
        Bridge.ProcessPendingRequests()
        equal(responses[0].status, "ok", "ping failed")
        equal(responses[0].result.runtime_id, "runtime-new", "ping runtime")
        equal(responses[0].result.console_marker, "desktop-test-42", "ping marker response")
        equal(string.find(printed[#printed], "external_ping marker=desktop%-test%-42") ~= nil,
            true, "ping did not write console confirmation")
        local printCount = #printed
        requests[0] = { message_type = "request", protocol_version = 1, request_id = "request03",
            namespace = "psychopatzcore.bridge", command = "ping",
            arguments = { console_marker = "desktop-test-42" } }
        Bridge.ProcessPendingRequests()
        equal(#printed, printCount, "duplicate request executed ping twice")
        equal(responses[0].result.console_marker, "desktop-test-42", "cached response missing")

        requests[1] = { message_type = "request", protocol_version = 1, request_id = "request04",
            target_runtime_id = "runtime-old", namespace = "psychopatzcore.bridge",
            command = "ping", arguments = {} }
        Bridge.ProcessPendingRequests()
        equal(responses[1].error.code, "STALE_RUNTIME", "stale runtime executed")

        requests[2] = { message_type = "request", protocol_version = 1, request_id = "request05",
            target_runtime_id = "runtime-new", namespace = "future.mod",
            command = "missing", arguments = {} }
        Bridge.ProcessPendingRequests()
        equal(responses[2].error.code, "UNKNOWN_NAMESPACE", "unknown namespace response")

        local registered = Bridge.RegisterCommand("example.debug", "inspect", {
            readOnly = true, handler = function(_, arguments) return { value = arguments.value } end,
        })
        equal(registered, true, "command registration")
        equal(Bridge.RegisterCommand("example.debug", "inspect", { handler = function() end }), false,
            "duplicate command replaced")
        requests[3] = { message_type = "request", protocol_version = 1, request_id = "request06",
            target_runtime_id = "runtime-new", namespace = "example.debug",
            command = "inspect", arguments = { value = 42 } }
        Bridge.ProcessPendingRequests()
        equal(responses[3].result.value, 42, "registered handler")
        equal(Bridge.GetCapabilities()["example.debug"].commands[1].name, "inspect", "capability discovery")

        local toolRegistered = Bridge.RegisterTool("example.debug", "inspect_tool", {
            type = "function", ["function"] = {
                name = "inspect_tool", description = "Inspect a debug value.",
                parameters = { type = "object", properties = {}, additionalProperties = false },
            },
        })
        equal(toolRegistered, true, "tool registration")
        local catalog = Bridge.GetToolCatalog()
        equal(catalog.catalog_version, 1, "tool catalog revision")
        equal(catalog.tools[1].id, "example.debug:inspect_tool", "tool catalog entry")
        equal(transport.runtime.tool_catalog_id, catalog.catalog_id, "runtime catalog fingerprint")

        requests[4] = { message_type = "request", protocol_version = 1, request_id = "request07",
            target_runtime_id = "runtime-new", namespace = "psychopatzcore.bridge",
            command = "toolCatalog", arguments = {} }
        Bridge.ProcessPendingRequests()
        equal(responses[4].result.catalog_id, catalog.catalog_id, "tool catalog command")

        equal(Bridge.RegisterPacketChannel("example.debug", "events", { maxEvents = 2 }), true,
            "packet channel registration")
        local snapshotOK, snapshotRevision = Bridge.SetPacketSnapshot(
            "example.debug", "events", { active = true }, 7
        )
        equal(snapshotOK, true, "packet snapshot")
        equal(snapshotRevision, 7, "packet snapshot revision")
        Bridge.PublishPacket("example.debug", "events", { packet_type = "first" })
        Bridge.PublishPacket("example.debug", "events", { packet_type = "second" })
        Bridge.PublishPacket("example.debug", "events", { packet_type = "third" })
        requests[5] = { message_type = "request", protocol_version = 1, request_id = "request08",
            target_runtime_id = "runtime-new", namespace = "psychopatzcore.bridge",
            command = "pollPackets", arguments = {
                subscriptions = { {
                    namespace = "example.debug", channel = "events", after = 0,
                    include_snapshot = true,
                } },
            } }
        Bridge.ProcessPendingRequests()
        local stream = responses[5].result.streams[1]
        equal(stream.gap, true, "packet stream gap detection")
        equal(#stream.events, 2, "packet stream bounded retention")
        equal(stream.snapshot.active, true, "packet stream snapshot")
        mainMenuCallback()
        equal(tickCallback, nil, "OnMainMenuEnter shutdown callback retained")

        print = originalPrint
        print("psychopatz bridge smoke: ok")
    end)

    T.test("bridge_startup_lifecycle", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function equal(actual, expected, message)
            if actual ~= expected then error((message or "mismatch") .. ": expected="
                .. tostring(expected) .. " actual=" .. tostring(actual)) end
        end

        package.path = table.concat({
            (T.layerRoot("common_shared") .. "?.lua"),
            (T.layerRoot("runtime_shared") .. "?.lua"), package.path,
        }, ";")

        local tickCallback
        local gameStartCallback
        Events = {
            OnTick = { Add = function(callback) tickCallback = callback end,
                Remove = function(callback)
                    if tickCallback == callback then tickCallback = nil end
                end },
            OnGameStart = { Add = function(callback) gameStartCallback = callback end,
                Remove = function(callback)
                    if gameStartCallback == callback then gameStartCallback = nil end
                end },
            OnMainMenuEnter = { Add = function() end, Remove = function() end },
            OnResetLua = { Add = function() end, Remove = function() end },
        }
        getTimeInMillis = function() return 1000 end
        PsychopatzCore = {}

        local transport = {
            SLOT_COUNT = 16,
            runtime = nil,
            requests = {},
            responses = {},
        }
        transport.ReadRequest = function(slot)
                local request = transport.requests[slot]
                transport.requests[slot] = nil
                return request
            end
        transport.WriteResponse = function(slot, response)
                transport.responses[slot] = response
                return true
            end
        transport.WriteRuntime = function(runtime)
                transport.runtime = runtime
                return true
            end

        local Bridge = require "PsychopatzCore/Bridge/PsychopatzBridge"
        equal(Bridge.Initialize({
            runtimeID = "startup-runtime", configFingerprint = "test",
            pollIntervalMs = 250, transport = transport, authority = "multiplayer_client",
        }), true, "bridge init")
        equal(Bridge.lifecycle, "STARTING", "bridge did not gate startup")
        equal(transport.runtime.lifecycle, "STARTING", "startup runtime was advertised ready")
        equal(type(gameStartCallback), "function", "game-start readiness hook missing")

        transport.requests[0] = {
            message_type = "request", protocol_version = 1, request_id = "before-start",
            namespace = "psychopatzcore.bridge", command = "ping", arguments = {},
        }
        equal(Bridge.ProcessPendingRequests(), 0, "startup processed an external request")
        equal(transport.responses[0], nil, "startup wrote an external response")

        gameStartCallback()
        equal(Bridge.lifecycle, "READY", "game start did not ready the bridge")
        equal(transport.runtime.lifecycle, "READY", "ready runtime was not published")

        transport.requests[0] = {
            message_type = "request", protocol_version = 1, request_id = "after-start",
            namespace = "psychopatzcore.bridge", command = "ping", arguments = {},
        }
        equal(Bridge.ProcessPendingRequests(), 1, "ready bridge did not process a request")
        equal(transport.responses[0].status, "ok", "ready bridge ping failed")

        Bridge.Shutdown()
        equal(gameStartCallback, nil, "game-start readiness hook was not removed")
        equal(tickCallback, nil, "tick hook was not removed")
        print("psychopatz bridge startup lifecycle: ok")
    end)

    T.test("dt_slice", function()
        -- Smoke test for P3 Dynamic Trading Vertical Slice
        -- Proves demand-driven Core activation across representative configurations.

        local function run_config_test(configName, setupFn, assertionsFn)
            -- Run each configuration in an isolated subprocess to ensure pristine package.loaded
            local script = string.format(([[
                package.path = table.concat({
                    "Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua",
                    "Contents/mods/PsychopatzCore/__RT__/media/lua/shared/?.lua",
                    "Contents/mods/PsychopatzCore/common/media/lua/client/?.lua",
                    "Contents/mods/PsychopatzCore/__RT__/media/lua/client/?.lua",
                    "Contents/mods/PsychopatzCore/__RT__/media/lua/server/?.lua",
                    "/home/psychopatz/Zomboid/Workshop/DynamicTrading/Contents/mods/DTCommon/common/media/lua/shared/?.lua",
                    "/home/psychopatz/Zomboid/Workshop/DynamicTrading/Contents/mods/DTCommon/__RT__/media/lua/shared/?.lua",
                    "/home/psychopatz/Zomboid/Workshop/DynamicTrading/Contents/mods/DTCommon/common/media/lua/client/?.lua",
                    "/home/psychopatz/Zomboid/Workshop/DynamicTrading/Contents/mods/DTCommon/__RT__/media/lua/client/?.lua",
                    "/home/psychopatz/Zomboid/Workshop/DynamicTrading/Contents/mods/DTAbstract/common/media/lua/shared/?.lua",
                    "/home/psychopatz/Zomboid/Workshop/DynamicTrading/Contents/mods/DTAbstract/__RT__/media/lua/shared/?.lua",
                    "/home/psychopatz/Zomboid/Workshop/DynamicTrading/Contents/mods/DTAbstract/common/media/lua/client/?.lua",
                    "/home/psychopatz/Zomboid/Workshop/DynamicTrading/Contents/mods/DTAbstract/__RT__/media/lua/client/?.lua",
                    "/home/psychopatz/Zomboid/Workshop/DynamicTrading/Contents/mods/DTHoomans/__RT__/media/lua/shared/?.lua",
                    "/home/psychopatz/Zomboid/Workshop/DynamicTrading/Contents/mods/DTHoomans/__RT__/media/lua/client/?.lua",
                    "/home/psychopatz/Zomboid/Workshop/DynamicTrading/Contents/mods/DTHoomans/__RT__/media/lua/server/?.lua",
                    "/home/psychopatz/Zomboid/Workshop/ProjectHoomans/Contents/mods/ProjectHoomans/common/media/lua/shared/?.lua",
                    "/home/psychopatz/Zomboid/Workshop/ProjectHoomans/Contents/mods/ProjectHoomans/__RT__/media/lua/shared/?.lua",
                    "/home/psychopatz/Zomboid/Workshop/ProjectHoomans/Contents/mods/ProjectHoomans/common/media/lua/client/?.lua",
                    "/home/psychopatz/Zomboid/Workshop/ProjectHoomans/Contents/mods/ProjectHoomans/__RT__/media/lua/client/?.lua",
                    "/home/psychopatz/Zomboid/Workshop/ProjectHoomans/Contents/mods/ProjectHoomans/__RT__/media/lua/server/?.lua",
                    package.path,
                }, ";")

                -- PZ Globals stub
                Events = setmetatable({}, {
                    __index = function(t, k)
                        local handler = {
                            Add = function(cb) end,
                            Remove = function(cb) end,
                        }
                        rawset(t, k, handler)
                        return handler
                    end
                })
                isClient = function() return false end
                isServer = function() return false end
                getText = function(s) return s end
                getPlayer = function() return nil end

                -- Setup
                %s

                -- Assertions
                %s

                print("%s: ok")
            ]]):gsub("__RT__", T.runtime()), setupFn, assertionsFn, configName)

            local f = io.open("/tmp/p3_test.lua", "w")
            f:write(script)
            f:close()

            local res = os.execute("lua /tmp/p3_test.lua")
            if res ~= 0 and res ~= true then
                error("Config test failed for: " .. configName)
            end
        end

        -- Config 1: Core Alone
        run_config_test("Config 1 (Core Alone)", [[
            local Core = require "PsychopatzCore/00_PsychopatzCore_Init"
        ]], [[
            assert(PsychopatzCore ~= nil, "PsychopatzCore missing")
            assert(PsychopatzCore.Capabilities ~= nil, "Capabilities missing")

            -- Unrequested features must NOT be in package.loaded
            local unrequested = {
                "PsychopatzCore/Traits/PsychopatzTraitRegistry",
                "PsychopatzCore/Traits/PsychopatzTraitRecovery",
                "PsychopatzCore/ZombieKillDetector/PsychopatzZombieKillDetector",
                "PsychopatzCore/Animation/PsychopatzPlayerAnimationController",
                "PsychopatzCore/WorldLoot/PsychopatzWorldLoot",
                "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOS",
            }
            for _, mod in ipairs(unrequested) do
                assert(package.loaded[mod] == nil, "module '" .. mod .. "' should NOT be loaded in Core Alone!")
            end

            local status = PsychopatzCore.Capabilities.GetStatus("core.traits")
            assert(status ~= nil and status.state == "REGISTERED", "core.traits should be REGISTERED, not active")
        ]])

        -- Config 2: Core + DTCommon
        run_config_test("Config 2 (Core + DTCommon)", [[
            local Core = require "PsychopatzCore/00_PsychopatzCore_Init"
            local DTCommon = require "DTCommon/00_DTCommon_Init"
        ]], [[
            assert(DTCommon ~= nil, "DTCommon missing")

            -- Inventory and Currency should be loaded and active
            local invStatus = PsychopatzCore.Capabilities.GetStatus("core.inventory")
            assert(invStatus.state == "ACTIVE" or invStatus.state == "LOADED", "core.inventory should be ACTIVE or LOADED")

            -- Unrelated Core features must remain strictly UNLOADED
            local unrelated = {
                "PsychopatzCore/Traits/PsychopatzTraitRegistry",
                "PsychopatzCore/Traits/PsychopatzTraitRecovery",
                "PsychopatzCore/ZombieKillDetector/PsychopatzZombieKillDetector",
                "PsychopatzCore/Animation/PsychopatzPlayerAnimationController",
                "PsychopatzCore/WorldLoot/PsychopatzWorldLoot",
                "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOS",
            }
            for _, mod in ipairs(unrelated) do
                assert(package.loaded[mod] == nil, "unrelated module '" .. mod .. "' should NOT be loaded in Core + DTCommon!")
            end

            local traitsStatus = PsychopatzCore.Capabilities.GetStatus("core.traits")
            assert(traitsStatus.state == "REGISTERED", "core.traits should remain REGISTERED")
        ]])

        -- Config 3: Core + DTCommon + DTAbstract
        run_config_test("Config 3 (Core + DTCommon + DTAbstract)", [[
            local Core = require "PsychopatzCore/00_PsychopatzCore_Init"
            local DTCommon = require "DTCommon/00_DTCommon_Init"
            local DTAbstract = require "DTAbstract/00_DTAbstract_Init"
        ]], [[
            assert(DTAbstract ~= nil, "DTAbstract missing")

            -- Unrelated Core features still remain strictly UNLOADED
            local unrelated = {
                "PsychopatzCore/Traits/PsychopatzTraitRegistry",
                "PsychopatzCore/Traits/PsychopatzTraitRecovery",
                "PsychopatzCore/ZombieKillDetector/PsychopatzZombieKillDetector",
                "PsychopatzCore/Animation/PsychopatzPlayerAnimationController",
                "PsychopatzCore/WorldLoot/PsychopatzWorldLoot",
            }
            for _, mod in ipairs(unrelated) do
                assert(package.loaded[mod] == nil, "unrelated module '" .. mod .. "' should NOT be loaded in Core + DTAbstract!")
            end
        ]])

        -- Config 4: Core + Hoomans without Dynamic Trading
        run_config_test("Config 4 (Core + Hoomans without Dynamic Trading)", [[
            local Core = require "PsychopatzCore/00_PsychopatzCore_Init"
            local Hoomans = require "PNC/00_PNC_Init"
        ]], [[
            assert(Hoomans ~= nil or PNC ~= nil, "Hoomans missing")
            -- Dynamic Trading modules must NOT be loaded
            assert(package.loaded["DTCommon/00_DTCommon_Init"] == nil, "DTCommon should NOT be loaded in Hoomans without DT")
            assert(package.loaded["DTAbstract/00_DTAbstract_Init"] == nil, "DTAbstract should NOT be loaded in Hoomans without DT")
        ]])

        -- Config 5: Core + DTCommon + Hoomans + DTHoomans
        run_config_test("Config 5 (Core + DTCommon + Hoomans + DTHoomans)", [[
            local Core = require "PsychopatzCore/00_PsychopatzCore_Init"
            local DTCommon = require "DTCommon/00_DTCommon_Init"
            local PNC_Conv = require "PNC/00_PNC_Conversation_Init"
            local Hoomans = require "PNC/00_PNC_Init"
            local DTHoomans = require "DTHoomans/00_DTHoomans_Init"
        ]], [[
            assert(DTHoomans ~= nil, "DTHoomans missing")
            assert(DTCommon ~= nil, "DTCommon missing")
        ]])

        print("psychopatz dt slice smoke: all configurations ok")
    end)

    T.test("profiler_adapter", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function assertEqual(actual, expected, message)
            if actual ~= expected then
                error((message or "assertion failed") .. ": expected "
                    .. tostring(expected) .. ", got " .. tostring(actual))
            end
        end

        package.path = table.concat({
            (T.layerRoot("common_shared") .. "?.lua"),
            (T.layerRoot("runtime_shared") .. "?.lua"),
            package.path,
        }, ";")

        local rawNow = 100
        getTimeInMillis = function() return rawNow end
        local selectedEvent
        local function makeEvent(name)
            return {
                Add = function() selectedEvent = name end,
                Remove = function() end,
            }
        end
        Events = {
            OnTick = makeEvent("OnTick"),
            EveryOneSecond = makeEvent("EveryOneSecond"),
        }

        local Adapter = require "PsychopatzCore/Profiler/PsychopatzProfilerPZAdapter"
        Adapter._callbacks, Adapter._lastNowMs = {}, nil
        assertEqual(Adapter.nowMs(), 100, "adapter clock")
        rawNow = 90
        assertEqual(Adapter.nowMs(), 100, "backward clock clamp")
        Adapter._lastNowMs = nil
        getGameTime = function()
            return { getServerTimeMills = function() return 500 end }
        end
        assertEqual(Adapter.nowMs(), 500, "monotonic game clock")
        getGameTime = nil

        local callback = function() end
        Adapter.addSampleCallback(callback, 250)
        assertEqual(selectedEvent, "OnTick", "sub-second sampling uses ticks")
        Adapter.removeSampleCallback(callback)
        Adapter.addSampleCallback(callback, 1000)
        assertEqual(selectedEvent, "EveryOneSecond", "one-second sampling uses bounded event")
        Adapter.onStop()

        getAverageFPS = function() return 58 end
        getCPUTime = function() return 7 end
        getGPUTime = function() return 8 end
        getCPUWait = function() return 1 end
        getGPUWait = function() return 2 end
        getPerformance = function()
            return {
                getLockFPS = function() return 60 end,
                getLightingFPS = function() return 15 end,
                getUIRenderFPS = function() return 60 end,
            }
        end
        getPerformanceLocal = function() return { ["memory-used"] = 123 } end
        getNetworkLocal = function() return { ["received-packets"] = 9 } end
        getGameLocal = function() return { players = 1 } end

        PsychopatzCore = { ProfilerBootstrap = { IsEnabled = function() return true end } }
        local Profiler = require "PsychopatzCore/Profiler/PsychopatzProfiler"
        Profiler.Start("BASIC", Adapter, { snapshotEnabled = false })
        assertEqual(Adapter.installEngineMetrics(Profiler), true, "base-game sampler installed")
        Profiler.Sample(1000)
        assertEqual(Profiler.GetState().metrics["ProjectZomboid.Frame.CPUTimeMs"].value, 7,
            "base-game frame gauge")
        assertEqual(Profiler.GetState().metrics["ProjectZomboid.Statistics.Performance.memory-used"].value, 123,
            "base-game performance statistic")
        assertEqual(Profiler.GetState().metrics["ProjectZomboid.Statistics.Network.received-packets"].value, 9,
            "base-game network statistic")
        assertEqual(Profiler.GetState().metrics["ProjectZomboid.Statistics.Game.players"].value, 1,
            "base-game game statistic")
        Profiler.Stop()

        print("psychopatz profiler adapter: ok")
    end)
end)

return T.finish("bridge_compat.bridge_and_adopters")
