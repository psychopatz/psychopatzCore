local Generation = require
    "PsychopatzCore/World/SurvivorWorld/Generation/PsychopatzSurvivorWorldGenerationCore"
local FactionNames = require "PsychopatzCore/Actors/PsychopatzFactionNames"
local I = Generation.Internal

local Profiles = {}

Profiles.DEFAULT = {
    id = "core.default.v1",
    communitySize = { minimum = 4, maximum = 7 },
    groupSize = { minimum = 2, maximum = 4 },
    communityFactionWeights = {
        settler = 0.73,
        refugee = 0.17,
        looter = 0.10,
    },
    groupTypeWeights = {
        REFUGEE = 0.28,
        LOOTER = 0.20,
        SCAVENGER = 0.30,
        WANDERER = 0.22,
    },
    groupFactionArchetypes = {
        REFUGEE = "refugee",
        LOOTER = "looter",
        SCAVENGER = "refugee",
        WANDERER = "refugee",
    },
}

local function integer(value, minimum, maximum, fallback)
    local number = math.floor(tonumber(value) or fallback)
    return math.max(minimum, math.min(maximum, number))
end

local function normalizeRange(value, default)
    value = type(value) == "table" and value or {}
    local minimum = integer(
        value.minimum or value.min,
        1,
        128,
        default.minimum
    )
    local maximum = integer(
        value.maximum or value.max,
        minimum,
        128,
        default.maximum
    )
    if maximum < minimum then maximum = minimum end
    return { minimum = minimum, maximum = maximum }
end

local function normalizeWeights(value, fallback)
    local source = type(value) == "table" and value or fallback
    local output = {}
    local hasWeight = false
    for key, weight in pairs(source) do
        weight = math.max(0, tonumber(weight) or 0)
        if weight > 0 then
            output[tostring(key)] = weight
            hasWeight = true
        end
    end
    if not hasWeight then
        for key, weight in pairs(fallback) do
            output[key] = weight
        end
    end
    return output
end

function Profiles.Normalize(value)
    value = type(value) == "table" and value or {}
    local output = I.Copy(Profiles.DEFAULT)
    output.id = tostring(value.id or output.id)
    if #output.id > Generation.MAX_PROFILE_NAME then
        output.id = string.sub(output.id, 1, Generation.MAX_PROFILE_NAME)
    end
    output.communitySize = normalizeRange(
        value.communitySize,
        Profiles.DEFAULT.communitySize
    )
    output.groupSize = normalizeRange(
        value.groupSize,
        Profiles.DEFAULT.groupSize
    )
    output.communityFactionWeights = normalizeWeights(
        value.communityFactionWeights,
        Profiles.DEFAULT.communityFactionWeights
    )
    output.groupTypeWeights = normalizeWeights(
        value.groupTypeWeights,
        Profiles.DEFAULT.groupTypeWeights
    )
    output.groupFactionArchetypes = {}
    local mappings = type(value.groupFactionArchetypes) == "table"
        and value.groupFactionArchetypes
        or Profiles.DEFAULT.groupFactionArchetypes
    for key, archetype in pairs(mappings) do
        output.groupFactionArchetypes[tostring(key)] =
            tostring(archetype)
    end
    return output
end

function Profiles.RegisterNamePool(archetypeID, pool)
    return FactionNames.RegisterPool(archetypeID, pool)
end

function Profiles.GetNamePool(archetypeID)
    return FactionNames.GetPool(archetypeID)
end

function Profiles.ListNamePools()
    return FactionNames.ListPools()
end

function Profiles.FactionName(archetypeID, seed, options)
    return FactionNames.GenerateFactionName(archetypeID, seed, options)
end

function Profiles.CommunityName(archetypeID, factionName, seed, options)
    return FactionNames.GenerateCommunityName(archetypeID, factionName, seed, options)
end

function Profiles.BuildFactionIdentity(archetypeID, seed, options)
    return FactionNames.BuildIdentity(archetypeID, seed, options)
end

Generation.Profiles = Profiles

return Profiles
