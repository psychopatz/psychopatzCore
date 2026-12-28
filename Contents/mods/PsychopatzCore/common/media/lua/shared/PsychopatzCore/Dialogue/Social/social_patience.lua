-- World-perspective exhausted-patience small-talk refusal pool for PsychopatzCore.
-- Shared across Player <-> NPC, ProjectHoomans, and DynamicTrading.
-- Self-registering pure data pack (Kahlua2-safe Lua 5.1, pure ASCII '-').

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["social.patience.exhausted"] = {
            {
                id = "core_pat_ex_injured",
                when = { injured = true },
                lines = {
                    "I'm bleeding out here - save the small talk for when I'm patched up.",
                    "Can't chat right now. Unless you're fixing this wound, let's leave it.",
                },
            },
            {
                id = "core_pat_ex_raining",
                when = { raining = true },
                lines = {
                    "Look, I'm drenched and done chatting. Come back when this rain lets up.",
                    "Too wet to stand around talking. Unless it's urgent, we're done for now.",
                },
            },
            {
                id = "core_pat_ex_snowing",
                when = { snowing = true },
                lines = {
                    "My hands are numb out here - save the chatter for indoors.",
                    "Freezing in this snow. Give me a break unless you need something real.",
                },
            },
            {
                id = "core_pat_ex_cold",
                when = { cold = true },
                lines = {
                    "Too cold to stand here shooting the breeze. Catch me later.",
                    "Let's warm up before we talk more - I'm done chatting for now.",
                },
            },
            {
                id = "core_pat_ex_guard",
                when = { role = "guard" },
                lines = {
                    "I'm on watch here. Unless it's an order or a threat, let me keep my eyes up.",
                    "Still pulling guard duty - save the small talk for my break.",
                },
            },
            {
                id = "core_pat_ex_lover",
                when = { bondClass = "lover" },
                lines = {
                    "Hey, love - I'm wiped out right now. Let's talk more in a bit, okay?",
                    "I love talking with you, but I need a breather right now.",
                },
            },
            {
                id = "core_pat_ex_family",
                when = { bondClass = "family" },
                lines = {
                    "Give me a little quiet, okay? We can catch up later.",
                    "I'm worn thin right now - let's pick this up when things settle.",
                },
            },
            {
                id = "core_pat_ex_rough",
                when = { voiceRegister = "rough" },
                lines = {
                    "Enough jawing. If you don't have business, move along.",
                    "I'm done running my mouth. Come back when it matters.",
                },
            },
            {
                id = "core_pat_ex_radio",
                when = { channel = "radio" },
                lines = {
                    "Battery's not free - keeping the channel clear unless it's urgent. Out.",
                    "Save the small talk for in person. Clearing frequency, out.",
                },
            },
            {
                id = "core_pat_ex_default",
                tier = "fallback",
                lines = {
                    "I've got a lot on my plate - let's pick up the chatting later.",
                    "Need a minute to focus right now. Let me know if it's urgent.",
                    "All talked out for the moment. Catch me later.",
                },
            },
        },
    },
})
