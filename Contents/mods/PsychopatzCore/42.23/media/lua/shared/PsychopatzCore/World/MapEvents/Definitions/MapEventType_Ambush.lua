-- Built-in Map Event Type Definitions: Ambush & Hostile Raid.

local MapEventTypes = require "PsychopatzCore/World/MapEvents/PsychopatzMapEventTypes"

MapEventTypes.Register("ambush", {
    markerIcon = "raid.png",
    color = { r = 0.96, g = 0.28, b = 0.28, a = 1.0 },
    label = "Suspected Ambush",
    arrivalDistance = 20,
    unpinOnArrival = true,
    source = "PsychopatzCore",
})

MapEventTypes.Register("raid", {
    markerIcon = "raid.png",
    color = { r = 0.96, g = 0.28, b = 0.28, a = 1.0 },
    label = "Hostile Activity",
    arrivalDistance = 22,
    unpinOnArrival = true,
    source = "PsychopatzCore",
})
