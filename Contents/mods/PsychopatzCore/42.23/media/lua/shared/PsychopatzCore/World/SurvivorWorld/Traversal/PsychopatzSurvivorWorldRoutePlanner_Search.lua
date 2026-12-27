-- Binary min-heap, combined graph collection, A* search, and merge helpers for RoutePlanner.
local Role = {}

function Role.attach(Planner)
    local I = Planner.Internal
    local CorridorGraph = I.CorridorGraph
    local Hazards = I.Hazards
    local ScavengeLedger = I.ScavengeLedger
    local Route = I.Route

    function I.normalizeArchetype(options)
        local raw = options and (options.archetype or options.groupType or options.role) or "DEFAULT"
        return string.upper(tostring(raw))
    end

    local function edgeArchetypeMultiplier(archetype, edgeKind, toNode, nowHours)
        local mult = 1.0
        if archetype == "TRADER" or archetype == "CARAVAN" then
            if edgeKind == "settlement" then mult = 0.78
            elseif edgeKind == "road" then mult = 0.85
            elseif edgeKind == "feeder" then mult = 1.15
            elseif edgeKind == "wilderness" then mult = 1.35 end
        elseif archetype == "SCAVENGER" or archetype == "LOOTER" then
            if edgeKind == "feeder" or (toNode and toNode.kind == "poi") then
                local dep = (toNode and toNode.poiKey and ScavengeLedger)
                    and ScavengeLedger.GetDepletionByKey(toNode.poiKey, nowHours) or 0
                mult = dep >= ScavengeLedger.EXHAUSTED_THRESHOLD and 1.85 or (0.82 + dep * 0.40)
            elseif edgeKind == "settlement" then
                mult = 0.95
            end
        elseif archetype == "REFUGEE" then
            if edgeKind == "wilderness" or edgeKind == "settlement" then mult = 0.85
            elseif edgeKind == "road" then mult = 1.08 end
        end
        return mult
    end

    local function heapPush(ids, fs, id, f)
        local idx = #ids + 1
        ids[idx], fs[idx] = id, f
        while idx > 1 do
            local parent = math.floor(idx / 2)
            if fs[idx] < fs[parent] or (fs[idx] == fs[parent] and ids[idx] < ids[parent]) then
                ids[idx], ids[parent] = ids[parent], ids[idx]
                fs[idx], fs[parent] = fs[parent], fs[idx]
                idx = parent
            else
                break
            end
        end
    end

    local function heapPop(ids, fs)
        local n = #ids
        if n == 0 then return nil, nil end
        local topID, topF = ids[1], fs[1]
        ids[1], fs[1] = ids[n], fs[n]
        ids[n], fs[n] = nil, nil
        n = n - 1
        local idx = 1
        while true do
            local left = idx * 2
            if left > n then break end
            local right, smallest = left + 1, left
            if right <= n and (fs[right] < fs[left]
                or (fs[right] == fs[left] and ids[right] < ids[left]))
            then smallest = right end
            if fs[smallest] < fs[idx]
                or (fs[smallest] == fs[idx] and ids[smallest] < ids[idx])
            then
                ids[idx], ids[smallest] = ids[smallest], ids[idx]
                fs[idx], fs[smallest] = fs[smallest], fs[idx]
                idx = smallest
            else
                break
            end
        end
        return topID, topF
    end

    function I.collectCombinedGraph(origin, destination, options)
        local sx1, sy1 = CorridorGraph.SectorCoords(origin.x, origin.y)
        local sx2, sy2 = CorridorGraph.SectorCoords(destination.x, destination.y)
        local sectors, seenSec, sectorCount = {}, {}, 0
        local maxSec = Planner.MAX_SECTORS_PER_ROUTE or 24

        local function pushSector(sx, sy)
            if sectorCount >= maxSec then return end
            local k = tostring(sx) .. ":" .. tostring(sy)
            if seenSec[k] then return end
            seenSec[k] = true
            sectors[#sectors + 1] = CorridorGraph.EnsureSector(sx, sy, options)
            sectorCount = sectorCount + 1
        end

        -- Always guarantee origin and destination sectors are extracted first
        -- (prevents long diagonal trips from filling the sector cap before reaching the goal).
        pushSector(sx1, sy1)
        pushSector(sx2, sy2)

        -- Walk corridor sectors along the line between origin and destination
        local dSx, dSy = sx2 - sx1, sy2 - sy1
        local steps = math.max(math.abs(dSx), math.abs(dSy))
        if steps > 0 then
            for step = 0, steps do
                local t = step / steps
                local cx = math.floor(sx1 + dSx * t + 0.5)
                local cy = math.floor(sy1 + dSy * t + 0.5)
                pushSector(cx, cy)
            end
            -- Add 1-sector perpendicular corridor padding around the centerline
            for step = 0, steps do
                if sectorCount >= maxSec then break end
                local t = step / steps
                local cx = math.floor(sx1 + dSx * t + 0.5)
                local cy = math.floor(sy1 + dSy * t + 0.5)
                if math.abs(dSx) >= math.abs(dSy) then
                    pushSector(cx, cy - 1)
                    pushSector(cx, cy + 1)
                else
                    pushSector(cx - 1, cy)
                    pushSector(cx + 1, cy)
                end
            end
        end

        local nodes, nodesByID, adj, waterZones = {}, {}, {}, {}
        for i = 1, #sectors do
            local sec = sectors[i]
            if type(sec.waterZones) == "table" then
                for w = 1, #sec.waterZones do waterZones[#waterZones + 1] = sec.waterZones[w] end
            end
            for j = 1, #sec.nodes do
                local n = sec.nodes[j]
                if not nodesByID[n.id] then
                    nodesByID[n.id], nodes[#nodes + 1], adj[n.id] = n, n, {}
                end
            end
        end
        for i = 1, #sectors do
            for id, list in pairs(sectors[i].adj) do
                local target = adj[id]
                if target then
                    for k = 1, #list do target[#target + 1] = list[k] end
                end
            end
        end

        if #sectors > 1 and #nodes > 1 then
            local bridgeMaxSq = CorridorGraph.MAX_EDGE_DISTANCE * CorridorGraph.MAX_EDGE_DISTANCE
            for i = 1, #nodes do
                local a = nodes[i]
                for j = i + 1, #nodes do
                    local b = nodes[j]
                    if a.sectorKey ~= b.sectorKey then
                        local d2 = I.distSq(a.x, a.y, b.x, b.y)
                        if d2 <= bridgeMaxSq then
                            local eKind = (a.kind == "nav" and b.kind == "nav") and "road"
                                or ((a.kind == "settlement" or b.kind == "settlement") and "settlement"
                                or ((a.kind == "poi" or b.kind == "poi") and "feeder" or "wilderness"))
                            if eKind == "road" or not CorridorGraph.SegmentCrossesWater
                                or not CorridorGraph.SegmentCrossesWater(a.x, a.y, b.x, b.y, waterZones)
                            then
                                local w = math.sqrt(d2)
                                adj[a.id][#adj[a.id] + 1] = { id = b.id, weight = w, edgeKind = eKind }
                                adj[b.id][#adj[b.id] + 1] = { id = a.id, weight = w, edgeKind = eKind }
                            end
                        end
                    end
                end
            end
        end
        return nodes, nodesByID, adj
    end

    function I.findNearestNode(nodes, x, y, maxRadius)
        local best, bestDistSq = nil, maxRadius * maxRadius
        for i = 1, #nodes do
            local n = nodes[i]
            local d2 = I.distSq(x, y, n.x, n.y)
            if d2 < bestDistSq or (d2 == bestDistSq and best and n.id < best.id) then
                bestDistSq, best = d2, n
            end
        end
        return best
    end

    function I.runAStar(startNode, goalNode, nodesByID, adj, archetype, nowHours, nowMs)
        if startNode.id == goalNode.id then return { startNode } end
        local heapIds, heapF, closed, cameFrom = {}, {}, {}, {}
        local gScore = { [startNode.id] = 0 }
        heapPush(heapIds, heapF, startNode.id, I.dist(startNode.x, startNode.y, goalNode.x, goalNode.y))
        local expansions = 0

        while #heapIds > 0 and expansions < Planner.MAX_EXPANSIONS do
            local bestID = heapPop(heapIds, heapF)
            if not bestID then break end
            if not closed[bestID] then
                if bestID == goalNode.id then
                    local rev, cur, path = {}, bestID, {}
                    while cur do rev[#rev + 1] = nodesByID[cur]; cur = cameFrom[cur] end
                    for i = #rev, 1, -1 do path[#path + 1] = rev[i] end
                    return path
                end
                closed[bestID] = true
                expansions = expansions + 1
                local fromNode = nodesByID[bestID]
                local neighbors = adj[bestID] or {}
                local curG = gScore[bestID] or math.huge
                for i = 1, #neighbors do
                    local edge = neighbors[i]
                    local nid = edge.id
                    local toNode = nodesByID[nid]
                    if not closed[nid] and toNode then
                        local midX, midY = (fromNode.x + toNode.x) * 0.5, (fromNode.y + toNode.y) * 0.5
                        local hazMult, blocked = 1.0, false
                        if fromNode and Hazards and type(Hazards.EvaluateCorridorCost) == "function" then
                            hazMult, blocked = Hazards.EvaluateCorridorCost(midX, midY)
                        end
                        if not blocked and CorridorGraph.EvaluateDynamicCost then
                            local dynMult, dynBlocked = CorridorGraph.EvaluateDynamicCost(midX, midY, nowMs)
                            if dynBlocked then blocked = true else hazMult = hazMult * dynMult end
                        end
                        if not blocked then
                            if CorridorGraph.EvaluateZombieHazardMultiplier then
                                hazMult = hazMult * CorridorGraph.EvaluateZombieHazardMultiplier(midX, midY)
                            end
                            if archetype == "REFUGEE" and hazMult > 1.0 then
                                hazMult = 1.0 + (hazMult - 1.0) * 1.35
                            end
                            local tentativeG = curG + (edge.weight * hazMult
                                * edgeArchetypeMultiplier(archetype, edge.edgeKind, toNode, nowHours))
                            if tentativeG < (gScore[nid] or math.huge) then
                                cameFrom[nid], gScore[nid] = bestID, tentativeG
                                heapPush(heapIds, heapF, nid,
                                    tentativeG + I.dist(toNode.x, toNode.y, goalNode.x, goalNode.y))
                            end
                        end
                    end
                end
            end
        end
        return nil
    end

    function I.decimateWaypoints(path, maxCount)
        if #path <= maxCount then return path end
        local out, step = { path[1] }, (#path - 1) / (maxCount - 1)
        for i = 1, maxCount - 2 do
            local idx = math.max(2, math.min(#path - 1, math.floor(1 + i * step + 0.5)))
            if path[idx] ~= out[#out] then out[#out + 1] = path[idx] end
        end
        out[#out + 1] = path[#path]
        return out
    end

    function I.nodeTag(n, isPitStop)
        if isPitStop then return n.kind == "wilderness" and "pit_stop_wilderness" or "pit_stop_poi" end
        if n.kind == "settlement" then return "settlement_node" end
        if n.kind == "poi" then return "poi_node" end
        if n.kind == "wilderness" then return "wilderness_node" end
        return "street_node"
    end

    function I.tryMergeOntoPoints(startPt, endPt, pts, mergeRadiusSq, destTolSq, isNodeList)
        if type(pts) ~= "table" or #pts < 2 then return nil end
        local last = pts[#pts]
        if I.distSq(last.x, last.y, endPt.x, endPt.y) > destTolSq then return nil end
        local originToDestSq = I.distSq(startPt.x, startPt.y, endPt.x, endPt.y)
        local bestIdx, bestMergeDistSq = nil, mergeRadiusSq
        for i = (isNodeList and 1 or 2), (isNodeList and #pts or (#pts - 1)) do
            local pt = pts[i]
            local dSq = I.distSq(startPt.x, startPt.y, pt.x, pt.y)
            if dSq <= bestMergeDistSq and I.distSq(pt.x, pt.y, endPt.x, endPt.y) < originToDestSq then
                bestMergeDistSq, bestIdx = dSq, i
            end
        end
        if not bestIdx then return nil end
        local merged = { startPt }
        for i = bestIdx, #pts do
            local pt = pts[i]
            merged[#merged + 1] = {
                x = pt.x, y = pt.y, z = pt.z or 0,
                tag = isNodeList and I.nodeTag(pt, false) or pt.tag,
                waitHours = pt.waitHours or 0,
            }
        end
        merged[#merged + 1] = endPt
        return Route.Normalize(merged, startPt, endPt)
    end
end

return Role
