-- Starter Core World Event Archetype: Bandit Targeting (spatial map event + roadblock).
local Archetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"

Archetypes.Register("bandit_targeting", {
    schemaVersion = 1,
    sourceMod = "PsychopatzCore",
    label = "Bandit Targeting",
    category = "security",
    allowedScopes = { "settlement", "region" },
    allowPlayerBase = false,
    weight = 11,
    durationHours = 54,
    cooldownHours = 96,
    severity = 0.76,
    mutuallyExclusiveWith = { "relief_recovery" },
    semanticTags = { "security", "bandit", "spatial", "caravan_threat" },
    triggers = {
        { kind = "pressure", key = "rich_target", conditions = { kind = "pressure_tag", tag = "unfortified" } },
        { kind = "storyteller", conditions = { kind = "wealth_band", anyOf = { "established", "prosperous", "opulent" } } },
    },
    spatial = {
        mapEventType = "roadblock",
        materializerKind = "BANDIT_ROADBLOCK",
        radius = 65,
    },
    effects = {
        caravanRisk = 0.75,
        raidFrequencyMultiplier = 1.50,
        hostileActivityMultiplier = 1.35,
        travelRisk = 0.55,
        ammoDemand = 0.45,
    },
    resolution = {
        progressGoals = {
            { metric = "clear_scene", target = 1, label = "Clear bandit staging post" },
            { metric = "deliver:materials", target = 20, label = "Deliver fortification materials" },
        },
        onResolve = {
            followUpEventID = "relief_recovery",
        },
    },
    presentation = {
        headlineKey = "IGUI_PC_WE_BanditTargeting_Headline",
        headlineFallback = "Bandits Probing {scopeLabel}",
        descriptionKey = "IGUI_PC_WE_BanditTargeting_Desc",
        factSummary = "Raider scouts have been spotted along approach roads near {scopeLabel}, threatening trade convoys.",
        radioChannel = "emergency",
        gossipTopic = "event.bandit_targeting",
        importance = 4,
    },
})

return Archetypes.Get("bandit_targeting")
