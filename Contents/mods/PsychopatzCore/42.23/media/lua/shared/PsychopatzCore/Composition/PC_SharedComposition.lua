PsychopatzCore = PsychopatzCore or {}

local Core = PsychopatzCore
local Composition = Core.Composition or {}
Core.Composition = Composition

if Composition.sharedLoaded then
    return Core
end

-- 1. Essential Core identity & Runtime role
require "PsychopatzCore/Composition/PC_CoreIdentity"
require "PsychopatzCore/Runtime/PC_RuntimeRole"
require "PsychopatzCore/Collections/PC_Util"
require "PsychopatzCore/Collections/PC_Registry"
require "PsychopatzCore/Events/PC_TickBus"
require "PsychopatzCore/Runtime/PC_Players"
require "PsychopatzCore/Runtime/PC_WorldReadiness"
require "PsychopatzCore/Events/PC_EngineSignals"
require "PsychopatzCore/Runtime/PC_Transport"

-- 2. Minimal Capability Kernel initialization
local Kernel = require "PsychopatzCore/Kernel/PC_Kernel"
Kernel.InitCatalog()

-- 3. Top-level capability shortcuts on PsychopatzCore
local Services = require "PsychopatzCore/Kernel/PC_Services"
Core.Capabilities = Kernel
Core.Features = Kernel
Core.Kernel = Kernel
Core.Services = Services

Core.Require = function(capId, consumerId, context)
    return Kernel.Require(capId, consumerId, context)
end

Core.RequirePack = function(packId, consumerId, context)
    return Kernel.RequirePack(packId, consumerId, context)
end

Core.Release = function(capId, consumerId, context)
    return Kernel.Release(capId, consumerId, context)
end

Core.GetStatus = function(capId)
    return Kernel.GetStatus(capId)
end

-- Property-to-capability map for on-demand resolution of PsychopatzCore.*
local PROPERTY_TO_CAP = {
    Actors = "core.actors",
    Travel = "core.travel",
    Inventory = "core.inventory",
    Currency = "core.currency",
    Conversation = "core.conversation",
    Voice = "core.voice",
    VoiceGateway = "core.voice",
    Performance = "core.performance",
    Journal = "core.journal",
    SpatialRelation = "core.spatial",
    World = "core.world_region",
    DeterministicContent = "core.deterministic_content",
    RadioDeviceState = "core.radio_device_state",
    RadioFrequencies = "core.radio_channels",
    CustomRadio = "core.radio_channels",
    Traits = "core.traits",
    ZombieKillDetector = "core.zombie_kill_detector",
    Debug = "core.debug",
    Profiler = "core.profiler",
    Bridge = "core.bridge",
    Teleport = "core.teleport",
    Preview = "core.preview",
    Keybinds = "core.input_keybinds",
    Audio = "core.audio_settings",
    Semantics = "core.semantics",
    Translation = "core.translation",
    ShockingEventBus = "core.shocking_events",
    ScopedWorldEvents = "core.scoped_world_events",
    EventArchetypes = "core.world_events_engine",
    EventWorldBinding = "core.world_events_engine",
    EventTemplates = "core.world_events_engine",
    EventConditionEvaluator = "core.world_events_engine",
    EventBudgetScheduler = "core.world_events_engine",
    EventConsequenceBridge = "core.world_events_engine",
    EventLifecycle = "core.world_events_engine",
    EventTriggerIndex = "core.world_events_engine",
    WorldEventsSync = "core.world_events_engine",
    VanillaEventObserver = "core.vanilla_event_observer",
    WorldEventLocation = "core.vanilla_event_observer",
    WorldEventAdapter = "core.pz_world_event_adapter",
    VanillaDiscoveryAdapter = "core.vanilla_discovery_adapter",
    Transport = "core.transport",
    WorldReadiness = "core.world_readiness",
    EngineSignals = "core.engine_signals",
}

local resolving = {}
setmetatable(Core, {
    __index = function(t, key)
        local capId = PROPERTY_TO_CAP[key]
        if not capId or resolving[key] or resolving[capId] then
            return rawget(t, key)
        end
        resolving[key] = true
        resolving[capId] = true
        local ok, facade = Kernel.Require(capId, "auto_access_" .. tostring(key))
        resolving[key] = nil
        resolving[capId] = nil
        if ok then
            local val = rawget(t, key) or facade
            if val then
                rawset(t, key, val)
                return val
            end
        end
        return rawget(t, key)
    end
})

Composition.sharedLoaded = true

return Core
