-- Bounded world-context & multi-story Z-floor probe extracted from Backdrop_Sampler.
-- Handles:
--   1. Dynamic story probe up to dz <= 14 (high-rises & skyscrapers, stopping on air!).
--   2. BuildingDef footprint, room types, fireplace chimney, roof sprite.
--   3. Live power-grid check (sq:haveElectricity()) & nearby parked vehicles (sq:getVehicleContainer()).
--   4. Sparse FAR horizon ring (r = 7, 10) for distant trees & neighbor buildings.
-- Zero per-frame allocations, Kahlua2-safe Lua 5.1.

require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop_Taxonomy"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop_Schema"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Conversation = PsychopatzCore.Conversation
local Taxonomy = Conversation.BackdropTaxonomy
local Schema = Conversation.BackdropSchema
local SamplerWorld = Conversation.BackdropSamplerWorld or {}
Conversation.BackdropSamplerWorld = SamplerWorld

local function methodVal(obj, name)
    if obj == nil then return nil end
    local fn = obj[name]
    if type(fn) ~= "function" then return nil end
    return fn(obj)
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

function SamplerWorld.ProbeElectricity(sq)
    -- Reuse Core's canonical global electricity authority first (zero split system!):
    --   1. VanillaEventObserver cached utility state (zero Java calls)
    --   2. WorldEventAdapter.ReadUtilityAuthority() (IsoWorld:isHydroPowerOn + SandboxOptions:doesPowerGridExist)
    --   3. Local generator fallback (sq:haveElectricity()) only when global grid is off/unavailable.
    local obs = PsychopatzCore and PsychopatzCore.VanillaEventObserver or nil
    if obs and type(obs.GetUtilityState) == "function" then
        local st = obs.GetUtilityState("electricity")
        if type(st) == "table" and st.known == true and st.on == true then return true end
    end
    local adapter = PsychopatzCore and PsychopatzCore.WorldEventAdapter or nil
    if adapter and type(adapter.ReadUtilityAuthority) == "function" then
        local auth = adapter.ReadUtilityAuthority()
        local p = type(auth) == "table" and auth.power or nil
        if type(p) == "table" and p.known == true then
            if p.on == true then return true end
            -- Grid is off; check if a local generator is powering this square.
            local genFn = sq and sq.haveElectricity or nil
            return (type(genFn) == "function") and (genFn(sq) == true) or false
        end
    end
    if not sq then return nil end
    local genFn = sq.haveElectricity
    if type(genFn) == "function" then return genFn(sq) == true end
    return nil
end

function SamplerWorld.SampleVehicle(snap, sq, sideSign)
    if not sq or snap.hasVehicle then return end
    local veh = methodVal(sq, "getVehicleContainer")
    if not veh then return end
    local script = methodVal(veh, "getScript")
    local sName = string.lower(tostring((script and methodVal(script, "getName")) or ""))
    local kind = "car"
    if sName:find("van", 1, true) or sName:find("ambulance", 1, true) or sName:find("stepvan", 1, true) then kind = "van"
    elseif sName:find("truck", 1, true) or sName:find("pickup", 1, true) or sName:find("suv", 1, true) then kind = "truck" end
    snap.hasVehicle = true
    snap.vehicleKind = kind
    snap.vehicleSide = sideSign or 1
    -- Subtle deterministic tint derived from vehicle script name hash.
    local h = 0
    for i = 1, math.min(#sName, 16) do h = h + string.byte(sName, i) end
    local pal = h % 5
    if pal == 0 then snap.vehicleR, snap.vehicleG, snap.vehicleB = 0.56, 0.22, 0.20
    elseif pal == 1 then snap.vehicleR, snap.vehicleG, snap.vehicleB = 0.24, 0.36, 0.52
    elseif pal == 2 then snap.vehicleR, snap.vehicleG, snap.vehicleB = 0.72, 0.74, 0.76
    elseif pal == 3 then snap.vehicleR, snap.vehicleG, snap.vehicleB = 0.28, 0.42, 0.30
    else snap.vehicleR, snap.vehicleG, snap.vehicleB = 0.34, 0.36, 0.38 end
end

function SamplerWorld.ProbeBuildingProfile(snap, sq, cell, ax, ay, az)
    local b = snap.building
    if not b then return end
    if b.probedCount >= Schema.BUDGET.maxBoundaryProbes then return end
    b.probedCount = b.probedCount + 1
    if snap.hasPower == nil then
        snap.hasPower = SamplerWorld.ProbeElectricity(sq)
    end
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
            local lr = string.lower(rStr)
            if lr:find("fireplace", 1, true) or lr:find("living", 1, true) then b.hasChimney = true end
        end
    end
    -- Dynamic multi-story & skyscraper probe (dz = 1..14, stops immediately on open air!).
    local sx = math.floor(tonumber(methodVal(sq, "getX")) or ax)
    local sy = math.floor(tonumber(methodVal(sq, "getY")) or ay)
    if cell then
        -- Build 42: IsoCell:getMaxZ() always returns 0; use getMaxFloors() (returns 32).
        local cellMaxZ = tonumber(methodVal(cell, "getMaxFloors")) or (az + 14)
        local maxDz = math.max(0, math.min(14, math.floor(cellMaxZ - az)))
        local topStory = b.stories or 1
        for dz = 1, maxDz do
            local upSq = getSquareAt(cell, sx, sy, az + dz)
            if not upSq then break end
            local upWall = getWallAt(upSq, true) or getWallAt(upSq, false)
            local upFloor = methodVal(upSq, "getFloor")
            if upFloor and not b.roofKey then
                local upSp = methodVal(upFloor, "getSprite")
                local upName = upSp and tostring(methodVal(upSp, "getName") or "") or ""
                if string.lower(upName):find("roof", 1, true) then b.roofKey = upName end
            end
            if upWall then
                local sCount = dz + 1
                if sCount > topStory then topStory = sCount end
            elseif not upFloor then
                break
            end
        end
        b.stories = topStory
        b.hasRoofVisible = (b.roofKey ~= nil) or (topStory <= 3)
    end
end

function SamplerWorld.SampleBuildingBoundary(snap, sq, indoors, sideSign, ts, cell, ax, ay, az, ctx)
    if indoors then return end
    SamplerWorld.ProbeBuildingProfile(snap, sq, cell, ax, ay, az)
    local wN, wW = getWallAt(sq, true), getWallAt(sq, false)
    for side = 1, 2 do
        local w = (side == 1) and wN or wW
        if w then
            local tex, sp, tw, th, ox, oy, oh, key = ctx.resolveSpriteTex(w)
            local pr = sp and methodVal(sp, "getProperties") or nil
            if tex and not Taxonomy.HasAnyFlag(pr, Taxonomy.EXCLUDED_OVERLAY_FLAGS) then
                if Taxonomy.IsCleanSingleFaceWall(pr, tw, th, ts, key) and not Taxonomy.IsSmallSignOrSliver(tw, th, key) then
                    ctx.pushAsset(snap.exteriorWalls, snap.extWallKeys, tex, tw, th, key, 2, ox, oy, oh, ts, Taxonomy.InferWallIsNorth(ox, tw, ts, pr), sideSign, "extWall")
                end
                snap.seenWallCount = snap.seenWallCount + 1
                snap.buildingSideSum = snap.buildingSideSum + sideSign
                snap.buildingWallHits = snap.buildingWallHits + 1
            end
        end
    end
    -- IsoGridSquare:getWindow() takes 0 args in Build 42 (returns first IsoWindow on square).
    local winFn = sq and sq.getWindow or nil
    if type(winFn) == "function" then
        local winObj = winFn(sq)
        if winObj then
            local wSp = methodVal(winObj, "getSprite")
            local wPr = wSp and methodVal(wSp, "getProperties") or nil
            ctx.sampleOpening(snap, winObj, wSp, wPr, ts, sideSign, true, "Window")
        end
    end
    local objs = methodVal(sq, "getObjects")
    local count = math.min(tonumber(methodVal(objs, "size")) or 0, ctx.maxInspect)
    for i = 0, count - 1 do
        local obj = getObjectAt(objs, i)
        if obj and obj ~= wN and obj ~= wW then
            local sp = methodVal(obj, "getSprite")
            local pr = sp and methodVal(sp, "getProperties") or nil
            local objName = methodVal(obj, "getObjectName")
            -- Sample windows/doors BEFORE overlay exclusion (some Build 42 windows carry attachedN/W!).
            if ctx.sampleOpening(snap, obj, sp, pr, ts, sideSign, true, objName) then
                -- Caught exterior windows/doors.
            elseif not Taxonomy.HasAnyFlag(pr, Taxonomy.EXCLUDED_OVERLAY_FLAGS) and Taxonomy.HasAnyFlag(pr, Taxonomy.WALL_FLAGS) then
                local tex, _, tw, th, ox, oy, oh, key = ctx.resolveSpriteTex(obj, sp)
                if tex and Taxonomy.IsCleanSingleFaceWall(pr, tw, th, ts, key) and not Taxonomy.IsSmallSignOrSliver(tw, th, key) then
                    ctx.pushAsset(snap.exteriorWalls, snap.extWallKeys, tex, tw, th, key, 2, ox, oy, oh, ts, Taxonomy.InferWallIsNorth(ox, tw, ts, pr), sideSign, "extWall")
                end
                snap.seenWallCount = snap.seenWallCount + 1
                snap.buildingSideSum = snap.buildingSideSum + sideSign
                snap.buildingWallHits = snap.buildingWallHits + 1
            end
        end
    end
end

function SamplerWorld.SampleFarRing(snap, cell, ax, ay, az, indoors)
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

return SamplerWorld
