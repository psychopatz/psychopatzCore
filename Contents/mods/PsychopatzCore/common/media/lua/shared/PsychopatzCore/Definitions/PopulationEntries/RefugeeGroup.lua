-- Self-registering World Population Entry: Refugee Group & Wanderer.
local PopulationRegistry = require
    "PsychopatzCore/World/SurvivorWorld/Generation/PsychopatzPopulationRegistry"

PopulationRegistry.Register("core.refugee_group", {
    label = "Refugee Group",
    kind = "group",
    factionType = "refugee",
    groupType = "REFUGEE",
    shareBucket = "REFUGEE",
    sourceMod = "PsychopatzCore",
    weight = 20,
    memberCount = { min = 2, max = 4 },
    minPlayerDistance = 250,
    startPresence = "abstract",
    allowPassiveScavenge = true,
    initialMission = "SCAVENGE",
    ageCurve = "refugee",
    mobilityProfile = {
        resourceWeight = 1.00,
        distanceWeight = 0.10,
        dangerWeight = 1.60,
        unvisitedBonus = 18,
        settlementPreference = 35,
        canAmbushCorridors = false,
        includePitStops = true,
        maxPitStops = 2,
        speedTilesPerHour = 40,
    },
})

return true
