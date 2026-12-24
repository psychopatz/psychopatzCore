-- Self-registering World Population Entry: Looter Band (roaming hostile crew).
local PopulationRegistry = require
    "PsychopatzCore/World/SurvivorWorld/Generation/PsychopatzPopulationRegistry"

PopulationRegistry.Register("core.looter_band", {
    label = "Looter Band",
    kind = "group",
    factionType = "looter",
    groupType = "LOOTER",
    shareBucket = "LOOTER",
    sourceMod = "PsychopatzCore",
    weight = 35,
    memberCount = { min = 2, max = 4 },
    minPlayerDistance = 250,
    startPresence = "abstract",
    allowPassiveScavenge = true,
    initialMission = "SCAVENGE",
    ageCurve = "established",
    hostile = true,
    mobilityProfile = {
        resourceWeight = 1.25,
        distanceWeight = 0.06,
        dangerWeight = 0.45,
        unvisitedBonus = 24,
        settlementPreference = 40,
        canAmbushCorridors = true,
        includePitStops = true,
        maxPitStops = 2,
        speedTilesPerHour = 48,
    },
})

return true
