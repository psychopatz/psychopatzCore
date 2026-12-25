-- Sector node/POI/water extraction and edge construction for CorridorGraph.
local Role = {}

function Role.attach(Graph)
    local I = Graph.Internal
    local PCUtil = I.PCUtil
    local ScavengeLedger = I.ScavengeLedger
    local reusableBuildingList = nil

    local function getMetaGrid()
        local world = type(getWorld) == "function" and getWorld() or nil
        if not world or type(world.getMetaGrid) ~= "function" then return nil end
        return world:getMetaGrid()
    end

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

    local function compareBySortHashAndPoiKey(a, b)
        if a.sortHash == b.sortHash then return a.poiKey < b.poiKey end
        return a.sortHash < b.sortHash
    end

    local function compareBySortHashAndCoords(a, b)
        if a.sortHash == b.sortHash then
            if a.x == b.x then return a.y < b.y end
            return a.x < b.x
        end
        return a.sortHash < b.sortHash
    end

    local function compareNearestEdge(left, right)
        if left.distSq == right.distSq then return left.node.id < right.node.id end
        return left.distSq < right.distSq
    end

    local function extractBuildingPOIs(metaGrid, sx, sy, worldSeed, nodes, minSpacingSq)
        if not metaGrid then return 0 end
        local size = Graph.SECTOR_SIZE
        local minX, minY = sx * size, sy * size
        local metaCell = nil
        if type(metaGrid.getCellData) == "function" then metaCell = metaGrid:getCellData(sx, sy)
        elseif type(metaGrid.getMetaGridFromTile) == "function" then metaCell = metaGrid:getMetaGridFromTile(minX, minY) end
        if not metaCell or type(metaCell.getBuildingsIntersecting) ~= "function" then return 0 end
        local buildings = getReusableBuildingList()
        metaCell:getBuildingsIntersecting(minX, minY, size, size, buildings)
        local isJavaList = type(buildings.size) == "function" and type(buildings.get) == "function"
        local total = isJavaList and (tonumber(buildings:size()) or 0) or (type(buildings) == "table" and #buildings or 0)
        if total <= 0 then return 0 end

        local clusters, clusterKeys = {}, {}
        for i = 0, math.min(total, Graph.BUILDING_INSPECTION_CAP) - 1 do
            local b = isJavaList and buildings:get(i) or buildings[i + 1]
            if b then
                local bx, by
                if type(b.getX) == "function" and type(b.getY) == "function" then
                    bx, by = I.finite(b:getX(), nil), I.finite(b:getY(), nil)
                    local bw = type(b.getW) == "function" and I.finite(b:getW(), 0) or 0
                    local bh = type(b.getH) == "function" and I.finite(b:getH(), 0) or 0
                    if bx and by then bx, by = bx + bw * 0.5, by + bh * 0.5 end
                elseif type(b) == "table" and b.x and b.y then
                    bx, by = I.finite(b.x, nil), I.finite(b.y, nil)
                end
                if bx and by then
                    local cKey = ScavengeLedger.PackClusterKey(bx, by)
                    local bucket = clusters[cKey]
                    if not bucket then
                        clusters[cKey] = { sumX = bx, sumY = by, count = 1, key = cKey }
                        clusterKeys[#clusterKeys + 1] = cKey
                    else
                        bucket.sumX, bucket.sumY, bucket.count = bucket.sumX + bx, bucket.sumY + by, bucket.count + 1
                    end
                end
            end
        end

        local candidates = {}
        for i = 1, #clusterKeys do
            local bucket = clusters[clusterKeys[i]]
            candidates[#candidates + 1] = {
                x = bucket.sumX / bucket.count, y = bucket.sumY / bucket.count, z = 0,
                poiKey = bucket.key, buildings = bucket.count,
                sortHash = Graph.MixSeed(worldSeed, "poi", bucket.key),
            }
        end
        PCUtil.sort(candidates, compareBySortHashAndPoiKey)

        local added, sKey = 0, I.sectorKey(sx, sy)
        for i = 1, #candidates do
            if added >= Graph.MAX_POI_NODES_PER_SECTOR or #nodes >= Graph.MAX_NODES_PER_SECTOR then break end
            local pt = candidates[i]
            local id = "poi_" .. tostring(sx) .. "_" .. tostring(sy) .. "_"
                .. tostring(math.floor(pt.x)) .. "_" .. tostring(math.floor(pt.y))
            if I.addNodeIfSpaced(nodes, {
                id = id, x = pt.x, y = pt.y, z = 0, kind = "poi",
                poiKey = pt.poiKey, buildings = pt.buildings, sectorKey = sKey,
            }, minSpacingSq) then added = added + 1 end
        end
        return added
    end

    local function emitNavCandidates(navCandidates, zx, zy, zw, zh, minX, minY, size, worldSeed)
        local cx, cy = zx + zw * 0.5, zy + zh * 0.5
        local function push(px, py)
            navCandidates[#navCandidates + 1] = {
                x = px, y = py, z = 0,
                sortHash = Graph.MixSeed(worldSeed, "nav", math.floor(px), math.floor(py)),
            }
        end
        if zw >= 48 or zh >= 48 then
            if zw >= zh then push(zx + 6, cy); push(cx, cy); push(zx + zw - 6, cy)
            else push(cx, zy + 6); push(cx, cy); push(cx, zy + zh - 6) end
        else
            push(cx, cy)
        end
        local touchesBorder = zx <= minX + 4 or (zx + zw) >= minX + size - 4
            or zy <= minY + 4 or (zy + zh) >= minY + size - 4
        if (zw >= 24 and zh >= 24) or (touchesBorder and math.min(zw, zh) >= 20) then
            if zw >= zh then push(cx, zy + 4); push(cx, zy + zh - 4)
            else push(zx + 4, cy); push(zx + zw - 4, cy) end
        end
    end

    local function pointInWaterZones(px, py, waterZones)
        if type(waterZones) ~= "table" or #waterZones == 0 then return false end
        for i = 1, #waterZones do
            local w = waterZones[i]
            if px >= w.minX and px <= w.maxX and py >= w.minY and py <= w.maxY then return true end
        end
        return false
    end

    function I.extractSectorNodes(sx, sy, worldSeed, options)
        local nodes, waterZones = {}, {}
        local metaGrid = getMetaGrid()
        if not metaGrid then return nodes, waterZones end

        local size = Graph.SECTOR_SIZE
        local minX, minY, sKey = sx * size, sy * size, I.sectorKey(sx, sy)
        local minSpacingSq = Graph.MIN_NODE_SPACING * Graph.MIN_NODE_SPACING
        local navCandidates, poiZoneCandidates, wildZoneCandidates = {}, {}, {}

        if type(metaGrid.getZonesIntersecting) == "function" then
            local zones = metaGrid:getZonesIntersecting(minX, minY, 0, size, size)
            if zones and type(zones.size) == "function" then
                local inspectCount = math.min(tonumber(zones:size()) or 0, Graph.ZONE_INSPECTION_CAP)
                for i = 0, inspectCount - 1 do
                    local zone = zones.get and zones:get(i) or nil
                    if zone then
                        local zType = zone.getType and tostring(zone:getType() or "") or ""
                        local zx, zy = I.finite(zone.getX and zone:getX(), nil), I.finite(zone.getY and zone:getY(), nil)
                        local zw, zh = I.finite(zone.getWidth and zone:getWidth(), 0), I.finite(zone.getHeight and zone:getHeight(), 0)
                        if zx and zy and zw > 0 and zh > 0 then
                            local cx, cy = zx + zw * 0.5, zy + zh * 0.5
                            if zType == "Nav" then
                                emitNavCandidates(navCandidates, zx, zy, zw, zh, minX, minY, size, worldSeed)
                            elseif zType == "Water" then
                                waterZones[#waterZones + 1] = { minX = zx, minY = zy, maxX = zx + zw, maxY = zy + zh }
                            elseif zType == "TownZone" or zType == "TrailerPark" then
                                poiZoneCandidates[#poiZoneCandidates + 1] = {
                                    x = cx, y = cy, z = 0,
                                    sortHash = Graph.MixSeed(worldSeed, "poizone", math.floor(cx), math.floor(cy)),
                                }
                            elseif zType == "Forest" or zType == "DeepForest" or zType == "Farm" then
                                wildZoneCandidates[#wildZoneCandidates + 1] = {
                                    x = cx, y = cy, z = 0,
                                    sortHash = Graph.MixSeed(worldSeed, "wild", math.floor(cx), math.floor(cy)),
                                }
                            end
                        end
                    end
                end
            end
        end

        PCUtil.sort(navCandidates, compareBySortHashAndCoords)
        local navCount = 0
        for i = 1, #navCandidates do
            if navCount >= Graph.MAX_NAV_NODES_PER_SECTOR then break end
            local pt = navCandidates[i]
            local id = "nav_" .. tostring(sx) .. "_" .. tostring(sy) .. "_"
                .. tostring(math.floor(pt.x)) .. "_" .. tostring(math.floor(pt.y))
            if I.addNodeIfSpaced(nodes, { id = id, x = pt.x, y = pt.y, z = pt.z or 0, kind = "nav", sectorKey = sKey }, minSpacingSq) then
                navCount = navCount + 1
            end
        end

        local poiCount = extractBuildingPOIs(metaGrid, sx, sy, worldSeed, nodes, minSpacingSq)
        if poiCount == 0 and #poiZoneCandidates > 0 then
            PCUtil.sort(poiZoneCandidates, compareBySortHashAndCoords)
            for i = 1, #poiZoneCandidates do
                if poiCount >= Graph.MAX_POI_NODES_PER_SECTOR or #nodes >= Graph.MAX_NODES_PER_SECTOR then break end
                local pt = poiZoneCandidates[i]
                local id = "poi_" .. tostring(sx) .. "_" .. tostring(sy) .. "_"
                    .. tostring(math.floor(pt.x)) .. "_" .. tostring(math.floor(pt.y))
                if I.addNodeIfSpaced(nodes, { id = id, x = pt.x, y = pt.y, z = 0, kind = "poi",
                    poiKey = ScavengeLedger.PackClusterKey(pt.x, pt.y), sectorKey = sKey }, minSpacingSq) then
                    poiCount = poiCount + 1
                end
            end
        end

        if navCount == 0 and poiCount == 0 and (not options or options.allowWildernessFallback ~= false) then
            local wildCount = 0
            if #wildZoneCandidates > 0 then
                PCUtil.sort(wildZoneCandidates, compareBySortHashAndCoords)
                for i = 1, #wildZoneCandidates do
                    if wildCount >= Graph.MAX_WILDERNESS_NODES_PER_SECTOR then break end
                    local pt = wildZoneCandidates[i]
                    if not pointInWaterZones(pt.x, pt.y, waterZones) then
                        local id = "wild_" .. tostring(sx) .. "_" .. tostring(sy) .. "_"
                            .. tostring(math.floor(pt.x)) .. "_" .. tostring(math.floor(pt.y))
                        if I.addNodeIfSpaced(nodes, { id = id, x = pt.x, y = pt.y, z = 0, kind = "wilderness",
                            poiKey = ScavengeLedger.PackClusterKey(pt.x, pt.y), sectorKey = sKey }, minSpacingSq) then
                            wildCount = wildCount + 1
                        end
                    end
                end
            end
            local cols, rows = 3, 2
            local cellW, cellH = math.floor(size / cols), math.floor(size / rows)
            for slot = 0, (cols * rows) - 1 do
                if wildCount >= Graph.MAX_WILDERNESS_NODES_PER_SECTOR then break end
                local col, row = slot % cols, math.floor(slot / cols)
                local hx = Graph.MixSeed(worldSeed, "wx", slot * 17 + 3, sx, sy)
                local hy = Graph.MixSeed(worldSeed, "wy", sy, slot * 31 + 7, sx)
                local wx = minX + col * cellW + 18 + (hx % math.max(1, cellW - 36))
                local wy = minY + row * cellH + 18 + (hy % math.max(1, cellH - 36))
                if not pointInWaterZones(wx, wy, waterZones) then
                    local id = "wild_" .. tostring(sx) .. "_" .. tostring(sy) .. "_"
                        .. tostring(math.floor(wx)) .. "_" .. tostring(math.floor(wy))
                    if I.addNodeIfSpaced(nodes, { id = id, x = wx, y = wy, z = 0, kind = "wilderness",
                        poiKey = ScavengeLedger.PackClusterKey(wx, wy), sectorKey = sKey }, minSpacingSq) then
                        wildCount = wildCount + 1
                    end
                end
            end
        end
        return nodes, waterZones
    end

    local function segmentIntersectsRect(ax, ay, bx, by, r)
        if math.max(ax, bx) < r.minX or math.min(ax, bx) > r.maxX
            or math.max(ay, by) < r.minY or math.min(ay, by) > r.maxY
        then return false end
        local dx, dy, tMin, tMax = bx - ax, by - ay, 0, 1
        if math.abs(dx) < 1e-6 then
            if ax < r.minX or ax > r.maxX then return false end
        else
            local t1, t2 = (r.minX - ax) / dx, (r.maxX - ax) / dx
            if t1 > t2 then t1, t2 = t2, t1 end
            tMin, tMax = math.max(tMin, t1), math.min(tMax, t2)
            if tMin > tMax then return false end
        end
        if math.abs(dy) < 1e-6 then
            if ay < r.minY or ay > r.maxY then return false end
        else
            local t1, t2 = (r.minY - ay) / dy, (r.maxY - ay) / dy
            if t1 > t2 then t1, t2 = t2, t1 end
            tMin, tMax = math.max(tMin, t1), math.min(tMax, t2)
            if tMin > tMax then return false end
        end
        return true
    end

    function Graph.SegmentCrossesWater(ax, ay, bx, by, waterZones)
        if type(waterZones) ~= "table" or #waterZones == 0 then return false end
        for i = 1, #waterZones do
            if segmentIntersectsRect(ax, ay, bx, by, waterZones[i]) then return true end
        end
        return false
    end

    local function classifyEdgeKind(a, b)
        if a.kind == "settlement" or b.kind == "settlement" then return "settlement" end
        if a.kind == "nav" and b.kind == "nav" then return "road" end
        if a.kind == "poi" or b.kind == "poi" then return "feeder" end
        return "wilderness"
    end

    function I.buildSectorEdges(nodes, waterZones)
        local edges, adj, seenPairs = {}, {}, {}
        local maxDistSq = Graph.MAX_EDGE_DISTANCE * Graph.MAX_EDGE_DISTANCE
        for i = 1, #nodes do adj[nodes[i].id] = {} end
        for i = 1, #nodes do
            local a, nearest = nodes[i], {}
            for j = 1, #nodes do
                if i ~= j then
                    local b = nodes[j]
                    local d2 = I.distSq(a.x, a.y, b.x, b.y)
                    if d2 <= maxDistSq then nearest[#nearest + 1] = { node = b, distSq = d2 } end
                end
            end
            PCUtil.sort(nearest, compareNearestEdge)
            for k = 1, math.min(#nearest, Graph.MAX_NEIGHBORS) do
                local b = nearest[k].node
                local pairKey = a.id < b.id and (a.id .. "|" .. b.id) or (b.id .. "|" .. a.id)
                if not seenPairs[pairKey] then
                    seenPairs[pairKey] = true
                    local eKind = classifyEdgeKind(a, b)
                    if eKind == "road" or not Graph.SegmentCrossesWater(a.x, a.y, b.x, b.y, waterZones) then
                        local d = math.sqrt(nearest[k].distSq)
                        edges[#edges + 1] = {
                            from = a.id, to = b.id, fromX = a.x, fromY = a.y,
                            toX = b.x, toY = b.y, weight = d, edgeKind = eKind,
                        }
                        adj[a.id][#adj[a.id] + 1] = { id = b.id, weight = d, edgeKind = eKind }
                        adj[b.id][#adj[b.id] + 1] = { id = a.id, weight = d, edgeKind = eKind }
                    end
                end
            end
        end
        return edges, adj
    end
end

return Role
