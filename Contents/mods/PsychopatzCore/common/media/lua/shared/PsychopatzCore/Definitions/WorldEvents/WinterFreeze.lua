-- Starter Core World Event Archetype: Winter Freeze (regional weather shock).
local Archetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"

Archetypes.Register("winter_freeze", {
    schemaVersion = 1,
    sourceMod = "PsychopatzCore",
    label = "Severe Cold Snap",
    category = "weather",
    allowedScopes = { "region", "global" },
    allowGlobal = true,
    allowPlayerBase = true,
    weight = 9,
    durationHours = 72,
    cooldownHours = 144,
    severity = 0.68,
    mutuallyExclusiveWith = { "agricultural_surplus" },
    semanticTags = { "weather", "cold", "fuel", "food" },
    triggers = {
        { kind = "vanilla", key = "weather.season_transition", conditions = { type = "season", eq = "Winter" } },
        { kind = "vanilla", key = "weather.severe_storm" },
        { kind = "storyteller", conditions = { type = "season", inList = { "Winter", "Autumn" } } },
    },
    effects = {
        upkeepDrainMultiplier = 1.30,
        foodAvailabilityPressure = 0.40,
        travelRisk = 0.45,
        caravanRisk = 0.35,
        scavengingYieldMultiplier = 0.80,
    },
    presentation = {
        headlineKey = "IGUI_PC_WE_WinterFreeze_Headline",
        headlineFallback = "Severe Cold Snap across {scopeLabel}",
        descriptionKey = "IGUI_PC_WE_WinterFreeze_Desc",
        factSummary = "Biting cold across {scopeLabel} has raised heating and ration drain while slowing travel.",
        radioChannel = "weather",
        gossipTopic = "event.winter_freeze",
        importance = 3,
    },
})

return Archetypes.Get("winter_freeze")
