-- Pure-data Lua Dialogue packs for EXPRESS_LOVE and MISS_YOU (PsychopatzCore).
-- Pure ASCII (-), 1993 Knox Country voice, canonical 12-feeling & bond predicates.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["social.act.express_love"] = {
            {
                id = "love_estranged",
                when = { isEstranged = true },
                lines = {
                    "Don't throw that word around after everything that happened between us.",
                    "Little late to be saying that now, don't you think?",
                },
            },
            {
                id = "love_hostile_aversive",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Save it. We're nowhere near that kind of terms.",
                    "Yeah, right. Don't waste your breath trying to sweet-talk me.",
                },
            },
            {
                id = "love_radio_lover",
                when = { channel = "radio", bondClass = "lover" },
                lines = {
                    "Love you too, hon. Keep your head down and get back to me.",
                    "Love you too. Watch the corners and stay off the open roads, alright?",
                },
            },
            {
                id = "love_radio_family",
                when = { channel = "radio", bondClass = "family" },
                lines = {
                    "Love you too. Don't take any stupid risks out there, hear me?",
                    "Love you too, kiddo. Keep your radio on and come back safe.",
                },
            },
            {
                id = "love_radio_default",
                when = { channel = "radio" },
                lines = {
                    "Good hearing your voice on the band. Stay safe out there.",
                    "Appreciate that. Keep breathing and keep the channel clear.",
                },
            },
            {
                id = "love_spouse_strong",
                when = { bondClass = "lover", feeling = "flirty" },
                lines = {
                    "I love you too. Only thing keeping me sane in this mess.",
                    "Love you too - more than you know. Don't you dare go dying on me.",
                },
            },
            {
                id = "love_lover_warm",
                when = { bondClass = "lover" },
                lines = {
                    "I love you too. Come hell or high water, we're sticking together.",
                    "Love you too, hon. Always.",
                },
            },
            {
                id = "love_family_parent",
                when = { bondClass = "family", bondKind = { "mother", "father" } },
                lines = {
                    "I love you too, sweetheart. Just stay close and stay sharp.",
                    "Love you too. You know I'm always going to look out for you.",
                },
            },
            {
                id = "love_family_sibling",
                when = { bondClass = "family", bondKind = { "brother", "sister" } },
                lines = {
                    "Heh - love you too. Don't get all sappy on me now.",
                    "Love you too. Still got your back no matter what.",
                },
            },
            {
                id = "love_family_default",
                when = { bondClass = "family" },
                lines = {
                    "Love you too. Family's all we've got left out here.",
                    "I love you too. Glad we're still standing side by side.",
                },
            },
            {
                id = "love_friend_warm",
                when = { bondClass = "friend" },
                lines = {
                    "Heh - right back at you. Wouldn't want anybody else watching my six.",
                    "Means a lot, pal. You're like family to me out here.",
                },
            },
            {
                id = "love_stranger_suspicious",
                when = { feeling = "suspicious" },
                lines = {
                    "Whoa - easy there. We barely know each other.",
                    "Uh... alright? You hit your head or something?",
                },
            },
            {
                id = "love_default",
                tier = "fallback",
                lines = {
                    "Appreciate you saying that. Nice to hear something human out here.",
                    "Heh - glad we're on the same side.",
                },
            },
        },

        ["social.act.miss_you"] = {
            {
                id = "miss_aversive",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Can't say I felt the same way. What do you want?",
                    "Save the warm welcome - let's just keep it business.",
                },
            },
            {
                id = "miss_radio_close",
                when = { channel = "radio", bondClass = { "lover", "family" } },
                lines = {
                    "Missed you too. Hurry up and get back here in one piece.",
                    "Feels like forever since we talked. Stay safe till you're back.",
                },
            },
            {
                id = "miss_lover",
                when = { bondClass = "lover" },
                lines = {
                    "Missed you like crazy. Every hour you were gone felt like a week.",
                    "God, I'm glad you're back. Thought I was going to lose my mind waiting.",
                },
            },
            {
                id = "miss_family",
                when = { bondClass = "family" },
                lines = {
                    "Missed you too. Don't scare me like that again, alright?",
                    "Thank God you're back in one piece. Missed having you around.",
                },
            },
            {
                id = "miss_friend",
                when = { bondClass = "friend" },
                lines = {
                    "Good having you back. Camp's too quiet without you around.",
                    "Missed you too, pal. Glad you made it back breathing.",
                },
            },
            {
                id = "miss_suspicious",
                when = { feeling = "suspicious" },
                lines = {
                    "Do I know you that well? Either way, I'm still kicking.",
                    "Alright... glad to be upright, I guess.",
                },
            },
            {
                id = "miss_default",
                tier = "fallback",
                lines = {
                    "Good to see a familiar face still upright.",
                    "Glad we both made it through another stretch.",
                },
            },
        },
    },
})

return true
