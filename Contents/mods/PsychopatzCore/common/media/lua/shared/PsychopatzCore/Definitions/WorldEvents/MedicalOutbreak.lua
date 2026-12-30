-- Starter Core World Event Archetype: Medical Outbreak.
local Archetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"

Archetypes.Register("medical_outbreak", {
    schemaVersion = 1,
    sourceMod = "PsychopatzCore",
    label = "Medical Outbreak",
    category = "resource",
    allowedScopes = { "settlement", "region" },
    allowPlayerBase = false,
    weight = 10,
    durationHours = 56,
    cooldownHours = 120,
    severity = 0.78,
    mutuallyExclusiveWith = { "trade_boom", "relief_recovery" },
    semanticTags = { "medical", "outbreak", "crisis", "relief_target" },
    triggers = {
        { kind = "pressure", key = "low_medical" },
        { kind = "market_stress", key = "medical" },
        { kind = "storyteller", conditions = { type = "resource_ratio", resource = "medical", op = "<=", value = 0.35 } },
    },
    effects = {
        medicalDemand = 0.90,
        upkeepDrainMultiplier = 1.25,
        moralePressure = 0.45,
        recruitmentMultiplier = 0.70,
        tradeScarcity = 0.30,
    },
    resourceShocks = { medical = -4 },
    resolution = {
        clearWhenPressureAbsent = { "low_medical" },
        progressGoals = {
            { metric = "deliver:medical", target = 15, label = "Deliver medical supplies" },
        },
        rewards = {
            minContributionRatio = 0.25,
            standingDelta = 16,
            traderTrustDelta = 14,
            bountyMultiplier = 1.45,
        },
        onResolve = {
            resourceShocks = { medical = 8 },
            followUpEventID = "relief_recovery",
        },
    },
    presentation = {
        headlineKey = "IGUI_PC_WE_MedicalOutbreak_Headline",
        headlineFallback = "Medical Outbreak at {scopeLabel}",
        descriptionKey = "IGUI_PC_WE_MedicalOutbreak_Desc",
        factSummary = "Illness has strained clinics at {scopeLabel}, driving urgent demand for bandages and medicine.",
        radioChannel = "emergency",
        gossipTopic = "event.medical_outbreak",
        importance = 4,
    },
})

return Archetypes.Get("medical_outbreak")
