-- Built-in Map Event Type Definitions: Trap / Lure & Unknown Signal.

local MapEventTypes = require "PsychopatzCore/World/MapEvents/PsychopatzMapEventTypes"

MapEventTypes.Register("trap", {
    markerIcon = "thief.png",
    color = { r = 0.96, g = 0.56, b = 0.22, a = 1.0 },
    label = "Unverified Supply Signal",
    radius = 35,
    arrivalDistance = 20,
    unpinOnArrival = true,
    pinTrigger = "choice",
    source = "PsychopatzCore",
    radio = {
        priority = 100,
        match = {
            eventTypes = { "trap" },
            groupTypes = { "LOOTER", "LOOTER_ACTIVITY" },
        },
        speakerName = "Unknown Caller",
        choices = {
            {
                id = "mapevent.trap.question",
                order = 10,
                text = "Sounds sketchy - who runs your camp?",
                utterance = "Free supplies? Sounds like a setup. Who are you with?",
                response = "Don't ask questions if you want food. Come alone or don't bother showing up.",
            },
            {
                id = "mapevent.trap.lock",
                order = 20,
                text = "Keep talking - locking your signal.",
                utterance = "Alright, tell me how to get there.",
                serverAction = "triangulate",
                pinEvent = {
                    status = "SUSPICIOUS SIGNAL",
                    subtitle = "{locText}",
                    radius = 35,
                    focus = true,
                },
                response = "Signal triangulated ({locText}). Map updated - stay sharp if you go.",
            },
            {
                id = "mapevent.trap.hangup",
                order = 99,
                text = "Nice try. Stay off this band.",
                utterance = "Save the trap for someone else.",
                isFarewell = true,
                close = true,
            },
        },
        onSubmit = {
            serverAction = "triangulate",
            pinEvent = {
                status = "SUSPICIOUS SIGNAL",
                subtitle = "{locText}",
                radius = 35,
                focus = true,
            },
            response = "Heh... talk all you want. If you've got gear, come see us {locText}. *click*",
            close = false,
        },
    },
})

MapEventTypes.Register("signal", {
    markerIcon = "thief.png",
    color = { r = 0.96, g = 0.56, b = 0.22, a = 1.0 },
    label = "Unknown Signal",
    radius = 35,
    arrivalDistance = 20,
    unpinOnArrival = true,
    pinTrigger = "choice",
    source = "PsychopatzCore",
})
