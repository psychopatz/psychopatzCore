-- Domain test suite: Native Build 42 World Event & Signal Debug Lab
-- (100% native PZ engine APIs with zero faked signals, dynamic discovery of
-- vanilla + modded WeatherPeriod stages / EngineSignals / Events.On* hooks /
-- ScopedWorldEvents / Gossip topics, observer-gated live signal capture, and
-- strict PsychopatzCore.Debug.CanUse gating).

local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("debug_profiler_kernel.world_event_debug_triggers", function()
    T.test("native_pz_triggers_drive_real_engine_apis_without_fake_signals", function()
        T.addPackagePaths()
        local EngineSignals = require "PsychopatzCore/Events/PC_EngineSignals"
        local Triggers = require "PsychopatzCore/Debug/PsychopatzWorldEventDebugTriggers"

        EngineSignals.Reset()
        local fakeSignalCount = 0
        EngineSignals.Subscribe("*", "test.no_fake_signals", function()
            fakeSignalCount = fakeSignalCount + 1
        end, 1)

        local calls = {}
        local prevASM = _G.getAmbientStreamManager
        local prevCell = _G.getCell
        local prevWorld = _G.getWorld
        local prevCM = _G.getClimateManager
        local prevSB = _G.getSandboxOptions
        local prevTestHeli = _G.testHelicopter
        local prevEndHeli = _G.endHelicopter
        local prevIsClient = _G.isClient
        local prevIsServer = _G.isServer

        _G.isClient = function() return false end
        _G.isServer = function() return false end

        local fakeRoomDef = { id = "room_10720" }
        local hasBuilding = true
        _G.getCell = function()
            return {
                getGridSquare = function()
                    if not hasBuilding then return nil end
                    return {
                        getRoom = function()
                            return { getRoomDef = function() return fakeRoomDef end }
                        end,
                    }
                end,
            }
        end
        _G.getWorld = function() return {} end
        _G.getAmbientStreamManager = function()
            return {
                doAlarm = function(_, rDef, forced)
                    calls[#calls + 1] = { fn = "doAlarm", roomDef = rDef, forced = forced }
                end,
                doGunEvent = function()
                    calls[#calls + 1] = { fn = "doGunEvent" }
                end,
                checkHaveElectricity = function()
                    calls[#calls + 1] = { fn = "checkHaveElectricity" }
                end,
            }
        end
        _G.testHelicopter = function() calls[#calls + 1] = { fn = "testHelicopter" } end
        _G.endHelicopter = function() calls[#calls + 1] = { fn = "endHelicopter" } end
        _G.getClimateManager = function()
            return {
                getThunderStorm = function()
                    return {
                        triggerThunderEvent = function(_, x, y, s, l, r)
                            calls[#calls + 1] = { fn = "triggerThunderEvent", x = x, y = y, s = s, l = l, r = r }
                        end,
                    }
                end,
                triggerCustomWeatherStage = function(_, stage, dur)
                    calls[#calls + 1] = { fn = "triggerCustomWeatherStage", stage = stage, dur = dur }
                    return true
                end,
                stopWeatherAndThunder = function()
                    calls[#calls + 1] = { fn = "stopWeatherAndThunder" }
                end,
            }
        end
        local sbState = { ElecShutModifier = 14, WaterShutModifier = 14 }
        _G.getSandboxOptions = function()
            return {
                getElecShutModifier = function() return sbState.ElecShutModifier end,
                getWaterShutModifier = function() return sbState.WaterShutModifier end,
                set = function(_, k, v) sbState[k] = v end,
            }
        end

        -- 1. House Alarm -> calls native doAlarm(roomDef, true); rejects wilderness cleanly
        local okAlarm, rAlarm = Triggers.Execute("house_alarm", { x = 10720, y = 10280, z = 0 })
        T.truthy(okAlarm and rAlarm == "native_doAlarm_fired", "house_alarm calls native doAlarm")
        T.equal(calls[#calls].fn, "doAlarm", "recorded doAlarm")
        T.equal(calls[#calls].forced, true, "doAlarm forced=true")

        hasBuilding = false
        local okWild, rWild = Triggers.Execute("house_alarm", { x = 100, y = 100, z = 0 })
        T.falsy(okWild, "house_alarm fails honestly when no building exists instead of faking a signal")
        T.equal(rWild, "no_building_within_48_tiles", "clear wilderness reason")
        hasBuilding = true

        -- 2. Helicopter Start / Stop + Gunfire
        T.truthy(Triggers.Execute("helicopter_start", {}), "helicopter_start executes")
        T.equal(calls[#calls].fn, "testHelicopter", "calls native testHelicopter()")
        T.truthy(Triggers.Execute("helicopter_stop", {}), "helicopter_stop executes")
        T.equal(calls[#calls].fn, "endHelicopter", "calls native endHelicopter()")
        T.truthy(Triggers.Execute("gunfire", {}), "gunfire executes")
        T.equal(calls[#calls].fn, "doGunEvent", "calls native doGunEvent()")

        -- 3. Thunder + Blizzard stage + Weather Stop
        T.truthy(Triggers.Execute("thunder_strike", { x = 10600, y = 10050, z = 0 }), "thunder executes")
        T.equal(calls[#calls].fn, "triggerThunderEvent", "calls native triggerThunderEvent")
        T.equal(calls[#calls].x, 10600, "passes exact target X")

        T.truthy(Triggers.Execute("weather_stage_7", {}), "blizzard stage executes")
        T.equal(calls[#calls].fn, "triggerCustomWeatherStage", "calls native triggerCustomWeatherStage")
        T.equal(calls[#calls].stage, 7, "passes STAGE_BLIZZARD=7")

        T.truthy(Triggers.Execute("weather_clear", {}), "weather_clear executes")
        T.equal(calls[#calls].fn, "stopWeatherAndThunder", "calls native stopWeatherAndThunder")

        -- 4. Power & Water Grid Cut + Restore
        T.truthy(Triggers.Execute("power_shutoff", {}), "power_shutoff executes")
        T.equal(sbState.ElecShutModifier, -1, "ElecShutModifier cut to -1")
        T.equal(calls[#calls].fn, "checkHaveElectricity", "calls native checkHaveElectricity")
        T.truthy(Triggers.Execute("power_restore", {}), "power_restore executes")
        T.truthy(sbState.ElecShutModifier >= 30, "ElecShutModifier restored")

        T.truthy(Triggers.Execute("water_shutoff", {}), "water_shutoff executes")
        T.equal(sbState.WaterShutModifier, -1, "WaterShutModifier cut to -1")
        T.truthy(Triggers.Execute("water_restore", {}), "water_restore executes")
        T.truthy(sbState.WaterShutModifier >= 30, "WaterShutModifier restored")

        -- Crucially: zero fake EngineSignals were synthesized directly by the triggers!
        T.equal(fakeSignalCount, 0, "native triggers must NOT fake EngineSignals directly")

        EngineSignals.Unsubscribe("*", "test.no_fake_signals")
        _G.getAmbientStreamManager = prevASM
        _G.getCell = prevCell
        _G.getWorld = prevWorld
        _G.getClimateManager = prevCM
        _G.getSandboxOptions = prevSB
        _G.testHelicopter = prevTestHeli
        _G.endHelicopter = prevEndHeli
        _G.isClient = prevIsClient
        _G.isServer = prevIsServer
    end)

    T.test("dynamically_discovers_modded_weather_signals_hooks_and_observer_gated_feed", function()
        T.addPackagePaths()
        local EngineSignals = require "PsychopatzCore/Events/PC_EngineSignals"
        local Triggers = require "PsychopatzCore/Debug/PsychopatzWorldEventDebugTriggers"

        local prevWP = _G.WeatherPeriod
        local prevEvents = _G.Events
        _G.WeatherPeriod = {
            STAGE_SHOWERS = 1,
            STAGE_STORM = 3,
            STAGE_BLIZZARD = 7,
            STAGE_ACID_RAIN = 15, -- Modded custom WeatherPeriod stage!
        }
        _G.Events = {
            OnWorldSound = { Add = function() end },
            OnModdedAirRaidEvent = { Add = function() end }, -- Modded PZ Event hook!
        }
        EngineSignals.Subscribe("MODDED_SIREN_SIGNAL", "mod.air_raid.listener", function() end, 50)

        -- 1. Discovery snapshot picks up modded weather stage, modded signal, modded Events hook
        local snap = Triggers.BuildDiscoverySnapshot()
        T.truthy(Triggers.Get("weather_stage_15") ~= nil,
            "modded WeatherPeriod.STAGE_ACID_RAIN=15 auto-registered as 1-click native trigger")

        local sawModSignal, sawModHook = false, false
        for i = 1, #(snap.signals or {}) do
            if snap.signals[i].signalType == "MODDED_SIREN_SIGNAL"
                and snap.signals[i].isCustomModded == true
                and snap.signals[i].subscriberCount == 1
            then
                sawModSignal = true
            end
        end
        for i = 1, #(snap.engineHooks or {}) do
            if snap.engineHooks[i].name == "OnModdedAirRaidEvent" then
                sawModHook = true
            end
        end
        T.truthy(sawModSignal, "dynamically detects modded EngineSignals type & subscriber")
        T.truthy(sawModHook, "dynamically detects modded Events.On* world event hook")

        -- 2. Observer-gated live feed: 0 entries when capture is OFF; records when ON; stops on OFF
        Triggers.SetLiveCapture(false)
        Triggers.ClearLiveFeed()
        EngineSignals.Emit("MODDED_SIREN_SIGNAL", { x = 100, y = 200, origin = "ModTest" })
        T.equal(#Triggers.liveFeed, 0, "capture OFF records 0 live feed entries (zero cost)")

        Triggers.SetLiveCapture(true)
        EngineSignals.Emit("MODDED_SIREN_SIGNAL", { x = 10500, y = 9800, origin = "ModTest" })
        T.equal(#Triggers.liveFeed, 1, "capture ON records real pipeline signal in live feed")
        T.equal(Triggers.liveFeed[1].signalType, "MODDED_SIREN_SIGNAL", "captured modded signal type")

        Triggers.SetLiveCapture(false)
        EngineSignals.Emit("MODDED_SIREN_SIGNAL", { x = 10500, y = 9800, origin = "ModTest" })
        T.equal(#Triggers.liveFeed, 1, "capture OFF immediately unsubscribes observer")

        -- Cleanup
        Triggers.ClearLiveFeed()
        Triggers.Unregister("weather_stage_15")
        EngineSignals.Unsubscribe("MODDED_SIREN_SIGNAL", "mod.air_raid.listener")
        _G.WeatherPeriod = prevWP
        _G.Events = prevEvents
    end)

    T.test("debug_hub_and_map_context_strictly_enforce_debug_gating", function()
        T.addPackagePaths()
        local MapHost = require "PsychopatzCore/UI/Map/PsychopatzMapHost"
        local Hub = require "PsychopatzCore/UI/PsychopatzDebugHubRegistry"
        require "PsychopatzCore/Debug/PsychopatzDebug"

        local prevGetPlayer = _G.getSpecificPlayer
        local prevIsDebug = _G.isDebugEnabled
        local prevIsClient = _G.isClient

        local allowDebug = true
        _G.isDebugEnabled = function() return allowDebug end
        _G.isClient = function() return false end
        _G.getSpecificPlayer = function()
            return { getZ = function() return 0 end }
        end

        require "PsychopatzCore/Debug/PsychopatzWorldEventDebugMapContext"

        local hubTool = Hub.tools["psychopatz.world_event_triggers"]
        T.truthy(hubTool ~= nil, "World Event & Signal Debug Lab registered in Debug Hub")
        T.equal(Hub.IsAvailable(hubTool), true, "Debug Hub tool enabled when Debug.CanUse is true")

        local mockMap = {
            playerNum = 0,
            mapAPI = {
                uiToWorldX = function() return 10755.4 end,
                uiToWorldY = function() return 10212.8 end,
            },
        }
        local function makeMockContext()
            local opts = {}
            local ctx = { options = opts }
            function ctx:addOption(label, target, fn)
                local entry = { label = label, target = target, fn = fn }
                opts[#opts + 1] = entry
                return entry
            end
            function ctx:getNew() return makeMockContext() end
            function ctx:addSubMenu(opt, sub) opt.sub = sub end
            return ctx
        end

        local ctxOn = makeMockContext()
        MapHost.Contexts.Augment(mockMap, ctxOn, 200, 300)
        local foundRoot = nil
        for i = 1, #ctxOn.options do
            if string.find(tostring(ctxOn.options[i].label), "Trigger World Event Here", 1, true) then
                foundRoot = ctxOn.options[i]
                break
            end
        end
        T.truthy(foundRoot and foundRoot.sub and #(foundRoot.sub.options or {}) >= 4,
            "map submenu includes Debug Lab launcher + native trigger categories")

        allowDebug = false
        T.equal(Hub.IsAvailable(hubTool), false, "Debug Hub tool disabled when Debug.CanUse is false")
        local ctxOff = makeMockContext()
        MapHost.Contexts.Augment(mockMap, ctxOff, 200, 300)
        local foundWhenOff = false
        for i = 1, #ctxOff.options do
            if string.find(tostring(ctxOff.options[i].label), "Trigger World Event Here", 1, true) then
                foundWhenOff = true
            end
        end
        T.falsy(foundWhenOff, "unauthorized/debug-OFF player never sees map debug submenu")

        _G.getSpecificPlayer = prevGetPlayer
        _G.isDebugEnabled = prevIsDebug
        _G.isClient = prevIsClient
    end)

    T.test("sp_loopback_transport_delivers_world_event_debug_commands_to_debug_server", function()
        T.addPackagePaths()
        local prevIsClient = _G.isClient
        local prevIsServer = _G.isServer
        local prevIsDebug = _G.isDebugEnabled
        local prevTestHeli = _G.testHelicopter
        local prevGetPlayer = _G.getSpecificPlayer

        _G.isClient = function() return false end
        _G.isServer = function() return false end
        _G.isDebugEnabled = function() return true end
        local heliFired = false
        _G.testHelicopter = function() heliFired = true end
        local fakePlayer = {
            getX = function() return 10638 end,
            getY = function() return 10255 end,
            getZ = function() return 0 end,
            isLocalPlayer = function() return true end,
            getUsername = function() return "Psycho" end,
        }
        _G.getSpecificPlayer = function() return fakePlayer end

        require "PsychopatzCore/00_PsychopatzCore_Init"
        require "PsychopatzCore/Inventory/PsychopatzItemTypeRegistry"
        package.loaded["PsychopatzCore/Debug/PsychopatzDebugServer"] = nil
        if type(PsychopatzCore) == "table" then
            PsychopatzCore._specialCommandHandlerInstalled = nil
        end
        local Transport = require "PsychopatzCore/Runtime/PC_Transport"
        local Triggers = require "PsychopatzCore/Debug/PsychopatzWorldEventDebugTriggers"
        require "PsychopatzCore/Debug/PsychopatzDebugServer"

        local receivedResult, receivedSnap = nil, nil
        local modID = PsychopatzCore.COMMAND_MODULE
        Transport.RegisterClientHandler(modID, Triggers.RESULT_EVENT, function(args)
            receivedResult = args
        end)
        Transport.RegisterClientHandler(modID, Triggers.SNAPSHOT_EVENT, function(args)
            receivedSnap = args
        end)

        -- 1. Client clicks "Helicopter: Start" -> SP loopback -> PsychopatzDebugServer -> testHelicopter() -> RESULT_EVENT
        local okReq = Triggers.RequestFromClient("helicopter_start", 10638, 10255, 0)
        T.truthy(okReq, "RequestFromClient queued command on SP loopback")
        Transport.FlushLoopback()
        Transport.FlushLoopback()
        T.truthy(heliFired, "SP loopback delivered DebugTriggerWorldEvent to PsychopatzDebugServer and called testHelicopter()")
        T.truthy(receivedResult and receivedResult.ok == true and receivedResult.reason == "native_helicopter_started",
            "server returned RESULT_EVENT to Debug Lab client UI")

        -- 2. Client clicks "REFRESH" -> SP loopback -> SNAPSHOT_EVENT returned
        Triggers.RequestSnapshot()
        Transport.FlushLoopback()
        Transport.FlushLoopback()
        T.truthy(receivedSnap and type(receivedSnap.triggers) == "table" and #receivedSnap.triggers >= 10,
            "SP loopback returned dynamic discovery SNAPSHOT_EVENT to Debug Lab UI")

        Transport.UnregisterClientHandler(modID, Triggers.RESULT_EVENT)
        Transport.UnregisterClientHandler(modID, Triggers.SNAPSHOT_EVENT)
        _G.isClient = prevIsClient
        _G.isServer = prevIsServer
        _G.isDebugEnabled = prevIsDebug
        _G.testHelicopter = prevTestHeli
        _G.getSpecificPlayer = prevGetPlayer
    end)
end)

return T.finish("debug_profiler_kernel.world_event_debug_triggers")
