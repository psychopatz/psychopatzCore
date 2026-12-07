local T = require("tools.test_kernel.lua.kernel")

T.suite("social_conversation.voice_profile_registry", function()
    T.test("maps_unlimited_archetypes_into_five_voice_registers_and_supports_1_entry_extension", function()
        T.addPackagePaths()
        local VPR = require("PsychopatzCore/ConvoEngine/VoiceProfileRegistry")

        -- Built-in aliases & compound archetype IDs
        T.equal(VPR.ResolveRole("bandit"), "looter", "bandit alias maps to looter")
        T.equal(VPR.ResolveRole("pnc_raider_heavy"), "looter", "compound raider maps to looter")
        T.equal(VPR.ResolveRole("dt_merchant_guns"), "trader", "compound merchant maps to trader")
        T.equal(VPR.ResolveRole("military_patrol"), "guard", "compound military maps to guard")
        T.equal(VPR.ResolveRole("independent"), "neutral", "independent maps to neutral")

        -- 5 core voice registers
        T.equal(VPR.ResolveVoiceRegister("looter"), "rough", "looter -> rough")
        T.equal(VPR.ResolveVoiceRegister("trader"), "mercantile", "trader -> mercantile")
        T.equal(VPR.ResolveVoiceRegister("guard"), "tactical", "guard -> tactical")
        T.equal(VPR.ResolveVoiceRegister("medic"), "warm", "medic -> warm")
        T.equal(VPR.ResolveVoiceRegister("neutral"), "guarded", "neutral -> guarded")
        T.equal(VPR.ResolveVoiceRegister("looter", "hostile", "family"), "warm",
            "family/lover bond overrides register to warm")

        -- Role-weighted choice biases
        T.truthy(VPR.GetChoiceBias("looter", "DISAGREE") > 0, "looter favors DISAGREE")
        T.truthy(VPR.GetChoiceBias("trader", "NEGOTIATE") > 0, "trader favors NEGOTIATE")
        T.truthy(VPR.GetChoiceBias("medic", "COMFORT") > 0, "medic favors COMFORT")
        T.truthy(VPR.GetChoiceBias("neutral", "WITHDRAW") > 0, "neutral favors WITHDRAW")

        -- 1-entry declarative extension for a brand new archetype
        local ok, id = VPR.RegisterRole("smuggler", {
            voiceRegister = "rough",
            aliases = { "black_market", "fence" },
            choiceBias = { PROTECT_SOURCE = 0.22, NEGOTIATE = 0.14 },
            topicSeeds = { { motive = "INFORM", topic = "smuggler_routes" } },
        })
        T.equal(ok, true, "RegisterRole succeeds")
        T.equal(id, "smuggler", "normalized role id returned")
        T.equal(VPR.ResolveRole("fence"), "smuggler", "custom alias resolves to smuggler")
        T.equal(VPR.ResolveVoiceRegister("fence"), "rough", "custom role inherits rough register")
        T.equal(VPR.GetChoiceBias("fence", "PROTECT_SOURCE"), 0.22, "custom choiceBias resolves")
        local seeds = VPR.GetTopicSeeds("fence")
        T.equal(#seeds, 1, "custom topicSeeds resolves")
        T.equal(seeds[1].topic, "smuggler_routes", "custom topic matches")
    end)
end)

return T.finish("social_conversation.voice_profile_registry")
