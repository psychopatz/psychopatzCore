-- Built-in Map Event Type Definition: Roadblock.

local MapEventTypes = require "PsychopatzCore/World/MapEvents/PsychopatzMapEventTypes"

MapEventTypes.Register("roadblock", {
    markerIcon = "roadblock.png",
    color = { r = 0.96, g = 0.56, b = 0.22, a = 1.0 },
    label = "Roadblock",
    arrivalDistance = 22,
    unpinOnArrival = true,
    source = "PsychopatzCore",
})
