-- Site selection and community/group plan builders for SurvivorWorldBootstrap.
local Role = {}

function Role.attach(Bootstrap)
    local I = Bootstrap.Internal
    local PCUtil = I.PCUtil
    local Generation = I.Generation

    local META_CELL_SIZE = 256
    local reusableBuildingList = nil
    local OFFSETS = {
        { x = 0, y = 0 }, { x = 1, y = 0 }, { x = -1, y = 0 }, { x = 0, y = 1 },
        { x = 0, y = -1 }, { x = 1, y = 1 }, { x = -1, y = 1 }, { x = 1, y = -1 },
    }

    local function getReusableBuildingList()
        if reusableBuildingList ~= nil then
            if type(reusableBuildingList.clear) == "function" then reusableBuildingList:clear()
            else PCUtil.clearArray(reusableBuildingList, 1) end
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

    local function compareSiteById(left, right) return left.id < right.id end

    local function snapToResidential(px, py, isSpaced)
        local world = type(getWorld) == "function" and getWorld() or nil
        local metaGrid = world and type(world.getMetaGrid) == "function" and world:getMetaGrid() or nil
        if not metaGrid then return px, py end

        local qx, qy, qSize = px - 240, py - 240, 480
        local minCx, maxCx = math.floor(qx / META_CELL_SIZE), math.floor((qx + qSize) / META_CELL_SIZE)
        local minCy, maxCy = math.floor(qy / META_CELL_SIZE), math.floor((qy + qSize) / META_CELL_SIZE)
        local bestX, bestY, bestScore = nil, nil, -1
        local list = getReusableBuildingList()
        for cx = minCx, maxCx do
            for cy = minCy, maxCy do
                local metaCell = nil
                if type(metaGrid.getCellData) == "function" then
                    metaCell = metaGrid:getCellData(cx, cy)
                elseif type(metaGrid.getMetaGridFromTile) == "function" then
                    metaCell = metaGrid:getMetaGridFromTile(cx * META_CELL_SIZE, cy * META_CELL_SIZE)
                end
                if metaCell and type(metaCell.getBuildingsIntersecting) == "function" then
                    if type(list.clear) == "function" then list:clear()
                    else PCUtil.clearArray(list, 1) end
                    metaCell:getBuildingsIntersecting(qx, qy, qSize, qSize, list)
                    local isJavaList = type(list.size) == "function" and type(list.get) == "function"
                    local totalB = math.min(32, isJavaList and (tonumber(list:size()) or 0) or #list)
                    for bi = 0, totalB - 1 do
                        local b = isJavaList and list:get(bi) or list[bi + 1]
                        if b and type(b.getX) == "function" and type(b.getY) == "function" then
                            local bx, by = tonumber(b:getX()), tonumber(b:getY())
                            local bw = type(b.getW) == "function" and (tonumber(b:getW()) or 0) or 0
                            local bh = type(b.getH) == "function" and (tonumber(b:getH()) or 0) or 0
                            if bx and by and bw >= 5 and bh >= 5 then
                                local rcx, rcy = bx + bw * 0.5, by + bh * 0.5
                                if isSpaced(rcx, rcy) then
                                    local score = (bw >= 6 and bh >= 6) and 10 or 2
                                    local rooms = type(b.getRooms) == "function" and b:getRooms() or nil
                                    if rooms and type(rooms.size) == "function" then
                                        for ri = 0, math.min(12, tonumber(rooms:size()) or 0) - 1 do
                                            local rm = rooms:get(ri)
                                            local rName = rm and type(rm.getName) == "function"
                                                and string.lower(tostring(rm:getName() or "")) or ""
                                            if rName == "bedroom" or rName == "kitchen"
                                                or rName == "livingroom" or rName == "diningroom"
                                            then score = score + 20
                                            elseif rName == "warehouse" or rName == "garage"
                                                or rName == "storage" or rName == "factory"
                                            then score = score - 15 end
                                        end
                                    end
                                    if score > bestScore then
                                        bestScore, bestX, bestY = score, math.floor(rcx), math.floor(rcy)
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        if bestX and bestY then return bestX, bestY end
        return px, py
    end

    local function siteList(spec, worldSeed)
        local supplied = type(spec.sites) == "table" and spec.sites or nil
        local output = {}
        if supplied then
            for index = 1, #supplied do
                local item = supplied[index]
                local position = I.point(item and (item.position or item.home or item))
                if position then
                    output[#output + 1] = {
                        id = tostring(item.id or item.locationID or item.locationId or ("bootstrap_site_" .. index)),
                        position = position, kind = tostring(item.kind or "settlement"),
                    }
                end
            end
            PCUtil.sort(output, compareSiteById)
            if #output > 0 then return output end
        end

        local anchor = I.point(spec.anchor)
        if not anchor then return nil, "survivor_world_bootstrap_anchor_required" end
        local sectorSize = math.max(1, math.floor(tonumber(spec.sectorSize) or Generation.DEFAULT_SECTOR_SIZE))
        local _, sx, sy = Generation.SectorID(anchor.x, anchor.y, sectorSize)
        local count = I.integer(spec.siteCount, 1, #OFFSETS,
            math.max(tonumber(spec.communityCount) or Bootstrap.DEFAULT_COMMUNITIES,
                tonumber(spec.groupCount) or Bootstrap.DEFAULT_GROUPS))
        local minSpacing = math.max(0, tonumber(spec.minSettlementSpacing) or Bootstrap.MIN_SETTLEMENT_SPACING)
        local sectorStep = math.max(1, math.ceil(minSpacing / math.max(1, sectorSize)))
        local minSpacingSq = minSpacing * minSpacing
        local function isSpaced(px, py)
            if minSpacingSq <= 0 then return true end
            for i = 1, #output do
                local dx, dy = px - output[i].position.x, py - output[i].position.y
                if (dx * dx + dy * dy) < minSpacingSq then return false end
            end
            return true
        end

        for index = 1, count do
            local offset = OFFSETS[index]
            local sectorID = "psector_" .. tostring(sx + offset.x * sectorStep)
                .. "_" .. tostring(sy + offset.y * sectorStep)
            local center = assert(Generation.SectorCenter(sectorID, sectorSize))
            local seed = Generation.GenerationSeed(worldSeed, "BOOTSTRAP_SITE", sectorID, index, "CORE")
            local half = math.max(32, math.floor(sectorSize * 0.25))
            local dx = (seed % (half * 2 + 1)) - half
            local dy = (Generation.SeedText(tostring(seed) .. ":Y") % (half * 2 + 1)) - half
            local px, py = center.x + dx, center.y + dy
            if not isSpaced(px, py) then px, py = center.x, center.y end
            px, py = snapToResidential(px, py, isSpaced)
            output[#output + 1] = {
                id = Generation.EntityID("location", worldSeed, sectorID, index),
                sectorID = sectorID,
                position = { x = px, y = py, z = anchor.z },
                kind = "settlement",
            }
        end
        return output
    end

    local function communityPlans(spec, sites, worldSeed)
        local count = I.integer(spec.communityCount, 1, math.min(Bootstrap.MAX_COMMUNITIES, #sites),
            math.min(Bootstrap.DEFAULT_COMMUNITIES, #sites))
        local output, usedFactionNames, usedCommunityNames = {}, {}, {}
        for index = 1, count do
            local site = sites[index]
            local sectorID = site.sectorID or Generation.SectorID(site.position.x, site.position.y, spec.sectorSize)
            local request = {
                worldSeed = worldSeed, sectorID = sectorID, serial = index,
                source = tostring(spec.source or "CORE_SURVIVOR_WORLD_BOOTSTRAP"),
                locationID = site.id, location = site.position, locationKind = site.kind,
                initialPopulation = spec.communityPopulation, createdAt = spec.createdAt,
                usedNames = usedFactionNames, usedNamesNormalized = true,
                usedCommunityNames = usedCommunityNames, usedCommunityNamesNormalized = true,
            }
            if index == 1 and spec.primaryArchetypeID then
                request.factionArchetypeID = tostring(spec.primaryArchetypeID)
            end
            local plan, reason = Generation.BuildCommunityPlan(request)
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
        local count = I.integer(spec.groupCount, 1, Bootstrap.MAX_GROUPS, Bootstrap.DEFAULT_GROUPS)
        local output = {}
        local primaryGroupCount = I.integer(spec.primaryGroupCount, 0, math.min(count, Bootstrap.MAX_GROUPS), 0)
        for index = 1, count do
            local site = sites[((index - 1) % #sites) + 1]
            local home = index <= primaryGroupCount and communities[1]
                or communities[((index - 1) % #communities) + 1]
            local sectorID = site.sectorID or Generation.SectorID(site.position.x, site.position.y, spec.sectorSize)
            local request = {
                worldSeed = worldSeed, sectorID = sectorID, serial = 1000 + index,
                source = tostring(spec.source or "CORE_SURVIVOR_WORLD_BOOTSTRAP"),
                locationID = site.id, location = site.position, locationKind = site.kind,
                factionID = home.factionID,
                factionName = home.factionPlan and home.factionPlan.name or home.factionID,
                factionArchetypeID = home.factionArchetypeID,
                memberCount = spec.groupSize, createdAt = spec.createdAt,
            }
            if index <= primaryGroupCount and spec.primaryArchetypeID then
                request.groupType = tostring(spec.primaryGroupType or "MOBILE")
                request.factionArchetypeID = tostring(spec.primaryArchetypeID)
                request.factionID = communities[1].factionID
                request.factionName = communities[1].factionPlan and communities[1].factionPlan.name or communities[1].factionID
                request.initialMission = tostring(spec.primaryMission or "TRAVEL")
            end
            local plan, reason = Generation.BuildGroupPlan(request)
            if not plan then return nil, reason end
            plan.homeCommunityID = home.communityID
            output[#output + 1] = plan
        end
        return output
    end

    function Bootstrap.BuildPlan(spec)
        spec = type(spec) == "table" and spec or {}
        local worldSeed = Generation.ResolveWorldSeed(
            spec.worldSeed or { seed = spec.seed, seedString = spec.seedString })
        local sites, reason = siteList(spec, worldSeed)
        if not sites then return nil, reason end
        local communities
        communities, reason = communityPlans(spec, sites, worldSeed)
        if not communities then return nil, reason end
        local groups
        groups, reason = groupPlans(spec, sites, communities, worldSeed)
        if not groups then return nil, reason end
        return {
            schemaVersion = Bootstrap.SCHEMA_VERSION, worldSeed = worldSeed,
            source = tostring(spec.source or "CORE_SURVIVOR_WORLD_BOOTSTRAP"),
            sites = sites, communities = communities, groups = groups,
        }
    end
end

return Role
