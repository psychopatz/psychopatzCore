-- Role-Based 2.5D Scene Director sampler for PsychopatzConversationBackdrop.
-- Strict rules (zero hallucinations, zero duplicates, zero zig-zag walls):
--   1. Strict interior/exterior isolation for floors & props; outdoors may read
--      ONLY exterior boundary wall/window/door sprites from adjacent buildings.
--   2. Reject WallNW corner/double-face sprites from flat walls; infer WallN vs
--      WallW from REAL packed sprite geometry (ox + tw*0.5 >= hw).
--   3. Split openings into windows vs doors; separate grass/bushes into foliage.
--   4. Detect nearby water tiles (hasWater, waterSide, waterDist) without making
--      water the walkable anchor floor.
--   5. Deduplicate every prop/tree/foliage by key + preserve ox/oy/oh baselines.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = PsychopatzCore.Conversation or {}

local Conversation = PsychopatzCore.Conversation
local Sampler = Conversation.BackdropSampler or {}
Conversation.BackdropSampler = Sampler

Sampler.FLOOR_QUAD_STRIDE = 9 -- [tex, x1,y1, x2,y2, x3,y3, x4,y4]
Sampler.DEFAULT_RADIUS = 5
Sampler.MAX_FLOOR_QUADS = 180
Sampler.MAX_INSPECT_PER_SQUARE = 12

local EXCLUDED_OVERLAY_FLAGS = {
    "WallOverlay", "FloorOverlay", "attachedFloor",
    "attachedCeiling", "attachedSurface", "invisible",
    "attachedN", "attachedS", "attachedE", "attachedW",
    "attachedNW", "attachedSE",
}
local WINDOW_FLAGS = { "windowN", "windowW", "WindowN", "WindowW" }
local DOOR_FLAGS = { "doorN", "doorW", "DoorWallN", "DoorWallW", "DoubleDoor1", "DoubleDoor2" }
local WALL_FLAGS = { "WallN", "WallW", "WallNW", "cutN", "cutW", "WallNTrans", "WallWTrans" }
local TRANSIENT_NAMES = {
    Player = true, Zombie = true, Survivor = true,
    WorldInventoryItem = true, DeadBody = true,
}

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
local function hasFlag(props, flagName)
    local fn = props and props.has or nil
    if type(fn) ~= "function" then return false end
    local flag = IsoFlagType and IsoFlagType[flagName] or nil
    if flag ~= nil then return fn(props, flag) == true end
    return fn(props, flagName) == true
end
local function hasAnyFlag(props, list)
    if not props then return false end
    for i = 1, #list do if hasFlag(props, list[i]) then return true end end
    return false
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

local function isKeyIn(list, key)
    for i = 1, #list do if list[i] == key then return true end end
    return false
end

local function inferWallIsNorth(ox, tw, ts) return (ox + tw * 0.5) >= (32 * ts) end

local function isCleanSingleFaceWall(pr, tw, th, ts, key)
    if hasFlag(pr, "WallNW") then return false end
    if tw > 42 * ts or th < 48 * ts then return false end
    if hasFlag(pr, "WallNTrans") or hasFlag(pr, "WallWTrans")
        or hasFlag(pr, "windowN") or hasFlag(pr, "windowW")
        or hasFlag(pr, "WindowN") or hasFlag(pr, "WindowW")
        or hasFlag(pr, "DoorWallN") or hasFlag(pr, "DoorWallW")
        or hasFlag(pr, "transparentN") or hasFlag(pr, "transparentW")
    then return false end
    local lk = string.lower(key or "")
    if lk:find("garage", 1, true) or lk:find("window", 1, true)
        or lk:find("door", 1, true) or lk:find("cutout", 1, true)
        or lk:find("frame", 1, true)
    then return false end
    return true
end

local function isMultiTilePart(sp, pr)
    -- Skip multi-tile SpriteGrid halves (2-tile treadmills, sofas, beds, desks, benches).
    if sp and type(sp.getSpriteGrid) == "function" then
        local grid = sp:getSpriteGrid()
        if grid then
            local gw = tonumber(methodVal(grid, "getWidth")) or 1
            local gh = tonumber(methodVal(grid, "getHeight")) or 1
            local gc = tonumber(methodVal(grid, "getSpriteCount")) or 1
            if gw > 1 or gh > 1 or gc > 1 then return true end
        end
    end
    if hasFlag(pr, "SpriteGridPos") then return true end
    return false
end

local function isWaterLike(pr, key)
    if hasFlag(pr, "water") then return true end
    local lk = string.lower(key or "")
    return lk:find("water", 1, true) ~= nil or lk:find("blends_natural_02_", 1, true) ~= nil
end

local function isFoliageKey(key)
    local lk = string.lower(key or "")
    return lk:find("newgrass", 1, true) ~= nil or lk:find("bushes", 1, true) ~= nil
        or lk:find("d_plants", 1, true) ~= nil or lk:find("weed", 1, true) ~= nil
        or lk:find("fern", 1, true) ~= nil or lk:find("hedge", 1, true) ~= nil
end

local function isFloatingWallMount(oy, th, oh)
    -- In PZ's 256px iso canvas, grounded props end near oh (bot/oh >= 0.85);
    -- wall-mounted signs/plaques/posters/clocks/pipes float well above the floor.
    if oh and oh >= 64 then
        return ((oy or 0) + th) < (oh * 0.84)
    end
    return false
end

local function isInvalidFloorTile(tw, th, ts, key)
    -- Reject partial/corner transition blend tiles (e.g. 126x36 blends_street_01_97/98)
    -- and known cutout blend diamonds that cause zigzag holes in the perspective floor.
    if tw < 58 * ts or th < 30 * ts or th > 34 * ts then return true end
    local lk = string.lower(key or "")
    if lk == "blends_street_01_2" or lk == "blends_street_01_8" then return true end
    return false
end

local function classifyFenceStyle(key)
    local lk = string.lower(key or "")
    if lk:find("brick", 1, true) or lk:find("stone", 1, true) or lk:find("concrete", 1, true) then return "brick" end
    if lk:find("iron", 1, true) or lk:find("metal", 1, true) or lk:find("chain", 1, true) or lk:find("wire", 1, true) then return "chainlink" end
    if lk:find("carpentry", 1, true) or lk:find("wood", 1, true) or lk:find("picket", 1, true) or lk:find("plank", 1, true) then return "wood" end
    if lk:find("fencing_01_", 1, true) then
        local idx = tonumber(lk:match("fencing_01_(%d+)")) or 0
        if idx >= 48 then return "chainlink" end
        return "wood"
    end
    return "wood"
end

local function isFenceKey(key)
    local lk = string.lower(key or "")
    return lk:find("fencing_", 1, true) ~= nil or lk:find("fence", 1, true) ~= nil
        or lk:find("picket", 1, true) ~= nil or lk:find("railing", 1, true) ~= nil
        or lk:find("fixtures_doors_fences", 1, true) ~= nil
end

local function classifyDoorStyle(key)
    local lk = string.lower(key or "")
    if lk:find("fences", 1, true) or lk:find("gate", 1, true) then return "gate" end
    if lk:find("garage", 1, true) then return "garage" end
    if lk:find("glass", 1, true) or lk:find("store", 1, true) or lk:find("diner", 1, true) then return "glass" end
    if lk:find("commercial", 1, true) or lk:find("indus", 1, true) or lk:find("metal", 1, true) or lk:find("steel", 1, true) then return "metal" end
    return "wood"
end

local function isSmallSignOrSliver(tw, th, key)
    if tw < 18 or th < 24 then return true end
    local lk = string.lower(key or "")
    return lk:find("sign", 1, true) ~= nil or lk:find("poster", 1, true) ~= nil
        or lk:find("decal", 1, true) ~= nil or lk:find("switch", 1, true) ~= nil
        or lk:find("lamp", 1, true) ~= nil or lk:find("light", 1, true) ~= nil
        or lk:find("rug", 1, true) ~= nil or lk:find("carpet", 1, true) ~= nil
        or lk:find("doormat", 1, true) ~= nil or lk:find("trash", 1, true) ~= nil
        or lk:find("debris", 1, true) ~= nil or lk:find("blood", 1, true) ~= nil
        or lk:find("crack", 1, true) ~= nil or lk:find("puddle", 1, true) ~= nil
        or lk:find("grate", 1, true) ~= nil or lk:find("tarp", 1, true) ~= nil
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

local function pushFloor(snap, obj, ts, spriteOverride)
    if #snap.floors >= 2 then return end
    local tex, sp, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, spriteOverride)
    if not tex then return end
    local pr = sp and methodVal(sp, "getProperties") or nil
    if isWaterLike(pr, key) or isInvalidFloorTile(tw, th, ts, key) or isKeyIn(snap.floorKeys, key) then return end
    local idx = #snap.floors + 1
    local entry = { tex = tex, tw = tw, th = th, ox = ox, oy = oy, oh = oh, ts = ts, key = key }
    -- Prefer solid floors_* sprites ahead of blends_* when filling primary ground slot.
    local isSolidFloors = string.lower(key or ""):find("floors_", 1, true) == 1
    if isSolidFloors and #snap.floors >= 1 and string.lower(snap.floorKeys[1] or ""):find("blends_", 1, true) == 1 then
        snap.floors[2], snap.floorKeys[2] = snap.floors[1], snap.floorKeys[1]
        snap.floors[1], snap.floorKeys[1] = entry, key
    else
        snap.floors[idx], snap.floorKeys[idx] = entry, key
    end
end

local function recordWater(snap, tex, tw, th, ox, oy, oh, ts, key, rx, ry, sideSign)
    local dist = math.sqrt(rx * rx + ry * ry)
    if not snap.hasWater then
        snap.hasWater = true
        snap.waterDist = dist
        snap.waterSideSum = sideSign
        snap.waterCount = 1
        snap.waterAsset = { tex = tex, tw = tw, th = th, ox = ox, oy = oy, oh = oh, ts = ts, key = key }
    else
        if dist < snap.waterDist then snap.waterDist = dist end
        snap.waterSideSum = snap.waterSideSum + sideSign
        snap.waterCount = snap.waterCount + 1
    end
end

local function sampleBuildingBoundary(snap, sq, indoors, sideSign, ts)
    if indoors then return end
    local wN, wW = getWallAt(sq, true), getWallAt(sq, false)
    for side = 1, 2 do
        local w = (side == 1) and wN or wW
        if w then
            local tex, sp, tw, th, ox, oy, oh, key = resolveSpriteTex(w)
            local pr = sp and methodVal(sp, "getProperties") or nil
            if tex and not hasAnyFlag(pr, EXCLUDED_OVERLAY_FLAGS) then
                if isCleanSingleFaceWall(pr, tw, th, ts, key) and not isSmallSignOrSliver(tw, th, key) then
                    pushAsset(snap.exteriorWalls, snap.extWallKeys, tex, tw, th, key, 2, ox, oy, oh, ts, inferWallIsNorth(ox, tw, ts), sideSign, "extWall")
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
            if not hasAnyFlag(pr, EXCLUDED_OVERLAY_FLAGS) then
                if hasAnyFlag(pr, WINDOW_FLAGS) then
                    local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
                    if tex and tw <= 42 * ts and not isSmallSignOrSliver(tw, th, key) then
                        pushAsset(snap.exteriorWindows, snap.extWinKeys, tex, tw, th, key, 2, ox, oy, oh, ts, inferWallIsNorth(ox, tw, ts), sideSign, "window")
                    end
                elseif hasAnyFlag(pr, DOOR_FLAGS) then
                    local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
                    if tex and tw <= 42 * ts and not isSmallSignOrSliver(tw, th, key) then
                        pushAsset(snap.exteriorDoors, snap.extDoorKeys, tex, tw, th, key, 1, ox, oy, oh, ts, inferWallIsNorth(ox, tw, ts), sideSign, "door")
                    end
                elseif hasAnyFlag(pr, WALL_FLAGS) then
                    local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
                    if tex and isCleanSingleFaceWall(pr, tw, th, ts, key) and not isSmallSignOrSliver(tw, th, key) then
                        pushAsset(snap.exteriorWalls, snap.extWallKeys, tex, tw, th, key, 2, ox, oy, oh, ts, inferWallIsNorth(ox, tw, ts), sideSign, "extWall")
                    end
                    snap.seenWallCount = snap.seenWallCount + 1
                    snap.buildingSideSum = snap.buildingSideSum + sideSign
                    snap.buildingWallHits = snap.buildingWallHits + 1
                end
            end
        end
    end
end

local function sampleOpening(snap, obj, sp, pr, ts, sideSign, isExt)
    local isWin = hasAnyFlag(pr, WINDOW_FLAGS)
    local isDoor = (not isWin) and hasAnyFlag(pr, DOOR_FLAGS)
    if not isWin and not isDoor then return false end
    local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
    if tex and tw <= 42 * ts and not isSmallSignOrSliver(tw, th, key) then
        local isN = inferWallIsNorth(ox, tw, ts)
        if isWin then
            if isExt then pushAsset(snap.exteriorWindows, snap.extWinKeys, tex, tw, th, key, 2, ox, oy, oh, ts, isN, sideSign, "window")
            else pushAsset(snap.windows, snap.windowKeys, tex, tw, th, key, 2, ox, oy, oh, ts, isN, sideSign, "window") end
        else
            local style = classifyDoorStyle(key)
            if style == "gate" then
                if isExt then pushAsset(snap.fences, snap.fenceKeys, tex, tw, th, key, 2, ox, oy, oh, ts, isN, sideSign, classifyFenceStyle(key)) end
            elseif isExt then
                pushAsset(snap.exteriorDoors, snap.extDoorKeys, tex, tw, th, key, 1, ox, oy, oh, ts, isN, sideSign, style)
            else
                pushAsset(snap.doors, snap.doorKeys, tex, tw, th, key, 2, ox, oy, oh, ts, isN, sideSign, style)
            end
        end
    end
    return true
end

local function sampleSquare(snap, sq, rx, ry, indoors, anchorRoom, ts)
    local sideSign = ((rx - ry) < 0) and -1 or 1
    local sqIndoors = (methodVal(sq, "isOutside") == false)
    -- RULE 1: Strict isolation for floors & furniture. Outdoors may read ONLY exterior shell walls/openings.
    if sqIndoors ~= indoors then
        if not indoors and sqIndoors then sampleBuildingBoundary(snap, sq, indoors, sideSign, ts) end
        return
    end
    if indoors and anchorRoom ~= nil and methodVal(sq, "getRoom") ~= anchorRoom then return end

    local floorObj = methodVal(sq, "getFloor")
    if floorObj then
        local fTex, fSp, ftw, fth, fox, foy, foh, fKey = resolveSpriteTex(floorObj)
        local fpr = fSp and methodVal(fSp, "getProperties") or nil
        if fTex and not indoors and isWaterLike(fpr, fKey) then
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
            if tex and not hasAnyFlag(pr, EXCLUDED_OVERLAY_FLAGS) and not (indoors and hasFlag(pr, "WallSE")) then
                if isCleanSingleFaceWall(pr, tw, th, ts, key) and not isSmallSignOrSliver(tw, th, key) then
                    pushAsset(snap.walls, snap.wallKeys, tex, tw, th, key, 2, ox, oy, oh, ts, inferWallIsNorth(ox, tw, ts), sideSign, "wall")
                end
                snap.seenWallCount = snap.seenWallCount + 1
            end
        end
    end

    local treeObj = (not indoors) and methodVal(sq, "getTree") or nil
    if treeObj then
        local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(treeObj)
        if tex and th >= 64 then
            pushAsset(snap.trees, snap.treeKeys, tex, tw, th, key, 4, ox, oy, oh, ts, true, sideSign, "tree")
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
            if not TRANSIENT_NAMES[name] then
                local sp = methodVal(obj, "getSprite")
                local pr = sp and methodVal(sp, "getProperties") or nil
                if not hasAnyFlag(pr, EXCLUDED_OVERLAY_FLAGS) then
                    local spName = sp and tostring(methodVal(sp, "getName") or "") or ""
                    if (not indoors) and isWaterLike(pr, spName) then
                        local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
                        if tex then recordWater(snap, tex, tw, th, ox, oy, oh, ts, key, rx, ry, sideSign) end
                    elseif hasFlag(pr, "solidfloor") then
                        pushFloor(snap, obj, ts, sp)
                    elseif name == "Tree" then
                        local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
                        if tex and th >= 64 then
                            pushAsset(snap.trees, snap.treeKeys, tex, tw, th, key, 4, ox, oy, oh, ts, true, sideSign, "tree")
                            snap.seenTreeCount = snap.seenTreeCount + 1
                        end
                    elseif hasFlag(pr, "vegitation") or isFoliageKey(spName) then
                        if not indoors then
                            local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
                            if tex and tw >= 20 and th >= 20 then
                                local kind = (string.lower(key):find("bush", 1, true) ~= nil) and "bush" or "grass"
                                pushAsset(snap.foliage, snap.foliageKeys, tex, tw, th, key, 4, ox, oy, oh, ts, true, sideSign, kind)
                            end
                        end
                    elseif sampleOpening(snap, obj, sp, pr, ts, sideSign, not indoors) then
                        -- Handled cleanly into windows/doors/fences (or exterior* outdoors).
                    elseif (not indoors) and isFenceKey(spName) then
                        local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
                        if tex and not isSmallSignOrSliver(tw, th, key) and not isFloatingWallMount(oy, th, oh) then
                            pushAsset(snap.fences, snap.fenceKeys, tex, tw, th, key, 2, ox, oy, oh, ts, inferWallIsNorth(ox, tw, ts), sideSign, classifyFenceStyle(key))
                        end
                    elseif hasAnyFlag(pr, WALL_FLAGS) then
                        local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
                        if tex and isCleanSingleFaceWall(pr, tw, th, ts, key) and not isSmallSignOrSliver(tw, th, key) and not (indoors and hasFlag(pr, "WallSE")) then
                            pushAsset(snap.walls, snap.wallKeys, tex, tw, th, key, 2, ox, oy, oh, ts, inferWallIsNorth(ox, tw, ts), sideSign, "wall")
                        end
                        snap.seenWallCount = snap.seenWallCount + 1
                    elseif not isMultiTilePart(sp, pr) then
                        local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
                        local realTs = (oh >= 192) and 2 or 1
                        if tex and not isSmallSignOrSliver(tw, th, key) and not isFloatingWallMount(oy, th, oh) and th >= minPropH then
                            local aspect = tw / th
                            local isFlatSlab = (aspect > 1.65 and th < 44 * realTs)
                            if not isFlatSlab and aspect >= 0.30 and aspect <= 1.85 then
                                pushAsset(snap.props, snap.propKeys, tex, tw, th, key, 4, ox, oy, oh, realTs, true, sideSign, "prop")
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

-- Build a back-to-front affine-safe floor corridor (ry=8..0, rx=-9..9, 171 quads).
-- Expanded s=1.20 unit diamond seals OpenGL 2-triangle affine seams even on checkerboards.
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
                q[b+2], q[b+3] = cx - s, cy
                q[b+4], q[b+5] = cx, cy - s
                q[b+6], q[b+7] = cx + s, cy
                q[b+8], q[b+9] = cx, cy + s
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
        trees = {}, treeKeys = {}, foliage = {}, foliageKeys = {}, props = {}, propKeys = {},
        hasWater = false, waterAsset = nil, waterDist = 99, waterSideSum = 0, waterSide = 0, waterCount = 0,
        buildingSideSum = 0, buildingSide = 0, buildingWallHits = 0,
        seenWallCount = 0, seenTreeCount = 0, floorQuads = {}, floorQuadCount = 0, hasAnyAsset = false,
    }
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
    snap.hasWater, snap.waterAsset, snap.waterDist, snap.waterSideSum, snap.waterSide, snap.waterCount = false, nil, 99, 0, 0, 0
    snap.buildingSideSum, snap.buildingSide, snap.buildingWallHits = 0, 0, 0
    clearList(snap.floors, snap.floorKeys); clearList(snap.walls, snap.wallKeys)
    clearList(snap.exteriorWalls, snap.extWallKeys); clearList(snap.exteriorWindows, snap.extWinKeys); clearList(snap.exteriorDoors, snap.extDoorKeys)
    clearList(snap.windows, snap.windowKeys); clearList(snap.doors, snap.doorKeys)
    clearList(snap.fences, snap.fenceKeys)
    clearList(snap.trees, snap.treeKeys); clearList(snap.foliage, snap.foliageKeys); clearList(snap.props, snap.propKeys)

    local ts = getTileScale()
    sampleSquare(snap, anchorSq, 0, 0, indoors, anchorRoom, ts)
    if cell then
        for ry = -r, r do
            for rx = -r, r do
                if rx ~= 0 or ry ~= 0 then
                    local sq = getSquareAt(cell, ax + rx, ay + ry, az)
                    if sq then sampleSquare(snap, sq, rx, ry, indoors, anchorRoom, ts) end
                end
            end
        end
    end
    if snap.waterCount > 0 then snap.waterSide = (snap.waterSideSum < 0) and -1 or ((snap.waterSideSum > 0) and 1 or 0) end
    if snap.buildingWallHits > 0 then snap.buildingSide = (snap.buildingSideSum < 0) and -1 or 1 end
    snap.role = classifyRole(snap)
    buildFloorCorridor(snap)
    snap.hasAnyAsset = (#snap.floors > 0) or (#snap.walls > 0) or (#snap.exteriorWalls > 0)
        or (#snap.fences > 0) or (#snap.trees > 0) or (#snap.foliage > 0) or (#snap.props > 0) or snap.hasWater
    return snap
end

return Sampler
