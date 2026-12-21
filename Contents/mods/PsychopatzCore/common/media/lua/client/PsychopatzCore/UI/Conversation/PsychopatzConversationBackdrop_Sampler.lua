-- Role-Based 2.5D Scene Director sampler for PsychopatzConversationBackdrop.
-- Uses PsychopatzConversationBackdrop_Taxonomy for all sprite/flag predicates.
-- Strict rules (zero hallucinations, zero duplicates, zero zig-zag walls):
--   1. Strict interior/exterior isolation for floors & props; outdoors may read
--      ONLY exterior boundary wall/window/door sprites from adjacent buildings.
--   2. Reject WallNW corner/double-face sprites; infer WallN vs WallW from real ox.
--   3. Split openings into windows vs doors; separate grass/bushes into foliage.
--   4. Detect water tiles & indoor ambient light props (lamp/tv/fire).
--   5. Deduplicate every prop/tree/foliage by key + preserve ox/oy/oh baselines.

require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop_Taxonomy"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop_Schema"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop_Props_Mounts"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop_Roofing"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = PsychopatzCore.Conversation or {}

local Conversation = PsychopatzCore.Conversation
local Taxonomy = Conversation.BackdropTaxonomy
local Schema = Conversation.BackdropSchema
local Mounts = Conversation.BackdropPropsMounts
local Roofing = Conversation.BackdropRoofing
local Sampler = Conversation.BackdropSampler or {}
Conversation.BackdropSampler = Sampler

Sampler.FLOOR_QUAD_STRIDE = 9 -- [tex, x1,y1, x2,y2, x3,y3, x4,y4]
Sampler.DEFAULT_RADIUS = 5
Sampler.MAX_FLOOR_QUADS = 180
Sampler.MAX_INSPECT_PER_SQUARE = 12

local hasFlag, hasAnyFlag = Taxonomy.HasFlag, Taxonomy.HasAnyFlag
local function clamp(v, lo, hi) local n = tonumber(v) or lo; return n < lo and lo or (n > hi and hi or n) end
local function methodVal(obj, name)
    if obj == nil then return nil end
    local fn = obj[name]
    if type(fn) ~= "function" then return nil end
    return fn(obj)
end
local function getTileScale()
    if Core and type(Core.getTileScale) == "function" then
        local s = tonumber(Core.getTileScale()); if s and s > 0 then return s end
    end
    local c = getCore and getCore() or nil
    if c and type(c.getTileScale) == "function" then
        local s = tonumber(c:getTileScale()); if s and s > 0 then return s end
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

local function getPropStr(pr, name)
    local fn = pr and pr.get or nil
    if type(fn) ~= "function" then return nil end
    local v = fn(pr, name)
    if type(v) == "string" and v ~= "" then return v end
    return nil
end

local function hasPropKey(pr, name)
    if not pr then return false end
    local fn = pr.has
    if type(fn) == "function" and fn(pr, name) == true then return true end
    return getPropStr(pr, name) ~= nil
end

local function splitSpriteSheetAndIndex(name)
    if type(name) ~= "string" then return nil, nil end
    local pref, num = name:match("^(.*_)(%d+)$")
    if pref and num then return pref, tonumber(num) end
    return nil, nil
end

local function hasAdjacentMultiTileSibling(cell, sq, spName, pr)
    if not cell or not sq or not pr then return false end
    local pref, idx = splitSpriteSheetAndIndex(spName)
    if not pref or idx == nil then return false end
    local gName, cName = getPropStr(pr, "GroupName"), getPropStr(pr, "CustomName")
    if not gName and not cName then return false end
    local facing = getPropStr(pr, "Facing")
    local sx, sy, sz = tonumber(methodVal(sq, "getX")) or 0, tonumber(methodVal(sq, "getY")) or 0, tonumber(methodVal(sq, "getZ")) or 0
    local oxs, oys = { -1, 1, 0, 0 }, { 0, 0, -1, 1 }
    for d = 1, 4 do
        local nsq = getSquareAt(cell, sx + oxs[d], sy + oys[d], sz)
        if nsq then
            local objs = methodVal(nsq, "getObjects")
            local n = math.min(tonumber(methodVal(objs, "size")) or 0, Sampler.MAX_INSPECT_PER_SQUARE)
            for i = 0, n - 1 do
                local nObj = getObjectAt(objs, i)
                local nSp = nObj and methodVal(nObj, "getSprite") or nil
                local nName = nSp and methodVal(nSp, "getName") or nil
                if nName and nName ~= spName then
                    local nPref, nIdx = splitSpriteSheetAndIndex(nName)
                    if nPref == pref and nIdx ~= nil and math.abs(nIdx - idx) <= 3 then
                        local nPr = methodVal(nSp, "getProperties")
                        if nPr and getPropStr(nPr, "GroupName") == gName
                            and getPropStr(nPr, "CustomName") == cName
                            and getPropStr(nPr, "Facing") == facing
                        then return true end
                    end
                end
            end
        end
    end
    return false
end

local function tryMultiTileHeroSig(sp, pr, spName, key)
    -- For recognized vanilla multi-tile objects (park benches, sofas, beds, picnic tables, pews, dumpsters),
    -- emit ONCE per logical signature instead of dropping every half!
    local heroKind = Taxonomy.ClassifyHeroProp(key or spName, pr)
    if not heroKind then return nil, nil end
    local grid = sp and type(sp.getSpriteGrid) == "function" and sp:getSpriteGrid() or nil
    if grid ~= nil then
        local gw = tonumber(methodVal(grid, "getWidth")) or 1
        local gh = tonumber(methodVal(grid, "getHeight")) or 1
        local span = math.max(1, math.min(3, math.max(gw, gh)))
        return "grid:" .. heroKind .. ":" .. tostring(getPropStr(pr, "Facing") or ""), span
    end
    local gn, cn = getPropStr(pr, "GroupName"), getPropStr(pr, "CustomName")
    if gn or cn then
        return "mt:" .. heroKind .. ":" .. tostring(gn or "") .. ":" .. tostring(cn or "") .. ":" .. tostring(getPropStr(pr, "Facing") or ""), 2
    end
    return "mt:" .. heroKind .. ":" .. tostring(spName or ""), 2
end

local function isMultiTilePart(sp, pr, cell, sq, spName)
    if sp and type(sp.getSpriteGrid) == "function" and sp:getSpriteGrid() ~= nil then return true end
    if hasPropKey(pr, "IsGridExtensionTile") or hasPropKey(pr, "SpriteGridPos")
        or hasPropKey(pr, "MultiTile") or hasPropKey(pr, "IsMultiTile") or hasPropKey(pr, "SpriteGrid")
    then return true end
    return hasAdjacentMultiTileSibling(cell, sq, spName, pr)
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

local sampleOpening

local function pushMountProp(list, keys, kind, key, sideSign, elevRatio, limit)
    if not kind or #list >= limit or isKeyIn(keys, key) then return false end
    local idx = #list + 1
    list[idx] = { kind = kind, key = key, sideSign = sideSign or 0, elevRatio = elevRatio or 0.5 }
    keys[idx] = key
    return true
end

local function probeBuildingProfile(snap, sq, cell, ax, ay, az)
    local b = snap.building
    if not b then return end
    if b.probedCount >= Schema.BUDGET.maxBoundaryProbes then return end
    b.probedCount = b.probedCount + 1
    if b.footprintW == 0 then
        local def = methodVal(sq, "getBuildingDef")
        if def then
            b.footprintW = tonumber(methodVal(def, "getW")) or 0
            b.footprintH = tonumber(methodVal(def, "getH")) or 0
            local rooms = methodVal(def, "getRooms")
            local rCount = math.min(tonumber(methodVal(rooms, "size")) or 0, 8)
            local rStr = ""
            for ri = 0, rCount - 1 do
                local rm = getObjectAt(rooms, ri)
                local rn = rm and methodVal(rm, "getName") or nil
                if type(rn) == "string" and rn ~= "" then rStr = rStr .. " " .. rn end
            end
            b.roomsStr = rStr
            if string.lower(rStr):find("fireplace", 1, true) or string.lower(rStr):find("living", 1, true) then b.hasChimney = true end
        end
    end
    -- Vertical story & roof probe ONLY on <= 4 boundary columns (max 8 extra square reads!).
    local sx = math.floor(tonumber(methodVal(sq, "getX")) or ax)
    local sy = math.floor(tonumber(methodVal(sq, "getY")) or ay)
    if cell then
        for dz = 1, 2 do
            local upSq = getSquareAt(cell, sx, sy, az + dz)
            if upSq then
                local upWall = getWallAt(upSq, true) or getWallAt(upSq, false)
                if upWall and dz == 1 then b.stories = 2 end
                local upFloor = methodVal(upSq, "getFloor")
                if upFloor and not b.roofKey then
                    local upSp = methodVal(upFloor, "getSprite")
                    local upName = upSp and tostring(methodVal(upSp, "getName") or "") or ""
                    local ln = string.lower(upName)
                    if ln:find("roof", 1, true) then b.roofKey = upName end
                end
            end
        end
    end
end

local function sampleBuildingBoundary(snap, sq, indoors, sideSign, ts, cell, ax, ay, az)
    if indoors then return end
    probeBuildingProfile(snap, sq, cell, ax, ay, az)
    local wN, wW = getWallAt(sq, true), getWallAt(sq, false)
    for side = 1, 2 do
        local w = (side == 1) and wN or wW
        if w then
            local tex, sp, tw, th, ox, oy, oh, key = resolveSpriteTex(w)
            local pr = sp and methodVal(sp, "getProperties") or nil
            if tex and not hasAnyFlag(pr, Taxonomy.EXCLUDED_OVERLAY_FLAGS) then
                if Taxonomy.IsCleanSingleFaceWall(pr, tw, th, ts, key) and not Taxonomy.IsSmallSignOrSliver(tw, th, key) then
                    pushAsset(snap.exteriorWalls, snap.extWallKeys, tex, tw, th, key, 2, ox, oy, oh, ts, Taxonomy.InferWallIsNorth(ox, tw, ts, pr), sideSign, "extWall")
                end
                snap.seenWallCount = snap.seenWallCount + 1
                snap.buildingSideSum = snap.buildingSideSum + sideSign
                snap.buildingWallHits = snap.buildingWallHits + 1
            end
        end
    end
    local objs = methodVal(sq, "getObjects")
    local count = math.min(tonumber(methodVal(objs, "size")) or 0, Sampler.MAX_INSPECT_PER_SQUARE)
    for i = 0, count - 1 do
        local obj = getObjectAt(objs, i)
        if obj and obj ~= wN and obj ~= wW then
            local sp = methodVal(obj, "getSprite")
            local pr = sp and methodVal(sp, "getProperties") or nil
            if not hasAnyFlag(pr, Taxonomy.EXCLUDED_OVERLAY_FLAGS) then
                local objName = methodVal(obj, "getObjectName")
                if sampleOpening(snap, obj, sp, pr, ts, sideSign, true, objName) then
                    -- Caught exterior windows/doors.
                elseif hasAnyFlag(pr, Taxonomy.WALL_FLAGS) then
                    local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
                    if tex and Taxonomy.IsCleanSingleFaceWall(pr, tw, th, ts, key) and not Taxonomy.IsSmallSignOrSliver(tw, th, key) then
                        pushAsset(snap.exteriorWalls, snap.extWallKeys, tex, tw, th, key, 2, ox, oy, oh, ts, Taxonomy.InferWallIsNorth(ox, tw, ts), sideSign, "extWall")
                    end
                    snap.seenWallCount = snap.seenWallCount + 1
                    snap.buildingSideSum = snap.buildingSideSum + sideSign
                    snap.buildingWallHits = snap.buildingWallHits + 1
                end
            end
        end
    end
end

sampleOpening = function(snap, obj, sp, pr, ts, sideSign, isExt, objName)
    local spName = string.lower(sp and tostring(methodVal(sp, "getName") or "") or "")
    if spName:find("doors_frames", 1, true) then return true end
    local isWin = (objName == "Window") or hasAnyFlag(pr, Taxonomy.WINDOW_FLAGS) or (spName:find("fixtures_windows_", 1, true) ~= nil)
    local isDoor = (not isWin) and ((objName == "Door") or hasAnyFlag(pr, Taxonomy.DOOR_FLAGS) or (spName:find("fixtures_doors_", 1, true) ~= nil))
    if not isWin and not isDoor then return false end
    local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
    if tex and tw <= 42 * ts and not Taxonomy.IsSmallSignOrSliver(tw, th, key) then
        local isN = Taxonomy.InferWallIsNorth(ox, tw, ts)
        if isWin then
            if isExt then pushAsset(snap.exteriorWindows, snap.extWinKeys, tex, tw, th, key, 2, ox, oy, oh, ts, isN, sideSign, "window")
            else pushAsset(snap.windows, snap.windowKeys, tex, tw, th, key, 2, ox, oy, oh, ts, isN, sideSign, "window") end
        else
            local style = Taxonomy.ClassifyDoorStyle(key)
            if style == "gate" then
                if isExt then pushFenceAsset(snap, tex, tw, th, key, ox, oy, oh, ts, isN, sideSign, true, pr) end
            elseif isExt then
                if style == "garage" then snap.hasGarage = true end
                pushAsset(snap.exteriorDoors, snap.extDoorKeys, tex, tw, th, key, 1, ox, oy, oh, ts, isN, sideSign, style)
            else
                pushAsset(snap.doors, snap.doorKeys, tex, tw, th, key, 2, ox, oy, oh, ts, isN, sideSign, style)
            end
        end
    end
    return true
end

local function recordHedge(snap, isTall, isSnow)
    snap.hasHedge = true
    if isTall then snap.hedgeTall = true end
    if isSnow then snap.hedgeSnow = true end
end

local function sampleSquare(snap, sq, rx, ry, indoors, anchorRoom, ts, cell)
    local sideSign = ((rx - ry) < 0) and -1 or 1
    local sqIndoors = (methodVal(sq, "isOutside") == false)
    if sqIndoors ~= indoors then
        if not indoors and sqIndoors then sampleBuildingBoundary(snap, sq, indoors, sideSign, ts, cell, snap.anchorX, snap.anchorY, snap.anchorZ) end
        return
    end
    if indoors and anchorRoom ~= nil and methodVal(sq, "getRoom") ~= anchorRoom then return end

    local floorObj = methodVal(sq, "getFloor")
    if floorObj then
        local fTex, fSp, ftw, fth, fox, foy, foh, fKey = resolveSpriteTex(floorObj)
        local fpr = fSp and methodVal(fSp, "getProperties") or nil
        if fTex and not indoors and Taxonomy.IsWaterLike(fpr, fKey) then
            recordWater(snap, fTex, ftw, fth, fox, foy, foh, ts, fKey, rx, ry, sideSign)
        else
            pushFloor(snap, floorObj, ts, fSp)
        end
    end

    local wN, wW = getWallAt(sq, true), getWallAt(sq, false)
    for side = 1, 2 do
        local w = (side == 1) and wN or wW
        if w then
            local tex, sp, tw, th, ox, oy, oh, key = resolveSpriteTex(w)
            local pr = sp and methodVal(sp, "getProperties") or nil
            if tex and not hasAnyFlag(pr, Taxonomy.EXCLUDED_OVERLAY_FLAGS) and not (indoors and hasFlag(pr, "WallSE")) then
                if Taxonomy.IsCleanSingleFaceWall(pr, tw, th, ts, key) and not Taxonomy.IsSmallSignOrSliver(tw, th, key) then
                    pushAsset(snap.walls, snap.wallKeys, tex, tw, th, key, 2, ox, oy, oh, ts, Taxonomy.InferWallIsNorth(ox, tw, ts, pr), sideSign, "wall")
                end
                snap.seenWallCount = snap.seenWallCount + 1
            end
        end
    end

    local treeObj = (not indoors) and methodVal(sq, "getTree") or nil
    if treeObj then
        local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(treeObj)
        if tex and th >= 64 then
            pushAsset(snap.trees, snap.treeKeys, tex, tw, th, key, 6, ox, oy, oh, ts, true, sideSign, "tree")
            snap.seenTreeCount = snap.seenTreeCount + 1
        end
    end

    local objs = methodVal(sq, "getObjects")
    local count = math.min(tonumber(methodVal(objs, "size")) or 0, Sampler.MAX_INSPECT_PER_SQUARE)
    local minPropH = math.floor(28 * (ts * 0.5))
    for i = 0, count - 1 do
        local obj = getObjectAt(objs, i)
        if obj and obj ~= floorObj and obj ~= wN and obj ~= wW and obj ~= treeObj then
            local name = methodVal(obj, "getObjectName")
            if not Taxonomy.TRANSIENT_NAMES[name] then
                local sp = methodVal(obj, "getSprite")
                local pr = sp and methodVal(sp, "getProperties") or nil
                local spName = sp and tostring(methodVal(sp, "getName") or "") or ""
                if indoors and not snap.hasAmbientLight then
                    local aKind = Taxonomy.DetectInteriorLightSource(name, spName, obj)
                    if aKind then snap.hasAmbientLight, snap.ambientLightKind, snap.ambientLightSide = true, aKind, sideSign end
                end
                if indoors and Taxonomy.IsWallArtKey(spName) then
                    local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
                    if tex and tw >= 16 and th >= 16 then
                        if pushAsset(snap.wallArt, snap.wallArtKeys, tex, tw, th, key, 3, ox, oy, oh, ts, Taxonomy.InferWallIsNorth(ox, tw, ts, pr), sideSign, "art") then
                            snap.wallArt[#snap.wallArt].isIsoWallArt = (string.lower(key or ""):find("walls_decoration_", 1, true) ~= nil)
                        end
                    end
                elseif Taxonomy.IsStairsKey(name, spName) then
                    if indoors then snap.hasStairs, snap.stairsSide = true, sideSign end
                elseif not hasAnyFlag(pr, Taxonomy.EXCLUDED_OVERLAY_FLAGS) then
                    if (not indoors) and Taxonomy.IsWaterLike(pr, spName) then
                        local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
                        if tex then recordWater(snap, tex, tw, th, ox, oy, oh, ts, key, rx, ry, sideSign) end
                    elseif hasFlag(pr, "solidfloor") then
                        pushFloor(snap, obj, ts, sp)
                    elseif name == "Tree" then
                        local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
                        if tex and th >= 64 then
                            pushAsset(snap.trees, snap.treeKeys, tex, tw, th, key, 6, ox, oy, oh, ts, true, sideSign, "tree")
                            snap.seenTreeCount = snap.seenTreeCount + 1
                        end
                    elseif Taxonomy.IsExcludedScatterKey(spName) then
                        -- Skip floating leaf decals & counter overlays.
                    elseif indoors and string.lower(spName):find("fixtures_windows_curtains", 1, true) then
                        snap.hasCurtains = true
                    elseif indoors and Taxonomy.IsCounterKey(spName) then
                        local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
                        local ow = tex and (tonumber(methodVal(tex, "getWidthOrig")) or 0) or 0
                        local _, _, elevRatio = Taxonomy.ComputeProportions(tw, th, ox, oy, ow, oh, false)
                        if elevRatio > 0.36 then
                            pushMountProp(snap.upperCabs, snap.upperCabKeys, "upper_cab", key or spName, sideSign, elevRatio, Schema.BUDGET.maxUpperCabs)
                        else
                            snap.hasCounter = true
                            local lrn = string.lower(snap.roomName or "")
                            snap.counterStyle = (lrn:find("diner", 1, true) or lrn:find("store", 1, true) or lrn:find("shop", 1, true) or lrn:find("bar", 1, true)) and "commercial" or "wood"
                        end
                    elseif hasFlag(pr, "vegitation") or Taxonomy.IsFoliageKey(spName) then
                        if not indoors then
                            local ih, it, is_ = Taxonomy.IsHedgeKey(spName)
                            if ih then recordHedge(snap, it, is_)
                            else
                                local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
                                local h2, t2, s2 = Taxonomy.IsHedgeKey(key)
                                if h2 then recordHedge(snap, t2, s2)
                                elseif tex and tw >= 14 and th >= 14 then
                                    local lk = string.lower(key)
                                    local kind = (lk:find("flower", 1, true) or lk:find("bush", 1, true) or lk:find("ornamental", 1, true)) and "bush" or "grass"
                                    pushAsset(snap.foliage, snap.foliageKeys, tex, tw, th, key, 8, ox, oy, oh, ts, true, sideSign, kind)
                                end
                            end
                        end
                    elseif sampleOpening(snap, obj, sp, pr, ts, sideSign, not indoors, name) then
                        -- Handled into windows/doors/fences.
                    elseif (not indoors) and Taxonomy.IsFenceKey(spName, pr) and (not string.lower(spName):find("fencing_burnt_01_1", 1, true)) then
                        local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
                        local groundedFence = (not oh or oh < 64) or (((oy or 0) + th) >= (oh * 0.72))
                        if tex and not Taxonomy.IsSmallSignOrSliver(tw, th, key) and groundedFence then
                            pushFenceAsset(snap, tex, tw, th, key, ox, oy, oh, ts, Taxonomy.InferWallIsNorth(ox, tw, ts), sideSign, false, pr)
                        end
                    elseif (not indoors) and Taxonomy.IsGroundDecorKey(spName) then
                        local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
                        if tex and tw >= 16 and th >= 12 then
                            pushAsset(snap.groundDecor, snap.groundDecorKeys, tex, tw, th, key, 5, ox, oy, oh, ts, true, sideSign, Taxonomy.IsGroundDecorKey(spName))
                        end
                    elseif (not indoors) and (not isMultiTilePart(sp, pr, cell, sq, spName)) and Taxonomy.IsPoleOrLampKey(spName, 0, 120 * ts, ts) then
                        local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
                        local realTs = (oh >= 192) and 2 or 1
                        if tex and Taxonomy.IsPoleOrLampKey(key, tw, th, realTs) and not Taxonomy.IsFloatingWallMount(oy, th, oh) then
                            local pKind = string.lower(key):find("lighting_outdoor", 1, true) and "lamp" or "pole"
                            pushAsset(snap.poles, snap.poleKeys, tex, tw, th, key, 2, ox, oy, oh, realTs, true, sideSign, pKind)
                        end
                    elseif hasAnyFlag(pr, Taxonomy.WALL_FLAGS) then
                        local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
                        if tex and Taxonomy.IsCleanSingleFaceWall(pr, tw, th, ts, key) and not Taxonomy.IsSmallSignOrSliver(tw, th, key) and not (indoors and hasFlag(pr, "WallSE")) then
                            pushAsset(snap.walls, snap.wallKeys, tex, tw, th, key, 2, ox, oy, oh, ts, Taxonomy.InferWallIsNorth(ox, tw, ts, pr), sideSign, "wall")
                        end
                        snap.seenWallCount = snap.seenWallCount + 1
                    elseif not isMultiTilePart(sp, pr, cell, sq, spName) then
                        local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
                        local hp, ht, hs = Taxonomy.IsHedgeKey(key)
                        if (not indoors) and hp then recordHedge(snap, ht, hs)
                        else
                            local ow = tonumber(methodVal(tex, "getWidthOrig")) or 0
                            local realTs, hRatio, elevRatio, placement = Taxonomy.ComputeProportions(tw, th, ox, oy, ow, oh, false)
                            local tier = Schema.ClassifyTier(elevRatio, th, realTs)
                            local mountKind = indoors and (tier == "HIGH_WALL_CAB" or tier == "MID_WALL_MOUNT" or tier == "SURFACE_TOP")
                                and Mounts.ClassifyMount(key, tier) or nil
                            if indoors and mountKind then
                                if tier == "HIGH_WALL_CAB" then
                                    pushMountProp(snap.upperCabs, snap.upperCabKeys, mountKind, key, sideSign, elevRatio, Schema.BUDGET.maxUpperCabs)
                                elseif tier == "SURFACE_TOP" then
                                    pushMountProp(snap.surfaceProps, snap.surfacePropKeys, mountKind, key, sideSign, elevRatio, Schema.BUDGET.maxSurfaceProps)
                                else
                                    pushMountProp(snap.wallMounts, snap.wallMountKeys, mountKind, key, sideSign, elevRatio, Schema.BUDGET.maxWallMounts)
                                end
                            else
                                local heroKind = Taxonomy.ClassifyHeroProp(key, pr)
                                local isPlanar = (not heroKind) and Taxonomy.IsPlanarSignKey(key)
                                local allowTiny = (heroKind ~= nil) or isPlanar
                                if tex and (allowTiny or not Taxonomy.IsSmallSignOrSliver(tw, th, key)) and placement ~= "wall" and th >= minPropH then
                                    local aspect = tw / th
                                    if heroKind or isPlanar or (not (aspect > 1.65 and th < 44 * realTs) and aspect >= 0.30 and aspect <= 1.85) then
                                        if pushAsset(snap.props, snap.propKeys, tex, tw, th, key, 8, ox, oy, oh, realTs, true, sideSign, "prop") then
                                            local entry = snap.props[#snap.props]
                                            entry.heightRatio = heroKind and Schema.CanonicalHeightRatio(heroKind, hRatio) or hRatio
                                            entry.heroKind = heroKind
                                            entry.isPlanar = isPlanar
                                            entry.spanTiles = 1
                                            entry.tier = tier
                                            entry.dist = math.sqrt(rx * rx + ry * ry)
                                            entry.matR, entry.matG, entry.matB = Taxonomy.MaterialTint(pr)
                                        end
                                    end
                                end
                            end
                        end
                    elseif not hasPropKey(pr, "IsGridExtensionTile") then
                        -- Logical multi-tile hero object recovery (park benches, sofas, double beds, tables, dumpsters, pews).
                        local mtSig, spanTiles = tryMultiTileHeroSig(sp, pr, spName, spName)
                        if mtSig and not isKeyIn(snap.propKeys, mtSig) then
                            local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
                            local heroKind = tex and Taxonomy.ClassifyHeroProp(key, pr) or nil
                            if heroKind and th >= minPropH then
                                if pushAsset(snap.props, snap.propKeys, tex, tw, th, mtSig, 8, ox, oy, oh, ts, true, sideSign, "prop") then
                                    local entry = snap.props[#snap.props]
                                    local ow = tonumber(methodVal(tex, "getWidthOrig")) or 0
                                    local _, hRatio = Taxonomy.ComputeProportions(tw, th, ox, oy, ow, oh, false)
                                    entry.heightRatio = Schema.CanonicalHeightRatio(heroKind, hRatio)
                                    entry.heroKind = heroKind
                                    entry.spanTiles = spanTiles or 2
                                    entry.dist = math.sqrt(rx * rx + ry * ry)
                                    entry.matR, entry.matG, entry.matB = Taxonomy.MaterialTint(pr)
                                end
                            end
                        end
                    end
                end
            end
        end
    end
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
    for ry = 8, 0, -1 do
        for rx = -9, 9 do
            local f = (math.abs(rx) <= centerHalf) and primary or secondary
            local c = snap.floorQuadCount
            if c < Sampler.MAX_FLOOR_QUADS then
                local b, q = c * Sampler.FLOOR_QUAD_STRIDE, snap.floorQuads
                local cx, cy = rx + 0.5, ry + 0.5
                q[b+1] = f.tex
                q[b+2], q[b+3], q[b+4], q[b+5], q[b+6], q[b+7], q[b+8], q[b+9] = cx - s, cy, cx, cy - s, cx + s, cy, cx, cy + s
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
        building = { archType = "house", stories = 1, roofKey = nil, hasChimney = false, footprintW = 0, footprintH = 0, roomsStr = "", probedCount = 0 },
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
    table.sort(list, cmpPropHeightDesc)
end

local function clearList(a, b)
    for i = #a, 1, -1 do a[i] = nil end
    for i = #b, 1, -1 do b[i] = nil end
end

local function sampleFarRing(snap, cell, ax, ay, az, indoors)
    if indoors or not cell then return end
    local radii = Schema.BUDGET.farRingRadii
    for ri = 1, #radii do
        local rad = radii[ri]
        local step = (rad >= 10) and 4 or 3
        for ry = -rad, rad, step do
            for rx = -rad, rad, step do
                if math.abs(rx) == rad or math.abs(ry) == rad then
                    local sq = getSquareAt(cell, ax + rx, ay + ry, az)
                    if sq then
                        if methodVal(sq, "isOutside") == false then
                            snap.hasFarBuildings = true
                            if snap.buildingWallHits == 0 then
                                snap.buildingSideSum = snap.buildingSideSum + (((rx - ry) < 0) and -1 or 1)
                            end
                        elseif methodVal(sq, "getTree") ~= nil then
                            snap.hasFarTrees = true
                            snap.farTreeCount = snap.farTreeCount + 1
                        end
                    end
                end
            end
        end
    end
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
    local b = snap.building
    b.archType, b.stories, b.roofKey, b.hasChimney, b.footprintW, b.footprintH, b.roomsStr, b.probedCount = "house", 1, nil, false, 0, 0, "", 0

    local ts = getTileScale()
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
        -- On a pier/dock or beside a wide river/lake, water wraps smoothly edge-to-edge (waterSide = 0).
        -- Only mark one-sided when >= 75% of directional water tiles sit strictly on one side.
        if totalSides == 0 or (wl > 0 and wr > 0 and math.max(wl, wr) < totalSides * 0.80) or snap.waterCount >= 14 then
            snap.waterSide = 0
        elseif wl > wr then snap.waterSide = -1
        else snap.waterSide = 1 end
    end
    if snap.buildingWallHits > 0 then snap.buildingSide = (snap.buildingSideSum < 0) and -1 or 1 end
    sampleFarRing(snap, cell, ax, ay, az, indoors)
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
