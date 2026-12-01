-- Deterministic 3-tier corridor route planner over PsychopatzSurvivorWorldCorridorGraph.
-- Produces canonical PsychopatzSurvivorWorldGroupRoute polylines for both
-- DynamicTrading (DTAbstract) and Project Hoomans.
-- Uses a flat-array binary min-heap for O(log N) A* pops, archetype edge weighting,
-- revision-stamped O(1) route caching, and lazy-regen ScavengeLedger pit-stop tagging.

local Route = require
    "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldGroupRoute"
local CorridorGraph = require
    "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldCorridorGraph"
local Hazards = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldHazards"
local ScavengeLedger = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldScavengeLedger"

local Planner = {}

Planner.SNAP_RADIUS = 160
Planner.MAX_SECTORS_PER_ROUTE = 9
Planner.MAX_EXPANSIONS = 96
Planner.MAX_WAYPOINTS = 12
Planner.MIN_CORRIDOR_DISTANCE = 24
Planner.MAX_ROUTE_CACHE = 64
Planner.MAX_COLD_PLANS_PER_TICK = 4
Planner.DEFAULT_PIT_STOP_WAIT_HOURS = 0.45
Planner._routeCache = Planner._routeCache or {}
Planner._routeCacheOrder = Planner._routeCacheOrder or {}
Planner._cacheHits = Planner._cacheHits or 0
Planner._coldPlanWindowMs = Planner._coldPlanWindowMs or 0
Planner._coldPlansInWindow = Planner._coldPlansInWindow or 0

function Planner.ClearCache()
    Planner._routeCache = {}
    Planner._routeCacheOrder = {}
    Planner._cacheHits = 0
    Planner._coldPlanWindowMs = 0
    Planner._coldPlansInWindow = 0
end

local function consumeColdPlanBudget(options)
    if options and options.bypassBudget == true then return true end
    local nowMs = nil
    if type(getTimestampMs) == "function" then
        nowMs = tonumber(getTimestampMs())
    end
    -- In headless unit tests without getTimestampMs, keep budget unrestricted.
    if not nowMs then return true end
    if (nowMs - (tonumber(Planner._coldPlanWindowMs) or 0)) >= 50 then
        Planner._coldPlanWindowMs = nowMs
        Planner._coldPlansInWindow = 0
    end
    if Planner._coldPlansInWindow >= Planner.MAX_COLD_PLANS_PER_TICK then
        return false
    end
    Planner._coldPlansInWindow = Planner._coldPlansInWindow + 1
    return true
end

local function finite(value, fallback)
    value = tonumber(value)
    if value == nil or value ~= value
        or value == math.huge or value == -math.huge
    then
        return tonumber(fallback) or 0
    end
    return value
end

local function dist(ax, ay, bx, by)
    local dx = bx - ax
    local dy = by - ay
    return math.sqrt(dx * dx + dy * dy)
end

local function distSq(ax, ay, bx, by)
    local dx = bx - ax
    local dy = by - ay
    return dx * dx + dy * dy
end

local function normalizeArchetype(options)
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
            if dep >= ScavengeLedger.EXHAUSTED_THRESHOLD then
                mult = 1.85
            else
                mult = 0.82 + (dep * 0.40)
            end
        elseif edgeKind == "settlement" then
            mult = 0.95
        end
    elseif archetype == "REFUGEE" then
        if edgeKind == "wilderness" then mult = 0.85
        elseif edgeKind == "settlement" then mult = 0.85
        elseif edgeKind == "road" then mult = 1.08 end
    end
    return mult
end

-- Flat-array binary min-heap for O(log N) A* open-set pops (zero wrapper tables).
local function heapPush(ids, fs, id, f)
    local idx = #ids + 1
    ids[idx] = id
    fs[idx] = f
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
    ids[1] = ids[n]
    fs[1] = fs[n]
    ids[n] = nil
    fs[n] = nil
    n = n - 1
    local idx = 1
    while true do
        local left = idx * 2
        if left > n then break end
        local right = left + 1
        local smallest = left
        if right <= n and (fs[right] < fs[left]
            or (fs[right] == fs[left] and ids[right] < ids[left]))
        then
            smallest = right
        end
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

local function collectCombinedGraph(origin, destination, options)
    local sx1, sy1 = CorridorGraph.SectorCoords(origin.x, origin.y)
    local sx2, sy2 = CorridorGraph.SectorCoords(destination.x, destination.y)
    local minSX = math.min(sx1, sx2)
    local maxSX = math.max(sx1, sx2)
    local minSY = math.min(sy1, sy2)
    local maxSY = math.max(sy1, sy2)

    local sectors = {}
    local sectorCount = 0
    for sx = minSX, maxSX do
        for sy = minSY, maxSY do
            if sectorCount >= Planner.MAX_SECTORS_PER_ROUTE then break end
            sectors[#sectors + 1] = CorridorGraph.EnsureSector(sx, sy, options)
            sectorCount = sectorCount + 1
        end
        if sectorCount >= Planner.MAX_SECTORS_PER_ROUTE then break end
    end

    local nodes = {}
    local nodesByID = {}
    local adj = {}
    local waterZones = {}
    for i = 1, #sectors do
        local sec = sectors[i]
        if type(sec.waterZones) == "table" then
            for w = 1, #sec.waterZones do
                waterZones[#waterZones + 1] = sec.waterZones[w]
            end
        end
        for j = 1, #sec.nodes do
            local n = sec.nodes[j]
            if not nodesByID[n.id] then
                nodesByID[n.id] = n
                nodes[#nodes + 1] = n
                adj[n.id] = {}
            end
        end
    end
    for i = 1, #sectors do
        local sec = sectors[i]
        for id, list in pairs(sec.adj) do
            local target = adj[id]
            if target then
                for k = 1, #list do
                    target[#target + 1] = list[k]
                end
            end
        end
    end

    -- Bridge nodes across adjacent sector boundaries so routes cross sectors cleanly.
    if #sectors > 1 and #nodes > 1 then
        local bridgeMaxSq = CorridorGraph.MAX_EDGE_DISTANCE * CorridorGraph.MAX_EDGE_DISTANCE
        for i = 1, #nodes do
            local a = nodes[i]
            for j = i + 1, #nodes do
                local b = nodes[j]
                if a.sectorKey ~= b.sectorKey then
                    local d2 = distSq(a.x, a.y, b.x, b.y)
                    if d2 <= bridgeMaxSq then
                        local eKind = (a.kind == "nav" and b.kind == "nav") and "road"
                            or ((a.kind == "settlement" or b.kind == "settlement") and "settlement"
                            or ((a.kind == "poi" or b.kind == "poi") and "feeder" or "wilderness"))
                        if eKind == "road"
                            or not CorridorGraph.SegmentCrossesWater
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

local function findNearestNode(nodes, x, y, maxRadius)
    local best = nil
    local bestDistSq = maxRadius * maxRadius
    for i = 1, #nodes do
        local n = nodes[i]
        local d2 = distSq(x, y, n.x, n.y)
        if d2 < bestDistSq or (d2 == bestDistSq and best and n.id < best.id) then
            bestDistSq = d2
            best = n
        end
    end
    return best
end

local function runAStar(startNode, goalNode, nodesByID, adj, archetype, nowHours, nowMs)
    if startNode.id == goalNode.id then
        return { startNode }
    end
    local heapIds = {}
    local heapF = {}
    local closed = {}
    local cameFrom = {}
    local gScore = { [startNode.id] = 0 }
    local startH = dist(startNode.x, startNode.y, goalNode.x, goalNode.y)
    heapPush(heapIds, heapF, startNode.id, startH)
    local expansions = 0

    while #heapIds > 0 and expansions < Planner.MAX_EXPANSIONS do
        local bestID = heapPop(heapIds, heapF)
        if not bestID then break end
        if not closed[bestID] then
            if bestID == goalNode.id then
                local rev = {}
                local cur = bestID
                while cur do
                    rev[#rev + 1] = nodesByID[cur]
                    cur = cameFrom[cur]
                end
                local path = {}
                for i = #rev, 1, -1 do
                    path[#path + 1] = rev[i]
                end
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
                    local midX = (fromNode.x + toNode.x) * 0.5
                    local midY = (fromNode.y + toNode.y) * 0.5
                    local hazMult, blocked = 1.0, false
                    if fromNode and Hazards and type(Hazards.EvaluateCorridorCost) == "function" then
                        hazMult, blocked = Hazards.EvaluateCorridorCost(midX, midY)
                    end
                    if not blocked and CorridorGraph.EvaluateDynamicCost then
                        local dynMult, dynBlocked = CorridorGraph.EvaluateDynamicCost(
                            midX, midY, nowMs
                        )
                        if dynBlocked then
                            blocked = true
                        else
                            hazMult = hazMult * dynMult
                        end
                    end
                    if not blocked then
                        if CorridorGraph.EvaluateZombieHazardMultiplier then
                            hazMult = hazMult * CorridorGraph.EvaluateZombieHazardMultiplier(midX, midY)
                        end
                        if archetype == "REFUGEE" and hazMult > 1.0 then
                            hazMult = 1.0 + (hazMult - 1.0) * 1.35
                        end
                        local archMult = edgeArchetypeMultiplier(
                            archetype, edge.edgeKind, toNode, nowHours
                        )
                        local tentativeG = curG + (edge.weight * hazMult * archMult)
                        if tentativeG < (gScore[nid] or math.huge) then
                            cameFrom[nid] = bestID
                            gScore[nid] = tentativeG
                            local fVal = tentativeG + dist(toNode.x, toNode.y, goalNode.x, goalNode.y)
                            heapPush(heapIds, heapF, nid, fVal)
                        end
                    end
                end
            end
        end
    end
    return nil
end

local function decimateWaypoints(path, maxCount)
    if #path <= maxCount then return path end
    local out = { path[1] }
    local step = (#path - 1) / (maxCount - 1)
    for i = 1, maxCount - 2 do
        local idx = math.floor(1 + i * step + 0.5)
        idx = math.max(2, math.min(#path - 1, idx))
        if path[idx] ~= out[#out] then
            out[#out + 1] = path[idx]
        end
    end
    out[#out + 1] = path[#path]
    return out
end

local function nodeTag(n, isPitStop)
    if isPitStop then
        return n.kind == "wilderness" and "pit_stop_wilderness" or "pit_stop_poi"
    end
    if n.kind == "settlement" then return "settlement_node" end
    if n.kind == "poi" then return "poi_node" end
    if n.kind == "wilderness" then return "wilderness_node" end
    return "street_node"
end

-- Selects the best un-exhausted building-cluster POI or wilderness clearing near (x, y)
-- so scavengers/looters/travelers naturally branch out house-to-house instead of looping.
function Planner.SelectNextScavengePOI(x, y, options)
    options = type(options) == "table" and options or {}
    local nx = finite(x, 0)
    local ny = finite(y, 0)
    local nowHours = options.worldAgeHours
    local sx, sy = CorridorGraph.SectorCoords(nx, ny)
    local sectorRadius = math.max(0, math.min(2, math.floor(tonumber(options.sectorRadius) or 1)))
    local minDist = math.max(0, finite(options.minDistance, 20))
    local maxDist = math.max(minDist + 40, finite(options.maxDistance, 450))
    local minDistSq = minDist * minDist
    local maxDistSq = maxDist * maxDist
    local excludeKey = tonumber(options.excludePoiKey)

    local best = nil
    local bestScore = math.huge
    for dx = -sectorRadius, sectorRadius do
        for dy = -sectorRadius, sectorRadius do
            local sec = CorridorGraph.EnsureSector(sx + dx, sy + dy, options)
            if sec and sec.nodes then
                for i = 1, #sec.nodes do
                    local n = sec.nodes[i]
                    if (n.kind == "poi" or n.kind == "wilderness")
                        and (excludeKey == nil or n.poiKey ~= excludeKey)
                    then
                        local d2 = distSq(nx, ny, n.x, n.y)
                        if d2 >= minDistSq and d2 <= maxDistSq then
                            local dep = (n.poiKey and ScavengeLedger)
                                and ScavengeLedger.GetDepletionByKey(n.poiKey, nowHours) or 0
                            if dep < ScavengeLedger.EXHAUSTED_THRESHOLD then
                                -- Prefer closer, fresher building POIs over distant or partially looted ones.
                                local d = math.sqrt(d2)
                                local kindPenalty = n.kind == "wilderness" and 45 or 0
                                local score = d + (dep * 220) + kindPenalty
                                if score < bestScore or (score == bestScore and best and n.id < best.id) then
                                    bestScore = score
                                    best = n
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return best
end

function Planner.PlanRoute(origin, destination, options)
    options = type(options) == "table" and options or {}
    local startPt = {
        x = finite(origin and origin.x, 0),
        y = finite(origin and origin.y, 0),
        z = finite(origin and origin.z, 0),
    }
    local endPt = {
        x = finite(destination and destination.x, startPt.x),
        y = finite(destination and destination.y, startPt.y),
        z = finite(destination and destination.z, startPt.z),
    }
    if dist(startPt.x, startPt.y, endPt.x, endPt.y) < Planner.MIN_CORRIDOR_DISTANCE then
        return Route.Normalize(nil, startPt, endPt), "direct_short"
    end

    local nodes, nodesByID, adj = collectCombinedGraph(startPt, endPt, options)
    if #nodes == 0 then
        return Route.Normalize(nil, startPt, endPt), "direct_no_corridors"
    end

    local snapRadius = tonumber(options.snapRadius) or Planner.SNAP_RADIUS
    local startNode = findNearestNode(nodes, startPt.x, startPt.y, snapRadius)
    local goalNode = findNearestNode(nodes, endPt.x, endPt.y, snapRadius)
    if not startNode or not goalNode then
        return Route.Normalize(nil, startPt, endPt), "direct_outside_snap"
    end

    local archetype = normalizeArchetype(options)
    local nowHours = options.worldAgeHours
    local nowMs = finite(options.nowMs, (type(getTimestampMs) == "function" and getTimestampMs()) or 0)
    if CorridorGraph.EvaluateDynamicCost then
        -- Lazily expire TTL stamps before reading revisions so expired stamps
        -- immediately bump hazardRevision and invalidate stale cached paths.
        CorridorGraph.EvaluateDynamicCost(startPt.x, startPt.y, nowMs)
    end
    local topoRev = CorridorGraph.GetTopologyRevision and CorridorGraph.GetTopologyRevision() or 1
    local graphHazRev = CorridorGraph.GetHazardRevision and CorridorGraph.GetHazardRevision() or 1
    local hazRev = Hazards and Hazards.GetRevision and Hazards.GetRevision() or 1
    local scavRev = ScavengeLedger and ScavengeLedger.GetRevision and ScavengeLedger.GetRevision() or 1
    local worldSeed = CorridorGraph.GetWorldSeed and CorridorGraph.GetWorldSeed() or 0
    local suffix = "|" .. archetype
        .. "@" .. tostring(topoRev) .. ":" .. tostring(hazRev)
        .. ":" .. tostring(graphHazRev) .. ":" .. tostring(scavRev)
        .. "#" .. tostring(worldSeed)
    local cacheKey = tostring(startNode.id) .. "->" .. tostring(goalNode.id) .. suffix

    local cachedPath = Planner._routeCache[cacheKey]
    local nodePath
    if cachedPath ~= nil then
        Planner._cacheHits = (Planner._cacheHits or 0) + 1
        nodePath = cachedPath ~= false and cachedPath or nil
    else
        if not consumeColdPlanBudget(options) then
            return Route.Normalize(nil, startPt, endPt), "direct_budget_deferred"
        end
        nodePath = runAStar(startNode, goalNode, nodesByID, adj, archetype, nowHours, nowMs)
        Planner._routeCache[cacheKey] = nodePath or false
        Planner._routeCacheOrder[#Planner._routeCacheOrder + 1] = cacheKey
        while #Planner._routeCacheOrder > Planner.MAX_ROUTE_CACHE do
            local oldest = table.remove(Planner._routeCacheOrder, 1)
            if oldest then Planner._routeCache[oldest] = nil end
        end
    end
    if not nodePath or #nodePath == 0 then
        return Route.Normalize(nil, startPt, endPt), "direct_unconnected"
    end

    local maxWaypoints = math.max(
        2,
        math.min(Route.MAX_POINTS - 2, tonumber(options.maxWaypoints) or Planner.MAX_WAYPOINTS)
    )
    nodePath = decimateWaypoints(nodePath, maxWaypoints)

    local maxPitStops = tonumber(options.maxPitStops)
        or (options.includePitStops == true and 2 or 0)
    local pitStopWait = finite(options.pitStopWaitHours, Planner.DEFAULT_PIT_STOP_WAIT_HOURS)
    local assignedPitStops = 0

    -- Prune leading corridor nodes that backtrack away from endPt and trailing
    -- corridor nodes that overshoot past endPt (caused by coarse SNAP_RADIUS).
    local firstIdx = 1
    local lastIdx = #nodePath
    while firstIdx <= lastIdx do
        local n = nodePath[firstIdx]
        local nextPt = (firstIdx < lastIdx) and nodePath[firstIdx + 1] or endPt
        local directFromStart = dist(startPt.x, startPt.y, nextPt.x, nextPt.y)
        local viaNode = dist(startPt.x, startPt.y, n.x, n.y) + dist(n.x, n.y, nextPt.x, nextPt.y)
        local dot = ((n.x - startPt.x) * (endPt.x - startPt.x))
            + ((n.y - startPt.y) * (endPt.y - startPt.y))
        if dot < 0 and viaNode > directFromStart * 1.15 then
            firstIdx = firstIdx + 1
        else
            break
        end
    end
    while lastIdx >= firstIdx do
        local n = nodePath[lastIdx]
        local prevPt = (lastIdx > firstIdx) and nodePath[lastIdx - 1] or startPt
        local directToEnd = dist(prevPt.x, prevPt.y, endPt.x, endPt.y)
        local viaNode = dist(prevPt.x, prevPt.y, n.x, n.y) + dist(n.x, n.y, endPt.x, endPt.y)
        local dot = ((n.x - endPt.x) * (startPt.x - endPt.x))
            + ((n.y - endPt.y) * (startPt.y - endPt.y))
        if dot < 0 and viaNode > directToEnd * 1.15 then
            lastIdx = lastIdx - 1
        else
            break
        end
    end

    local points = { startPt }
    for i = firstIdx, lastIdx do
        local n = nodePath[i]
        local isPitStop = false
        if assignedPitStops < maxPitStops
            and (n.kind == "poi" or n.kind == "wilderness")
            and not (n.poiKey and ScavengeLedger.IsExhaustedByKey(n.poiKey, nowHours))
        then
            isPitStop = true
            assignedPitStops = assignedPitStops + 1
        end
        points[#points + 1] = {
            x = n.x,
            y = n.y,
            z = n.z or 0,
            tag = nodeTag(n, isPitStop),
            waitHours = isPitStop and pitStopWait or 0,
        }
    end
    points[#points + 1] = endPt

    -- Detour-ratio guard for short/medium trips (< 200 tiles): if snapping to
    -- the coarse corridor graph loops far off-axis (> 1.45x direct distance),
    -- return a clean direct polyline instead of detouring across unrelated blocks.
    local directDist = dist(startPt.x, startPt.y, endPt.x, endPt.y)
    if directDist > 0 and directDist < 200 and #points > 2 then
        local polyDist = 0
        for i = 2, #points do
            polyDist = polyDist + dist(
                points[i - 1].x, points[i - 1].y,
                points[i].x, points[i].y
            )
        end
        if polyDist > directDist * 1.45 then
            return Route.Normalize(nil, startPt, endPt), "direct_detour_pruned"
        end
    end

    return Route.Normalize(points, startPt, endPt), "corridor_planned"
end

local function tryMergeOntoPoints(startPt, endPt, pts, mergeRadiusSq, destTolSq, isNodeList)
    if type(pts) ~= "table" or #pts < 2 then return nil end
    local last = pts[#pts]
    if distSq(last.x, last.y, endPt.x, endPt.y) > destTolSq then
        return nil
    end
    local originToDestSq = distSq(startPt.x, startPt.y, endPt.x, endPt.y)
    local bestIdx = nil
    local bestMergeDistSq = mergeRadiusSq
    local firstCandidate = isNodeList and 1 or 2
    local lastCandidate = isNodeList and #pts or (#pts - 1)
    for i = firstCandidate, lastCandidate do
        local pt = pts[i]
        local dSq = distSq(startPt.x, startPt.y, pt.x, pt.y)
        if dSq <= bestMergeDistSq then
            local remSq = distSq(pt.x, pt.y, endPt.x, endPt.y)
            if remSq < originToDestSq then
                bestMergeDistSq = dSq
                bestIdx = i
            end
        end
    end
    if not bestIdx then return nil end
    local merged = { startPt }
    for i = bestIdx, #pts do
        local pt = pts[i]
        merged[#merged + 1] = {
            x = pt.x,
            y = pt.y,
            z = pt.z or 0,
            tag = isNodeList and nodeTag(pt, false) or pt.tag,
            waitHours = pt.waitHours or 0,
        }
    end
    merged[#merged + 1] = endPt
    return Route.Normalize(merged, startPt, endPt)
end

-- Merging A*: allows stragglers or late-joining members to merge onto a cached
-- corridor waypoint ahead of them without running cold A* expansions.
function Planner.PlanOrMergeRoute(origin, destination, options)
    options = type(options) == "table" and options or {}
    local startPt = {
        x = finite(origin and origin.x, 0),
        y = finite(origin and origin.y, 0),
        z = finite(origin and origin.z, 0),
    }
    local endPt = {
        x = finite(destination and destination.x, startPt.x),
        y = finite(destination and destination.y, startPt.y),
        z = finite(destination and destination.z, startPt.z),
    }
    local directDist = dist(startPt.x, startPt.y, endPt.x, endPt.y)
    if directDist < Planner.MIN_CORRIDOR_DISTANCE then
        return Route.Normalize(nil, startPt, endPt), "direct_short"
    end
    local mergeRadius = tonumber(options.mergeRadius) or 190
    local destTol = tonumber(options.destTolerance) or 48
    local mergeRadiusSq = mergeRadius * mergeRadius
    local destTolSq = destTol * destTol

    local existing = options.existingRoute
    if type(existing) == "table" then
        local pts = type(existing.points) == "table" and existing.points or existing
        local merged = tryMergeOntoPoints(startPt, endPt, pts, mergeRadiusSq, destTolSq, false)
        if merged then
            Planner._cacheHits = (Planner._cacheHits or 0) + 1
            return merged, "corridor_merged"
        end
    end

    if options.allowCacheMerge ~= false then
        local archetype = normalizeArchetype(options)
        local topoRev = CorridorGraph.GetTopologyRevision and CorridorGraph.GetTopologyRevision() or 1
        local graphHazRev = CorridorGraph.GetHazardRevision and CorridorGraph.GetHazardRevision() or 1
        local hazRev = Hazards and Hazards.GetRevision and Hazards.GetRevision() or 1
        local scavRev = ScavengeLedger and ScavengeLedger.GetRevision and ScavengeLedger.GetRevision() or 1
        local worldSeed = CorridorGraph.GetWorldSeed and CorridorGraph.GetWorldSeed() or 0
        local expectedSuffix = "|" .. archetype
            .. "@" .. tostring(topoRev) .. ":" .. tostring(hazRev)
            .. ":" .. tostring(graphHazRev) .. ":" .. tostring(scavRev)
            .. "#" .. tostring(worldSeed)
        for i = #Planner._routeCacheOrder, 1, -1 do
            local key = Planner._routeCacheOrder[i]
            if string.sub(key, -#expectedSuffix) == expectedSuffix then
                local nodePath = Planner._routeCache[key]
                if type(nodePath) == "table" and #nodePath >= 2 then
                    local merged = tryMergeOntoPoints(
                        startPt, endPt, nodePath, mergeRadiusSq, destTolSq, true
                    )
                    if merged then
                        Planner._cacheHits = (Planner._cacheHits or 0) + 1
                        return merged, "corridor_merged"
                    end
                end
            end
        end
    end

    return Planner.PlanRoute(startPt, endPt, options)
end

-- Actor-agnostic corridor steering helper with seamless off-trail divergence.
-- Any actor (colonist follower, scout, courier, solo trader, or future mod actor)
-- can call this to walk along the 3-tier corridor mesh while automatically
-- switching to direct movement when close, off-trail, or when a corridor node
-- would backtrack away from the destination.
function Planner.StepTowardCorridor(cache, fromPt, destPt, options)
    options = type(options) == "table" and options or {}
    local fx = finite(fromPt and fromPt.x, 0)
    local fy = finite(fromPt and fromPt.y, 0)
    local fz = finite(fromPt and fromPt.z, 0)
    local tx = finite(destPt and destPt.x, fx)
    local ty = finite(destPt and destPt.y, fy)
    local tz = finite(destPt and destPt.z, fz)

    local minCorridorDist = math.max(16, finite(options.minCorridorDistance, 40))
    local directDist = dist(fx, fy, tx, ty)
    if directDist < minCorridorDist then
        return tx, ty, tz, nil, "direct_close"
    end

    local replanDist = math.max(20, finite(options.replanDistance, 60))
    local waypointRadius = math.max(6, finite(options.waypointRadius, 14))
    local needsPlan = type(cache) ~= "table"
        or type(cache.points) ~= "table"
        or #cache.points < 2
        or dist(cache.destX or 0, cache.destY or 0, tx, ty) > replanDist

    if needsPlan then
        local planned, reason = Planner.PlanRoute(
            { x = fx, y = fy, z = fz },
            { x = tx, y = ty, z = tz },
            {
                archetype = options.archetype or "DEFAULT",
                includePitStops = options.includePitStops == true,
                maxPitStops = options.maxPitStops,
                worldAgeHours = options.worldAgeHours,
            }
        )
        if type(planned) == "table" and reason == "corridor_planned"
            and type(planned.points) == "table" and #planned.points >= 2
        then
            cache = {
                points = planned.points,
                index = 2,
                destX = tx,
                destY = ty,
            }
        else
            return tx, ty, tz, nil, "direct_fallback"
        end
    end

    local pts = cache.points
    local idx = math.max(2, math.min(#pts, math.floor(tonumber(cache.index) or 2)))
    while idx < #pts and dist(fx, fy, pts[idx].x, pts[idx].y) <= waypointRadius do
        idx = idx + 1
    end
    cache.index = idx

    if idx >= #pts then
        return tx, ty, tz, cache, "direct_final_leg"
    end

    local wp = pts[idx]
    -- Off-trail divergence: if the actor is already closer directly to the
    -- destination than the next corridor waypoint is (or the waypoint pulls
    -- them backward), diverge directly to the destination instead of backtracking.
    local wpToDest = dist(wp.x, wp.y, tx, ty)
    if directDist <= wpToDest then
        return tx, ty, tz, nil, "direct_off_trail"
    end

    return wp.x, wp.y, wp.z or tz, cache, "corridor_waypoint"
end

return Planner
