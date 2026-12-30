-- Starter Core World Event Archetype: Trade Disruption (spatial corridor hazard).
local Archetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"

Archetypes.Register("trade_disruption", {
    schemaVersion = 1,
    sourceMod = "PsychopatzCore",
    label = "Trade Corridor Blocked",
    category = "economic",
    allowedScopes = { "settlement", "region" },
    allowPlayerBase = false,
    weight = 12,
    durationHours = 48,
    cooldownHours = 84,
    severity = 0.62,
    mutuallyExclusiveWith = { "trade_boom" },
    semanticTags = { "trade", "corridor", "spatial", "scarcity" },
    triggers = {
        { kind = "storyteller", conditions = { type = "world_age", minHours = 24 } },
    },
    spatial = {
        mapEventType = "roadblock",
        materializerKind = "ROAD_HAZARD",
        radius = 55,
    },
    effects = {
        caravanRisk = 0.65,
        tradeScarcity = 0.60,
        travelRisk = 0.45,
        materialsDecayPressure = 0.25,
    },
    resolution = {
        progressGoals = {
            { metric = "clear_scene", target = 1, label = "Clear blocked corridor" },
            { metric = "deliver:fuel", target = 15, label = "Deliver detour fuel" },
        },
        onResolve = {
            followUpEventID = "relief_recovery",
        },
    },
    presentation = {
        headlineKey = "IGUI_PC_WE_TradeDisruption_Headline",
        headlineFallback = "Trade Routes Disrupted near {scopeLabel}",
        descriptionKey = "IGUI_PC_WE_TradeDisruption_Desc",
        factSummary = "Wreckage and stragglers have bottlenecked supply roads around {scopeLabel}, slowing caravans.",
        radioChannel = "trade",
        gossipTopic = "event.trade_disruption",
        importance = 3,
    },
})

return Archetypes.Get("trade_disruption")
