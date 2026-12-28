-- Unit tests for PragmaticCoherency: multi-clause splitting, coreference,
-- target-flip, world/role reality grounding, strategy anti-repeat, and repair momentum.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("social_conversation.pragmatic_coherency", function()
    T.test("splits_compound_clauses_cleanly", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local Coherency = require("PsychopatzCore/ConvoEngine/NLU/Social/PragmaticCoherency")
        local c = Coherency.SplitClauses("fuck this rain, follow me inside; stay sharp")
        T.equal(#c, 3)
        T.equal(c[1], "fuck this rain")
        T.equal(c[2], "follow me inside")
        T.equal(c[3], "stay sharp")
    end)

    T.test("coreference_and_target_flip", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local Coherency = require("PsychopatzCore/ConvoEngine/NLU/Social/PragmaticCoherency")
        local Roles = require("PsychopatzCore/ConvoEngine/NLU/Social/PragmaticRoles")

        local r1 = Roles.Analyze("he's an idiot")
        local res1 = Coherency.ResolveCoreference(r1, { lastActorName = "Marcus" })
        T.truthy(res1 ~= nil)
        T.equal(res1.resolvedName, "Marcus")
        T.equal(r1.resolvedTargetName, "Marcus")

        local r2 = Roles.Analyze("not him, you're the idiot")
        local res2 = Coherency.ResolveCoreference(r2, { lastActorName = "Marcus" })
        T.truthy(res2 ~= nil)
        T.equal(res2.flipped, true)
        T.equal(r2.target, "LISTENER")
    end)

    T.test("world_and_role_reality_grounding", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local Coherency = require("PsychopatzCore/ConvoEngine/NLU/Social/PragmaticCoherency")

        local irRain = { speechAct = "COMPLAIN", slots = { complaintTarget = { value = "rain" } } }
        T.equal(Coherency.GroundContext(irRain, { raining = false }), "no_rain")
        T.equal(irRain.socialContext.realityMismatch, "no_rain")

        local irTrade = { speechAct = "INSULT", slots = { insultKind = { value = "trade" } } }
        T.equal(Coherency.GroundContext(irTrade, { role = "guard" }), "not_trader")
        T.equal(irTrade.socialContext.realityMismatch, "not_trader")
        T.equal(Coherency.GroundContext({ speechAct = "INSULT", slots = { insultKind = { value = "trade" } } }, { role = "trader" }), nil)
    end)

    T.test("escalation_strategy_anti_repeat_and_repair_momentum", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local Coherency = require("PsychopatzCore/ConvoEngine/NLU/Social/PragmaticCoherency")

        local sess = { hostilityCount = 0 }
        T.equal(Coherency.NextStrategy(sess, "INSULT", 0), "mirror_or_pushback")
        -- Repeating at h=0 steps up instead of repeating mirror_or_pushback
        T.equal(Coherency.NextStrategy(sess, "INSULT", 0), "boundary_warning")
        T.equal(Coherency.NextStrategy(sess, "INSULT", 2), "cutoff")
        T.equal(Coherency.NextStrategy(sess, "HATE_SPEECH", 0), "cutoff")

        local irApo = { speechAct = "APOLOGIZE" }
        sess.hostilityCount = 2
        T.equal(Coherency.EvaluateRepairMomentum(irApo, sess), true)
        T.equal(irApo.socialContext.repairGuarded, true)
    end)
end)

T.finish("pragmatic_coherency")
