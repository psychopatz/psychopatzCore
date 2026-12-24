local Types =
    require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldTypes"
local Generation = require
    "PsychopatzCore/World/SurvivorWorld/Generation/PsychopatzSurvivorWorldGenerationCore"
local Profiles = require
    "PsychopatzCore/World/SurvivorWorld/Generation/PsychopatzSurvivorWorldGenerationProfiles"
local FactionProfiles = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldFactionProfiles"
local I = Generation.Internal

local Planner = {}

local function resolveMemberRoster(factionType, count, seed, suppliedRoles, suppliedArchetypes)
    local roles = {}
    local archetypes = {}
    for index = 1, count do
        local defRole, defArch = FactionProfiles.ResolveMemberRoleAndArchetype(
            factionType,
            index,
            seed
        )
        local role = type(suppliedRoles) == "table" and suppliedRoles[index] or defRole
        local arch = type(suppliedArchetypes) == "table" and suppliedArchetypes[index] or defArch
        roles[index] = tostring(role or defRole or "civilian")
        archetypes[index] = tostring(arch or defArch or "general")
    end
    return roles, archetypes
end

local function boundedCount(range, seed)
    local minimum = math.max(1, math.floor(range.minimum or 1))
    local maximum = math.max(minimum, math.floor(range.maximum or minimum))
    local width = maximum - minimum + 1
    return minimum + (seed % width)
end

local function actorIDs(
    worldSeed,
    sectorID,
    serial,
    count,
    scope,
    factionHint
)
    local output = {}
    for index = 1, count do
        output[index] = Generation.EntityID(
            "actor",
            worldSeed,
            tostring(sectorID) .. ":" .. tostring(scope)
                .. ":" .. tostring(serial),
            index,
            factionHint
        )
    end
    return output
end

local function suppliedActorIDs(value)
    if type(value) ~= "table" then return nil end
    local output = {}
    local seen = {}
    for index = 1, math.min(
        #value,
        Generation.MAX_PLAN_MEMBERS
    ) do
        local actorID = Types.SafeID(value[index])
        if not actorID or seen[actorID] then
            return nil, "group_plan_member_ids_invalid"
        end
        seen[actorID] = true
        output[#output + 1] = actorID
    end
    if #output == 0 or #output ~= #value then
        return nil, "group_plan_member_ids_invalid"
    end
    return output
end

local function generationMetadata(
    generationID,
    sectorID,
    source,
    seed,
    createdAt
)
    return {
        source = tostring(source or "CORE_SURVIVOR_WORLD"),
        generationID = generationID,
        sectorID = sectorID,
        createdAt = math.max(0, tonumber(createdAt) or 0),
        seed = seed,
    }
end

local function normalizeProfile(value)
    return Profiles.Normalize(value)
end

function Planner.BuildCommunityPlan(request)
    request = type(request) == "table" and request or {}
    local profile = normalizeProfile(request.profile)
    local worldSeed = Generation.ResolveWorldSeed(
        request.worldSeed or {
            seed = request.seed,
            seedString = request.seedString,
        }
    )
    local sectorID = Types.SafeID(request.sectorID)
    local locationID = Types.SafeID(request.locationID)
    local location = type(request.location) == "table"
        and Types.NormalizePoint(request.location) or nil
    local serial = math.max(1, math.floor(tonumber(request.serial) or 1))
    if not sectorID or not locationID or not location then
        return nil, "community_plan_location_required"
    end

    local seed = Generation.GenerationSeed(
        worldSeed,
        "COMMUNITY",
        sectorID,
        serial,
        request.source
    )
    local archetype = tostring(
        request.factionArchetypeID
            or Generation.WeightedChoice(
                profile.communityFactionWeights,
                tostring(seed) .. ":FACTION_ARCHETYPE"
            )
            or "settler"
    )

    local factionID = Types.SafeID(request.factionID)
    local factionName = request.factionName
    local factionPlan
    local generatedIdentity
    if not factionID then
        generatedIdentity = Profiles.BuildFactionIdentity(archetype, seed, {
            location = location,
            locationKind = request.locationKind,
            usedNames = request.usedNames,
            usedNamesNormalized = request.usedNamesNormalized,
            usedCommunityNames = request.usedCommunityNames,
            usedCommunityNamesNormalized = request.usedCommunityNamesNormalized,
        })
        factionName = factionName or generatedIdentity.name
        factionID = Generation.EntityID(
            "faction",
            worldSeed,
            sectorID,
            serial,
            factionName or archetype
        )
        factionPlan = {
            id = factionID,
            seed = Generation.GenerationSeed(
                worldSeed,
                "FACTION",
                sectorID,
                serial,
                archetype
            ),
            name = factionName,
            shortName = generatedIdentity.shortName,
            tag = generatedIdentity.tag,
            leaderSurname = generatedIdentity.leaderSurname,
            archetypeID = archetype,
            status = "active",
            generation = generationMetadata(
                Generation.GenerationID("FACTION", serial),
                sectorID,
                request.source,
                seed,
                request.createdAt
            ),
        }
    elseif not factionName then
        factionName = tostring(request.factionName or factionID)
    end

    local communityID = Types.SafeID(request.communityID)
        or Generation.EntityID(
            "community",
            worldSeed,
            sectorID,
            serial,
            factionName or archetype
        )
    local communityName = request.communityName
        or (generatedIdentity and not request.factionName and generatedIdentity.siteName)
        or Profiles.CommunityName(
            archetype,
            factionName,
            seed,
            {
                locationKind = request.locationKind,
                usedNames = request.usedCommunityNames,
                usedNamesNormalized = request.usedCommunityNamesNormalized,
            }
        )
    local population = math.max(
        1,
        math.min(
            Types.MAX_COMMUNITY_MEMBERS,
            math.floor(
                tonumber(request.initialPopulation)
                    or boundedCount(profile.communitySize, seed)
            )
        )
    )
    local members = actorIDs(
        worldSeed,
        sectorID,
        serial,
        population,
        "community"
    )
    local memberRoles, memberArchetypeIDs = resolveMemberRoster(
        archetype,
        population,
        seed,
        request.memberRoles,
        request.memberArchetypeIDs
    )

    local plan = {
        schemaVersion = Generation.SCHEMA_VERSION,
        kind = "community",
        worldSeed = worldSeed,
        sectorID = sectorID,
        serial = serial,
        createdAt = math.max(0, tonumber(request.createdAt) or 0),
        generationID = Generation.GenerationID(
            "COMMUNITY",
            serial
        ),
        seed = seed,
        source = tostring(
            request.source or "CORE_SURVIVOR_WORLD"
        ),
        factionID = factionID,
        factionArchetypeID = archetype,
        factionType = archetype,
        factionPlan = factionPlan,
        locationID = locationID,
        location = {
            id = locationID,
            kind = tostring(request.locationKind or "settlement"),
            x = location.x,
            y = location.y,
            z = location.z,
        },
        communityID = communityID,
        communityName = communityName,
        initialPopulation = population,
        memberActorIDs = members,
        memberRoles = memberRoles,
        memberArchetypeIDs = memberArchetypeIDs,
        leaderActorID = members[1],
        profileID = profile.id,
    }
    return plan
end

function Planner.BuildGroupPlan(request)
    request = type(request) == "table" and request or {}
    local profile = normalizeProfile(request.profile)
    local worldSeed = Generation.ResolveWorldSeed(
        request.worldSeed or {
            seed = request.seed,
            seedString = request.seedString,
        }
    )
    local sectorID = Types.SafeID(request.sectorID)
    local locationID = Types.SafeID(request.locationID)
    local location = type(request.location) == "table"
        and Types.NormalizePoint(request.location) or nil
    local serial = math.max(1, math.floor(tonumber(request.serial) or 1))
    if not sectorID or not locationID or not location then
        return nil, "group_plan_location_required"
    end

    local seed = Generation.GenerationSeed(
        worldSeed,
        "GROUP",
        sectorID,
        serial,
        request.source
    )
    local groupType = tostring(
        request.groupType
            or Generation.WeightedChoice(
                profile.groupTypeWeights,
                tostring(seed) .. ":GROUP_TYPE"
            )
            or "WANDERER"
    )
    local archetype = tostring(
        request.factionArchetypeID
            or profile.groupFactionArchetypes[groupType]
            or "refugee"
    )

    local factionID = Types.SafeID(request.factionID)
    local factionName = request.factionName
    local factionPlan
    if not factionID then
        local groupIdentity = Profiles.BuildFactionIdentity(archetype, seed, {
            location = location,
            locationKind = request.locationKind,
            usedNames = request.usedNames,
            usedNamesNormalized = request.usedNamesNormalized,
        })
        factionName = factionName or groupIdentity.name
        factionID = Generation.EntityID(
            "faction",
            worldSeed,
            tostring(sectorID) .. ":group",
            serial,
            factionName or archetype
        )
        factionPlan = {
            id = factionID,
            seed = Generation.GenerationSeed(
                worldSeed,
                "FACTION",
                sectorID,
                serial,
                groupType
            ),
            name = factionName,
            shortName = groupIdentity.shortName,
            tag = groupIdentity.tag,
            leaderSurname = groupIdentity.leaderSurname,
            archetypeID = archetype,
            status = "active",
            generation = generationMetadata(
                Generation.GenerationID("FACTION", serial),
                sectorID,
                request.source,
                seed,
                request.createdAt
            ),
        }
    end

    local members
    local memberReason
    if request.memberActorIDs ~= nil then
        members, memberReason =
            suppliedActorIDs(request.memberActorIDs)
        if not members then return nil, memberReason end
    else
        local count = math.max(
            1,
            math.min(
                Generation.MAX_PLAN_MEMBERS,
                math.floor(
                    tonumber(request.memberCount)
                        or boundedCount(profile.groupSize, seed)
                )
            )
        )
        members = actorIDs(
            worldSeed,
            sectorID,
            serial,
            count,
            "group",
            factionName or archetype
        )
    end
    local count = #members
    local memberRoles, memberArchetypeIDs = resolveMemberRoster(
        archetype,
        count,
        seed,
        request.memberRoles,
        request.memberArchetypeIDs
    )

    return {
        schemaVersion = Generation.SCHEMA_VERSION,
        kind = "group",
        worldSeed = worldSeed,
        sectorID = sectorID,
        serial = serial,
        createdAt = math.max(0, tonumber(request.createdAt) or 0),
        generationID = Generation.GenerationID("GROUP", serial),
        seed = seed,
        source = tostring(
            request.source or "CORE_SURVIVOR_WORLD"
        ),
        factionID = factionID,
        factionArchetypeID = archetype,
        factionType = archetype,
        factionPlan = factionPlan,
        groupID = Types.SafeID(request.groupID)
            or Generation.EntityID(
                "group",
                worldSeed,
                sectorID,
                serial,
                factionName or archetype
            ),
        groupType = groupType,
        initialMission = tostring(
            request.initialMission or "SCAVENGE"
        ),
        locationID = locationID,
        location = {
            id = locationID,
            kind = tostring(request.locationKind or "temporary"),
            x = location.x,
            y = location.y,
            z = location.z,
        },
        memberCount = count,
        memberActorIDs = members,
        memberRoles = memberRoles,
        memberArchetypeIDs = memberArchetypeIDs,
        leaderActorID = members[1],
        profileID = profile.id,
    }
end

Generation.Planner = Planner

return Planner
