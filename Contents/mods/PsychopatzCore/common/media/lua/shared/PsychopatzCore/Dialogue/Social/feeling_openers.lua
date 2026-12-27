-- Core 12-Feeling Tone Openers & Micro-Reactions (PsychopatzCore).
-- Self-registering pure-data Lua Dialogue pack covering all 12 canonical feelings
-- across 4 families (positive, vulnerable, aversive, baseline) in 1993 Knox Country voice.
-- Pure ASCII (-), zero duplicate lines, domain-neutral.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["feeling.opener"] = {
            -- POSITIVE FAMILY
            {
                id = "fo_happy_warm",
                when = { feeling = "happy", voiceRegister = "warm" },
                lines = {
                    "Hey, good seeing a friendly face.",
                    "Glad you stopped by - needed a decent chat.",
                },
            },
            {
                id = "fo_happy",
                when = { feeling = "happy" },
                lines = {
                    "Good timing, I'm in a decent mood today.",
                    "Hey, glad it's you.",
                },
            },
            {
                id = "fo_grateful_warm",
                when = { feeling = "grateful", voiceRegister = "warm" },
                lines = {
                    "Still owe you one, friend.",
                    "I haven't forgotten what you did for me.",
                },
            },
            {
                id = "fo_grateful",
                when = { feeling = "grateful" },
                lines = {
                    "Appreciate you stepping up like that.",
                    "You really came through for me.",
                },
            },
            {
                id = "fo_flirty_warm",
                when = { feeling = "flirty", voiceRegister = "warm" },
                lines = {
                    "Well hey there - always find a way to brighten my shift.",
                    "Look who decided to drop by and steal my attention.",
                },
            },
            {
                id = "fo_flirty",
                when = { feeling = "flirty" },
                lines = {
                    "Well now, aren't you easy on the eyes out here.",
                    "Didn't expect good company today.",
                },
            },
            {
                id = "fo_proud_mercantile",
                when = { feeling = "proud", voiceRegister = "mercantile" },
                lines = {
                    "Can't complain - been running a tight ship lately.",
                    "Things are humming along pretty sharp on my end.",
                },
            },
            {
                id = "fo_proud",
                when = { feeling = "proud" },
                lines = {
                    "Been holding my own just fine out here.",
                    "Not a bad stretch at all, if I say so myself.",
                },
            },

            -- VULNERABLE FAMILY
            {
                id = "fo_sad",
                when = { feeling = "sad" },
                lines = {
                    "Rough day... sorry, I'm listening.",
                    "Mind's a little heavy right now, bear with me.",
                },
            },
            {
                id = "fo_afraid",
                when = { feeling = "afraid" },
                lines = {
                    "Keep your voice down - I'm still on edge.",
                    "Look, my nerves are shot right now, make it quick.",
                },
            },
            {
                id = "fo_guilty",
                when = { feeling = "guilty" },
                lines = {
                    "Look, I know I messed up earlier - hear me out.",
                    "I owe you an apology before we even start.",
                },
            },

            -- AVERSIVE FAMILY
            {
                id = "fo_annoyed_rough",
                when = { feeling = "annoyed", voiceRegister = "rough" },
                lines = {
                    "Make it quick, I'm already short on patience.",
                    "What now? Spit it out.",
                },
            },
            {
                id = "fo_annoyed",
                when = { feeling = "annoyed" },
                lines = {
                    "Keep it brief, alright?",
                    "Let's get to the point.",
                },
            },
            {
                id = "fo_angry_rough",
                when = { feeling = "angry", voiceRegister = "rough" },
                lines = {
                    "You've got nerve talking to me right now.",
                    "Watch your step before you open your mouth.",
                },
            },
            {
                id = "fo_angry",
                when = { feeling = "angry" },
                lines = {
                    "Don't push your luck with me.",
                    "Say what you came to say and back off.",
                },
            },
            {
                id = "fo_disgust",
                when = { feeling = "disgust" },
                lines = {
                    "Ugh - keep that nonsense away from me.",
                    "Honestly, you're turning my stomach.",
                },
            },
            {
                id = "fo_suspicious_guarded",
                when = { feeling = "suspicious", voiceRegister = "guarded" },
                lines = {
                    "Keep your hands where I can see them.",
                    "Easy now - let's see what you're really after.",
                },
            },
            {
                id = "fo_suspicious",
                when = { feeling = "suspicious" },
                lines = {
                    "Not sure I buy that yet, so talk straight.",
                    "Alright, I'm listening - slowly.",
                },
            },

            -- BASELINE FAMILY + BOND/FALLBACK
            {
                id = "fo_calm_kin",
                when = { feeling = "calm", bondClass = { "family", "lover" } },
                lines = {
                    "Steady on our end. What's on your mind?",
                    "All quiet here - talk to me.",
                },
            },
            {
                id = "fo_calm",
                when = { feeling = "calm" },
                lines = {
                    "Alright, what's on your mind?",
                    "Go ahead, I'm listening.",
                },
            },
            {
                id = "fo_fallback",
                tier = "fallback",
                lines = {
                    "Yeah, go ahead.",
                    "Alright, talk to me.",
                },
            },
        },

        ["feeling.reaction"] = {
            {
                id = "fr_happy",
                when = { feeling = "happy" },
                lines = {
                    "Hah - now that's what I like to hear.",
                    "That actually made my day a little lighter.",
                },
            },
            {
                id = "fr_grateful",
                when = { feeling = "grateful" },
                lines = {
                    "Means more than you think out here.",
                    "I won't forget that kindness.",
                },
            },
            {
                id = "fr_flirty",
                when = { feeling = "flirty" },
                lines = {
                    "Smooth talker, huh? Careful, it might work.",
                    "Heh, you've got charm - I'll give you that.",
                },
            },
            {
                id = "fr_proud",
                when = { feeling = "proud" },
                lines = {
                    "Damn right. Hard work still counts for something.",
                    "Good to know folks still notice quality.",
                },
            },
            {
                id = "fr_sad",
                when = { feeling = "sad" },
                lines = {
                    "Yeah... guess nothing stays easy for long.",
                    "Feels heavy just thinking about it.",
                },
            },
            {
                id = "fr_afraid",
                when = { feeling = "afraid" },
                lines = {
                    "Easy - please, don't start anything.",
                    "My heart's pounding... just take it slow.",
                },
            },
            {
                id = "fr_guilty",
                when = { feeling = "guilty" },
                lines = {
                    "Yeah, that one's on me. I'll make it right.",
                    "Didn't mean for it to go sideways like that.",
                },
            },
            {
                id = "fr_annoyed",
                when = { feeling = "annoyed" },
                lines = {
                    "Seriously? Not today.",
                    "Give it a rest already.",
                },
            },
            {
                id = "fr_angry",
                when = { feeling = "angry" },
                lines = {
                    "That's crossing a line. Back off.",
                    "Keep talking like that and we're done.",
                },
            },
            {
                id = "fr_disgust",
                when = { feeling = "disgust" },
                lines = {
                    "That's foul. Get it out of my face.",
                    "No chance. That makes me sick.",
                },
            },
            {
                id = "fr_suspicious",
                when = { feeling = "suspicious" },
                lines = {
                    "Something about that doesn't sit right with me.",
                    "I'm watching you closely on this one.",
                },
            },
            {
                id = "fr_calm_kin",
                when = { feeling = "calm", bondClass = { "family", "lover" } },
                lines = {
                    "Alright, we'll take it one step at a time.",
                    "Fair enough - we've handled worse.",
                },
            },
            {
                id = "fr_calm",
                when = { feeling = "calm" },
                lines = {
                    "Fair enough. Good to know.",
                    "Alright, makes sense to me.",
                },
            },
            {
                id = "fr_fallback",
                tier = "fallback",
                lines = {
                    "Alright then.",
                    "Got it.",
                },
            },
        },
    },
})
