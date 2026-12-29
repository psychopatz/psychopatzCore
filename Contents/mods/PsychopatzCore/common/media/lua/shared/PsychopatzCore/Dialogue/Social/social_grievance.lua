-- Core grievance, vile_harassment, personality-gated 1993 profanity, and gist callback pools.
-- Self-registering pure-data Lua Dialogue pack (EN-only, pure ASCII '-', 1993 Knox Country voice).
-- Hard safety invariant: ZERO {slot.insult_term} tokens on vile_harassment or hate_speech.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

if Dialogue and type(Dialogue.RegisterKnownWhenKeys) == "function" then
    Dialogue.RegisterKnownWhenKeys({
        "insultKind",
        "insultSeverity",
        "insultMirrorable",
        "profanityStyle",
        "warmth",
        "verbosity",
    })
end

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["social.act.vile_harassment"] = {
            {
                id = "vile_radio",
                tier = "override",
                when = { channel = "radio" },
                lines = {
                    "What the hell is wrong with you? Stay off this frequency, you sick bastard. *click*",
                    "Don't bring that disgusting garbage onto my band. Channel dead. *click*",
                },
            },
            {
                id = "vile_timid_recoil_cutoff",
                tier = "override",
                when = { channel = "in_person", personalityBravery = "low", fed_up = true },
                lines = {
                    "Stop talking to me - stay the hell away from me! Leave me alone!",
                    "God, you're sick - don't come any closer, I'm getting out of here!",
                },
            },
            {
                id = "vile_timid_recoil",
                tier = "override",
                when = { channel = "in_person", personalityBravery = "low" },
                lines = {
                    "What the hell... stay back from me! Don't talk to me like that!",
                    "God, that's disgusting - leave me alone!",
                    "Don't come near me with that filth! Just get away!",
                },
            },
            {
                id = "vile_rough_strike2",
                tier = "override",
                when = { channel = "in_person", profanityStyle = "rough", fed_up = true, hostilityCount = { min = 2 } },
                lines = {
                    "Say that sick fucking garbage one more time and I'll put you in the dirt right here!",
                    "You're out of your goddamn mind - get your sick ass out of my sight before I drop you!",
                    "I'm done talking to a twisted piece of shit like you. Move before I make you!",
                },
            },
            {
                id = "vile_rough_strike1",
                when = { channel = "in_person", profanityStyle = "rough" },
                lines = {
                    "What the fuck is wrong with you? Keep that sick shit out of my face!",
                    "You've got a twisted damn mouth on you - say that crap again and see what happens.",
                    "Hell is wrong with your head? Shut your damn mouth before this gets ugly.",
                },
            },
            {
                id = "vile_pushed_snap",
                tier = "override",
                when = { channel = "in_person", personalityBravery = { "mid", "high" }, feelingIntensity = "strong", hostilityCount = { min = 2 }, requiresTokens = { "listener.vocative" } },
                lines = {
                    "What the fuck is wrong with you, {listener.vocative}? Get the hell out of my face - we're done!",
                    "That's it, {listener.vocative} - get that sick shit away from me before I lose my damn mind!",
                    "I warned you, {listener.vocative}. Keep your twisted ass away from me - we are through!",
                },
            },
            {
                id = "vile_pushed_snap_plain",
                tier = "override",
                when = { channel = "in_person", personalityBravery = { "mid", "high" }, fed_up = true },
                lines = {
                    "What the fuck is wrong with you? Get the hell out of my face - we're done!",
                    "Enough of that sick shit! Get away from me right now!",
                    "I've had all the goddamn filth I can stomach from you. Walk away!",
                },
            },
            {
                id = "vile_clean_strike1",
                when = { channel = "in_person", warmth = "warm" },
                lines = {
                    "Excuse me? Don't ever talk to me like that again - watch your mouth.",
                    "That is disgusting. Cut that crap out right now or we're done talking.",
                    "What on earth is wrong with you? Keep that filth to yourself.",
                },
            },
            {
                id = "vile_tactical_strike1",
                when = { channel = "in_person", voiceRegister = "tactical" },
                lines = {
                    "Check your damn mouth right now. Say something sick like that again and we're done.",
                    "Not a word more of that garbage. Step back and think before you speak.",
                },
            },
            {
                id = "vile_default",
                tier = "fallback",
                lines = {
                    "What the hell is wrong with you? Don't ever say sick garbage like that to me again.",
                    "That's disgusting. Keep your mouth shut and step back.",
                    "Don't bring that sick crap around me.",
                },
            },
        },

        ["social.act.insult"] = {
            {
                id = "insult_vile_radio",
                tier = "override",
                when = { insultKind = "vile_harassment", channel = "radio" },
                lines = {
                    "What the hell is wrong with you? Stay off this frequency. *click*",
                    "Keep that sick garbage off my band. We're done. *click*",
                },
            },
            {
                id = "insult_vile_timid",
                tier = "override",
                when = { insultKind = "vile_harassment", channel = "in_person", personalityBravery = "low" },
                lines = {
                    "God, you're sick - stay the hell away from me!",
                    "What the hell... back off and leave me alone!",
                },
            },
            {
                id = "insult_vile_rough_hard",
                tier = "override",
                when = { insultKind = "vile_harassment", channel = "in_person", profanityStyle = "rough", hostilityCount = { min = 2 } },
                lines = {
                    "Say that sick fucking garbage one more time and I'll drop you right here!",
                    "Get your twisted ass out of my sight before I put you on the ground!",
                },
            },
            {
                id = "insult_vile_rough",
                tier = "override",
                when = { insultKind = "vile_harassment", channel = "in_person", profanityStyle = "rough" },
                lines = {
                    "What the fuck is wrong with you? Get that sick shit out of my face!",
                    "Shut your goddamn mouth with that twisted crap before this turns bloody.",
                },
            },
            {
                id = "insult_vile_snap_voc",
                tier = "override",
                when = { insultKind = "vile_harassment", channel = "in_person", hostilityCount = { min = 2 }, requiresTokens = { "listener.vocative" } },
                lines = {
                    "What the fuck is wrong with you, {listener.vocative}? Get the hell out of my face - we're done!",
                    "Enough of that sick shit, {listener.vocative}! Back off before I lose my damn mind!",
                },
            },
            {
                id = "insult_vile_snap",
                tier = "override",
                when = { insultKind = "vile_harassment", channel = "in_person", fed_up = true },
                lines = {
                    "That's it - get that sick shit out of my face right now!",
                    "What the fuck is wrong with you? Walk away before this gets ugly!",
                },
            },
            {
                id = "insult_vile_strike1",
                tier = "override",
                when = { insultKind = "vile_harassment", channel = "in_person" },
                lines = {
                    "Excuse me? Don't ever throw sick garbage like that at me again.",
                    "What the hell is wrong with you? Watch your mouth before we're through.",
                },
            },
            {
                id = "insult_rough_pushed",
                when = { channel = "in_person", profanityStyle = "rough", hostilityCount = { min = 2 } },
                lines = {
                    "Keep running your fucking mouth and see how fast you hit the dirt.",
                    "Shut the hell up before I shut it for you.",
                },
            },
            {
                id = "insult_timid_hurt",
                when = { channel = "in_person", personalityBravery = "low", feelingFamily = "vulnerable" },
                lines = {
                    "Look, please just back off - I don't want trouble with you.",
                    "Why are you coming at me like that? Just leave me be.",
                },
            },
        },

        ["social.act.apologize"] = {
            {
                id = "apologize_vile_harassment",
                tier = "override",
                when = { topic = "apology_vile_harassment" },
                lines = {
                    "Yeah, you damn well crossed the line. Keep your head straight and prove it with actions, not just talk.",
                    "Heard you. That sick talk doesn't wash off in five seconds, so keep it civil and show me you mean it.",
                },
            },
        },

        ["social.grievance.interrupt"] = {
            {
                id = "grievance_int_radio",
                tier = "override",
                when = { channel = "radio", requiresTokens = { "gist.offense_ref" } },
                lines = {
                    "Don't act friendly on the air after {gist.offense_ref}. Own it or clear the channel.",
                    "Save the small talk after {gist.offense_ref}. We're not square yet.",
                },
            },
            {
                id = "grievance_int_timid",
                when = { personalityBravery = "low", requiresTokens = { "gist.offense_ref" } },
                lines = {
                    "Don't act like everything's normal after {gist.offense_ref} - just give me some space.",
                    "After {gist.offense_ref}, I'm really not up for chatting with you.",
                },
            },
            {
                id = "grievance_int_rough",
                when = { profanityStyle = "rough", requiresTokens = { "gist.offense_ref" } },
                lines = {
                    "Are you shitting me? After {gist.offense_ref}, you're trying to make small talk?",
                    "Save the damn chitchat after {gist.offense_ref}. Either own it or walk.",
                },
            },
            {
                id = "grievance_int_vocative",
                when = { requiresTokens = { "gist.offense_ref", "listener.vocative" } },
                lines = {
                    "Seriously, {listener.vocative}? After {gist.offense_ref}, you're asking me that?",
                    "Don't play polite now, {listener.vocative} - not after {gist.offense_ref}.",
                    "You really expect small talk after {gist.offense_ref}, {listener.vocative}?",
                },
            },
            {
                id = "grievance_int_ref",
                when = { requiresTokens = { "gist.offense_ref" } },
                lines = {
                    "Seriously? After {gist.offense_ref}, you're trying to make small talk?",
                    "Not in the mood to chat after {gist.offense_ref}. Either apologize or leave me be.",
                },
            },
            {
                id = "grievance_int_default",
                tier = "fallback",
                lines = {
                    "Seriously? After how you just talked to me, you're making small talk?",
                    "Drop the polite act - we're not square after what you just pulled.",
                },
            },
        },

        ["social.gist.positive_checkin"] = {
            {
                id = "gist_pos_vocative",
                when = { requiresTokens = { "gist.good_deed_ref", "listener.vocative" } },
                lines = {
                    "Doing a lot better since {gist.good_deed_ref}, {listener.vocative}. Appreciate you.",
                    "Holding up good, {listener.vocative} - still owe you one for {gist.good_deed_ref}.",
                },
            },
            {
                id = "gist_pos_ref",
                when = { requiresTokens = { "gist.good_deed_ref" } },
                lines = {
                    "Doing a lot better since {gist.good_deed_ref}. Thanks for checking in.",
                    "Still holding up alright - haven't forgotten you {gist.good_deed_ref}.",
                },
            },
            {
                id = "gist_pos_default",
                tier = "fallback",
                lines = {
                    "Holding up well, thanks for looking out for me.",
                    "Doing alright - good having someone decent around.",
                },
            },
        },
    },
})

return true
