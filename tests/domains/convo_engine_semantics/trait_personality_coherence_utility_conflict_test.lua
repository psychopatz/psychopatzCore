-- Non-mocked tests for unified trait -> 0..100 personality pipeline,
-- PsychopatzFeeling.ProjectCoherentState, DialogueFlow.ResolveUtilityOutcome,
-- listener pragmatic appraisal, closed 5-act conflict-repair loop,
-- anti-apology-spam, 1st-person offense labels, and aversive fallback re-voicing.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

local function makeActor(id, name, role, axes, traits)
    local rel = { approval = 0, respect = 0, familiarity = 25, hostilityCount = 0, targetKey = "player:patz" }
    return {
        id = id,
        actorID = id,
        name = name,
        role = role,
        personality = axes,
        traits = traits or {},
        social = { relationships = { ["player:patz"] = rel }, memoryBank = {} },
    }, rel
end

T.suite("convo_engine_semantics.trait_personality_coherence_utility_conflict", function()
    T.test("trait_to_personality_scaling_aliases_speech_style_cache_and_retention", function()
        T.addPackagePaths()
        local Traits = require("PsychopatzCore/Actors/PsychopatzActorTraits")
        local Personality = require("PsychopatzCore/Actors/PsychopatzActorPersonality")
        local Retention = require("PsychopatzCore/Actors/PsychopatzSocialRetention")
        Personality.ClearCache()

        Traits.Register({
            id = "e5_test_greedy_cautious",
            label = "Test Greedy Cautious",
            owner = "e5_test",
            speechStyle = { warmth = -0.30, verbosity = -0.20, hostility = 0.25 },
            effects = {
                personality = { greed = 0.30, caution = 0.25, forgiveness = -0.20 },
                disclosure = { familiarityBonus = -15, gossipOpenness = -10 },
            },
        }, { override = true })

        local peek1 = Traits.PeekDefinition("e5_test_greedy_cautious")
        local peek2 = Traits.PeekDefinition("e5_test_greedy_cautious")
        T.truthy(peek1 ~= nil and peek1 == peek2, "PeekDefinition returns cached zero-copy definition")
        T.equal(peek1.effects.personality.materialism, 30, "fractional greed auto-scales x100 and aliases to materialism")
        T.equal(peek1.effects.personality.bravery, -25, "fractional caution auto-scales x100 and aliases to -bravery")
        T.equal(peek1.effects.personality.forgiveness, -20, "fractional forgiveness auto-scales x100")
        T.truthy(type(peek1.effects.speechStyle) == "table", "top-level speechStyle hoisted into effects.speechStyle")

        -- Explicit 0..1 legacy profile scales cleanly to 0..100 + trait deltas apply
        local actor = {
            id = "e5_actor_scale",
            personality = { greed = 0.50, bravery = 0.60, forgiveness = 0.50 },
            traits = {},
        }
        local baseProf = Personality.Resolve(actor)
        T.equal(baseProf.axes.materialism, 50, "0..1 greed scales to 50 materialism")
        T.equal(baseProf.axes.bravery, 60, "0..1 bravery scales to 60")

        -- Live trait mutation invalidates Personality.Resolve cache via traitFingerprint
        actor.traits = { "e5_test_greedy_cautious" }
        local traitProf = Personality.Resolve(actor)
        T.equal(traitProf.axes.materialism, 80, "live trait edit adds +30 materialism without stale cache")
        T.equal(traitProf.axes.bravery, 35, "live trait edit subtracts -25 bravery via caution alias")
        T.equal(traitProf.axes.forgiveness, 30, "live trait edit subtracts -20 forgiveness")
        T.equal(traitProf.warmth, "cold", "effects.speechStyle folds into DeriveVoice warmth")

        -- Also verify cached derived actor invalidates cleanly on live trait edit
        local derivedActor = { id = "e5_derived_cache", role = "guard", traits = {} }
        local d1 = Personality.Resolve(derivedActor)
        derivedActor.traits = { "e5_test_greedy_cautious" }
        local d2 = Personality.Resolve(derivedActor)
        T.truthy(d1 ~= d2 and d1.traitFingerprint ~= d2.traitFingerprint, "cached Resolve invalidates on live trait edit via traitFingerprint")
        T.truthy(d2.axes.materialism >= d1.axes.materialism, "trait delta applied to derived actor after cache invalidation")

        -- Deterministic ScoreTendency
        local s1, p1 = Personality.ScoreTendency(traitProf.axes, "materialism", { seed = "s1", threshold = 50 })
        local s2, p2 = Personality.ScoreTendency(traitProf.axes, "materialism", { seed = "s1", threshold = 50 })
        T.equal(s1, s2, "ScoreTendency score is deterministic")
        T.equal(p1, p2, "ScoreTendency probability is deterministic")
        T.truthy(s1 > 70 and p1 > 0.6, "high materialism yields strong tendency")

        -- Scale-safe Retention modulation on both 0..100 and 0..1 profiles (materialism + greed alias)
        local evTrade = { approvalDelta = 10, respectDelta = 5, decayPerDay = 1.0, applyPersonality = true, tags = { trade = true } }
        local r100 = Retention.ApplyPersonalityModulation({ materialism = 90, sociability = 50, forgiveness = 20 }, evTrade)
        local r01 = Retention.ApplyPersonalityModulation({ greed = 0.90, sociability = 0.50, forgiveness = 0.20 }, evTrade)
        T.near(r100.approvalDelta, r01.approvalDelta, 0.001, "Retention treats 0..100 materialism and 0..1 greed identically")
        T.truthy(r100.approvalDelta < 10, "high materialism dampens trade approval bonus")
        local evNeg = { approvalDelta = -10, decayPerDay = 1.0, applyPersonality = true }
        local n100 = Retention.ApplyPersonalityModulation({ forgiveness = 20 }, evNeg)
        local n01 = Retention.ApplyPersonalityModulation({ forgiveness = 0.20 }, evNeg)
        T.near(n100.approvalDelta, n01.approvalDelta, 0.001, "Retention treats 0..100 and 0..1 forgiveness identically")
        T.truthy(n100.approvalDelta < -10, "low forgiveness amplifies negative event approval penalty")
    end)

    T.test("coherent_state_projector_eliminates_stance_mood_contradictions", function()
        T.addPackagePaths()
        local Feeling = require("PsychopatzCore/Actors/PsychopatzFeeling")
        local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")
        local BeatComposer = require("PsychopatzCore/ConvoEngine/BeatComposer")
        Feeling.Reset()

        -- 1) Fresh approval=0 calm NPC MUST open calm (never annoyed)
        local fresh = Feeling.ProjectCoherentState(
            { v = 4, a = 15, d = 0 }, nil, { approval = 0, respect = 0, familiarity = 10 }, nil,
            { id = "fresh_npc", role = "guard" }, { feeling = "calm", feelingIntensity = "mild", approval = 0 }
        )
        T.equal(fresh.legacyMood, "calm", "fresh approval=0 calm NPC opens calm")
        T.truthy(fresh.legacyMood ~= "annoyed" and fresh.legacyMood ~= "fed_up", "never opens annoyed/fed_up")
        T.equal(fresh.canSmallTalk, true, "calm fresh NPC allows small talk")

        -- 2) suspicious(moderate) NEVER produces fed_up
        local susp = Feeling.ProjectCoherentState(
            { v = -18, a = 35, d = 5 }, nil, { approval = -10 }, nil,
            { id = "susp_npc" }, { feeling = "suspicious", feelingIntensity = "moderate" }
        )
        T.equal(susp.legacyMood, "annoyed", "suspicious(moderate) maps to annoyed, never fed_up")
        T.truthy(susp.legacyMood ~= "fed_up", "suspicious never pairs with fed_up")

        -- 3) HOSTILE / PAD.v <= -20 / unresolvedOffense ALWAYS forces stance == negative
        local host = Feeling.ProjectCoherentState(
            { v = -35, a = 55, d = 20 }, { unresolvedOffense = "threat", offenseSeverity = "severe" },
            { approval = 20 }, nil, { id = "host_npc", hostile = true },
            { feeling = "angry", feelingIntensity = "strong", route = "hostile_inline" }
        )
        T.equal(host.stance, "negative", "hostile/grievance/PAD.v<=-20 always yields negative stance")
        T.equal(host.legacyMood, "fed_up", "angry(strong) yields fed_up")
        T.equal(host.canSmallTalk, false, "unresolved grievance blocks small talk")

        -- 4) Dialogue.ResolveStance & BeatComposer.ResolveStance delegate coherently
        local ctxHost = { approval = 30, pad = { v = -40, a = 50, d = 10 }, gist = { unresolvedOffense = "threat" }, route = "hostile_inline" }
        T.equal(Dialogue.ResolveStance(ctxHost), "negative", "Dialogue.ResolveStance delegates to coherent projector")
        T.equal(BeatComposer.ResolveStance(ctxHost), "negative", "BeatComposer.ResolveStance delegates to coherent projector")
    end)

    T.test("utility_selector_forgiveness_curve_threat_response_and_listener_appraisal", function()
        T.addPackagePaths()
        local Flow = require("PsychopatzCore/ConvoEngine/DialogueFlow")
        local Apology = require("PsychopatzCore/Actors/PsychopatzSocialApology")
        local Reranker = require("PsychopatzCore/ConvoEngine/NLU/DialogueStateReranker")
        local SessionMemory = require("PsychopatzCore/ConvoEngine/ConvoSessionMemory")
        local SocialUtility = require("PsychopatzCore/ConvoEngine/TurnPipeline_Social_Utility")
        SessionMemory.ResetAll()

        -- 1) DialogueFlow.ResolveUtilityOutcome is deterministic
        local outcomes = {
            { id = "forgive", base = 20, axes = { forgiveness = 0.7 } },
            { id = "refuse", base = 20, axes = { forgiveness = -0.6 } },
        }
        local pickA = Flow.ResolveUtilityOutcome(outcomes, { axes = { forgiveness = 85 } }, "seed_u1")
        local pickB = Flow.ResolveUtilityOutcome(outcomes, { axes = { forgiveness = 85 } }, "seed_u1")
        T.equal(pickA.id, pickB.id, "ResolveUtilityOutcome is deterministic for same seed")
        T.equal(pickA.id, "forgive", "high forgiveness selects forgive")

        -- 2) High Forgiveness (>= 68) forgives verbal threat on specific apology without demanding a gift
        local forgGuard, fgRel = makeActor("e5_fg", "Angelita", "guard", { forgiveness = 78, compassion = 80, aggression = 25, bravery = 60 })
        fgRel.approval, fgRel.hostilityCount = -10, 1
        SessionMemory.UpdateGist("e5_fg", "player:patz", { offense = "threat", severity = "severe", worldAgeHours = 48 })
        local fgEval = Apology.Evaluate(forgGuard, fgRel, "threat", {
            targetKey = "player:patz", rawText = "I'm sorry for threatening you - I crossed the line.",
            pad = { v = -40, a = 35, d = 10 }, gist = SessionMemory.GetGist("e5_fg", "player:patz"), fedUp = true,
        })
        T.equal(fgEval.outcome, "matched_specific", "High Forgiveness (>=68) forgives verbal threat on specific apology")
        T.equal(fgEval.needsGift, false, "High Forgiveness does not demand a gift for verbal threat")

        -- 3) Low Forgiveness (<= 35) demands gift/deed for verbal threat
        local grudBandit, gbRel = makeActor("e5_gb", "Vance", "bandit", { forgiveness = 20, compassion = 15, aggression = 82, bravery = 75 })
        gbRel.approval, gbRel.hostilityCount = -15, 2
        SessionMemory.UpdateGist("e5_gb", "player:patz", { offense = "threat", severity = "severe", worldAgeHours = 48 })
        local gbEval = Apology.Evaluate(grudBandit, gbRel, "threat", {
            targetKey = "player:patz", rawText = "I'm sorry for threatening you - I crossed the line.",
            pad = { v = -55, a = 55, d = 25 }, gist = SessionMemory.GetGist("e5_gb", "player:patz"), fedUp = true,
        })
        T.equal(gbEval.outcome, "needs_gift_or_deed", "Low Forgiveness (<=35) demands peace offering/deed")
        T.equal(gbEval.needsGift, true, "Low Forgiveness sets needsGift=true")

        -- 4) kin_harm remains permanently unforgivable even at Forgiveness 100
        local kinNpc, kinRel = makeActor("e5_kin", "Elena", "guard", { forgiveness = 100, compassion = 100 })
        kinNpc.social.memoryBank = { { type = "killed_family", aboutKey = "player:patz", salience = 200 } }
        local kinEval = Apology.Evaluate(kinNpc, kinRel, "kin_harm", { targetKey = "player:patz" })
        T.equal(kinEval.outcome, "unforgivable", "kin_harm remains permanently unforgivable")

        -- 5) THREATEN utility outcome diverges across timid vs aggressive
        local timidThreat = SocialUtility.ResolveThreatResponse(
            { id = "timid", role = "civilian" }, { bravery = 12, aggression = 15, dominance = 15 },
            { v = -35, a = 40, d = -35 }, { approval = -5 }, nil, { rawText = "drop it" }
        )
        local armedThreat = SocialUtility.ResolveThreatResponse(
            { id = "bandit", role = "bandit" }, { bravery = 88, aggression = 88, dominance = 85 },
            { v = -45, a = 60, d = 40 }, { approval = -20 }, nil, { rawText = "drop it" }
        )
        T.equal(timidThreat, "comply", "low bravery timid actor complies under threat")
        T.truthy(armedThreat == "weapon_warning" or armedThreat == "defy", "aggressive brave bandit defies or gives weapon_warning")

        -- 6) Listener-side pragmatic appraisal on borderline teasing ("you're crazy")
        local bundleWarm = {
            rawText = "you're crazy",
            candidates = { { ir = { rawText = "you're crazy", intent = "INSULT", speechAct = "INSULT", confidence = 0.72 }, score = 0.72 } },
        }
        local warmReranked = Reranker.Rerank(bundleWarm, {
            dialogueState = {
                approval = 45, feeling = "happy", feelingFamily = "positive",
                pad = { v = 30, a = 15, d = 5 }, actor = { id = "w1", personality = { compassion = 75, forgiveness = 75 } },
            },
        })
        T.equal(warmReranked.selected.ir.intent, "JOKE", "warm friend interprets 'you're crazy' as JOKE")

        local bundleTense = {
            rawText = "you're crazy",
            candidates = { { ir = { rawText = "you're crazy", intent = "JOKE", speechAct = "JOKE", confidence = 0.72 }, score = 0.72 } },
        }
        local tenseReranked = Reranker.Rerank(bundleTense, {
            dialogueState = {
                approval = -25, feeling = "suspicious", feelingFamily = "aversive", stance = "negative",
                pad = { v = -30, a = 45, d = 15 }, actor = { id = "t1", role = "guard", personality = { aggression = 75, forgiveness = 25 } },
            },
        })
        T.equal(tenseReranked.selected.ir.intent, "HOSTILE_REMARK", "tense suspicious guard interprets 'you're crazy' as HOSTILE_REMARK")
    end)

    T.test("closed_5_act_conflict_loop_1st_person_labels_anti_spam_and_revoice", function()
        T.addPackagePaths()
        local Apology = require("PsychopatzCore/Actors/PsychopatzSocialApology")
        local Feeling = require("PsychopatzCore/Actors/PsychopatzFeeling")
        local SessionMemory = require("PsychopatzCore/ConvoEngine/ConvoSessionMemory")
        local TurnPipeline = require("PsychopatzCore/ConvoEngine/TurnPipeline")
        local MicroPlanner = require("PsychopatzCore/ConvoEngine/MicroPlanner")
        local SocialRouter = require("PsychopatzCore/ConvoEngine/SocialDefaultRouter")
        require("PsychopatzCore/Dialogue/Social/social_conflict_repair")
        require("PsychopatzCore/Dialogue/Social/social_acts")
        require("PsychopatzCore/Definitions/SurfaceLexicons/LoadBuiltins")
        Feeling.Reset()
        SessionMemory.ResetAll()

        -- 1) Zero 3rd-person pronouns or meta-prefixes in SocialApology offense labels
        for offID, def in pairs(Apology._offenses or {}) do
            local low = string.lower(tostring(def.label or ""))
            T.falsy(string.find(low, "%f[%a]them%f[%A]") ~= nil, offID .. " label has no 'them': " .. low)
            T.falsy(string.find(low, "%f[%a]him%f[%A]") ~= nil, offID .. " label has no 'him': " .. low)
            T.falsy(string.find(low, "%f[%a]her%f[%A]") ~= nil, offID .. " label has no 'her': " .. low)
            T.falsy(string.find(low, "^apologize for ") ~= nil, offID .. " label is 1st-person speech: " .. low)
        end

        -- 2) Threat -> WHY_MAD / HOW_TO_FIX / PEACE_OFFERING (in-person vs radio) / DEESCALATE
        local actor, rel = makeActor("e5_loop", "Marcus", "guard", { forgiveness = 30, compassion = 35, aggression = 65, bravery = 65 })
        TurnPipeline.ApplyInteractiveSocialTurn({
            actor = actor, actorID = actor.id, targetKey = "player:patz", relationship = rel,
            socialState = actor.social, actID = "THREATEN", rawText = "I'm gonna shoot you",
            worldAgeHours = 48.0, turnCount = 1,
        })
        local padBefore = Feeling.GetPAD(actor, "player:patz", { relationship = rel }, 48.0)
        local gistBefore = SessionMemory.GetGist(actor.id, "player:patz")
        T.equal(gistBefore.unresolvedOffense, "threat", "threat recorded in gist")

        local whyRes = SocialRouter.Resolve({ intent = "QUESTION", topic = "why_mad", subject = "GRIEVANCE_REASON" }, {
            actor = actor, actorID = actor.id, targetKey = "player:patz", relationship = rel, gist = gistBefore,
        })
        T.truthy(whyRes and string.find(string.lower(whyRes.text), "threat", 1, true) ~= nil, "WHY_MAD cites threat offense from gist")

        local fixRes = SocialRouter.Resolve({ intent = "QUESTION", topic = "how_to_fix", subject = "GRIEVANCE_REMEDY" }, {
            actor = actor, actorID = actor.id, targetKey = "player:patz", relationship = rel, gist = gistBefore,
        })
        T.equal(fixRes.branch, "GRIEVANCE_HOW_TO_FIX", "HOW_TO_FIX routes cleanly")
        T.truthy(type(fixRes.text) == "string" and #fixRes.text > 10, "HOW_TO_FIX returns grounded remedy guidance")

        local peaceIP = SocialRouter.Resolve({ intent = "OFFER", topic = "peace_offering", subject = "PEACE_OFFERING" }, {
            actor = actor, actorID = actor.id, targetKey = "player:patz", channel = "in_person", gist = gistBefore,
        })
        local peaceRadio = SocialRouter.Resolve({ intent = "OFFER", topic = "peace_offering", subject = "PEACE_OFFERING" }, {
            actor = actor, actorID = actor.id, targetKey = "player:patz", channel = "radio", gist = gistBefore,
        })
        T.equal(peaceIP.branch, "GIFT_SELECTION_REQUIRED", "in-person PEACE_OFFERING routes to GIFT_SELECTION_REQUIRED")
        T.equal(peaceRadio.branch, "PEACE_OFFERING_RADIO", "radio PEACE_OFFERING deflects cleanly")

        -- 3) DEESCALATE drops PAD.a, reduces tension, stamps gaveSpace=true, closes conversation
        local deesc = TurnPipeline.ApplyInteractiveSocialTurn({
            actor = actor, actorID = actor.id, targetKey = "player:patz", relationship = rel,
            socialState = actor.social, actID = "DEESCALATE", rawText = "Alright, I'll back off and give you space.",
            worldAgeHours = 48.01, turnCount = 2,
        })
        T.equal(deesc.closeConversation, true, "DEESCALATE closes conversation")
        T.equal(deesc.gist.gaveSpace, true, "DEESCALATE stamps gaveSpace=true in ConversationGist")
        T.truthy(deesc.pad.a < padBefore.a, "DEESCALATE lowers PAD arousal")
        T.truthy(deesc.gist.tension < gistBefore.tension, "DEESCALATE reduces gist tension")

        -- 4) Anti-apology-spam: repeating bare 'sorry' back-to-back triggers apology_spam with 0 approval gain
        local ap1 = TurnPipeline.ApplyInteractiveSocialTurn({
            actor = actor, actorID = actor.id, targetKey = "player:patz", relationship = rel,
            socialState = actor.social, actID = "APOLOGIZE", rawText = "sorry",
            worldAgeHours = 48.02, turnCount = 3,
        })
        local appAfter1 = rel.approval
        local ap2 = TurnPipeline.ApplyInteractiveSocialTurn({
            actor = actor, actorID = actor.id, targetKey = "player:patz", relationship = rel,
            socialState = actor.social, actID = "APOLOGIZE", rawText = "sorry",
            worldAgeHours = 48.03, turnCount = 4,
        })
        T.equal(ap1.apologyEvaluation.outcome, "generic_mismatch", "first bare sorry on severe threat -> generic_mismatch")
        T.equal(ap2.apologyEvaluation.outcome, "apology_spam", "back-to-back bare sorry triggers apology_spam")
        T.equal(rel.approval, appAfter1, "apology_spam grants zero approval farming")

        -- 5) Aversive/vulnerable fallback re-voicing replaces flat "Understood."
        local rvAv, didAv = MicroPlanner.RevoiceNeutralFallback("Understood.", { feelingFamily = "aversive", padV = -45 }, "s1")
        T.equal(didAv, true, "aversive neutral fallback is intercepted")
        T.truthy(rvAv ~= "Understood." and #rvAv > 3, "aversive fallback is re-voiced via SurfaceLexicon")
        local rvCalm, didCalm = MicroPlanner.RevoiceNeutralFallback("Understood.", { feelingFamily = "baseline", padV = 5 }, "s2")
        T.equal(didCalm, false, "calm baseline neutral reply is not unnecessarily overwritten")
        T.equal(rvCalm, "Understood.", "calm reply stays intact")
    end)
end)

T.finish()
