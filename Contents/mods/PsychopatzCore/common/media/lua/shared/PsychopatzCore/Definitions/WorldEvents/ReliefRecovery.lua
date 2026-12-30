-- Starter Core World Event Archetype: Relief & Recovery (chain-only positive aftermath).
local Archetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"

Archetypes.Register("relief_recovery", {
    schemaVersion = 1,
    sourceMod = "PsychopatzCore",
    label = "Relief & Recovery",
    category = "social",
    allowedScopes = { "settlement", "region" },
    allowPlayerBase = true,
    weight = 0,
    durationHours = 24,
    cooldownHours = 48,
    severity = 0.25,
    bypassQuiet = true,
    mutuallyExclusiveWith = { "medical_outbreak", "bandit_targeting" },
    semanticTags = { "relief", "recovery", "positive" },
    triggers = {},
    effects = {
        moralePressure = -0.45,
        upkeepDrainMultiplier = 0.85,
        tradeScarcity = -0.20,
        recruitmentMultiplier = 1.20,
    },
    presentation = {
        headlineKey = "IGUI_PC_WE_ReliefRecovery_Headline",
        headlineFallback = "Relief Reaches {scopeLabel}",
        descriptionKey = "IGUI_PC_WE_ReliefRecovery_Desc",
        factSummary = "Fresh aid has stabilized {scopeLabel}, lifting spirits and easing local upkeep strain.",
        radioChannel = "general",
        gossipTopic = "event.relief_recovery",
        importance = 2,
    },
})

return Archetypes.Get("relief_recovery")
