-- Pure Knox Country (Project Zomboid Build 42) coordinate-to-region resolver.
-- Maps world (x, y) coordinates to nearby towns, highways, or rural regions
-- with zero engine globals. Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.FactionGeography = PsychopatzCore.FactionGeography or {}

local Geo = PsychopatzCore.FactionGeography

-- Approximate centers and influence radii (tiles) for Build 42 Knox Country.
local REGIONS = {
    { id = "muldraugh",    name = "Muldraugh",    x = 10700, y = 9800,  r = 1600, road = "Dixie Highway" },
    { id = "west_point",   name = "West Point",   x = 11600, y = 6900,  r = 1500, road = "Highway 60" },
    { id = "riverside",    name = "Riverside",    x = 6300,  y = 5300,  r = 1600, road = "Ohio River" },
    { id = "rosewood",     name = "Rosewood",     x = 8100,  y = 11500, r = 1500, road = "Route 31W" },
    { id = "march_ridge",  name = "March Ridge",  x = 10100, y = 12700, r = 1300, road = "March Ridge Road" },
    { id = "echo_creek",   name = "Echo Creek",   x = 3600,  y = 10900, r = 1400, road = "Creek Road" },
    { id = "brandenburg",  name = "Brandenburg",  x = 2100,  y = 6200,  r = 1500, road = "River Road" },
    { id = "ekron",        name = "Ekron",        x = 700,   y = 9800,  r = 1300, road = "Old Turnpike" },
    { id = "irvington",    name = "Irvington",    x = 2500,  y = 14100, r = 1500, road = "County 163" },
    { id = "fallas_lake",  name = "Fallas Lake",  x = 7200,  y = 8200,  r = 1400, road = "Fallas Road" },
    { id = "louisville",   name = "Louisville",   x = 12600, y = 2400,  r = 2800, road = "Interstate 65" },
}

-- Maps common locationKind strings to grounded site suffix candidates.
local LOCATION_KIND_SITES = {
    farm        = { "Farmstead", "Barn", "Orchard", "Fields" },
    rural       = { "Hollow", "Crossing", "Farmstead", "Barn" },
    settlement  = { "Compound", "Station", "Homestead", "Settlement" },
    town        = { "Block", "Square", "Station", "Compound" },
    suburban    = { "Cul-de-Sac", "Block", "Row", "Compound" },
    church      = { "Parish", "Chapel", "Sanctuary", "Church" },
    school      = { "Schoolyard", "Gym", "Campus", "Hall" },
    warehouse   = { "Warehouse", "Depot", "Yard", "Loading Bay" },
    industrial  = { "Yard", "Mill", "Garage", "Depot" },
    commercial  = { "Plaza", "Lot", "Market", "Corner" },
    gas_station = { "Stop", "Station", "Lot", "Garage" },
    motel       = { "Motel", "Court", "Lot", "Stop" },
    camp        = { "Camp", "Clearing", "Rest Stop", "Overpass" },
    temporary   = { "Camp", "Stop", "Overpass", "Clearing" },
    forest      = { "Grove", "Hollow", "Clearing", "Camp" },
}

function Geo.ResolveRegion(location)
    if type(location) ~= "table" then return nil end
    local x = tonumber(location.x)
    local y = tonumber(location.y)
    if x == nil or y == nil then return nil end

    local best = nil
    local bestRatio = 999
    for i = 1, #REGIONS do
        local region = REGIONS[i]
        local dx = x - region.x
        local dy = y - region.y
        local distSq = dx * dx + dy * dy
        local maxR = region.r * 1.45
        if distSq <= maxR * maxR then
            local ratio = math.sqrt(distSq) / region.r
            if ratio < bestRatio then
                bestRatio = ratio
                best = region
            end
        end
    end
    return best
end

function Geo.ResolvePlaceName(location)
    local region = Geo.ResolveRegion(location)
    return region and region.name or nil
end

function Geo.ResolveRouteName(location)
    local region = Geo.ResolveRegion(location)
    return region and region.road or nil
end

function Geo.SiteCandidatesForKind(locationKind)
    if type(locationKind) ~= "string" or locationKind == "" then
        return nil
    end
    local key = string.lower(locationKind)
    local exact = LOCATION_KIND_SITES[key]
    if exact then return exact end
    for kindKey, list in pairs(LOCATION_KIND_SITES) do
        if string.find(key, kindKey, 1, true) then
            return list
        end
    end
    return nil
end

return Geo
