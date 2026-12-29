-- Closed 5-act conflict-repair dialogue pools (DEESCALATE, WHY_MAD, HOW_TO_FIX,
-- PEACE_OFFERING, and anti-apology-spam pushback).
-- Self-registering pure-data Lua Dialogue pack (EN-only, pure ASCII '-', 1993 Knox Country voice).

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

if Dialogue and type(Dialogue.RegisterKnownWhenKeys) == "function" then
    Dialogue.RegisterKnownWhenKeys({
        "hasGrievance",
        "remedyKind",
    })
end

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["social.act.deescalate"] = {
            {
                id = "deescalate_radio",
                tier = "override",
                when = { channel = "radio" },
                lines = {
                    "Good. Clear the band and cool off.",
                    "Smart move. Stay off this frequency until you settle down.",
                },
            },
            {
                id = "deescalate_rough",
                when = { profanityStyle = "rough" },
                lines = {
                    "Smartest thing you've said all day. Keep walking.",
                    "Yeah, back off before I change my mind.",
                },
            },
            {
                id = "deescalate_timid",
                when = { personalityBravery = "low" },
                lines = {
                    "Good... please just step back and give me some air.",
                    "Okay - thank you. Just leave me alone for a bit.",
                },
            },
            {
                id = "deescalate_tactical",
                when = { voiceRegister = "tactical" },
                lines = {
                    "Good call. Give me space and we'll see where we stand later.",
                    "Smart move. Step back and let things cool off.",
                },
            },
            {
                id = "deescalate_default",
                tier = "fallback",
                lines = {
                    "Good call. Give me some space.",
                    "Alright - walk off and let things cool down.",
                },
            },
        },

        ["social.act.why_mad"] = {
            {
                id = "why_mad_unforgivable",
                tier = "override",
                when = { topic = "apology_unforgivable" },
                lines = {
                    "You killed one of mine. Don't pretend you don't know why.",
                    "Blood like that doesn't wash off. You know damn well why.",
                },
            },
            {
                id = "why_mad_with_count",
                when = { hasGrievance = true, requiresTokens = { "gist.offense_ref", "gist.offense_count_phrase" } },
                lines = {
                    "Are you serious? Because of {gist.offense_ref} - {gist.offense_count_phrase}.",
                    "Don't play dumb - because of {gist.offense_ref}, {gist.offense_count_phrase}.",
                },
            },
            {
                id = "why_mad_with_ref_voc",
                when = { hasGrievance = true, requiresTokens = { "gist.offense_ref", "listener.vocative" } },
                lines = {
                    "You're really asking, {listener.vocative}? Because of {gist.offense_ref}.",
                    "Think back, {listener.vocative} - it's because of {gist.offense_ref}.",
                },
            },
            {
                id = "why_mad_with_ref",
                when = { hasGrievance = true, requiresTokens = { "gist.offense_ref" } },
                lines = {
                    "Because of {gist.offense_ref}. Don't act like you forgot.",
                    "You really forgot {gist.offense_ref}? That's why.",
                },
            },
            {
                id = "why_mad_no_grievance",
                when = { hasGrievance = false },
                lines = {
                    "We're fine - what are you talking about?",
                    "I'm not mad at you. Everything's square between us.",
                },
            },
            {
                id = "why_mad_default",
                tier = "fallback",
                lines = {
                    "Think back to how you talked to me earlier and you'll have your answer.",
                    "We're not exactly on good terms after what you pulled earlier.",
                },
            },
        },

        ["social.act.how_to_fix"] = {
            {
                id = "how_to_fix_unforgivable",
                tier = "override",
                when = { remedyKind = "unforgivable" },
                lines = {
                    "You don't. Some lines don't uncross.",
                    "There's no fixing what you did. Stay away from me.",
                },
            },
            {
                id = "how_to_fix_none",
                when = { remedyKind = "none" },
                lines = {
                    "Nothing to fix - we're square.",
                    "We're alright. Don't sweat it.",
                },
            },
            {
                id = "how_to_fix_peace_radio",
                tier = "override",
                when = { channel = "radio", remedyKind = "peace_offering" },
                lines = {
                    "Talk's cheap on a radio. Show up in person with something useful or prove yourself first.",
                    "Can't square that over static - bring a peace offering in person if you mean it.",
                },
            },
            {
                id = "how_to_fix_peace",
                when = { remedyKind = "peace_offering" },
                lines = {
                    "Words aren't enough right now. Bring a peace offering or pull your weight and prove you mean it.",
                    "Start by backing off, then bring something useful to show you're serious.",
                },
            },
            {
                id = "how_to_fix_specific_apology",
                when = { remedyKind = "specific_apology" },
                lines = {
                    "Own what you did straight up - none of that half-hearted sorry talk - and we can move past it.",
                    "Give me a straight apology for what you actually pulled, and keep it civil.",
                },
            },
            {
                id = "how_to_fix_give_space",
                when = { remedyKind = "give_space" },
                lines = {
                    "Back off, give me some space to cool off, and watch how you talk next time.",
                    "Give me some breathing room and keep it civil next time we talk.",
                },
            },
            {
                id = "how_to_fix_default",
                tier = "fallback",
                lines = {
                    "Give me some space, own what you did, and prove it with how you act next.",
                },
            },
        },

        ["social.act.peace_offering"] = {
            {
                id = "peace_offering_radio",
                tier = "override",
                when = { channel = "radio" },
                lines = {
                    "Can't pass supplies through a radio. Bring it in person if you mean it.",
                    "Nice thought, but I can't take a truce over static. Bring it face to face.",
                },
            },
            {
                id = "peace_offering_unforgivable",
                tier = "override",
                when = { topic = "apology_unforgivable" },
                lines = {
                    "Keep your stuff. Nothing you're carrying buys back blood.",
                },
            },
            {
                id = "peace_offering_in_person",
                when = { channel = "in_person" },
                lines = {
                    "Alright - show me what you've got.",
                    "Fine. Let's see what you're offering.",
                },
            },
            {
                id = "peace_offering_default",
                tier = "fallback",
                lines = {
                    "Let's see what you brought.",
                },
            },
        },

        ["social.act.apologize"] = {
            {
                id = "apologize_spam",
                tier = "override",
                when = { topic = "apology_spam" },
                lines = {
                    "Quit throwing sorry at me every five seconds - show me by backing off and acting right.",
                    "Saying sorry back-to-back doesn't buy anything. Give it a rest and prove it.",
                },
            },
        },
    },
})

return true
