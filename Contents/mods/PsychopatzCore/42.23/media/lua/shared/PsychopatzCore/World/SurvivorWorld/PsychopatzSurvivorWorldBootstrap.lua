-- SurvivorWorld bootstrap facade: plans and commits initial communities and groups.
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local Generation = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldGeneration"
local Identity = require "PsychopatzCore/Actors/PsychopatzActorIdentity"
local GroupBondGenerator = require "PsychopatzCore/Actors/PsychopatzGroupBondGenerator"
local Types = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldTypes"
local FactionProfiles = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldFactionProfiles"

local Bootstrap = {}

Bootstrap.SCHEMA_VERSION = 1
Bootstrap.DEFAULT_COMMUNITIES = 5
Bootstrap.DEFAULT_GROUPS = 4
Bootstrap.MAX_COMMUNITIES = 12
Bootstrap.MAX_GROUPS = 20
Bootstrap.MIN_SETTLEMENT_SPACING = 450
Bootstrap.AFFILIATION_EXTENSION = "PsychopatzCore.SurvivorWorld"
Bootstrap.Generation = Generation

Bootstrap.Internal = Bootstrap.Internal or {}
local I = Bootstrap.Internal
I.Util = Util
I.PCUtil = PCUtil
I.Generation = Generation
I.Identity = Identity
I.GroupBondGenerator = GroupBondGenerator
I.Types = Types
I.FactionProfiles = FactionProfiles

function I.integer(value, minimum, maximum, fallback)
    value = math.floor(tonumber(value) or fallback)
    return math.max(minimum, math.min(maximum, value))
end

function I.point(value)
    value = type(value) == "table" and value or {}
    local x, y = tonumber(value.x), tonumber(value.y)
    if x == nil or y == nil or x ~= x or y ~= y
        or x == math.huge or x == -math.huge or y == math.huge or y == -math.huge
    then return nil end
    return { x = x, y = y, z = tonumber(value.z) or 0 }
end

do local _m = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldBootstrap_Plan"; _m.attach(Bootstrap) end
do local _m = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldBootstrap_Commit"; _m.attach(Bootstrap) end

function Bootstrap.Commit(registry, plan, actorRegistry)
    if type(registry) ~= "table" or type(registry.UpsertFaction) ~= "function" then
        return nil, "survivor_world_registry_required"
    end
    if type(plan) ~= "table" or tonumber(plan.schemaVersion) ~= Bootstrap.SCHEMA_VERSION then
        return nil, "survivor_world_bootstrap_plan_invalid"
    end

    local usedNames = I.collectUsedNames and I.collectUsedNames(actorRegistry) or {}
    local firstCommunityID
    for _, item in ipairs(plan.communities or {}) do
        if item.factionPlan then
            local faction, reason = registry:UpsertFaction(item.factionPlan)
            if not faction then return nil, reason end
        end
        local location, reason = registry:UpsertLocation({
            id = item.location.id, kind = item.location.kind,
            x = item.location.x, y = item.location.y, z = item.location.z,
            generation = { source = item.source, generationID = item.generationID,
                sectorID = item.sectorID, seed = item.seed },
        })
        if not location then return nil, reason end
        local community
        community, reason = registry:UpsertCommunity({
            id = item.communityID, seed = item.seed, factionID = item.factionID,
            name = item.communityName, mode = "settled", status = "active",
            home = { x = item.location.x, y = item.location.y, z = item.location.z, radius = 24 },
            siteID = item.location.id, leaderActorID = item.leaderActorID,
            memberActorIDs = item.memberActorIDs, population = item.initialPopulation,
            generation = { source = item.source, generationID = item.generationID,
                sectorID = item.sectorID, seed = item.seed },
        })
        if not community then return nil, reason end
        firstCommunityID = firstCommunityID or community.id

        local groupUsed = { outfits = {}, weapons = {}, bags = {}, names = usedNames }
        for index, actorID in ipairs(item.memberActorIDs or {}) do
            local memberRole, memberArch, factionType = I.resolveMemberArchetypeAndRole(item, index, item.seed)
            local actor
            actor, reason = I.ensureActor(actorRegistry, actorID, tostring(item.seed) .. ":" .. actorID,
                memberArch, item.location,
                I.actorExtension(item.factionID, item.communityID, nil, memberRole, factionType),
                item.memberSpecs and item.memberSpecs[index] or nil,
                { factionType = factionType, factionRole = memberRole, worldAgeHours = item.createdAt,
                    worldContext = item.worldContext, groupUsed = groupUsed })
            if not actor then return nil, reason end
        end
        if actorRegistry and item.skipAutoBonds ~= true
            and type(item.memberActorIDs) == "table" and #item.memberActorIDs >= 2
        then
            pcall(GroupBondGenerator.SeedGroup, actorRegistry, item.memberActorIDs, {
                groupID = item.communityID, seed = item.seed, archetypeID = item.factionArchetypeID,
                createdAt = item.createdAt, templateID = item.bondTemplateID,
                preserveNames = item.preserveMemberNames == true,
            })
        end
    end

    for _, item in ipairs(plan.groups or {}) do
        local group, reason = Bootstrap.CommitGroupPlan(registry, item, actorRegistry)
        if not group then return nil, reason end
    end

    local population = registry:GetPopulation()
    population.bootstrapCompleted = true
    population.bootstrapCompletedAt = math.max(0, tonumber(plan.createdAt) or 0)
    population.starterCommunityID = firstCommunityID
    population.worldSeed = registry:WorldSeed()
    registry:SetPopulation(population)

    return {
        communities = #plan.communities, groups = #plan.groups,
        starterCommunityID = firstCommunityID,
    }
end

function Bootstrap.EnsureRuntime(spec)
    spec = type(spec) == "table" and spec or {}
    local World = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
    local registry, reason = World.ActivateRuntime({
        worldSeed = Generation.ResolveWorldSeed(
            spec.worldSeed or { seed = spec.seed, seedString = spec.seedString }),
    })
    if not registry then return nil, reason end

    local counts, population = registry:Counts(), registry:GetPopulation()
    if counts.communities > 0 or counts.groups > 0 or population.bootstrapCompleted == true then
        return registry, "existing"
    end
    local plan
    plan, reason = Bootstrap.BuildPlan(spec)
    if not plan then return nil, reason end
    local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
    local result
    result, reason = Bootstrap.Commit(registry, plan, spec.actorRegistry or Actors.DefaultRegistry)
    if not result then return nil, reason end

    World.RuntimeStore.MarkDirty("survivor_world_bootstrap")
    local saved
    saved, reason = World.RuntimeStore.Save()
    if not saved and reason ~= "not_dirty" then return nil, reason end
    return registry, "bootstrapped", result
end

return Bootstrap
