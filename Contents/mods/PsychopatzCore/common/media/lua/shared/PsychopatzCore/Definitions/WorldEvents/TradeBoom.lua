-- Starter Core World Event Archetype: Trade Boom (positive prosperity wave).
local Archetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"

Archetypes.Register("trade_boom", {
    schemaVersion = 1,
    sourceMod = "PsychopatzCore",
    label = "Trade Boom",
    category = "economic",
    allowedScopes = { "settlement", "region" },
    allowPlayerBase = true,
    weight = 12,
    durationHours = 60,
    cooldownHours = 120,
    severity = 0.30,
    mutuallyExclusiveWith = { "food_crisis", "water_crisis", "medical_outbreak", "post_raid_strain", "trade_disruption" },
    semanticTags = { "trade", "prosperity", "positive" },
    triggers = {
        { kind = "pressure", key = "booming" },
        { kind = "storyteller", conditions = { kind = "wealth_band", anyOf = { "prosperous", "opulent" } } },
    },
    effects = {
        tradeScarcity = -0.45,
        moralePressure = -0.30,
        recruitmentMultiplier = 1.35,
        caravanRisk = -0.20,
    },
    presentation = {
        headlineKey = "IGUI_PC_WE_TradeBoom_Headline",
        headlineFallback = "Trade Boom at {scopeLabel}",
        descriptionKey = "IGUI_PC_WE_TradeBoom_Desc",
        factSummary = "Steady caravan traffic at {scopeLabel} has boosted morale, stock variety, and recruitment.",
        radioChannel = "trade",
        gossipTopic = "event.trade_boom",
        importance = 2,
    },
})

return Archetypes.Get("trade_boom")
