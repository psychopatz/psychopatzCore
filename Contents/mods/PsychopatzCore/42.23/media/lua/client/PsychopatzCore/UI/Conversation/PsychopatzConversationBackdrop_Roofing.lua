-- Procedural building facade & multi-style Build 42 roofing renderer.
-- Supports real footprint/story count (1-2 stories w/ upper windows & belt course),
-- natural aspect-correct wall tiling (no 3x horizontal stretch!), foundation plinth,
-- gutters/downspouts, porch stoop/awning, brick chimney, and 7 crisp procedural roof styles:
--   gable | hip | shallow | flat_parapet (w/ HVAC) | steep_gambrel | burnt | snow.
-- Zero per-frame allocations, Kahlua2-safe Lua 5.1.

require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop_Architecture"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Conversation = PsychopatzCore.Conversation
local Arch = Conversation.BackdropArchitecture
local Roofing = Conversation.BackdropRoofing or {}
Conversation.BackdropRoofing = Roofing

local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min

local ROOF_PALETTES = {
    slate     = { 0.20, 0.22, 0.25 },
    brown     = { 0.32, 0.23, 0.16 },
    terracotta = { 0.44, 0.22, 0.16 },
    moss      = { 0.22, 0.29, 0.22 },
    metal     = { 0.38, 0.41, 0.45 },
    burnt     = { 0.14, 0.13, 0.12 },
    snow      = { 0.80, 0.85, 0.92 },
}

function Roofing.ClassifyArchType(roomNamesStr, hasGarage, wallKey)
    local r = string.lower(roomNamesStr or "")
    local wk = string.lower(wallKey or "")
    if r:find("church", 1, true) or wk:find("church", 1, true) then return "church" end
    if r:find("barn", 1, true) or wk:find("barn", 1, true) or wk:find("logs", 1, true) then return "barn" end
    if r:find("trailer", 1, true) or wk:find("trailer", 1, true) then return "trailer" end
    if hasGarage or r:find("garage", 1, true) or r:find("warehouse", 1, true) or r:find("factory", 1, true) then return "garage" end
    if r:find("diner", 1, true) or r:find("store", 1, true) or r:find("shop", 1, true) or r:find("office", 1, true)
        or r:find("bank", 1, true) or r:find("clinic", 1, true) or r:find("school", 1, true) or r:find("mall", 1, true)
        or r:find("restaurant", 1, true) or wk:find("commercial", 1, true)
    then return "commercial" end
    return "house"
end

function Roofing.ClassifyRoofStyle(roofKey, archType, isSnowCap)
    local lk = string.lower(roofKey or "")
    local palette = "slate"
    if lk:find("roofs_burnt", 1, true) then return "burnt", "burnt" end
    if isSnowCap or lk:find("e_roof_snow", 1, true) then palette = "snow"
    elseif lk:find("roofs_02", 1, true) or lk:find("roofs_30_02", 1, true) or lk:find("roofs_30_06", 1, true) then palette = "brown"
    elseif lk:find("roofs_03", 1, true) or lk:find("roofs_30_03", 1, true) then palette = "terracotta"
    elseif lk:find("roofs_04", 1, true) or lk:find("roofs_30_04", 1, true) then palette = "moss"
    elseif lk:find("roofs_05", 1, true) or archType == "commercial" or archType == "garage" or archType == "trailer" then palette = "metal" end

    if archType == "commercial" or archType == "garage" or archType == "trailer" then return "flat_parapet", palette end
    if archType == "barn" or archType == "church" then return "steep_gambrel", palette end
    if lk:find("roofs_shallow", 1, true) then return "shallow", palette end
    if lk:find("roofs_30_", 1, true) then return "hip", palette end
    return "gable", palette
end

local function drawRoofCourses(panel, style, palette, facX, facY, facW, roofH, minY, alpha, lr, lg, lb, isSnowCap)
    local pal = ROOF_PALETTES[isSnowCap and "snow" or palette] or ROOF_PALETTES.slate
    local rR, rG, rB = lr * pal[1], lg * pal[2], lb * pal[3]
    local eaveOv = (style == "flat_parapet") and 5 or 11
    -- Dark soffit shadow strip under overhanging eaves.
    panel:drawRect(facX - eaveOv + 2, facY, facW + eaveOv * 2 - 4, 4, alpha * 0.62, 0.02, 0.02, 0.03)
    panel:drawRect(facX - eaveOv, facY - 3, facW + eaveOv * 2, 4, alpha * 0.98, lr * (isSnowCap and 0.86 or 0.64), lg * (isSnowCap and 0.90 or 0.64), lb * (isSnowCap and 0.96 or 0.66))

    if style == "flat_parapet" then
        local paraH = max(8, floor(roofH * 0.56))
        local py = max(minY, facY - paraH)
        panel:drawRect(facX - 4, py, facW + 8, facY - py + 1, alpha * 0.98, rR * 0.90, rG * 0.90, rB * 0.92)
        panel:drawRect(facX - 6, max(minY, py - 2), facW + 12, 4, alpha * 0.98, lr * (isSnowCap and 0.88 or 0.54), lg * (isSnowCap and 0.92 or 0.55), lb * (isSnowCap and 0.98 or 0.58))
        -- Rooftop HVAC unit & vent pipes (makes warehouses/diners/stores unmistakably authentic!).
        local hvW = max(18, floor(facW * 0.09))
        local hvH = max(8, floor(paraH * 0.85))
        if facW >= 260 and py - hvH > minY then
            local hx1 = facX + floor(facW * 0.22)
            panel:drawRect(hx1, py - hvH, hvW, hvH, alpha * 0.96, lr * 0.44, lg * 0.46, lb * 0.48)
            panel:drawRect(hx1 + 3, py - hvH + 3, max(6, hvW - 6), 2, alpha * 0.65, 0.08, 0.09, 0.10)
            local px2 = facX + floor(facW * 0.72)
            panel:drawRect(px2, py - max(10, hvH + 3), 5, max(10, hvH + 3), alpha * 0.94, lr * 0.36, lg * 0.38, lb * 0.40)
            panel:drawRect(px2 - 2, py - max(10, hvH + 3) - 2, 9, 3, alpha * 0.94, lr * 0.52, lg * 0.54, lb * 0.56)
        end
        return
    end

    if style == "burnt" then
        local courses = 6
        local stepH = max(2, floor(roofH / courses))
        for i = 0, courses - 1 do
            local t = i / courses
            local rx = facX - eaveOv + floor(facW * t * 0.30)
            local rw = max(18, floor((facW + eaveOv * 2) * (1 - t * 0.60)))
            local ry = max(minY, facY - (i + 1) * stepH)
            if (i % 2) == 0 then
                panel:drawRect(rx, ry, rw, stepH + 1, alpha * 0.94, rR, rG, rB)
            else
                panel:drawRect(rx, ry, floor(rw * 0.68), stepH + 1, alpha * 0.88, rR * 1.15, rG * 1.05, rB)
            end
        end
        return
    end

    -- Crisp multi-course trapezoidal slope (10 thin courses = ZERO chunky stair-steps!).
    local courses = (style == "shallow") and 6 or ((style == "steep_gambrel") and 12 or 10)
    local effH = (style == "shallow") and max(12, floor(roofH * 0.68)) or ((style == "steep_gambrel") and floor(roofH * 1.24) or roofH)
    local cH = max(2, ceil(effH / courses))
    local taper = (style == "gable") and 0.44 or ((style == "steep_gambrel") and 0.36 or 0.30)
    for i = 0, courses - 1 do
        local u = i / max(1, courses - 1)
        local insetFrac
        if style == "steep_gambrel" then
            insetFrac = (u < 0.55) and (u * 0.28) or (0.154 + (u - 0.55) * 0.68)
        else
            insetFrac = u * taper
        end
        local rw = max(16, floor((facW + eaveOv * 2) * (1.0 - insetFrac * 2)))
        local rx = facX + floor((facW - rw) * 0.5)
        local ry = max(minY, facY - floor((i + 1) * (effH / courses)))
        local shade = 0.92 + u * 0.22
        panel:drawRect(rx, ry, rw, cH + 1, alpha * 0.98, min(1, rR * shade), min(1, rG * shade), min(1, rB * shade))
        -- Subtle shingle course seam every other row.
        if (i % 2) == 1 then
            panel:drawRect(rx + 2, ry + cH - 1, max(4, rw - 4), 1, alpha * 0.30, 0.04, 0.04, 0.05)
        end
    end
    -- Ridge cap strip along the peak.
    local topW = max(16, floor((facW + eaveOv * 2) * (1.0 - taper * 2)))
    panel:drawRect(facX + floor((facW - topW) * 0.5), max(minY, facY - effH - 2), topW, 3, alpha * 0.96, min(1, rR * 1.28), min(1, rG * 1.28), min(1, rB * 1.28))
end

local function drawHighRiseFacade(panel, snap, facX, y, facW, seamY, skyH, panX, alpha, lr, lg, lb, sky, archType, stories, isNight, hasPower)
    -- Towering facade extends straight to top edge y=0 when >= 4 stories (sells immense height!).
    local topY = (stories >= 4) and y or max(y + 1, seamY - floor(skyH * 0.96))
    local facH = max(56, seamY - topY)
    local bR, bG, bB = lr * 0.46, lg * 0.48, lb * 0.52
    panel:drawRect(facX, topY, facW, facH, alpha * 0.98, bR, bG, bB)
    -- Vertical steel mullions framing structural bays.
    local cols = max(3, min(6, floor(facW / 92)))
    local bayW = floor(facW / cols)
    for c = 0, cols do
        panel:drawRect(facX + c * bayW, topY, 4, facH, alpha * 0.92, bR * 0.72, bG * 0.74, bB * 0.78)
    end
    -- Lobby ground floor + horizontal concrete spandrels + capped <= 4x6 window grid!
    local lobbyH = max(36, floor(skyH * 0.42))
    local lobbyY = seamY - lobbyH
    panel:drawRect(facX, lobbyY - 4, facW, 6, alpha * 0.98, lr * 0.62, lg * 0.62, lb * 0.64)
    local rows = max(2, min(4, floor((lobbyY - topY) / 36)))
    local rowH = max(22, floor((lobbyY - topY) / rows))
    for r = 0, rows - 1 do
        local ry = lobbyY - (r + 1) * rowH
        panel:drawRect(facX, ry, facW, 4, alpha * 0.96, lr * 0.58, lg * 0.58, lb * 0.60)
        local winH = max(12, rowH - 11)
        local winW = max(16, bayW - 18)
        for c = 0, cols - 1 do
            local wx = facX + c * bayW + 10
            local wy = ry + 7
            local lit = isNight and hasPower and (((r * 7 + c * 5) % 3) ~= 0)
            if lit then
                panel:drawRect(wx, wy, winW, winH, alpha * 0.96, 0.96, 0.84, 0.54)
                panel:drawRect(wx + 2, wy + 2, max(4, winW - 4), 2, alpha * 0.55, 1.0, 0.95, 0.78)
            else
                Arch.DrawGradient(panel, wx, wy, winW, winH, alpha * 0.94, 2, sky.topR,sky.topG,sky.topB, sky.horR,sky.horG,sky.horB)
            end
        end
    end
    -- Ground-floor lobby glass double doors + striped awning.
    local awnW = max(46, floor(facW * 0.34))
    local awnX = facX + floor((facW - awnW) * 0.5 + panX * 0.14)
    local awnY = lobbyY + 2
    panel:drawRect(awnX, awnY, awnW, 10, alpha * 0.98, lr * 0.20, lg * 0.38, lb * 0.54)
    for sx = awnX + 6, awnX + awnW - 6, 12 do panel:drawRect(sx, awnY, 5, 10, alpha * 0.88, lr * 0.86, lg * 0.86, lb * 0.88) end
    local dW = max(28, floor(awnW * 0.54))
    local dH = max(26, lobbyH - 14)
    local dx = awnX + floor((awnW - dW) * 0.5)
    panel:drawRect(dx - 2, seamY - dH - 2, dW + 4, dH + 2, alpha * 0.96, 0.14, 0.16, 0.18)
    Arch.DrawGradient(panel, dx, seamY - dH, dW, dH, alpha * 0.94, 3, isNight and hasPower and 0.90 or sky.topR, isNight and hasPower and 0.78 or sky.topG, isNight and hasPower and 0.48 or sky.topB, isNight and hasPower and 0.70 or sky.horR, isNight and hasPower and 0.56 or sky.horG, isNight and hasPower and 0.30 or sky.horB)
    panel:drawRect(dx + floor(dW * 0.5) - 1, seamY - dH, 2, dH, alpha * 0.94, 0.14, 0.16, 0.18)
    -- Subtle upward atmospheric haze selling extreme verticality!
    panel:drawRect(facX, topY, facW, max(12, floor(facH * 0.26)), alpha * 0.18, sky.horR, sky.horG, sky.horB)
    if stories == 3 then
        panel:drawRect(facX - 5, max(y, topY - 4), facW + 10, 6, alpha * 0.98, lr * 0.62, lg * 0.64, lb * 0.66)
    end
end

function Roofing.DrawFacade(panel, snap, x, y, w, seamY, skyH, panX, alpha, lr, lg, lb, sky, isSnowCap, isNight)
    if not snap.exteriorWalls or #snap.exteriorWalls <= 0 then return end
    local b = snap.building
    local stories = (b and b.stories and b.stories >= 1) and b.stories or 1
    local archType = (b and b.archType) or (snap.hasGarage and "garage" or "house")
    local hasPower = (snap.hasPower ~= false)
    -- Respect real building footprint width softly clamped to viewport.
    local baseFrac = (w < 460) and 0.80 or ((b and b.footprintW and b.footprintW >= 10) and 0.72 or 0.60)
    local facW = floor(w * baseFrac)
    local facX = (snap.buildingSide < 0) and (x + floor(panX * 0.16)) or (x + w - facW + floor(panX * 0.16))

    if stories >= 3 then
        drawHighRiseFacade(panel, snap, facX, y, facW, seamY, skyH, panX, alpha, lr, lg, lb, sky, archType, stories, isNight == true, hasPower)
        return
    end

    local roofStyle, roofPalette = Roofing.ClassifyRoofStyle(b and b.roofKey or nil, archType, isSnowCap)
    local hasChimney = (b and b.hasChimney == true) or (archType == "house" and stories >= 2)
    local roofH = max(14, floor(skyH * ((roofStyle == "steep_gambrel") and 0.24 or 0.19)))
    local facH = max(56, min(seamY - y - roofH - 4, floor(skyH * ((stories >= 2) and 0.80 or 0.66))))
    local facY = seamY - facH

    -- Base wall fill + natural aspect-correct panel tiling (NO 3x horizontal stretch!).
    local targetTileW = max(52, min(116, floor(facH * ((stories >= 2) and 0.36 or 0.56))))
    local panelCount = max(2, min(10, ceil(facW / targetTileW)))
    local stepW = floor(facW / panelCount)
    local panelW = stepW + 6
    panel:drawRect(facX, facY, facW, facH, alpha * 0.98, lr * 0.44, lg * 0.44, lb * 0.46)
    for i = 0, panelCount - 1 do
        Arch.DrawUnshearedPanel(panel, snap.exteriorWalls[(i % #snap.exteriorWalls) + 1], facX + i * stepW, facY, panelW, facH, lr * 0.92, lg * 0.92, lb * 0.94, alpha * 0.98)
    end

    -- Brick chimney behind the roof ridge when applicable.
    if hasChimney and roofStyle ~= "flat_parapet" then
        local chW = max(12, floor(facW * 0.045))
        local chH = max(16, floor(roofH * 1.15))
        local chX = facX + floor(facW * 0.78)
        local chY = max(y + 1, facY - chH)
        panel:drawRect(chX, chY, chW, facY - chY, alpha * 0.98, lr * 0.46, lg * 0.22, lb * 0.16)
        panel:drawRect(chX - 2, chY, chW + 4, 4, alpha * 0.98, lr * 0.58, lg * 0.54, lb * 0.50)
    end

    -- Procedural multi-course roof.
    drawRoofCourses(panel, roofStyle, roofPalette, facX, facY, facW, roofH, y + 1, alpha, lr, lg, lb, isSnowCap)
    -- Church steeple spire & attic vent louver accents.
    if archType == "church" then
        local spX = facX + floor(facW * 0.5)
        panel:drawRect(spX - 8, max(y + 2, facY - roofH - 16), 16, 16, alpha * 0.98, lr * 0.86, lg * 0.86, lb * 0.84)
        panel:drawRect(spX - 1, max(y, facY - roofH - 28), 3, 14, alpha * 0.98, lr * 0.92, lg * 0.86, lb * 0.68)
        panel:drawRect(spX - 5, max(y + 2, facY - roofH - 24), 11, 2, alpha * 0.98, lr * 0.92, lg * 0.86, lb * 0.68)
    elseif archType == "house" and roofStyle == "gable" and roofH >= 18 then
        panel:drawRect(facX + floor(facW * 0.5) - 6, max(y + 2, facY - floor(roofH * 0.62)), 12, 7, alpha * 0.90, lr * 0.28, lg * 0.28, lb * 0.30)
    end

    -- Downspouts & foundation plinth skirt gluing building solidly to ground.
    panel:drawRect(facX + 2, facY, 4, facH, alpha * 0.78, lr * 0.26, lg * 0.28, lb * 0.30)
    panel:drawRect(facX + facW - 6, facY, 4, facH, alpha * 0.78, lr * 0.26, lg * 0.28, lb * 0.30)
    local plinthH = max(5, floor(facH * 0.08))
    panel:drawRect(facX - 1, seamY - plinthH, facW + 2, plinthH, alpha * 0.94, lr * 0.34, lg * 0.34, lb * 0.36)
    panel:drawRect(facX, seamY - 3, facW, 3, alpha * 0.55, 0.02, 0.02, 0.03)

    -- 2-story horizontal belt course & upper-story windows (power-aware lit panes at night!).
    local storyH = (stories >= 2) and floor(facH * 0.50) or facH
    if stories >= 2 then
        local divY = seamY - storyH
        panel:drawRect(facX - 2, divY - 2, facW + 4, 4, alpha * 0.92, lr * 0.62, lg * 0.60, lb * 0.58)
        local uWinCount = (facW >= 420) and 3 or 2
        local uw = max(18, min(38, floor(storyH * 0.52)))
        local uh = max(20, floor(storyH * 0.58))
        local uy = facY + floor((storyH - uh) * 0.52)
        for u = 1, uWinCount do
            local ux = facX + floor((facW * u) / (uWinCount + 1) - uw * 0.5 + panX * 0.10)
            if archType == "house" then
                panel:drawRect(ux - 5, uy, 4, uh, alpha * 0.92, lr * 0.16, lg * 0.24, lb * 0.22)
                panel:drawRect(ux + uw + 1, uy, 4, uh, alpha * 0.92, lr * 0.16, lg * 0.24, lb * 0.22)
            end
            panel:drawRect(ux - 2, uy - 2, uw + 4, uh + 4, alpha * 0.96, lr * 0.34, lg * 0.28, lb * 0.22)
            if isNight and hasPower and (u % 2 == 1) then
                panel:drawRect(ux, uy, uw, uh, alpha * 0.96, 0.98, 0.84, 0.52)
            else
                Arch.DrawGradient(panel, ux, uy, uw, uh, alpha * 0.98, 4, sky.topR,sky.topG,sky.topB, sky.midR,sky.midG,sky.midB, sky.horR,sky.horG,sky.horB)
            end
            panel:drawRect(ux + floor(uw * 0.5) - 1, uy, 2, uh, alpha * 0.92, lr * 0.38, lg * 0.32, lb * 0.26)
            panel:drawRect(ux, uy + floor(uh * 0.5) - 1, uw, 2, alpha * 0.92, lr * 0.38, lg * 0.32, lb * 0.26)
            panel:drawRect(ux - 3, uy + uh, uw + 6, 3, alpha * 0.94, lr * 0.56, lg * 0.54, lb * 0.52)
        end
    end

    -- Ground-story doors & windows (NEVER leave a blank faceless wall when a building is detected!).
    local extDoors = snap.exteriorDoors
    local extWins = snap.exteriorWindows
    local winLit = (isNight == true) and hasPower
    if (not extWins or #extWins == 0) and (not extDoors or #extDoors == 0) then
        local synthDoor = { { kind = (archType == "garage") and "garage" or ((archType == "commercial") and "glass" or "wood") } }
        local synthWin = { { kind = "window" } }
        Arch.DrawOpeningsOnWall(panel, synthDoor, synthWin, facX, facW, seamY, storyH, panX * 0.25, alpha, lr * 0.94, lg * 0.94, lb * 0.96, sky, archType == "house", false, nil, 0, winLit)
    else
        Arch.DrawOpeningsOnWall(panel, extDoors, extWins, facX, facW, seamY, storyH, panX * 0.25, alpha, lr * 0.94, lg * 0.94, lb * 0.96, sky, archType == "house", false, nil, 0, winLit)
    end
    -- Storefront striped awning over commercial glass entry.
    if archType == "commercial" then
        local awW = max(48, floor(facW * 0.26))
        local awX = facX + floor(facW * 0.5 - awW * 0.5 + panX * 0.16)
        local awY = seamY - floor(storyH * 0.86)
        panel:drawRect(awX, awY, awW, 9, alpha * 0.98, lr * 0.68, lg * 0.20, lb * 0.18)
        for sx = awX + 6, awX + awW - 6, 12 do panel:drawRect(sx, awY, 5, 9, alpha * 0.90, lr * 0.88, lg * 0.86, lb * 0.82) end
    end
end

return Roofing
