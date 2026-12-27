-- Regression tests for:
-- 1. Core PsychopatzMapTracking multi-pin primitive (actors + future quest/fetch objectives,
--    focus management, manual vs auto_rendezvous pin ownership, knowledge-gated labels,
--    pluggable metadata providers, and live bearing/distance).
-- 2. Vanilla DeviceData radio noise delegation (zero custom addSound, scan silent,
--    0% volume / headphones / muted silent, hail/transmit delegates to doReceiveSignal).
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("ui_preview_map.map_tracking_and_radio_noise", function()
    T.test("map_tracking_multi_pin_focus_knowledge_and_future_quest_pins", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
        })
        _G.Events = _G.Events or {}
        _G.Events.OnMainMenuEnter = _G.Events.OnMainMenuEnter or { Add = function() end }
        _G.Events.OnResetLua = _G.Events.OnResetLua or { Add = function() end }
        _G.Events.OnServerCommand = _G.Events.OnServerCommand or { Add = function() end }
        _G.Events.OnGameStart = _G.Events.OnGameStart or { Add = function() end }
        _G.Events.OnCreatePlayer = _G.Events.OnCreatePlayer or { Add = function() end }

        local MapTracking = require "PsychopatzCore/World/PsychopatzMapTracking"
        local akClient = require "PsychopatzCore/Actors/PsychopatzActorKnowledgeClient"
        MapTracking.ResetForTests()
        akClient.Store = {}

        -- 1. Multi-pin two actors + one future quest objective pin simultaneously
        MapTracking.Pin("actor_carrie", { kind = "actor", category = "trader", pinnedBy = "auto_rendezvous", x = 400, y = 1000 })
        MapTracking.Pin("actor_princess", { kind = "actor", category = "trader", pinnedBy = "manual", x = 1600, y = 1000 })
        MapTracking.Pin({
            id = "quest:fetch_meds_1",
            kind = "objective",
            category = "quest",
            label = "Fetch Antibiotics (Cortman Medical)",
            status = "ACTIVE",
            x = 1200,
            y = 1400,
            pinnedBy = "quest",
        })

        T.equal(MapTracking.Count(), 3, "supports multiple simultaneous pins across actors and quest objectives")
        T.equal(MapTracking.Count({ category = "trader" }), 2, "filters count by category")
        T.equal(MapTracking.Count({ kind = "objective" }), 1, "filters count by kind")
        T.equal(MapTracking.GetFocus(), "quest:fetch_meds_1", "latest pin starts focused")

        -- 2. Strict knowledge gating: unintroduced actor never leaks raw name
        local beforeIntro = MapTracking.ResolvePin(MapTracking.GetPin("actor_carrie"), {
            playerPos = { x = 1000, y = 1000, z = 0 },
        })
        T.equal(beforeIntro.label, "Stranger", "unknown actor defaults strictly to Stranger")
        T.equal(beforeIntro.bearing, "W", "computes live cardinal bearing via SpatialRelation")
        T.truthy(string.find(tostring(beforeIntro.distBand or ""), "600m", 1, true) ~= nil,
            "computes live distance band: " .. tostring(beforeIntro.distBand))

        -- Once knowledge learns first name + role, resolved label updates cleanly
        akClient.Store["actor_carrie"] = {
            nameKnown = true,
            knownName = "Carrie",
            roleKnown = true,
            knownRoleLabel = "Merchant",
        }
        local afterIntro = MapTracking.ResolvePin(MapTracking.GetPin("actor_carrie"), {
            playerPos = { x = 1000, y = 1000, z = 0 },
        })
        T.equal(afterIntro.label, "Carrie | Merchant", "known actor shows gated name + role")

        -- 3. Metadata provider enriches status & discovered frequency
        MapTracking.RegisterMetadataProvider("test:trader_meta", {
            priority = 90,
            resolve = function(pin)
                if pin.id == "actor_carrie" then
                    return { status = "EN ROUTE", frequencyKhz = 100200 }
                end
                return nil
            end,
        })
        local enriched = MapTracking.ResolvePin(MapTracking.GetPin("actor_carrie"), {
            playerPos = { x = 1000, y = 1000, z = 0 },
        })
        T.equal(enriched.status, "EN ROUTE", "metadata provider supplies status")
        T.equal(enriched.frequencyKhz, 100200, "metadata provider supplies discovered frequencyKhz")
        MapTracking.UnregisterMetadataProvider("test:trader_meta")

        -- 4. Auto-unpin respects manual pin ownership
        local removedAuto = MapTracking.Unpin("actor_carrie", { onlyPinnedBy = "auto_rendezvous" })
        T.equal(removedAuto, true, "auto_rendezvous pin removed cleanly")
        local keptManual = MapTracking.Unpin("actor_princess", { onlyPinnedBy = "auto_rendezvous" })
        T.equal(keptManual, false, "manual pin preserved when onlyPinnedBy=auto_rendezvous")
        T.equal(MapTracking.IsPinned("actor_princess"), true, "manual pin remains tracked")

        -- 5. Focus switches cleanly
        T.equal(MapTracking.SetFocus("actor_princess"), true, "SetFocus selects pinned actor")
        T.equal(MapTracking.GetFocus(), "actor_princess", "focus reflects actor_princess")

        MapTracking.ResetForTests()
    end)

    T.test("radio_noise_delegates_to_vanilla_device_data_volume", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
        })
        local addSoundCalls = 0
        local prevAddSound = _G.addSound
        _G.addSound = function()
            addSoundCalls = addSoundCalls + 1
        end

        local Signals = require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSSignals"
        local receiveCalls = 0
        local state = {
            on = true,
            muted = false,
            hp = -1,
            vol = 0.2,
        }
        local mockData = {
            getIsTurnedOn = function() return state.on end,
            getMicIsMuted = function() return state.muted end,
            getHeadphoneType = function() return state.hp end,
            getDeviceVolume = function() return state.vol end,
            doReceiveSignal = function(_, dist)
                receiveCalls = receiveCalls + 1
                return dist
            end,
        }
        local ctx = { deviceData = mockData, player = {} }

        -- Scan emits zero custom pings (vanilla updateSimple handles powered radio)
        T.equal(Signals.EmitRadioNoise(ctx, "scan"), false, "scan delegates to vanilla passive radio loop")
        T.equal(receiveCalls, 0, "scan does not fire doReceiveSignal")

        -- Volume 0% is completely silent
        state.vol = 0.0
        T.equal(Signals.EmitRadioNoise(ctx, "transmit"), false, "0% volume is silent")
        T.equal(receiveCalls, 0, "0% volume does not fire doReceiveSignal")

        -- Headphones connected is completely silent
        state.vol = 0.8
        state.hp = 1
        T.equal(Signals.EmitRadioNoise(ctx, "hail"), false, "headphones prevent world noise")
        T.equal(receiveCalls, 0, "headphones do not fire doReceiveSignal")

        -- Unmuted, audible, speaker mode delegates to vanilla DeviceData:doReceiveSignal(0)
        state.hp = -1
        state.vol = 0.25
        T.equal(Signals.EmitRadioNoise(ctx, "hail"), true, "audible hail delegates to DeviceData")
        T.equal(Signals.EmitRadioNoise(ctx, "transmit"), true, "audible transmit delegates to DeviceData")
        T.equal(receiveCalls, 2, "delegated twice to vanilla DeviceData:doReceiveSignal")
        T.equal(addSoundCalls, 0, "zero custom addSound bypass calls")

        _G.addSound = prevAddSound
    end)
end)

T.finish()
