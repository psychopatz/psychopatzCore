-- EN indirect-speech wrappers, litotes markers, negated-fire promotion,
-- vehicle boarding precedence, wm.recentBeat threat bridge & grounded fallbacks.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("convo_engine_semantics.indirect_speech_and_beat_bridge", function()
    T.test("indirect_request_wrappers_and_litotes_preserve_raw_text", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local Normalizer = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticNormalizer"

        local n1 = Normalizer.Normalize("Any chance you could wait here?")
        T.equal(n1.rawText, "Any chance you could wait here?", "rawText preserved")
        T.equal(n1.normalizedText, "wait here", "indirect prefix stripped cleanly")
        T.truthy(n1.indirectRequest == true, "indirectRequest stamped")
        T.truthy(n1.playerPolite == true, "polite flag stamped")

        local n2 = Normalizer.Normalize("Mind watching the door?")
        T.equal(n2.normalizedText, "watch the door", "mind + gerund normalized to imperative")
        T.truthy(n2.indirectRequest == true, "mind gerund sets indirectRequest")

        local n3 = Normalizer.Normalize("Mind your own business")
        T.truthy(n3.indirectRequest ~= true, "mind your own business is never stripped")

        local n4 = Normalizer.Normalize("Would you please follow me?")
        T.equal(n4.normalizedText, "follow me", "would you please stripped")
        T.truthy(n4.indirectRequest == true, "indirectRequest stamped")

        local n5 = Normalizer.Normalize("Not bad at all")
        T.equal(n5.litotesValence, "positive", "not bad marks positive litotes")

        local n6 = Normalizer.Normalize("Not terrible work")
        T.equal(n6.litotesValence, "positive", "not terrible marks positive litotes")

        local n7 = Normalizer.Normalize("Things are not great right now")
        T.equal(n7.litotesValence, "negative", "not great marks negative litotes")
    end)

    T.test("reranker_promotes_negated_fire_and_board_vehicle", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local Reranker = require "PsychopatzCore/ConvoEngine/NLU/DialogueStateReranker"

        local b1 = {
            rawText = "hey there, don't shoot, i'm friendly",
            candidates = {
                { patternID = "p.attack", score = 0.85, confidence = 0.85, ir = { intent = "REQUEST", action = "ATTACK" } },
            },
        }
        Reranker.Rerank(b1, {})
        T.equal(b1.selected.ir.action, "HOLD_FIRE", "negated fire promotes to HOLD_FIRE")
        T.truthy(b1.selected.confidence >= 0.85, "HOLD_FIRE confidence high")

        local b2 = {
            rawText = "forget the deadheads, get in the car",
            candidates = {
                { patternID = "pnc.request.fetch", score = 0.89, confidence = 0.89, ir = { intent = "REQUEST", action = "FETCH" } },
            },
        }
        Reranker.Rerank(b2, {})
        T.equal(b2.selected.ir.action, "BOARD_VEHICLE", "vehicle board beats FETCH")
        T.truthy(b2.selected.confidence >= 0.85, "BOARD_VEHICLE confidence high")

        local b3 = {
            rawText = "can we take them?",
            candidates = {
                { patternID = "pnc.command.take", score = 0.85, confidence = 0.85, ir = { intent = "REQUEST", action = "TAKE" } },
            },
        }
        Reranker.Rerank(b3, {})
        T.equal(b3.selected.ir.action, "TACTICAL_ASSESS", "combat take question promotes to TACTICAL_ASSESS")
    end)

    T.test("wm_recent_beat_bridges_to_perception_threat_and_grounded_fallbacks", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local Facts = require "PsychopatzCore/ConvoEngine/Facts/ConvoFactsRegistry"
        local Pipeline = require "PsychopatzCore/ConvoEngine/TurnPipeline"
        local WM = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory"

        -- Direct wm.recentBeat bridge
        local wm1 = WM.New()
        wm1.recentBeat = { eventType = "spatial_contact", threatCount = 4, bearing = "to the north" }
        local t1 = Facts.Query("core.perception_threat", { workingMemory = wm1 })
        T.truthy(t1 and t1.available == true, "recentBeat bridges to core.perception_threat")
        T.equal(t1.threatCount, 4, "bridged threatCount")
        T.equal(t1.bearing, "to the north", "bridged bearing")
        T.equal(t1.recommendation, "cautious", "4 threats -> cautious")

        -- WM.RecordBeat bridge (lastThreatCount / lastThreatBearing)
        local wm2 = WM.New()
        WM.RecordBeat(wm2, { eventType = "spatial_contact", threatCount = 2, threatBearing = "to your left", at = 1 })
        local reply2 = Pipeline.ResolveGroundedFactReply({ action = "TACTICAL_ASSESS", subject = "TACTICS" }, {}, wm2)
        T.truthy(type(reply2) == "string" and string.find(reply2, "2 walkers", 1, true) ~= nil, "hold count grounded reply")
        T.truthy(string.find(reply2, "to your left", 1, true) ~= nil, "bearing included in reply")

        -- Grounded fallbacks when no threat / ammo data exists (never "Hard to say right now.")
        local tacFallback = Pipeline.ResolveGroundedFactReply({ action = "TACTICAL_ASSESS" }, {}, nil)
        T.truthy(type(tacFallback) == "string" and tacFallback ~= "" and tacFallback ~= "Hard to say right now.", "grounded tactical fallback")
        local ammoFallback = Pipeline.ResolveGroundedFactReply({ action = "AMMO_CHECK" }, {}, nil)
        T.truthy(type(ammoFallback) == "string" and ammoFallback ~= "" and ammoFallback ~= "Hard to say right now.", "grounded ammo fallback")
    end)
end)

T.finish()
