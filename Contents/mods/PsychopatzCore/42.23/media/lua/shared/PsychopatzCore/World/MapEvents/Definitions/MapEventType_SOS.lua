-- Built-in Map Event Type Definition: Distress / SOS Signal.

local MapEventTypes = require "PsychopatzCore/World/MapEvents/PsychopatzMapEventTypes"

MapEventTypes.Register("sos", {
    markerIcon = "defend.png",
    color = { r = 0.98, g = 0.72, b = 0.24, a = 1.0 },
    label = "Distress Signal",
    radius = 30,
    arrivalDistance = 20,
    unpinOnArrival = true,
    pinTrigger = "choice",
    aliases = { "distress" },
    source = "PsychopatzCore",
    radio = {
        priority = 95,
        match = {
            eventTypes = { "sos", "distress" },
            categories = { "sos" },
            groupTypes = { "REFUGEE", "COLONIST_SOS" },
        },
        speakerName = "{callerName}",
        choices = {
            {
                id = "mapevent.sos.coords",
                order = 10,
                text = "Copy - send your exact coordinates.",
                utterance = "I read you - send me your exact position.",
                serverAction = "triangulate",
                pinEvent = {
                    label = "{callerName} (SOS)",
                    subtitle = "{locText}",
                    status = "DISTRESS CALL",
                    radius = 30,
                    focus = true,
                },
                response = "Sending our fix now - we're {locText}. Please hurry! (Map updated)",
            },
            {
                id = "mapevent.sos.needs",
                order = 15,
                text = "Who's speaking? What do you need?",
                utterance = "Who is this? What's your situation?",
                response = "We're low on bandages, food, and ammo - got pinned down moving through {locText}.",
            },
            {
                id = "mapevent.sos.omw",
                order = 20,
                text = "Hold tight, I'm on my way.",
                utterance = "Hang on, I'm heading toward your coordinates.",
                serverAction = "triangulate",
                actionExtra = { acknowledged = true },
                pinEvent = {
                    label = "{callerName} (SOS)",
                    subtitle = "{locText}",
                    status = "DISTRESS CALL",
                    radius = 30,
                    focus = true,
                    navigate = true,
                },
                response = "Thank God... we'll keep our heads down and watch for you. Stay safe!",
            },
            {
                id = "mapevent.sos.leave",
                order = 99,
                text = "Can't help right now.",
                isFarewell = true,
                close = true,
            },
        },
        onSubmit = {
            serverAction = "triangulate",
            pinEvent = {
                label = "{callerName} (SOS)",
                subtitle = "{locText}",
                status = "DISTRESS CALL",
                radius = 30,
                focus = true,
            },
            response = "Copy - we're holding out {locText}. Marking it on your map if you can reach us!",
            close = false,
        },
    },
})
