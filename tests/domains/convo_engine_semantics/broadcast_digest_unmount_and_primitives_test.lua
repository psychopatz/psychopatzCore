-- Non-mocked unit tests for Core BroadcastDigest, ScoreBroadcast, Ledger.Peek,
-- PackRegistry.Peek*, PC_RingCache:Delete slot guard, StoreManager unmount reset,
-- TurnPipeline spoken-action bridge registry, DialogueStories PAD/Gist sync,
-- ConvoHooks (social.hook.*), MixedInitiative, SocialPromises, and AmbientCircleRunner.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("convo_engine_semantics.broadcast_digest_unmount_and_primitives", function()
    T.test("pc_ring_cache_delete_slot_guard_and_peek_helpers", function()
        T.addPackagePaths()
        local RingCache = require("PsychopatzCore/Collections/PC_RingCache")
        local m = RingCache.NewMap(3)
        m:Put("a", 1)
        m:Put("b", 2)
        m:Put("c", 3)
        T.equal(m:Delete("b"), true, "Delete removes live key")
        T.equal(m:Count(), 2)
        m:Put("b", 20)
        T.equal(m:Get("b"), 20)
        -- Wrap past original slot of 'b': slot guard must NOT evict live re-inserted 'b'!
        m:Put("d", 4)
        T.equal(m:Get("b"), 20, "re-inserted key survives stale slot wraparound")
        T.equal(m:Get("d"), 4)

        local WKG = require("PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge")
        WKG.Reset()
        local f = WKG.Publish({
            factID = "fact:test:peek:1",
            kind = "media.broadcast",
            producer = "test",
            provenance = "radio",
            occurredAt = 10,
            observedAt = 10,
            expiresAt = 40,
            isBroadcast = true,
            payload = { channel = "Triple-N", theme = "news_outbreak", claim = "Louisville" },
        }, { now = 10 })
        T.truthy(f ~= nil, "fact published")
        T.equal(WKG.lastBroadcastFactID, "fact:test:peek:1", "O(1) lastBroadcastFactID updated")
        local peeked = WKG.Peek("fact:test:peek:1")
        T.equal(peeked, WKG.LedgerState.facts["fact:test:peek:1"], "Ledger.Peek returns direct zero-copy internal reference")
        T.equal(WKG.Peek("fact:test:peek:1"), peeked, "repeated Ledger.Peek allocates zero copies")
        local outBuf = {}
        local recent = WKG.Ledger.PeekRecent(WKG.LedgerState, 5, { kind = "media.broadcast", now = 12 }, outBuf)
        T.equal(recent, outBuf, "Ledger.PeekRecent reuses caller outBuffer")
        T.equal(#recent, 1)
        T.equal(recent[1], peeked)

        local PackReg = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticPackRegistry")
        PackReg.RegisterActionProvider({ id = "test.peek.prov", owner = "Test", collect = function() return {} end })
        local pv = PackReg.PeekActionProvider("test.peek.prov")
        T.truthy(type(pv) == "table" and pv.id == "test.peek.prov", "PackRegistry.PeekActionProvider works zero-copy")
        T.equal(PackReg.PeekActionProvider("test.peek.prov"), pv, "PackRegistry.PeekActionProvider returns identical reference")
        PackReg.UnregisterActionProvider("test.peek.prov")
    end)

    T.test("broadcast_digest_pipeline_hidden_arcs_and_score_broadcast", function()
        T.addPackagePaths()
        local Scorer = require("PsychopatzCore/ConvoEngine/NLU/AffectiveFallbackScorer")
        local WKG = require("PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge")
        local Digest = require("PsychopatzCore/WorldKnowledge/PsychopatzBroadcastDigest")
        WKG.Reset()
        Digest.Reset()

        -- Player chat still guards OOD cleanly while ScoreBroadcast scores impersonal crisis headlines.
        local oodChat = Scorer.Score("Reports indicate the military perimeter near Louisville has collapsed.")
        T.truthy(oodChat == nil or oodChat.oodGuarded == true, "player chat keeps strict impersonal/OOD guard")
        local bScore = Scorer.ScoreBroadcast("Reports indicate the military perimeter near Louisville has collapsed.")
        T.truthy(type(bScore) == "table" and tonumber(bScore.valence) < -0.25, "ScoreBroadcast scores impersonal headline negative")

        -- Static rejection & markup stripping.
        T.equal(Digest.IsStaticLine("<bzzt> ... <fzzt>"), true, "static-only line rejected")
        T.equal(Digest.StripMarkup("<bzzt>[img=music] Perimeter collapsed <wzzt>"), "Perimeter collapsed", "markup stripped cleanly")

        -- 3-line channel buffering before flush on non-urgent lines.
        local b1, st1 = Digest.Ingest(nil, "", 0, 0, 0, "Good afternoon folks, smooth tunes ahead.", nil, { channelName = "Hitz FM", worldAgeHours = 20, immediate = false })
        T.equal(st1, "buffered", "line 1 buffered")
        local b2, st2 = Digest.Ingest(nil, "", 0, 0, 0, "Playing another classic track right now.", nil, { channelName = "Hitz FM", worldAgeHours = 20, immediate = false })
        T.equal(st2, "buffered", "line 2 buffered")
        local b3 = Digest.Ingest(nil, "", 0, 0, 0, "Stay tuned for the top of the hour.", nil, { channelName = "Hitz FM", worldAgeHours = 20, immediate = false })
        T.truthy(type(b3) == "table" and b3.factID ~= nil, "line 3 flushes 1 flyweight shared Fact")

        -- Triple-N Louisville collapse + divergent timid vs brave PAD reactions + 4h dedupe.
        local dig1 = Digest.Ingest(nil, "", 0, 0, 0, "Reports indicate the military perimeter near Louisville has collapsed.", nil, { channelName = "Triple-N", worldAgeHours = 48, immediate = true })
        local dig2 = Digest.Ingest(nil, "", 0, 0, 0, "Reports indicate the military perimeter near Louisville has collapsed.", nil, { channelName = "Triple-N", worldAgeHours = 49, immediate = true })
        T.equal(dig1.place, "Louisville")
        T.equal(dig1.theme, "news_outbreak")
        T.equal(dig1.factID, dig2.factID, "4h bucket deduplicates identical channel+theme broadcasts")
        T.truthy(#tostring(dig1.excerpt) <= 72, "excerpt <= 72 chars")

        local timid = { id = "t_civ", personality = { bravery = 18, aggression = 20, compassion = 80 } }
        local brave = { id = "b_grd", personality = { bravery = 88, aggression = 78, compassion = 40 } }
        local unexp = { id = "u_sur", personality = { bravery = 50, aggression = 30, compassion = 70 }, social = { relationships = { ["player:local"] = { approval = 60, respect = 55 } } } }
        local rt = Digest.ApplyListeningReaction(timid, dig1, { actorID = "t_civ", worldAgeHours = 48 })
        local rb = Digest.ApplyListeningReaction(brave, dig1, { actorID = "b_grd", worldAgeHours = 48 })
        T.equal(rt.hintFeeling, "afraid")
        T.truthy(rt.dD < 0, "timid civilian loses dominance")
        T.truthy(rb.hintFeeling == "angry" or rb.hintFeeling == "suspicious")
        T.truthy(rb.dD > 0, "brave guard gains dominance")

        -- Player-told propagation sets provenance = "told".
        local prop = Digest.PropagatePlayerTold(unexp, dig1.factID, { actorID = "u_sur", approval = 60, respect = 55, worldAgeHours = 48.5 })
        T.equal(prop.provenance, "told")
        T.truthy(WKG.KnowledgeState.byActor["u_sur"].refs[dig1.factID].provenance == "told")

        -- 3 vanilla Build 42 hidden radio arcs.
        local m1 = Digest.Classify(nil, "", "7 14 23 8 19 4 repeat", nil, { channelName = "Classified M1A1", frequency = 95000 })
        local cn = Digest.Classify(nil, "", "Fresh meat off the highway tonight, we eat them well.", nil, { channelName = "Civilian Radio", frequency = 91200 })
        local ps = Digest.Classify(nil, "", "Repent sinners, the Lord brings judgment upon us.", nil, { channelName = "NNR Radio", frequency = 98000 })
        T.equal(m1.theme, "numbers_station")
        T.equal(cn.theme, "cannibal_radio")
        T.equal(ps.theme, "pastor_radio")

        -- Pluggable RegisterClassifier & RegisterEventProfile.
        WKG.RegisterEventProfile("custom_siren", { baseDV = -22, baseDA = 28, baseDD = -10, valence = -0.6, emotion = "fear", ttlHours = 36 })
        Digest.RegisterClassifier("test.siren", function(ctx)
            if string.find(string.lower(ctx.line or ""), "tornado siren", 1, true) then
                return { theme = "custom_siren", topicLabel = "the tornado siren" }
            end
            return nil
        end, 10)
        local cs = Digest.Classify(nil, "", "Tornado siren sounded in Rosewood.", nil, { channelName = "Custom 99.1" })
        T.equal(cs.theme, "custom_siren")
        T.equal(cs.place, "Rosewood")
        Digest.UnregisterClassifier("test.siren")
    end)

    T.test("unmount_reset_spoken_bridge_stories_pad_and_living_primitives", function()
        T.addPackagePaths()
        local StoreMgr = require("PsychopatzCore/Storage/PsychopatzStoreManager")
        local Feeling = require("PsychopatzCore/Actors/PsychopatzFeeling")
        local SessMem = require("PsychopatzCore/ConvoEngine/ConvoSessionMemory")
        local Floor = require("PsychopatzCore/ConvoEngine/ConversationFloor")
        local Circle = require("PsychopatzCore/ConvoEngine/AmbientCircleRunner")
        local Pers = require("PsychopatzCore/Actors/PsychopatzActorPersonality")
        local Digest = require("PsychopatzCore/WorldKnowledge/PsychopatzBroadcastDigest")
        local TP = require("PsychopatzCore/ConvoEngine/TurnPipeline")
        local MI = require("PsychopatzCore/ConvoEngine/MixedInitiative")
        local Hooks = require("PsychopatzCore/ConvoEngine/PsychopatzConvoHooks")
        local Promises = require("PsychopatzCore/Actors/PsychopatzSocialPromises")
        local WM = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory")
        require("PsychopatzCore/Conversation/PsychopatzConversationRepeatHistory")
        require("PsychopatzCore/ConvoEngine/Dialogue")
        require("PsychopatzCore/ConvoEngine/DialogueStories")
        local Stories = PsychopatzCore.ConvoEngine.DialogueStories
        require("PsychopatzCore/ConvoEngine/ConvoRuntimeReset")

        -- Pluggable SpokenActionBridge.
        TP.RegisterSpokenActionBridge("test.bridge", function(ir)
            if type(ir) == "table" and ir.action == "TEST_CUSTOM_ACT" then
                return { allowed = false, deflected = true, text = "Bridge intercepted cleanly." }
            end
            return nil
        end, 10)
        local bPost = TP.PostDecision("do test act", { action = "TEST_CUSTOM_ACT" }, { branch = "DIRECT" }, nil, {}, "fallback")
        T.equal(bPost.reply, "Bridge intercepted cleanly.")
        TP.UnregisterSpokenActionBridge("test.bridge")

        -- MixedInitiative world/need/broadcast awareness + combat/grievance suppression + cooldown.
        local wm = WM.New()
        wm.turnCount = 5
        local qWound = MI.MaybeFollowUp(wm, { topic = "chat" }, { playerBleeding = true })
        T.truthy(type(qWound) == "string" and string.find(qWound, "bleeding", 1, true) ~= nil, "surfaces visible player bleeding")
        wm.turnCount = 6
        T.equal(MI.MaybeFollowUp(wm, { topic = "chat" }, { raining = true }), nil, "respects >= 3 turn cooldown")
        wm.turnCount = 9
        T.equal(MI.MaybeFollowUp(wm, { topic = "chat" }, { inCombat = true, raining = true }), nil, "suppressed during combat")
        T.equal(MI.MaybeFollowUp(wm, { topic = "chat" }, { gist = { unresolvedOffense = "insult" }, raining = true }), nil, "suppressed during unresolved grievance")
        local qRain = MI.MaybeFollowUp(wm, { topic = "chat" }, { raining = true })
        T.truthy(type(qRain) == "string" and string.find(string.lower(qRain), "rain", 1, true) ~= nil, "surfaces rain shelter prompt")

        -- AmbientCircleRunner Dialogue + provenance + belief appraisal.
        Circle.Reset()
        local bRes = Circle.OpenCircle({
            participants = {
                { id = "ba_1", name = "Dale" },
                { id = "ba_2", name = "Nora", personality = { sociability = 75, compassion = 70 } },
            },
            context = { worldFacts = { { subjectLabel = "Louisville bridge", locationLabel = "Louisville", provenance = "witnessed" } } },
            nowSec = 200,
        })
        T.truthy(type(bRes) == "table" and bRes.provenance == "witnessed" and bRes.appraisal ~= nil, "AmbientCircleRunner resolves provenance & appraisal")

        -- ConvoHooks voice-conditioned social.hook.* + RepeatHistory retirement.
        local hkActor = {
            id = "hk_1", actorID = "hk_1", name = "Elena",
            personality = { compassion = 88, sociability = 82 },
            social = { memoryBank = { { kind = "medical_aid", recordedAt = 40 } } },
        }
        local hkCtx = { actor = hkActor, actorID = "hk_1", characterUUID = "player:test", playerKey = "player:test", worldAgeHours = 48 }
        local hkList = Hooks.Select(hkActor, hkCtx, { playerKey = "player:test" })
        T.truthy(#hkList >= 1 and hkList[1].poolID == "social.hook.medical_aid", "ConvoHooks uses social.hook.* pool")
        T.truthy(Hooks.Acknowledge(hkList[1], hkCtx), "ConvoHooks.Acknowledge retires via RepeatHistory")
        local hkAfter = Hooks.Select(hkActor, hkCtx, { playerKey = "player:test" })
        T.equal(#hkAfter, 0, "acknowledged hook is retired")

        -- DialogueStories.ApplyEffects PAD + Gist sync.
        local stActor = { id = "st_1", actorID = "st_1", name = "Martha" }
        Stories.ApplyEffects("st_1", "player:test", { approval = 16, respect = 8 }, {
            actor = stActor, worldAgeHours = 48, effectSink = function() return true end,
        })
        local stPad = Feeling.Resolve(stActor, { actor = stActor, actorID = "st_1", targetKey = "player:test", worldAgeHours = 48 })
        T.truthy(stPad.pad.v > 10, "DialogueStories.ApplyEffects pushes positive PAD")

        -- SocialPromises micro-favor + max 1/pair + fulfillment.
        local pActor = { id = "pr_1", actorID = "pr_1", traits = { "Smoker" }, social = { relationships = { ["player:test"] = { approval = 5, respect = 5 } } } }
        local prom1 = Promises.OfferMicroFavor(pActor, "player:test", "trust", { nowHours = 48 })
        T.truthy(prom1 ~= nil and prom1.ttlHours == 48 and prom1.itemTag == "cigarettes")
        local prom2, p2Err = Promises.OfferMicroFavor(pActor, "player:test", "trust", { nowHours = 49 })
        T.equal(prom2, nil)
        T.equal(p2Err, "active_promise_exists", "enforces max 1 active promise per pair")
        local okFul = Promises.FulfillPromise(pActor, "player:test", { nowHours = 50 })
        T.equal(okFul, true)

        -- StoreManager unmount clears ALL runtime caches cleanly.
        Floor.RecordTurn("grp_unmount", { speakerID = "hk_1", speakerName = "Elena", intent = "GREET" })
        Pers.Resolve(hkActor)
        Digest.Ingest(nil, "", 0, 0, 0, "Music playing softly on the dial.", nil, { channelName = "Hitz FM", worldAgeHours = 48, immediate = false })
        StoreMgr.unmountWorld()
        T.equal(#(Feeling._padOrder or {}), 0, "Feeling cleared on unmount")
        T.equal(SessMem.CountGists(), 0, "ConvoSessionMemory cleared on unmount")
        T.equal(Floor.Count(), 0, "ConversationFloor cleared on unmount")
        T.equal(Circle._pairCooldowns:Count(), 0, "AmbientCircleRunner cleared on unmount")
        T.equal(Pers._cacheRing:Count(), 0, "ActorPersonality cache cleared on unmount")
        T.equal(Digest._channelBuffers:Count(), 0, "BroadcastDigest buffers cleared on unmount")
    end)
end)

T.finish()
