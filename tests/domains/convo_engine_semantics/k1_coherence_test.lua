-- K1 Coherence & Precedence Foundations regression tests (non-mocked).
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("convo_engine_semantics.k1_coherence", function()
    T.test("normalizer_emits_negation_modality_and_hedge", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })
        local Normalizer = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticNormalizer"
        local n1 = Normalizer.Normalize("don't shoot them")
        T.truthy(n1.negatedSpan and n1.negatedSpan.active == true, "negatedSpan must be active")
        T.equal(n1.negatedSpan.cue, "don't", "negation cue should be don't")
        T.equal(n1.modality, "IMPERATIVE", "don't shoot should be imperative")

        local n2 = Normalizer.Normalize("maybe we should wait if it rains")
        T.equal(n2.modality, "CONDITIONAL", "if clause should be conditional")
        T.equal(n2.hedge, true, "maybe should trigger hedge")
    end)

    T.test("reranker_guards_and_context_priors", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })
        local Reranker = require "PsychopatzCore/ConvoEngine/NLU/DialogueStateReranker"
        T.truthy(Reranker.IsNegatedFirePhrase("don't shoot, i'm friendly"), "negated fire detected")
        T.truthy(Reranker.IsStockQueryBlockedFromGift("got anything good for sale?"), "stock query blocked from gift")
        T.truthy(Reranker.IsBuyingPolicyBlocked("can we take them or should we run?"), "combat take blocked from buying_policy")

        local bundle = {
            rawText = "what about meds?",
            candidates = {
                { patternID = "trade.stock", score = 0.72, confidence = 0.72, ir = { intent = "TRADE", topic = "stock_query" } },
                { patternID = "tac.retreat", score = 0.65, confidence = 0.65, ir = { intent = "RETREAT", subject = "TACTICS" } },
            },
        }
        Reranker.Rerank(bundle, { dialogueState = { inCombat = true } })
        T.equal(bundle.selected.patternID, "tac.retreat", "combat state should rerank tactical above trade")
    end)

    T.test("working_memory_typed_registers_and_clarify_streak", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })
        local WM = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory"
        local wm = WM.New()
        WM.RecordTurn(wm, {
            intent = "QUESTION",
            peerID = "npc_1",
            peerName = "Sarah",
            item = "bandages",
            place = "West Point",
            threat = "bandits",
        })
        T.equal(wm.lastPerson, "Sarah", "lastPerson register populated")
        T.equal(wm.lastItem, "bandages", "lastItem register populated")
        T.equal(wm.lastPlace, "West Point", "lastPlace register populated")
        T.equal(wm.lastThreat, "bandits", "lastThreat register populated")
        T.equal(wm.turnCount, 1, "turnCount increments")

        T.equal(WM.IncrementClarifyStreak(wm), 1, "streak 1")
        T.equal(WM.IncrementClarifyStreak(wm), 2, "streak 2")
        T.equal(WM.IncrementClarifyStreak(wm), 3, "streak 3")
        T.equal(WM.IncrementClarifyStreak(wm), 3, "streak capped at 3")
        T.equal(WM.ResetClarifyStreak(wm), 0, "streak resets to 0")
    end)

    T.test("social_default_router_registry_extensible", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })
        local Router = require "PsychopatzCore/ConvoEngine/SocialDefaultRouter"
        local ok = Router.RegisterRoute("MISSION:STATUS", {
            poolID = "core.social.planning",
            branch = "MISSION_STATUS",
            owner = "DynamicObjectives",
        })
        T.truthy(ok, "RegisterRoute succeeds")
        local hit = Router.Lookup({ intent = "MISSION", subject = "STATUS" })
        T.truthy(hit and hit.branch == "MISSION_STATUS", "custom route resolves")
        T.truthy(Router.UnregisterRoute("MISSION:STATUS"), "UnregisterRoute succeeds")
        T.equal(Router.Lookup({ intent = "MISSION", subject = "STATUS" }), nil, "removed route no longer resolves")
    end)

    T.test("hostile_role_splits_to_threat_and_split_social_lead", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })
        local Annotator = require "PsychopatzCore/ConvoEngine/NLU/Social/HumanLexiconAnnotator"
        local res = Annotator.Annotate("any bandits on the highway?", { candidates = {}, diagnostics = { noMatch = true } }, {})
        T.truthy(res.selected and res.selected.ir, "bandits should be promoted")
        T.equal(res.selected.ir.subject, "THREAT", "hostile role splits to THREAT")

        local Parser = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticParser"
        local split = Parser.ParseCandidates("sorry I snapped at you earlier, follow me", {})
        T.truthy(split.selected and split.selected.ir and split.selected.ir.socialLead, "compound apology preserves socialLead")
        T.equal(split.selected.ir.socialLead.act, "APOLOGIZE", "socialLead act is APOLOGIZE")
    end)
end)

T.finish()
