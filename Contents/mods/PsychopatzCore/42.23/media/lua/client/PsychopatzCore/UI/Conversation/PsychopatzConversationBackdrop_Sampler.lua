-- Role-Based 2.5D Scene Director sampler for PsychopatzConversationBackdrop.
-- Uses PsychopatzConversationBackdrop_Taxonomy for all sprite/flag predicates.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop_Taxonomy"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop_Schema"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop_Props_Mounts"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop_Roofing"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop_Sampler_World"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Conversation = PsychopatzCore.Conversation
local Taxonomy = Conversation.BackdropTaxonomy
local Roofing = Conversation.BackdropRoofing
local SamplerWorld = Conversation.BackdropSamplerWorld
local Sampler = Conversation.BackdropSampler or {}
Conversation.BackdropSampler = Sampler

Sampler.FLOOR_QUAD_STRIDE = 9
Sampler.DEFAULT_RADIUS = 5
Sampler.MAX_FLOOR_QUADS = 240
Sampler.MAX_INSPECT_PER_SQUARE = 12

local function clamp(v, lo, hi)
    local n = tonumber(v) or lo
    return n < lo and lo or (n > hi and hi or n)
end

local function methodVal(obj, name)
    if obj == nil then return nil end
    local fn = obj[name]
    if type(fn) ~= "function" then return nil end
    return fn(obj)
end

local function getTileScale()
    if Core and type(Core.getTileScale) == "function" then
        local s = tonumber(Core.getTileScale())
        if s and s > 0 then return s end
    end
    local c = getCore and getCore() or nil
    if c and type(c.getTileScale) == "function" then
        local s = tonumber(c:getTileScale())
        if s and s > 0 then return s end
    end
    return (Core and tonumber(Core.tileScale)) or 2
end

local function getSquareAt(cell, x, y, z)
    local fn = cell and cell.getGridSquare or nil
    return type(fn) == "function" and fn(cell, x, y, z) or nil
end

local function getWallAt(sq, isNorth)
    local fn = sq and sq.getWall or nil
    return type(fn) == "function" and fn(sq, isNorth) or nil
end

local function getObjectAt(objs, idx)
    local fn = objs and objs.get or nil
    return type(fn) == "function" and fn(objs, idx) or nil
end

local function isKeyIn(list, key)
    for i = 1, #list do if list[i] == key then return true end end
    return false
end

local function resolveSpriteTex(obj, spriteOverride)
    local sprite = spriteOverride or methodVal(obj, "getSprite")
    if not sprite then return nil, nil, 0, 0, 0, 0, 0, nil end
    local dir = methodVal(obj, "getDir")
    if dir == nil and IsoDirections then dir = IsoDirections.N end
    local tex, texFn = nil, sprite.getTextureForCurrentFrame
    if type(texFn) == "function" then tex = texFn(sprite, dir, obj) or texFn(sprite, dir) end
    if not tex and getTexture then
        local name = methodVal(sprite, "getName") or methodVal(obj, "getTextureName")
        if type(name) == "string" and name ~= "" then tex = getTexture(name) end
    end
    if not tex then return nil, sprite, 0, 0, 0, 0, 0, nil end
    local tw, th = tonumber(methodVal(tex, "getWidth")) or 0, tonumber(methodVal(tex, "getHeight")) or 0
    if tw <= 2 or th <= 2 then return nil, sprite, 0, 0, 0, 0, 0, nil end
    local key = tostring(methodVal(sprite, "getName") or methodVal(tex, "getName") or tex)
    return tex, sprite, tw, th,
        tonumber(methodVal(tex, "getOffsetX")) or 0,
        tonumber(methodVal(tex, "getOffsetY")) or 0,
        tonumber(methodVal(tex, "getHeightOrig")) or th, key
end

local function pushAsset(list, keys, tex, tw, th, key, limit, ox, oy, oh, ts, isNorth, sideSign, kind)
    if not tex or #list >= limit or isKeyIn(keys, key) then return false end
    local idx = #list + 1
    list[idx] = {
        tex = tex, tw = tw, th = th, ox = ox or 0, oy = oy or 0, oh = oh or th,
        ts = ts or 2, isNorth = isNorth, sideSign = sideSign or 0, key = key, kind = kind,
    }
    keys[idx] = key
    return true
end

local function pushFenceAsset(snap, tex, tw, th, key, ox, oy, oh, ts, isN, sideSign, isGate, pr)
    if not tex or isKeyIn(snap.fenceKeys, key) then return false end
    local entry = {
        tex = tex, tw = tw, th = th, ox = ox or 0, oy = oy or 0, oh = oh or th,
        ts = ts or 2, isNorth = isN, sideSign = sideSign or 0, key = key,
        kind = Taxonomy.ClassifyFenceStyle(key, pr), heightRatio = Taxonomy.ComputeFenceHeightRatio(th, oh, key), isGate = (isGate == true),
    }
    if (not isGate) and #snap.fences >= 1 and snap.fences[1].isGate == true then
        if #snap.fences < 2 then snap.fences[2], snap.fenceKeys[2] = snap.fences[1], snap.fenceKeys[1] end
        snap.fences[1], snap.fenceKeys[1] = entry, key
        return true
    end
    if #snap.fences >= 2 then return false end
    local idx = #snap.fences + 1
    snap.fences[idx], snap.fenceKeys[idx] = entry, key
    return true
end

local function pushFloor(snap, obj, ts, spriteOverride)
    if #snap.floors >= 2 then return end
    local tex, sp, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, spriteOverride)
    if not tex then return end
    local pr = sp and methodVal(sp, "getProperties") or nil
    if Taxonomy.IsWaterLike(pr, key) or Taxonomy.IsInvalidFloorTile(tw, th, ts, key) or isKeyIn(snap.floorKeys, key) then return end
    local idx = #snap.floors + 1
    local entry = { tex = tex, tw = tw, th = th, ox = ox, oy = oy, oh = oh, ts = ts, key = key }
    local isSolidFloors = string.lower(key or ""):find("floors_", 1, true) == 1
    if isSolidFloors and #snap.floors >= 1 and string.lower(snap.floorKeys[1] or ""):find("blends_", 1, true) == 1 then
        snap.floors[2], snap.floorKeys[2] = snap.floors[1], snap.floorKeys[1]
        snap.floors[1], snap.floorKeys[1] = entry, key
    else
        snap.floors[idx], snap.floorKeys[idx] = entry, key
    end
end

local function recordWater(snap, tex, tw, th, ox, oy, oh, ts, key, rx, ry)
    local dist = math.sqrt(rx * rx + ry * ry)
    local rel = rx - ry
    if rel < 0 then snap.waterLeft = (snap.waterLeft or 0) + 1
    elseif rel > 0 then snap.waterRight = (snap.waterRight or 0) + 1 end
    if not snap.hasWater then
        snap.hasWater, snap.waterDist, snap.waterCount = true, dist, 1
        snap.waterAsset = { tex = tex, tw = tw, th = th, ox = ox, oy = oy, oh = oh, ts = ts, key = key }
    else
        if dist < snap.waterDist then snap.waterDist = dist end
        snap.waterCount = snap.waterCount + 1
    end
end

local function pushMountProp(list, keys, kind, key, sideSign, elevRatio, limit)
    if not kind or #list >= limit or isKeyIn(keys, key) then return false end
    local idx = #list + 1
    list[idx] = { kind = kind, key = key, sideSign = sideSign or 0, elevRatio = elevRatio or 0.5 }
    keys[idx] = key
    return true
end

local function recordHedge(snap, isTall, isSnow)
    snap.hasHedge = true
    if isTall then snap.hedgeTall = true end
    if isSnow then snap.hedgeSnow = true end
end

Sampler.Internal = {
    methodVal = methodVal,
    getSquareAt = getSquareAt,
    getWallAt = getWallAt,
    getObjectAt = getObjectAt,
    isKeyIn = isKeyIn,
    resolveSpriteTex = resolveSpriteTex,
    pushAsset = pushAsset,
    pushFenceAsset = pushFenceAsset,
    pushFloor = pushFloor,
    recordWater = recordWater,
    pushMountProp = pushMountProp,
    recordHedge = recordHedge,
}

require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop_Sampler_Objects"

function Sampler.ResolveAnchorSquare(anchor, spec, envSvc)
    local sceneAnchor = type(spec) == "table" and spec.sceneAnchor or nil
    if type(sceneAnchor) == "table" and tonumber(sceneAnchor.x) and tonumber(sceneAnchor.y) then
        local cell = getCell and getCell() or nil
        local sq = getSquareAt(cell, math.floor(tonumber(sceneAnchor.x)), math.floor(tonumber(sceneAnchor.y)), math.floor(tonumber(sceneAnchor.z) or 0))
        if sq then return sq, cell, false end
    elseif sceneAnchor ~= nil then
        local sq = methodVal(sceneAnchor, "getCurrentSquare") or methodVal(sceneAnchor, "getSquare")
        if sq then return sq, methodVal(sceneAnchor, "getCell") or (getCell and getCell() or nil), false end
    end
    local npc = anchor or (type(spec) == "table" and spec.character) or nil
    if npc ~= nil then
        if type(npc) == "table" and tonumber(npc.x) and tonumber(npc.y) then
            local cell = getCell and getCell() or nil
            local sq = getSquareAt(cell, math.floor(tonumber(npc.x)), math.floor(tonumber(npc.y)), math.floor(tonumber(npc.z) or 0))
            if sq then return sq, cell, false end
        else
            local sq = methodVal(npc, "getCurrentSquare") or methodVal(npc, "getSquare")
            if sq then return sq, methodVal(npc, "getCell") or (getCell and getCell() or nil), true end
        end
    end
    local player = (envSvc and type(envSvc.GetLocalPlayer) == "function") and envSvc.GetLocalPlayer() or nil
    if player then
        local sq = methodVal(player, "getCurrentSquare") or methodVal(player, "getSquare")
        if sq then return sq, methodVal(player, "getCell") or (getCell and getCell() or nil), false end
    end
    return nil, nil, false
end

local function readAnchorLight(anchorSq, isNight)
    local fn = anchorSq and anchorSq.getLightInfo or nil
    local info = type(fn) == "function" and fn(anchorSq, 0) or nil
    if info then
        local lr, lg, lb = tonumber(methodVal(info, "getR")), tonumber(methodVal(info, "getG")), tonumber(methodVal(info, "getB"))
        if lr and lg and lb then
            return clamp(0.42 + lr * 0.58, 0.42, 1.0), clamp(0.42 + lg * 0.58, 0.42, 1.0), clamp(0.46 + lb * 0.54, 0.46, 1.0)
        end
    end
    return isNight and 0.50 or 0.94, isNight and 0.52 or 0.94, isNight and 0.60 or 0.96
end

local function classifyRole(snap)
    if snap.indoors then
        local rn = string.lower(snap.roomName or "")
        if rn:find("substation", 1, true) or rn:find("garage", 1, true) or rn:find("warehouse", 1, true)
            or rn:find("factory", 1, true) or rn:find("storage", 1, true) or rn:find("workshop", 1, true)
            or rn:find("boiler", 1, true) or rn:find("shed", 1, true) or rn:find("basement", 1, true)
        then return "utility" end
        if rn:find("diner", 1, true) or rn:find("store", 1, true) or rn:find("shop", 1, true)
            or rn:find("bar", 1, true) or rn:find("cafe", 1, true) or rn:find("office", 1, true)
            or rn:find("clinic", 1, true) or rn:find("hospital", 1, true) or rn:find("bank", 1, true)
        then return "commercial" end
        if rn:find("kitchen", 1, true) or rn:find("bed", 1, true) or rn:find("living", 1, true)
            or rn:find("dining", 1, true) or rn:find("bath", 1, true) or rn:find("hall", 1, true)
        then return "residential" end
        return "shelter"
    end
    if snap.hasWater and snap.seenWallCount == 0 then return "shoreline" end
    local fk = string.lower(snap.floorKeys[1] or "")
    local paved = fk:find("street", 1, true) or fk:find("asphalt", 1, true)
        or fk:find("road", 1, true) or fk:find("concrete", 1, true) or fk:find("pavement", 1, true)
    if paved then return (snap.seenWallCount > 0) and "street" or "road" end
    if snap.seenTreeCount >= 3 and snap.seenWallCount <= 2 then return "forest" end
    if snap.seenWallCount > 0 then return "suburban" end
    return "open_field"
end

local function buildFloorCorridor(snap)
    snap.floorQuadCount = 0
    local primary = snap.floors[1]
    if not primary then return end
    local secondary = snap.floors[2] or primary
    local centerHalf = (snap.role == "street" or snap.role == "road") and 1 or (snap.indoors and 9 or 2)
    local s = 1.20
    for ry = 10, -1, -1 do
        for rx = -9, 9 do
            local f = (math.abs(rx) <= centerHalf) and primary or secondary
            local c = snap.floorQuadCount
            if c < Sampler.MAX_FLOOR_QUADS then
                local b, q = c * Sampler.FLOOR_QUAD_STRIDE, snap.floorQuads
                local cx, cy = rx + 0.5, ry + 0.5
                q[b + 1] = f.tex
                q[b + 2], q[b + 3], q[b + 4], q[b + 5], q[b + 6], q[b + 7], q[b + 8], q[b + 9] = cx - s, cy, cx, cy - s, cx + s, cy, cx, cy + s
                snap.floorQuadCount = c + 1
            end
        end
    end
end

function Sampler.NewSnapshot()
    return {
        anchorX = 0, anchorY = 0, anchorZ = 0, indoors = false, roomName = nil, role = "open_field",
        lightR = 0.92, lightG = 0.92, lightB = 0.94,
        floors = {}, floorKeys = {}, walls = {}, wallKeys = {},
        exteriorWalls = {}, extWallKeys = {}, exteriorWindows = {}, extWinKeys = {}, exteriorDoors = {}, extDoorKeys = {},
        windows = {}, windowKeys = {}, doors = {}, doorKeys = {}, fences = {}, fenceKeys = {},
        poles = {}, poleKeys = {}, groundDecor = {}, groundDecorKeys = {}, wallArt = {}, wallArtKeys = {},
        trees = {}, treeKeys = {}, foliage = {}, foliageKeys = {}, props = {}, propKeys = {},
        surfaceProps = {}, surfacePropKeys = {}, wallMounts = {}, wallMountKeys = {}, upperCabs = {}, upperCabKeys = {},
        hasCurtains = false, hasFarTrees = false, farTreeCount = 0, hasFarBuildings = false, hasFarTower = false,
        hasPower = nil, hasVehicle = false, vehicleKind = "car", vehicleSide = 1, vehicleR = 0.56, vehicleG = 0.22, vehicleB = 0.20,
        building = { archType = "house", stories = 1, roofKey = nil, hasChimney = false, hasRoofVisible = true, footprintW = 0, footprintH = 0, roomsStr = "", probedCount = 0 },
        hasWater = false, waterAsset = nil, waterDist = 99, waterLeft = 0, waterRight = 0, waterSide = 0, waterCount = 0,
        hasHedge = false, hedgeTall = false, hedgeSnow = false, hasGarage = false, hasStairs = false, stairsSide = -1,
        hasCounter = false, counterStyle = "wood", hasAmbientLight = false, ambientLightKind = nil, ambientLightSide = -1,
        buildingSideSum = 0, buildingSide = 0, buildingWallHits = 0,
        seenWallCount = 0, seenTreeCount = 0, floorQuads = {}, floorQuadCount = 0, hasAnyAsset = false,
    }
end

local function cmpPropHeightDesc(a, b)
    local ha, hb = a.heightRatio or 0.5, b.heightRatio or 0.5
    if math.abs(ha - hb) > 0.08 then return ha > hb end
    return (a.dist or 9) < (b.dist or 9)
end

local function sortByHeightBackToFront(list)
    if not list or #list < 2 then return end
    PC_Util.sort(list, cmpPropHeightDesc)
end

local function clearList(a, b)
    for i = #a, 1, -1 do a[i] = nil end
    for i = #b, 1, -1 do b[i] = nil end
end

function Sampler.SamplePatch(anchorSq, cell, radius, _, _, reuseSnap, isNight)
    if not anchorSq then return nil end
    local snap = (type(reuseSnap) == "table") and reuseSnap or Sampler.NewSnapshot()
    local r = math.max(3, math.min(6, math.floor(tonumber(radius) or Sampler.DEFAULT_RADIUS)))
    local ax = math.floor(tonumber(methodVal(anchorSq, "getX")) or 0)
    local ay = math.floor(tonumber(methodVal(anchorSq, "getY")) or 0)
    local az = math.floor(tonumber(methodVal(anchorSq, "getZ")) or 0)
    local indoors = (methodVal(anchorSq, "isOutside") == false)
    local anchorRoom = methodVal(anchorSq, "getRoom")
    local roomName = anchorRoom and methodVal(anchorRoom, "getName") or nil
    snap.anchorX, snap.anchorY, snap.anchorZ = ax, ay, az
    snap.indoors, snap.roomName = indoors, roomName and tostring(roomName) or nil
    snap.lightR, snap.lightG, snap.lightB = readAnchorLight(anchorSq, isNight == true)
    snap.seenWallCount, snap.seenTreeCount = 0, 0
    snap.hasWater, snap.waterAsset, snap.waterDist, snap.waterLeft, snap.waterRight, snap.waterSide, snap.waterCount = false, nil, 99, 0, 0, 0, 0
    snap.hasHedge, snap.hedgeTall, snap.hedgeSnow, snap.hasGarage, snap.hasStairs, snap.stairsSide = false, false, false, false, false, -1
    snap.hasCounter, snap.counterStyle = false, "wood"
    snap.hasAmbientLight, snap.ambientLightKind, snap.ambientLightSide = false, nil, -1
    snap.buildingSideSum, snap.buildingSide, snap.buildingWallHits = 0, 0, 0
    clearList(snap.floors, snap.floorKeys); clearList(snap.walls, snap.wallKeys)
    clearList(snap.exteriorWalls, snap.extWallKeys); clearList(snap.exteriorWindows, snap.extWinKeys); clearList(snap.exteriorDoors, snap.extDoorKeys)
    clearList(snap.windows, snap.windowKeys); clearList(snap.doors, snap.doorKeys)
    clearList(snap.fences, snap.fenceKeys); clearList(snap.poles, snap.poleKeys); clearList(snap.groundDecor, snap.groundDecorKeys)
    clearList(snap.wallArt, snap.wallArtKeys)
    clearList(snap.trees, snap.treeKeys); clearList(snap.foliage, snap.foliageKeys); clearList(snap.props, snap.propKeys)
    clearList(snap.surfaceProps, snap.surfacePropKeys); clearList(snap.wallMounts, snap.wallMountKeys); clearList(snap.upperCabs, snap.upperCabKeys)
    snap.hasCurtains, snap.hasFarTrees, snap.farTreeCount, snap.hasFarBuildings, snap.hasFarTower = false, false, 0, false, false
    snap.hasPower = SamplerWorld.ProbeElectricity(anchorSq)
    snap.hasVehicle = false
    local b = snap.building
    b.archType, b.stories, b.roofKey, b.hasChimney, b.hasRoofVisible, b.footprintW, b.footprintH, b.roomsStr, b.probedCount = "house", 1, nil, false, true, 0, 0, "", 0

    local ts = getTileScale()
    local sampleSquare = Sampler.Internal.sampleSquare
    sampleSquare(snap, anchorSq, 0, 0, indoors, anchorRoom, ts, cell)
    if cell then
        for ry = -r, r do
            for rx = -r, r do
                if rx ~= 0 or ry ~= 0 then
                    local sq = getSquareAt(cell, ax + rx, ay + ry, az)
                    if sq then sampleSquare(snap, sq, rx, ry, indoors, anchorRoom, ts, cell) end
                end
            end
        end
    end
    if snap.waterCount > 0 then
        local wl, wr = snap.waterLeft or 0, snap.waterRight or 0
        local totalSides = wl + wr
        if totalSides == 0 or (wl > 0 and wr > 0 and math.max(wl, wr) < totalSides * 0.80) or snap.waterCount >= 14 then
            snap.waterSide = 0
        elseif wl > wr then snap.waterSide = -1
        else snap.waterSide = 1 end
    end
    if snap.buildingWallHits > 0 then snap.buildingSide = (snap.buildingSideSum < 0) and -1 or 1 end
    SamplerWorld.SampleFarRing(snap, cell, ax, ay, az, indoors)
    snap.building.archType = Roofing.ClassifyArchType(snap.building.roomsStr ~= "" and snap.building.roomsStr or snap.roomName, snap.hasGarage, snap.extWallKeys[1])
    snap.role = classifyRole(snap)
    sortByHeightBackToFront(snap.props)
    buildFloorCorridor(snap)
    snap.hasAnyAsset = (#snap.floors > 0) or (#snap.walls > 0) or (#snap.exteriorWalls > 0)
        or (#snap.fences > 0) or (#snap.poles > 0) or (#snap.groundDecor > 0) or (#snap.wallArt > 0)
        or (#snap.upperCabs > 0) or (#snap.wallMounts > 0) or (#snap.surfaceProps > 0)
        or snap.hasHedge or snap.hasCounter or snap.hasStairs or (#snap.trees > 0) or (#snap.foliage > 0) or (#snap.props > 0) or snap.hasWater
    return snap
end

return Sampler
