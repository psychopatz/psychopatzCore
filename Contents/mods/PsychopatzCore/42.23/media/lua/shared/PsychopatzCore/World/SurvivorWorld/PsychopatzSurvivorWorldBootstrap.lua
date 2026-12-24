local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local Generation = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldGeneration"
local Identity = require "PsychopatzCore/Actors/PsychopatzActorIdentity"
local GroupBondGenerator = require "PsychopatzCore/Actors/PsychopatzGroupBondGenerator"
local Types = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldTypes"
local FactionProfiles = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldFactionProfiles"

local Bootstrap = {}

local META_CELL_SIZE = 256
local reusableBuildingList = nil

local function getReusableBuildingList()
    if reusableBuildingList ~= nil then
        if type(reusableBuildingList.clear) == "function" then
            reusableBuildingList:clear()
        else
            PCUtil.clearArray(reusableBuildingList, 1)
        end
        return reusableBuildingList
    end
    if type(ArrayList) == "table" and type(ArrayList.new) == "function" then
        reusableBuildingList = ArrayList.new()
    elseif type(luajava) == "table" and type(luajava.newInstance) == "function" then
        reusableBuildingList = luajava.newInstance("java.util.ArrayList")
    else
        reusableBuildingList = {}
    end
    return reusableBuildingList
end

local function compareSiteById(left, right)
    return left.id < right.id
end

Bootstrap.SCHEMA_VERSION = 1
Bootstrap.DEFAULT_COMMUNITIES = 5
Bootstrap.DEFAULT_GROUPS = 4
Bootstrap.MAX_COMMUNITIES = 12
Bootstrap.MAX_GROUPS = 20
Bootstrap.MIN_SETTLEMENT_SPACING = 450
Bootstrap.AFFILIATION_EXTENSION =
    "PsychopatzCore.SurvivorWorld"

local OFFSETS = {
    { x = 0, y = 0 },
    { x = 1, y = 0 },
    { x = -1, y = 0 },
    { x = 0, y = 1 },
    { x = 0, y = -1 },
    { x = 1, y = 1 },
    { x = -1, y = 1 },
    { x = 1, y = -1 },
}

local function integer(value, minimum, maximum, fallback)
    value = math.floor(tonumber(value) or fallback)
    return math.max(minimum, math.min(maximum, value))
end

local function point(value)
    value = type(value) == "table" and value or {}
    local x = tonumber(value.x)
    local y = tonumber(value.y)
    if x == nil or y == nil
        or x ~= x or y ~= y
        or x == math.huge or x == -math.huge
        or y == math.huge or y == -math.huge
    then
        return nil
    end
    return {
        x = x,
        y = y,
        z = tonumber(value.z) or 0,
    }
end

local function siteList(spec, worldSeed)
    local supplied = type(spec.sites) == "table"
        and spec.sites or nil
    local output = {}
    if supplied then
        for index = 1, #supplied do
            local item = supplied[index]
            local position = point(
                item and (item.position or item.home or item)
            )
            if position then
                output[#output + 1] = {
                    id = tostring(
                        item.id or item.locationID
                            or item.locationId
                            or ("bootstrap_site_" .. index)
                    ),
                    position = position,
                    kind = tostring(item.kind or "settlement"),
                }
            end
        end
        PCUtil.sort(output, compareSiteById)
        if #output > 0 then return output end
    end

    local anchor = point(spec.anchor)
    if not anchor then
        return nil, "survivor_world_bootstrap_anchor_required"
    end
    local sectorSize = math.max(
        1,
        math.floor(
            tonumber(spec.sectorSize)
                or Generation.DEFAULT_SECTOR_SIZE
        )
    )
    local _, sx, sy = Generation.SectorID(
        anchor.x,
        anchor.y,
        sectorSize
    )
    local count = integer(
        spec.siteCount,
        1,
        #OFFSETS,
        math.max(
            tonumber(spec.communityCount)
                or Bootstrap.DEFAULT_COMMUNITIES,
            tonumber(spec.groupCount)
                or Bootstrap.DEFAULT_GROUPS
        )
    )
    local minSpacing = math.max(
        0,
        tonumber(spec.minSettlementSpacing) or Bootstrap.MIN_SETTLEMENT_SPACING
    )
    local sectorStep = math.max(1, math.ceil(minSpacing / math.max(1, sectorSize)))
    local minSpacingSq = minSpacing * minSpacing
    local function isSpaced(px, py)
        if minSpacingSq <= 0 then return true end
        for i = 1, #output do
            local existing = output[i].position
            local dx = px - existing.x
            local dy = py - existing.y
            if (dx * dx + dy * dy) < minSpacingSq then
                return false
            end
        end
        return true
    end
    for index = 1, count do
        local offset = OFFSETS[index]
        local sectorID = "psector_"
            .. tostring(sx + offset.x * sectorStep)
            .. "_" .. tostring(sy + offset.y * sectorStep)
        local center = assert(
            Generation.SectorCenter(sectorID, sectorSize)
        )
        local seed = Generation.GenerationSeed(
            worldSeed,
            "BOOTSTRAP_SITE",
            sectorID,
            index,
            "CORE"
        )
        local half = math.max(32, math.floor(sectorSize * 0.25))
        local dx = (seed % (half * 2 + 1)) - half
        local dy = (
            Generation.SeedText(tostring(seed) .. ":Y")
                % (half * 2 + 1)
        ) - half
        local px = center.x + dx
        local py = center.y + dy
        if not isSpaced(px, py) then
            px = center.x
            py = center.y
        end
        -- Snap starter settlement to a valid residential housing MetaGrid building
        -- (preferring houses with bedroom/kitchen/livingroom rooms & >= 6x6 footprint)
        -- instead of industrial sheds or empty fields.
        local world = type(getWorld) == "function" and getWorld() or nil
        local metaGrid = world and type(world.getMetaGrid) == "function"
            and world:getMetaGrid() or nil
        if metaGrid then
            local qx, qy = px - 240, py - 240
            local qSize = 480
            local minCx = math.floor(qx / META_CELL_SIZE)
            local maxCx = math.floor((qx + qSize) / META_CELL_SIZE)
            local minCy = math.floor(qy / META_CELL_SIZE)
            local maxCy = math.floor((qy + qSize) / META_CELL_SIZE)
            local bestX, bestY, bestScore = nil, nil, -1
            local list = getReusableBuildingList()
            for cx = minCx, maxCx do
                for cy = minCy, maxCy do
                    local metaCell = nil
                    if type(metaGrid.getCellData) == "function" then
                        metaCell = metaGrid:getCellData(cx, cy)
                    elseif type(metaGrid.getMetaGridFromTile) == "function" then
                        metaCell = metaGrid:getMetaGridFromTile(
                            cx * META_CELL_SIZE, cy * META_CELL_SIZE
                        )
                    end
                    if metaCell and type(metaCell.getBuildingsIntersecting) == "function" then
                        if type(list.clear) == "function" then
                            list:clear()
                        else
                            PCUtil.clearArray(list, 1)
                        end
                        metaCell:getBuildingsIntersecting(qx, qy, qSize, qSize, list)
                        local isJavaList = type(list.size) == "function"
                            and type(list.get) == "function"
                        local countB = isJavaList
                            and (tonumber(list:size()) or 0)
                            or #list
                        local totalB = math.min(32, countB)
                        for bi = 0, totalB - 1 do
                            local b = isJavaList and list:get(bi) or list[bi + 1]
                            if b and type(b.getX) == "function" and type(b.getY) == "function" then
                                local bx = tonumber(b:getX())
                                local by = tonumber(b:getY())
                                local bw = type(b.getW) == "function" and (tonumber(b:getW()) or 0) or 0
                                local bh = type(b.getH) == "function" and (tonumber(b:getH()) or 0) or 0
                                if bx and by and bw >= 5 and bh >= 5 then
                                    local rcx, rcy = bx + bw * 0.5, by + bh * 0.5
                                    if isSpaced(rcx, rcy) then
                                        local score = (bw >= 6 and bh >= 6) and 10 or 2
                                        local rooms = type(b.getRooms) == "function" and b:getRooms() or nil
                                        if rooms and type(rooms.size) == "function" then
                                            local rc = math.min(12, tonumber(rooms:size()) or 0)
                                            for ri = 0, rc - 1 do
                                                local rm = rooms:get(ri)
                                                local rName = rm and type(rm.getName) == "function"
                                                    and string.lower(tostring(rm:getName() or "")) or ""
                                                if rName == "bedroom" or rName == "kitchen"
                                                    or rName == "livingroom" or rName == "diningroom"
                                                then
                                                    score = score + 20
                                                elseif rName == "warehouse" or rName == "garage"
                                                    or rName == "storage" or rName == "factory"
                                                then
                                                    score = score - 15
                                                end
                                            end
                                        end
                                        if score > bestScore then
                                            bestScore = score
                                            bestX = math.floor(rcx)
                                            bestY = math.floor(rcy)
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            if bestX and bestY then
                px = bestX
                py = bestY
            end
        end
        output[#output + 1] = {
            id = Generation.EntityID(
                "location",
                worldSeed,
                sectorID,
                index
            ),
            sectorID = sectorID,
            position = {
                x = px,
                y = py,
                z = anchor.z,
            },
            kind = "settlement",
        }
    end
    return output
end

local function communityPlans(spec, sites, worldSeed)
    local count = integer(
        spec.communityCount,
        1,
        math.min(Bootstrap.MAX_COMMUNITIES, #sites),
        math.min(Bootstrap.DEFAULT_COMMUNITIES, #sites)
    )
    local output = {}
    local usedFactionNames = {}
    local usedCommunityNames = {}
    for index = 1, count do
        local site = sites[index]
        local sectorID = site.sectorID
            or Generation.SectorID(
                site.position.x,
                site.position.y,
                spec.sectorSize
            )
        local request = {
            worldSeed = worldSeed,
            sectorID = sectorID,
            serial = index,
            source = tostring(
                spec.source or "CORE_SURVIVOR_WORLD_BOOTSTRAP"
            ),
            locationID = site.id,
            location = site.position,
            locationKind = site.kind,
            initialPopulation = spec.communityPopulation,
            createdAt = spec.createdAt,
            usedNames = usedFactionNames,
            usedNamesNormalized = true,
            usedCommunityNames = usedCommunityNames,
            usedCommunityNamesNormalized = true,
        }
        -- Adopters may request a deterministic primary archetype, but Core
        -- never assumes that an optional product profile exists.
        if index == 1 and spec.primaryArchetypeID then
            request.factionArchetypeID =
                tostring(spec.primaryArchetypeID)
        end
        local plan, reason =
            Generation.BuildCommunityPlan(request)
        if not plan then return nil, reason end
        if plan.factionPlan and plan.factionPlan.name then
            usedFactionNames[string.lower(tostring(plan.factionPlan.name))] = true
        end
        if plan.communityName then
            usedCommunityNames[string.lower(tostring(plan.communityName))] = true
        end
        output[#output + 1] = plan
    end
    return output
end

local function groupPlans(spec, sites, communities, worldSeed)
    local count = integer(
        spec.groupCount,
        1,
        Bootstrap.MAX_GROUPS,
        Bootstrap.DEFAULT_GROUPS
    )
    local output = {}
    local primaryGroupCount = integer(
        spec.primaryGroupCount,
        0,
        math.min(count, Bootstrap.MAX_GROUPS),
        0
    )
    for index = 1, count do
        local site = sites[((index - 1) % #sites) + 1]
        local home = index <= primaryGroupCount
            and communities[1]
            or communities[((index - 1) % #communities) + 1]
        local sectorID = site.sectorID
            or Generation.SectorID(
                site.position.x,
                site.position.y,
                spec.sectorSize
            )
        local request = {
            worldSeed = worldSeed,
            sectorID = sectorID,
            serial = 1000 + index,
            source = tostring(
                spec.source or "CORE_SURVIVOR_WORLD_BOOTSTRAP"
            ),
            locationID = site.id,
            location = site.position,
            locationKind = site.kind,
            factionID = home.factionID,
            factionName = home.factionPlan
                and home.factionPlan.name or home.factionID,
            factionArchetypeID =
                home.factionArchetypeID,
            memberCount = spec.groupSize,
            createdAt = spec.createdAt,
        }
        if index <= primaryGroupCount
            and spec.primaryArchetypeID
        then
            request.groupType =
                tostring(spec.primaryGroupType or "MOBILE")
            request.factionArchetypeID =
                tostring(spec.primaryArchetypeID)
            request.factionID = communities[1].factionID
            request.factionName = communities[1].factionPlan
                and communities[1].factionPlan.name
                or communities[1].factionID
            request.initialMission = tostring(
                spec.primaryMission or "TRAVEL"
            )
        end
        local plan, reason =
            Generation.BuildGroupPlan(request)
        if not plan then return nil, reason end
        plan.homeCommunityID = home.communityID
        output[#output + 1] = plan
    end
    return output
end

function Bootstrap.BuildPlan(spec)
    spec = type(spec) == "table" and spec or {}
    local worldSeed = Generation.ResolveWorldSeed(
        spec.worldSeed or {
            seed = spec.seed,
            seedString = spec.seedString,
        }
    )
    local sites, reason = siteList(spec, worldSeed)
    if not sites then return nil, reason end

    local communities
    communities, reason =
        communityPlans(spec, sites, worldSeed)
    if not communities then return nil, reason end

    local groups
    groups, reason =
        groupPlans(spec, sites, communities, worldSeed)
    if not groups then return nil, reason end

    return {
        schemaVersion = Bootstrap.SCHEMA_VERSION,
        worldSeed = worldSeed,
        source = tostring(
            spec.source or "CORE_SURVIVOR_WORLD_BOOTSTRAP"
        ),
        sites = sites,
        communities = communities,
        groups = groups,
    }
end

local function actorExtension(
    factionID,
    communityID,
    groupID,
    role,
    factionType
)
    return {
        [Bootstrap.AFFILIATION_EXTENSION] = {
            factionID = factionID,
            factionType = factionType,
            factionArchetypeID = factionType,
            communityID = communityID,
            groupID = groupID,
            role = role,
        },
    }
end

local function resolveMemberArchetypeAndRole(item, index, seed)
    local factionType = item.factionType or item.factionArchetypeID or "settler"
    local plannedRole = type(item.memberRoles) == "table" and item.memberRoles[index] or nil
    local plannedArch = type(item.memberArchetypeIDs) == "table" and item.memberArchetypeIDs[index] or nil
    if plannedRole and plannedArch and not FactionProfiles.Exists(plannedArch) then
        return plannedRole, plannedArch, factionType
    end
    local defRole, defArch = FactionProfiles.ResolveMemberRoleAndArchetype(
        factionType,
        index,
        seed
    )
    local role = plannedRole or defRole
    local arch = (plannedArch and not FactionProfiles.Exists(plannedArch)) and plannedArch or defArch
    return role, arch, factionType
end

local function ensureActor(
    actorRegistry,
    actorID,
    seed,
    archetypeID,
    position,
    extension,
    memberSpec,
    loadoutContext
)
    if not actorRegistry then return true end
    local existing = actorRegistry:Get(actorID)
    if existing then
        local memberExtensions = type(memberSpec) == "table"
            and memberSpec.extensions or nil
        local identity = type(memberExtensions) == "table"
            and memberExtensions[Identity.EXTENSION] or nil
        if type(identity) == "table"
            and type(actorRegistry.AttachIdentity) == "function"
        then
            local updated = actorRegistry:AttachIdentity(actorID, identity)
            if updated then return updated end
        end
        return existing
    end
    local safeArch = archetypeID
    if not safeArch or FactionProfiles.Exists(safeArch) then
        safeArch = "general"
    end
    local ctx = type(loadoutContext) == "table" and loadoutContext or {}
    local actorSpec = {
        actorId = actorID,
        identitySeed = seed,
        archetypeID = safeArch,
        factionType = ctx.factionType,
        factionRole = ctx.factionRole,
        worldAgeHours = ctx.worldAgeHours,
        worldContext = ctx.worldContext,
        groupUsed = ctx.groupUsed,
        ownerMod = "PsychopatzCore",
        providerLease = {
            provider = "PsychopatzCore",
            owner = "PsychopatzCore:survivor_world",
            state = "abstract",
            acquiredAt = 0,
        },
        world = { position = Util.clone(position) },
        extensions = extension,
    }
    if type(memberSpec) == "table" then
        actorSpec.identitySeed = memberSpec.identitySeed or seed
        actorSpec.archetypeID = memberSpec.archetypeID
            or actorSpec.archetypeID
        actorSpec.identity = Util.clone(memberSpec.identity)
        actorSpec.appearance = Util.clone(memberSpec.appearance)
        actorSpec.starterItems = Util.clone(memberSpec.startingItems)
        actorSpec.source = Util.clone(memberSpec.source)
        actorSpec.extensions = Util.clone(extension or {})
        for extensionID, extensionValue in pairs(
            memberSpec.extensions or {}
        ) do
            if actorSpec.extensions[extensionID] == nil then
                actorSpec.extensions[extensionID] =
                    Util.clone(extensionValue)
            end
        end
    end
    return actorRegistry:Create(actorSpec)
end

local function recordGeneration(registry, item, kind)
    if type(registry.GetPopulation) ~= "function"
        or type(registry.SetPopulation) ~= "function"
    then
        return nil, "survivor_world_population_api_unavailable"
    end
    local generationID = Types.SafeID(item.generationID)
    local sectorID = Types.SafeID(item.sectorID)
    if not generationID or not sectorID then
        return nil, "survivor_world_generation_metadata_invalid"
    end
    local population = registry:GetPopulation()
    population.provenance = population.provenance or {}
    population.provenance[generationID] = {
        source = item.source,
        generationID = generationID,
        kind = kind == "GROUP" and "group" or "community",
        groupID = item.groupID,
        communityID = item.communityID,
        requestKey = item.requestKey,
        requestSignature = item.requestSignature,
        sectorID = sectorID,
        createdAt = math.max(0, tonumber(item.createdAt) or 0),
        seed = item.seed,
    }
    population.committedOrder = population.committedOrder or {}
    local committed = false
    for _, existing in ipairs(population.committedOrder) do
        if tostring(existing) == generationID then
            committed = true
            break
        end
    end
    if not committed then
        population.committedOrder[#population.committedOrder + 1] = generationID
    end
    population.nextGenerationSerial = math.max(
        1,
        tonumber(population.nextGenerationSerial) or 1,
        (tonumber(item.serial) or 0) + 1
    )
    population.sectors = population.sectors or {}
    local sector = population.sectors[sectorID] or { id = sectorID }
    if kind == "GROUP" then
        sector.hadGroups = true
    else
        sector.hadCommunities = true
    end
    population.sectors[sectorID] = sector
    registry:SetPopulation(population)
    return true
end

function Bootstrap.CommitGroupPlan(registry, item, actorRegistry)
    if type(registry) ~= "table"
        or type(registry.UpsertGroup) ~= "function"
    then
        return nil, "survivor_world_registry_required"
    end
    if type(item) ~= "table"
        or tostring(item.groupID or "") == ""
        or tostring(item.factionID or "") == ""
        or type(item.location) ~= "table"
    then
        return nil, "survivor_world_group_plan_invalid"
    end

    local reason
    if item.factionPlan then
        local faction
        faction, reason = registry:UpsertFaction(item.factionPlan)
        if not faction then return nil, reason end
    end

    if item.locationID
        and type(registry.UpsertLocation) == "function"
    then
        local location
        location, reason = registry:UpsertLocation({
            id = item.locationID,
            kind = item.location.kind,
            x = item.location.x,
            y = item.location.y,
            z = item.location.z,
            generation = {
                source = item.source,
                generationID = item.generationID,
                sectorID = item.sectorID,
                seed = item.seed,
            },
        })
        if not location then return nil, reason end
    end

    local group
    group, reason = registry:UpsertGroup({
        id = item.groupID,
        seed = item.seed,
        factionID = item.factionID,
        homeCommunityID = item.homeCommunityID,
        groupType = item.groupType,
        leaderActorID = item.leaderActorID,
        memberActorIDs = item.memberActorIDs,
        mission = item.initialMission,
        state = "IDLE",
        location = item.location,
        resources = {
            food = 50,
            water = 50,
            ammo = item.factionArchetypeID == "looter"
                and 50 or 15,
            medical = 10,
            materials = 0,
        },
        generation = {
            source = item.source,
            generationID = item.generationID,
            sectorID = item.sectorID,
            seed = item.seed,
        },
    })
    if not group then return nil, reason end

    local groupUsed = { outfits = {}, weapons = {}, bags = {} }
    for index, actorID in ipairs(item.memberActorIDs or {}) do
        local memberRole, memberArch, factionType =
            resolveMemberArchetypeAndRole(item, index, item.seed)
        local actor
        actor, reason = ensureActor(
            actorRegistry,
            actorID,
            tostring(item.seed) .. ":" .. actorID,
            memberArch,
            item.location,
            actorExtension(
                item.factionID,
                item.actorCommunityID,
                item.groupID,
                memberRole,
                factionType
            ),
            item.memberSpecs and item.memberSpecs[index] or nil,
            {
                factionType = factionType,
                factionRole = memberRole,
                worldAgeHours = item.createdAt,
                worldContext = item.worldContext,
                groupUsed = groupUsed,
            }
        )
        if not actor then return nil, reason end
    end

    if actorRegistry and item.skipAutoBonds ~= true
        and type(item.memberActorIDs) == "table" and #item.memberActorIDs >= 2
    then
        pcall(GroupBondGenerator.SeedGroup, actorRegistry, item.memberActorIDs, {
            groupID = item.groupID,
            seed = item.seed,
            archetypeID = item.factionArchetypeID,
            createdAt = item.createdAt,
            templateID = item.bondTemplateID,
            preserveNames = item.preserveMemberNames == true,
        })
    end

    local recorded
    recorded, reason = recordGeneration(registry, item, "GROUP")
    if not recorded then return nil, reason end

    return group
end

-- Canonical Core-first group creation facade shared by Starter Bootstrap,
-- Ongoing Population Director, Debug Spawning, and DynamicTrading Caravans.
-- Guarantees every group starts in PsychopatzCore.SurvivorWorld with valid
-- canonical memberActorIDs before any mod projects or materializes it.
function Bootstrap.CreateUnifiedGroup(registry, spec, actorRegistry)
    if type(registry) ~= "table" or type(spec) ~= "table" then
        return nil, "unified_group_spec_required"
    end
    local pos = point(spec.location or spec.position or spec)
    if not pos then
        return nil, "unified_group_location_required"
    end
    local worldSeed = tonumber(spec.worldSeed)
        or (type(registry.WorldSeed) == "function" and registry:WorldSeed())
        or 1
    local sectorSize = math.max(
        1,
        math.floor(tonumber(spec.sectorSize) or Generation.DEFAULT_SECTOR_SIZE)
    )
    local sectorID = tostring(spec.sectorID or Generation.SectorID(pos.x, pos.y, sectorSize))
    local serial = math.floor(tonumber(spec.serial)
        or (Util.hash(tostring(spec.source or "UNIFIED") .. ":" .. tostring(pos.x) .. ":" .. tostring(pos.y) .. ":" .. tostring(spec.createdAt or 0)) % 900000) + 10000)
    local usedFactionNames = nil
    if not spec.factionID and type(registry.ListFactions) == "function" then
        usedFactionNames = {}
        local existingFactions = registry:ListFactions() or {}
        for i = 1, #existingFactions do
            local existing = existingFactions[i]
            if existing and existing.name then
                usedFactionNames[string.lower(tostring(existing.name))] = true
            end
        end
    end
    local request = {
        worldSeed = worldSeed,
        sectorID = sectorID,
        serial = serial,
        source = tostring(spec.source or "UNIFIED_GROUP_SPAWN"),
        locationID = spec.locationID,
        location = pos,
        locationKind = tostring(spec.locationKind or "camp"),
        factionID = spec.factionID,
        factionName = spec.factionName,
        factionArchetypeID = tostring(spec.factionArchetypeID or spec.archetypeID or "refugee"),
        groupType = spec.groupType,
        memberCount = math.max(1, math.min(Types.MAX_GROUP_MEMBERS or 8, math.floor(tonumber(spec.memberCount or spec.groupSize) or 3))),
        initialMission = tostring(spec.initialMission or spec.mission or "SCAVENGE"),
        createdAt = tonumber(spec.createdAt) or 0,
        usedNames = usedFactionNames,
        usedNamesNormalized = true,
    }
    local plan, reason = Generation.BuildGroupPlan(request)
    if not plan then return nil, reason end
    if spec.homeCommunityID then
        plan.homeCommunityID = tostring(spec.homeCommunityID)
    end
    if type(spec.memberSpecs) == "table" then
        plan.memberSpecs = spec.memberSpecs
    end
    local group, commitErr = Bootstrap.CommitGroupPlan(registry, plan, actorRegistry)
    if not group then return nil, commitErr end
    return group, plan
end

-- Commit one generic community generation plan without changing the global
-- bootstrap completion marker. Adopters use this seam for later population
-- growth; the bootstrap transaction below uses the same canonical write path.
function Bootstrap.CommitCommunityPlan(registry, item, actorRegistry)
    if type(registry) ~= "table"
        or type(registry.UpsertFaction) ~= "function"
        or type(registry.UpsertCommunity) ~= "function"
    then
        return nil, "survivor_world_registry_required"
    end
    if type(item) ~= "table"
        or tostring(item.communityID or "") == ""
        or tostring(item.factionID or "") == ""
        or type(item.location) ~= "table"
    then
        return nil, "survivor_world_community_plan_invalid"
    end

    local reason
    if item.factionPlan then
        local faction
        faction, reason = registry:UpsertFaction(item.factionPlan)
        if not faction then return nil, reason end
    end

    local location
    location, reason = registry:UpsertLocation({
        id = item.locationID or item.location.id,
        kind = item.location.kind,
        x = item.location.x,
        y = item.location.y,
        z = item.location.z,
        generation = {
            source = item.source,
            generationID = item.generationID,
            sectorID = item.sectorID,
            seed = item.seed,
        },
    })
    if not location then return nil, reason end

    local community
    community, reason = registry:UpsertCommunity({
        id = item.communityID,
        seed = item.seed,
        factionID = item.factionID,
        name = item.communityName,
        mode = "settled",
        status = "active",
        home = {
            x = item.location.x,
            y = item.location.y,
            z = item.location.z,
            radius = 24,
        },
        siteID = location.id,
        leaderActorID = item.leaderActorID,
        memberActorIDs = item.memberActorIDs,
        population = item.initialPopulation,
        generation = {
            source = item.source,
            generationID = item.generationID,
            sectorID = item.sectorID,
            seed = item.seed,
        },
    })
    if not community then return nil, reason end

    local groupUsed = { outfits = {}, weapons = {}, bags = {} }
    for index, actorID in ipairs(item.memberActorIDs or {}) do
        local memberRole, memberArch, factionType =
            resolveMemberArchetypeAndRole(item, index, item.seed)
        local actor
        actor, reason = ensureActor(
            actorRegistry,
            actorID,
            tostring(item.seed) .. ":" .. actorID,
            memberArch,
            item.location,
            actorExtension(
                item.factionID,
                item.communityID,
                nil,
                memberRole,
                factionType
            ),
            item.memberSpecs and item.memberSpecs[index] or nil,
            {
                factionType = factionType,
                factionRole = memberRole,
                worldAgeHours = item.createdAt,
                worldContext = item.worldContext,
                groupUsed = groupUsed,
            }
        )
        if not actor then return nil, reason end
    end

    if actorRegistry and item.skipAutoBonds ~= true
        and type(item.memberActorIDs) == "table" and #item.memberActorIDs >= 2
    then
        pcall(GroupBondGenerator.SeedGroup, actorRegistry, item.memberActorIDs, {
            groupID = item.communityID,
            seed = item.seed,
            archetypeID = item.factionArchetypeID,
            createdAt = item.createdAt,
            templateID = item.bondTemplateID,
            preserveNames = item.preserveMemberNames == true,
        })
    end

    local recorded
    recorded, reason = recordGeneration(registry, item, "COMMUNITY")
    if not recorded then return nil, reason end

    return community
end

function Bootstrap.Commit(registry, plan, actorRegistry)
    if type(registry) ~= "table"
        or type(registry.UpsertFaction) ~= "function"
    then
        return nil, "survivor_world_registry_required"
    end
    if type(plan) ~= "table"
        or tonumber(plan.schemaVersion)
            ~= Bootstrap.SCHEMA_VERSION
    then
        return nil, "survivor_world_bootstrap_plan_invalid"
    end

    local firstCommunityID
    for _, item in ipairs(plan.communities or {}) do
        if item.factionPlan then
            local faction, reason =
                registry:UpsertFaction(item.factionPlan)
            if not faction then return nil, reason end
        end
        local location, reason = registry:UpsertLocation({
            id = item.location.id,
            kind = item.location.kind,
            x = item.location.x,
            y = item.location.y,
            z = item.location.z,
            generation = {
                source = item.source,
                generationID = item.generationID,
                sectorID = item.sectorID,
                seed = item.seed,
            },
        })
        if not location then return nil, reason end
        local community
        community, reason = registry:UpsertCommunity({
            id = item.communityID,
            seed = item.seed,
            factionID = item.factionID,
            name = item.communityName,
            mode = "settled",
            status = "active",
            home = {
                x = item.location.x,
                y = item.location.y,
                z = item.location.z,
                radius = 24,
            },
            siteID = item.location.id,
            leaderActorID = item.leaderActorID,
            memberActorIDs = item.memberActorIDs,
            population = item.initialPopulation,
            generation = {
                source = item.source,
                generationID = item.generationID,
                sectorID = item.sectorID,
                seed = item.seed,
            },
        })
        if not community then return nil, reason end
        firstCommunityID =
            firstCommunityID or community.id

        local groupUsed = { outfits = {}, weapons = {}, bags = {} }
        for index, actorID in ipairs(
            item.memberActorIDs or {}
        ) do
            local memberRole, memberArch, factionType =
                resolveMemberArchetypeAndRole(item, index, item.seed)
            local actor
            actor, reason = ensureActor(
                actorRegistry,
                actorID,
                tostring(item.seed) .. ":" .. actorID,
                memberArch,
                item.location,
                actorExtension(
                    item.factionID,
                    item.communityID,
                    nil,
                    memberRole,
                    factionType
                ),
                item.memberSpecs and item.memberSpecs[index] or nil,
                {
                    factionType = factionType,
                    factionRole = memberRole,
                    worldAgeHours = item.createdAt,
                    worldContext = item.worldContext,
                    groupUsed = groupUsed,
                }
            )
            if not actor then return nil, reason end
        end
        if actorRegistry and item.skipAutoBonds ~= true
            and type(item.memberActorIDs) == "table" and #item.memberActorIDs >= 2
        then
            pcall(GroupBondGenerator.SeedGroup, actorRegistry, item.memberActorIDs, {
                groupID = item.communityID,
                seed = item.seed,
                archetypeID = item.factionArchetypeID,
                createdAt = item.createdAt,
                templateID = item.bondTemplateID,
                preserveNames = item.preserveMemberNames == true,
            })
        end
    end

    for _, item in ipairs(plan.groups or {}) do
        local group, reason = Bootstrap.CommitGroupPlan(
            registry,
            item,
            actorRegistry
        )
        if not group then return nil, reason end
    end

    local population = registry:GetPopulation()
    population.bootstrapCompleted = true
    population.bootstrapCompletedAt =
        math.max(0, tonumber(plan.createdAt) or 0)
    population.starterCommunityID = firstCommunityID
    population.worldSeed = registry:WorldSeed()
    registry:SetPopulation(population)

    return {
        communities = #plan.communities,
        groups = #plan.groups,
        starterCommunityID = firstCommunityID,
    }
end

function Bootstrap.EnsureRuntime(spec)
    spec = type(spec) == "table" and spec or {}
    local World = require
        "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
    local registry, reason = World.ActivateRuntime({
        worldSeed = Generation.ResolveWorldSeed(
            spec.worldSeed or {
                seed = spec.seed,
                seedString = spec.seedString,
            }
        ),
    })
    if not registry then return nil, reason end

    local counts = registry:Counts()
    local population = registry:GetPopulation()
    if counts.communities > 0
        or counts.groups > 0
        or population.bootstrapCompleted == true
    then
        return registry, "existing"
    end

    local plan
    plan, reason = Bootstrap.BuildPlan(spec)
    if not plan then return nil, reason end

    local Actors = require
        "PsychopatzCore/Actors/PsychopatzActors"
    local result
    result, reason = Bootstrap.Commit(
        registry,
        plan,
        spec.actorRegistry or Actors.DefaultRegistry
    )
    if not result then return nil, reason end

    World.RuntimeStore.MarkDirty("survivor_world_bootstrap")
    local saved
    saved, reason = World.RuntimeStore.Save()
    if not saved and reason ~= "not_dirty" then
        return nil, reason
    end
    return registry, "bootstrapped", result
end

Bootstrap.Generation = Generation

return Bootstrap
