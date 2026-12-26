-- Core Social Inquiry / Word-of-Mouth fallback pools.
-- Self-registering Lua Dialogue pack; pure ASCII 1993 Knox Country voice.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["core.social_inquiry.guarded"] = {
            {
                id = "csi_guard_hostile",
                when = { stance = "hostile" },
                lines = {
                    "You've got some nerve asking about my people. Back off.",
                    "Not a word about my crew. Move along.",
                },
            },
            {
                id = "csi_guard_def",
                tier = "fallback",
                lines = {
                    "I don't talk about my people with folks I barely know.",
                    "Easy there - I keep my crew's names to myself until I know who I'm dealing with.",
                },
            },
        },
        ["core.social_inquiry.solo"] = {
            {
                id = "csi_solo_warm",
                when = { stance = { "friendly", "allied", "warm" } },
                lines = {
                    "Just me out here right now. Lighter on the road that way.",
                    "Running solo these days, friend. Nobody else watching my back.",
                },
            },
            {
                id = "csi_solo_def",
                tier = "fallback",
                lines = {
                    "It's just me out here. Nobody else watching my back.",
                    "Travel solo. Fewer mouths to feed, fewer people to lose.",
                },
            },
        },
        ["core.social_inquiry.unknown_peer"] = {
            {
                id = "csi_unk_def",
                tier = "fallback",
                lines = {
                    "Can't say I know who you're talking about.",
                    "Doesn't ring a bell. You sure they're with my bunch?",
                },
            },
        },
    },
})
