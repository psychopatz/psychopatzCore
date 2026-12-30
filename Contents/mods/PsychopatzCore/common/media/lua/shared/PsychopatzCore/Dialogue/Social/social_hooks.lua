-- Personality-voiced Conversational Memory Hook pools (`social.hook.*`, E7A).
-- Replaces static MEMORY_TEMPLATES prose inside PsychopatzConvoHooks.lua.
-- Self-registering pure-data Lua Dialogue pack (EN-only, pure ASCII '-', 1993 Knox Country voice).
-- Hydrated by EpistemicReference ({listener.vocative}) + SurfaceLexicon (<= 3 {lex.*} tokens/line).

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["social.hook.medical_aid"] = {
            {
                id = "hook_med_warm",
                when = { voiceRegister = "warm", requiresTokens = { "listener.vocative" } },
                lines = {
                    "Still owe you big for patching me up back there, {listener.vocative}.",
                    "Haven't forgotten you stopping to wrap that wound for me, {listener.vocative}.",
                },
            },
            {
                id = "hook_med_rough",
                when = { voiceRegister = "rough" },
                lines = {
                    "You kept me from bleeding out back there. Ain't the type to forget a debt.",
                    "Still owe you one for stitching me up. Good work back there.",
                },
            },
            {
                id = "hook_med_tactical",
                when = { voiceRegister = "tactical" },
                lines = {
                    "Solid field work patching me up earlier. Kept me in the fight.",
                    "You stabilized me when it counted. That buys real trust.",
                },
            },
            {
                id = "hook_med_default",
                tier = "fallback",
                lines = {
                    "Still owe you for patching me up back there.",
                    "Appreciate you stepping in with bandages when I caught that hit.",
                },
            },
        },

        ["social.hook.saved"] = {
            {
                id = "hook_saved_warm",
                when = { voiceRegister = "warm", requiresTokens = { "listener.vocative" } },
                lines = {
                    "Still haven't forgotten you pulling me out of the fire, {listener.vocative}.",
                    "If you hadn't jumped in back there, {listener.vocative}, I wouldn't be standing here.",
                },
            },
            {
                id = "hook_saved_rough",
                when = { voiceRegister = "rough" },
                lines = {
                    "You hauled my ass out of a tight corner earlier. You're alright by me.",
                    "Not many folks step into the meat grinder for somebody else. Respect.",
                },
            },
            {
                id = "hook_saved_default",
                tier = "fallback",
                lines = {
                    "Still haven't forgotten you pulling my skin out of the fire.",
                    "You had my back when things went sideways. Won't forget it.",
                },
            },
        },

        ["social.hook.gift"] = {
            {
                id = "hook_gift_mercantile",
                when = { voiceRegister = "mercantile" },
                lines = {
                    "Those supplies you handed over earlier stretched my pack a long way.",
                    "Still appreciate the gear you passed over - real currency these days.",
                },
            },
            {
                id = "hook_gift_warm",
                when = { voiceRegister = "warm" },
                lines = {
                    "Still grateful for the supplies you shared earlier - really helped.",
                    "Kind of you to part with that gear earlier. Doesn't go unnoticed.",
                },
            },
            {
                id = "hook_gift_default",
                tier = "fallback",
                lines = {
                    "Still appreciate the supplies you handed over earlier.",
                    "Good gear's scarce out here - thanks again for sharing earlier.",
                },
            },
        },

        ["social.hook.fair_trade"] = {
            {
                id = "hook_trade_mercantile",
                when = { voiceRegister = "mercantile" },
                lines = {
                    "Appreciate you dealing straight on that last trade - rare out here.",
                    "Clean handshake on our last swap. Anytime you need goods, let's talk.",
                },
            },
            {
                id = "hook_trade_default",
                tier = "fallback",
                lines = {
                    "Appreciate you dealing straight on that last trade.",
                    "Good doing fair business with you last time.",
                },
            },
        },

        ["social.hook.caravan_upgrade"] = {
            {
                id = "hook_upgrade_mercantile",
                when = { voiceRegister = "mercantile" },
                lines = {
                    "That carry gear you traded me has been pulling its weight every mile since.",
                    "Still getting good mileage out of the pack upgrade you passed my way.",
                },
            },
            {
                id = "hook_upgrade_warm",
                when = { voiceRegister = "warm" },
                lines = {
                    "Still grateful for that sturdy pack upgrade you let go of - made the road a lot easier.",
                    "That gear upgrade you traded me has been a real lifesaver on long hauls.",
                },
            },
            {
                id = "hook_upgrade_default",
                tier = "fallback",
                lines = {
                    "That gear upgrade you traded me has been pulling its weight on the road.",
                    "Still getting steady use out of that pack upgrade from our last deal.",
                },
            },
        },

        ["social.hook.threat"] = {
            {
                id = "hook_threat_rough",
                when = { voiceRegister = "rough" },
                lines = {
                    "You ran your mouth and threatened me last time. Keep your hands where I see 'em.",
                    "Try pulling that tough-guy routine on me again and we're gonna have a real problem.",
                },
            },
            {
                id = "hook_threat_tactical",
                when = { voiceRegister = "tactical" },
                lines = {
                    "Last time we spoke you made a threat. Keep your hands visible and keep it brief.",
                    "I haven't forgotten that threat. State your business and stay back.",
                },
            },
            {
                id = "hook_threat_default",
                tier = "fallback",
                lines = {
                    "Last time we talked you threatened me. Keep your hands visible and keep it short.",
                    "Don't think I forgot you threatening me earlier. Say what you want fast.",
                },
            },
        },

        ["social.hook.insult"] = {
            {
                id = "hook_insult_rough",
                when = { voiceRegister = "rough" },
                lines = {
                    "Still remember that smart mouth you had earlier. Watch yourself.",
                    "Hope you brought better manners than last time, or walk on.",
                },
            },
            {
                id = "hook_insult_warm",
                when = { voiceRegister = "warm" },
                lines = {
                    "You spoke pretty rough to me last time - I'd appreciate a little decency today.",
                    "Still stung by how you talked to me earlier. Let's keep it civil.",
                },
            },
            {
                id = "hook_insult_default",
                tier = "fallback",
                lines = {
                    "Still remember that mouth you had on you last time. Watch your tone.",
                    "Haven't forgotten how you talked to me earlier. Keep it respectful.",
                },
            },
        },

        ["social.hook.ripoff"] = {
            {
                id = "hook_ripoff_mercantile",
                when = { voiceRegister = "mercantile" },
                lines = {
                    "You tried to short-change me last deal - prices stay firm until you prove otherwise.",
                    "Burn me once on a swap, shame on you. Keep your hands honest today.",
                },
            },
            {
                id = "hook_ripoff_default",
                tier = "fallback",
                lines = {
                    "You tried to burn me on that last deal - don't expect any favors today.",
                    "Still remember you trying to stiff me last time. Keep it square.",
                },
            },
        },

        ["social.hook.vouch"] = {
            {
                id = "hook_vouch_warm",
                when = { voiceRegister = "warm" },
                lines = {
                    "Heard a really good word about you from my people - glad to meet you.",
                    "My folks spoke well of you, and that goes a long way with me.",
                },
            },
            {
                id = "hook_vouch_default",
                tier = "fallback",
                lines = {
                    "Heard a good word about you from my people.",
                    "Folks I trust vouched for you - starts us off on the right foot.",
                },
            },
        },

        ["social.hook.affection_comfort"] = {
            {
                id = "hook_comfort_warm",
                when = { voiceRegister = "warm" },
                lines = {
                    "Still appreciate you taking a second to hold me steady back there.",
                    "Thanks again for sitting with me when things got heavy earlier.",
                },
            },
            {
                id = "hook_comfort_default",
                tier = "fallback",
                lines = {
                    "You kept me grounded back there - I haven't forgotten it.",
                    "Meant a lot having someone check on me when my head was spinning.",
                },
            },
        },

        ["social.hook.affection_reunion"] = {
            {
                id = "hook_reunion_warm",
                when = { voiceRegister = "warm" },
                lines = {
                    "Still glad you made it back in one piece earlier - had me worried sick.",
                    "Every time you walk back through that door safe, I can finally breathe again.",
                },
            },
            {
                id = "hook_reunion_default",
                tier = "fallback",
                lines = {
                    "Relieved to see you walking back here safe after that run.",
                    "Good having you back in one piece after that stretch out there.",
                },
            },
        },
    },
})

return true
