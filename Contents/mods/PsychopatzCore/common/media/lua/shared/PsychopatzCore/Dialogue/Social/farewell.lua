-- Unified farewell / goodbye dialogue pack for PsychopatzCore.
-- Shared across Player <-> NPC, NPC <-> NPC, and adopter mods.
-- Self-registering pure data pack (Kahlua2-safe Lua 5.1, domain-neutral).

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["actor.farewell.player"] = {
            {
                id = "core_fw_p_warm",
                when = { stance = "positive" },
                lines = {
                    "Take care out there.",
                    "Catch you later.",
                    "Stay safe until next time.",
                },
            },
            {
                id = "core_fw_p_hostile",
                when = { stance = "negative" },
                lines = {
                    "We're done here.",
                    "I'm heading out.",
                    "Forget it.",
                },
            },
            {
                id = "core_fw_p_default",
                tier = "fallback",
                lines = {
                    "That's all for now.",
                    "Stay safe.",
                    "See you around.",
                },
            },
        },

        ["actor.farewell.npc"] = {
            {
                id = "core_fw_n_forthcoming",
                when = { traits = { "Forthcoming" }, stance = { "neutral", "positive" } },
                lines = {
                    "Anytime you need a word, you know where to find me. Stay safe!",
                    "Good talking with you. Watch the roads out there.",
                },
            },
            {
                id = "core_fw_n_warm_radio",
                when = { channel = "radio", stance = "positive" },
                lines = {
                    "Copy that - stay alive out there. Signing off.",
                    "Good catching up. Catch you on the next sweep, out.",
                },
            },
            {
                id = "core_fw_n_warm",
                when = { stance = "positive" },
                lines = {
                    "Stay safe out there. Always good talking.",
                    "You too. Stop by anytime.",
                    "Watch your back on the road. See you around.",
                },
            },
            {
                id = "core_fw_n_hostile_radio",
                when = { channel = "radio", stance = "negative" },
                lines = {
                    "Channel clear. Out.",
                    "Finally. Signing off.",
                },
            },
            {
                id = "core_fw_n_hostile",
                when = { stance = "negative" },
                lines = {
                    "Right. Keep moving.",
                    "Watch yourself out there.",
                    "Get going then.",
                },
            },
            {
                id = "core_fw_n_radio_default",
                tier = "fallback",
                when = { channel = "radio" },
                lines = {
                    "Copy, out.",
                    "Safe travels. Clearing the channel.",
                    "Stay sharp out there. Over and out.",
                },
            },
            {
                id = "core_fw_n_default",
                tier = "fallback",
                lines = {
                    "Stay safe.",
                    "Safe travels.",
                    "Take it easy out there.",
                    "Keep your eyes open.",
                },
            },
        },
    },

    chains = {
        ["actor.farewell"] = {
            maxClauses = 2,
            steps = {
                { id = "bye", pool = "actor.farewell.npc" },
                {
                    id = "env",
                    pool = "actor.context.hook",
                    after = "bye",
                    when = { hasEnvHook = true, stance = { "neutral", "positive" } },
                    chance = 20,
                    marksEnvHook = true,
                },
            },
        },
    },
})
