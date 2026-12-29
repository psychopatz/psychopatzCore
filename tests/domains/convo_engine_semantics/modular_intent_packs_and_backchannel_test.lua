-- Non-mocked unit tests for E7B modular EN intent packs, context-aware
-- DISCOURSE_BACKCHANNEL (aversive PAD vs calm/warm), typed "Tell me about yourself.",
-- 1993 Knox Country lore pools, and spatial/conflict pack classification.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("convo_engine_semantics.modular_intent_packs_and_backchannel", function()
    T.test("core_modular_packs_classify_and_route_cleanly", function()
        T.addPackagePaths()
        local Semantics = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic")
        local Classifier = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticIntentClassifier")
        local Normalizer = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticNormalizer")
        local Router = require("PsychopatzCore/ConvoEngine/SocialDefaultRouter")
        require("PsychopatzCore/Definitions/Intents/Packs/LoadPacks_EN")

        T.truthy(Classifier.Datasets["core.conflict_deescalation.en"] ~= nil, "conflict_and_deescalation_en loaded")
        T.truthy(Classifier.Datasets["core.knox_1993_lore.en"] ~= nil, "knox_1993_lore_en loaded")
        T.truthy(Classifier.Datasets["core.social_banter_bonds.en"] ~= nil, "social_banter_and_bonds_en loaded")
        T.truthy(Classifier.Datasets["core.spatial_navigation.en"] ~= nil, "spatial_and_navigation_en loaded")

        local function classify(text)
            local norm = Normalizer.Normalize(text, {})
            return Classifier.Classify(norm, {})
        end

        -- 1. Conflict & de-escalation
        local cSurr = classify("hands up don't shoot")
        T.truthy(cSurr and cSurr.ir and cSurr.ir.action == "HOLD_FIRE", "surrender -> HOLD_FIRE")
        local cTruce = classify("let's call a truce")
        T.truthy(cTruce and cTruce.ir and cTruce.ir.intent == "DEESCALATE", "truce -> DEESCALATE")

        -- 2. 1993 Knox Country lore
        local cLore = classify("ever eat at spiffo's before all this?")
        T.truthy(cLore and cLore.ir and cLore.ir.subject == "KNOX_LORE", "Spiffo's -> KNOX_LORE")
        local rLore = Router.Resolve(cLore.ir, { feelingFamily = "positive" })
        T.truthy(type(rLore) == "table" and rLore.poolID == "core.social.knox_lore" and type(rLore.text) == "string" and #rLore.text > 10, "Knox lore resolves to 1993 reply")

        -- 3. Context-aware DISCOURSE_BACKCHANNEL (aversive PAD.v <= -20 vs warm/calm)
        local cBack = classify("fair enough")
        T.truthy(cBack and cBack.ir and cBack.ir.intent == "DISCOURSE_BACKCHANNEL", "fair enough -> DISCOURSE_BACKCHANNEL")
        local rAversive = Router.Resolve(cBack.ir, { feelingFamily = "aversive", padV = -35 }, { salt = "bc:1" })
        local rWarm = Router.Resolve(cBack.ir, { feelingFamily = "positive", padV = 25 }, { salt = "bc:1" })
        T.truthy(type(rAversive) == "table" and rAversive.poolID == "core.social.backchannel", "aversive backchannel resolves pool")
        T.truthy(type(rWarm) == "table" and rWarm.poolID == "core.social.backchannel", "warm backchannel resolves pool")
        T.truthy(rAversive.text ~= rWarm.text, "aversive and warm backchannel replies diverge")
        T.equal(rAversive.variantID, "backchannel_aversive", "aversive feeling picks tense pushback variant")
        T.equal(rWarm.variantID, "backchannel_positive", "positive feeling picks warm continuation variant")

        -- 4. Typed "Tell me about yourself."
        local cAbout = classify("Tell me about yourself.")
        T.truthy(cAbout and cAbout.ir and cAbout.ir.topic == "about_you", "Tell me about yourself -> topic=about_you")

        -- 5. Spatial & navigation
        local cNav1 = classify("stay by the truck")
        local cNav2 = classify("head upstairs with me")
        local cNav3 = classify("watch the stairwell for walkers")
        T.truthy(cNav1 and cNav1.ir and cNav1.ir.action == "STAY", "stay by the truck -> STAY")
        T.truthy(cNav2 and cNav2.ir and cNav2.ir.action == "FOLLOW", "head upstairs with me -> FOLLOW")
        T.truthy(cNav3 and cNav3.ir and cNav3.ir.action == "GUARD", "watch the stairwell -> GUARD")
    end)
end)

T.finish()
