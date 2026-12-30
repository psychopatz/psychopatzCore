-- Debug, Profiler, Bridge, Input, Audio, Teleport, Preview & WorldEvents capabilities
-- Self-registering capability slice loaded by PC_CapabilityCatalog.
return function(addDescriptor)
-- 21. Debug
addDescriptor({
    id = "core.debug",
    domain = "Debug",
    roles = { shared = true, client = true, server = true },
    load = function()
        require "PsychopatzCore/Debug/PsychopatzDebugSettings"
        require "PsychopatzCore/Debug/PsychopatzDebugTrace"
        return require "PsychopatzCore/Debug/PsychopatzDebug"
    end,
    facade = function()
        return rawget(PsychopatzCore, "Debug")
    end,
})

-- 22. Debug Hub
addDescriptor({
    id = "core.debug_hub",
    domain = "UI",
    roles = { client = true },
    depends = { "core.debug" },
    load = function()
        return require "PsychopatzCore/UI/PsychopatzDebugHubWindow"
    end,
    facade = function()
        return PsychopatzCore.DebugHub
    end,
})

-- 23. Profiler
addDescriptor({
    id = "core.profiler",
    domain = "Profiler",
    roles = { shared = true, client = true, server = true },
    load = function()
        return require "PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"
    end,
    facade = function()
        return rawget(PsychopatzCore, "Profiler")
    end,
})

-- 24. Bridge
addDescriptor({
    id = "core.bridge",
    domain = "Bridge",
    roles = { shared = true, client = true, server = true },
    load = function()
        return require "PsychopatzCore/Bridge/PsychopatzBridgeBootstrap"
    end,
    facade = function()
        return rawget(PsychopatzCore, "Bridge")
    end,
})

-- 25. Input Keybinds
addDescriptor({
    id = "core.input_keybinds",
    domain = "Input",
    roles = { client = true },
    load = function()
        return rawget(PsychopatzCore, "Keybinds") or require "PsychopatzCore/Input/PsychopatzKeybinds"
    end,
    activate = function(context)
        local Keybinds = rawget(PsychopatzCore, "Keybinds") or require "PsychopatzCore/Input/PsychopatzKeybinds"
        if type(Keybinds) == "table" and Keybinds.Install then
            Keybinds.Install()
        end
    end,
    deactivate = function(context)
        local Keybinds = rawget(PsychopatzCore, "Keybinds") or require "PsychopatzCore/Input/PsychopatzKeybinds"
        if type(Keybinds) == "table" and Keybinds.Uninstall then
            Keybinds.Uninstall()
        end
    end,
    facade = function()
        return rawget(PsychopatzCore, "Keybinds")
    end,
})

-- 26. Audio Settings
addDescriptor({
    id = "core.audio_settings",
    domain = "UI",
    roles = { client = true },
    load = function()
        return require "PsychopatzCore/UI/PsychopatzAudioSettings"
    end,
    facade = function()
        return rawget(PsychopatzCore, "Audio")
    end,
})

-- 27. Teleport
addDescriptor({
    id = "core.teleport",
    domain = "World",
    roles = { shared = true, client = true, server = true },
    load = function()
        return require "PsychopatzCore/World/PsychopatzTeleport"
    end,
    facade = function()
        return rawget(PsychopatzCore, "Teleport")
    end,
})

-- 28. Preview
addDescriptor({
    id = "core.preview",
    domain = "Preview",
    roles = { client = true },
    load = function()
        return require "PsychopatzCore/Preview/PC_Preview"
    end,
    facade = function()
        return rawget(PsychopatzCore, "Preview")
    end,
})

-- 29. Shocking Event Bus (spatial, excluded from DynamicTrading packs)
addDescriptor({
    id = "core.shocking_events",
    domain = "Events",
    roles = { shared = true, client = true, server = true },
    depends = { "core.events" },
    load = function()
        return require "PsychopatzCore/Events/PsychopatzShockingEventBus"
    end,
    facade = function()
        return rawget(PsychopatzCore, "ShockingEventBus")
    end,
})

-- 30. Scoped World Events (scope-indexed world-event & modifier contract)
addDescriptor({
    id = "core.scoped_world_events",
    domain = "WorldEvents",
    roles = { shared = true, client = true, server = true },
    load = function()
        return require "PsychopatzCore/WorldEvents/PsychopatzScopedWorldEvents"
    end,
    facade = function()
        return rawget(PsychopatzCore, "ScopedWorldEvents")
    end,
})

-- 30b. Unified World Events Engine (archetypes, conditions, budget, bridge, lifecycle, triggers, sync)
addDescriptor({
    id = "core.world_events_engine",
    domain = "WorldEvents",
    roles = { shared = true, client = true, server = true },
    depends = { "core.scoped_world_events" },
    load = function()
        local archetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"
        require "PsychopatzCore/WorldEvents/PsychopatzEventWorldBinding"
        require "PsychopatzCore/WorldEvents/PsychopatzEventTemplates"
        require "PsychopatzCore/WorldEvents/PsychopatzEventConditionEvaluator"
        require "PsychopatzCore/WorldEvents/PsychopatzEventBudgetScheduler"
        require "PsychopatzCore/WorldEvents/PsychopatzEventConsequenceBridge"
        local lifecycle = require "PsychopatzCore/WorldEvents/PsychopatzEventLifecycleEngine"
        require "PsychopatzCore/WorldEvents/PsychopatzEventTriggerIndex"
        require "PsychopatzCore/WorldEvents/PsychopatzWorldEventsSync"
        archetypes.EnsureBuiltins()
        return lifecycle
    end,
    facade = function()
        return rawget(PsychopatzCore, "EventLifecycle")
    end,
})

-- 31. Normalized Vanilla World Event Observer & Location Resolver
addDescriptor({
    id = "core.vanilla_event_observer",
    domain = "WorldEvents",
    roles = { shared = true, client = true, server = true },
    depends = { "core.scoped_world_events", "core.world_region" },
    load = function()
        require "PsychopatzCore/WorldEvents/PsychopatzWorldEventLocation"
        return require "PsychopatzCore/WorldEvents/PsychopatzVanillaEventObserver"
    end,
    facade = function()
        return rawget(PsychopatzCore, "VanillaEventObserver")
    end,
})

-- 32. Project Zomboid Vanilla World Event Adapter
addDescriptor({
    id = "core.pz_world_event_adapter",
    domain = "WorldEvents",
    roles = { shared = true, client = true, server = true },
    depends = { "core.vanilla_event_observer" },
    load = function()
        return require "PsychopatzCore/WorldEvents/PsychopatzPZWorldEventAdapter"
    end,
    facade = function()
        return rawget(PsychopatzCore, "WorldEventAdapter")
    end,
})

-- 33. Project Zomboid Vanilla Randomized-World Discovery Adapter
addDescriptor({
    id = "core.vanilla_discovery_adapter",
    domain = "WorldEvents",
    roles = { shared = true, client = true, server = true },
    depends = { "core.vanilla_event_observer" },
    load = function()
        return require "PsychopatzCore/WorldEvents/PsychopatzVanillaDiscoveryAdapter"
    end,
    facade = function()
        return rawget(PsychopatzCore, "VanillaDiscoveryAdapter")
    end,
})

end
