-- Settlement anchors, zombie/dynamic cost stamps, and traffic heat for CorridorGraph.
local Role = {}

function Role.attach(Graph)
    local I = Graph.Internal
    local PCUtil = I.PCUtil
    local Hazards = I.Hazards

    local function compareSettlementDemand(a, b)
        local fa, fb = tonumber(a.foodRatio) or 1, tonumber(b.foodRatio) or 1
        if fa ~= fb then return fa < fb end
        return tostring(a.id) < tostring(b.id)
    end

    local function removeAnchorFromGrid(existing)
        if not existing or existing.gridKey == nil then return end
        local bucket = Graph.State.settlementGrid[existing.gridKey]
        if bucket then bucket[existing.anchorId] = nil end
    end

    function Graph.RegisterSettlementNode(id, x, y, z, options)
        id = tostring(id or "")
        if id == "" then return nil, "anchor_id_required" end
        options = type(options) == "table" and options or {}
        local nx, ny, nz = I.finite(x, nil), I.finite(y, nil), I.finite(z, 0)
        if not nx or not ny then return nil, "anchor_position_required" end

        local existing = Graph.State.anchors[id]
        if existing then
            removeAnchorFromGrid(existing)
            if existing.sectorKey ~= nil then Graph.State.sectors[existing.sectorKey] = nil end
        end

        local sx, sy = Graph.SectorCoords(nx, ny)
        local sKey = I.sectorKey(sx, sy)
        local gx, gy = I.settlementGridCoords(nx, ny)
        local gKey = Graph.PackCoords(gx, gy)
        local node = {
            id = "anchor:" .. id, anchorId = id, x = nx, y = ny, z = nz,
            kind = tostring(options.kind or "settlement"), owner = tostring(options.owner or "ai"),
            label = options.label and tostring(options.label) or nil,
            sectorKey = sKey, gridKey = gKey,
        }
        Graph.State.anchors[id] = node
        local bucket = Graph.State.settlementGrid[gKey]
        if not bucket then bucket = {}; Graph.State.settlementGrid[gKey] = bucket end
        bucket[id] = node
        Graph.State.sectors[sKey] = nil
        Graph.State.revision = (tonumber(Graph.State.revision) or 0) + 1
        return node
    end

    function Graph.UnregisterSettlementNode(id)
        local existing = Graph.State.anchors[tostring(id or "")]
        if not existing then return false end
        removeAnchorFromGrid(existing)
        Graph.State.anchors[tostring(id or "")] = nil
        if existing.sectorKey ~= nil then Graph.State.sectors[existing.sectorKey] = nil end
        Graph.State.revision = (tonumber(Graph.State.revision) or 0) + 1
        return true
    end

    function Graph.FindNearbySettlements(x, y, radius, excludeId)
        local nx, ny = I.finite(x, 0), I.finite(y, 0)
        local r = math.max(0, I.finite(radius, Graph.MIN_SETTLEMENT_SPACING))
        local rSq, gx, gy = r * r, I.settlementGridCoords(nx, ny)
        local span = math.max(1, math.ceil(r / Graph.SETTLEMENT_GRID_SIZE))
        local hits = {}
        for dx = -span, span do
            for dy = -span, span do
                local bucket = Graph.State.settlementGrid[Graph.PackCoords(gx + dx, gy + dy)]
                if bucket then
                    for id, node in pairs(bucket) do
                        if id ~= excludeId and I.distSq(nx, ny, node.x, node.y) <= rSq then
                            hits[#hits + 1] = node
                        end
                    end
                end
            end
        end
        return hits
    end

    function Graph.HasSettlementWithin(x, y, minDistance, excludeId)
        local r = math.max(0, I.finite(minDistance, Graph.MIN_SETTLEMENT_SPACING))
        local rSq, nx, ny = r * r, I.finite(x, 0), I.finite(y, 0)
        local gx, gy = I.settlementGridCoords(nx, ny)
        local span = math.max(1, math.ceil(r / Graph.SETTLEMENT_GRID_SIZE))
        for dx = -span, span do
            for dy = -span, span do
                local bucket = Graph.State.settlementGrid[Graph.PackCoords(gx + dx, gy + dy)]
                if bucket then
                    for id, node in pairs(bucket) do
                        if id ~= excludeId and I.distSq(nx, ny, node.x, node.y) < rSq then
                            return true, node
                        end
                    end
                end
            end
        end
        return false, nil
    end

    function Graph.UpdateSettlementState(id, patch)
        local node = Graph.State.anchors[tostring(id or "")]
        if not node or type(patch) ~= "table" then return false end
        if patch.foodRatio ~= nil then node.foodRatio = math.max(0, math.min(1, I.finite(patch.foodRatio, 1))) end
        if patch.waterRatio ~= nil then node.waterRatio = math.max(0, math.min(1, I.finite(patch.waterRatio, 1))) end
        if patch.population ~= nil then node.population = math.max(0, math.floor(I.finite(patch.population, 0))) end
        if patch.demandLevel ~= nil then node.demandLevel = tostring(patch.demandLevel) end
        if patch.prosperity ~= nil then node.prosperity = math.max(0, I.finite(patch.prosperity, 0)) end
        return true
    end

    function Graph.FindSettlementsByDemand(x, y, maxRadius, onlyShortage)
        local hits, out = Graph.FindNearbySettlements(x, y, maxRadius or 2400), {}
        for i = 1, #hits do
            local n = hits[i]
            local isShortage = n.demandLevel == "shortage" or n.demandLevel == "critical"
                or (tonumber(n.foodRatio) and tonumber(n.foodRatio) < 0.35)
            if not onlyShortage or isShortage then out[#out + 1] = n end
        end
        PCUtil.sort(out, compareSettlementDemand)
        return out
    end

    function Graph.EvaluateZombieHazardMultiplier(x, y)
        local intensity = Hazards and type(Hazards.SampleMetaZombieIntensity) == "function"
            and Hazards.SampleMetaZombieIntensity(x, y) or 0
        if intensity <= 0 then return 1.0 end
        return 1.0 + (math.min(1.0, intensity / 128.0) * 0.65)
    end

    function Graph.StampBlockedArea(x, y, radius, ttlMs, multiplierOrBlocked, nowMs)
        local nx, ny = I.finite(x, nil), I.finite(y, nil)
        if not nx or not ny then return nil end
        local now = I.finite(nowMs, (type(getTimestampMs) == "function" and getTimestampMs()) or 0)
        local ttl = math.max(100, I.finite(ttlMs, 30000))
        local r = math.max(4, I.finite(radius, 24))
        local blocked = multiplierOrBlocked == true or multiplierOrBlocked == "blocked" or multiplierOrBlocked == nil
        local mult = blocked and math.huge or math.max(1.0, I.finite(multiplierOrBlocked, 4.0))

        local stamps, write = Graph.State.dynamicStamps, 0
        for i = 1, #stamps do
            local s = stamps[i]
            if s and now < s.expiresAt then write = write + 1; stamps[write] = s end
        end
        PCUtil.clearArray(stamps, write + 1)

        if #stamps >= Graph.MAX_DYNAMIC_STAMPS then
            local oldestIdx = 1
            for i = 2, #stamps do
                if stamps[i].expiresAt < stamps[oldestIdx].expiresAt then oldestIdx = i end
            end
            table.remove(stamps, oldestIdx)
        end

        local stamp = { x = nx, y = ny, radius = r, radiusSq = r * r,
            blocked = blocked, multiplier = mult, expiresAt = now + ttl }
        stamps[#stamps + 1] = stamp
        Graph.State.hazardRevision = (tonumber(Graph.State.hazardRevision) or 0) + 1
        Graph.State.revision = (tonumber(Graph.State.revision) or 0) + 1
        return stamp
    end

    function Graph.EvaluateDynamicCost(x, y, nowMs)
        local stamps = Graph.State.dynamicStamps
        if type(stamps) ~= "table" or #stamps == 0 then return 1.0, false end
        local nx, ny = tonumber(x), tonumber(y)
        if not nx or not ny then return 1.0, false end
        local now = I.finite(nowMs, (type(getTimestampMs) == "function" and getTimestampMs()) or 0)
        local mult, blocked, removed, i = 1.0, false, false, 1
        while i <= #stamps do
            local s = stamps[i]
            if not s or now >= s.expiresAt then
                table.remove(stamps, i)
                removed = true
            else
                local dx, dy = nx - s.x, ny - s.y
                if ((dx * dx) + (dy * dy)) <= s.radiusSq then
                    if s.blocked then blocked = true; break end
                    mult = mult * s.multiplier
                end
                i = i + 1
            end
        end
        if removed then
            Graph.State.hazardRevision = (tonumber(Graph.State.hazardRevision) or 0) + 1
            Graph.State.revision = (tonumber(Graph.State.revision) or 0) + 1
        end
        if blocked then return math.huge, true end
        return mult, false
    end

    local function effectiveHeat(entry, nowHours)
        if type(entry) ~= "table" then return 0 end
        local elapsed = math.max(0, I.finite(nowHours, 0) - I.finite(entry.t, 0))
        local h = I.finite(entry.h, 0) - (elapsed / Graph.HEAT_DECAY_HOURS)
        return h > 0.01 and math.min(10, h) or 0
    end

    function Graph.RecordTrafficHeat(x, y, amount, nowHours)
        local size = Graph.HEAT_CELL_SIZE
        local hx, hy = math.floor(I.finite(x, 0) / size), math.floor(I.finite(y, 0) / size)
        local key, now = Graph.PackCoords(hx, hy), I.finite(nowHours, 0)
        local heat = Graph.State.trafficHeat
        local existing = heat[key]
        local prev = existing and effectiveHeat(existing, now) or 0
        if not existing then
            if (Graph.State.trafficHeatCount or 0) >= Graph.MAX_HEAT_ENTRIES then
                local lowestKey, lowestVal, count = nil, math.huge, 0
                for k, e in pairs(heat) do
                    local v = effectiveHeat(e, now)
                    if v <= 0 then heat[k] = nil
                    else
                        count = count + 1
                        if v < lowestVal then lowestVal, lowestKey = v, k end
                    end
                end
                if count >= Graph.MAX_HEAT_ENTRIES and lowestKey ~= nil then
                    heat[lowestKey] = nil
                    count = count - 1
                end
                Graph.State.trafficHeatCount = count
            end
            Graph.State.trafficHeatCount = (Graph.State.trafficHeatCount or 0) + 1
        end
        local nextH = math.min(10, prev + math.max(0.05, I.finite(amount, 0.35)))
        heat[key] = { h = nextH, t = now, x = (hx + 0.5) * size, y = (hy + 0.5) * size }
        return nextH
    end

    function Graph.GetTrafficHeat(x, y, nowHours)
        local size = Graph.HEAT_CELL_SIZE
        local key = Graph.PackCoords(math.floor(I.finite(x, 0) / size), math.floor(I.finite(y, 0) / size))
        local entry = Graph.State.trafficHeat[key]
        if not entry then return 0 end
        local val = effectiveHeat(entry, nowHours)
        if val <= 0 then
            Graph.State.trafficHeat[key] = nil
            Graph.State.trafficHeatCount = math.max(0, (Graph.State.trafficHeatCount or 1) - 1)
            return 0
        end
        return val
    end

    function Graph.FindHottestCorridorPoint(x, y, maxRadius, nowHours)
        local nx, ny = I.finite(x, 0), I.finite(y, 0)
        local rSq = math.max(100, I.finite(maxRadius, 1200))
        rSq = rSq * rSq
        local best, bestScore = nil, 0
        for k, entry in pairs(Graph.State.trafficHeat) do
            local val = effectiveHeat(entry, nowHours)
            if val <= 0 then
                Graph.State.trafficHeat[k] = nil
                Graph.State.trafficHeatCount = math.max(0, (Graph.State.trafficHeatCount or 1) - 1)
            else
                local d2 = I.distSq(nx, ny, entry.x, entry.y)
                if d2 <= rSq then
                    local score = val / (1 + math.sqrt(d2) / 400)
                    if score > bestScore then
                        bestScore = score
                        best = { x = entry.x, y = entry.y, z = 0, heat = val, score = score }
                    end
                end
            end
        end
        return best
    end
end

return Role
