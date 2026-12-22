-- Shared zero-allocation distance math, standardized metric formatting (m/km),
-- optional short compass bearing, and bounded coordinate-keyed cache.
--
-- Project Zomboid world scale: 1 tile = 1 meter (+X east, +Y south).
-- Standard format matches PsychopatzEventMarker:formatDistance:
--   < 1000m  -> "42m"
--   < 10000m -> "1.4km"
--   >= 10km  -> "12km"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Distance = PsychopatzCore.Distance or {}

local Distance = PsychopatzCore.Distance
Distance.DEFAULT_CACHE_EPSILON = 0.5
Distance.MAX_CACHE_ENTRIES = 128
Distance.Cache = Distance.Cache or {}
Distance._cacheCount = tonumber(Distance._cacheCount) or 0

local SHORT_DIRS = { "E", "SE", "S", "SW", "W", "NW", "N", "NE" }
local PI = math.pi
local HALF_PI = PI * 0.5

local function atan2(y, x)
    if type(math.atan2) == "function" then
        return math.atan2(y, x)
    end
    if x > 0 then return math.atan(y / x) end
    if x < 0 and y >= 0 then return math.atan(y / x) + PI end
    if x < 0 and y < 0 then return math.atan(y / x) - PI end
    if x == 0 and y > 0 then return HALF_PI end
    if x == 0 and y < 0 then return -HALF_PI end
    return 0
end

function Distance.DistanceSq(x1, y1, x2, y2)
    local dx = (tonumber(x2) or 0) - (tonumber(x1) or 0)
    local dy = (tonumber(y2) or 0) - (tonumber(y1) or 0)
    return (dx * dx) + (dy * dy)
end

function Distance.Distance(x1, y1, x2, y2)
    return math.sqrt(Distance.DistanceSq(x1, y1, x2, y2))
end

function Distance.WithinRadius(x1, y1, x2, y2, radius)
    local r = tonumber(radius)
    if not r or r < 0 then return false, 0 end
    local dSq = Distance.DistanceSq(x1, y1, x2, y2)
    return dSq <= (r * r), dSq
end

function Distance.Format(tiles)
    local meters = math.max(0, tonumber(tiles) or 0)
    if meters < 1000 then
        return string.format("%.0fm", meters)
    end
    if meters < 10000 then
        return string.format("%.1fkm", meters / 1000)
    end
    return string.format("%.0fkm", meters / 1000)
end

function Distance.DirectionShort(fromX, fromY, toX, toY)
    local dx = (tonumber(toX) or 0) - (tonumber(fromX) or 0)
    local dy = (tonumber(toY) or 0) - (tonumber(fromY) or 0)
    if (dx * dx + dy * dy) < 1 then
        return nil
    end
    local degrees = atan2(dy, dx) * (180 / PI)
    if degrees < 0 then degrees = degrees + 360 end
    local index = math.floor((degrees + 22.5) / 45) % 8
    return SHORT_DIRS[index + 1]
end

function Distance.FormatWithDirection(tiles, dir)
    local base = Distance.Format(tiles)
    if dir and dir ~= "" then
        return base .. " " .. tostring(dir)
    end
    return base
end

function Distance.ClearCache(key)
    if key ~= nil then
        local k = tostring(key)
        if Distance.Cache[k] ~= nil then
            Distance.Cache[k] = nil
            Distance._cacheCount = math.max(0, (Distance._cacheCount or 1) - 1)
        end
        return true
    end
    Distance.Cache = {}
    Distance._cacheCount = 0
    return true
end

function Distance.GetCached(key, x1, y1, x2, y2, options)
    x1 = tonumber(x1)
    y1 = tonumber(y1)
    x2 = tonumber(x2)
    y2 = tonumber(y2)
    if not x1 or not y1 or not x2 or not y2 then return nil end

    options = type(options) == "table" and options or nil
    local eps = (options and tonumber(options.epsilon)) or Distance.DEFAULT_CACHE_EPSILON
    local wantDir = options and options.includeDirection == true or false
    local k = key ~= nil and tostring(key) or nil
    local entry = k and Distance.Cache[k] or nil

    if entry
        and math.abs(entry.ax - x1) < eps
        and math.abs(entry.ay - y1) < eps
        and math.abs(entry.bx - x2) < eps
        and math.abs(entry.by - y2) < eps
        and (not wantDir or entry.hasDir == true)
    then
        return entry, true
    end

    local dSq = Distance.DistanceSq(x1, y1, x2, y2)
    local dist = math.sqrt(dSq)
    local label = Distance.Format(dist)
    local dir = wantDir and Distance.DirectionShort(x1, y1, x2, y2) or nil
    local formatted = wantDir and Distance.FormatWithDirection(dist, dir) or label

    if not entry then
        entry = {}
        if k then
            if Distance._cacheCount >= Distance.MAX_CACHE_ENTRIES then
                Distance.Cache = {}
                Distance._cacheCount = 0
            end
            Distance.Cache[k] = entry
            Distance._cacheCount = Distance._cacheCount + 1
        end
    end

    entry.ax = x1
    entry.ay = y1
    entry.bx = x2
    entry.by = y2
    entry.distSq = dSq
    entry.dist = dist
    entry.label = label
    entry.dir = dir
    entry.formatted = formatted
    entry.hasDir = wantDir
    return entry, false
end

return Distance
