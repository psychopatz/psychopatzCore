-- Core epistemic knowledge & gossip response pools (honest token gating via
-- requiresTokens so unknown names never leak). Self-registering Lua Dialogue pack.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["question.activity.dataset.keep_moving"] = {
            {
                id = "qact_move_guarded",
                when = { feelingFamily = "aversive" },
                lines = {
                    "We need to keep moving. Sitting still will get us killed.",
                    "Keep moving.",
                },
            },
            {
                id = "qact_move_afraid",
                when = { feeling = "afraid" },
                lines = {
                    "Let's move now - I don't like staying pinned down in one spot!",
                },
            },
            {
                id = "qact_move_warm",
                when = { feelingFamily = "positive" },
                lines = {
                    "Let's keep moving together. We'll find somewhere safe.",
                    "Better if we stick together and stay ahead of them.",
                },
            },
            {
                id = "qact_move_default",
                tier = "fallback",
                lines = {
                    "We should keep moving. Not safe to linger.",
                    "Stay light and keep walking - standing still draws trouble.",
                },
            },
        },

        ["question.activity.fishing"] = {
            {
                id = "qact_fish_guarded",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Fishing leaves you exposed by the water. Watch your back.",
                },
            },
            {
                id = "qact_fish_warm",
                when = { feelingFamily = "positive" },
                lines = {
                    "Fishing by the water sounds peaceful right now.",
                    "Fresh fish beats canned food any day of the week.",
                },
            },
            {
                id = "qact_fish_default",
                tier = "fallback",
                lines = {
                    "Fishing's a solid way to pull fresh food.",
                    "Quiet work, as long as you keep an ear on the banks.",
                },
            },
        },

        ["question.knowledge.known"] = {
            {
                id = "qknow_yes_guarded",
                when = { feelingFamily = "aversive", requiresTokens = { "target.name" } },
                lines = { "I know enough about {target.name}." },
            },
            {
                id = "qknow_yes_default",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = {
                    "I know about {target.name}.",
                    "Yeah, I've heard of {target.name}.",
                },
            },
        },

        ["question.knowledge.unknown"] = {
            {
                id = "qknow_no_guarded",
                when = { feelingFamily = "aversive" },
                lines = { "Don't know anything about that.", "Not my problem." },
            },
            {
                id = "qknow_no_warm",
                when = { feelingFamily = "positive" },
                lines = { "Wish I knew, honestly, but nothing solid comes to mind." },
            },
            {
                id = "qknow_no_default",
                tier = "fallback",
                lines = {
                    "I don't have reliable info on that.",
                    "Can't help you there - haven't heard anything solid.",
                },
            },
        },

        ["gossip.unknown"] = {
            {
                id = "gossip_no_bond_warm",
                when = { stance = "positive", requiresTokens = { "listener.name" } },
                lines = { "{listener.name}, I haven't heard any news lately, sorry." },
            },
            {
                id = "gossip_no_bond_neg",
                when = { stance = "negative", requiresTokens = { "listener.name" } },
                lines = { "{listener.name}, nothing worth sharing." },
            },
            {
                id = "gossip_no_bond_default",
                when = { requiresTokens = { "listener.name" } },
                lines = { "{listener.name}, haven't caught any news lately." },
            },
            {
                id = "gossip_no_neg",
                when = { feelingFamily = "aversive" },
                lines = { "Don't have anything to share.", "No news." },
            },
            {
                id = "gossip_no_warm",
                when = { feelingFamily = "positive" },
                lines = { "Haven't heard any news lately, sorry." },
            },
            {
                id = "gossip_no_default",
                tier = "fallback",
                lines = { "I haven't heard any news lately.", "Quiet on my end." },
            },
        },

        ["question.identity"] = {
            {
                id = "qid_guarded",
                when = { feelingFamily = "aversive" },
                lines = { "Who's asking? Names can be dangerous out here." },
            },
            {
                id = "qid_default",
                tier = "fallback",
                lines = {
                    "I keep my name to myself until I know someone better. What should I call you?",
                    "Let's get to know each other first. What do folks call you?",
                },
            },
        },

        ["question.identity.known"] = {
            {
                id = "qid_known_warm",
                when = { feelingFamily = "positive", requiresTokens = { "speaker.name" } },
                lines = { "I'm {speaker.name}. Good to see you again." },
            },
            {
                id = "qid_known_guarded",
                when = { feelingFamily = "aversive", requiresTokens = { "speaker.name" } },
                lines = { "I'm {speaker.name}. You should already know that." },
            },
            {
                id = "qid_known_default",
                tier = "fallback",
                when = { requiresTokens = { "speaker.name" } },
                lines = { "I'm {speaker.name}. We already know each other." },
            },
        },
    },
})
