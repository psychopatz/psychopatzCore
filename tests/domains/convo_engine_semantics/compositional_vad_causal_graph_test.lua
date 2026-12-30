-- Non-mocked Core tests for compositional 3-slot realization (SurfaceLexicon +
-- ClausePlan + MicroPlanner), voice-conditioned GiftOffer, 3-axis (V, A, D) affect
-- scoring -> PAD, 6-field causal survival graph + world-state coherence,
-- social.action.out_of_scope, and thickened Build 42.23 lexicons.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("convo_engine_semantics.compositional_vad_causal_graph", function()
    T.test("surface_lexicon_text_filters_and_3slot_verbosity_caps", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local SL = require "PsychopatzCore/ConvoEngine/SurfaceLexicon"
        local TF = require "PsychopatzCore/ConvoEngine/TextFilters"
        local MP = require "PsychopatzCore/ConvoEngine/MicroPlanner"
        require "PsychopatzCore/Definitions/SurfaceLexicons/LoadBuiltins"
        SL.ResetHistory()
        MP.ResetComposeHistory()

        T.equal(TF.Apply("infected", "a_an", {}, "EN"), "an infected", "a_an handles vowel")
        T.equal(TF.Apply("walker", "a_an", {}, "EN"), "a walker", "a_an handles consonant")
        T.equal(TF.Apply("uniform", "a_an", {}, "EN"), "a uniform", "a_an keeps a before uniform")
        T.equal(TF.Apply("walker", "plural", {}, "EN"), "walkers", "plural works")

        local exp = SL.Expand("Spotted {lex.threat.walker|a_an} and two {lex.threat.walker|plural}.", {
            npcID = "t_sl", voiceRegister = "tactical", feelingFamily = "baseline",
        }, {}, { salt = "sl_1" })
        T.falsy(string.find(exp, "{", 1, true), "no unexpanded tokens: " .. exp)
        T.falsy(string.find(string.lower(exp), " a infected", 1, true), "no a+vowel glitch: " .. exp)

        -- Verbosity budgets: terse/inCombat <= 14 words & <= 2 clauses; normal <= 2 clauses; chatty+calm up to 3 clauses
        local rTerse = MP.AssembleReply({
            body = "Spotted {lex.threat.walker|a_an} near {slot.echo_target}.",
            openerKey = "opener.pad", closerKey = "closer.pad", echoTarget = "Ekron",
        }, { actorID = "c_t", voiceRegister = "tactical", verbosity = "terse", feelingFamily = "baseline" }, {}, { salt = "v1" })
        T.truthy(rTerse and rTerse.clauseCount <= 2 and rTerse.wordCount <= 14, "terse <= 2 clauses & <= 14 words: " .. tostring(rTerse and rTerse.text))
        T.truthy(string.find(rTerse.text, "Ekron", 1, true) ~= nil, "echo_target preserved in terse")

        local rNormal = MP.AssembleReply({
            body = "Pack {lex.supply.food} near {slot.echo_target}.",
            openerKey = "opener.pad", closerKey = "closer.pad", echoTarget = "Brandenburg",
        }, { actorID = "c_n", voiceRegister = "mercantile", verbosity = "normal", feelingFamily = "baseline" }, {}, { salt = "v2" })
        T.truthy(rNormal and rNormal.clauseCount <= 2, "normal <= 2 clauses")

        local rChatty = MP.AssembleReply({
            body = "Pack {lex.supply.food} near {slot.echo_target}.",
            openerKey = "opener.pad", closerKey = "closer.pad", echoTarget = "Irvington",
        }, { actorID = "c_c", voiceRegister = "warm", verbosity = "chatty", feelingFamily = "positive" }, {}, { salt = "v3" })
        T.truthy(rChatty and rChatty.clauseCount == 3, "chatty+calm supports 3 clauses: " .. tostring(rChatty and rChatty.text))

        -- Clean profanity lock: profanityStyle = "clean" never leaks profanity even when aversive/rough
        local rClean = MP.AssembleReply({
            body = "Keep clear of {slot.echo_target}.",
            openerKey = "opener.pad", closerKey = "closer.pad", echoTarget = "the gate",
        }, { actorID = "c_cl", voiceRegister = "rough", profanityStyle = "clean", feelingFamily = "aversive", verbosity = "chatty" }, {}, { salt = "v4" })
        local lowClean = string.lower(rClean.text or "")
        T.falsy(string.find(lowClean, "damn", 1, true) or string.find(lowClean, "hell", 1, true), "clean speaker leaks 0 profanity: " .. lowClean)
    end)

    T.test("three_axis_vad_separates_panic_grief_defiance_and_feeds_pad", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local Scorer = require "PsychopatzCore/ConvoEngine/NLU/AffectiveFallbackScorer"
        local Feeling = require "PsychopatzCore/Actors/PsychopatzFeeling"
        local Norm = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticNormalizer"
        Feeling.Reset()

        local pText = "i am terrified and panicking, we are trapped and surrounded"
        local gText = "i am heartbroken and mourning everyone we buried"
        local dText = "we are unbroken and defiant, we refuse to fold and we will defend this line"

        local sp = Scorer.Score(pText, Norm.Normalize(pText))
        local sg = Scorer.Score(gText, Norm.Normalize(gText))
        local sd = Scorer.Score(dText, Norm.Normalize(dText))

        T.truthy(sp and sp.arousal >= 0.75 and sp.dominance <= -0.50, "panic = high A, low D")
        T.truthy(sg and sg.arousal <= 0.35 and sg.dominance <= -0.45, "grief = low A, low D")
        T.truthy(sd and sd.arousal >= 0.72 and sd.dominance >= 0.60, "defiance = high A, high D")
        T.equal(sp.vadQuadrant, "panic", "panic quadrant")
        T.equal(sg.vadQuadrant, "grief", "grief quadrant")
        T.equal(sd.vadQuadrant, "defiance", "defiance quadrant")

        local padP = Scorer.ApplyToPAD(sp, { id = "vad_a1", personality = { bravery = 50, aggression = 50 } }, "player:patz", { actorID = "vad_a1" })
        local padG = Scorer.ApplyToPAD(sg, { id = "vad_a2", personality = { bravery = 50, aggression = 50 } }, "player:patz", { actorID = "vad_a2" })
        local padD = Scorer.ApplyToPAD(sd, { id = "vad_a3", personality = { bravery = 50, aggression = 50 } }, "player:patz", { actorID = "vad_a3" })
        T.truthy(padP.a > padG.a, "panic arousal > grief arousal in PAD")
        T.truthy(padD.d > padP.d and padD.d > padG.d, "defiance dominance > panic and grief dominance in PAD")

        local sb = Scorer.ScoreBroadcast("Survivors in Brandenburg are holding the line and defending the riverfront.")
        T.truthy(sb and sb.arousal >= 0.70 and sb.dominance >= 0.60, "ScoreBroadcast emits 3-axis VAD")
    end)

    T.test("six_field_causal_survival_graph_world_coherence_and_b42_lexicons", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        require "PsychopatzCore/Definitions/Lexicons/LoadBuiltins"
        local Scorer = require "PsychopatzCore/ConvoEngine/NLU/AffectiveFallbackScorer"
        local Lex = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"

        local wet = Scorer.MatchSurvivalAffordance("my clothes are soaked", nil, { allowQuestions = true })
        T.truthy(wet and wet.condition == "wet_clothes" and wet.skill == "Tailoring" and type(wet.searchRooms) == "table", "6-field wet_clothes")
        local rWet = Scorer.ComposeCausalAdvice(wet, { raining = true, cold = true })
        T.truthy(string.find(string.lower(rWet), "towel", 1, true) ~= nil, "wet clothes advice mentions towel")

        local gen = Scorer.MatchSurvivalAffordance("generator's sputtering", nil, { allowQuestions = true })
        T.truthy(gen and gen.condition == "generator_failing" and gen.skill == "Electrical", "6-field generator_failing")
        local rGen = Scorer.ComposeCausalAdvice(gen, {})
        T.truthy(string.find(string.lower(rGen), "electronic scrap", 1, true) ~= nil, "generator advice mentions electronic scrap")

        local cut = Scorer.MatchSurvivalAffordance("deep cut", nil, { allowQuestions = true })
        T.truthy(cut and cut.condition == "deep_wound" and cut.skill == "FirstAid", "6-field deep_wound")

        local fridge = Scorer.MatchSurvivalAffordance("is the fridge food still good", nil, { allowQuestions = true })
        local rFridge, cohF = Scorer.ComposeCausalAdvice(fridge, { powerOn = false, day = 10 })
        T.equal(cohF, "power_out_fridge_rotten", "powerOn=false day=10 flags rotten fridge")
        T.truthy(string.find(string.lower(rFridge), "rotten", 1, true) ~= nil, "fridge warning says rotten")

        local water = Scorer.MatchSurvivalAffordance("out of water", nil, { allowQuestions = true })
        local rWater, cohW = Scorer.ComposeCausalAdvice(water, { waterOn = false, day = 10 })
        T.equal(cohW, "water_out_boil_or_rain", "waterOn=false shifts to rain/boil")
        T.truthy(string.find(string.lower(rWater), "rain", 1, true) ~= nil and string.find(string.lower(rWater), "boil", 1, true) ~= nil, "water advice mentions rain and boil")

        local preBar = Scorer.GetActionPrecondition("barricade")
        T.truthy(preBar and preBar.skill == "Carpentry" and type(preBar.requiredItems) == "table", "barricade precondition indexed")
        local preRef = Scorer.GetActionPrecondition("refuel")
        T.truthy(preRef and preRef.skill == "Mechanics" and preRef.requiredItems[1] == "gas_can", "refuel precondition indexed")

        -- Thickened Build 42.23 towns, skills, wounds
        T.truthy(Lex.LookupToken("knox_world", "ekron", "EN") ~= nil, "B42 Ekron")
        T.truthy(Lex.LookupToken("knox_world", "brandenburg", "EN") ~= nil, "B42 Brandenburg")
        T.truthy(Lex.LookupToken("knox_world", "irvington", "EN") ~= nil, "B42 Irvington")
        T.truthy(Lex.LookupToken("roles_and_relations", "knapping", "EN") ~= nil, "B42 Knapping")
        T.truthy(Lex.LookupToken("roles_and_relations", "blacksmithing", "EN") ~= nil, "B42 Blacksmithing")
        T.truthy(Lex.LookupToken("roles_and_relations", "glassmaking", "EN") ~= nil, "B42 Glassmaking")
        T.truthy(Lex.MatchTokens("medical_and_wounds", { "lodged", "bullet" }, "EN") ~= nil, "B42 lodged bullet")
        T.truthy(Lex.MatchTokens("medical_and_wounds", { "deep", "wound" }, "EN") ~= nil, "B42 deep wound")
    end)
end)

T.finish()
