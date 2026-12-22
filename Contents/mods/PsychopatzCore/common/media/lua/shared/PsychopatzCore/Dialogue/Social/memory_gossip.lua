-- Core memory & gossip reaction pools (corpse, revenge, death, sighting, praise,
-- warnings). Distinguishes firsthand sightings from secondhand rumors.
-- Consolidates core_memory_gossip_*.convo. Pure ASCII, domain-neutral.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["corpse.comrade"] = {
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
                id = "corpse_relative_default",
                tier = "fallback",
                when = { requiresTokens = { "target.name" } },
                lines = {
                    "No, {target.name}. You were family.",
                    "God damn it, {target.name}... not family.",
                },
            },
        },

        ["corpse.revenge.comrade"] = {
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
                },
            },
        },
        ["corpse.revenge.relative"] = {
            {
                id = "corpse_rev_relative",
                tier = "fallback",
                when = { requiresTokens = { "slot.killer.name", "target.name" } },
                lines = {
                    "Damn it, {slot.killer.name}. You took {target.name} from their family. This won't go unanswered.",
                },
            },
        },

        ["death.report"] = {
            {
                id = "death_report_firsthand",
                when = { firsthand = true, requiresTokens = { "target.name" } },
                lines = { "I saw it happen - {target.name} didn't make it out." },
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
