-- Actor/group/community commit helpers for SurvivorWorldBootstrap.
local Role = {}

function Role.attach(Bootstrap)
    local I = Bootstrap.Internal
    local Util = I.Util
    local Generation = I.Generation
    local Identity = I.Identity
    local GroupBondGenerator = I.GroupBondGenerator
    local Types = I.Types
    local FactionProfiles = I.FactionProfiles

    function I.actorExtension(factionID, communityID, groupID, role, factionType)
        return {
            [Bootstrap.AFFILIATION_EXTENSION] = {
                factionID = factionID, factionType = factionType,
                factionArchetypeID = factionType, communityID = communityID,
                groupID = groupID, role = role,
            },
        }
    end

    function I.resolveMemberArchetypeAndRole(item, index, seed)
        local factionType = item.factionType or item.factionArchetypeID or "settler"
        local plannedRole = type(item.memberRoles) == "table" and item.memberRoles[index] or nil
        local plannedArch = type(item.memberArchetypeIDs) == "table" and item.memberArchetypeIDs[index] or nil
        if plannedRole and plannedArch and not FactionProfiles.Exists(plannedArch) then
            return plannedRole, plannedArch, factionType
        end
        local defRole, defArch = FactionProfiles.ResolveMemberRoleAndArchetype(factionType, index, seed)
        local role = plannedRole or defRole
        local arch = (plannedArch and not FactionProfiles.Exists(plannedArch)) and plannedArch or defArch
        return role, arch, factionType
    end

    function I.collectUsedNames(actorRegistry)
        local used = {}
        if type(actorRegistry) ~= "table" or type(actorRegistry.records) ~= "table" then
            return used
        end
        for _, rec in pairs(actorRegistry.records) do
            local dn = type(rec) == "table" and type(rec.identity) == "table"
                and rec.identity.displayName or nil
            if type(dn) == "string" and dn ~= "" then
                used[string.lower(dn)] = true
            end
        end
        return used
    end

    function I.ensureActor(actorRegistry, actorID, seed, archetypeID, position, extension, memberSpec, loadoutContext)
        if not actorRegistry then return true end
        local existing = actorRegistry:Get(actorID)
        if existing then
            local memberExtensions = type(memberSpec) == "table" and memberSpec.extensions or nil
            local identity = type(memberExtensions) == "table" and memberExtensions[Identity.EXTENSION] or nil
            if type(identity) == "table" and type(actorRegistry.AttachIdentity) == "function" then
                local updated = actorRegistry:AttachIdentity(actorID, identity)
                if updated then return updated end
            end
            return existing
        end
        local safeArch = (archetypeID and not FactionProfiles.Exists(archetypeID)) and archetypeID or "general"
        local ctx = type(loadoutContext) == "table" and loadoutContext or {}
        local actorSpec = {
            actorId = actorID, identitySeed = seed, archetypeID = safeArch,
            factionType = ctx.factionType, factionRole = ctx.factionRole,
            worldAgeHours = ctx.worldAgeHours, worldContext = ctx.worldContext, groupUsed = ctx.groupUsed,
            ownerMod = "PsychopatzCore",
            providerLease = {
                provider = "PsychopatzCore", owner = "PsychopatzCore:survivor_world",
                state = "abstract", acquiredAt = 0,
            },
            world = { position = Util.clone(position) },
            extensions = extension,
        }
        if type(memberSpec) == "table" then
            actorSpec.identitySeed = memberSpec.identitySeed or seed
            actorSpec.archetypeID = memberSpec.archetypeID or actorSpec.archetypeID
            actorSpec.identity = Util.clone(memberSpec.identity)
            actorSpec.appearance = Util.clone(memberSpec.appearance)
            actorSpec.starterItems = Util.clone(memberSpec.startingItems)
            actorSpec.source = Util.clone(memberSpec.source)
            actorSpec.extensions = Util.clone(extension or {})
            for extensionID, extensionValue in pairs(memberSpec.extensions or {}) do
                if actorSpec.extensions[extensionID] == nil then
                    actorSpec.extensions[extensionID] = Util.clone(extensionValue)
                end
            end
        end
        return actorRegistry:Create(actorSpec)
    end

    function I.recordGeneration(registry, item, kind)
        if type(registry.GetPopulation) ~= "function" or type(registry.SetPopulation) ~= "function" then
            return nil, "survivor_world_population_api_unavailable"
        end
        local generationID = Types.SafeID(item.generationID)
        local sectorID = Types.SafeID(item.sectorID)
        if not generationID or not sectorID then return nil, "survivor_world_generation_metadata_invalid" end
        local population = registry:GetPopulation()
        population.provenance = population.provenance or {}
        population.provenance[generationID] = {
            source = item.source, generationID = generationID,
            kind = kind == "GROUP" and "group" or "community",
            groupID = item.groupID, communityID = item.communityID,
            requestKey = item.requestKey, requestSignature = item.requestSignature,
            sectorID = sectorID, createdAt = math.max(0, tonumber(item.createdAt) or 0), seed = item.seed,
        }
        population.committedOrder = population.committedOrder or {}
        local committed = false
        for _, existing in ipairs(population.committedOrder) do
            if tostring(existing) == generationID then committed = true; break end
        end
        if not committed then population.committedOrder[#population.committedOrder + 1] = generationID end
        population.nextGenerationSerial = math.max(1, tonumber(population.nextGenerationSerial) or 1,
            (tonumber(item.serial) or 0) + 1)
        population.sectors = population.sectors or {}
        local sector = population.sectors[sectorID] or { id = sectorID }
        if kind == "GROUP" then sector.hadGroups = true else sector.hadCommunities = true end
        population.sectors[sectorID] = sector
        registry:SetPopulation(population)
        return true
    end

    function Bootstrap.CommitGroupPlan(registry, item, actorRegistry)
        if type(registry) ~= "table" or type(registry.UpsertGroup) ~= "function" then
            return nil, "survivor_world_registry_required"
        end
        if type(item) ~= "table" or tostring(item.groupID or "") == ""
            or tostring(item.factionID or "") == "" or type(item.location) ~= "table"
        then return nil, "survivor_world_group_plan_invalid" end

        local reason
        if item.factionPlan then
            local faction
            faction, reason = registry:UpsertFaction(item.factionPlan)
            if not faction then return nil, reason end
        end
        if item.locationID and type(registry.UpsertLocation) == "function" then
            local location
            location, reason = registry:UpsertLocation({
                id = item.locationID, kind = item.location.kind,
                x = item.location.x, y = item.location.y, z = item.location.z,
                generation = { source = item.source, generationID = item.generationID,
                    sectorID = item.sectorID, seed = item.seed },
            })
            if not location then return nil, reason end
        end

        local group
        group, reason = registry:UpsertGroup({
            id = item.groupID, seed = item.seed, factionID = item.factionID,
            homeCommunityID = item.homeCommunityID, groupType = item.groupType,
            leaderActorID = item.leaderActorID, memberActorIDs = item.memberActorIDs,
            mission = item.initialMission, state = "IDLE", location = item.location,
            resources = {
                food = 50, water = 50, ammo = item.factionArchetypeID == "looter" and 50 or 15,
                medical = 10, materials = 0,
            },
            generation = { source = item.source, generationID = item.generationID,
                sectorID = item.sectorID, seed = item.seed },
        })
        if not group then return nil, reason end

        local groupUsed = { outfits = {}, weapons = {}, bags = {}, names = I.collectUsedNames(actorRegistry) }
        for index, actorID in ipairs(item.memberActorIDs or {}) do
            local memberRole, memberArch, factionType = I.resolveMemberArchetypeAndRole(item, index, item.seed)
            local actor
            actor, reason = I.ensureActor(actorRegistry, actorID, tostring(item.seed) .. ":" .. actorID,
                memberArch, item.location,
                I.actorExtension(item.factionID, item.actorCommunityID, item.groupID, memberRole, factionType),
                item.memberSpecs and item.memberSpecs[index] or nil,
                { factionType = factionType, factionRole = memberRole, worldAgeHours = item.createdAt,
                    worldContext = item.worldContext, groupUsed = groupUsed })
            if not actor then return nil, reason end
        end

        if actorRegistry and item.skipAutoBonds ~= true
            and type(item.memberActorIDs) == "table" and #item.memberActorIDs >= 2
        then
            pcall(GroupBondGenerator.SeedGroup, actorRegistry, item.memberActorIDs, {
                groupID = item.groupID, seed = item.seed, archetypeID = item.factionArchetypeID,
                createdAt = item.createdAt, templateID = item.bondTemplateID,
                preserveNames = item.preserveMemberNames == true,
            })
        end

        local recorded
        recorded, reason = I.recordGeneration(registry, item, "GROUP")
        if not recorded then return nil, reason end
        return group
    end

    function Bootstrap.CreateUnifiedGroup(registry, spec, actorRegistry)
        if type(registry) ~= "table" or type(spec) ~= "table" then
            return nil, "unified_group_spec_required"
        end
        local pos = I.point(spec.location or spec.position or spec)
        if not pos then return nil, "unified_group_location_required" end
        local worldSeed = tonumber(spec.worldSeed)
            or (type(registry.WorldSeed) == "function" and registry:WorldSeed()) or 1
        local sectorSize = math.max(1, math.floor(tonumber(spec.sectorSize) or Generation.DEFAULT_SECTOR_SIZE))
        local sectorID = tostring(spec.sectorID or Generation.SectorID(pos.x, pos.y, sectorSize))
        local serial = math.floor(tonumber(spec.serial)
            or (Util.hash(tostring(spec.source or "UNIFIED") .. ":" .. tostring(pos.x)
                .. ":" .. tostring(pos.y) .. ":" .. tostring(spec.createdAt or 0)) % 900000) + 10000)
        local usedFactionNames = nil
        if not spec.factionID and type(registry.ListFactions) == "function" then
            usedFactionNames = {}
            for _, existing in ipairs(registry:ListFactions() or {}) do
                if existing and existing.name then
                    usedFactionNames[string.lower(tostring(existing.name))] = true
                end
            end
        end
        local plan, reason = Generation.BuildGroupPlan({
            worldSeed = worldSeed, sectorID = sectorID, serial = serial,
            source = tostring(spec.source or "UNIFIED_GROUP_SPAWN"),
            locationID = spec.locationID, location = pos,
            locationKind = tostring(spec.locationKind or "camp"),
            factionID = spec.factionID, factionName = spec.factionName,
            factionArchetypeID = tostring(spec.factionArchetypeID or spec.archetypeID or "refugee"),
            groupType = spec.groupType,
            memberCount = math.max(1, math.min(Types.MAX_GROUP_MEMBERS or 8,
                math.floor(tonumber(spec.memberCount or spec.groupSize) or 3))),
            initialMission = tostring(spec.initialMission or spec.mission or "SCAVENGE"),
            createdAt = tonumber(spec.createdAt) or 0,
            usedNames = usedFactionNames, usedNamesNormalized = true,
        })
        if not plan then return nil, reason end
        if spec.homeCommunityID then plan.homeCommunityID = tostring(spec.homeCommunityID) end
        if type(spec.memberSpecs) == "table" then plan.memberSpecs = spec.memberSpecs end
        local group, commitErr = Bootstrap.CommitGroupPlan(registry, plan, actorRegistry)
        if not group then return nil, commitErr end
        return group, plan
    end

    function Bootstrap.CommitCommunityPlan(registry, item, actorRegistry)
        if type(registry) ~= "table" or type(registry.UpsertFaction) ~= "function"
            or type(registry.UpsertCommunity) ~= "function"
        then return nil, "survivor_world_registry_required" end
        if type(item) ~= "table" or tostring(item.communityID or "") == ""
            or tostring(item.factionID or "") == "" or type(item.location) ~= "table"
        then return nil, "survivor_world_community_plan_invalid" end

        local reason
        if item.factionPlan then
            local faction
            faction, reason = registry:UpsertFaction(item.factionPlan)
            if not faction then return nil, reason end
        end
        local location
        location, reason = registry:UpsertLocation({
            id = item.locationID or item.location.id, kind = item.location.kind,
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
            siteID = location.id, leaderActorID = item.leaderActorID,
            memberActorIDs = item.memberActorIDs, population = item.initialPopulation,
            generation = { source = item.source, generationID = item.generationID,
                sectorID = item.sectorID, seed = item.seed },
        })
        if not community then return nil, reason end

        local groupUsed = { outfits = {}, weapons = {}, bags = {}, names = I.collectUsedNames(actorRegistry) }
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
        local recorded
        recorded, reason = I.recordGeneration(registry, item, "COMMUNITY")
        if not recorded then return nil, reason end
        return community
    end
end

return Role
