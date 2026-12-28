-- Core profanity & hate-speech social act reactions (hate_speech, swear_vent).
-- Self-registering pure-data Lua Dialogue pack.
-- Hard safety invariant: social.act.hate_speech contains ZERO {slot.insult_term} tokens.
-- Pure ASCII (-), 1993 Knox Country voice.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

if Dialogue and type(Dialogue.RegisterKnownWhenKeys) == "function" then
    Dialogue.RegisterKnownWhenKeys({
        "insultForm",
        "insultKind",
        "insultSeverity",
        "insultMirrorable",
        "realityMismatch",
        "factuality",
        "repairGuarded",
    })
end

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["social.act.complain"] = {
            {
                id = "complain_no_rain",
                tier = "override",
                when = { realityMismatch = "no_rain" },
                lines = {
                    "Rain? Sky's clear - you feeling alright?",
                    "What rain? Ground's bone dry here.",
                },
            },
            {
                id = "complain_no_snow",
                tier = "override",
                when = { realityMismatch = "no_snow" },
                lines = {
                    "Snow? Haven't seen a flake all day.",
                    "Check your eyes - no snow out here.",
                },
            },
            {
                id = "complain_no_zombies",
                tier = "override",
                when = { realityMismatch = "no_zombies" },
                lines = {
                    "What dead? Quiet as a grave right here.",
                    "Easy - street's empty from what I see.",
                },
            },
            {
                id = "complain_protest",
                tier = "override",
                when = { factuality = "PROTEST" },
                lines = {
                    "Alright, alright - didn't mean to push your buttons.",
                    "Fair enough, I'll dial it back.",
                    "Relax - wasn't trying to start anything.",
                },
            },
            {
                id = "complain_world_target",
                when = { channel = "in_person" },
                lines = {
                    "Yeah, screw {slot.complaint_target} - sick of it too.",
                    "Tell me about {slot.complaint_target}. Never catches a break.",
                    "I hear you - rough dealing with this mess.",
                    "Can't blame you for venting about it.",
                },
            },
        },

        ["social.act.third_party_remark"] = {
            {
                id = "third_party_reported",
                tier = "override",
                when = { factuality = "REPORTED" },
                lines = {
                    "Appreciate the heads-up - good to know who's talking behind my back.",
                    "They said that? Noted. I'll keep an eye on them.",
                    "Thanks for telling me straight. Talk's cheap out here.",
                },
            },
            {
                id = "third_party_hypothetical",
                tier = "override",
                when = { factuality = "HYPOTHETICAL" },
                lines = {
                    "Well, don't - saves us both the headache.",
                    "Good thing it's just talk then.",
                    "Let's keep it hypothetical.",
                },
            },
            {
                id = "third_party_default",
                tier = "fallback",
                lines = {
                    "Sounds like they're getting on your nerves.",
                    "Yeah, folks are cracking left and right out here.",
                    "Can't say I'm surprised - lot of idiots still walking around.",
                    "Keep your distance from people like that.",
                },
            },
        },

        ["social.act.insult"] = {
            {
                id = "insult_not_trader",
                tier = "override",
                when = { realityMismatch = "not_trader" },
                lines = {
                    "Crook? I'm not even selling you anything.",
                    "Wrong person - I don't run a stall here.",
                },
            },
        },

        ["social.act.apologize"] = {
            {
                id = "apologize_repair_guarded",
                tier = "override",
                when = { repairGuarded = true },
                lines = {
                    "Easy to say sorry after going off like that - prove it first.",
                    "Heard you. Doesn't erase what you just pulled, though.",
                    "Keep it civil from here and maybe I'll believe it.",
                },
            },
        },

        ["social.act.hate_speech"] = {
            {
                id = "hate_speech_radio",
                tier = "override",
                when = { channel = "radio" },
                lines = {
                    "Don't bring that filth onto this frequency. We're done. *click*",
                    "Talk like that again and I'm blocking this band permanently. *click*",
                    "Save that poison for someone else. Channel closed. *click*",
                },
            },
            {
                id = "hate_speech_feeling_angry",
                tier = "override",
                when = { channel = "in_person", feelingFamily = "aversive" },
                lines = {
                    "Get out of my sight. I don't want to hear another word from you.",
                    "That's it. Keep walking before I make you.",
                    "Don't talk to me like that. We are finished here.",
                },
            },
            {
                id = "hate_speech_bond_warm",
                tier = "override",
                when = { channel = "in_person", stance = "positive" },
                lines = {
                    "Don't ever talk like that around me. Walk it off - we're done for now.",
                    "I don't care how tense things are, I'm not standing here for that.",
                    "That crossed a line. Leave me alone.",
                },
            },
            {
                id = "hate_speech_default",
                tier = "fallback",
                lines = {
                    "I don't stand for that kind of talk. We're done here.",
                    "Keep that filth to yourself. Walk away.",
                    "Say what you want somewhere else - I'm finished listening.",
                },
            },
        },

        ["social.act.swear_vent"] = {
            {
                id = "swear_vent_radio",
                when = { channel = "radio" },
                lines = {
                    "Copy - sounds like a hell of a day on your end.",
                    "Hear you loud and clear. Rough out there on every band.",
                    "Let it out. Just keep your head down and watch the corners.",
                },
            },
            {
                id = "swear_vent_feeling_empathy",
                when = { feelingFamily = "vulnerable" },
                lines = {
                    "Yeah... I'm right there with you.",
                    "Take a breath. We're still standing, at least.",
                    "Tell me about it. Hard not to lose your nerve lately.",
                },
            },
            {
                id = "swear_vent_feeling_aversive",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Join the club. Keep your voice down before we draw half the block.",
                    "Yeah, well, swearing at the air won't fix anything.",
                    "Keep it quiet - the dead don't need an invitation.",
                },
            },
            {
                id = "swear_vent_rough",
                when = { voiceRegister = "rough" },
                lines = {
                    "Ain't that the goddamn truth.",
                    "Say it louder for the folks still sleeping.",
                    "Yeah, tell me about it.",
                },
            },
            {
                id = "swear_vent_default",
                tier = "fallback",
                lines = {
                    "Rough day, huh?",
                    "Can't blame you. Lot going sideways out here.",
                    "Take a breath - what happened?",
                    "I hear you. World's gone crooked.",
                },
            },
        },
    },
})

return true
