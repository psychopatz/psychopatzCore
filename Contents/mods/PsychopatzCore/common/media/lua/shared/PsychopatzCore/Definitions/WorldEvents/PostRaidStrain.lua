-- Starter Core World Event Archetype: Post-Raid Strain (organic outcome follow-up).
local Archetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"

Archetypes.Register("post_raid_strain", {
    schemaVersion = 1,
    sourceMod = "PsychopatzCore",
    label = "Post-Raid Strain",
    category = "security",
    allowedScopes = { "settlement" },
    allowPlayerBase = false,
    weight = 0,
    durationHours = 48,
    cooldownHours = 72,
    severity = 0.70,
    bypassQuiet = true,
    mutuallyExclusiveWith = { "trade_boom" },
    semanticTags = { "security", "raid", "ammo", "medical", "relief_target" },
    triggers = {
        { kind = "outcome", key = "raid_decisive" },
        { kind = "outcome", key = "raid_repelled" },
    },
    effects = {
        ammoDemand = 0.75,
        medicalDemand = 0.60,
        materialsDecayPressure = 0.45,
        moralePressure = 0.40,
        caravanRisk = 0.30,
    },
    resolution = {
        progressGoals = {
            { metric = "deliver:ammo", target = 20, label = "Deliver ammunition" },
            { metric = "deliver:medical", target = 12, label = "Deliver trauma supplies" },
        },
        onResolve = {
            resourceShocks = { ammo = 6, medical = 4 },
            followUpEventID = "relief_recovery",
        },
    },
    presentation = {
        headlineKey = "IGUI_PC_WE_PostRaidStrain_Headline",
        headlineFallback = "Post-Raid Strain at {scopeLabel}",
        descriptionKey = "IGUI_PC_WE_PostRaidStrain_Desc",
        factSummary = "Following a recent attack, {scopeLabel} is patching defenses and looking for ammo and medical aid.",
        radioChannel = "emergency",
        gossipTopic = "event.post_raid_strain",
        importance = 4,
    },
})

return Archetypes.Get("post_raid_strain")
