-- Starter Core World Event Archetype: Bandit Targeting (100% world-grounded).
-- Requires a real nearby hostile SurvivorWorld group (LOOTER/RAIDER/BANDIT or
-- hostile stance); binds that exact group onto an approach-corridor roadblock,
-- auto-resolves when eliminated/routed, and launches a real raid if ignored.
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
    worldBinding = {
        kind = "hostile_group",
        maxDistance = 550,
        minLivingMembers = 2,
        required = true,
        anchorMode = "approach_corridor",
        resolveWhen = { casualtyRatio = 0.75, distanceGt = 700 },
    },
    triggers = {
        {
            kind = "pressure",
            key = "rich_target",
            conditions = {
                all = {
                    { kind = "pressure_tag", tag = "unfortified" },
                    { kind = "nearby_hostile_group", maxDistance = 550 },
                },
            },
        },
        {
            kind = "storyteller",
            conditions = {
                all = {
                    { kind = "wealth_band", anyOf = { "established", "prosperous", "opulent" } },
                    { kind = "nearby_hostile_group", maxDistance = 550 },
                },
            },
        },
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
            { metric = "clear_scene", target = 1, label = "Eliminate or drive off hostiles" },
            { metric = "deliver:materials", target = 20, label = "Deliver fortification materials" },
        },
        rewards = {
            minContributionRatio = 0.25,
            standingDelta = 18,
            traderTrustDelta = 14,
            bountyMultiplier = 1.40,
        },
        onResolve = {
            followUpEventID = "relief_recovery",
        },
        onExpireUnresolved = {
            dispatchAction = "launch_bound_raid",
        },
    },
    presentation = {
        headlineKey = "IGUI_PC_WE_BanditTargeting_Headline",
        headlineFallback = "Bandits Probing {scopeLabel}",
        descriptionKey = "IGUI_PC_WE_BanditTargeting_Desc",
        factSummary = "Armed hostiles are staging along approach roads near {scopeLabel}, threatening trade convoys.",
        radioChannel = "emergency",
        gossipTopic = "event.bandit_targeting",
        importance = 4,
    },
})

return Archetypes.Get("bandit_targeting")
