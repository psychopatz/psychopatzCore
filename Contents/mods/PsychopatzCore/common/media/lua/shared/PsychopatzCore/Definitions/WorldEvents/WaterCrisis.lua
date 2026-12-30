-- Starter Core World Event Archetype: Water Crisis (2-stage: Warning -> Dry Cisterns).
local Archetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"

Archetypes.Register("water_crisis", {
    schemaVersion = 1,
    sourceMod = "PsychopatzCore",
    label = "Water Shortage",
    category = "resource",
    allowedScopes = { "settlement", "region" },
    allowPlayerBase = false,
    weight = 12,
    durationHours = 64,
    cooldownHours = 96,
    severity = 0.75,
    mutuallyExclusiveWith = { "trade_boom" },
    semanticTags = { "water", "shortage", "crisis", "relief_target" },
    triggers = {
        { kind = "pressure", key = "dehydrated" },
        { kind = "vanilla", key = "utilities.water_shutoff" },
        { kind = "market_stress", key = "water" },
        { kind = "storyteller", conditions = { type = "resource_ratio", resource = "water", op = "<=", value = 0.40 } },
    },
    stages = {
        {
            label = "Low Cisterns",
            durationHours = 32,
            effects = {
                waterAvailabilityPressure = 0.60,
                upkeepDrainMultiplier = 1.15,
                moralePressure = 0.25,
                tradeScarcity = 0.25,
            },
        },
        {
            label = "Dry Wells",
            durationHours = 32,
            effects = {
                waterAvailabilityPressure = 1.00,
                upkeepDrainMultiplier = 1.30,
                moralePressure = 0.50,
                tradeScarcity = 0.50,
                medicalDemand = 0.30,
            },
            resourceShocks = { water = -6 },
        },
    },
    resolution = {
        clearWhenPressureAbsent = { "dehydrated" },
        progressGoals = {
            { metric = "deliver:water", target = 25, label = "Deliver clean water" },
        },
        rewards = {
            minContributionRatio = 0.25,
            standingDelta = 15,
            traderTrustDelta = 12,
            bountyMultiplier = 1.42,
        },
        onResolve = {
            resourceShocks = { water = 10 },
            followUpEventID = "relief_recovery",
        },
    },
    presentation = {
        headlineKey = "IGUI_PC_WE_WaterCrisis_Headline",
        headlineFallback = "Water Shortage at {scopeLabel}",
        descriptionKey = "IGUI_PC_WE_WaterCrisis_Desc",
        factSummary = "{scopeLabel} cisterns are running dry; clean water and rain-catch materials are urgently needed.",
        radioChannel = "emergency",
        gossipTopic = "event.water_crisis",
        importance = 4,
    },
})

return Archetypes.Get("water_crisis")
