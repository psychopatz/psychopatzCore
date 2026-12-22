-- Core memory & gossip reaction pools (corpse, revenge, death, sighting, praise,
-- warnings). Distinguishes firsthand sightings from secondhand rumors.
-- Self-registering Lua Dialogue pack. Pure ASCII, domain-neutral.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["corpse.comrade"] = {
            {
                id = "corpse_comrade_admire",
                when = { relationQuadrant = "admire", requiresTokens = { "target.name" } },
                lines = {
                    "Not {target.name}... damn it, you were one of the best we had.",
                    "Rest easy, {target.name}. We won't forget how you stood by us.",
                },
            },
            {
                id = "corpse_comrade_cold",
                when = { stance = "negative", requiresTokens = { "target.name" } },
                lines = {
                    "One less pair of hands. Grab what's usable from {target.name} and keep moving.",
                },
            },
            {
                id = "corpse_comrade_default",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = {
                    "One less of us, {target.name}. Damn.",
                    "Not {target.name}... hate losing one of our own.",
                },
            },
        },
        ["corpse.friend"] = {
            {
                id = "corpse_friend_warm",
                when = { stance = "positive", requiresTokens = { "target.name" } },
                lines = {
                    "No... {target.name}, we were supposed to make it out of Kentucky together.",
                    "Damn it, {target.name}... you watched my back and I couldn't save you.",
                },
            },
            {
                id = "corpse_friend_default",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = {
                    "We were supposed to get through this together, {target.name}.",
                    "Damn it, {target.name}... you didn't deserve this.",
                },
            },
        },
        ["corpse.hostile"] = {
            {
                id = "corpse_hostile_nemesis",
                when = { relBond = "nemesis", requiresTokens = { "target.name" } },
                lines = {
                    "Finally in the dirt, {target.name}. Should've happened sooner.",
                    "Rot right there, {target.name}. We're finally even.",
                },
            },
            {
                id = "corpse_hostile_default",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = {
                    "So this is how it ends for you, {target.name}.",
                    "Guess your luck finally ran out, {target.name}.",
                },
            },
        },
        ["corpse.neutral"] = {
            {
                id = "corpse_neutral_warm",
                when = { stance = "positive", requiresTokens = { "target.name" } },
                lines = {
                    "Poor soul... didn't even know you, {target.name}, and it still hurts to see.",
                },
            },
            {
                id = "corpse_neutral_cold",
                when = { stance = "negative", requiresTokens = { "target.name" } },
                lines = {
                    "Another body on the road. Check {target.name}'s pockets and move on.",
                },
            },
            {
                id = "corpse_neutral_default",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = {
                    "I didn't know you, {target.name}. You deserved better.",
                    "Rough way to go, {target.name}.",
                },
            },
        },
        ["corpse.relative"] = {
            {
                id = "corpse_relative_lover",
                when = { relBond = { "lover", "spouse" }, requiresTokens = { "target.name" } },
                lines = {
                    "No, no, please not {target.name}... don't leave me alone in this world!",
                    "God damn it, {target.name}... I loved you!",
                },
            },
            {
                id = "corpse_relative_estranged",
                when = { bondClass = "family", isEstranged = true, requiresTokens = { "target.name" } },
                lines = {
                    "We never even fixed things, {target.name}... damn it.",
                    "Thought I hated you, {target.name}, and it still hits like a brick.",
                },
            },
            {
                id = "corpse_relative_default",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = {
                    "No, {target.name}. You were family.",
                    "God damn it, {target.name}... not my own blood.",
                },
            },
        },

        ["corpse.revenge.comrade"] = {
            {
                id = "corpse_rev_comrade_rough",
                when = { voiceRegister = "rough", requiresTokens = { "slot.killer.name", "target.name" } },
                lines = {
                    "{slot.killer.name} put {target.name} in the dirt. Next time I see them, I'm emptying the mag.",
                },
            },
            {
                id = "corpse_rev_comrade",
                tier = "fallback",
                when = { requiresTokens = { "slot.killer.name", "target.name", "slot.faction.name" } },
                lines = {
                    "Damn {slot.killer.name}. {target.name} stood with {slot.faction.name} - we'll answer for this.",
                },
            },
        },
        ["corpse.revenge.friend"] = {
            {
                id = "corpse_rev_friend",
                tier = "fallback",
                when = { requiresTokens = { "slot.killer.name", "target.name" } },
                lines = {
                    "Damn {slot.killer.name}. {target.name} was my friend, and this will cost you.",
                    "I'll remember your face, {slot.killer.name}. You don't kill {target.name} and walk free.",
                },
            },
        },
        ["corpse.revenge.relative"] = {
            {
                id = "corpse_rev_relative_lover",
                when = { relBond = { "lover", "spouse" }, requiresTokens = { "slot.killer.name", "target.name" } },
                lines = {
                    "{slot.killer.name} took {target.name} from me. I swear I'll hunt them across all of Knox County.",
                },
            },
            {
                id = "corpse_rev_relative",
                tier = "fallback",
                when = { requiresTokens = { "slot.killer.name", "target.name" } },
                lines = {
                    "Damn it, {slot.killer.name}. You took {target.name} from their family. This won't go unanswered.",
                    "Blood for blood, {slot.killer.name}. You killed {target.name} - you're dead to me.",
                },
            },
        },

        ["death.report"] = {
            {
                id = "death_report_firsthand_kin",
                when = { firsthand = true, bondClass = { "family", "lover" }, isEstranged = false, requiresTokens = { "target.name" } },
                lines = { "I watched {target.name} fall right in front of me... couldn't reach them in time." },
            },
            {
                id = "death_report_firsthand",
                when = { firsthand = true, requiresTokens = { "target.name" } },
                lines = { "I saw it happen - {target.name} didn't make it out." },
            },
            {
                id = "death_report_cold",
                when = { stance = "negative", requiresTokens = { "target.name" } },
                lines = { "Heard {target.name} finally ran out of luck out there." },
            },
            {
                id = "death_report_default",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = {
                    "Word is {target.name} didn't make it back.",
                    "I heard {target.name} didn't survive the run.",
                },
            },
        },
        ["death.sacrifice"] = {
            {
                id = "death_sacrifice_warm",
                when = { stance = "positive", requiresTokens = { "target.name" } },
                lines = {
                    "{target.name} held that doorway so the rest of us could live. Won't ever forget that.",
                },
            },
            {
                id = "death_sacrifice_default",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = {
                    "They say {target.name} stayed behind so the rest could get clear.",
                    "Word's going around that {target.name} bought time for everyone else.",
                },
            },
        },

        ["negative.mockery.gear"] = {
            {
                id = "gossip_mock_gear",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = { "Someone says {target.name} can't even keep track of their own gear." },
            },
        },
        ["negative.mockery.retreat"] = {
            {
                id = "gossip_mock_retreat",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = { "{target.name} talked big, then bolted when it mattered." },
            },
        },
        ["negative.suspicion.story"] = {
            {
                id = "gossip_susp_story",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = { "Watch {target.name} - their story keeps changing." },
            },
        },
        ["negative.warning.abandoned"] = {
            {
                id = "gossip_warn_abandoned",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = { "{target.name} left someone behind when the dead closed in." },
            },
        },
        ["negative.warning.danger"] = {
            {
                id = "gossip_warn_danger_firsthand",
                when = { firsthand = true, requiresTokens = { "slot.place.name" } },
                lines = { "Steer clear of {slot.place.name} - saw trouble there myself." },
            },
            {
                id = "gossip_warn_danger",
                tier = "fallback",
                when = { requiresTokens = { "slot.place.name" } },
                lines = {
                    "People spotted danger near {slot.place.name}.",
                    "Word's going around to avoid {slot.place.name} for now.",
                },
            },
        },
        ["neutral.horde_survival"] = {
            {
                id = "gossip_horde_survival",
                tier = "fallback",
                lines = {
                    "Barely got clear when a whole horde came down on me.",
                    "Outran a thick pack not long ago - still catching my breath.",
                },
            },
        },
        ["neutral.sighting"] = {
            {
                id = "gossip_sighting_firsthand",
                when = { firsthand = true, requiresTokens = { "target.name", "slot.place.name" } },
                lines = { "Spotted {target.name} over near {slot.place.name} myself." },
            },
            {
                id = "gossip_sighting",
                tier = "fallback",
                when = { requiresTokens = { "target.name", "slot.place.name" } },
                lines = { "Word is {target.name} was seen near {slot.place.name}." },
            },
        },
        ["positive.praise.help"] = {
            {
                id = "gossip_praise_help",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = { "{target.name}'s been looking out for folks around here." },
            },
        },
        ["positive.protection"] = {
            {
                id = "gossip_protection",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = { "{target.name} stepped up when things went sideways." },
            },
        },
        ["positive.rescue.return"] = {
            {
                id = "gossip_rescue_return",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = { "{target.name} got someone home alive." },
            },
        },
        ["positive.sympathy.loss"] = {
            {
                id = "gossip_sympathy_loss",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = { "Heard what happened to {target.name}. Hope they're holding up." },
            },
        },
    },
})
