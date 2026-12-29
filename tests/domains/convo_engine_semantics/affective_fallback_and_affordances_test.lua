-- Distilled MIT VADER + Apache-2.0 GoEmotions Affective Fallback Scorer
-- & Survival Affordances non-mocked tests (K6-2).
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("convo_engine_semantics.affective_fallback_and_affordances", function()
    T.test("affective_scorer_handles_unseen_emotion_negation_and_modifiers", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local Scorer = require "PsychopatzCore/ConvoEngine/NLU/AffectiveFallbackScorer"
        local Normalizer = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticNormalizer"

        local n1 = Normalizer.Normalize("Everything we worked for is gone and I'm sick of burying friends.")
        local s1 = Scorer.Score("Everything we worked for is gone and I'm sick of burying friends.", n1)
        T.truthy(s1 ~= nil, "unseen grief/despair statement scored")
        T.truthy(s1.affectKind == "grief" or s1.affectKind == "despair" or s1.affectKind == "anger", "classified into negative survival affect")
        T.truthy(s1.valence < -0.45, "strongly negative valence")

        local n2 = Normalizer.Normalize("I'm really grateful we survived that mess.")
        local s2 = Scorer.Score("I'm really grateful we survived that mess.", n2)
        T.truthy(s2 ~= nil and (s2.affectKind == "gratitude" or s2.affectKind == "relief"), "positive gratitude/relief scored")
        T.truthy(s2.valence > 0.45, "positive valence with intensifier")

        -- Negation inversion: "I am not terrified anymore" flips negative fear -> calm/relief
        local n3 = Normalizer.Normalize("I am never terrified anymore.")
        local s3 = Scorer.Score("I am never terrified anymore.", n3)
        T.truthy(s3 ~= nil and s3.valence > 0 and s3.affectKind == "relief", "negated fear flips to relief")

        -- OOD guards: factual questions, task commands, modern words, and gibberish return nil
        T.equal(Scorer.Score("What's my bank balance?", Normalizer.Normalize("What's my bank balance?")), nil, "bank balance question guarded")
        T.equal(Scorer.Score("book a flight to chicago", Normalizer.Normalize("book a flight to chicago")), nil, "flight booking guarded")
        T.equal(Scorer.Score("purple elephant saxophone", Normalizer.Normalize("purple elephant saxophone")), nil, "gibberish rejected")
        T.equal(Scorer.Score("how do i reset my password", Normalizer.Normalize("how do i reset my password")), nil, "password question guarded")
    end)

    T.test("survival_affordances_and_personality_bond_grounded_replies", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local Scorer = require "PsychopatzCore/ConvoEngine/NLU/AffectiveFallbackScorer"
        local Pipeline = require "PsychopatzCore/ConvoEngine/TurnPipeline"

        local a1 = Scorer.MatchSurvivalAffordance("I'm bleeding bad over here")
        T.truthy(a1 and a1.need == "bandage", "bleeding -> bandage")
        local a2 = Scorer.MatchSurvivalAffordance("I'm freezing out here")
        T.truthy(a2 and a2.need == "warmth_fire", "freezing -> warmth_fire")
        local a3 = Scorer.MatchSurvivalAffordance("It's pitch dark in this hallway")
        T.truthy(a3 and a3.need == "flashlight", "pitch dark -> flashlight")
        local a4 = Scorer.MatchSurvivalAffordance("The door is locked tight")
        T.truthy(a4 and a4.need == "crowbar", "locked door -> crowbar")
        local a5 = Scorer.MatchSurvivalAffordance("I'm out of shells")
        T.truthy(a5 and a5.need == "ammo", "out of shells -> ammo")
        T.equal(Scorer.MatchSurvivalAffordance("What's my bank balance?"), nil, "OOD never hits affordance")

        -- Warm companion comforts vs hostile rival brushes off
        local warm = Pipeline.ResolveAffectiveOrAffordanceFallback(
            "Everything we worked for is gone and I'm sick of burying friends.",
            { confidence = 0.0 },
            "ASK_CLARIFICATION",
            { stance = "positive", bondClass = "friend" }
        )
        local hostile = Pipeline.ResolveAffectiveOrAffordanceFallback(
            "Everything we worked for is gone and I'm sick of burying friends.",
            { confidence = 0.0 },
            "ASK_CLARIFICATION",
            { stance = "negative", bondClass = "enmity" }
        )
        T.truthy(warm and warm.branch == "AFFECTIVE_FALLBACK" and warm.reply ~= "", "warm companion gets affective reply")
        T.truthy(hostile and hostile.branch == "AFFECTIVE_FALLBACK" and hostile.reply ~= "", "hostile rival gets affective reply")
        T.truthy(warm.reply ~= hostile.reply, "warm vs hostile replies are distinct and personality-grounded")

        -- Concrete intent (conf >= 0.60) MUST NOT be overridden by affective fallback
        local concrete = Pipeline.ResolveAffectiveOrAffordanceFallback(
            "I'm bleeding bad",
            { confidence = 0.85, intent = "REQUEST", action = "HEAL" },
            "COMMAND_ACCEPTED",
            { stance = "positive" }
        )
        T.equal(concrete, nil, "affective fallback never overrides concrete intent")
    end)
end)

T.finish()
