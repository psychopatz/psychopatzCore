-- Built-in Map Event Type Definition: Generic fallback event & discovery signal.

local MapEventTypes = require "PsychopatzCore/World/MapEvents/PsychopatzMapEventTypes"

MapEventTypes.Register("event", {
    markerIcon = "raid.png",
    color = { r = 0.96, g = 0.38, b = 0.34, a = 1.0 },
    label = "Map Event",
    arrivalDistance = 18,
    unpinOnArrival = true,
    pinTrigger = "choice",
    source = "PsychopatzCore",
    radio = {
        priority = 10,
        match = { any = true },
        speakerName = "Unknown Voice",
        choices = {
            {
                id = "mapevent.generic.locate",
                order = 10,
                text = "Friendly on the road - where are you?",
                utterance = "Friendly survivor here - what's your location?",
                serverAction = "triangulate",
                response = "We're operating {locText}. Weapons lowered if you come by. (Map updated)",
            },
            {
                id = "mapevent.generic.news",
                order = 15,
                text = "Any road news?",
                utterance = "Anything I should watch out for on the roads?",
                response = "Keep your eyes peeled around {locText} - dead have been drifting along the highway.",
            },
            {
                id = "mapevent.generic.leave",
                order = 99,
                text = "Copy, stay safe.",
                isFarewell = true,
                close = true,
            },
        },
        onSubmit = {
            serverAction = "triangulate",
            response = "Read you loud and clear - we're {locText}. Keep this channel handy.",
            close = false,
        },
    },
})
