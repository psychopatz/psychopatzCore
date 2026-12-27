-- Deterministic 3-tier corridor route planner facade over CorridorGraph.
local Route = require "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldGroupRoute"
local CorridorGraph = require "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldCorridorGraph"
local Hazards = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldHazards"
local ScavengeLedger = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldScavengeLedger"

local Planner = {}

Planner.SNAP_RADIUS = 180
Planner.MAX_SECTORS_PER_ROUTE = 24
Planner.MAX_EXPANSIONS = 220
Planner.MAX_WAYPOINTS = 14
Planner.MIN_CORRIDOR_DISTANCE = 24
Planner.MAX_ROUTE_CACHE = 64
Planner.MAX_COLD_PLANS_PER_TICK = 4
Planner.DEFAULT_PIT_STOP_WAIT_HOURS = 0.45
Planner._routeCache = Planner._routeCache or {}
Planner._routeCacheOrder = Planner._routeCacheOrder or {}
Planner._cacheHits = Planner._cacheHits or 0
Planner._coldPlanWindowMs = Planner._coldPlanWindowMs or 0
Planner._coldPlansInWindow = Planner._coldPlansInWindow or 0

Planner.Internal = Planner.Internal or {}
local I = Planner.Internal
I.Route = Route
I.CorridorGraph = CorridorGraph
I.Hazards = Hazards
I.ScavengeLedger = ScavengeLedger

function I.finite(value, fallback)
    value = tonumber(value)
    if value == nil or value ~= value or value == math.huge or value == -math.huge then
        return tonumber(fallback) or 0
    end
    return value
end

function I.dist(ax, ay, bx, by)
    local dx, dy = bx - ax, by - ay
    return math.sqrt(dx * dx + dy * dy)
end

function I.distSq(ax, ay, bx, by)
    local dx, dy = bx - ax, by - ay
    return dx * dx + dy * dy
end

function Planner.ClearCache()
    Planner._routeCache, Planner._routeCacheOrder = {}, {}
    Planner._cacheHits, Planner._coldPlanWindowMs, Planner._coldPlansInWindow = 0, 0, 0
end

local function consumeColdPlanBudget(options)
    if options and options.bypassBudget == true then return true end
    local nowMs = type(getTimestampMs) == "function" and tonumber(getTimestampMs()) or nil
    if not nowMs then return true end
    if (nowMs - (tonumber(Planner._coldPlanWindowMs) or 0)) >= 50 then
        Planner._coldPlanWindowMs, Planner._coldPlansInWindow = nowMs, 0
    end
    if Planner._coldPlansInWindow >= Planner.MAX_COLD_PLANS_PER_TICK then return false end
    Planner._coldPlansInWindow = Planner._coldPlansInWindow + 1
    return true
end

local function revisionSuffix(archetype)
    local topoRev = CorridorGraph.GetTopologyRevision and CorridorGraph.GetTopologyRevision() or 1
    local graphHazRev = CorridorGraph.GetHazardRevision and CorridorGraph.GetHazardRevision() or 1
    local hazRev = Hazards and Hazards.GetRevision and Hazards.GetRevision() or 1
    local scavRev = ScavengeLedger and ScavengeLedger.GetRevision and ScavengeLedger.GetRevision() or 1
    local worldSeed = CorridorGraph.GetWorldSeed and CorridorGraph.GetWorldSeed() or 0
    return "|" .. archetype .. "@" .. tostring(topoRev) .. ":" .. tostring(hazRev)
        .. ":" .. tostring(graphHazRev) .. ":" .. tostring(scavRev) .. "#" .. tostring(worldSeed)
end

do local _m = require "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldRoutePlanner_Search"; _m.attach(Planner) end

function Planner.SelectNextScavengePOI(x, y, options)
    options = type(options) == "table" and options or {}
    local nx, ny, nowHours = I.finite(x, 0), I.finite(y, 0), options.worldAgeHours
    local sx, sy = CorridorGraph.SectorCoords(nx, ny)
    local sectorRadius = math.max(0, math.min(2, math.floor(tonumber(options.sectorRadius) or 1)))
    local minDist = math.max(0, I.finite(options.minDistance, 20))
    local maxDist = math.max(minDist + 40, I.finite(options.maxDistance, 450))
    local minDistSq, maxDistSq = minDist * minDist, maxDist * maxDist
    local excludeKey = tonumber(options.excludePoiKey)

    local best, bestScore = nil, math.huge
    for dx = -sectorRadius, sectorRadius do
        for dy = -sectorRadius, sectorRadius do
            local sec = CorridorGraph.EnsureSector(sx + dx, sy + dy, options)
            if sec and sec.nodes then
                for i = 1, #sec.nodes do
                    local n = sec.nodes[i]
                    if (n.kind == "poi" or n.kind == "wilderness")
                        and (excludeKey == nil or n.poiKey ~= excludeKey)
                    then
                        local d2 = I.distSq(nx, ny, n.x, n.y)
                        if d2 >= minDistSq and d2 <= maxDistSq then
                            local dep = (n.poiKey and ScavengeLedger)
                                and ScavengeLedger.GetDepletionByKey(n.poiKey, nowHours) or 0
                            if dep < ScavengeLedger.EXHAUSTED_THRESHOLD then
                                local score = math.sqrt(d2) + (dep * 220) + (n.kind == "wilderness" and 45 or 0)
                                if score < bestScore or (score == bestScore and best and n.id < best.id) then
                                    bestScore, best = score, n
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
    local startPt = { x = I.finite(origin and origin.x, 0), y = I.finite(origin and origin.y, 0), z = I.finite(origin and origin.z, 0) }
    local endPt = { x = I.finite(destination and destination.x, startPt.x), y = I.finite(destination and destination.y, startPt.y), z = I.finite(destination and destination.z, startPt.z) }
    if I.dist(startPt.x, startPt.y, endPt.x, endPt.y) < Planner.MIN_CORRIDOR_DISTANCE then
        return Route.Normalize(nil, startPt, endPt), "direct_short"
    end

    local nodes, nodesByID, adj = I.collectCombinedGraph(startPt, endPt, options)
    if #nodes == 0 then return Route.Normalize(nil, startPt, endPt), "direct_no_corridors" end

    local snapRadius = tonumber(options.snapRadius) or Planner.SNAP_RADIUS
    local startNode = I.findNearestNode(nodes, startPt.x, startPt.y, snapRadius)
    local goalNode = I.findNearestNode(nodes, endPt.x, endPt.y, snapRadius)
    if not startNode or not goalNode then return Route.Normalize(nil, startPt, endPt), "direct_outside_snap" end

    local archetype, nowHours = I.normalizeArchetype(options), options.worldAgeHours
    local nowMs = I.finite(options.nowMs, (type(getTimestampMs) == "function" and getTimestampMs()) or 0)
    if CorridorGraph.EvaluateDynamicCost then CorridorGraph.EvaluateDynamicCost(startPt.x, startPt.y, nowMs) end
    local cacheKey = tostring(startNode.id) .. "->" .. tostring(goalNode.id) .. revisionSuffix(archetype)

    local cachedPath, nodePath = Planner._routeCache[cacheKey], nil
    if cachedPath ~= nil then
        Planner._cacheHits = (Planner._cacheHits or 0) + 1
        nodePath = cachedPath ~= false and cachedPath or nil
    else
        if not consumeColdPlanBudget(options) then
            return Route.Normalize(nil, startPt, endPt), "direct_budget_deferred"
        end
        nodePath = I.runAStar(startNode, goalNode, nodesByID, adj, archetype, nowHours, nowMs)
        Planner._routeCache[cacheKey] = nodePath or false
        Planner._routeCacheOrder[#Planner._routeCacheOrder + 1] = cacheKey
        while #Planner._routeCacheOrder > Planner.MAX_ROUTE_CACHE do
            local oldest = table.remove(Planner._routeCacheOrder, 1)
            if oldest then Planner._routeCache[oldest] = nil end
        end
    end
    if not nodePath or #nodePath == 0 then return Route.Normalize(nil, startPt, endPt), "direct_unconnected" end

    nodePath = I.decimateWaypoints(nodePath, math.max(2, math.min(Route.MAX_POINTS - 2,
        tonumber(options.maxWaypoints) or Planner.MAX_WAYPOINTS)))
    local maxPitStops = tonumber(options.maxPitStops) or (options.includePitStops == true and 2 or 0)
    local pitStopWait = I.finite(options.pitStopWaitHours, Planner.DEFAULT_PIT_STOP_WAIT_HOURS)
    local assignedPitStops, firstIdx, lastIdx = 0, 1, #nodePath

    while firstIdx <= lastIdx do
        local n = nodePath[firstIdx]
        local nextPt = (firstIdx < lastIdx) and nodePath[firstIdx + 1] or endPt
        local viaNode = I.dist(startPt.x, startPt.y, n.x, n.y) + I.dist(n.x, n.y, nextPt.x, nextPt.y)
        local dot = ((n.x - startPt.x) * (endPt.x - startPt.x)) + ((n.y - startPt.y) * (endPt.y - startPt.y))
        if dot < 0 and viaNode > I.dist(startPt.x, startPt.y, nextPt.x, nextPt.y) * 1.15 then
            firstIdx = firstIdx + 1
        else break end
    end
    while lastIdx >= firstIdx do
        local n = nodePath[lastIdx]
        local prevPt = (lastIdx > firstIdx) and nodePath[lastIdx - 1] or startPt
        local viaNode = I.dist(prevPt.x, prevPt.y, n.x, n.y) + I.dist(n.x, n.y, endPt.x, endPt.y)
        local dot = ((n.x - endPt.x) * (startPt.x - endPt.x)) + ((n.y - endPt.y) * (startPt.y - endPt.y))
        if dot < 0 and viaNode > I.dist(prevPt.x, prevPt.y, endPt.x, endPt.y) * 1.15 then
            lastIdx = lastIdx - 1
        else break end
    end

    local points = { startPt }
    for i = firstIdx, lastIdx do
        local n = nodePath[i]
        local isPitStop = false
        if assignedPitStops < maxPitStops and (n.kind == "poi" or n.kind == "wilderness")
            and not (n.poiKey and ScavengeLedger.IsExhaustedByKey(n.poiKey, nowHours))
        then isPitStop, assignedPitStops = true, assignedPitStops + 1 end
        points[#points + 1] = {
            x = n.x, y = n.y, z = n.z or 0,
            tag = I.nodeTag(n, isPitStop), waitHours = isPitStop and pitStopWait or 0,
        }
    end
    points[#points + 1] = endPt

    local directDist = I.dist(startPt.x, startPt.y, endPt.x, endPt.y)
    if directDist > 0 and directDist < 200 and #points > 2 then
        local polyDist = 0
        for i = 2, #points do
            polyDist = polyDist + I.dist(points[i - 1].x, points[i - 1].y, points[i].x, points[i].y)
        end
        if polyDist > directDist * 1.45 then return Route.Normalize(nil, startPt, endPt), "direct_detour_pruned" end
    end
    return Route.Normalize(points, startPt, endPt), "corridor_planned"
end

function Planner.PlanOrMergeRoute(origin, destination, options)
    options = type(options) == "table" and options or {}
    local startPt = { x = I.finite(origin and origin.x, 0), y = I.finite(origin and origin.y, 0), z = I.finite(origin and origin.z, 0) }
    local endPt = { x = I.finite(destination and destination.x, startPt.x), y = I.finite(destination and destination.y, startPt.y), z = I.finite(destination and destination.z, startPt.z) }
    if I.dist(startPt.x, startPt.y, endPt.x, endPt.y) < Planner.MIN_CORRIDOR_DISTANCE then
        return Route.Normalize(nil, startPt, endPt), "direct_short"
    end
    local mergeRadius = tonumber(options.mergeRadius) or 190
    local destTol = tonumber(options.destTolerance) or 48
    local mergeRadiusSq, destTolSq = mergeRadius * mergeRadius, destTol * destTol

    if type(options.existingRoute) == "table" then
        local pts = type(options.existingRoute.points) == "table" and options.existingRoute.points or options.existingRoute
        local merged = I.tryMergeOntoPoints(startPt, endPt, pts, mergeRadiusSq, destTolSq, false)
        if merged then Planner._cacheHits = (Planner._cacheHits or 0) + 1; return merged, "corridor_merged" end
    end
    if options.allowCacheMerge ~= false then
        local expectedSuffix = revisionSuffix(I.normalizeArchetype(options))
        for i = #Planner._routeCacheOrder, 1, -1 do
            local key = Planner._routeCacheOrder[i]
            if string.sub(key, -#expectedSuffix) == expectedSuffix then
                local nodePath = Planner._routeCache[key]
                if type(nodePath) == "table" and #nodePath >= 2 then
                    local merged = I.tryMergeOntoPoints(startPt, endPt, nodePath, mergeRadiusSq, destTolSq, true)
                    if merged then Planner._cacheHits = (Planner._cacheHits or 0) + 1; return merged, "corridor_merged" end
                end
            end
        end
    end
    return Planner.PlanRoute(startPt, endPt, options)
end

function Planner.StepTowardCorridor(cache, fromPt, destPt, options)
    options = type(options) == "table" and options or {}
    local fx, fy, fz = I.finite(fromPt and fromPt.x, 0), I.finite(fromPt and fromPt.y, 0), I.finite(fromPt and fromPt.z, 0)
    local tx, ty, tz = I.finite(destPt and destPt.x, fx), I.finite(destPt and destPt.y, fy), I.finite(destPt and destPt.z, fz)
    local directDist = I.dist(fx, fy, tx, ty)
    if directDist < math.max(16, I.finite(options.minCorridorDistance, 40)) then
        return tx, ty, tz, nil, "direct_close"
    end

    local replanDist = math.max(20, I.finite(options.replanDistance, 60))
    local waypointRadius = math.max(6, I.finite(options.waypointRadius, 14))
    if type(cache) ~= "table" or type(cache.points) ~= "table" or #cache.points < 2
        or I.dist(cache.destX or 0, cache.destY or 0, tx, ty) > replanDist
    then
        local planned, reason = Planner.PlanRoute({ x = fx, y = fy, z = fz }, { x = tx, y = ty, z = tz }, {
            archetype = options.archetype or "DEFAULT", includePitStops = options.includePitStops == true,
            maxPitStops = options.maxPitStops, worldAgeHours = options.worldAgeHours,
        })
        if type(planned) == "table" and reason == "corridor_planned"
            and type(planned.points) == "table" and #planned.points >= 2
        then
            cache = { points = planned.points, index = 2, destX = tx, destY = ty }
        else
            return tx, ty, tz, nil, "direct_fallback"
        end
    end

    local pts = cache.points
    local idx = math.max(2, math.min(#pts, math.floor(tonumber(cache.index) or 2)))
    while idx < #pts and I.dist(fx, fy, pts[idx].x, pts[idx].y) <= waypointRadius do idx = idx + 1 end
    cache.index = idx
    if idx >= #pts then return tx, ty, tz, cache, "direct_final_leg" end
    local wp = pts[idx]
    if directDist <= I.dist(wp.x, wp.y, tx, ty) then return tx, ty, tz, nil, "direct_off_trail" end
    return wp.x, wp.y, wp.z or tz, cache, "corridor_waypoint"
end

return Planner
