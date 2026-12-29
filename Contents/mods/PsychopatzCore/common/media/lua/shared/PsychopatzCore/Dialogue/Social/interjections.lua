-- Emergent NPC <-> NPC and 3+ actor bystander interjection packs.
-- Shared across ProjectHoomans, DynamicTrading squads, and PsychopatzCore.
-- Self-registering pure data pack (Kahlua2-safe Lua 5.1, domain-neutral).

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["actor.interject.back_up"] = {
            {
                id = "int_backup_kin_parent",
                tier = "override",
                when = { defenseKind = "kin_parent", requiresTokens = { "floor.target_kin" } },
                lines = {
                    "Hey! Don't talk to {floor.target_kin} like that!",
                    "Watch your damn mouth - that's {floor.target_kin} you're snapping at!",
                },
            },
            {
                id = "int_backup_kin_sibling",
                tier = "override",
                when = { defenseKind = "kin_sibling", requiresTokens = { "floor.target_kin" } },
                lines = {
                    "Watch your mouth - that's {floor.target_kin}!",
                    "Hey! Knock it off - don't talk to {floor.target_kin} like that!",
                },
            },
            {
                id = "int_backup_kin_lover",
                tier = "override",
                when = { defenseKind = "kin_lover", requiresTokens = { "floor.speaker_name" } },
                lines = {
                    "Back off right now - you're not talking to {floor.speaker_name} like that!",
                },
            },
            {
                id = "int_backup_squad_named",
                when = { defenseKind = "squad", requiresTokens = { "listener.name" } },
                lines = {
                    "Easy, {listener.name} - we're on the same side here.",
                    "Dial it back, {listener.name} - we don't turn on our own.",
                },
            },
            {
                id = "int_backup_angry",
                when = { feeling = "angry" },
                lines = {
                    "Back the hell off right now - you're not talking to them like that.",
                },
            },
            {
                id = "int_backup_guard",
                when = { role = "guard" },
                lines = {
                    "Watch your tone. Back off a step.",
                    "Take it easy, stranger. You're pushing your luck.",
                    "Say that again and we're going to have a problem.",
                },
            },
            {
                id = "int_backup_warm_friend",
                when = { personalityLoyalty = "high" },
                lines = {
                    "Hey, leave them out of it. Talk to me instead.",
                    "Easy - they're with me, so watch how you speak.",
                },
            },
            {
                id = "int_backup_default",
                tier = "fallback",
                lines = {
                    "Hey, dial it back.",
                    "No need for that - back off.",
                    "You heard them. Drop it.",
                },
            },
        },

        ["actor.interject.calm_down"] = {
            {
                id = "int_calm_afraid",
                when = { feeling = "afraid" },
                lines = {
                    "Please keep your voices down - we're going to draw every dead thing on the block!",
                },
            },
            {
                id = "int_calm_compassion",
                when = { personalityCompassion = "high" },
                lines = {
                    "Alright, both of you take a breath. We've got enough trouble already.",
                    "Easy now - yelling out here just pulls the wrong kind of attention.",
                },
            },
            {
                id = "int_calm_default",
                tier = "fallback",
                lines = {
                    "Keep it down, alright? Not worth starting something here.",
                    "Let's cool off before this gets noisy.",
                    "Easy. Save the fight for the dead.",
                },
            },
        },

        ["actor.interject.chime_in"] = {
            {
                id = "int_chime_happy",
                when = { feelingFamily = "positive" },
                lines = {
                    "Gotta agree with that - nice to hear some good sense for once.",
                },
            },
            {
                id = "int_chime_forthcoming",
                when = { traits = { "Forthcoming" } },
                lines = {
                    "Honestly, sounds fair to me.",
                    "Good point - been thinking the same thing all morning.",
                    "For what it's worth, I'm with them on that.",
                },
            },
            {
                id = "int_chime_guard",
                when = { role = "guard" },
                lines = {
                    "Quiet so far, for what it's worth.",
                    "Long as we keep moving before dusk, I'm fine with it.",
                },
            },
            {
                id = "int_chime_default",
                tier = "fallback",
                lines = {
                    "Fair enough.",
                    "Can't argue with that.",
                    "Makes sense to me, anyway.",
                    "Yeah, sounds about right.",
                },
            },
        },

        ["actor.interject.disagree"] = {
            {
                id = "int_disagree_tactical_bolder",
                tier = "override",
                when = { disagreeDomain = "tactical", disagreeReason = "bolder_than_speaker" },
                lines = {
                    "Hold on - we don't need to run from a handful of walkers. We can take 'em!",
                    "No way we're backing down here - push through before they box us in!",
                },
            },
            {
                id = "int_disagree_tactical_cautious",
                tier = "override",
                when = { disagreeDomain = "tactical", disagreeReason = "cautious_than_speaker" },
                lines = {
                    "Easy, hotshot - charging in like that is how people get bit. Let's pull back!",
                    "That's reckless. Too many blind corners out there - we should fall back.",
                },
            },
            {
                id = "int_disagree_rumor_cautious",
                tier = "override",
                when = { disagreeDomain = "rumor", disagreeReason = "cautious_than_speaker" },
                lines = {
                    "I wouldn't trust half the rumors bouncing over the airwaves. Keep your head down.",
                },
            },
            {
                id = "int_disagree_rumor_bolder",
                tier = "override",
                when = { disagreeDomain = "rumor", disagreeReason = "bolder_than_speaker" },
                lines = {
                    "Sounds like folks panicking over nothing - we've walked through worse.",
                },
            },
            {
                id = "int_disagree_angry",
                when = { feeling = "angry" },
                lines = {
                    "Bullshit. That's going to get someone hurt.",
                },
            },
            {
                id = "int_disagree_hostile",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Easy for you to say. That's not how it goes out here.",
                    "Don't buy it. Keep talking if you want.",
                },
            },
            {
                id = "int_disagree_default",
                tier = "fallback",
                lines = {
                    "I wouldn't bet on that.",
                    "Not sure I see it that way.",
                    "You're giving them too much credit.",
                },
            },
        },

        ["actor.chatter.react"] = {
            {
                id = "chatter_react_sad",
                when = { feelingFamily = "vulnerable" },
                lines = {
                    "Yeah... guess we just hang on and hope tomorrow's kinder.",
                },
            },
            {
                id = "chatter_react_warm",
                when = { feelingFamily = "positive" },
                lines = {
                    "Glad to hear it. Could use a quiet stretch for once.",
                    "Sounds good to me. Stick close and we'll make it.",
                    "Appreciate you saying so.",
                },
            },
            {
                id = "chatter_react_negative",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Whatever. Just keep moving.",
                    "Don't drag me into it.",
                    "If you say so.",
                },
            },
            {
                id = "chatter_react_default",
                tier = "fallback",
                lines = {
                    "Yeah, I hear you.",
                    "Fair enough - we'll see how the day plays out.",
                    "Noted. Stay sharp out here.",
                    "Right. Just keep an eye on the road.",
                },
            },
        },
    },

    chains = {
        ["actor.interject.back_up"] = {
            maxClauses = 1,
            steps = { { id = "b", pool = "actor.interject.back_up" } },
        },
        ["actor.interject.calm_down"] = {
            maxClauses = 1,
            steps = { { id = "c", pool = "actor.interject.calm_down" } },
        },
        ["actor.interject.chime_in"] = {
            maxClauses = 2,
            steps = {
                { id = "ch", pool = "actor.interject.chime_in" },
                { id = "env", pool = "actor.context.hook", after = "ch", when = { hasEnvHook = true }, chance = 20, marksEnvHook = true },
            },
        },
        ["actor.interject.disagree"] = {
            maxClauses = 1,
            steps = { { id = "d", pool = "actor.interject.disagree" } },
        },
        ["actor.chatter.react"] = {
            maxClauses = 2,
            steps = {
                { id = "r", pool = "actor.chatter.react" },
                { id = "env", pool = "actor.context.hook", after = "r", when = { hasEnvHook = true, stance = { "neutral", "positive" } }, chance = 25, marksEnvHook = true },
            },
        },
    },
})
