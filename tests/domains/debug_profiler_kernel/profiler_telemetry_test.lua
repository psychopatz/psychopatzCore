-- Consolidated PsychopatzCore domain test suite: debug_profiler_kernel/profiler_telemetry (6 cases)
-- @allow-fault-injection: internal Core unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("debug_profiler_kernel.profiler_telemetry", function()
    T.test("profiler_capture", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function equal(actual, expected, message)
            if actual ~= expected then
                error((message or "mismatch") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        package.path = table.concat({
            (T.layerRoot("shared") .. "?.lua"),
            (T.layerRoot("runtime_shared") .. "?.lua"),
            package.path,
        }, ";")

        local mem = T.installMemoryStorage()
        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"

        mem.files["local/core/profiler_config.json"] = assert(Json.Encode({
            config_version = 2,
            mode = "DETAILED",
            capture = { "performance", "npc" },
            performance_interval_ms = 750,
            moddata_interval_ms = 60000,
            npc_interval_ms = 5000,
            npc_scope = "selected",
            npc_ids = { "npc_b", "npc_a" },
        }))

        PsychopatzCore = nil
        local Bootstrap = require "PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"
        local config = Bootstrap.ReadConfiguredConfig()
        equal(config.enabled.performance, true, "performance capture")
        equal(config.enabled.moddata, nil, "ModData capture must remain disabled")
        equal(config.enabled.npc, true, "NPC capture")
        equal(config.fingerprint, "v2|DETAILED|performance,npc|750|60000|5000|selected|npc_a,npc_b",
            "canonical config fingerprint")
        mem.files["local/core/profiler_config.json"] = nil
        local saved, saveReason = Bootstrap.WriteConfiguredConfig(config)
        equal(saved, true, "runtime config persistence")
        equal(saveReason, nil, "runtime config persistence reason")
        local writtenRaw = mem.files["local/core/profiler_config.json"]
        equal(type(writtenRaw), "string", "shared config JSON written")
        local written = assert(Json.Decode(writtenRaw))
        equal(written.config_version, 2, "config_version serialized")
        equal(written.mode, "DETAILED", "mode serialized")
        equal(written.performance_interval_ms, 750, "performance_interval_ms serialized")
        equal(written.npc_scope, "selected", "npc_scope serialized")

        Bootstrap.mode = "DETAILED"
        local Profiler = require "PsychopatzCore/Profiler/PsychopatzProfiler"
        local now = 100
        local providerCalls = 0
        Profiler.Start("DETAILED", { nowMs = function() return now end }, {
            snapshotEnabled = false,
            capture = { performance = true, moddata = true, npc = false },
            runtime = { id = "boot-test", configFingerprint = config.fingerprint,
                capture = { performance = true, moddata = true, npc = false } },
        })
        equal(Profiler.RegisterSnapshotProvider("disabled", function()
            providerCalls = providerCalls + 1
            return { bad = true }
        end, { section = "npc" }), false, "disabled provider registration")
        equal(Profiler.RegisterSnapshotProvider("moddata", function()
            providerCalls = providerCalls + 1
            return { calls = providerCalls }
        end, { section = "moddata", intervalMs = 1000 }), true, "enabled provider registration")
        local snapshot = Profiler.BuildSnapshot()
        equal(providerCalls, 1, "enabled provider first capture")
        now = 500
        snapshot = Profiler.BuildSnapshot()
        equal(providerCalls, 1, "provider ignored interval")
        equal(snapshot.diagnostics.moddata.calls, 1, "provider cache missing")
        now = 1200
        Profiler.BuildSnapshot()
        equal(providerCalls, 2, "provider did not refresh after interval")
        equal(snapshot.runtime.id, "boot-test", "runtime identity")
        equal(snapshot.runtime.configFingerprint, config.fingerprint, "applied fingerprint")
        Profiler.Stop()

        print("psychopatz profiler capture: ok")
    end)

    T.test("profiler_client_composition", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function equal(actual, expected, message)
            if actual ~= expected then
                error((message or "mismatch") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        package.path = table.concat({
            (T.layerRoot("shared") .. "?.lua"),
            (T.layerRoot("runtime_shared") .. "?.lua"),
            (T.layerRoot("runtime_client") .. "?.lua"),
            package.path,
        }, ";")

        local sampleAdds = 0
        local sampleRemoves = 0
        local commandAdds = 0
        local commandRemoves = 0
        local toolsRegistered = 0
        local toolsRemoved = 0

        -- Single-player still owns the client/UI profiler role even though PZ reports
        -- neither network role.
        isClient = function() return false end
        isServer = function() return false end
        getFileReader = function() return nil end
        getTimeInMillis = function() return 100 end
        getText = function(key) return key end
        getPlayer = function() return nil end
        Events = {
            EveryOneSecond = {
                Add = function() sampleAdds = sampleAdds + 1 end,
                Remove = function() sampleRemoves = sampleRemoves + 1 end,
            },
            OnServerCommand = {
                Add = function() commandAdds = commandAdds + 1 end,
                Remove = function() commandRemoves = commandRemoves + 1 end,
            },
        }

        package.preload["PsychopatzCore/UI/PsychopatzDebugHubWindow"] = function()
            PsychopatzCore.DebugHub = {
                RegisterTool = function() toolsRegistered = toolsRegistered + 1 end,
                UnregisterTool = function() toolsRemoved = toolsRemoved + 1 end,
            }
            return PsychopatzCore.DebugHub
        end
        package.preload["PsychopatzCore/Compatibility/PsychopatzWalkieHotbarGuard"] = function()
            return true
        end
        package.preload["PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"] = function()
            return true
        end
        package.preload["PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldActorMap"] = function()
            return true
        end
        package.preload["PsychopatzCore/UI/Map/PsychopatzMapToolsMenu"] = function()
            return true
        end
        package.preload["PsychopatzCore/UI/Map/PsychopatzMapDebugTools"] = function()
            return true
        end

        PsychopatzCore = { COMMAND_MODULE = "PsychopatzCore" }
        require "PsychopatzCore/Runtime/PC_RuntimeRole"
        local Bootstrap = require "PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"

        equal(Bootstrap.Initialize(), false, "profiler must default off")
        require "PsychopatzCore/00_PsychopatzCore_Client_Init"
        equal(sampleAdds, 0, "disabled profiler installed a sampler")
        equal(commandAdds, 0, "disabled profiler installed client networking")
        equal(toolsRegistered, 1, "disabled profiler did not register its settings UI")
        equal(package.loaded["PsychopatzCore/Profiler/PsychopatzProfilerClient"] ~= nil, true,
            "disabled composition did not load the lightweight client registration")

        local Profiler = Bootstrap.Enable("BASIC")
        equal(type(Profiler), "table", "runtime enable failed")
        equal(sampleAdds, 1, "profiler sampler was not installed")
        equal(commandAdds, 1, "client profiler transport was not installed")
        equal(toolsRegistered, 1, "profiler tool was not registered")

        Bootstrap.Disable()
        equal(sampleRemoves, 1, "profiler sampler was not removed")
        equal(commandRemoves, 1, "client profiler transport was not removed")
        equal(toolsRemoved, 0, "profiler settings UI was removed while profiling was disabled")

        local Client = require "PsychopatzCore/Profiler/PsychopatzProfilerClient"
        Client.Stop()
        equal(toolsRemoved, 1, "profiler client did not clean up its registered UI")

        print("psychopatz profiler client composition: ok")
    end)

    T.test("profiler_coarse_deep_safety", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function equal(actual, expected, message)
            if actual ~= expected then
                error((message or "mismatch") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, message)
            if not value then
                error(message or "expected truthy value")
            end
        end

        package.path = table.concat({
            (T.layerRoot("shared") .. "?.lua"),
            (T.layerRoot("runtime_shared") .. "?.lua"),
            package.path,
        }, ";")

        local now = 1000
        local mem = T.installMemoryStorage()
        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"

        getTimeInMillis = function() return now end
        isClient = function() return false end
        isServer = function() return false end
        Events = {
            EveryOneSecond = { Add = function() end, Remove = function() end },
            OnTick = { Add = function() end, Remove = function() end },
        }

        -- 1. Verify strict OFF default.
        PsychopatzCore = nil
        PSYCHOPATZ_PROFILER_MODE = nil
        PSYCHOPATZ_PROFILER_PERFORMANCE_DEPTH = nil
        PSYCHOPATZ_PROFILER_DEEP_DURATION_MS = nil
        local Bootstrap = require "PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"
        equal(Bootstrap.Initialize(), false, "profiler must default OFF")
        equal(package.loaded["PsychopatzCore/Profiler/PsychopatzProfiler"], nil,
            "OFF mode must not load profiler backend")
        equal(Bootstrap.GetPerformanceDepth(), "off", "OFF performance depth")

        -- 2. Verify persisted config with performance_depth=deep downgrades to coarse.
        mem.files["local/core/profiler_config.json"] = assert(Json.Encode({
            config_version = 2,
            mode = "DETAILED",
            capture = { "performance" },
            performance_depth = "deep",
            deep_duration_ms = 15000,
        }))
        local persisted = Bootstrap.ReadConfiguredConfig()
        equal(persisted.mode, "DETAILED", "persisted mode")
        equal(persisted.performanceDepth, "coarse", "persisted deep must downgrade to coarse")
        equal(persisted.persistedDeepDowngraded, true, "persisted deep downgrade marker")
        equal(persisted.fingerprint, "v2|DETAILED|performance|1000|60000|5000|selected|",
            "downgraded persisted config keeps canonical v2 fingerprint")
        local wrote, writeReason = Bootstrap.WriteConfiguredConfig({
            mode = "DETAILED",
            sections = { "performance" },
            performanceIntervalMs = 1000,
            modDataIntervalMs = 60000,
            npcIntervalMs = 5000,
            npcScope = "selected",
            npcIDs = {},
            performanceDepth = "deep",
            deepDurationMs = 15000,
        })
        equal(wrote, true, writeReason)
        local writtenJson = mem.files["local/core/profiler_config.json"]
        equal(string.find(writtenJson or "", "\"deep\"", 1, true), nil,
            "WriteConfiguredConfig must never persist performance_depth=deep")

        -- 3. Verify Bootstrap.Disable updates captureConfig and notifies controllers.
        local controllerEvents = {}
        local originalDeepFn = function() return "deep" end
        local originalCoarseFn = function() return "coarse" end
        local holder = { deepFn = originalDeepFn, coarseFn = originalCoarseFn }

        Bootstrap.RegisterCaptureController("test.controller", function(config)
            controllerEvents[#controllerEvents + 1] = {
                mode = config.mode,
                depth = config.performanceDepth,
                expired = config.deepExpired == true,
            }
            local Profiler = PsychopatzCore and PsychopatzCore.Profiler
            if not Profiler or not Profiler.IsRunning or not Profiler.IsRunning()
                or config.mode == "OFF"
            then
                holder.deepFn = originalDeepFn
                holder.coarseFn = originalCoarseFn
                return true
            end
            if not Profiler.IsDeepPerformanceEnabled() then
                holder.deepFn = originalDeepFn
            end
            if Profiler.IsSectionEnabled("performance") then
                if holder.coarseFn == originalCoarseFn then
                    holder.coarseFn = Profiler.Wrap("Test.Coarse", originalCoarseFn, { depth = "coarse" })
                end
                if Profiler.IsDeepPerformanceEnabled() and holder.deepFn == originalDeepFn then
                    holder.deepFn = Profiler.Wrap("Test.Deep", originalDeepFn, { depth = "deep" })
                    Profiler.RegisterDeepStopHook("test.deep", function()
                        holder.deepFn = originalDeepFn
                    end)
                end
            end
            return true
        end)

        local appliedCoarse = Bootstrap.ApplyCaptureConfig({
            mode = "BASIC",
            capture = { "performance" },
        })
        equal(appliedCoarse.applied, true, "coarse capture apply")
        equal(appliedCoarse.performance_depth, "coarse", "default depth is coarse")
        equal(PsychopatzCore.Profiler.GetPerformanceDepth(), "coarse", "running depth is coarse")
        equal(PsychopatzCore.Profiler.IsDeepPerformanceEnabled(), false, "deep must be false in coarse")
        truthy(holder.coarseFn ~= originalCoarseFn, "coarse wrapper should be installed")
        equal(holder.deepFn, originalDeepFn, "deep wrapper must not install in coarse mode")

        Bootstrap.Disable()
        equal(Bootstrap.GetMode(), "OFF", "Disable sets Bootstrap.mode OFF")
        equal(Bootstrap.GetCaptureConfig().mode, "OFF", "Disable updates captureConfig.mode OFF")
        equal(Bootstrap.IsSectionEnabled("performance"), false, "Disable clears active performance section")
        equal(Bootstrap.GetPerformanceDepth(), "off", "Disable sets performance depth off")
        equal(holder.coarseFn, originalCoarseFn, "Disable restores coarse wrapper")
        equal(holder.deepFn, originalDeepFn, "Disable restores deep wrapper")
        equal(controllerEvents[#controllerEvents].mode, "OFF", "Disable notifies controllers with OFF")

        -- 4. Verify explicit deep opt-in, duration clamping, snapshot labels, and Sample expiry.
        local lowClamp = Bootstrap.BuildConfig({
            mode = "DETAILED",
            capture = "performance",
            performance_depth = "deep",
            deep_duration_ms = 100,
        })
        equal(lowClamp.deepDurationMs, 5000, "deep duration lower clamp")
        local highClamp = Bootstrap.BuildConfig({
            mode = "DETAILED",
            capture = "performance",
            performance_depth = "deep",
            deep_duration_ms = 9999999,
        })
        equal(highClamp.deepDurationMs, 300000, "deep duration upper clamp")

        local deepApply = Bootstrap.ApplyCaptureConfig({
            mode = "DETAILED",
            capture = { "performance" },
            performance_depth = "deep",
            deep_duration_ms = 10000,
        })
        equal(deepApply.applied, true, "deep apply")
        equal(deepApply.performance_depth, "deep", "deep applied depth")
        equal(deepApply.deep_duration_ms, 10000, "deep applied duration")
        equal(deepApply.deep_expires_at_ms, 11000, "deep expiry deadline")

        local Profiler = PsychopatzCore.Profiler
        equal(Profiler.GetPerformanceDepth(), "deep", "active profiler depth is deep")
        equal(Profiler.IsDeepPerformanceEnabled(), true, "deep enabled")
        truthy(holder.coarseFn ~= originalCoarseFn, "coarse wrapper installed under deep")
        truthy(holder.deepFn ~= originalDeepFn, "deep wrapper installed under deep")
        equal(holder.deepFn(), "deep", "wrapped deep callback preserves return")
        equal(holder.coarseFn(), "coarse", "wrapped coarse callback preserves return")

        local deepSnapshot = Profiler.BuildSnapshot()
        equal(deepSnapshot.runtime.instrumentation.performanceDepth, "deep", "snapshot deep depth")
        equal(deepSnapshot.runtime.instrumentation.deepInstrumented, true, "snapshot deepInstrumented")
        equal(deepSnapshot.runtime.instrumentation.timingLabel, "deep_instrumented_diagnostic_only",
            "snapshot deep timing label")

        now = 11000
        Profiler.Sample(1000)
        equal(Profiler.IsRunning(), true, "deep expiry keeps coarse profiler session running")
        equal(Profiler.GetPerformanceDepth(), "coarse", "deep expiry downgrades to coarse")
        equal(Profiler.IsDeepPerformanceEnabled(), false, "deep disabled after expiry")
        equal(holder.deepFn, originalDeepFn, "deep wrapper restored on expiry")
        truthy(holder.coarseFn ~= originalCoarseFn, "coarse wrapper remains active after deep expiry")
        equal(Bootstrap.GetPerformanceDepth(), "coarse", "Bootstrap depth updated after expiry")

        local expiredSnapshot = Profiler.BuildSnapshot()
        equal(expiredSnapshot.runtime.instrumentation.deepInstrumented, false, "post-expiry deepInstrumented false")
        equal(expiredSnapshot.runtime.instrumentation.deepExpired, true, "post-expiry deepExpired marker")
        equal(expiredSnapshot.runtime.instrumentation.timingLabel, "coarse_sampled", "post-expiry timing label")

        -- 5. Verify expiry via a deep Wrap call directly (without waiting for Sample).
        now = 12000
        Bootstrap.ApplyCaptureConfig({
            mode = "DETAILED",
            capture = { "performance" },
            performance_depth = "deep",
            deep_duration_ms = 5000,
        })
        truthy(holder.deepFn ~= originalDeepFn, "second deep wrapper installed")
        local savedDeepWrapper = holder.deepFn
        now = 17000
        equal(savedDeepWrapper(), "deep", "expired deep wrapper still returns callback result")
        equal(Profiler.GetPerformanceDepth(), "coarse", "deep wrapper invocation triggers expiry")
        equal(holder.deepFn, originalDeepFn, "deep wrapper invocation restores deep target")
        equal(savedDeepWrapper(), "deep", "stale deep wrapper closure bypasses safely")

        Bootstrap.Disable()
        equal(holder.coarseFn, originalCoarseFn, "final Disable restores coarse wrapper")

        print("psychopatz profiler coarse deep safety: ok")
    end)

    T.test("profiler_feature_registry", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function equal(actual, expected, message)
            if actual ~= expected then
                error((message or "mismatch") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        package.path = table.concat({
            (T.layerRoot("shared") .. "?.lua"),
            (T.layerRoot("runtime_shared") .. "?.lua"),
            package.path,
        }, ";")

        getFileReader = function() return nil end
        PsychopatzCore = nil
        local Bootstrap = require "PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"
        Bootstrap.Initialize()
        local Registry = require "PsychopatzCore/Profiler/PsychopatzProfilerFeatureRegistry"
        local installs, samples, snapshots, cleanups = 0, 0, 0, 0

        equal(Registry.Register({
            id = "ExampleFeature", namespace = "Example", displayName = "Example Feature",
            sections = { "performance", "npc" },
            install = function()
                installs = installs + 1
                return function() cleanups = cleanups + 1 end
            end,
            samplers = {{ id = "state", section = "performance", callback = function(api)
                samples = samples + 1
                api.SetGauge("Example.State.Count", samples)
            end }},
            snapshotProviders = {{ id = "Example.npc", section = "npc", intervalMs = 1000,
                callback = function() snapshots = snapshots + 1 return { count = snapshots } end }},
        }), true, "feature registration")

        equal(Registry.IsActive("ExampleFeature"), false, "OFF feature must remain dormant")
        equal(installs, 0, "OFF feature installed work")
        equal(samples, 0, "OFF feature sampled")

        local now = 0
        package.loaded["PsychopatzCore/Profiler/PsychopatzProfilerPZAdapter"] = {
            nowMs = function() return now end,
            addSampleCallback = function() return true end,
            removeSampleCallback = function() return true end,
            sourceType = function() return "test" end,
        }
        Bootstrap.ApplyCaptureConfig({ mode = "DETAILED", capture = { "performance", "npc" } })
        local Profiler = PsychopatzCore.Profiler
        equal(Registry.IsActive("ExampleFeature"), true, "enabled feature inactive")
        equal(installs, 1, "feature install count")
        now = 1000
        Profiler.Sample(now)
        equal(samples, 1, "registered sampler did not run")
        local snapshot = Profiler.BuildSnapshot()
        equal(snapshot.diagnostics["Example.npc"].count, 1, "snapshot provider missing")

        Bootstrap.ApplyCaptureConfig({ mode = "OFF", capture = {} })
        equal(Registry.IsActive("ExampleFeature"), false, "disabled feature remained active")
        equal(cleanups, 1, "feature cleanup count")

        print("psychopatz profiler feature registry: ok")
    end)

    T.test("profiler_server_composition", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function equal(actual, expected, message)
            if actual ~= expected then
                error((message or "mismatch") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        package.path = table.concat({
            (T.layerRoot("shared") .. "?.lua"),
            (T.layerRoot("runtime_shared") .. "?.lua"),
            (T.layerRoot("runtime_server") .. "?.lua"),
            package.path,
        }, ";")

        local mem = T.installMemoryStorage()
        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"
        mem.files["local/core/profiler_config.json"] = assert(Json.Encode({
            config_version = 2,
            mode = "BASIC",
            capture = { "performance" },
        }))
        local sampleAdds = 0
        local commandAdds = 0
        local commandRemoves = 0

        isClient = function() return false end
        isServer = function() return true end
        getTimeInMillis = function() return 200 end
        Events = {
            EveryOneSecond = {
                Add = function() sampleAdds = sampleAdds + 1 end,
                Remove = function() end,
            },
            OnClientCommand = {
                Add = function() commandAdds = commandAdds + 1 end,
                Remove = function() commandRemoves = commandRemoves + 1 end,
            },
        }

        package.preload["PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldProjectionServer"] = function()
            return true
        end
        package.preload["PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldDiscoveryServer"] = function()
            return true
        end
        package.preload["PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldBootstrapServer"] = function()
            return true
        end
        package.preload["PsychopatzCore/WorldEvents/PsychopatzPZWorldEventAdapter"] = function()
            return true
        end
        package.preload["PsychopatzCore/WorldEvents/PsychopatzVanillaDiscoveryAdapter"] = function()
            return true
        end
        package.preload["PsychopatzCore/Inventory/PsychopatzItemDurabilityServer"] = function()
            return true
        end

        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.COMMAND_MODULE = "PsychopatzCore"
        local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
        PsychopatzCore.RuntimeRole = RuntimeRole
        local Bootstrap = require "PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"

        equal(Bootstrap.Initialize(), true, "configured profiler did not start")
        equal(sampleAdds, 1, "shared profiler sampler was not installed")
        equal(commandAdds, 0, "server transport started during shared loading")

        require "PsychopatzCore/00_PsychopatzCore_Server_Init"
        equal(commandAdds, 1, "server role did not start after server loading")

        Bootstrap.Disable()
        equal(commandRemoves, 1, "server profiler transport was not removed")

        print("psychopatz profiler server composition: ok")
    end)

    T.test("profiler", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function assertEqual(actual, expected, message)
            if actual ~= expected then
                error((message or "assertion failed") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
            end
        end

        local function assertTrue(value, message)
            if not value then error(message or "expected true") end
        end

        package.path = table.concat({
            (T.layerRoot("shared") .. "?.lua"),
            (T.layerRoot("runtime_shared") .. "?.lua"),
            package.path,
        }, ";")

        PsychopatzCore = nil
        PSYCHOPATZ_PROFILER_MODE = nil
        getFileReader = nil

        local Bootstrap = require "PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"
        assertEqual(Bootstrap.Initialize(), false, "profiler defaults OFF")
        assertEqual(package.loaded["PsychopatzCore/Profiler/PsychopatzProfiler"], nil, "OFF does not require backend")
        assertEqual(PsychopatzCore.Profiler, nil, "OFF has no metric registry")

        Bootstrap.mode = "DETAILED"
        local Profiler = require "PsychopatzCore/Profiler/PsychopatzProfiler"
        local clock = 0
        local added, removed, writes = 0, 0, 0
        local callback
        local sampleInterval
        local adapter = {
            nowMs = function() return clock end,
            sourceType = function() return "test" end,
            addSampleCallback = function(value, interval) callback = value; sampleInterval = interval; added = added + 1 end,
            removeSampleCallback = function(value) if callback == value then callback = nil end; removed = removed + 1 end,
            writeSnapshot = function(json) writes = writes + 1; assertTrue(string.find(json, '"profilerVersion":1', 1, true) ~= nil); return true end,
        }

        Profiler.Start("DETAILED", adapter, { historyCapacity = 3, snapshotEnabled = true })
        assertTrue(Profiler.IsRunning())
        assertEqual(added, 1, "one callback registered")
        assertEqual(sampleInterval, 1000, "sample interval passed to adapter")
        assertTrue(Profiler.RegisterNamespace("ExampleMod", { displayName = "Example Mod" }))
        assertTrue(Profiler.RegisterSnapshotProvider("ExampleMod.diagnostic", function()
            return { bounded = true, count = 2 }
        end))

        Profiler.Increment("ExampleMod.Events.Total", 3)
        Profiler.Decrement("ExampleMod.Events.Total", 1)
        assertEqual(Profiler.GetMetrics("counter")[1].value, 2, "counter math")
        Profiler.SetGauge("ExampleMod.Cache.Size", 10)
        Profiler.RecordRate("ExampleMod.Network.Packets", 5)
        Profiler.Begin("ExampleMod.System.Update")
        clock = clock + 4
        Profiler.Finish("ExampleMod.System.Update")

        clock = 1000
        Profiler.Sample(1000)
        local timer = Profiler.GetMetrics("timer")[1]
        assertEqual(timer.calls, 1, "timer call count")
        assertEqual(timer.totalMs, 4, "timer total")
        assertEqual(timer.callsPerSec, 1, "timer rate")
        assertEqual(timer.msPerSec, 4, "timer ms/sec")
        assertEqual(timer.selfTotalMs, 4, "flat timer self time")
        assertEqual(Profiler.GetMetrics("rate")[1].perSec, 5, "event rate")
        assertEqual(writes, 1, "detailed snapshot write")

        Profiler.Begin("ExampleMod.System.Parent")
        clock = clock + 2
        Profiler.Begin("ExampleMod.System.Child")
        clock = clock + 3
        Profiler.Finish("ExampleMod.System.Child")
        clock = clock + 1
        Profiler.Finish("ExampleMod.System.Parent")
        clock = clock + 1000
        Profiler.Sample(1000)
        local parent = Profiler.GetState().metrics["ExampleMod.System.Parent"]
        local child = Profiler.GetState().metrics["ExampleMod.System.Child"]
        assertEqual(parent.totalMs, 6, "nested timer inclusive time")
        assertEqual(parent.selfTotalMs, 3, "nested timer exclusive time")
        assertEqual(child.totalMs, 3, "nested child inclusive time")
        assertEqual(child.selfTotalMs, 3, "nested child exclusive time")

        for index = 1, 5 do
            Profiler.SetGauge("ExampleMod.Cache.Size", index * 10)
            clock = clock + 1000
            Profiler.Sample(1000)
        end
        local gauge = Profiler.GetMetrics("gauge", "ExampleMod")[1]
        assertEqual(gauge.history.count, 3, "ring remains bounded")
        assertEqual(#gauge.history.values, 3, "ring backing array remains bounded")
        assertEqual(Profiler.SplitName("ExampleMod.Cache.Size"), "ExampleMod", "namespace parsing")
        assertEqual(Profiler.BuildSnapshot().profilerVersion, 1, "snapshot version")
        assertEqual(Profiler.BuildSnapshot().diagnostics["ExampleMod.diagnostic"].count, 2,
            "snapshot provider payload")

        local wrapped = Profiler.Wrap("ExampleMod.Wrapped", function(value) return value + 1 end)
        assertEqual(wrapped(1), 2, "active wrapper result")
        local errorWrapped = Profiler.Wrap("ExampleMod.Error", function() error("expected profiler test error") end, {
            protectErrors = true,
        })
        local errorRaised = pcall(errorWrapped)
        assertEqual(errorRaised, false, "protected wrapper rethrows callback errors")
        assertEqual(Profiler.GetState().callStackDepth, 0, "protected wrapper unwinds timer stack")

        local stopped = 0
        Profiler.RegisterStopHook("test", function() stopped = stopped + 1 end)
        Profiler.Stop()
        assertEqual(wrapped(2), 3, "stopped wrapper bypasses profiler")
        assertEqual(stopped, 1, "stop hooks run")
        assertEqual(removed, 1, "callback removed")
        assertEqual(Profiler.GetState(), nil, "runtime state released")

        for _ = 1, 2 do
            Profiler.Start("BASIC", adapter, { snapshotEnabled = false })
            assertEqual(Profiler.GetState().metrics ~= nil, true)
            Profiler.Stop()
            assertEqual(Profiler.GetState(), nil, "repeat lifecycle releases state")
        end
        assertEqual(added, 3, "no duplicate starts")
        assertEqual(removed, 3, "every callback removed")

        print("psychopatz profiler smoke: ok")
    end)
end)

return T.finish("debug_profiler_kernel.profiler_telemetry")
