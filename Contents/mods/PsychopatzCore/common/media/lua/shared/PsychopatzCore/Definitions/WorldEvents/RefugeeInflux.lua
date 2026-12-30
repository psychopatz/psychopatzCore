-- Starter Core World Event Archetype: Refugee Influx (1-hop neighbor chain ripple).
-- Triggered on the nearest surviving settlement when a neighbor collapses or
-- suffers an unresolved famine: adds pressure for food/water/materials.
local Archetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"

Archetypes.Register("refugee_influx", {
    schemaVersion = 1,
    sourceMod = "PsychopatzCore",
    label = "Refugee Influx",
    category = "social",
    allowedScopes = { "settlement" },
    allowPlayerBase = false,
    weight = 0,
    durationHours = 60,
    cooldownHours = 120,
    severity = 0.58,
    bypassQuiet = true,
    semanticTags = { "refugees", "social", "food", "materials", "relief_target" },
    triggers = {
        { kind = "outcome", key = "settlement_collapsed" },
    },
    effects = {
        upkeepDrainMultiplier = 1.25,
        foodAvailabilityPressure = 0.45,
        materialsDecayPressure = 0.40,
        recruitmentMultiplier = 1.45,
        moralePressure = 0.20,
    },
    resolution = {
        progressGoals = {
            { metric = "deliver:food", target = 20, label = "Deliver food for refugees" },
            { metric = "deliver:materials", target = 20, label = "Deliver shelter materials" },
        },
        rewards = {
            minContributionRatio = 0.25,
            standingDelta = 16,
            traderTrustDelta = 10,
            bountyMultiplier = 1.30,
        },
        onResolve = {
            resourceShocks = { food = 6, materials = 8 },
            followUpEventID = "relief_recovery",
        },
    },
    presentation = {
        headlineKey = "IGUI_PC_WE_RefugeeInflux_Headline",
        headlineFallback = "Displaced Survivors Arrive at {scopeLabel}",
        descriptionKey = "IGUI_PC_WE_RefugeeInflux_Desc",
        factSummary = "Survivors fleeing nearby turmoil have arrived at {scopeLabel}, straining food and shelter supplies.",
        radioChannel = "general",
        gossipTopic = "event.refugee_influx",
        importance = 3,
    },
})

return Archetypes.Get("refugee_influx")
