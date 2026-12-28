-- Built-in Map Event Type Definition: Ambient Open-Channel Chatter.

local MapEventTypes = require "PsychopatzCore/World/MapEvents/PsychopatzMapEventTypes"

MapEventTypes.Register("ambient", {
    markerIcon = "raid.png",
    color = { r = 0.72, g = 0.78, b = 0.86, a = 1.0 },
    label = "Open Channel Chatter",
    arrivalDistance = 18,
    unpinOnArrival = true,
    pinTrigger = "choice",
    source = "PsychopatzCore",
    radio = {
        priority = 110,
        match = {
            categories = { "ambient" },
        },
        speakerName = "Open Channel",
        choices = {
            {
                id = "mapevent.ambient.break_in",
                order = 10,
                text = "Break in: who's on this frequency?",
                utterance = "Break in - who's talking on this channel?",
                response = "...Wait, someone's listening! Kill the mic, switch frequencies! *click*",
                close = true,
            },
            {
                id = "mapevent.ambient.leave",
                order = 99,
                text = "Leave frequency",
                isFarewell = true,
                close = true,
            },
        },
        onSubmit = {
            response = "Who the hell is that?! Switching bands - stay off this line! *click*",
            close = true,
        },
    },
})
