-- Self-registering World Population Entry: Wanderer Group.
local PopulationRegistry = require
    "PsychopatzCore/World/SurvivorWorld/Generation/PsychopatzPopulationRegistry"

PopulationRegistry.Register("core.wanderer_group", {
    label = "Wanderer Group",
    kind = "group",
    factionType = "refugee",
    groupType = "WANDERER",
    shareBucket = "REFUGEE",
    shareMultiplier = 0.5,
    sourceMod = "PsychopatzCore",
    weight = 22,
    memberCount = { min = 1, max = 3 },
    minPlayerDistance = 250,
    startPresence = "abstract",
    allowPassiveScavenge = true,
    initialMission = "SCAVENGE",
    ageCurve = "established",
    mobilityProfile = {
        resourceWeight = 0.70,
        distanceWeight = 0.70,
        dangerWeight = 1.00,
        unvisitedBonus = 20,
        settlementPreference = 10,
        canAmbushCorridors = false,
        includePitStops = true,
        maxPitStops = 2,
        speedTilesPerHour = 42,
    },
})

return true
