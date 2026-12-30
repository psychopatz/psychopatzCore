-- Per-object and per-square classification helpers for PsychopatzConversationBackdrop_Sampler.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Conversation = PsychopatzCore.Conversation
local Taxonomy = Conversation.BackdropTaxonomy
local Schema = Conversation.BackdropSchema
local Mounts = Conversation.BackdropPropsMounts
local SamplerWorld = Conversation.BackdropSamplerWorld
local Sampler = Conversation.BackdropSampler
local I = Sampler.Internal

local hasFlag, hasAnyFlag = Taxonomy.HasFlag, Taxonomy.HasAnyFlag
local methodVal = I.methodVal
local getWallAt = I.getWallAt
local getSquareAt = I.getSquareAt
local getObjectAt = I.getObjectAt
local isKeyIn = I.isKeyIn
local resolveSpriteTex = I.resolveSpriteTex
local pushAsset = I.pushAsset
local pushFenceAsset = I.pushFenceAsset
local pushFloor = I.pushFloor
local recordWater = I.recordWater
local pushMountProp = I.pushMountProp
local recordHedge = I.recordHedge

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
    local sx = tonumber(methodVal(sq, "getX")) or 0
    local sy = tonumber(methodVal(sq, "getY")) or 0
    local sz = tonumber(methodVal(sq, "getZ")) or 0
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

local function sampleOpening(snap, obj, sp, pr, ts, sideSign, isExt, objName)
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

local BOUNDARY_CTX = {
    resolveSpriteTex = resolveSpriteTex,
    pushAsset = pushAsset,
    sampleOpening = sampleOpening,
    maxInspect = Sampler.MAX_INSPECT_PER_SQUARE,
}

local function sampleFoliageObj(snap, obj, sp, spName, ts, sideSign)
    local ih, it, is_ = Taxonomy.IsHedgeKey(spName)
    if ih then recordHedge(snap, it, is_); return end
    local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
    local h2, t2, s2 = Taxonomy.IsHedgeKey(key)
    if h2 then recordHedge(snap, t2, s2); return end
    if tex and tw >= 14 and th >= 12 then
        local lk = string.lower(key)
        local kind = (lk:find("flower", 1, true) or lk:find("bush", 1, true) or lk:find("ornamental", 1, true)
            or lk:find("shrub", 1, true) or lk:find("lavender", 1, true)) and "bush" or "grass"
        pushAsset(snap.foliage, snap.foliageKeys, tex, tw, th, key, 12, ox, oy, oh, ts, true, sideSign, kind)
    end
end

local function samplePropOrMountObj(snap, obj, sp, pr, spName, rx, ry, indoors, ts, sideSign, minPropH, cell, sq)
    if not isMultiTilePart(sp, pr, cell, sq, spName) then
        local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
        if not tex then return end
        local hp, ht, hs = Taxonomy.IsHedgeKey(key)
        if (not indoors) and hp then recordHedge(snap, ht, hs); return end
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
            return
        end
        local heroKind = Taxonomy.ClassifyHeroProp(key, pr)
        local isPlanar = (not heroKind) and Taxonomy.IsPlanarSignKey(key)
        if (heroKind ~= nil or isPlanar or not Taxonomy.IsSmallSignOrSliver(tw, th, key)) and placement ~= "wall" and th >= minPropH then
            local aspect = tw / th
            if heroKind or isPlanar or (not (aspect > 1.65 and th < 44 * realTs) and aspect >= 0.30 and aspect <= 1.85) then
                if pushAsset(snap.props, snap.propKeys, tex, tw, th, key, 8, ox, oy, oh, realTs, true, sideSign, "prop") then
                    local entry = snap.props[#snap.props]
                    entry.heightRatio = heroKind and Schema.CanonicalHeightRatio(heroKind, hRatio) or hRatio
                    entry.heroKind, entry.isPlanar, entry.spanTiles, entry.tier = heroKind, isPlanar, 1, tier
                    entry.dist = math.sqrt(rx * rx + ry * ry)
                    entry.matR, entry.matG, entry.matB = Taxonomy.MaterialTint(pr, key)
                end
            end
        end
    elseif not hasPropKey(pr, "IsGridExtensionTile") then
        local mtSig, spanTiles = tryMultiTileHeroSig(sp, pr, spName, spName)
        if mtSig and not isKeyIn(snap.propKeys, mtSig) then
            local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
            local heroKind = tex and Taxonomy.ClassifyHeroProp(key, pr) or nil
            if heroKind and th >= minPropH and pushAsset(snap.props, snap.propKeys, tex, tw, th, mtSig, 8, ox, oy, oh, ts, true, sideSign, "prop") then
                local entry = snap.props[#snap.props]
                local ow = tonumber(methodVal(tex, "getWidthOrig")) or 0
                local _, hRatio = Taxonomy.ComputeProportions(tw, th, ox, oy, ow, oh, false)
                entry.heightRatio = Schema.CanonicalHeightRatio(heroKind, hRatio)
                entry.heroKind, entry.spanTiles = heroKind, spanTiles or 2
                entry.dist = math.sqrt(rx * rx + ry * ry)
                entry.matR, entry.matG, entry.matB = Taxonomy.MaterialTint(pr, key)
            end
        end
    end
end

local function sampleSingleObject(snap, obj, rx, ry, indoors, ts, sideSign, minPropH, cell, sq)
    local name = methodVal(obj, "getObjectName")
    if Taxonomy.TRANSIENT_NAMES[name] then return end
    local sp = methodVal(obj, "getSprite")
    local pr = sp and methodVal(sp, "getProperties") or nil
    local spName = sp and tostring(methodVal(sp, "getName") or "") or ""
    if indoors and not snap.hasAmbientLight then
        local aKind = Taxonomy.DetectInteriorLightSource(name, spName, obj)
        if aKind then snap.hasAmbientLight, snap.ambientLightKind, snap.ambientLightSide = true, aKind, sideSign end
    end
    if indoors and Taxonomy.IsWallArtKey(spName) then
        local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
        if tex and tw >= 16 and th >= 16 and pushAsset(snap.wallArt, snap.wallArtKeys, tex, tw, th, key, 3, ox, oy, oh, ts, Taxonomy.InferWallIsNorth(ox, tw, ts, pr), sideSign, "art") then
            snap.wallArt[#snap.wallArt].isIsoWallArt = (string.lower(key or ""):find("walls_decoration_", 1, true) ~= nil)
        end
        return
    end
    if sampleOpening(snap, obj, sp, pr, ts, sideSign, not indoors, name) then return end
    if (not indoors) and Taxonomy.IsGroundDecorKey(spName) == "garbage" then
        local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
        if tex and tw >= 16 and th >= 8 then
            pushAsset(snap.groundDecor, snap.groundDecorKeys, tex, tw, th, key, 8, ox, oy, oh, ts, true, sideSign, "garbage")
        end
        return
    end
    if (not indoors) and Taxonomy.IsFoliageKey(spName) and (not Taxonomy.IsExcludedScatterKey(spName)) then
        sampleFoliageObj(snap, obj, sp, spName, ts, sideSign); return
    end
    if Taxonomy.IsStairsKey(name, spName) then
        if indoors then snap.hasStairs, snap.stairsSide = true, sideSign end; return
    end
    if hasAnyFlag(pr, Taxonomy.EXCLUDED_OVERLAY_FLAGS) then return end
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
        if not indoors then sampleFoliageObj(snap, obj, sp, spName, ts, sideSign) end
    elseif (not indoors) and Taxonomy.IsFenceKey(spName, pr) and (not string.lower(spName):find("fencing_burnt_01_1", 1, true)) then
        local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
        local groundedFence = (not oh or oh < 64) or (((oy or 0) + th) >= (oh * 0.72))
        if tex and not Taxonomy.IsSmallSignOrSliver(tw, th, key) and groundedFence then
            pushFenceAsset(snap, tex, tw, th, key, ox, oy, oh, ts, Taxonomy.InferWallIsNorth(ox, tw, ts), sideSign, false, pr)
        end
    elseif (not indoors) and Taxonomy.IsGroundDecorKey(spName) then
        local tex, _, tw, th, ox, oy, oh, key = resolveSpriteTex(obj, sp)
        if tex and tw >= 16 and th >= 12 then
            pushAsset(snap.groundDecor, snap.groundDecorKeys, tex, tw, th, key, 8, ox, oy, oh, ts, true, sideSign, Taxonomy.IsGroundDecorKey(spName))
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
    else
        samplePropOrMountObj(snap, obj, sp, pr, spName, rx, ry, indoors, ts, sideSign, minPropH, cell, sq)
    end
end

function I.sampleSquare(snap, sq, rx, ry, indoors, anchorRoom, ts, cell)
    local sideSign = ((rx - ry) < 0) and -1 or 1
    local sqIndoors = (methodVal(sq, "isOutside") == false)
    if sqIndoors ~= indoors then
        if not indoors and sqIndoors then
            SamplerWorld.SampleBuildingBoundary(snap, sq, indoors, sideSign, ts, cell, snap.anchorX, snap.anchorY, snap.anchorZ, BOUNDARY_CTX)
        end
        return
    end
    if not indoors then SamplerWorld.SampleVehicle(snap, sq, sideSign) end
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

    local winFn = sq and sq.getWindow or nil
    if type(winFn) == "function" then
        local winObj = winFn(sq)
        if winObj then
            local wSp = methodVal(winObj, "getSprite")
            local wPr = wSp and methodVal(wSp, "getProperties") or nil
            sampleOpening(snap, winObj, wSp, wPr, ts, sideSign, not indoors, "Window")
        end
    end
    local objs = methodVal(sq, "getObjects")
    local count = math.min(tonumber(methodVal(objs, "size")) or 0, Sampler.MAX_INSPECT_PER_SQUARE)
    local minPropH = math.floor(28 * (ts * 0.5))
    for i = 0, count - 1 do
        local obj = getObjectAt(objs, i)
        if obj and obj ~= floorObj and obj ~= wN and obj ~= wW and obj ~= treeObj then
            sampleSingleObject(snap, obj, rx, ry, indoors, ts, sideSign, minPropH, cell, sq)
        end
    end
end
