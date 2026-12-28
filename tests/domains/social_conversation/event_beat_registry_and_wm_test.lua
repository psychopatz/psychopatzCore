-- Tests Core EventBeatRegistry (PC_Registry-backed) and WorkingMemory overhead-beat
-- fields + elliptical follow-ups ("where?", "how many?", "what was that?").
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("social_conversation.event_beat_registry_and_wm", function()
    T.test("event_beat_registry_register_match_and_audit", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local Reg = require("PsychopatzCore/ConvoEngine/EventBeatRegistry")
        Reg.ResetForTests()

        Reg.RegisterBeat("test.low", {
            owner = "TestMod",
            priority = 20,
            eventTypes = { "COMBAT_SPATIAL_CONTACT" },
            evaluate = function(_ev, payload)
                return { note = "low:" .. tostring(payload and payload.count or 0) }
            end,
        })
        Reg.RegisterBeat("test.high", {
            owner = "TestMod",
            priority = 90,
            eventTypes = { "COMBAT_SPATIAL_CONTACT" },
            evaluate = function(_ev, payload)
                return { note = "high:" .. tostring(payload and payload.count or 0) }
            end,
        })
        local matched = Reg.MatchSignal("COMBAT_SPATIAL_CONTACT", { count = 2 })
        T.equal(#matched, 2)
        T.equal(matched[1].id, "test.high", "higher priority beat matches first")
        T.equal(matched[2].id, "test.low")
        T.truthy(Reg.Audit().ok)
        Reg.ResetForTests()
    end)

    T.test("working_memory_beat_fields_answer_where_how_many_what", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local WM = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory")
        local wm = WM.New()
        WM.RecordBeat(wm, {
            eventType = "spatial_contact",
            threatBearing = "to your left",
            threatCount = 2,
            topic = "threat",
            location = "to your left",
            speakerID = "npc_cole",
            at = 12345,
        })
        T.equal(wm.lastThreatBearing, "to your left")
        T.equal(wm.lastThreatCount, 2)
        T.equal(wm.lastBeatEventType, "spatial_contact")
        T.equal(wm.lastBeatSpeakerID, "npc_cole")
        T.equal(wm.lastBeatAt, 12345)

        local aWhere = WM.AnswerBeatFollowUp(wm, "where?", { now = 15000 })
        T.truthy(aWhere ~= nil and string.find(aWhere.text, "to your left", 1, true) ~= nil)
        local aCount = WM.AnswerBeatFollowUp(wm, "how many?", { now = 15000 })
        T.truthy(aCount ~= nil and string.find(aCount.text, "2", 1, true) ~= nil and string.find(aCount.text, "to your left", 1, true) ~= nil)
        local aWhat = WM.AnswerBeatFollowUp(wm, "what was that?", { now = 15000 })
        T.truthy(aWhat ~= nil and string.find(aWhat.text, "spatial_contact", 1, true) == nil, "must never leak raw snake_case eventType")
        -- TTL expiry (> 90s)
        T.equal(WM.AnswerBeatFollowUp(wm, "where?", { now = 12345 + 95000 }), nil, "stale beat >90s must expire")
        WM.Clear(wm)
        T.equal(wm.lastThreatBearing, nil)
    end)
end)

T.finish("event_beat_registry_and_wm")
