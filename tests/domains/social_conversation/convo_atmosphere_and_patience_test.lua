-- Regression & performance tests for PsychopatzConvoAtmosphere (worldEra + RAM patience).
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("social_conversation.convo_atmosphere_and_patience", function()
    T.test("world_era_classification_and_session_patience_lifecycle", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })
        local Atmo = require("PsychopatzCore/ConvoEngine/PsychopatzConvoAtmosphere")
        local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")

        T.truthy(Dialogue.KnownWhenKeys.worldEra == true, "Dialogue.KnownWhenKeys includes worldEra")
        T.truthy(Dialogue.KnownWhenKeys.patienceLevel == true, "Dialogue.KnownWhenKeys includes patienceLevel")

        T.equal(Atmo.ClassifyWorldEra({ worldAgeHours = 48, power = true, water = true }), "early_outbreak")
        T.equal(Atmo.ClassifyWorldEra({ worldAgeHours = 24 * 7, power = true, water = true }), "helicopter_week")
        T.equal(Atmo.ClassifyWorldEra({ worldAgeHours = 24 * 16, power = false, water = true }), "grid_collapse")
        T.equal(Atmo.ClassifyWorldEra({ worldAgeHours = 24 * 120, snowing = true }), "deep_winter")
        T.equal(Atmo.ClassifyWorldEra({ worldAgeHours = 24 * 60, power = false, water = false }), "long_haul")

        -- Warm chatty actor indoors has higher patience than terse rough injured actor in rain
        local warmActor = { actorId = "w1", personality = { sociability = 85, aggression = 20 } }
        local roughActor = { actorId = "r1", personality = { sociability = 20, aggression = 85 } }
        local pWarm = Atmo.NewPatience(warmActor, { indoors = true })
        local pRough = Atmo.NewPatience(roughActor, { injured = true, raining = true })
        T.truthy(pWarm.max > pRough.max, "warm indoor actor has higher patience than rough injured actor in rain")

        -- Tick rough actor until low -> emits grounded wrap-up cue once, never spams
        local sawCue = nil
        local cueCount = 0
        for _ = 1, 6 do
            local res = Atmo.TickTurn(pRough, roughActor, { injured = true, raining = true })
            if res.wrapCue then
                sawCue = res.wrapCue
                cueCount = cueCount + 1
            end
        end
        T.equal(cueCount, 1, "wrapCue emits exactly once per session")
        T.truthy(type(sawCue) == "string" and string.find(sawCue, "bleeding", 1, true) ~= nil,
            "injured wrapCue references bleeding: " .. tostring(sawCue))
        T.equal(Atmo.PatienceLevel(pRough), "exhausted")

        -- 1,000-cycle latency micro-benchmark (< 150ms)
        local t0 = os.clock()
        for _ = 1, 1000 do
            local ctx = {}
            Atmo.ApplyToDialogueContext(ctx, { worldAgeHours = 400, power = false }, pWarm)
        end
        local ms = (os.clock() - t0) * 1000
        T.truthy(ms < 150, string.format("1,000 Atmosphere calls < 150ms (took %.2fms)", ms))
    end)
end)

T.finish("social_conversation.convo_atmosphere_and_patience")
