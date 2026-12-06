-- EngineSignals Build 42 weather/electricity normalization and SocialFlavorClient thread/scene continuity.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("social_conversation.engine_signals_and_flavor_continuity", function()
    T.test("engine_signals_weather_period_and_electricity_changed", function()
        T.addPackagePaths()

        local registered = {}
        local function makeEvent(name)
            return {
                Add = function(fn)
                    registered[name] = registered[name] or {}
                    registered[name][#registered[name] + 1] = fn
                end,
            }
        end

        Events = {
            OnWorldSound = makeEvent("OnWorldSound"),
            OnAmbientSound = makeEvent("OnAmbientSound"),
            OnDeviceText = makeEvent("OnDeviceText"),
            OnThunderEvent = makeEvent("OnThunderEvent"),
            OnWeatherPeriodStart = makeEvent("OnWeatherPeriodStart"),
            OnWeatherPeriodStage = makeEvent("OnWeatherPeriodStage"),
            OnWeatherPeriodComplete = makeEvent("OnWeatherPeriodComplete"),
            OnWeatherPeriodStop = makeEvent("OnWeatherPeriodStop"),
            OnElectricityChanged = makeEvent("OnElectricityChanged"),
        }

        local worldHydroOn = true
        getWorld = function()
            return {
                isHydroPowerOn = function() return worldHydroOn end,
            }
        end
        getGameTime = function()
            return {
                getWorldAgeHours = function() return 48.5 end,
            }
        end
        local cmRain, cmSnow, cmFog, cmTemp = 0, 0, 0, 12
        getClimateManager = function()
            return {
                getRainIntensity = function() return cmRain end,
                getSnowIntensity = function() return cmSnow end,
                getFogIntensity = function() return cmFog end,
                getTemperature = function() return cmTemp end,
            }
        end

        package.loaded["PsychopatzCore/Events/PC_EngineSignals"] = nil
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.EngineSignals = nil
        local Signals = require("PsychopatzCore/Events/PC_EngineSignals")
        Signals.Reset({ clearSubscribers = true, resetHooks = true })

        -- Lazy hooks: unsubscribed weather/electricity events must not be hooked yet.
        assert(registered.OnWeatherPeriodStart == nil, "weather hooks must stay lazy until subscribed")
        assert(registered.OnElectricityChanged == nil, "electricity hook must stay lazy until subscribed")

        local weatherEvents = {}
        Signals.Subscribe(Signals.TYPES.WEATHER_PERIOD, "test.weather", function(sig)
            weatherEvents[#weatherEvents + 1] = sig
        end, 10)
        assert(#(registered.OnWeatherPeriodStart or {}) == 1, "OnWeatherPeriodStart hooked on subscribe")
        assert(#(registered.OnWeatherPeriodStage or {}) == 1, "OnWeatherPeriodStage hooked on subscribe")
        assert(#(registered.OnWeatherPeriodComplete or {}) == 1, "OnWeatherPeriodComplete hooked on subscribe")
        assert(#(registered.OnWeatherPeriodStop or {}) == 1, "OnWeatherPeriodStop hooked on subscribe")

        -- Strict Build 42 WeatherPeriod fake: ONLY real Java methods (no fake isRaining/isSnowing!)
        local function makeB42WeatherPeriod(opts)
            return {
                getCurrentStageID = function() return opts.stageID end,
                getCurrentStrength = function() return opts.strength or 0.5 end,
                getPrecipitationFinal = function() return opts.precip or 0 end,
                isBlizzard = function() return opts.blizzard == true end,
                isThunderStorm = function() return opts.thunder == true end,
                isTropicalStorm = function() return opts.tropical == true end,
                hasHeavyRain = function() return opts.heavyRain == true end,
                hasStorm = function() return opts.hasStorm == true end,
                hasBlizzard = function() return opts.hasBlizzard == true end,
                hasTropical = function() return opts.hasTropical == true end,
            }
        end

        -- 1. Rain at OnWeatherPeriodStart while ClimateManager rainIntensity is still 0 (stageID=1 SHOWERS)
        cmTemp, cmRain, cmSnow, cmFog = 14, 0, 0, 0
        registered.OnWeatherPeriodStart[1](makeB42WeatherPeriod({ stageID = 1, strength = 0.55 }))
        assert(weatherEvents[1].weather == "rain" and weatherEvents[1].isRaining == true,
            "Build 42 stageID=1 (SHOWERS) at temp=14 must normalize to rain even when cmRain=0")

        -- 2. Snow at OnWeatherPeriodStart when freezing (stageID=2 HEAVY_PRECIP, temp=-4)
        cmTemp, cmRain, cmSnow, cmFog = -4, 0, 0, 0
        registered.OnWeatherPeriodStart[1](makeB42WeatherPeriod({ stageID = 2, strength = 0.65 }))
        assert(weatherEvents[2].weather == "snow" and weatherEvents[2].isSnowing == true,
            "Build 42 stageID=2 at freezing temp must normalize to snow")

        -- 3. Storm via stageID=3 / isThunderStorm
        cmTemp, cmRain, cmSnow, cmFog = 12, 0, 0, 0
        local stormPeriod = makeB42WeatherPeriod({ stageID = 3, strength = 0.85, thunder = true })
        registered.OnWeatherPeriodStart[1](stormPeriod)
        assert(weatherEvents[3].weather == "storm" and weatherEvents[3].isStorm == true and weatherEvents[3].stageID == 3,
            "Build 42 storm period must normalize to storm")

        -- 4. Blizzard via stageID=7 / isBlizzard
        cmTemp = -10
        registered.OnWeatherPeriodStage[1](makeB42WeatherPeriod({ stageID = 7, strength = 0.9, blizzard = true }))
        assert(weatherEvents[4].weather == "blizzard" and weatherEvents[4].isBlizzard == true,
            "Build 42 blizzard period must normalize to blizzard")

        -- 5. Fog via ClimateManager fogIntensity
        cmTemp, cmRain, cmSnow, cmFog = 10, 0, 0, 0.55
        registered.OnWeatherPeriodStage[1](makeB42WeatherPeriod({ stageID = 0, strength = 0.2 }))
        assert(weatherEvents[5].weather == "fog" and weatherEvents[5].isFog == true,
            "Build 42 fog intensity must normalize to fog")

        -- 6. Complete normalizes to clear
        cmFog = 0
        registered.OnWeatherPeriodComplete[1](stormPeriod)
        assert(weatherEvents[6].phase == "complete" and weatherEvents[6].weather == "clear"
            and weatherEvents[6].isStorm == false, "completed weather should normalize to clear")

        local powerEvents = {}
        Signals.Subscribe(Signals.TYPES.ELECTRICITY_CHANGED, "test.power", function(sig)
            powerEvents[#powerEvents + 1] = sig
        end, 10)
        assert(#(registered.OnElectricityChanged or {}) == 1, "OnElectricityChanged hooked on subscribe")

        worldHydroOn = false
        registered.OnElectricityChanged[1]({
            getX = function() return 10500 end,
            getY = function() return 9800 end,
            getZ = function() return 0 end,
        })
        assert(#powerEvents == 1, "expected 1 electricity changed event")
        assert(powerEvents[1].hydroPowerOn == false, "hydroPowerOn should be false")
        assert(powerEvents[1].squareX == 10500, "squareX should be normalized")
        assert(powerEvents[1].squareY == 9800, "squareY should be normalized")
        assert(powerEvents[1].squareZ == 0, "squareZ should be normalized")
        assert(powerEvents[1].worldAgeHours == 48.5, "worldAgeHours should be populated")

        Signals.Reset({ clearSubscribers = true, resetHooks = true })
    end)

    T.test("social_flavor_client_preserves_active_thread_and_scene_continuations", function()
        T.addPackagePaths()

        local clockMs = 10000
        getTimeInMillis = function() return clockMs end
        getTimestampMs = function() return clockMs end

        local Client = require("PsychopatzCore/Conversation/PsychopatzSocialFlavorClient")
        local EventBus = PsychopatzCore.Events
        Client.Reset()

        local delivered = {}
        local owner = {}
        EventBus.subscribe(Client.EVENT_DELIVERED, function(ev)
            delivered[#delivered + 1] = {
                eventID = ev.item.eventID,
                speakerID = ev.item.speakerID,
                lane = ev.item.lane,
                text = ev.text,
            }
        end, owner)

        -- 1. 3-turn beat thread: Speaker A -> Speaker B -> Speaker A wrap-up
        local ok1, r1 = Client.Enqueue({
            eventID = "beat_t1",
            speakerID = "npc_a",
            family = "weather_rain",
            lane = "beat",
            threadID = "thread_rain_1",
            text = "Rain is coming down hard.",
            priority = 40,
            cooldowns = { familyMs = 30000, speakerMs = 20000, ambientMs = 4500 },
        })
        assert(ok1 == true, "turn 1 enqueue failed: " .. tostring(r1))
        local pub1 = Client.Pump(clockMs)
        assert(pub1 == true, "turn 1 should publish")

        -- Turn 2 from Speaker B arrives within family/ambient cooldowns
        clockMs = clockMs + 2600
        local ok2, r2 = Client.Enqueue({
            eventID = "beat_t2",
            speakerID = "npc_b",
            family = "weather_rain",
            lane = "beat",
            threadID = "thread_rain_1",
            text = "Let's get under cover before we soak through.",
            priority = 40,
            cooldowns = { familyMs = 30000, speakerMs = 20000, ambientMs = 4500 },
        })
        assert(ok2 == true, "turn 2 enqueue failed: " .. tostring(r2))
        local pub2 = Client.Pump(clockMs)
        assert(pub2 == true, "turn 2 should publish without ambient/family drop")

        -- Turn 3 wraps back to Speaker A well within speaker_cooldown (20s)
        clockMs = clockMs + 3000
        local ok3, r3 = Client.Enqueue({
            eventID = "beat_t3",
            speakerID = "npc_a",
            family = "weather_rain",
            lane = "beat",
            threadID = "thread_rain_1",
            text = "Right behind you.",
            priority = 40,
            cooldowns = { familyMs = 30000, speakerMs = 20000, ambientMs = 4500 },
        })
        assert(ok3 == true, "turn 3 (same speaker wrap-up) must not be dropped by speaker_cooldown: " .. tostring(r3))
        local pub3 = Client.Pump(clockMs)
        assert(pub3 == true, "turn 3 should publish")

        -- 2. Unrelated new ambient line in the same family still respects family_cooldown
        clockMs = clockMs + 3000
        local okBlocked, reasonBlocked = Client.Enqueue({
            eventID = "ambient_blocked",
            speakerID = "npc_c",
            family = "weather_rain",
            lane = "ambient",
            text = "Another rain line.",
            priority = 35,
            cooldowns = { familyMs = 30000, speakerMs = 20000, ambientMs = 4500 },
        })
        assert(okBlocked == false and reasonBlocked == "family_cooldown",
            "unrelated ambient should still be gated by family_cooldown, got: " .. tostring(reasonBlocked))

        -- 3. Multi-turn scene continuity (Speaker A -> Speaker B -> Speaker A)
        clockMs = clockMs + 5000
        local s1 = Client.Enqueue({
            eventID = "scene_t1",
            speakerID = "npc_a",
            family = "social_scene",
            lane = "scene",
            sceneID = "scene_42",
            text = "Got a minute to talk?",
            priority = 80,
            cooldowns = { familyMs = 30000, speakerMs = 20000 },
        })
        assert(s1 == true, "scene turn 1 enqueue failed")
        assert(Client.Pump(clockMs) == true, "scene turn 1 should publish")

        clockMs = clockMs + 2800
        local s2 = Client.Enqueue({
            eventID = "scene_t2",
            speakerID = "npc_b",
            family = "social_scene",
            lane = "scene",
            sceneID = "scene_42",
            text = "Sure, what is on your mind?",
            priority = 80,
            cooldowns = { familyMs = 30000, speakerMs = 20000 },
        })
        assert(s2 == true, "scene turn 2 enqueue failed")
        assert(Client.Pump(clockMs) == true, "scene turn 2 should publish")

        clockMs = clockMs + 2800
        local s3, s3r = Client.Enqueue({
            eventID = "scene_t3",
            speakerID = "npc_a",
            family = "social_scene",
            lane = "scene",
            sceneID = "scene_42",
            text = "We are running low on bandages.",
            priority = 80,
            cooldowns = { familyMs = 30000, speakerMs = 20000 },
        })
        assert(s3 == true, "scene turn 3 must not be dropped by speaker_cooldown: " .. tostring(s3r))
        assert(Client.Pump(clockMs) == true, "scene turn 3 should publish")

        assert(#delivered == 6, "expected all 6 turns (3 beat + 3 scene) delivered, got " .. tostring(#delivered))
        assert(delivered[1].eventID == "beat_t1", "beat turn 1 order")
        assert(delivered[2].eventID == "beat_t2", "beat turn 2 order")
        assert(delivered[3].eventID == "beat_t3", "beat turn 3 order")
        assert(delivered[4].eventID == "scene_t1", "scene turn 1 order")
        assert(delivered[5].eventID == "scene_t2", "scene turn 2 order")
        assert(delivered[6].eventID == "scene_t3", "scene turn 3 order")

        EventBus.clearOwner(owner)
        Client.Reset()
    end)
end)

return T.finish("social_conversation.engine_signals_and_flavor_continuity")
