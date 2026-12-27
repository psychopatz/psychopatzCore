-- Shared environmental and physical context hooks for PsychopatzCore Dialogue.
-- Self-registering pure data pack (Kahlua2-safe Lua 5.1, strictly domain-neutral).

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "PsychopatzCore",
    poolMeta = {
        ["actor.context.hook"] = { feelingPolicy = "composed" },
    },
    pools = {
        ["actor.context.hook"] = {
            {
                id = "env_injured",
                when = { envTopic = "injured" },
                lines = {
                    "Excuse me if I'm short - took a knock not long ago.",
                    "Still shaking off a bad scrape, so keep it steady.",
                    "Could use a quiet minute to patch myself up, honestly.",
                },
            },
            {
                id = "env_fog",
                when = { envTopic = "fog" },
                lines = {
                    "Can barely see down the block in this fog.",
                    "This soup makes it real easy to miss something coming.",
                    "Fog's hanging thick today. Keep your eyes peeled.",
                    "Hate moving when the haze sits this low.",
                },
            },
            {
                id = "env_rain",
                when = { envTopic = "rain" },
                lines = {
                    "Raining hard enough to drown out footsteps.",
                    "At least the rain keeps the dust down.",
                    "Soaked through already - weather's doing us no favors.",
                    "Good day to stay under a roof if you can.",
                },
            },
            {
                id = "env_snow",
                when = { envTopic = "snow" },
                lines = {
                    "Snow leaves tracks for anything with eyes to follow.",
                    "Can't feel my fingers half the time in this weather.",
                    "Roads turn slick fast once the snow packs down.",
                },
            },
            {
                id = "env_cold",
                when = { envTopic = "cold" },
                lines = {
                    "Bitter cold out here. Hard to stay sharp.",
                    "Cold cuts right through a jacket today.",
                    "Wish I had a stove to sit beside right now.",
                },
            },
            {
                id = "env_wind",
                when = { envTopic = "wind" },
                lines = {
                    "Wind's howling today. Makes it harder to hear them coming.",
                    "Gusts keep rattling everything down the block.",
                    "Hard to keep your bearings when the wind picks up like this.",
                },
            },
            {
                id = "env_hot",
                when = { envTopic = "hot" },
                lines = {
                    "Heat like this wears you down fast out here.",
                    "Brutal sun today - easy to burn through your water.",
                    "Air feels heavy enough to chew on.",
                },
            },
            {
                id = "env_clear",
                when = { envTopic = "clear" },
                lines = {
                    "Clear skies for once. Makes the road easier to read.",
                    "Nice enough weather, if you ignore everything else going on.",
                    "Good visibility today - small mercies.",
                },
            },
            {
                id = "env_night",
                when = { envTopic = "night" },
                lines = {
                    "Getting dark fast - not the hour to linger outside.",
                    "Night brings the worst things out on the roads.",
                    "Hard to tell friend from trouble once the light drops.",
                    "Keep your voice down out here after dusk.",
                },
            },
            {
                id = "env_tired",
                when = { envTopic = "tired" },
                lines = {
                    "Been on my feet too long today.",
                    "Running low on sleep, so bear with me.",
                    "Could really use a proper rest before dark.",
                },
            },
        },
    },
})
