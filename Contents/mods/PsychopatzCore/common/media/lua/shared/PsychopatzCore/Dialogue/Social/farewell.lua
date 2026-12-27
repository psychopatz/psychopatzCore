-- Unified farewell / goodbye dialogue pack for PsychopatzCore.
-- Shared across Player <-> NPC, NPC <-> NPC, ProjectHoomans, and DynamicTrading.
-- Self-registering pure data pack (Kahlua2-safe Lua 5.1, domain-neutral).

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["actor.farewell.player"] = {
            {
                id = "core_fw_p_follow",
                when = { activity = "following", isCompanion = true },
                lines = {
                    "Alright, stay right behind me.",
                    "Let's keep moving.",
                    "Good. Stick close.",
                },
            },
            {
                id = "core_fw_p_lover",
                when = { relBond = { "lover", "spouse" } },
                lines = {
                    "Stay close and stay safe, okay?",
                    "I'll catch up with you in a bit, love.",
                },
            },
            {
                id = "core_fw_p_family",
                when = { bondClass = "family", isEstranged = false },
                lines = {
                    "Take care of yourself. I'll check back in soon.",
                    "Stay safe, okay? Catch you in a bit.",
                },
            },
            {
                id = "core_fw_p_estranged",
                when = { bondClass = "family", isEstranged = true },
                lines = {
                    "That's all I came to say.",
                    "We're done here for now.",
                },
            },
            {
                id = "core_fw_p_grateful",
                when = { feeling = "grateful" },
                lines = {
                    "Thanks again for everything. Stay safe out there.",
                    "Appreciate you - I'll catch up with you soon.",
                },
            },
            {
                id = "core_fw_p_angry",
                when = { feeling = "angry" },
                lines = {
                    "I've heard enough. I'm walking away.",
                    "Save your breath - we're through talking.",
                },
            },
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
                id = "core_fw_n_follow_lover",
                when = { activity = "following", relBond = { "lover", "spouse" }, channel = "in_person" },
                lines = {
                    "Right behind you, love. Lead the way.",
                    "Not going anywhere without you. Let's move.",
                },
            },
            {
                id = "core_fw_n_follow_family",
                when = { activity = "following", bondClass = "family", isEstranged = false, channel = "in_person" },
                lines = {
                    "Right on your heels. Lead the way.",
                    "I've got your back. Let's keep moving.",
                },
            },
            {
                id = "core_fw_n_follow_member",
                when = { activity = "following", isCompanion = true, channel = "in_person" },
                lines = {
                    "Got it. Right behind you.",
                    "Lead the way - I'm on your six.",
                    "Copy that. Moving when you move.",
                },
            },
            {
                id = "core_fw_n_estranged",
                when = { bondClass = "family", isEstranged = true },
                lines = {
                    "Yeah. Don't get yourself killed.",
                    "Go on then.",
                },
            },
            {
                id = "core_fw_n_nemesis",
                when = { relBond = "nemesis" },
                lines = {
                    "Walk away while you still can.",
                    "Next time won't end in talk.",
                },
            },
            {
                id = "core_fw_n_lover",
                when = { relBond = { "lover", "spouse" } },
                lines = {
                    "Come back to me in one piece, okay?",
                    "Watch yourself out there. I'll be waiting.",
                },
            },
            {
                id = "core_fw_n_family",
                when = { bondClass = "family", isEstranged = false },
                lines = {
                    "Don't do anything reckless. See you soon.",
                    "Stay safe, alright? Call out if you need me.",
                },
            },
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
                id = "core_fw_n_feeling_flirty",
                when = { feeling = "flirty", channel = "in_person" },
                lines = {
                    "Don't stay away too long - I'll be watching the road for you.",
                    "Try not to break any hearts while you're out there, alright?",
                },
            },
            {
                id = "core_fw_n_feeling_grateful",
                when = { feeling = "grateful", channel = "in_person" },
                lines = {
                    "Seriously, thank you again. Watch your back out there.",
                    "Won't forget what you did - come find me anytime you need a hand.",
                },
            },
            {
                id = "core_fw_n_feeling_sad",
                when = { feeling = "sad", channel = "in_person" },
                lines = {
                    "Yeah... take care of yourself. Too many folks not making it back lately.",
                    "Alright... stay safe out there, okay?",
                },
            },
            {
                id = "core_fw_n_feeling_afraid",
                when = { feeling = "afraid", channel = "in_person" },
                lines = {
                    "Keep low and move fast - I don't like how quiet it's getting.",
                    "Stay out of sight out there, alright? Watch the shadows.",
                },
            },
            {
                id = "core_fw_n_feeling_angry",
                when = { feeling = "angry", channel = "in_person" },
                lines = {
                    "Yeah, go on - probably better if we don't talk for a while.",
                    "Good riddance. Keep walking.",
                },
            },
            {
                id = "core_fw_n_feeling_suspicious",
                when = { feeling = "suspicious", channel = "in_person" },
                lines = {
                    "Alright. Keep your hands visible on the way out.",
                    "I'll be watching the treeline - move along.",
                },
            },
            {
                id = "core_fw_n_vreg_rough",
                when = { voiceRegister = "rough", channel = "in_person" },
                lines = {
                    "Don't get bit out there.",
                    "Keep your head down and your gun loaded.",
                },
            },
            {
                id = "core_fw_n_vreg_tactical",
                when = { voiceRegister = "tactical", channel = "in_person" },
                lines = {
                    "Stay frosty. Check your corners.",
                    "Move quiet, stay alive.",
                },
            },
            {
                id = "core_fw_n_vreg_warm",
                when = { voiceRegister = "warm", channel = "in_person" },
                lines = {
                    "Take good care of yourself out there, alright?",
                    "Hope the road's kind to you. Stay safe.",
                },
            },
            {
                id = "core_fw_n_verb_terse",
                when = { verbosity = "terse", channel = "in_person" },
                lines = {
                    "Watch yourself.",
                    "Later.",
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
