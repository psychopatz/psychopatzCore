-- Unit tests for PsychopatzCore.ConvoEngine shared runtime backbone:
-- PacingQueue (re-entrancy), SpeechTransport (pluggable PH/DT sinks + SceneLock),
-- EpistemicReference (anti-bleed + Option A pronouns), and ConversationDirector.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("convo_backbone", function()
    T.test("pacing_queue_preserves_reentrant_follow_up_turns", function()
        T.addPackagePaths()
        local PacingQueue = require("PsychopatzCore/ConvoEngine/PacingQueue")
        local q = PacingQueue.New()
        local fired = {}

        q:Schedule({
            tag = "session",
            threadID = "s1",
            dueAt = 1000,
            speaker = { id = "npc_a" },
            deliver = function(_, _, now)
                fired[#fired + 1] = "turn_1"
                -- Schedule Turn 2 INSIDE deliver callback (must not be wiped!)
                q:Schedule({
                    tag = "session",
                    threadID = "s1",
                    dueAt = now + 2000,
                    speaker = { id = "npc_b" },
                    deliver = function()
                        fired[#fired + 1] = "turn_2"
                        return true
                    end,
                })
                return true
            end,
        })

        T.equal(q:Pump(1000, "session"), 1, "Turn 1 fires")
        T.equal(q:CountByTag("session"), 1, "Re-entrant Turn 2 preserved in queue")
        T.equal(q:Pump(3000, "session"), 1, "Turn 2 fires cleanly")
        T.equal(#fired, 2, "Both turns executed")
    end)

    T.test("speech_transport_pluggable_sinks_and_scene_lock", function()
        T.addPackagePaths()
        local Transport = require("PsychopatzCore/ConvoEngine/SpeechTransport")
        local SceneLock = require("PsychopatzCore/ConvoEngine/SceneLock")
        Transport.ResetForTests()
        SceneLock.Reset()

        local dtLines = {}
        Transport.RegisterSink("DynamicTrading", function(speaker, _, opts)
            dtLines[#dtLines + 1] = tostring(speaker.id) .. ":" .. tostring(opts.text)
            return 1
        end)

        -- Missing eventRef drops safely
        local c0, r0 = Transport.Deliver({ id = "trader_1" }, 1000, { text = "Hello", sinkID = "DynamicTrading" })
        T.equal(c0, 0, "missing eventRef drops")
        T.equal(r0, "missing_ref_or_text", "reports missing_ref_or_text")

        -- SceneLock blocks unrelated low-priority beat
        SceneLock.Acquire("scene:bargain", { "trader_1" }, { ttlMs = 5000, now = 1000 })
        local c1, r1 = Transport.Deliver({ id = "trader_1" }, 2000, {
            eventRef = "ev1",
            text = "Nice weather",
            lane = "beat",
            priority = 30,
            sinkID = "DynamicTrading",
        })
        T.equal(c1, 0, "SceneLock blocks unrelated beat")
        T.equal(r1, "scene_lock_active", "reports scene_lock_active")

        -- Matching sceneKey delivers cleanly
        local c2 = Transport.Deliver({ id = "trader_1" }, 2100, {
            eventRef = "ev2",
            text = "Deal's $50, take it or leave it.",
            lane = "scene",
            sceneKey = "scene:bargain",
            sinkID = "DynamicTrading",
        })
        T.equal(c2, 1, "matching sceneKey delivers through DT sink")
        T.equal(#dtLines, 1, "DT sink received line")
    end)

    T.test("epistemic_reference_prevents_name_bleed_and_emits_option_a_pronouns", function()
        T.addPackagePaths()
        local Ref = require("PsychopatzCore/ConvoEngine/EpistemicReference")
        local obs = { id = "npc_1", name = "Marcus Reed" }
        local stranger = { id = "npc_2", name = "Catalina Morales", isFemale = true }

        local toks, known = Ref.BuildTokens(obs, stranger, "target", { role = "reference" })
        T.equal(known, false, "unknown stranger name not known")
        T.equal(toks["target.name"], "stranger", "does not leak Catalina")
        T.equal(toks["target.he_she"], "she", "Option A pronoun he_she accurate")
        T.equal(toks["target.his_her"], "her", "Option A pronoun his_her accurate")

        Ref.RegisterKnowsNameProvider("test_acquainted", function(a, b)
            return a.id == "npc_1" and b.id == "npc_2"
        end)
        local name2, known2 = Ref.NameFor(obs, stranger, { role = "reference" })
        T.equal(known2, true, "registered provider unlocks name")
        T.equal(name2, "Catalina", "uses first-token name")
    end)

    T.test("conversation_director_saturation_and_story_moments", function()
        T.addPackagePaths()
        local Dir = require("PsychopatzCore/ConvoEngine/ConversationDirector")
        Dir.ResetForTests()

        Dir.RecordStoryMoment("world:nearby", { kind = "HELICOPTER", topic = "chopper", salience = 80 }, 1000)
        local m = Dir.GetRecentStoryMoment("world:nearby", 5000)
        T.truthy(m and m.topic == "chopper", "StoryMoment retained within TTL")

        local ok1 = Dir.EvaluateCandidate({ scopeKey = "team1", topic = "chopper", salience = 70, urgency = 60, now = 5000, saturationWindowMs = 10000 })
        T.equal(ok1, true, "first candidate admitted")
        local ok2, reason2 = Dir.EvaluateCandidate({ scopeKey = "team1", topic = "chopper", salience = 70, urgency = 60, now = 8000 })
        T.equal(ok2, false, "second candidate within saturation window suppressed")
        T.equal(reason2, "saturated", "reports saturated")
    end)
end)

T.finish()
