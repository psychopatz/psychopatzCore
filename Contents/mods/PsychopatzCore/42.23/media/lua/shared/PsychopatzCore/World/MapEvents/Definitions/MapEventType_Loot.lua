-- Built-in Map Event Type Definition: Supply Cache / Loot Event.

local MapEventTypes = require "PsychopatzCore/World/MapEvents/PsychopatzMapEventTypes"

MapEventTypes.Register("loot", {
    markerIcon = "loot.png",
    color = { r = 0.96, g = 0.80, b = 0.26, a = 1.0 },
    label = "Supply Cache",
    arrivalDistance = 16,
    unpinOnArrival = true,
    source = "PsychopatzCore",
})
