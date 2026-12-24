-- Self-registering World Population Entry: Settler Community.
local PopulationRegistry = require
    "PsychopatzCore/World/SurvivorWorld/Generation/PsychopatzPopulationRegistry"

PopulationRegistry.Register("core.settler_community", {
    label = "Settler Community",
    kind = "community",
    factionType = "settler",
    groupType = "SETTLER",
    sourceMod = "PsychopatzCore",
    weight = 73,
    memberCount = { min = 4, max = 7 },
    minPlayerDistance = 250,
    startPresence = "abstract",
    allowPassiveScavenge = false,
    ageCurve = "established",
})

return true
