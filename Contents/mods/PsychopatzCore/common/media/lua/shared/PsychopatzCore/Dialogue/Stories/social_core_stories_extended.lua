-- Extended closed-end branching social stories for PsychopatzCore.
local Stories = require "PsychopatzCore/ConvoEngine/DialogueStories"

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
            label = "[Apologize] Alright, I crossed the line. Nerves are shot - I'm sorry.",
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
            label = "[Firm] I'm not backing down on the point, but shouting won't fix anything either.",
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
                            label = "[Calm] We're done. Keep your side clean and I'll keep mine.",
                            say = { "We're done. Keep your side clean and I'll keep mine." },
                            aiBias = { caution = 2, tactical = 2, forgiveness = 1 },
                            replies = {
                                { id = "core_arg_sf_def", tier = "fallback", lines = { "Fine. Walk." }, ["goto"] = "truce_close" },
                            },
                        },
                        {
                            id = "arg_press_point",
                            label = "[Warn] Don't threaten me again. Next time I won't be this polite.",
                            say = { "Don't threaten me again. Next time I won't be this polite." },
                            aiBias = { bravery = 2, aggression = 1, tactical = 1 },
                            replies = {
                                { id = "core_arg_pp_def", tier = "fallback", lines = { "Got spine, I'll give you that. Keep walking." }, effects = { respect = 2, approval = -2 }, done = true },
                            },
                        },
                        {
                            id = "arg_walk_off",
                            label = "[Dismiss] Not wasting another breath on this.",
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
            label = "You heard me the first time. Got a problem with it?",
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
            label = "Fair trade - I'll tell you what I've spotted on my end if you give me the straight version.",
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
            label = "Did you see it yourself, or is this third-hand campfire talk?",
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
                            label = "Fair point. Thanks for the warning either way.",
                            say = { "Fair point. Thanks for the warning either way." },
                            aiBias = { compassion = 1, tactical = 2, caution = 1 },
                            replies = {
                                { id = "core_rn_aw_def", tier = "fallback", lines = { "Just stay sharp out there." }, effects = { approval = 1, respect = 1 }, ["goto"] = "intel_shared" },
                            },
                        },
                        {
                            id = "rn_log_caution",
                            label = "Alright, I'll keep an eye out and verify it myself.",
                            say = { "Alright, I'll keep an eye out and verify it myself." },
                            aiBias = { caution = 2, guarded = 2 },
                            replies = {
                                { id = "core_rn_lc_def", tier = "fallback", lines = { "Smartest way to survive out here." }, effects = { respect = 2 }, ["goto"] = "skeptical_close" },
                            },
                        },
                        {
                            id = "rn_call_bluff",
                            label = "[Dismiss] Sounds like empty rumor to me.",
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
            label = "[Dismiss] Half the talk out here is panic and guesswork. I stick to what I see myself.",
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
