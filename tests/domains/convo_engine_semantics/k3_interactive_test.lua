-- K3 Interactive Coherence & Live World-Truth Fact Providers tests (non-mocked).
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("convo_engine_semantics.k3_interactive", function()
    T.test("convo_forms_slot_fill_with_digression_recovery", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local WM = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory"
        local Forms = require "PsychopatzCore/ConvoEngine/NLU/ConvoForms"
        local wm = WM.New()
        local form, prompt = Forms.StartForm(wm, {
            intent = "REQUEST", action = "SCAVENGE", requiredSlots = { "resource" },
        })
        T.truthy(form and prompt, "StartForm returns form and prompt")
        local dig = Forms.AdvanceForm(wm, "Wait, are you hurt?", true)
        T.equal(dig.status, "digression", "digression keeps form alive")
        T.truthy(Forms.GetActiveForm(wm) ~= nil, "form remains active after digression")
        local done = Forms.AdvanceForm(wm, "meds", false)
        T.equal(done.status, "complete", "slot reply completes form")
        T.equal(done.action, "SCAVENGE", "completed action preserved")
        T.equal(done.slots.resource, "medical", "meds canonicalizes to medical")
        T.equal(Forms.GetActiveForm(wm), nil, "form clears on completion")
    end)

    T.test("reranker_flags_close_ambiguity_margin", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local Reranker = require "PsychopatzCore/ConvoEngine/NLU/DialogueStateReranker"
        local bundle = {
            rawText = "check that",
            candidates = {
                { patternID = "a", score = 0.70, confidence = 0.70, ir = { intent = "QUESTION" } },
                { patternID = "b", score = 0.64, confidence = 0.64, ir = { intent = "REQUEST" } },
            },
        }
        Reranker.Rerank(bundle, {})
        T.truthy(bundle.diagnostics and bundle.diagnostics.closeAmbiguity ~= nil, "margin < 0.12 flags closeAmbiguity")
    end)

    T.test("mixed_initiative_cooldown_and_combat_suppression", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local WM = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory"
        local MI = require "PsychopatzCore/ConvoEngine/MixedInitiative"
        local wm = WM.New()
        wm.turnCount = 1
        T.equal(MI.MaybeFollowUp(wm, { topic = "survival_lore" }, { inCombat = true }), nil, "suppressed in combat")
        local q = MI.MaybeFollowUp(wm, { topic = "survival_lore" }, { inCombat = false })
        T.truthy(type(q) == "string" and q ~= "", "emits proactive question")
        T.truthy(WM.GetActiveQUD(wm) ~= nil, "pushes QUD onto working memory")
        wm.turnCount = 2
        T.equal(MI.MaybeFollowUp(wm, { topic = "survival_lore" }, {}), nil, "respects 3-turn cooldown")
        wm.turnCount = 4
        T.truthy(MI.MaybeFollowUp(wm, { topic = "survival_lore" }, {}) ~= nil, "fires again after cooldown")
    end)

    T.test("fuzzy_entity_linker_matches_within_edit_distance_2", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local Linker = require "PsychopatzCore/ConvoEngine/NLU/FuzzyEntityLinker"
        local sources = { nearbyNPCNames = { "Dennis", "Sarah" }, knownFactions = { "Rangers" } }
        local m1 = Linker.ResolveToken("Deniss", sources, 2)
        T.truthy(m1 and m1.canonical == "Dennis" and m1.kind == "person", "Deniss -> Dennis")
        local m2 = Linker.ResolveToken("Muldrah", sources, 2)
        T.truthy(m2 and m2.canonical == "Muldraugh" and m2.kind == "place", "Muldrah -> Muldraugh")
        T.equal(Linker.ResolveToken("Xyzzyplugh", sources, 2), nil, "unrelated gibberish returns nil")
    end)

    T.test("core_fact_providers_and_epistemic_provenance", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local Facts = require "PsychopatzCore/ConvoEngine/Facts/ConvoFactsRegistry"
        local t1 = Facts.Query("core.perception_threat", { threatSnapshot = { count = 7, bearing = "north" } })
        T.equal(t1.recommendation, "retreat", "high count recommends retreat")
        T.equal(t1.provenance, "witnessed", "threat snapshot is witnessed")

        local e1 = Facts.Query("core.world_events_intel", { worldEvents = { { summary = "Bandits at Dixie Hwy", witnessed = true } } })
        T.equal(e1.provenance, "witnessed", "witnessed event provenance")
        local e2 = Facts.Query("core.world_events_intel", { gossip = { { summary = "Heard shots near Louisville" } } })
        T.equal(e2.provenance, "rumor", "gossip provenance is rumor")
        local e3 = Facts.Query("core.world_events_intel", {})
        T.equal(e3.provenance, "unknown", "empty intel provenance is unknown")
    end)
end)

T.finish()
