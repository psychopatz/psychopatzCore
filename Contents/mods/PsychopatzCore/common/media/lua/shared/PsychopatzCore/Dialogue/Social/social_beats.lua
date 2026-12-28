-- Pure-data Dialogue pool for grounded overhead beat follow-ups ("where?",
-- "how many?", "what was that?"). Zero raw snake_case eventType leaks.
-- Kahlua2-safe Lua 5.1, pure ASCII ('-').

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

if type(Dialogue.RegisterKnownWhenKeys) == "function" then
    Dialogue.RegisterKnownWhenKeys({ "beatEventType", "threatCount", "areaThreatBand" })
end

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["social.beat.followup.where"] = {
            { id = "core_bf_where_def", tier = "fallback", lines = { "Right there - {scene.location}.", "Over there, {scene.location}." } },
        },
        ["social.beat.followup.count"] = {
            { id = "core_bf_cnt_one", when = { threatCount = 1 }, lines = { "Just the one walker {scene.location}.", "Only one {scene.location}." } },
            { id = "core_bf_cnt_def", tier = "fallback", lines = { "Counted {target.count} walkers {scene.location}.", "Looks like {target.count} of them {scene.location}." } },
        },
        ["social.beat.followup.event"] = {
            { id = "core_bf_ev_spatial", when = { beatEventType = "spatial_contact" }, lines = { "Spotted movement {scene.location}.", "Thought I saw walkers {scene.location}." } },
            { id = "core_bf_ev_breach", when = { beatEventType = "door_breach" }, lines = { "Something broke through the door {scene.location}.", "Door gave way {scene.location}." } },
            { id = "core_bf_ev_alarm", when = { beatEventType = "house_alarm" }, lines = { "House alarm tripped {scene.location} - we should move.", "Alarm went off {scene.location}." } },
            { id = "core_bf_ev_def", tier = "fallback", lines = { "Heard trouble {scene.location}.", "Something's going on {scene.location}." } },
        },
        ["social.area.safety"] = {
            { id = "core_area_heavy", when = { areaThreatBand = "heavy" }, lines = { "Plenty of deadheads moving out there - keep your head down and stay ready.", "Too much movement outside right now. Don't step out blind." } },
            { id = "core_area_present", when = { areaThreatBand = "present" }, lines = { "Spotted a few walkers nearby - keep your eyes up.", "Got movement outside. Stay sharp if you head out." } },
            { id = "core_area_clear", tier = "fallback", lines = { "Quiet out there from what I can tell - still, keep your guard up.", "Haven't spotted any deadheads right outside, but never trust quiet for long." } },
        },
    },
})
