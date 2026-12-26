-- Map-agnostic, zero-hardcoding location callout resolver for PsychopatzCore.
-- Reusable across DynamicTrading, ProjectHoomans, Radio OS, and WorldEvents.
-- Resolves any (x, y) dynamically from:
--   1. IsoMetaGrid RoomDef POI types (gas station, clinic, warehouse, etc.)
--   2. IsoMetaGrid Zone names & types (modded town/district names, highways, woods)
--   3. PsychopatzCore.SurvivorWorld settlements/locations + PsychopatzCore.Zones
--   4. PsychopatzCore.SpatialRelation for compass bearings & relative distance
-- Kahlua2-safe Lua 5.1 with a bounded 32x32 tile cell cache.

local SpatialRelation = require "PsychopatzCore/Spatial/PsychopatzSpatialRelation"

PsychopatzCore = PsychopatzCore or {}
local Callout = rawget(PsychopatzCore, "LocationCallout") or {}
rawset(PsychopatzCore, "LocationCallout", Callout)

Callout.CELL_SIZE = 32
Callout.MAX_CACHE_ENTRIES = 64
Callout._cellCache = Callout._cellCache or {}
Callout._cacheOrder = Callout._cacheOrder or {}

local POI_ROOM_LABELS = {
    { needle = "gasstation",    label = "the gas station" },
    { needle = "fossoil",       label = "the fuel station" },
    { needle = "gigamart",      label = "the GigaMart" },
    { needle = "grocery",       label = "the grocery store" },
    { needle = "supermarket",   label = "the supermarket" },
    { needle = "spiffo",        label = "Spiffo's" },
    { needle = "policestorage", label = "the police station" },
    { needle = "police",        label = "the police station" },
    { needle = "firestation",   label = "the firehouse" },
    { needle = "pharmacy",      label = "the pharmacy" },
    { needle = "clinic",        label = "the clinic" },
    { needle = "medical",       label = "the clinic" },
    { needle = "hospital",      label = "the hospital" },
    { needle = "warehouse",     label = "the warehouse" },
    { needle = "storage",       label = "the storage units" },
    { needle = "church",        label = "the church" },
    { needle = "school",        label = "the school" },
    { needle = "motel",         label = "the motel" },
    { needle = "hotel",         label = "the hotel" },
    { needle = "tavern",        label = "the tavern" },
    { needle = "bar",           label = "the bar" },
    { needle = "diner",         label = "the diner" },
    { needle = "restaurant",    label = "the restaurant" },
    { needle = "bakery",        label = "the bakery" },
    { needle = "hardware",      label = "the hardware store" },
    { needle = "gunstore",      label = "the gun shop" },
    { needle = "bookstore",     label = "the bookstore" },
    { needle = "library",       label = "the library" },
    { needle = "bank",          label = "the bank" },
    { needle = "postoffice",    label = "the post office" },
    { needle = "mechanic",      label = "the auto shop" },
    { needle = "garage",        label = "the garage" },
    { needle = "laundromat",    label = "the laundromat" },
    { needle = "barn",          label = "the barn" },
    { needle = "farm",          label = "the farmhouse" },
    { needle = "logging",       label = "the logging camp" },
    { needle = "factory",       label = "the factory" },
}

local ZONE_TYPE_LABELS = {
    Nav         = "the main highway",
    TrailerPark = "the trailer park",
    FarmLand    = "the farm roads",
    Farm        = "the farmland",
    TownZone    = "the residential streets",
    DeepForest  = "the tree line",
    Forest      = "the woods",
    Vegitation  = "the outskirts",
}

local PROBE_OFFSETS = {
    { 0, 0 },
    { 24, 0 }, { -24, 0 }, { 0, 24 }, { 0, -24 },
    { 48, 48 }, { -48, 48 }, { 48, -48 }, { -48, -48 },
}

local DIR_LOWER = {
    NORTH = "north",
    NORTHEAST = "northeast",
    EAST = "east",
    SOUTHEAST = "southeast",
    SOUTH = "south",
    SOUTHWEST = "southwest",
    WEST = "west",
    NORTHWEST = "northwest",
}

local function directionWord(fromPt, toPt)
    if not SpatialRelation or type(SpatialRelation.FromPoints) ~= "function" then
        return nil, nil
    end
    local rel = SpatialRelation.FromPoints(fromPt, toPt)
    if type(rel) ~= "table" then return nil, nil end
    return DIR_LOWER[tostring(rel.direction or "")], tonumber(rel.distance)
end

local function matchPoiRoom(roomName)
    if type(roomName) ~= "string" or roomName == "" then return nil end
    local lower = string.lower(roomName)
    for i = 1, #POI_ROOM_LABELS do
        if string.find(lower, POI_ROOM_LABELS[i].needle, 1, true) ~= nil then
            return POI_ROOM_LABELS[i].label
        end
    end
    return nil
end

local function probeNearestPOI(x, y)
    local world = type(getWorld) == "function" and getWorld() or nil
    local meta = world and type(world.getMetaGrid) == "function" and world:getMetaGrid() or nil
    if not meta or type(meta.getRoomAt) ~= "function" then return nil end
    for i = 1, #PROBE_OFFSETS do
        local ox, oy = PROBE_OFFSETS[i][1], PROBE_OFFSETS[i][2]
        local ok, room = pcall(meta.getRoomAt, meta, math.floor(x + ox), math.floor(y + oy), 0)
        if ok and room and type(room.getName) == "function" then
            local okN, rName = pcall(room.getName, room)
            if okN and rName then
                local label = matchPoiRoom(rName)
                if label then return label end
            end
        end
    end
    return nil
end

local function isReadableAreaName(name)
    if type(name) ~= "string" then return false end
    local trimmed = name:gsub("^%s+", ""):gsub("%s+$", "")
    if trimmed == "" then return false end
    local lower = string.lower(trimmed)
    if lower == "none" or lower == "default" or lower == "nav"
        or lower == "townzone" or lower == "vegitation" or lower == "forest"
        or lower == "deepforest" or lower == "farmland" or lower == "trailerpark"
    then
        return false
    end
    -- Skip internal machine IDs like "cell_35_22" or "loc:abc"
    if string.find(trimmed, ":", 1, true) ~= nil or string.find(trimmed, "_", 1, true) ~= nil then
        return false
    end
    return true
end

local function probeMetaZone(x, y)
    local world = type(getWorld) == "function" and getWorld() or nil
    local meta = world and type(world.getMetaGrid) == "function" and world:getMetaGrid() or nil
    if not meta then return nil, nil end
    local zoneLabel, namedArea = nil, nil

    if type(meta.getZonesAt) == "function" then
        local ok, list = pcall(meta.getZonesAt, meta, math.floor(x), math.floor(y), 0)
        if ok and list and type(list.size) == "function" and type(list.get) == "function" then
            local n = math.min(12, tonumber(list:size()) or 0)
            for i = 0, n - 1 do
                local z = list:get(i)
                if z then
                    local zName = type(z.getName) == "function" and tostring(z:getName() or "") or ""
                    local zType = type(z.getType) == "function" and tostring(z:getType() or "") or ""
                    if not namedArea and isReadableAreaName(zName) then
                        namedArea = zName
                    end
                    if not zoneLabel and ZONE_TYPE_LABELS[zType] then
                        zoneLabel = ZONE_TYPE_LABELS[zType]
                    end
                end
            end
        end
    end

    if not zoneLabel and type(meta.getZoneAt) == "function" then
        local ok, z = pcall(meta.getZoneAt, meta, math.floor(x), math.floor(y), 0)
        if ok and z then
            local zName = type(z.getName) == "function" and tostring(z:getName() or "") or ""
            local zType = type(z.getType) == "function" and tostring(z:getType() or "") or ""
            if not namedArea and isReadableAreaName(zName) then
                namedArea = zName
            end
            if ZONE_TYPE_LABELS[zType] then
                zoneLabel = ZONE_TYPE_LABELS[zType]
            end
        end
    end
    return zoneLabel, namedArea
end

local function findNearestDynamicArea(x, y)
    local bestName, bestDist, bestDir = nil, nil, nil
    local targetPt = { x = x, y = y, z = 0 }

    -- 1. Check SurvivorWorld client/server settlements & locations (works on ANY map!)
    local swClient = PsychopatzCore and PsychopatzCore.SurvivorWorldClient or nil
    local lists = {}
    if swClient and type(swClient.GetDiscoverySnapshot) == "function" then
        local snap = swClient.GetDiscoverySnapshot()
        if type(snap) == "table" and type(snap.entities) == "table" then
            lists[#lists + 1] = snap.entities
        end
    end
    local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
    if sw and type(sw.GetRegistry) == "function" then
        local reg = sw.GetRegistry()
        if reg and type(reg.ListLocations) == "function" then
            lists[#lists + 1] = reg:ListLocations()
        end
    end
    for li = 1, #lists do
        local rows = lists[li]
        for _, item in ipairs(rows or {}) do
            local pos = type(item) == "table" and (item.position or item.center) or nil
            local name = type(item) == "table" and (item.name or item.label) or nil
            if type(pos) == "table" and tonumber(pos.x) and tonumber(pos.y)
                and isReadableAreaName(name)
            then
                local dir, dist = directionWord(pos, targetPt)
                if dist and dist <= 2200 and (not bestDist or dist < bestDist) then
                    bestDist = dist
                    bestName = tostring(name)
                    bestDir = dist > 260 and dir or nil
                end
            end
        end
    end

    -- 2. Check PsychopatzCore.Zones (modded or player-named zones)
    local zones = PsychopatzCore and PsychopatzCore.Zones or nil
    if not bestName and zones and type(zones.QueryPoint) == "function" then
        local hits = zones.QueryPoint(x, y)
        if type(hits) == "table" and hits[1] and isReadableAreaName(hits[1].name) then
            bestName = tostring(hits[1].name)
            bestDist = 0
            bestDir = nil
        end
    end

    return bestName, bestDist, bestDir
end

function Callout.ClearCache()
    Callout._cellCache = {}
    Callout._cacheOrder = {}
    Callout._spotPoiCache = {}
    Callout._spotPoiOrder = {}
end

function Callout.Resolve(x, y)
    x, y = tonumber(x), tonumber(y)
    if not x or not y then return nil end
    local cx = math.floor(x / Callout.CELL_SIZE)
    local cy = math.floor(y / Callout.CELL_SIZE)
    local key = tostring(cx) .. ":" .. tostring(cy)
    local cached = Callout._cellCache[key]
    if cached then return cached end

    local poi = probeNearestPOI(x, y)
    local zoneLabel, metaArea = probeMetaZone(x, y)
    local dynArea, dynDist, dynDir = findNearestDynamicArea(x, y)
    local areaName = dynArea or metaArea
    local areaDist = dynArea and dynDist or 0
    local areaDir = dynArea and dynDir or nil

    local areaPhrase = nil
    if areaName then
        if areaDist and areaDist <= 550 then
            areaPhrase = areaDir and ("the " .. areaDir .. " side of " .. areaName) or areaName
        elseif areaDist and areaDist <= 1400 then
            areaPhrase = areaDir and ("just " .. areaDir .. " of " .. areaName) or ("outside " .. areaName)
        else
            areaPhrase = areaDir and ("out " .. areaDir .. " of " .. areaName) or ("out past " .. areaName)
        end
    end

    local spot = poi or zoneLabel or "the backroads"
    local summary = areaPhrase and (spot .. " near " .. areaPhrase) or spot
    local entry = {
        poi = poi,
        zoneLabel = zoneLabel,
        areaName = areaName,
        areaPhrase = areaPhrase,
        spot = spot,
        summary = summary,
    }

    if #Callout._cacheOrder >= Callout.MAX_CACHE_ENTRIES then
        local oldest = table.remove(Callout._cacheOrder, 1)
        if oldest then Callout._cellCache[oldest] = nil end
    end
    Callout._cacheOrder[#Callout._cacheOrder + 1] = key
    Callout._cellCache[key] = entry
    return entry
end

function Callout.FormatRelative(targetPos, listenerPos)
    if type(targetPos) ~= "table" or type(listenerPos) ~= "table" then
        return nil, nil
    end
    local dir, dist = directionWord(listenerPos, targetPos)
    if not dist then return nil, nil end
    if dist < 90 then
        return "right nearby", dist
    elseif dist < 240 then
        return dir and ("a couple blocks " .. dir .. " of you") or "a couple blocks away", dist
    elseif dist < 900 then
        local meters = math.floor((dist + 25) / 50) * 50
        return dir and ("about " .. tostring(meters) .. "m " .. dir .. " of your signal")
            or ("about " .. tostring(meters) .. "m away"), dist
    else
        local km = math.floor((dist / 1000) * 10 + 0.5) / 10
        return dir and ("roughly " .. tostring(km) .. "km " .. dir .. " of you")
            or ("roughly " .. tostring(km) .. "km away"), dist
    end
end

function Callout.Describe(targetPos, listenerPos, opts)
    opts = type(opts) == "table" and opts or {}
    if type(targetPos) ~= "table" or not tonumber(targetPos.x) or not tonumber(targetPos.y) then
        return "Out on the roads - can't give you a clean fix right now.", nil, nil
    end
    local info = Callout.Resolve(targetPos.x, targetPos.y) or { spot = "the backroads", summary = "the backroads" }
    local relText, distTiles = Callout.FormatRelative(targetPos, listenerPos)
    local precise = opts.precise == true

    if not precise then
        local vague = info.areaPhrase or info.zoneLabel or "the roads out here"
        if relText then
            return "Holding somewhere near " .. vague .. " (" .. relText
                .. ") - not broadcasting my exact spot over open air.", distTiles, vague
        end
        return "Holding somewhere near " .. vague .. " - not giving my exact spot over open air.", distTiles, vague
    end

    local where = info.summary or info.spot or "the backroads"
    if relText then
        return "I'm holding by " .. where .. " - " .. relText .. ".", distTiles, where
    end
    return "I'm holding by " .. where .. ".", distTiles, where
end

-- Register as a low-priority fallback in WorldEventLocation so world events &
-- road news on modded maps also resolve real POI/zone/settlement labels.
local EventLocation = rawget(PsychopatzCore, "WorldEventLocation")
if EventLocation and type(EventLocation.RegisterProvider) == "function" then
    EventLocation.RegisterProvider("core_location_callout", function(input)
        local x = type(input) == "table" and tonumber(input.x) or nil
        local y = type(input) == "table" and tonumber(input.y) or nil
        if not x or not y then return nil end
        local info = Callout.Resolve(x, y)
        if not info or not info.summary then return nil end
        return {
            locationLabel = info.summary,
            regionLabel = info.areaName or info.zoneLabel,
        }
    end, -50)
end

require "PsychopatzCore/Spatial/PsychopatzLocationCallout_Spot"

return Callout
