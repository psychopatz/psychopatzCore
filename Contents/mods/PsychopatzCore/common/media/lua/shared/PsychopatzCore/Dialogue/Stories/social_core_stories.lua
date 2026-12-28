-- Shared closed-end, 3-choice branching social stories for PsychopatzCore.
-- Reused across Player <-> NPC, NPC <-> NPC autonomous DialogueCircle/Stories,
-- ProjectHoomans, and standalone or integrated DynamicTrading.
--
-- Strictly satisfies:
--   - >= 3 choices at every root and nested branch
--   - Hard maxDepth <= 3 with explicit terminal leaves / diamond `goto` endings
--   - Bond-, kinship-, estranged-, quadrant-, and trait-aware variants + aiBias
--   - Pure ASCII 1993 Knox Country voice, Kahlua2-safe Lua 5.1.

local Stories = require "PsychopatzCore/ConvoEngine/DialogueStories"

-- ============================================================================
-- 0. SHARED REUSABLE 3-CHOICE SUB-BRANCH FRAGMENTS (`choicesRef`)
-- ============================================================================
Stories.DefineFragment("core.sub.deescalate_conflict", {
    {
        id = "deescalate",
        label = "[Calm] Alright, fair enough. Nerves are frayed - didn't mean to jump down your throat.",
        say = {
            "Alright, fair enough. Nerves are frayed - didn't mean to jump down your throat.",
            "My bad. Let's cool off before we say something stupid.",
        },
        aiBias = { forgiveness = 3, compassion = 2, family = 2, lover = 3, friend = 2, guilty = 3, sad = 2 },
        replies = {
            { id = "sub_deesc_warm", when = { stance = "positive" }, lines = { "Yeah... appreciate you saying that. Let's just breathe for a minute." }, effects = { approval = 3, respect = 1 }, action = "mend_estrangement", done = true },
            { id = "sub_deesc_def", tier = "fallback", lines = { "Alright. Just watch your tone next time." }, effects = { approval = 2, respect = 1 }, done = true },
        },
    },
    {
        id = "hold_calm",
        label = "[Firm] Not trying to pick a fight, just calling it how I see it. Let's keep moving.",
        say = {
            "Not trying to pick a fight, just calling it how I see it. Let's keep moving.",
            "We don't have to agree - just keep your head in the game.",
        },
        aiBias = { tactical = 3, caution = 2, bravery = 1 },
        replies = {
            { id = "sub_hold_def", tier = "fallback", lines = { "Fair enough. We stay sharp and leave it at that." }, effects = { respect = 2 }, done = true },
        },
    },
    {
        id = "double_down",
        label = "If you can't handle hearing the truth, that's on you.",
        say = {
            "If you can't handle hearing the truth, that's on you.",
            "I meant every word. Stay out of my way if you don't like it.",
        },
        aiBias = { aggression = 3, rival = 2, nemesis = 3, despise = 2, angry = 3, disgust = 2, forgiveness = -2 },
        replies = {
            { id = "sub_dd_def", tier = "fallback", lines = { "Unbelievable. Keep your distance from me." }, effects = { approval = -5, morale = -2 }, action = "escalate_rivalry", done = true },
        },
    },
})

Stories.DefineFragment("core.sub.squad_next_move", {
    {
        id = "fortify_camp",
        label = "Check the doors and hold tight here till things quiet down.",
        say = {
            "Check the doors and hold tight here till things quiet down.",
            "No sense rushing blind - let's hunker down and regroup.",
        },
        aiBias = { caution = 3, compassion = 1, shaken = 2, afraid = 3, family = 1 },
        replies = {
            { id = "sub_sq_camp", tier = "fallback", lines = { "Good call. Getting the locks checked and catching five." }, effects = { approval = 1, respect = 2 }, action = "camp", done = true },
        },
    },
    {
        id = "sweep_perimeter",
        label = "Weapons up - let's clear the immediate treeline so nothing flanks us.",
        say = {
            "Weapons up - let's clear the immediate treeline so nothing flanks us.",
            "Stay close and sweep the corners before we settle in.",
        },
        aiBias = { tactical = 3, bravery = 2, loyalty = 2, proud = 2, angry = 1 },
        replies = {
            { id = "sub_sq_guard", tier = "fallback", lines = { "Right behind you. Eyes on the approaches." }, effects = { respect = 2, morale = 1 }, action = "guard_perimeter", done = true },
        },
    },
    {
        id = "relocate_now",
        label = "This spot's burned. On me - let's move before more roll in.",
        say = {
            "This spot's burned. On me - let's move before more roll in.",
            "Let's not wait around to get boxed in. Stick on my six.",
        },
        aiBias = { bravery = 2, aggression = 1, tactical = 1, caution = -1 },
        replies = {
            { id = "sub_sq_follow", tier = "fallback", lines = { "Smart move. Lead the way - I'm right behind you." }, effects = { respect = 1, familiarity = 1 }, action = "follow", done = true },
        },
    },
})

Stories.DefineFragment("core.sub.supply_followup", {
    {
        id = "share_now",
        label = "[Offer] We look out for each other - take a share of what I'm carrying.",
        say = {
            "We look out for each other - take a share of what I'm carrying.",
            "Deal. No point hoarding if half the crew drops.",
        },
        aiBias = { compassion = 3, loyalty = 2, family = 3, lover = 3, friend = 2, grateful = 3, happy = 2 },
        replies = {
            { id = "sub_sup_share", tier = "fallback", lines = { "Means a lot - I won't forget you had my back." }, effects = { approval = 3, trust = 3, morale = 2 }, action = "bond_milestone_check", done = true },
        },
    },
    {
        id = "check_pack_first",
        label = "Let's get somewhere with four walls first and take a proper count.",
        say = {
            "Let's get somewhere with four walls first and take a proper count.",
            "Once we're off the street, we'll divide up whatever we can spare.",
        },
        aiBias = { tactical = 2, caution = 2, guarded = 1 },
        replies = {
            { id = "sub_sup_check", tier = "fallback", lines = { "Fair enough. Let me know once you've counted." }, effects = { respect = 2 }, done = true },
        },
    },
    {
        id = "keep_reserves",
        label = "[Refuse] Can't spare much right now - my own pack's nearly dry.",
        say = {
            "Can't spare much right now - my own pack's nearly dry.",
            "Need to keep our reserves tight till the next supply run.",
        },
        aiBias = { materialism = 2, caution = 2, withdrawn = 2 },
        replies = {
            { id = "sub_sup_thin", tier = "fallback", lines = { "Understood. Tough stretch all around." }, effects = { approval = -1 }, done = true },
        },
    },
})

-- ============================================================================
-- 1. CORE BOND CHECK-IN (depth 3, 3 choices at every branch, diamond endings)
-- ============================================================================
Stories.Define({
    id = "core.social.bond_checkin",
    owner = "PsychopatzCore",
    maxDepth = 3,
    trigger = { intent = "SOCIAL_CHECKIN", subject = "WELLBEING" },
    cooldownMs = 120000,

    endings = {
        warm_bond_close = {
            lines = { "Feels lighter just saying it out loud. Watch your back out there." },
            effects = { approval = 2, familiarity = 2 },
            action = "bond_milestone_check",
        },
        steady_close = {
            lines = { "One day at a time. Let's keep our heads on straight." },
            effects = { respect = 1, familiarity = 1 },
        },
        strained_close = {
            lines = { "Yeah. Think we've said enough for now." },
            effects = { approval = -2 },
        },
    },

    opening = {
        {
            id = "core_bc_open_estranged",
            when = { bondClass = "family", isEstranged = true },
            lines = {
                "Don't start acting like we're fine now. What do you actually want?",
                "We've got too much bad blood to pretend everything's alright.",
            },
        },
        {
            id = "core_bc_open_lover",
            when = { relBond = { "lover", "spouse" } },
            lines = {
                "Feels like we barely get five quiet minutes anymore. How are you really holding up?",
                "You look worn down, love. Talk to me for a minute.",
            },
        },
        {
            id = "core_bc_open_family",
            when = { bondClass = "family", isEstranged = false },
            lines = {
                "Hey {listener.vocative} - tell me straight, are you actually holding up out here?",
                "I worry when things get too quiet. How are you doing, really?",
            },
        },
        {
            id = "core_bc_open_friend",
            when = { relBond = "friend" },
            lines = {
                "Long stretch since we sat down and talked like people. How's your head holding up?",
                "You've been pushing hard lately. Holding together alright?",
            },
        },
        {
            id = "core_bc_open_rival",
            when = { relBond = { "rival", "nemesis" } },
            lines = {
                "Didn't peg you for someone checking in on me. What's the angle?",
            },
        },
        {
            id = "core_bc_open_default",
            tier = "fallback",
            lines = {
                "Been a long week out here. How are you holding up?",
                "Rare to catch a quiet minute. Everything steady on your end?",
            },
        },
    },

    choices = {
        {
            id = "checkin_open_up",
            label = "Honestly? Some days it's hard keeping my head above water, but having someone to talk to helps.",
            say = {
                "Honestly? Some days it's hard keeping my head above water, but having someone to talk to helps.",
                "Not going to lie - it's wearing on me. Glad I don't have to carry all of it alone.",
            },
            aiBias = { compassion = 2, sociability = 2, forthcoming = 2, family = 3, lover = 3, friend = 2, admire = 1 },
            replies = {
                {
                    id = "core_bc_open_estranged_rep",
                    when = { bondClass = "family", isEstranged = true },
                    lines = { "Hmph... wasn't expecting you to admit that. Maybe we're both too stubborn for our own good." },
                    effects = { approval = 5, respect = 2, familiarity = 2 },
                    choices = {
                        {
                            id = "mend_bridge",
                            label = "World's already trying to kill us. I don't want to stay at each other's throats.",
                            say = { "World's already trying to kill us. I don't want to stay at each other's throats." },
                            aiBias = { forgiveness = 3, compassion = 2, family = 2, estranged = 2 },
                            replies = {
                                {
                                    id = "core_bc_mend_ok",
                                    tier = "fallback",
                                    lines = { "Doesn't erase what happened... but alright. We start fresh from today." },
                                    effects = { approval = 8, respect = 3, morale = 3 },
                                    action = "mend_estrangement",
                                    done = true,
                                },
                            },
                        },
                        {
                            id = "keep_distance_civil",
                            label = "Not asking for hugs - just want us watching each other's backs without poison.",
                            say = { "Not asking for hugs - just want us watching each other's backs without poison." },
                            aiBias = { caution = 2, tactical = 2, guarded = 1 },
                            replies = {
                                {
                                    id = "core_bc_civil_ok",
                                    tier = "fallback",
                                    lines = { "Fair enough. Civil I can do." },
                                    effects = { approval = 2, respect = 2 },
                                    ["goto"] = "steady_close",
                                },
                            },
                        },
                        {
                            id = "bite_back_estranged",
                            label = "Don't put this on me - you're the one who burned that bridge.",
                            say = { "Don't put this on me - you're the one who burned that bridge." },
                            aiBias = { aggression = 3, rival = 2, forgiveness = -2 },
                            replies = {
                                {
                                    id = "core_bc_bite_bad",
                                    tier = "fallback",
                                    lines = { "Should've known better than to give you an inch. We're done." },
                                    effects = { approval = -6, morale = -3 },
                                    action = "walk_away",
                                    done = true,
                                },
                            },
                        },
                    },
                },
                {
                    id = "core_bc_open_warm_rep",
                    when = { stance = "positive" },
                    lines = { "Hey - you don't have to act bulletproof around me. We look out for each other." },
                    effects = { approval = 4, trust = 3, familiarity = 2, morale = 2 },
                    choices = {
                        {
                            id = "promise_watch_back",
                            label = "Same goes for you. Call out if things get hairy - I'm right there.",
                            say = { "Same goes for you. Call out if things get hairy - I'm right there." },
                            aiBias = { loyalty = 3, family = 3, lover = 3, friend = 2 },
                            replies = {
                                {
                                    id = "core_bc_promise_ok",
                                    tier = "fallback",
                                    lines = { "Means more than you know. I've got your six too." },
                                    effects = { approval = 4, respect = 2, trust = 2 },
                                    ["goto"] = "warm_bond_close",
                                },
                            },
                        },
                        {
                            id = "share_news_pivot",
                            label = "Enough gloom - heard anything useful from the road or radio lately?",
                            say = { "Enough gloom - heard anything useful from the road or radio lately?" },
                            aiBias = { sociability = 2, forthcoming = 2, tactical = 1 },
                            replies = {
                                {
                                    id = "core_bc_news_ok",
                                    tier = "fallback",
                                    lines = { "Good idea - let me pass along what I caught earlier." },
                                    effects = { familiarity = 2, approval = 1 },
                                    action = "share_gossip",
                                    done = true,
                                },
                            },
                        },
                        {
                            id = "brush_off_move_on",
                            label = "Appreciate it. Alright, back to business before we get soft.",
                            say = { "Appreciate it. Alright, back to business before we get soft." },
                            aiBias = { tactical = 2, bravery = 2, guarded = 1 },
                            replies = {
                                {
                                    id = "core_bc_shake_ok",
                                    tier = "fallback",
                                    lines = { "Fair enough. Stay sharp." },
                                    effects = { respect = 2 },
                                    ["goto"] = "steady_close",
                                },
                            },
                        },
                    },
                },
                {
                    id = "core_bc_open_guarded_rep",
                    when = { stance = "negative" },
                    lines = { "Save the sob story. Everybody's got problems out here." },
                    effects = { approval = -2, respect = -1 },
                    ["goto"] = "strained_close",
                },
                {
                    id = "core_bc_open_def",
                    tier = "fallback",
                    lines = { "Yeah, it wears on all of us. Good to vent once in a while." },
                    effects = { approval = 2, familiarity = 2 },
                    ["goto"] = "warm_bond_close",
                },
            },
        },
        {
            id = "checkin_practical",
            label = "Still breathing, gear's holding, and the locks work. That's a win these days.",
            say = {
                "Still breathing, gear's holding, and the locks work. That's a win these days.",
                "No sense dwelling on it. Keep fed, keep quiet, and keep moving.",
            },
            aiBias = { tactical = 2, caution = 2, bravery = 1, guarded = 1 },
            replies = {
                {
                    id = "core_bc_prac_tact",
                    when = { voiceRegister = "tactical" },
                    lines = { "That's the right mindset. Discipline keeps people alive longer than luck." },
                    effects = { respect = 3, familiarity = 1 },
                    ["goto"] = "steady_close",
                },
                {
                    id = "core_bc_prac_warm",
                    when = { stance = "positive" },
                    lines = { "Still all business, huh? Just don't forget to actually rest once in a while." },
                    effects = { approval = 2, respect = 2 },
                    ["goto"] = "steady_close",
                },
                {
                    id = "core_bc_prac_def",
                    tier = "fallback",
                    lines = { "Fair enough. Hard to argue with results." },
                    effects = { respect = 1, familiarity = 1 },
                    ["goto"] = "steady_close",
                },
            },
        },
        {
            id = "checkin_push_back",
            label = "[Dismiss] I'm fine. Worry about your own skin and let me handle mine.",
            say = {
                "I'm fine. Worry about your own skin and let me handle mine.",
                "Don't need a check-in. Keep your eyes on the perimeter instead.",
            },
            aiBias = { aggression = 2, withdrawn = 2, rival = 2, nemesis = 3, despise = 2, stressed = 1 },
            replies = {
                {
                    id = "core_bc_push_family",
                    when = { bondClass = "family", isEstranged = false },
                    lines = { "You always snap when you're tired. Fine - I'll back off, just don't do anything stupid." },
                    effects = { approval = -2, morale = -1 },
                    ["goto"] = "strained_close",
                },
                {
                    id = "core_bc_push_neg",
                    when = { stance = "negative" },
                    lines = { "Fine by me. Next time you're in a bind, remember you said that." },
                    effects = { approval = -4, respect = -1 },
                    action = "escalate_rivalry",
                    done = true,
                },
                {
                    id = "core_bc_push_def",
                    tier = "fallback",
                    lines = { "Alright, message received. Didn't mean to crowd you." },
                    effects = { approval = -2 },
                    ["goto"] = "strained_close",
                },
            },
        },
    },
})


-- ============================================================================
-- 4. CORE AFFECTION MOMENT (depth 2, >=3 1st-person choices, NPC<->NPC & Player)
-- ============================================================================
Stories.Define({
    id = "core.social.affection_moment",
    owner = "PsychopatzCore",
    maxDepth = 2,
    trigger = { intent = "SOCIAL_AFFECTION", subject = "AFFECTION" },
    cooldownMs = 300000,

    opening = {
        {
            id = "core_aff_open_lover",
            when = { bondClass = "lover", isEstranged = false },
            lines = {
                "Quiet minute for once. Come here a second, hon?",
                "Been a long stretch out there - don't walk past without checking on me.",
            },
        },
        {
            id = "core_aff_open_family",
            when = { bondClass = "family", isEstranged = false },
            lines = {
                "Hey - got a quiet second? Just glad we're both still standing.",
                "Rough week out here. Come here a second before we get back to it.",
            },
        },
        {
            id = "core_aff_open_friend",
            when = { bondClass = "friend", isEstranged = false },
            lines = {
                "Long stretch out there. Good still having you around.",
                "Quiet for once - take a second to breathe with me.",
            },
        },
        {
            id = "core_aff_open_def",
            tier = "fallback",
            lines = {
                "Quiet minute for once. Glad we made it through the day.",
            },
        },
    },

    choices = {
        {
            id = "aff_accept_hug",
            label = "Come here, give me a hug.",
            say = {
                "Come here, give me a hug.",
                "Yeah - bring it in for a second.",
            },
            aiBias = { compassion = 3, family = 3, lover = 2, friend = 2, sad = 2, grateful = 2, happy = 1 },
            replies = {
                {
                    id = "core_aff_hug_lover",
                    when = { bondClass = "lover" },
                    lines = { "Come here, you. Needed that more than I thought." },
                    effects = { approval = 3, familiarity = 2, morale = 3 },
                    action = "social_hug",
                    done = true,
                },
                {
                    id = "core_aff_hug_family",
                    when = { bondClass = "family" },
                    lines = { "Always got a hug for you. Glad you're still in one piece." },
                    effects = { approval = 3, familiarity = 2, morale = 3 },
                    action = "social_hug",
                    done = true,
                },
                {
                    id = "core_aff_hug_def",
                    tier = "fallback",
                    lines = { "Bring it in. Feels good to catch our breath." },
                    effects = { approval = 2, familiarity = 1, morale = 2 },
                    action = "social_hug",
                    done = true,
                },
            },
        },
        {
            id = "aff_accept_kiss",
            label = "Come here, hon - give me a kiss.",
            when = { bondClass = "lover", isEstranged = false },
            say = {
                "Come here, hon - give me a kiss.",
                "Come here a second - been wanting to do that all day.",
            },
            aiBias = { lover = 4, flirty = 3, happy = 2, compassion = 1 },
            replies = {
                {
                    id = "core_aff_kiss_lover",
                    when = { bondClass = "lover" },
                    lines = { "Come here, hon - just a second before the world gets loud again." },
                    effects = { approval = 4, familiarity = 2, morale = 4 },
                    action = "social_kiss",
                    done = true,
                },
                {
                    id = "core_aff_kiss_def",
                    tier = "fallback",
                    lines = { "Come here a second." },
                    effects = { approval = 3, familiarity = 2, morale = 3 },
                    action = "social_kiss",
                    done = true,
                },
            },
        },
        {
            id = "aff_say_love",
            label = "I love you - glad you're still here.",
            say = {
                "I love you - glad you're still here.",
                "I love you too. Stay close out here.",
            },
            aiBias = { lover = 3, family = 3, loyalty = 2, grateful = 2, happy = 2 },
            replies = {
                {
                    id = "core_aff_love_lover",
                    when = { bondClass = "lover" },
                    lines = { "I love you too. Only thing keeping me steady out here." },
                    effects = { approval = 3, familiarity = 2, morale = 3 },
                    done = true,
                },
                {
                    id = "core_aff_love_family",
                    when = { bondClass = "family" },
                    lines = { "Love you too. Family sticks together, no matter what." },
                    effects = { approval = 3, familiarity = 2, morale = 3 },
                    done = true,
                },
                {
                    id = "core_aff_love_def",
                    tier = "fallback",
                    lines = { "Appreciate that. Glad we've got each other's backs." },
                    effects = { approval = 2, familiarity = 1, morale = 2 },
                    done = true,
                },
            },
        },
        {
            id = "aff_rain_check",
            label = "Rain check - not right now.",
            say = {
                "Rain check - not right now.",
                "Later - let's keep our heads on straight first.",
            },
            aiBias = { caution = 2, tactical = 2, withdrawn = 2, stressed = 2, annoyed = 2 },
            replies = {
                {
                    id = "core_aff_rain_def",
                    tier = "fallback",
                    lines = { "Alright - later then. Keep your eyes peeled." },
                    effects = { respect = 1 },
                    done = true,
                },
            },
        },
    },
})

require "PsychopatzCore/Dialogue/Stories/social_core_stories_extended"
