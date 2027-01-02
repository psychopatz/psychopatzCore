-- Core closed-end multi-actor ambient banter stories + interrupted-activity
-- greeting pool for PsychopatzCore (migrated from retired PsychopatzAmbientBanter).
-- Runs identically in ProjectHoomans/DTLive live circles and abstract SquadStage.
-- Pure ASCII '-', 1993 Knox Country voice, >= 3 choices per root, Kahlua2-safe Lua 5.1.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
local Stories = require "PsychopatzCore/ConvoEngine/DialogueStories"
require "PsychopatzCore/Dialogue/Stories/social_core_stories"

if Dialogue and type(Dialogue.RegisterKnownWhenKeys) == "function" then
    Dialogue.RegisterKnownWhenKeys({
        "banterQuirk",
        "personalityTell",
        "interruptedActivity",
        "provenance",
        "appraisal",
        "worldEra",
    })
end

-- ============================================================================
-- 1. QUIRK REVEAL BANTER (overheard smoker / teetotaler / bookworm / coffee_lover)
-- ============================================================================
Stories.Define({
    id = "core.ambient.quirk_reveal",
    owner = "PsychopatzCore",
    maxDepth = 3,
    trigger = { intent = "AMBIENT_BANTER", subject = "QUIRK" },
    cooldownMs = 150000,

    opening = {
        {
            id = "amb_quirk_smoker",
            when = { banterQuirk = "smoker" },
            lines = {
                "Would trade half my canned peaches for a clean pack of smokes right about now.",
                "Been rationing my last two smokes since Muldraugh. Nerves are starting to itch.",
            },
        },
        {
            id = "amb_quirk_teetotaler",
            when = { banterQuirk = "teetotaler" },
            lines = {
                "Found two bottles of bourbon back on the strip and left them both. Never could stand the stuff.",
                "Folks still hoard liquor like gold, and I wouldn't touch a drop even on a cold night.",
            },
        },
        {
            id = "amb_quirk_bookworm",
            when = { banterQuirk = "bookworm" },
            lines = {
                "Keep an eye out if we pass a library or newsstand. I'm running out of anything worth reading.",
                "Finished my last paperback two nights ago. Quiet watches drag when you've got nothing to read.",
            },
        },
        {
            id = "amb_quirk_coffee",
            when = { banterQuirk = "coffee_lover" },
            lines = {
                "What I wouldn't give for one hot pot of real coffee before sunrise.",
                "Cold beans don't wake anybody up. I'd walk an extra mile for real ground coffee.",
            },
        },
        {
            id = "amb_quirk_fallback",
            tier = "fallback",
            lines = {
                "Funny what small comforts you miss once the shelves go bare.",
                "Never thought I'd miss ordinary corner-store habits this much.",
            },
        },
    },

    choices = {
        {
            id = "quirk_tease",
            label = "Keep your focus on the road first.",
            say = {
                "Keep your lungs clear - we've still got miles to walk.",
                "Long as it doesn't slow down the pack, grab what you want.",
            },
            aiBias = { tactical = 3, caution = 2, bravery = 1 },
            replies = {
                {
                    id = "amb_quirk_r_tease",
                    tier = "fallback",
                    lines = {
                        "Fair enough. Eyes on the treeline first, comforts second.",
                        "Yeah, yeah - I'm keeping pace. Just dreaming out loud.",
                    },
                    effects = { familiarity = 1 },
                    done = true,
                },
            },
        },
        {
            id = "quirk_sympathize",
            label = "Amen to that - I'll keep an eye out.",
            say = {
                "Amen to that. If I spot any on the next stop, I'll grab it for you.",
                "Can't blame you. Little comforts keep your head screwed on straight.",
            },
            aiBias = { compassion = 3, friend = 2, loyalty = 2, family = 2 },
            replies = {
                {
                    id = "amb_quirk_r_symp_bond",
                    when = { relBond = { "friend", "family", "lover", "spouse" } },
                    lines = {
                        "Always knew I could count on you. Think we can spare anything out of the packs?",
                        "Good to have somebody in the crew who gets it. Want to check our spares?",
                    },
                    effects = { approval = 2, familiarity = 2 },
                    choicesRef = "core.sub.supply_followup",
                },
                {
                    id = "amb_quirk_r_symp",
                    tier = "fallback",
                    lines = {
                        "Appreciate that. Good to travel with folks who get it.",
                        "You find any, first round of rations is on me.",
                    },
                    effects = { approval = 2, familiarity = 1 },
                    choicesRef = "core.sub.supply_followup",
                },
            },
        },
        {
            id = "quirk_pragmatic",
            label = "Everything trades well when people get nervous.",
            say = {
                "Suit yourself - even stuff you skip still trades well down the road.",
                "Everything's worth carrying if somebody else is desperate enough for it.",
            },
            aiBias = { materialism = 3, guarded = 2, caution = 1 },
            replies = {
                {
                    id = "amb_quirk_r_prag",
                    tier = "fallback",
                    lines = {
                        "Can't argue with that math. Pack space is the only real limit.",
                        "True enough - weight's the only thing keeping me picky.",
                    },
                    effects = { respect = 1 },
                    done = true,
                },
            },
        },
    },
})

-- ============================================================================
-- 2. WORLD RUMOR BANTER (provenance + belief appraisal)
-- ============================================================================
Stories.Define({
    id = "core.ambient.world_rumor",
    owner = "PsychopatzCore",
    maxDepth = 3,
    trigger = { intent = "AMBIENT_BANTER", subject = "WORLD_NEWS" },
    cooldownMs = 150000,

    opening = {
        {
            id = "amb_rumor_witnessed",
            when = { provenance = "witnessed", requiresTokens = { "slot.subject", "slot.location" } },
            lines = {
                "Saw {slot.subject} with my own eyes over near {slot.location} {slot.time}.",
                "No rumor - I watched {slot.subject} moving by {slot.location} {slot.time}.",
            },
        },
        {
            id = "amb_rumor_radio",
            when = { provenance = "radio", requiresTokens = { "slot.channel", "slot.claim" } },
            lines = {
                "Caught {slot.channel} on the air - they were talking about {slot.claim}.",
                "Just heard {slot.channel} say something about {slot.claim}.",
            },
        },
        {
            id = "amb_rumor_road",
            when = { requiresTokens = { "slot.subject", "slot.location" } },
            lines = {
                "Word going around is {slot.subject} turned up near {slot.location} {slot.time}.",
                "Heard from folks on the road about {slot.subject} by {slot.location}.",
            },
        },
        {
            id = "amb_rumor_fallback",
            tier = "fallback",
            lines = {
                "Heard word of trouble down the road earlier.",
                "Folks are saying things are getting rougher out past the main strip.",
            },
        },
    },

    choices = {
        {
            id = "rumor_believe",
            label = "Good to know - we'll stay clear of it.",
            say = {
                "Good to know. We'll stay clear of that stretch for now.",
                "Appreciate the heads-up. Best not to walk blind into trouble.",
            },
            aiBias = { caution = 3, compassion = 2, loyalty = 2 },
            replies = {
                {
                    id = "amb_rumor_r_bel_bond",
                    when = { relBond = { "friend", "family", "lover", "spouse" } },
                    lines = {
                        "Glad you trust my word on it. How do you want to play our next move?",
                        "Wouldn't steer you wrong - what's the call from here?",
                    },
                    effects = { trust = 2, familiarity = 1 },
                    action = "share_gossip",
                    choicesRef = "core.sub.squad_next_move",
                },
                {
                    id = "amb_rumor_r_bel",
                    tier = "fallback",
                    lines = {
                        "Smart call. Better an extra mile around than an ambush.",
                        "Copy that. I'll keep an eye on the side roads.",
                    },
                    effects = { trust = 1, familiarity = 1 },
                    action = "share_gossip",
                    choicesRef = "core.sub.squad_next_move",
                },
            },
        },
        {
            id = "rumor_skeptical",
            label = "Half the road chatter is panic and guesswork.",
            say = {
                "Half the stuff going around is panic and guesswork. I'll wait and see.",
                "Could be real, could be somebody jumping at shadows. Stay sharp either way.",
            },
            aiBias = { tactical = 3, guarded = 2, bravery = 1 },
            replies = {
                {
                    id = "amb_rumor_r_skep",
                    tier = "fallback",
                    lines = {
                        "Maybe. Still costs nothing to keep our rifles ready.",
                        "Fair point - just passing along what I heard.",
                    },
                    effects = { respect = 1 },
                    done = true,
                },
            },
        },
        {
            id = "rumor_dismiss",
            label = "Sounds like road gossip - I'll believe it when I see it.",
            say = {
                "Sounds like road gossip to me. Don't buy half of what folks claim anymore.",
                "Yeah, I'll believe that when I see it with my own eyes.",
            },
            aiBias = { aggression = 2, bravery = 2, guarded = 2 },
            replies = {
                {
                    id = "amb_rumor_r_dis",
                    tier = "fallback",
                    lines = {
                        "Suit yourself. Just don't say nobody warned you.",
                        "Hope you're right - saves us a detour.",
                    },
                    effects = { familiarity = 1 },
                    done = true,
                },
            },
        },
    },
})

-- ============================================================================
-- 3. PERSONALITY TELL & DOWNTIME WEATHER BANTER
-- ============================================================================
Stories.Define({
    id = "core.ambient.personality_tell",
    owner = "PsychopatzCore",
    maxDepth = 3,
    trigger = { intent = "AMBIENT_BANTER", subject = "PERSONALITY" },
    cooldownMs = 150000,

    opening = {
        {
            id = "amb_pers_compassion",
            when = { personalityTell = "compassion_high" },
            lines = {
                "Still hate turning away stragglers when they look half-starved.",
                "Hard walking past folks who clearly haven't eaten in days.",
            },
        },
        {
            id = "amb_pers_guarded",
            when = { personalityTell = "sociability_low" },
            lines = {
                "Too many new faces wandering these roads lately. Don't like it.",
                "Every unfamiliar silhouette on the highway makes my trigger finger twitch.",
            },
        },
        {
            id = "amb_pers_fallback",
            tier = "fallback",
            lines = {
                "Hard to tell who's decent anymore until you watch how they handle a tight spot.",
                "Knox Country used to be neighborly. Now everybody sizes you up at fifty yards.",
            },
        },
    },

    choices = {
        {
            id = "pers_soft",
            label = "Holding onto decency is what keeps us human.",
            say = {
                "Still beats turning into the same scavengers we're trying to avoid.",
                "Not every stranger's out to rob us - just keep your wits while helping.",
            },
            aiBias = { compassion = 3, forgiveness = 2, friend = 2 },
            replies = {
                {
                    id = "amb_pers_r_soft",
                    tier = "fallback",
                    lines = {
                        "Glad somebody else still sees it that way.",
                        "Yeah... guess we just pick our moments carefully.",
                    },
                    effects = { approval = 2 },
                    done = true,
                },
            },
        },
        {
            id = "pers_cautious",
            label = "Kindness is fine once the perimeter is clear.",
            say = {
                "You've got too soft a heart for Knox Country - stay sharp first.",
                "Help when we can afford it, not when it gets the crew killed.",
            },
            aiBias = { caution = 3, tactical = 2, loyalty = 2 },
            replies = {
                {
                    id = "amb_pers_r_caut",
                    tier = "fallback",
                    lines = {
                        "Fair enough. Survival comes first, I know.",
                        "Point taken. I'm not dropping my guard.",
                    },
                    effects = { respect = 1 },
                    done = true,
                },
            },
        },
        {
            id = "pers_blunt",
            label = "Worry about our own crew first.",
            say = {
                "Our crew comes first. Strangers can sort out their own mess.",
                "Trust is earned slow out here. Don't hand it out free.",
            },
            aiBias = { aggression = 2, guarded = 3, materialism = 1 },
            replies = {
                {
                    id = "amb_pers_r_blunt_rival",
                    when = { relBond = { "rival", "nemesis" } },
                    lines = {
                        "Easy to talk cold when you're not the one pulling weight. Watch how you say that.",
                        "Figured you'd say that. Always quick to write everybody else off.",
                    },
                    effects = { approval = -2 },
                    choicesRef = "core.sub.deescalate_conflict",
                },
                {
                    id = "amb_pers_r_blunt",
                    tier = "fallback",
                    lines = {
                        "Yeah, I hear you. Keep our circle tight.",
                        "Cold way to live, but I get why you say it.",
                    },
                    effects = { familiarity = 1 },
                    choicesRef = "core.sub.deescalate_conflict",
                },
            },
        },
    },
})

Stories.Define({
    id = "core.ambient.downtime_weather",
    owner = "PsychopatzCore",
    maxDepth = 3,
    trigger = { intent = "AMBIENT_BANTER", subject = "WEATHER" },
    cooldownMs = 150000,

    opening = {
        {
            id = "amb_wx_rain",
            when = { raining = true },
            lines = {
                "Rain's soaking straight through my collar. Makes it hard to hear anything moving.",
                "Mud's going to slow every step if this downpour keeps up all afternoon.",
            },
        },
        {
            id = "amb_wx_cold",
            when = { cold = true },
            lines = {
                "Wind's cutting straight through my coat today.",
                "Fingers are going stiff out here - glad for any dry cover we can get.",
            },
        },
        {
            id = "amb_wx_winter",
            when = { worldEra = "deep_winter" },
            lines = {
                "Never thought a Kentucky winter would feel this unforgiving without heat.",
                "Breath's fogging up fast. Best keep moving before the chill settles in.",
            },
        },
        {
            id = "amb_wx_fallback",
            tier = "fallback",
            lines = {
                "Quiet stretch for once. Almost makes me nervous.",
                "Take five while it's calm - never lasts long out here.",
            },
        },
    },

    choices = {
        {
            id = "wx_steady",
            label = "Don't jinx it - enjoy the quiet while it lasts.",
            say = {
                "Don't jinx it. Enjoy the quiet while it lasts.",
                "Take the breather while we've got it - road's rough enough already.",
            },
            aiBias = { compassion = 2, friend = 2, bravery = 1 },
            replies = {
                {
                    id = "amb_wx_r_steady",
                    tier = "fallback",
                    lines = {
                        "Fair point. Catching my breath while I can.",
                        "Hear you loud and clear. Knocking on wood.",
                    },
                    effects = { morale = 1, familiarity = 1 },
                    done = true,
                },
            },
        },
        {
            id = "wx_alert",
            label = "Keep your boots dry and eyes up.",
            say = {
                "Keep moving when we need to - standing still is how you get caught flat-footed.",
                "Weather's good cover for walkers too. Stay sharp on the flanks.",
            },
            aiBias = { tactical = 3, caution = 2, loyalty = 1 },
            replies = {
                {
                    id = "amb_wx_r_alert_bond",
                    when = { relBond = { "friend", "family", "lover", "spouse" } },
                    lines = {
                        "Always keeping me sharp - alright, what's the play for this stretch?",
                        "Got your six out here. You want to hold tight or sweep the treeline?",
                    },
                    effects = { respect = 2, familiarity = 1 },
                    choicesRef = "core.sub.squad_next_move",
                },
                {
                    id = "amb_wx_r_alert",
                    tier = "fallback",
                    lines = {
                        "Eyes are open. Nobody's sneaking up on us today.",
                        "Got the treeline covered. Relax a second.",
                    },
                    effects = { respect = 1 },
                    choicesRef = "core.sub.squad_next_move",
                },
            },
        },
        {
            id = "wx_grumble",
            label = "I'd trade this weather for a dry porch any day.",
            say = {
                "I'd trade this stretch for a dry roof and a warm stove any day.",
                "Between the dead and the weather, Knox Country doesn't give an inch.",
            },
            aiBias = { guarded = 2, materialism = 1, aggression = 1 },
            replies = {
                {
                    id = "amb_wx_r_grum",
                    tier = "fallback",
                    lines = {
                        "Ain't that the truth. One stop at a time.",
                        "Tell me about it. At least we're still upright.",
                    },
                    effects = { familiarity = 1 },
                    done = true,
                },
            },
        },
    },
})

-- ============================================================================
-- 4. INTERRUPTED-ACTIVITY & DUTY GREETING POOL (0 inline prose in logic)
-- ============================================================================
Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["core.social.interrupted_activity"] = {
            {
                id = "int_act_eating",
                when = { interruptedActivity = "eating" },
                lines = {
                    "Hold on - let me finish this bite. What do you need?",
                    "Just grabbing a quick meal before we move. Make it fast, alright?",
                    "Caught me mid-bite, stranger. Go ahead, I'm listening.",
                },
            },
            {
                id = "int_act_drinking",
                when = { interruptedActivity = "drinking" },
                lines = {
                    "Just grabbing a quick drink. What's on your mind?",
                    "Give me a second to cap this bottle - go ahead.",
                    "Dry stretch out there. What can I do for you?",
                },
            },
            {
                id = "int_act_smoking",
                when = { interruptedActivity = "smoking" },
                lines = {
                    "Taking a quick smoke break. Talk to me.",
                    "Just catching a smoke while it's quiet - what do you need?",
                },
            },
            {
                id = "int_act_reading",
                when = { interruptedActivity = "reading" },
                lines = {
                    "Hold on, let me mark my page. What's up?",
                    "Finally found two quiet minutes to read - go ahead, what do you need?",
                },
            },
            {
                id = "int_act_watch",
                when = { activity = "watch_standing" },
                lines = {
                    "I'm on watch right now - keep it quick so I can keep my eyes up.",
                    "Still pulling perimeter duty here. Say what you need.",
                },
            },
            {
                id = "int_act_packing",
                when = { activity = "packing_up" },
                lines = {
                    "We're packing up to roll out soon - make it quick.",
                    "Already tying down the packs here. What do you need before we move?",
                },
            },
            {
                id = "int_act_fallback",
                tier = "fallback",
                lines = {
                    "Go ahead - I've got a minute.",
                    "What's on your mind?",
                },
            },
        },
    },
})

return true
