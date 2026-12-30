local Types =
    require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldTypes"
local FactionProfiles =
    require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldFactionProfiles"
local FactionService =
    require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldFactionService"
local Persistence =
    require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldPersistence"
local Registry =
    require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldRegistry"
local Generation =
    require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldGeneration"
local Traversal =
    require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldTraversal"
local CorridorGraph =
    require "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldCorridorGraph"
local RoutePlanner =
    require "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldRoutePlanner"
local DestinationDirector =
    require "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzDestinationDirector"
local PopulationRegistry =
    require "PsychopatzCore/World/SurvivorWorld/Generation/PsychopatzPopulationRegistry"
local ScavengeLedger =
    require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldScavengeLedger"
local Diplomacy =
    require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldDiplomacy"
local SettlementOps =
    require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldSettlementOps"
local ResourceUpkeep =
    require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldResourceUpkeep"
local RosterPool =
    require "PsychopatzCore/World/SurvivorWorld/PsychopatzRosterPool"
local EntityWealth =
    require "PsychopatzCore/World/SurvivorWorld/PsychopatzEntityWealth"
local Hazards =
    require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldHazards"
local Events =
    require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldEvents"
local EventMaterializer =
    require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldEventMaterializer"
local TravelConditions =
    require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldTravelConditions"
local RuntimeStore =
    require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldRuntimeStore"
local Bootstrap =
    require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldBootstrap"
local Presentation =
    require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldPresentation"
local Discovery =
    require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldDiscovery"
local Presence =
    require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldPresence"

local SurvivorWorld = {
    Types = Types,
    FactionProfiles = FactionProfiles,
    FactionService = FactionService,
    Persistence = Persistence,
    Registry = Registry,
    Generation = Generation,
    Traversal = Traversal,
    CorridorGraph = CorridorGraph,
    RoutePlanner = RoutePlanner,
    DestinationDirector = DestinationDirector,
    PopulationRegistry = PopulationRegistry,
    ScavengeLedger = ScavengeLedger,
    Diplomacy = Diplomacy,
    SettlementOps = SettlementOps,
    ResourceUpkeep = ResourceUpkeep,
    RosterPool = RosterPool,
    EntityWealth = EntityWealth,
    Hazards = Hazards,
    Events = Events,
    EventMaterializer = EventMaterializer,
    TravelConditions = TravelConditions,
    RuntimeStore = RuntimeStore,
    Bootstrap = Bootstrap,
    Presentation = Presentation,
    Discovery = Discovery,
    Presence = Presence,
}

function SurvivorWorld.NewRegistry(spec)
    return Registry.new(spec)
end

function SurvivorWorld.ActivateRuntime(spec)
    return RuntimeStore.Activate(spec)
end

function SurvivorWorld.GetRuntimeRegistry()
    return RuntimeStore.GetRegistry()
end

function SurvivorWorld.GetRuntimeSnapshot()
    return RuntimeStore.Snapshot()
end

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.SurvivorWorld = SurvivorWorld
PsychopatzCore.RosterPool = RosterPool
PsychopatzCore.EntityWealth = EntityWealth

local okBuiltins, LoadoutBuiltins = pcall(require, "PsychopatzCore/Actors/PsychopatzLoadoutBuiltins")
if okBuiltins and type(LoadoutBuiltins) == "table" then
    if type(LoadoutBuiltins.EnsureFactionProfiles) == "function" then
        LoadoutBuiltins.EnsureFactionProfiles()
    end
    if type(LoadoutBuiltins.EnsurePopulationEntries) == "function" then
        LoadoutBuiltins.EnsurePopulationEntries()
    end
    if type(LoadoutBuiltins.EnsureGossipDefinitions) == "function" then
        LoadoutBuiltins.EnsureGossipDefinitions()
    end
end

return SurvivorWorld
