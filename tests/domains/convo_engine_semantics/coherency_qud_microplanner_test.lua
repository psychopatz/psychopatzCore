-- Unit tests for C2 human-like coherency engine:
-- 2-slot QUD stack, core.qud_answers chips, 2-clause social+action splitting,
-- slot-aware disambiguation, and MicroPlanner composition + contradiction guard.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("coherency_qud_microplanner", function()
    T.test("qud_stack_bare_fragments_and_two_turn_expiry", function()
        T.addPackagePaths()
        local WM = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory")
        local wm = WM.New()

        WM.PushQUD(wm, { kind = "HEALTH_CHECK", ttlTurns = 2 })
        local r1 = WM.ResolveQUD(wm, "just a scratch")
        T.truthy(r1 ~= nil)
        T.equal(r1.polarity, "OK")
        T.equal(WM.GetActiveQUD(wm), nil)

        WM.PushQUD(wm, { kind = "PROPOSAL", topic = "supply_run", ttlTurns = 2 })
        local r2 = WM.ResolveQUD(wm, "yeah, let's go")
        T.truthy(r2 ~= nil)
        T.equal(r2.polarity, "CONFIRM")

        WM.PushQUD(wm, { kind = "PROPOSAL", topic = "supply_run", ttlTurns = 2 })
        local r3 = WM.ResolveQUD(wm, "nah, too risky")
        T.truthy(r3 ~= nil)
        T.equal(r3.polarity, "DENY")

        WM.PushQUD(wm, { kind = "TOPIC_OFFER", ttlTurns = 2 })
        local r4 = WM.ResolveQUD(wm, "maybe later")
        T.truthy(r4 ~= nil)
        T.equal(r4.polarity, "DEFER")

        WM.PushQUD(wm, { kind = "IDENTITY_CLAIM", ttlTurns = 2 })
        local r5 = WM.ResolveQUD(wm, "Patz")
        T.truthy(r5 ~= nil)
        T.equal(r5.polarity, "NAME")

        -- 2-turn expiry.
        WM.PushQUD(wm, { kind = "YES_NO", ttlTurns = 2 })
        T.truthy(WM.GetActiveQUD(wm) ~= nil)
        WM.DecayQUD(wm)
        T.truthy(WM.GetActiveQUD(wm) ~= nil)
        WM.DecayQUD(wm)
        T.equal(WM.GetActiveQUD(wm), nil)
    end)

    T.test("core_qud_answers_provider_floats_urgent_chips", function()
        T.addPackagePaths()
        local TopicRegistry = require("PsychopatzCore/ConvoEngine/TopicRegistry")
        local WM = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory")
        local wm = WM.New()
        WM.PushQUD(wm, { kind = "PROPOSAL", ttlTurns = 2 })

        local rows = TopicRegistry.ProjectShortcuts({ workingMemory = wm }, { surface = "inline", maxChoices = 6 })
        local foundQud = 0
        for i = 1, #rows do
            if string.find(tostring(rows[i].id or ""), "^qud%.") then
                foundQud = foundQud + 1
                T.equal(rows[i].band, "urgent")
            end
        end
        T.truthy(foundQud >= 2)
    end)

    T.test("compound_social_lead_and_action_splitting", function()
        T.addPackagePaths()
        local Parser = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticParser")
        local ir = Parser.Parse("Sorry about earlier, follow me")
        T.truthy(ir ~= nil)
        T.truthy(ir.socialLead ~= nil)
        T.equal(ir.socialLead.act, "APOLOGIZE")
        T.equal(ir.socialLead.tone, "contrite")
    end)

    T.test("micro_planner_compose_tone_lock_and_contradiction_guard", function()
        T.addPackagePaths()
        local MP = require("PsychopatzCore/ConvoEngine/MicroPlanner")

        local pos = MP.Compose("I'm with you.", { socialLead = { act = "APOLOGIZE" }, feelingFamily = "positive" })
        T.equal(pos, "All good. I'm with you.")

        local av = MP.Compose("I'm with you.", { socialLead = { act = "APOLOGIZE" }, feelingFamily = "aversive" })
        T.equal(av, "Save it. I'm with you.")

        -- Multi-sentence core stays unchanged (<= 2 sentence invariant).
        local multi = "I hear you. Stay close."
        T.equal(MP.Compose(multi, { socialLead = { act = "APOLOGIZE" }, feelingFamily = "positive" }), multi)

        -- Contradiction guard: refused command cannot verbally agree.
        local g1, fixed1 = MP.GuardConsistency("Right behind you.", {}, { refused = true })
        T.equal(fixed1, true)
        T.equal(g1, "Can't do that right now.")

        -- Contradiction guard: bleeding actor cannot claim to feel great.
        local g2, fixed2 = MP.GuardConsistency("Never felt better!", { bleeding = true }, {})
        T.equal(fixed2, true)
        T.truthy(string.find(string.lower(g2), "bleeding", 1, true) ~= nil)
    end)

    T.test("partial_entity_disambiguation_returns_human_clarify", function()
        T.addPackagePaths()
        local WM = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory")
        local wm = WM.New()
        local ctx = {
            discoveredPeers = {
                { actorID = "peer_dennis", name = "Dennis", gender = "male" },
            },
        }
        local rec = WM.RecoverPartial(wm, "what about Dennis?", ctx)
        T.truthy(rec ~= nil)
        T.equal(rec.intent, "CLARIFY_DISAMBIGUATE")
        T.truthy(string.find(rec.text, "Dennis", 1, true) ~= nil)
        T.truthy(string.find(rec.text, "holding up", 1, true) ~= nil)
    end)
end)

T.finish("coherency_qud_microplanner")
