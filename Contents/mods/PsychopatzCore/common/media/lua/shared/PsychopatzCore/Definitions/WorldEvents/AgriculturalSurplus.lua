-- Starter Core World Event Archetype: Agricultural Surplus.
local Archetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"

Archetypes.Register("agricultural_surplus", {
    schemaVersion = 1,
    sourceMod = "PsychopatzCore",
    label = "Harvest Surplus",
    category = "economic",
    allowedScopes = { "settlement", "region" },
    allowPlayerBase = true,
    weight = 14,
    durationHours = 60,
    cooldownHours = 120,
    severity = 0.35,
    mutuallyExclusiveWith = { "food_crisis", "winter_freeze" },
    semanticTags = { "food", "surplus", "harvest", "positive" },
    triggers = {
        {
            kind = "storyteller",
            conditions = {
                type = "all",
                rules = {
                    { type = "resource_ratio", resource = "food", op = ">=", value = 0.55 },
                    { type = "season", inList = { "Spring", "Summer", "Autumn" } },
                },
            },
        },
    },
    effects = {
        foodAvailabilityPressure = -0.45,
        moralePressure = -0.25,
        tradeScarcity = -0.20,
        scavengingYieldMultiplier = 1.15,
    },
    resourceShocks = { food = 8 },
    presentation = {
        headlineKey = "IGUI_PC_WE_AgriSurplus_Headline",
        headlineFallback = "Harvest Surplus at {scopeLabel}",
        descriptionKey = "IGUI_PC_WE_AgriSurplus_Desc",
        factSummary = "A strong local harvest has filled storehouses at {scopeLabel}, easing food prices.",
        radioChannel = "trade",
        gossipTopic = "event.agricultural_surplus",
        importance = 2,
    },
})

return Archetypes.Get("agricultural_surplus")
