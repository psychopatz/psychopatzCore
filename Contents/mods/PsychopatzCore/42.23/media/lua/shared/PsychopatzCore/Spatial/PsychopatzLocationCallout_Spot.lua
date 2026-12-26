-- Fine-grained dynamic RoomDef / Building POI / Portal spot resolver for PsychopatzCore.
-- Extends PsychopatzCore.LocationCallout in place (zero split systems).
-- Supports vanilla Knox rooms, commercial landmarks (GigaMart, Spiffo's, etc.),
-- AND arbitrary modded RoomDef names via dynamic humanization.
-- Kahlua2-safe Lua 5.1, pure ASCII, bounded 64-entry POI cache, 0 OnTick scans.

local Callout = rawget(PsychopatzCore or {}, "LocationCallout")
if type(Callout) ~= "table" then
    PsychopatzCore = PsychopatzCore or {}
    Callout = {}
    rawset(PsychopatzCore, "LocationCallout", Callout)
end

Callout.MAX_SPOT_POI_CACHE = 64
Callout._spotPoiCache = Callout._spotPoiCache or {}
Callout._spotPoiOrder = Callout._spotPoiOrder or {}

local NOISE_ROOM_NAMES = {
    [""] = true,
    empty = true,
    emptyoutside = true,
    room = true,
    all = true,
    default = true,
    none = true,
    unknown = true,
    other = true,
    generic = true,
    void = true,
    exterior = true,
    outside = true,
    null = true,
    ["nil"] = true,
}

-- Ordered most-specific first so "policestorage" matches before "storage",
-- "barber" and "barn" match before "bar", and "gunstore" before "store".
local POI_PATTERNS = {
    { needle = "gigamart",      label = "GigaMart",          withArticle = "the GigaMart" },
    { needle = "spiffo",        label = "Spiffo's",          withArticle = "Spiffo's", proper = true },
    { needle = "fossoil",       label = "Fossoil",           withArticle = "the Fossoil station" },
    { needle = "gasstation",    label = "gas station",       withArticle = "the gas station" },
    { needle = "policestorage", label = "police station",    withArticle = "the police station" },
    { needle = "police",        label = "police station",    withArticle = "the police station" },
    { needle = "firestation",   label = "firehouse",         withArticle = "the firehouse" },
    { needle = "gunstore",      label = "gun shop",          withArticle = "the gun shop" },
    { needle = "armory",        label = "armory",            withArticle = "the armory" },
    { needle = "pharmacy",      label = "pharmacy",          withArticle = "the pharmacy" },
    { needle = "hospital",      label = "hospital",          withArticle = "the hospital" },
    { needle = "clinic",        label = "clinic",            withArticle = "the clinic" },
    { needle = "medical",       label = "clinic",            withArticle = "the clinic" },
    { needle = "supermarket",   label = "supermarket",       withArticle = "the supermarket" },
    { needle = "grocery",       label = "grocery store",     withArticle = "the grocery store" },
    { needle = "hardware",      label = "hardware store",    withArticle = "the hardware store" },
    { needle = "storageunits",  label = "storage units",     withArticle = "the storage units" },
    { needle = "selfstorage",   label = "storage units",     withArticle = "the storage units" },
    { needle = "warehouse",     label = "warehouse",         withArticle = "the warehouse" },
    { needle = "school",        label = "school",            withArticle = "the school" },
    { needle = "church",        label = "church",            withArticle = "the church" },
    { needle = "motel",         label = "motel",             withArticle = "the motel" },
    { needle = "hotel",         label = "hotel",             withArticle = "the hotel" },
    { needle = "tavern",        label = "tavern",            withArticle = "the tavern" },
    { needle = "barber",        label = "barbershop",        withArticle = "the barbershop" },
    { needle = "barn",          label = "barn",              withArticle = "the barn" },
    { needle = "diner",         label = "diner",             withArticle = "the diner" },
    { needle = "restaurant",    label = "restaurant",        withArticle = "the restaurant" },
    { needle = "bakery",        label = "bakery",            withArticle = "the bakery" },
    { needle = "bookstore",     label = "bookstore",         withArticle = "the bookstore" },
    { needle = "bookshop",      label = "bookshop",          withArticle = "the bookshop" },
    { needle = "library",       label = "library",           withArticle = "the library" },
    { needle = "postoffice",    label = "post office",       withArticle = "the post office" },
    { needle = "bank",          label = "bank",              withArticle = "the bank" },
    { needle = "mechanic",      label = "auto shop",         withArticle = "the auto shop" },
    { needle = "autoshop",      label = "auto shop",         withArticle = "the auto shop" },
    { needle = "laundromat",    label = "laundromat",        withArticle = "the laundromat" },
    { needle = "pawn",          label = "pawn shop",         withArticle = "the pawn shop" },
    { needle = "liquor",        label = "liquor store",      withArticle = "the liquor store" },
    { needle = "clothing",      label = "clothing store",    withArticle = "the clothing store" },
    { needle = "electronics",   label = "electronics store", withArticle = "the electronics store" },
    { needle = "courthouse",    label = "courthouse",        withArticle = "the courthouse" },
    { needle = "prison",        label = "prison",            withArticle = "the prison" },
    { needle = "jail",          label = "jail",              withArticle = "the jail" },
    { needle = "military",      label = "military compound", withArticle = "the military compound" },
    { needle = "factory",       label = "factory",           withArticle = "the factory" },
    { needle = "logging",       label = "logging camp",      withArticle = "the logging camp" },
    { needle = "farmhouse",     label = "farmhouse",         withArticle = "the farmhouse" },
    { needle = "cinema",        label = "theater",           withArticle = "the theater" },
    { needle = "theatre",       label = "theater",           withArticle = "the theater" },
    { needle = "theater",       label = "theater",           withArticle = "the theater" },
    { needle = "bowling",       label = "bowling alley",     withArticle = "the bowling alley" },
    { needle = "arcade",        label = "arcade",            withArticle = "the arcade" },
    { needle = "butcher",       label = "butcher shop",      withArticle = "the butcher shop" },
    { needle = "surplus",       label = "surplus store",     withArticle = "the surplus store" },
    { needle = "bunker",        label = "bunker",            withArticle = "the bunker" },
    { needle = "hangar",        label = "hangar",            withArticle = "the hangar" },
    { needle = "museum",        label = "museum",            withArticle = "the museum" },
    { needle = "vet",           label = "vet clinic",        withArticle = "the vet clinic", wholeWord = true },
    { needle = "gym",           label = "gym",               withArticle = "the gym", wholeWord = true },
    { needle = "bar",           label = "bar",               withArticle = "the bar", wholeWord = true },
    { needle = "cafe",          label = "cafe",              withArticle = "the cafe", wholeWord = true },
}

local INTERIOR_ROOMS = {
    { needle = "livingroom",  label = "living room" },
    { needle = "diningroom",  label = "dining room" },
    { needle = "bedroom",     label = "bedroom" },
    { needle = "bathroom",    label = "bathroom",      genericSub = true },
    { needle = "restroom",    label = "restroom",      genericSub = true },
    { needle = "washroom",    label = "bathroom",      genericSub = true },
    { needle = "toilet",      label = "bathroom",      genericSub = true },
    { needle = "kitchen",     label = "kitchen" },
    { needle = "laundryroom", label = "laundry room" },
    { needle = "laundry",     label = "laundry room" },
    { needle = "lockerroom",  label = "locker room" },
    { needle = "breakroom",   label = "break room",    genericSub = true },
    { needle = "waitingroom", label = "waiting room",  genericSub = true },
    { needle = "examroom",    label = "exam room" },
    { needle = "recroom",     label = "rec room" },
    { needle = "classroom",   label = "classroom" },
    { needle = "cafeteria",   label = "cafeteria" },
    { needle = "backroom",    label = "back room",     genericSub = true },
    { needle = "stockroom",   label = "stock room",    genericSub = true },
    { needle = "storageroom", label = "storage room",  genericSub = true },
    { needle = "storage",     label = "storage room",  genericSub = true },
    { needle = "closet",      label = "closet",        genericSub = true },
    { needle = "pantry",      label = "pantry",        genericSub = true },
    { needle = "hallway",     label = "hallway",       genericSub = true },
    { needle = "corridor",    label = "hallway",       genericSub = true },
    { needle = "hall",        label = "hallway",       genericSub = true, wholeWord = true },
    { needle = "lobby",       label = "lobby",         genericSub = true },
    { needle = "foyer",       label = "foyer",         genericSub = true },
    { needle = "office",      label = "office",        genericSub = true },
    { needle = "study",       label = "study" },
    { needle = "garage",      label = "garage" },
    { needle = "basement",    label = "basement" },
    { needle = "cellar",      label = "cellar" },
    { needle = "attic",       label = "attic" },
    { needle = "stair",       label = "stairwell",     genericSub = true },
    { needle = "porch",       label = "porch" },
    { needle = "balcony",     label = "balcony" },
    { needle = "shed",        label = "shed" },
    { needle = "greenhouse",  label = "greenhouse" },
}

local COMPOUND_SUFFIXES = {
    "room", "shop", "store", "hall", "house", "station", "dock", "camp", "yard", "tower", "office", "clinic",
}

local LOCAL_POI_PROBES = {
    { 0, 0 },
    { 2, 0 }, { -2, 0 }, { 0, 2 }, { 0, -2 },
    { 5, 0 }, { -5, 0 }, { 0, 5 }, { 0, -5 },
}

local CARDINAL_NEIGHBORS = {
    { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 },
}

local function trim(s)
    if type(s) ~= "string" then return "" end
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function matchesWholeWord(haystack, needle)
    if haystack == needle then return true end
    local padded = " " .. haystack .. " "
    return string.find(padded, " " .. needle .. " ", 1, true) ~= nil
end

local function dynamicHumanize(raw)
    local s = trim(raw)
    if s == "" then return nil end
    -- Strip common internal/modded prefixes before camelCase splitting.
    s = string.gsub(s, "^[Mm][Oo][Dd][_%-]", "")
    s = string.gsub(s, "^[Cc][Uu][Ss][Tt][Oo][Mm][_%-]", "")
    s = string.gsub(s, "^[Rr][Oo][Oo][Mm][_%-]", "")
    s = string.gsub(s, "^[Rr][Mm][_%-]", "")
    -- Split camelCase ("gunShop" -> "gun Shop", "undergroundVault" -> "underground Vault").
    s = string.gsub(s, "([a-z])([A-Z])", "%1 %2")
    s = string.lower(s)
    s = string.gsub(s, "[_%-%.]+", " ")
    -- Strip trailing numeric suffixes ("bedroom2", "bunker 01", "store_3").
    s = string.gsub(s, "%s*%d+$", "")
    s = string.gsub(s, "([a-z])%d+%s", "%1 ")
    s = string.gsub(s, "([a-z])%d+$", "%1")
    s = string.gsub(s, "%s+", " ")
    s = trim(s)
    if s == "" or #s < 2 or NOISE_ROOM_NAMES[s] then return nil end
    -- Separate common glued compound suffixes on single-token modded names (e.g. "baitshop" -> "bait shop").
    if not string.find(s, " ", 1, true) and #s >= 6 then
        for i = 1, #COMPOUND_SUFFIXES do
            local suf = COMPOUND_SUFFIXES[i]
            local slen = #suf
            if #s > slen + 2 and string.sub(s, -slen) == suf then
                s = string.sub(s, 1, #s - slen) .. " " .. suf
                break
            end
        end
    end
    if NOISE_ROOM_NAMES[s] then return nil end
    return s
end

-- Humanizes any vanilla OR modded RoomDef name into structured speech metadata.
function Callout.HumanizeRoomName(rawName)
    if type(rawName) ~= "string" then return nil end
    local trimmed = trim(rawName)
    if trimmed == "" then return nil end
    local lowerSpaced = string.lower(string.gsub(trimmed, "[_%-%.]+", " "))
    lowerSpaced = string.gsub(lowerSpaced, "%s*%d+$", "")
    lowerSpaced = trim(string.gsub(lowerSpaced, "%s+", " "))
    if NOISE_ROOM_NAMES[lowerSpaced] then return nil end
    local compact = string.gsub(lowerSpaced, "%s+", "")
    if NOISE_ROOM_NAMES[compact] then return nil end

    for i = 1, #POI_PATTERNS do
        local p = POI_PATTERNS[i]
        local hit = p.wholeWord
            and matchesWholeWord(lowerSpaced, p.needle)
            or (string.find(compact, p.needle, 1, true) ~= nil)
        if hit then
            return {
                raw = trimmed,
                label = p.label,
                withArticle = p.withArticle,
                isPOI = true,
                proper = p.proper == true,
                isGenericSubroom = false,
            }
        end
    end

    for i = 1, #INTERIOR_ROOMS do
        local r = INTERIOR_ROOMS[i]
        local hit = r.wholeWord
            and matchesWholeWord(lowerSpaced, r.needle)
            or (string.find(compact, r.needle, 1, true) ~= nil)
        if hit then
            return {
                raw = trimmed,
                label = r.label,
                withArticle = "the " .. r.label,
                isPOI = false,
                proper = false,
                isGenericSubroom = r.genericSub == true,
            }
        end
    end

    local dyn = dynamicHumanize(trimmed)
    if not dyn then return nil end
    local isPoiDynamic = string.find(dyn, "store", 1, true) ~= nil
        or string.find(dyn, "shop", 1, true) ~= nil
        or string.find(dyn, "station", 1, true) ~= nil
        or string.find(dyn, "clinic", 1, true) ~= nil
        or string.find(dyn, "market", 1, true) ~= nil
        or string.find(dyn, "camp", 1, true) ~= nil
        or string.find(dyn, "bunker", 1, true) ~= nil
    return {
        raw = trimmed,
        label = dyn,
        withArticle = "the " .. dyn,
        isPOI = isPoiDynamic,
        proper = false,
        isGenericSubroom = false,
        isDynamic = true,
    }
end

local function roomNameFromIsoRoom(room)
    if not room then return nil end
    local def = type(room.getRoomDef) == "function" and room:getRoomDef() or nil
    local raw = (def and type(def.getName) == "function" and def:getName())
        or (type(room.getName) == "function" and room:getName())
        or nil
    if type(raw) == "string" and raw ~= "" then return raw end
    return nil
end

local function poiFromBuilding(building)
    if not building then return nil end
    local def = type(building.getDef) == "function" and building:getDef() or nil
    local rooms = def and type(def.getRooms) == "function" and def:getRooms() or nil
    if not rooms or type(rooms.size) ~= "function" or type(rooms.get) ~= "function" then
        return nil
    end
    local n = math.min(16, tonumber(rooms:size()) or 0)
    for i = 0, n - 1 do
        local r = rooms:get(i)
        local rName = r and type(r.getName) == "function" and r:getName() or nil
        if type(rName) == "string" and rName ~= "" then
            local info = Callout.HumanizeRoomName(rName)
            if info and info.isPOI then return info end
        end
    end
    return nil
end

function Callout.ResolveBuildingPOI(building, x, y, z)
    local fromBld = poiFromBuilding(building)
    if fromBld then return fromBld end
    x, y = tonumber(x), tonumber(y)
    if not x or not y then return nil end
    z = math.floor(tonumber(z) or 0)
    local key = tostring(math.floor(x / 4)) .. ":" .. tostring(math.floor(y / 4)) .. ":" .. tostring(z)
    local cached = Callout._spotPoiCache[key]
    if cached ~= nil then
        return cached ~= false and cached or nil
    end

    local found = nil
    local world = type(getWorld) == "function" and getWorld() or nil
    local meta = world and type(world.getMetaGrid) == "function" and world:getMetaGrid() or nil
    if meta and type(meta.getRoomAt) == "function" then
        for i = 1, #LOCAL_POI_PROBES do
            local ox, oy = LOCAL_POI_PROBES[i][1], LOCAL_POI_PROBES[i][2]
            local ok, room = pcall(meta.getRoomAt, meta, math.floor(x + ox), math.floor(y + oy), z)
            if ok and room and type(room.getName) == "function" then
                local okN, rName = pcall(room.getName, room)
                if okN and type(rName) == "string" and rName ~= "" then
                    local info = Callout.HumanizeRoomName(rName)
                    if info and info.isPOI then
                        found = info
                        break
                    end
                end
            end
        end
    end

    if #Callout._spotPoiOrder >= Callout.MAX_SPOT_POI_CACHE then
        local oldest = table.remove(Callout._spotPoiOrder, 1)
        if oldest then Callout._spotPoiCache[oldest] = nil end
    end
    Callout._spotPoiOrder[#Callout._spotPoiOrder + 1] = key
    Callout._spotPoiCache[key] = found or false
    return found
end

local function portalModifier(info)
    if not info then return nil end
    if info.proper then return info.label end
    return "the " .. info.label
end

local function formatPortalPhrase(portal, isBarricaded, placeInfo, forBreach)
    local prep = forBreach and "on " or "at "
    local p = string.lower(tostring(portal or ""))
    local mod = portalModifier(placeInfo)
    if isBarricaded or p == "barricade" then
        if mod then
            if p == "window" then return prep .. mod .. " barricaded window" end
            if p == "door" then return prep .. mod .. " barricaded door" end
            return prep .. mod .. " barricade"
        end
        if p == "window" then return prep .. "the barricaded window" end
        if p == "door" then return prep .. "the barricaded door" end
        return prep .. "the barricade"
    end
    if p == "window" then
        return mod and (prep .. mod .. " window") or (prep .. "the window")
    end
    if p == "door" then
        return mod and (prep .. mod .. " door") or (prep .. "the door")
    end
    if p == "wall" or p == "fence" then
        return mod and (prep .. mod .. " " .. p) or (prep .. "the " .. p)
    end
    return nil
end

-- Resolves a fine-grained, human-readable tactical spot for (x, y, z) using live
-- IsoGridSquare / IsoBuilding / IsoMetaGrid OR headless fixture opts.
function Callout.ResolveSpot(x, y, z, opts)
    opts = type(opts) == "table" and opts or {}
    x = tonumber(x)
    y = tonumber(y)
    z = math.floor(tonumber(z) or 0)

    local sq = opts.square
    if not sq and x and y and type(getCell) == "function" then
        local cell = getCell()
        if cell and type(cell.getGridSquare) == "function" then
            sq = cell:getGridSquare(math.floor(x), math.floor(y), z)
        end
    end

    local roomObj = sq and type(sq.getRoom) == "function" and sq:getRoom() or nil
    local rawRoom = (type(opts.roomName) == "string" and opts.roomName ~= "" and opts.roomName)
        or roomNameFromIsoRoom(roomObj)
    local isIndoors = opts.isIndoors
    if isIndoors == nil then
        if roomObj ~= nil then
            isIndoors = true
        elseif sq ~= nil then
            isIndoors = false
        end
    end

    -- Adjacent indoor room check when target stands directly outside a door/window/wall.
    if not rawRoom and isIndoors == false and x and y and type(getCell) == "function" then
        local cell = getCell()
        if cell and type(cell.getGridSquare) == "function" then
            local fx, fy = math.floor(x), math.floor(y)
            for i = 1, 4 do
                local off = CARDINAL_NEIGHBORS[i]
                local nsq = cell:getGridSquare(fx + off[1], fy + off[2], z)
                local nroom = nsq and type(nsq.getRoom) == "function" and nsq:getRoom() or nil
                local nraw = roomNameFromIsoRoom(nroom)
                if nraw then
                    rawRoom = nraw
                    if not roomObj then roomObj = nroom end
                    break
                end
            end
        end
    end

    local roomInfo = rawRoom and Callout.HumanizeRoomName(rawRoom) or nil
    local building = opts.building
        or (roomObj and type(roomObj.getBuilding) == "function" and roomObj:getBuilding())
        or (sq and type(sq.getBuilding) == "function" and sq:getBuilding())
        or nil

    local buildingInfo = nil
    if type(opts.buildingName) == "string" and opts.buildingName ~= "" then
        buildingInfo = Callout.HumanizeRoomName(opts.buildingName)
    elseif roomInfo and roomInfo.isPOI then
        buildingInfo = roomInfo
    else
        buildingInfo = Callout.ResolveBuildingPOI(building, x, y, z)
    end

    local portal = opts.portal
    local isBarricaded = opts.isBarricaded == true
    local forBreach = opts.forBreach == true
    local floorPrefix = nil
    if opts.speakerZ ~= nil then
        local dz = z - math.floor(tonumber(opts.speakerZ) or z)
        if dz >= 1 then floorPrefix = "upstairs"
        elseif dz <= -1 then floorPrefix = "downstairs" end
    end

    local primaryPlace = roomInfo or buildingInfo
    local phrase = nil
    if portal and portal ~= "" and portal ~= "outside" then
        phrase = formatPortalPhrase(portal, isBarricaded, primaryPlace, forBreach)
    elseif roomInfo then
        if isIndoors == false then
            phrase = "outside " .. roomInfo.withArticle
        elseif roomInfo.isPOI then
            phrase = "inside " .. roomInfo.withArticle
        elseif buildingInfo and buildingInfo.isPOI and roomInfo.isGenericSubroom
            and buildingInfo.label ~= roomInfo.label
        then
            phrase = "in " .. roomInfo.withArticle .. " at " .. buildingInfo.withArticle
        else
            phrase = "in " .. roomInfo.withArticle
        end
    elseif buildingInfo then
        if isIndoors == false then
            phrase = "outside " .. buildingInfo.withArticle
        else
            phrase = "inside " .. buildingInfo.withArticle
        end
    end

    if floorPrefix then
        if phrase then
            phrase = floorPrefix .. " " .. phrase
        else
            phrase = floorPrefix
        end
    end

    if not phrase and type(opts.relativeBearing) == "string" and opts.relativeBearing ~= "" then
        if isIndoors == false and opts.speakerIndoors == true then
            phrase = "outside, " .. opts.relativeBearing
        else
            phrase = opts.relativeBearing
        end
    end

    return {
        roomRaw = rawRoom,
        roomLabel = roomInfo and roomInfo.label or nil,
        roomWithArticle = roomInfo and roomInfo.withArticle or nil,
        isRoomPOI = roomInfo and roomInfo.isPOI == true or false,
        buildingLabel = buildingInfo and buildingInfo.label or nil,
        buildingWithArticle = buildingInfo and buildingInfo.withArticle or nil,
        isIndoors = isIndoors,
        portal = portal,
        isBarricaded = isBarricaded,
        floorPrefix = floorPrefix,
        phrase = phrase,
    }
end

return Callout
