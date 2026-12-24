-- Self-registering World Population Entry: Scavenger Crew.
local PopulationRegistry = require
    "PsychopatzCore/World/SurvivorWorld/Generation/PsychopatzPopulationRegistry"

PopulationRegistry.Register("core.scavenger_crew", {
    label = "Scavenger Crew",
    kind = "group",
    factionType = "refugee",
    groupType = "SCAVENGER",
    shareBucket = "SCAVENGER",
    sourceMod = "PsychopatzCore",
    weight = 25,
    memberCount = { min = 2, max = 4 },
    minPlayerDistance = 250,
    startPresence = "abstract",
    allowPassiveScavenge = true,
    initialMission = "SCAVENGE",
    ageCurve = "established",
    mobilityProfile = {
        resourceWeight = 1.40,
        distanceWeight = 0.08,
        dangerWeight = 1.00,
        unvisitedBonus = 28,
        settlementPreference = 5,
        canAmbushCorridors = false,
        includePitStops = true,
        maxPitStops = 2,
        speedTilesPerHour = 45,
    },
})

return true
