-- Domain test suite: PsychopatzCore World Event & Engine Signal Debug Triggers
-- (World Map right-click submenu, Debug Hub window registry, server authority,
-- real EngineSignals + Core Gossip emission, and third-party extensibility).

local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("debug_profiler_kernel.world_event_debug_triggers", function()
    T.test("builtin_triggers_emit_real_engine_signals_and_gossip_at_coords", function()
        T.addPackagePaths()
        local EngineSignals = require "PsychopatzCore/Events/PC_EngineSignals"
        local Gossip = require "PsychopatzCore/WorldKnowledge/PsychopatzGossip"
        local Triggers = require "PsychopatzCore/Debug/PsychopatzWorldEventDebugTriggers"

        EngineSignals.Reset()
        Gossip.ClearRecent()

        local seen = {}
        EngineSignals.Subscribe("*", "test.world_event_debug_capture", function(sig)
            seen[#seen + 1] = sig
        end, 1)

        local function lastOfType(sigType)
            for i = #seen, 1, -1 do
                if seen[i].type == sigType then return seen[i] end
            end
            return nil
        end

        -- 1. House Alarm at clicked map coordinates
        local okAlarm, rAlarm = Triggers.Execute("house_alarm", { x = 10720, y = 10280, z = 0 })
        T.truthy(okAlarm, rAlarm)
        local alarmSig = lastOfType("HOUSE_ALARM")
        T.truthy(alarmSig and alarmSig.x == 10720 and alarmSig.y == 10280,
            "house_alarm emits HOUSE_ALARM at clicked map coords")

        -- 2. Helicopter overhead (calls testHelicopter when present + AMBIENT_META + gossip)
        local heliCalled = false
        local prevTestHeli = _G.testHelicopter
        _G.testHelicopter = function() heliCalled = true end
        local okHeli = Triggers.Execute("helicopter", { x = 10800, y = 9900, z = 0 })
        _G.testHelicopter = prevTestHeli
        T.truthy(okHeli and heliCalled, "helicopter trigger invokes native testHelicopter()")
        local heliSig = lastOfType("AMBIENT_META")
        T.truthy(heliSig and heliSig.category == "helicopter" and heliSig.x == 10800,
            "helicopter trigger emits AMBIENT_META chopper signal")

        -- 3. Gunfire + Thunder + Blizzard + Clear + Power Shutoff
        T.truthy(Triggers.Execute("gunfire", { x = 10650, y = 10100, z = 0 }), "gunfire executes")
        T.equal(lastOfType("AMBIENT_META").category, "gunshot", "gunfire emits gunshot signal")

        T.truthy(Triggers.Execute("thunder_strike", { x = 10600, y = 10050, z = 0 }), "thunder executes")
        local thunderSig = lastOfType("WEATHER_THUNDER")
        T.truthy(thunderSig and thunderSig.doStrike == true and thunderSig.x == 10600,
            "thunder_strike emits WEATHER_THUNDER strike")

        T.truthy(Triggers.Execute("weather_blizzard", { x = 10600, y = 10050, z = 0 }), "blizzard executes")
        local wxSig = lastOfType("WEATHER_PERIOD")
        T.truthy(wxSig and wxSig.weather == "blizzard" and wxSig.isBlizzard == true,
            "weather_blizzard emits WEATHER_PERIOD blizzard")

        T.truthy(Triggers.Execute("weather_clear", { x = 10600, y = 10050, z = 0 }), "clear executes")
        T.equal(lastOfType("WEATHER_PERIOD").weather, "clear", "weather_clear emits clear stop")

        T.truthy(Triggers.Execute("power_shutoff", { x = 10600, y = 10050, z = 0 }), "power shutoff executes")
        local elecSig = lastOfType("ELECTRICITY_CHANGED")
        T.truthy(elecSig and elecSig.hydroPowerOn == false, "power_shutoff emits hydroPowerOn=false")

        -- 4. Grounded Gossip rumor triggers populate PsychopatzCore.Gossip
        Gossip.ClearRecent()
        T.truthy(Triggers.Execute("gossip_alarm_rumor", { x = 10700, y = 10200, z = 0 }), "alarm rumor injects")
        local rumor = Gossip.PickFreshRumor({ groupKey = "dbg_grp" })
        T.truthy(rumor and rumor.event == "world.house_alarm", "alarm rumor available via PickFreshRumor")

        -- 5. Third-party mod extensibility
        local customFired = false
        T.truthy(Triggers.Register("testmod.air_raid", {
            label = "Air Raid Siren",
            category = "alarms_meta",
            order = 99,
            execute = function() customFired = true; return true end,
        }), "addon can register custom world event debug trigger")
        T.truthy(Triggers.Execute("testmod.air_raid", {}), "custom trigger executes")
        T.truthy(customFired, "custom trigger callback invoked")
        Triggers.Unregister("testmod.air_raid")

        EngineSignals.Unsubscribe("*", "test.world_event_debug_capture")
        Gossip.ClearRecent()
    end)

    T.test("map_context_provider_mounts_submenu_only_when_debug_authorized", function()
        T.addPackagePaths()
        local MapHost = require "PsychopatzCore/UI/Map/PsychopatzMapHost"
        local Debug = require "PsychopatzCore/Debug/PsychopatzDebug"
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
        local addedOn = MapHost.Contexts.Augment(mockMap, ctxOn, 200, 300)
        T.truthy(addedOn >= 1, "debug-authorized map right-click augments world event submenu")
        local foundRoot = nil
        for i = 1, #ctxOn.options do
            if string.find(tostring(ctxOn.options[i].label), "Trigger World Event Here", 1, true) then
                foundRoot = ctxOn.options[i]
                break
            end
        end
        T.truthy(foundRoot and foundRoot.sub and #(foundRoot.sub.options or {}) >= 3,
            "world event submenu populates all 3 trigger categories")

        allowDebug = false
        local ctxOff = makeMockContext()
        MapHost.Contexts.Augment(mockMap, ctxOff, 200, 300)
        local foundWhenOff = false
        for i = 1, #ctxOff.options do
            if string.find(tostring(ctxOff.options[i].label), "Trigger World Event Here", 1, true) then
                foundWhenOff = true
            end
        end
        T.falsy(foundWhenOff, "unauthorized/debug-OFF player never sees world event debug menu")

        _G.getSpecificPlayer = prevGetPlayer
        _G.isDebugEnabled = prevIsDebug
        _G.isClient = prevIsClient
    end)
end)

return T.finish("debug_profiler_kernel.world_event_debug_triggers")
