-- Core profanity & hate-speech social act reactions (hate_speech, swear_vent).
-- Self-registering pure-data Lua Dialogue pack.
-- Hard safety invariant: social.act.hate_speech contains ZERO {slot.insult_term} tokens.
-- Pure ASCII (-), 1993 Knox Country voice.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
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
