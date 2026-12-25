-- Spatial grid index and radius query for PsychopatzActorRegistry.
local PC_Util = require "PsychopatzCore/Collections/PC_Util"

return function(Registry, Internal)
    local DEFAULT_SPATIAL_CELL_SIZE = 32
    Internal.DEFAULT_SPATIAL_CELL_SIZE = DEFAULT_SPATIAL_CELL_SIZE

    local function compareByDistSqThenActorId(left, right)
        if left.distSq == right.distSq then
            return tostring(left.actorId) < tostring(right.actorId)
        end
        return (left.distSq or 0) < (right.distSq or 0)
    end

    local function extractActorPosition(actor)
        if type(actor) ~= "table" then return nil end
        local world = type(actor.world) == "table" and actor.world or nil
        if not world then return nil end
        local location = type(world.location) == "table" and world.location or nil
        local pos = (location and type(location.position) == "table" and location.position)
            or (type(world.position) == "table" and world.position)
            or nil
        if type(pos) ~= "table" then return nil end
        local x = tonumber(pos.x)
        local y = tonumber(pos.y)
        if not x or not y or x ~= x or y ~= y
            or x == math.huge or y == math.huge
            or x == -math.huge or y == -math.huge
        then
            return nil
        end
        local z = tonumber(pos.z)
        if not z or z ~= z or z == math.huge or z == -math.huge then z = 0 end
        return x, y, z
    end

    local function ensureSpatialIndex(registry)
        local index = registry._spatialIndex
        if not index then
            index = {
                cellSize = DEFAULT_SPATIAL_CELL_SIZE,
                builtRevision = -1,
                cells = {},
                membership = {},
            }
            registry._spatialIndex = index
        end
        return index
    end

    local function spatialCellCoords(cellSize, x, y)
        return math.floor(x / cellSize), math.floor(y / cellSize)
    end

    local function spatialRemove(registry, actorId)
        local index = registry._spatialIndex
        if not index then return end
        actorId = tostring(actorId or "")
        local existing = index.membership[actorId]
        if not existing then return end
        local column = index.cells[existing.cx]
        local bucket = column and column[existing.cy] or nil
        if bucket then
            bucket[actorId] = nil
            local hasAny = false
            for _ in pairs(bucket) do
                hasAny = true
                break
            end
            if not hasAny then
                column[existing.cy] = nil
                column._count = math.max(0, (tonumber(column._count) or 1) - 1)
                if column._count <= 0 then index.cells[existing.cx] = nil end
            end
        end
        index.membership[actorId] = nil
    end

    local function spatialUpsert(registry, actor)
        local index = ensureSpatialIndex(registry)
        if type(actor) ~= "table" or actor.actorId == nil then return end
        local actorId = tostring(actor.actorId)
        local x, y, z = extractActorPosition(actor)
        if x == nil then
            spatialRemove(registry, actorId)
            return
        end
        local cx, cy = spatialCellCoords(index.cellSize, x, y)
        local prev = index.membership[actorId]
        if prev and prev.cx == cx and prev.cy == cy then
            prev.x, prev.y, prev.z = x, y, z
            return
        end
        if prev then spatialRemove(registry, actorId) end
        local column = index.cells[cx]
        if not column then
            column = { _count = 0 }
            index.cells[cx] = column
        end
        local bucket = column[cy]
        if not bucket then
            bucket = {}
            column[cy] = bucket
            column._count = (tonumber(column._count) or 0) + 1
        end
        bucket[actorId] = true
        index.membership[actorId] = { cx = cx, cy = cy, x = x, y = y, z = z }
    end

    local function spatialReset(registry)
        local index = ensureSpatialIndex(registry)
        index.builtRevision = -1
        index.cells = {}
        index.membership = {}
    end

    local function spatialEnsureBuilt(registry)
        local index = ensureSpatialIndex(registry)
        if index.builtRevision == registry.revision then return index end
        index.cells = {}
        index.membership = {}
        for _, actor in pairs(registry.records) do
            spatialUpsert(registry, actor)
        end
        index.builtRevision = registry.revision
        return index
    end

    Internal.spatialRemove = spatialRemove
    Internal.spatialUpsert = spatialUpsert
    Internal.spatialReset = spatialReset

    function Registry:QueryNearPosition(x, y, radius, options)
        x = tonumber(x)
        y = tonumber(y)
        if x == nil or y == nil or x ~= x or y ~= y then return {} end
        radius = math.max(0, tonumber(radius) or 0)
        options = type(options) == "table" and options or {}
        local limit = tonumber(options.limit)
        if limit ~= nil then
            limit = math.max(0, math.floor(limit))
            if limit == 0 then return {} end
        end
        local filterFn = type(options.filter) == "function" and options.filter or nil

        local index = spatialEnsureBuilt(self)
        local cellSize = index.cellSize
        local minCX = math.floor((x - radius) / cellSize)
        local maxCX = math.floor((x + radius) / cellSize)
        local minCY = math.floor((y - radius) / cellSize)
        local maxCY = math.floor((y + radius) / cellSize)
        local radiusSq = radius * radius

        local output = {}
        for cx = minCX, maxCX do
            local column = index.cells[cx]
            if column then
                for cy = minCY, maxCY do
                    local bucket = column[cy]
                    if bucket then
                        for actorId, _ in pairs(bucket) do
                            local actor = self.records[actorId]
                            local mem = index.membership[actorId]
                            if actor and mem then
                                local dx = mem.x - x
                                local dy = mem.y - y
                                local distSq = dx * dx + dy * dy
                                if distSq <= radiusSq and (not filterFn or filterFn(actor) == true) then
                                    output[#output + 1] = {
                                        actorId = actorId, x = mem.x, y = mem.y, z = mem.z, distSq = distSq,
                                    }
                                end
                            end
                        end
                    end
                end
            end
        end

        PC_Util.sort(output, compareByDistSqThenActorId)
        if limit ~= nil and #output > limit then
            local trimmed = {}
            for i = 1, limit do trimmed[i] = output[i] end
            return trimmed
        end
        return output
    end
end
