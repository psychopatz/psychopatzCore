-- Idempotent loader for PsychopatzCore's built-in self-registering
-- loadout pools, faction profiles, and canonical actor archetypes.
-- Live PZ auto-loads common/media/lua/shared/**; headless Lua tests and
-- early Core boot call LoadBuiltins.Ensure() so built-ins are always present.

local Builtins = {}

local POOL_FILES = {
    "PsychopatzCore/Definitions/LoadoutPools/MeleeWeapons",
    "PsychopatzCore/Definitions/LoadoutPools/RangedWeapons",
    "PsychopatzCore/Definitions/LoadoutPools/Medical",
    "PsychopatzCore/Definitions/LoadoutPools/FoodAndWater",
    "PsychopatzCore/Definitions/LoadoutPools/BagsAndGear",
    "PsychopatzCore/Definitions/LoadoutPools/WeatherGear",
    "PsychopatzCore/Definitions/LoadoutPools/TraitKits",
}

local FACTION_PROFILE_FILES = {
    "PsychopatzCore/Definitions/FactionProfiles/Settler",
    "PsychopatzCore/Definitions/FactionProfiles/Looter",
    "PsychopatzCore/Definitions/FactionProfiles/Refugee",
}

local POPULATION_ENTRY_FILES = {
    "PsychopatzCore/Definitions/PopulationEntries/SettlerCommunity",
    "PsychopatzCore/Definitions/PopulationEntries/LooterBand",
    "PsychopatzCore/Definitions/PopulationEntries/ScavengerCrew",
    "PsychopatzCore/Definitions/PopulationEntries/RefugeeGroup",
    "PsychopatzCore/Definitions/PopulationEntries/WandererGroup",
}

local GOSSIP_DEFINITION_FILES = {
    "PsychopatzCore/Definitions/Gossip/WorldEvents",
    "PsychopatzCore/Definitions/Gossip/SurvivalRumors",
}

local ARCHETYPE_FILES = {
    "PsychopatzCore/Definitions/Archetypes/General",
    "PsychopatzCore/Definitions/Archetypes/Builder",
    "PsychopatzCore/Definitions/Archetypes/Mechanic",
    "PsychopatzCore/Definitions/Archetypes/Medic",
    "PsychopatzCore/Definitions/Archetypes/Provisioner",
    "PsychopatzCore/Definitions/Archetypes/Scavenger",
    "PsychopatzCore/Definitions/Archetypes/Arms",
    "PsychopatzCore/Definitions/Archetypes/Drifter",
    "PsychopatzCore/Definitions/Archetypes/Outfitter",
    "PsychopatzCore/Definitions/Archetypes/Quartermaster",
    "PsychopatzCore/Definitions/Archetypes/Tech",
    "PsychopatzCore/Definitions/Archetypes/Farmer",
    "PsychopatzCore/Definitions/Archetypes/Butcher",
    "PsychopatzCore/Definitions/Archetypes/Outdoorsman",
    "PsychopatzCore/Definitions/Archetypes/Blacksmith",
    "PsychopatzCore/Definitions/Archetypes/Bartender",
    "PsychopatzCore/Definitions/Archetypes/Archivist",
    "PsychopatzCore/Definitions/Archetypes/Pawnbroker",
    "PsychopatzCore/Definitions/Archetypes/HomeGoods",
    "PsychopatzCore/Definitions/Archetypes/Police",
    "PsychopatzCore/Definitions/Archetypes/GuardShotgun",
    "PsychopatzCore/Definitions/Archetypes/GuardSidearm",
}

local function loadList(list)
    for i = 1, #list do
        pcall(require, list[i])
    end
end

function Builtins.EnsurePools()
    loadList(POOL_FILES)
    return true
end

function Builtins.EnsureFactionProfiles()
    loadList(FACTION_PROFILE_FILES)
    return true
end

function Builtins.EnsurePopulationEntries()
    loadList(POPULATION_ENTRY_FILES)
    return true
end

function Builtins.EnsureGossipDefinitions()
    loadList(GOSSIP_DEFINITION_FILES)
    return true
end

function Builtins.EnsureArchetypes()
    loadList(ARCHETYPE_FILES)
    return true
end

function Builtins.EnsureAll()
    Builtins.EnsurePools()
    Builtins.EnsureFactionProfiles()
    Builtins.EnsurePopulationEntries()
    Builtins.EnsureGossipDefinitions()
    Builtins.EnsureArchetypes()
    return true
end

return Builtins
