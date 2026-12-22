-- Shared opening greeting and resume dialogue pack for PsychopatzCore.
-- Reused across Player <-> NPC, NPC <-> NPC, and adopter mods.
-- Self-registering pure data pack (Kahlua2-safe Lua 5.1, domain-neutral).

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["actor.opening.lead"] = {
            {
                id = "core_open_lover_dawn",
                when = { relBond = { "lover", "spouse" }, timeOfDay = "dawn", channel = "in_person" },
                lines = { "You're awake already. First light looks better with you here.", "Morning - was hoping you'd sleep a little longer." },
            },
            {
                id = "core_open_lover_morning",
                when = { relBond = { "lover", "spouse" }, timeOfDay = "morning", channel = "in_person" },
                lines = { "Morning. Stay close today, okay?", "Seeing you first thing makes this place feel almost normal." },
            },
            {
                id = "core_open_lover_dusk",
                when = { relBond = { "lover", "spouse" }, timeOfDay = { "dusk", "night" }, channel = "in_person" },
                lines = { "Stay with me a minute before night watch.", "You're safe - I can breathe again." },
            },
            {
                id = "core_open_member_dawn",
                when = { relBond = "member", timeOfDay = "dawn", channel = "in_person" },
                lines = { "You're up. Good - already checked the perimeter.", "First light. What's the plan today?" },
            },
            {
                id = "core_open_member_dusk",
                when = { relBond = "member", timeOfDay = "dusk", channel = "in_person" },
                lines = { "Evening. Perimeter looks clear.", "We're all still here. I'll call that a good day." },
            },
            {
                id = "core_open_member_night",
                when = { relBond = "member", timeOfDay = "night", channel = "in_person" },
                lines = { "Quiet night so far. Let's keep it that way.", "Good, it's you. Keep your voice low." },
            },
            {
                id = "core_open_firstmeet_night",
                when = { isFirstMeet = true, timeOfDay = { "dusk", "night" }, channel = "in_person" },
                lines = { "Stop there. Dark makes strangers hard to read.", "A stranger walking up at night usually means trouble. Who are you?" },
            },
            {
                id = "core_open_firstmeet_dawn",
                when = { isFirstMeet = true, timeOfDay = "dawn", channel = "in_person" },
                lines = { "Hold there. Dawn's a strange time for introductions - who are you?", "First light and a new face. Tell me what you need." },
            },
            {
                id = "core_open_firstmeet_day",
                when = { isFirstMeet = true, channel = "in_person" },
                lines = { "New face. Passing through, or looking for something?", "That's close enough. Start with your name." },
            },
            {
                id = "core_open_acquaint_night",
                when = { relBond = "acquaintance", timeOfDay = "night", channel = "in_person" },
                lines = { "Late night. What has you awake?", "Keep it down - sound carries in the dark." },
            },
            {
                id = "core_open_acquaint_dawn",
                when = { relBond = "acquaintance", timeOfDay = "dawn", channel = "in_person" },
                lines = { "You're awake early too. Everything alright?", "Morning. Didn't expect company before sunrise." },
            },
            {
                id = "core_open_acquaint_dusk",
                when = { relBond = "acquaintance", timeOfDay = "dusk", channel = "in_person" },
                lines = { "Evening. Need something before we turn in?", "Not much daylight left. Talk to me." },
            },
            {
                id = "core_open_forthcoming_ip",
                when = { traits = { "Forthcoming" }, channel = "in_person", stance = { "neutral", "positive" } },
                lines = {
                    "Hey there - always glad to meet someone decent out here.",
                    "Come on over. Nice to talk to a living person for a change.",
                    "Afternoon. Take a breather if you need one.",
                },
            },
            {
                id = "core_open_warm_ip",
                when = { channel = "in_person", stance = "positive" },
                lines = {
                    "Good to see you again. How's the road treating you?",
                    "Hey, glad you made it back in one piece.",
                    "Always good seeing a familiar face.",
                    "You alright out there? Good to catch you.",
                },
            },
            {
                id = "core_open_guarded_ip",
                when = { traits = { "Guarded" }, channel = "in_person" },
                lines = {
                    "Hold up right there. What's this about?",
                    "Keep your hands where I can see them. Talk.",
                    "Slow down. Don't get closer than you have to.",
                },
            },
            {
                id = "core_open_hostile_ip",
                when = { channel = "in_person", stance = "negative" },
                lines = {
                    "Make it quick. I'm not in the mood.",
                    "Say what you came to say and move on.",
                    "Don't linger. What do you want?",
                },
            },
            {
                id = "core_open_radio_warm",
                when = { channel = "radio", stance = "positive" },
                lines = {
                    "Reading you loud and clear. Good to hear your voice.",
                    "Copy that - glad you're still on the air.",
                    "Signal's solid. Go ahead, friend.",
                },
            },
            {
                id = "core_open_radio_hostile",
                when = { channel = "radio", stance = "negative" },
                lines = {
                    "Keep it short - air's busy.",
                    "State your business and clear the frequency.",
                    "You're on my channel. Make it quick.",
                },
            },
            {
                id = "core_open_radio_default",
                tier = "fallback",
                when = { channel = "radio" },
                lines = {
                    "Copy, you're coming through. Go ahead.",
                    "Signal's holding. What's on your mind?",
                    "I read you. Over.",
                },
            },
            {
                id = "core_open_default",
                tier = "fallback",
                lines = {
                    "Hey. Everything quiet your way?",
                    "You passing through, or looking for something?",
                    "Hold up - need something?",
                    "Didn't expect company. Go ahead.",
                },
            },
        },

        ["actor.opening.resume"] = {
            {
                id = "core_resume_warm",
                when = { stance = "positive" },
                lines = {
                    "Back with me? Go ahead.",
                    "Good to have you back. What else?",
                    "Sorted over there?",
                },
            },
            {
                id = "core_resume_hostile",
                when = { stance = "negative" },
                lines = {
                    "What now?",
                    "You done wasting my time?",
                    "Still here?",
                },
            },
            {
                id = "core_resume_default",
                tier = "fallback",
                lines = {
                    "Finished talking to them?",
                    "Back again. Anything else?",
                    "Done over there?",
                },
            },
        },
    },

    chains = {
        ["actor.opening"] = {
            maxClauses = 2,
            steps = {
                { id = "lead", pool = "actor.opening.lead" },
                {
                    id = "env",
                    pool = "actor.context.hook",
                    after = "lead",
                    when = { hasEnvHook = true, stance = { "neutral", "positive" } },
                    chance = 30,
                    marksEnvHook = true,
                },
            },
        },
        ["actor.resume"] = {
            maxClauses = 1,
            steps = {
                { id = "resume", pool = "actor.opening.resume" },
            },
        },
    },
})
