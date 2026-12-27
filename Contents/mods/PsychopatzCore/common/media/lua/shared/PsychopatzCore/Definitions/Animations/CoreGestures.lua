-- Built-in Core portrait gesture registrations (self-registering drop-in).
-- Shared by PsychopatzCore portraits, DynamicTrading, ProjectHoomans, and addons.

local Animations = (PsychopatzCore and PsychopatzCore.Performance
    and PsychopatzCore.Performance.Animations)
    or require "PsychopatzCore/Performance/PsychopatzPerformanceAnimations"
if not Animations or type(Animations.Register) ~= "function" then
    return false
end

local GESTURES = {
    {
        id = "greeting.wavehi",
        aliases = { "wavehi" },
        durationMs = 2200,
        voiceEvent = "social.greet",
        portrait = {
            state = "wavehi",
            weaponEmote = { firearm = "wavehi_Rifle", ["2handed"] = "wavehi_2h", handgun = "wavehi", default = "wavehi" },
        },
    },
    {
        id = "greeting.wavebye",
        aliases = { "wavebye" },
        durationMs = 2200,
        voiceEvent = "social.farewell",
        portrait = {
            state = "wavebye",
            weaponEmote = { firearm = "ByeRifle", ["2handed"] = "Bye2H", handgun = "bye", default = "bye" },
        },
    },
    {
        id = "reaction.thumbsup",
        aliases = { "thumbsup" },
        durationMs = 2200,
        voiceEvent = "mood.relief",
        portrait = {
            state = "thumbsup",
            weaponEmote = { firearm = "thumbsupRifle", ["2handed"] = "thumbsup2H", handgun = "thumbsup", default = "thumbsup" },
        },
    },
    {
        id = "reaction.thumbsdown",
        aliases = { "thumbsdown" },
        durationMs = 2200,
        voiceEvent = "mood.sigh",
        portrait = {
            state = "thumbsdown",
            weaponEmote = { firearm = "thumbsdownRifle", ["2handed"] = "thumbsdown2H", handgun = "thumbsdown", default = "thumbsdown" },
        },
    },
    {
        id = "reaction.shrug",
        aliases = { "shrug" },
        durationMs = 2200,
        voiceEvent = "mood.bored",
        portrait = {
            state = "shrug",
            weaponEmote = { firearm = "ShrugRifle", ["2handed"] = "Shrug2H", handgun = "shrug", default = "shrug" },
        },
    },
    {
        id = "reaction.yes",
        aliases = { "yes" },
        durationMs = 2000,
        voiceEvent = "mood.relief",
        portrait = {
            state = "yes",
            weaponEmote = { firearm = "yesRifle", ["2handed"] = "yes2h", handgun = "yes", default = "yes" },
        },
    },
    {
        id = "reaction.no",
        aliases = { "no" },
        durationMs = 2000,
        voiceEvent = "social.tsk",
        portrait = {
            state = "no",
            weaponEmote = { firearm = "noRifle", ["2handed"] = "no2h", handgun = "no", default = "no" },
        },
    },
    {
        id = "idle.yawn",
        aliases = { "yawn" },
        durationMs = 2400,
        portrait = { state = "yawn" },
    },
    {
        id = "movement.walk",
        aliases = { "walk" },
        durationMs = 1200,
        portrait = { state = "walk", looped = true },
    },
    {
        id = "reaction.salute",
        aliases = { "salute", "salutecasual" },
        durationMs = 2200,
        voiceEvent = "mood.relief",
        portrait = { state = "salute" },
    },
    {
        id = "reaction.clap",
        aliases = { "clap" },
        durationMs = 2400,
        voiceEvent = "mood.relief",
        portrait = { state = "clap" },
    },
    {
        id = "reaction.insult",
        aliases = { "insult" },
        durationMs = 2200,
        voiceEvent = "social.shout",
        portrait = { state = "insult" },
    },
    {
        id = "reaction.surrender",
        aliases = { "surrender" },
        durationMs = 5000,
        voiceEvent = "combat.surrender",
        portrait = { state = "surrender", looped = true },
    },
    {
        id = "reaction.stop",
        aliases = { "stop" },
        durationMs = 2200,
        voiceEvent = "social.shout",
        portrait = { state = "stop" },
    },
    {
        id = "reaction.freeze",
        aliases = { "freeze", "spooked" },
        durationMs = 2000,
        voiceEvent = "combat.startle",
        portrait = { state = "freeze" },
    },
    {
        id = "reaction.thankyou",
        aliases = { "thankyou" },
        durationMs = 2400,
        voiceEvent = "mood.relief",
        portrait = { state = "thankyou" },
    },
    {
        id = "reaction.followme",
        aliases = { "followme" },
        durationMs = 2200,
        voiceEvent = "social.beckon",
        portrait = { state = "followme" },
    },
    {
        id = "reaction.comehere",
        aliases = { "comehere" },
        durationMs = 2200,
        voiceEvent = "social.beckon",
        portrait = { state = "comehere" },
    },
    {
        id = "reaction.exhausted",
        aliases = { "exhausted" },
        durationMs = 2600,
        voiceEvent = "mood.sigh",
        portrait = { state = "shrug" },
    },
    {
        id = "reaction.wipebrow",
        aliases = { "wipebrow" },
        durationMs = 1800,
        voiceEvent = "mood.relief",
        portrait = { state = "thumbsup" },
    },
}

for i = 1, #GESTURES do
    local g = GESTURES[i]
    Animations.Register(g.id, {
        kind = "solo",
        aliases = g.aliases,
        durationMs = g.durationMs,
        voiceEvent = g.voiceEvent,
        portrait = g.portrait,
    })
end

return true
