-- Starter Core World Event Archetype: Food Crisis (2-stage: Shortage -> Famine).
local Archetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"

Archetypes.Register("food_crisis", {
    schemaVersion = 1,
    sourceMod = "PsychopatzCore",
    label = "Food Crisis",
    category = "resource",
    allowedScopes = { "settlement", "region" },
    allowPlayerBase = false,
    weight = 14,
    durationHours = 72,
    cooldownHours = 96,
    severity = 0.72,
    mutuallyExclusiveWith = { "agricultural_surplus", "trade_boom" },
    semanticTags = { "food", "shortage", "crisis", "relief_target" },
    triggers = {
        { kind = "pressure", key = "starving" },
        { kind = "market_stress", key = "food" },
        { kind = "storyteller", conditions = { type = "resource_ratio", resource = "food", op = "<=", value = 0.45 } },
    },
    stages = {
        {
            label = "Rationing",
            durationHours = 36,
            effects = {
                foodAvailabilityPressure = 0.55,
                scavengingYieldMultiplier = 0.78,
                upkeepDrainMultiplier = 1.15,
                tradeScarcity = 0.35,
                moralePressure = 0.25,
            },
        },
        {
            label = "Famine",
            durationHours = 36,
            effects = {
                foodAvailabilityPressure = 0.95,
                scavengingYieldMultiplier = 0.60,
                upkeepDrainMultiplier = 1.35,
                tradeScarcity = 0.60,
                moralePressure = 0.55,
            },
            resourceShocks = { food = -6 },
        },
    },
    resolution = {
        clearWhenPressureAbsent = { "starving" },
        progressGoals = {
            { metric = "deliver:food", target = 25, label = "Deliver food supplies" },
        },
        rewards = {
            minContributionRatio = 0.25,
            standingDelta = 15,
            traderTrustDelta = 12,
            bountyMultiplier = 1.38,
        },
        onResolve = {
            resourceShocks = { food = 10 },
            followUpEventID = "relief_recovery",
        },
        onExpireUnresolved = {
            escalateToEventID = "refugee_influx",
            targetScope = "nearest_friendly_settlement",
        },
    },
    presentation = {
        headlineKey = "IGUI_PC_WE_FoodCrisis_Headline",
        headlineFallback = "Food Crisis at {scopeLabel}",
        descriptionKey = "IGUI_PC_WE_FoodCrisis_Desc",
        factSummary = "{scopeLabel} is rationing dwindling food reserves and paying extra for provisions.",
        radioChannel = "trade",
        gossipTopic = "event.food_crisis",
        importance = 4,
    },
})

return Archetypes.Get("food_crisis")
