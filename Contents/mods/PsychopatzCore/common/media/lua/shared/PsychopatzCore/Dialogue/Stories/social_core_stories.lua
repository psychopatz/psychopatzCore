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
        label = "Ease off - keep the peace",
        say = {
            "Alright, fair enough. Nerves are frayed - didn't mean to jump down your throat.",
            "My bad. Let's cool off before we say something stupid.",
        },
        aiBias = { forgiveness = 3, compassion = 2, family = 2, lover = 3, friend = 2 },
        replies = {
            { id = "sub_deesc_warm", when = { stance = "positive" }, lines = { "Yeah... appreciate you saying that. Let's just breathe for a minute." }, effects = { approval = 3, respect = 1 }, action = "mend_estrangement", done = true },
            { id = "sub_deesc_def", tier = "fallback", lines = { "Alright. Just watch your tone next time." }, effects = { approval = 2, respect = 1 }, done = true },
        },
    },
    {
        id = "hold_calm",
        label = "Hold your ground calmly",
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
        label = "Double down - don't back off",
        say = {
            "If you can't handle hearing the truth, that's on you.",
            "I meant every word. Stay out of my way if you don't like it.",
        },
        aiBias = { aggression = 3, rival = 2, nemesis = 3, despise = 2, forgiveness = -2 },
        replies = {
            { id = "sub_dd_def", tier = "fallback", lines = { "Unbelievable. Keep your distance from me." }, effects = { approval = -5, morale = -2 }, action = "escalate_rivalry", done = true },
        },
    },
})

Stories.DefineFragment("core.sub.squad_next_move", {
    {
        id = "fortify_camp",
        label = "Fortify here and catch our breath",
        say = {
            "Check the doors and hold tight here till things quiet down.",
            "No sense rushing blind - let's hunker down and regroup.",
        },
        aiBias = { caution = 3, compassion = 1, shaken = 2, family = 1 },
        replies = {
            { id = "sub_sq_camp", tier = "fallback", lines = { "Good call. Getting the locks checked and catching five." }, effects = { approval = 1, respect = 2 }, action = "camp", done = true },
        },
    },
    {
        id = "sweep_perimeter",
        label = "Sweep the perimeter together",
        say = {
            "Weapons up - let's clear the immediate treeline so nothing flanks us.",
            "Stay close and sweep the corners before we settle in.",
        },
        aiBias = { tactical = 3, bravery = 2, loyalty = 2 },
        replies = {
            { id = "sub_sq_guard", tier = "fallback", lines = { "Right behind you. Eyes on the approaches." }, effects = { respect = 2, morale = 1 }, action = "guard_perimeter", done = true },
        },
    },
    {
        id = "relocate_now",
        label = "Pack up and move out",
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
        label = "Split what we have right now",
        say = {
            "We look out for each other - take a share of what I'm carrying.",
            "Deal. No point hoarding if half the crew drops.",
        },
        aiBias = { compassion = 3, loyalty = 2, family = 3, lover = 3, friend = 2 },
        replies = {
            { id = "sub_sup_share", tier = "fallback", lines = { "Means a lot - I won't forget you had my back." }, effects = { approval = 3, trust = 3, morale = 2 }, action = "bond_milestone_check", done = true },
        },
    },
    {
        id = "check_pack_first",
        label = "Check packs once we stop",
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
        label = "Hold reserves - running too thin",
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
            label = "Be honest - share how rough it's been",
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
                            label = "Try to mend the rift",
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
                            label = "Keep it civil, nothing more",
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
                            label = "Remind them who caused the rift",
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
                            label = "Promise to keep watching their back",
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
                            label = "Pivot - swap what you've heard lately",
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
                            label = "Shake it off and stay focused",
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
            label = "Keep it practical - focus on staying alive",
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
            label = "Push back - tell them to worry about themselves",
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
-- 2. CORE CONFLICT / ARGUMENT RESOLUTION (replaces flat conflict escalations)
-- ============================================================================
Stories.Define({
    id = "core.social.conflict_argument",
    owner = "PsychopatzCore",
    maxDepth = 2,
    trigger = { intent = "INSULT", subject = "CONFLICT" },
    cooldownMs = 90000,

    endings = {
        truce_close = {
            lines = { "Alright. Drop it and get back to staying alive." },
            effects = { approval = 1, respect = 1 },
        },
        feud_close = {
            lines = { "Remember this moment. Don't expect any favors from me." },
            effects = { approval = -5, morale = -2 },
            action = "escalate_rivalry",
        },
    },

    opening = {
        {
            id = "core_arg_open_family",
            when = { bondClass = "family", isEstranged = false },
            lines = {
                "Don't talk to me like some stranger off the road! What's gotten into you?",
                "Seriously? After everything we've been through together, you're snapping at me?",
            },
        },
        {
            id = "core_arg_open_lover",
            when = { relBond = { "lover", "spouse" } },
            lines = {
                "Whoa - back up. Why are you taking this out on me?",
            },
        },
        {
            id = "core_arg_open_rough",
            when = { voiceRegister = "rough" },
            lines = {
                "Watch your mouth before I shut it for you. Say that again.",
            },
        },
        {
            id = "core_arg_open_default",
            tier = "fallback",
            lines = {
                "Hold on - you really want to start something right now?",
                "Watch your tone. Nobody out here has patience for that.",
            },
        },
    },

    choices = {
        {
            id = "arg_apologize",
            label = "Step back and apologize",
            say = {
                "Alright, I crossed the line. Nerves are shot - I'm sorry.",
                "My fault. Shouldn't have snapped at you like that.",
            },
            aiBias = { forgiveness = 3, compassion = 2, family = 2, lover = 3, friend = 2, fear = 1 },
            replies = {
                {
                    id = "core_arg_apo_warm",
                    when = { stance = "positive" },
                    lines = { "Hey - I get it, we're all strung tight. Forget it, we're square." },
                    effects = { approval = 4, respect = 2, morale = 1 },
                    action = "mend_estrangement",
                    done = true,
                },
                {
                    id = "core_arg_apo_neg",
                    when = { stance = "negative" },
                    lines = { "Talk's cheap, but at least you owned it. Don't push it again." },
                    effects = { approval = 2, respect = 1 },
                    ["goto"] = "truce_close",
                },
                {
                    id = "core_arg_apo_def",
                    tier = "fallback",
                    lines = { "Fair enough. Let's cool off and move on." },
                    effects = { approval = 2, respect = 1 },
                    ["goto"] = "truce_close",
                },
            },
        },
        {
            id = "arg_hold_ground",
            label = "Hold your ground calmly",
            say = {
                "I'm not backing down on the point, but shouting won't fix anything either.",
                "Let's skip the threats and settle this like adults.",
            },
            aiBias = { tactical = 3, bravery = 2, caution = 1 },
            replies = {
                {
                    id = "core_arg_hold_tact",
                    when = { voiceRegister = "tactical" },
                    lines = { "Fair. I can respect someone who keeps their head instead of yelling." },
                    effects = { respect = 3 },
                    ["goto"] = "truce_close",
                },
                {
                    id = "core_arg_hold_rough",
                    when = { voiceRegister = "rough" },
                    lines = { "Cool head won't save you if you cross me again. We done here?" },
                    effects = { respect = 1, approval = -1 },
                    choices = {
                        {
                            id = "arg_settle_firm",
                            label = "Agree to drop it",
                            say = { "We're done. Keep your side clean and I'll keep mine." },
                            aiBias = { caution = 2, tactical = 2, forgiveness = 1 },
                            replies = {
                                { id = "core_arg_sf_def", tier = "fallback", lines = { "Fine. Walk." }, ["goto"] = "truce_close" },
                            },
                        },
                        {
                            id = "arg_press_point",
                            label = "Set a hard boundary",
                            say = { "Don't threaten me again. Next time I won't be this polite." },
                            aiBias = { bravery = 2, aggression = 1, tactical = 1 },
                            replies = {
                                { id = "core_arg_pp_def", tier = "fallback", lines = { "Got spine, I'll give you that. Keep walking." }, effects = { respect = 2, approval = -2 }, done = true },
                            },
                        },
                        {
                            id = "arg_walk_off",
                            label = "Turn away and end it",
                            say = { "Not wasting another breath on this." },
                            aiBias = { withdrawn = 2, rival = 2, despise = 2 },
                            replies = {
                                { id = "core_arg_wo_def", tier = "fallback", lines = { "Yeah, keep moving." }, effects = { approval = -3 }, action = "walk_away", done = true },
                            },
                        },
                    },
                },
                {
                    id = "core_arg_hold_def",
                    tier = "fallback",
                    lines = { "Alright - we don't have to agree, just keep it from boiling over." },
                    effects = { respect = 1 },
                    ["goto"] = "truce_close",
                },
            },
        },
        {
            id = "arg_escalate",
            label = "Double down and push back",
            say = {
                "You heard me the first time. Got a problem with it?",
                "Don't act tough with me - I'm not the one who messed up.",
            },
            aiBias = { aggression = 3, hostile = 2, rival = 2, nemesis = 3, despise = 2 },
            replies = {
                {
                    id = "core_arg_esc_lover",
                    when = { relBond = { "lover", "spouse" } },
                    lines = { "Unbelievable. I need space before I say something we can't take back." },
                    effects = { approval = -7, morale = -3 },
                    action = "walk_away",
                    done = true,
                },
                {
                    id = "core_arg_esc_def",
                    tier = "fallback",
                    lines = { "Big mistake pushing me. Stay out of my way." },
                    effects = { approval = -5, respect = -1, morale = -2 },
                    ["goto"] = "feud_close",
                },
            },
        },
    },
})

-- ============================================================================
-- 3. CORE ROAD NEWS / GOSSIP EXCHANGE (shared by DT & PH)
-- ============================================================================
Stories.Define({
    id = "core.social.road_news_exchange",
    owner = "PsychopatzCore",
    maxDepth = 2,
    trigger = { intent = "SHARE_GROUNDED_NEWS", subject = "WORLD_GOSSIP" },
    cooldownMs = 120000,

    endings = {
        intel_shared = {
            lines = { "Appreciate the trade in information. Keeps both of us breathing." },
            effects = { trust = 2, familiarity = 2 },
            action = "share_gossip",
        },
        skeptical_close = {
            lines = { "Take it or leave it - just passing along what's making the rounds." },
            effects = { familiarity = 1 },
        },
    },

    opening = {
        {
            id = "core_rn_open_trader",
            when = { role = "trader" },
            lines = {
                "Word moves faster than caravans these days. Heard anything worth knowing before I tell you mine?",
                "Folks along the highway have been talking nonstop. Want to swap road news?",
            },
        },
        {
            id = "core_rn_open_warm",
            when = { stance = "positive" },
            lines = {
                "Hey - caught some word on the roads earlier that you ought to hear.",
            },
        },
        {
            id = "core_rn_open_default",
            tier = "fallback",
            lines = {
                "Been hearing strange stories from folks passing through. Care to compare notes?",
            },
        },
    },

    choices = {
        {
            id = "rn_swap_intel",
            label = "Swap notes - share what you've seen too",
            say = {
                "Fair trade - I'll tell you what I've spotted on my end if you give me the straight version.",
                "Always pays to compare notes. Here's what I saw - what did you hear?",
            },
            aiBias = { sociability = 2, forthcoming = 2, friend = 2, family = 2, tactical = 1 },
            replies = {
                {
                    id = "core_rn_swap_warm",
                    when = { stance = "positive" },
                    lines = { "Now that's useful. Keep clear of the main bottlenecks - dead and raiders both like them." },
                    effects = { approval = 2, respect = 2, familiarity = 2 },
                    ["goto"] = "intel_shared",
                },
                {
                    id = "core_rn_swap_def",
                    tier = "fallback",
                    lines = { "Good to know. Word on my side is folks are pulling back off the highways at dusk." },
                    effects = { familiarity = 2, trust = 1 },
                    ["goto"] = "intel_shared",
                },
            },
        },
        {
            id = "rn_press_source",
            label = "Press for details - ask how reliable it is",
            say = {
                "Did you see it yourself, or is this third-hand campfire talk?",
                "Give me specifics - where was it and how fresh is the word?",
            },
            aiBias = { tactical = 3, caution = 2, guarded = 1 },
            replies = {
                {
                    id = "core_rn_press_guarded",
                    when = { traits = { "Guarded" } },
                    lines = { "Don't worry about who told me - worry about walking into it blind." },
                    effects = { respect = 1 },
                    choices = {
                        {
                            id = "rn_accept_warning",
                            label = "Fair enough - thank them for the heads-up",
                            say = { "Fair point. Thanks for the warning either way." },
                            aiBias = { compassion = 1, tactical = 2, caution = 1 },
                            replies = {
                                { id = "core_rn_aw_def", tier = "fallback", lines = { "Just stay sharp out there." }, effects = { approval = 1, respect = 1 }, ["goto"] = "intel_shared" },
                            },
                        },
                        {
                            id = "rn_log_caution",
                            label = "Keep it in mind without fully buying it",
                            say = { "Alright, I'll keep an eye out and verify it myself." },
                            aiBias = { caution = 2, guarded = 2 },
                            replies = {
                                { id = "core_rn_lc_def", tier = "fallback", lines = { "Smartest way to survive out here." }, effects = { respect = 2 }, ["goto"] = "skeptical_close" },
                            },
                        },
                        {
                            id = "rn_call_bluff",
                            label = "Dismiss it as rumor",
                            say = { "Sounds like empty rumor to me." },
                            aiBias = { aggression = 2, rival = 2 },
                            replies = {
                                { id = "core_rn_cb_def", tier = "fallback", lines = { "Suit yourself. Don't say I didn't warn you." }, effects = { approval = -2 }, done = true },
                            },
                        },
                    },
                },
                {
                    id = "core_rn_press_def",
                    tier = "fallback",
                    lines = { "Came from someone I trust enough not to make things up. Fresh within the last couple days." },
                    effects = { respect = 2, trust = 1 },
                    ["goto"] = "intel_shared",
                },
            },
        },
        {
            id = "rn_dismiss",
            label = "Brush it off - rumors get people killed",
            say = {
                "Half the talk out here is panic and guesswork. I stick to what I see myself.",
                "Not interested in rumors. Tell me when you've got hard facts.",
            },
            aiBias = { withdrawn = 2, aggression = 1, rival = 1, caution = 1 },
            replies = {
                {
                    id = "core_rn_dis_neg",
                    when = { stance = "negative" },
                    lines = { "Fine. Walk into trouble blind for all I care." },
                    effects = { approval = -2 },
                    done = true,
                },
                {
                    id = "core_rn_dis_def",
                    tier = "fallback",
                    lines = { "Fair enough - plenty of tall tales floating around." },
                    ["goto"] = "skeptical_close",
                },
            },
        },
    },
})
