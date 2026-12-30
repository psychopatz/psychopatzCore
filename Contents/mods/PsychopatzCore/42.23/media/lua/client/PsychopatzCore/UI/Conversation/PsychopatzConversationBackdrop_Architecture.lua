-- Architectural layer renderer for PsychopatzConversationBackdrop.
-- Handles un-sheared single-face walls, straight aligned doors & windows,
-- continuous indoor counters, grounded 6-step staircases, un-sheared wall art
-- with vertical stacking, wainscoting, and night ambient lamp/TV/fire glows.
-- Zero per-frame table allocations, zero hot-path pcalls, Kahlua2-safe Lua 5.1.

require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop_Props_Mounts"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Conversation = PsychopatzCore.Conversation
local Mounts = Conversation.BackdropPropsMounts
local Arch = Conversation.BackdropArchitecture or {}
Conversation.BackdropArchitecture = Arch

local floor, ceil, max, min, abs, sin = math.floor, math.ceil, math.max, math.min, math.abs, math.sin
local function clamp(v, lo, hi) local n = tonumber(v) or lo; return n < lo and lo or (n > hi and hi or n) end
local function lerp(a, b, t) return a + (b - a) * t end

local CEIL_STRIPS = 5
local WINDOW_SLOTS = { 0.39, 0.16 }
local DOOR_SLOTS = { 0.61, 0.84 }
local WALL_ART_SLOTS = { 0.18, 0.82, 0.50 }

function Arch.DrawGradient(panel, x, y, w, h, alpha, strips, r1,g1,b1, r2,g2,b2, r3,g3,b3)
    local stripH = ceil(h / strips)
    for i = 0, strips - 1 do
        local sy = y + floor(i * h / strips)
        local sh = (i == strips - 1) and (y + h - sy) or max(1, stripH)
        local t = (strips > 1) and (i / (strips - 1)) or 0
        if r3 ~= nil then
            if t < 0.5 then local f = t * 2; panel:drawRect(x, sy, w, sh, alpha, lerp(r1,r2,f), lerp(g1,g2,f), lerp(b1,b2,f))
            else local f = (t - 0.5) * 2; panel:drawRect(x, sy, w, sh, alpha, lerp(r2,r3,f), lerp(g2,g3,f), lerp(b2,b3,f)) end
        else panel:drawRect(x, sy, w, sh, alpha, lerp(r1,r2,t), lerp(g1,g2,t), lerp(b1,b2,t)) end
    end
end

-- UIElement.DrawTexture(tex, x1..y4, r,g,b,a) sends raw screen coordinates to SpriteRenderer
-- without adding getAbsoluteX/Y (unlike drawRect, drawTextureScaled, and setStencilRect).
function Arch.GetPanelScreenOffset(panel)
    if not panel then return 0, 0 end
    local ox = (type(panel.getAbsoluteX) == "function") and (tonumber(panel:getAbsoluteX()) or 0) or 0
    local oy = (type(panel.getAbsoluteY) == "function") and (tonumber(panel:getAbsoluteY()) or 0) or 0
    return ox, oy
end

function Arch.DrawQuad(panel, tex, x1, y1, x2, y2, x3, y3, x4, y4, r, g, b, a)
    local drawQuad = panel and panel.drawTextureAllPoint or nil
    if type(drawQuad) ~= "function" then return false end
    local ox, oy = Arch.GetPanelScreenOffset(panel)
    drawQuad(panel, tex,
        x1 + ox, y1 + oy,
        x2 + ox, y2 + oy,
        x3 + ox, y3 + oy,
        x4 + ox, y4 + oy,
        r, g, b, a)
    return true
end

-- Exact 2:1 affine un-shear for ANY single-face PZ wall sprite (WallN or WallW, vanilla or modded).
-- NEVER clamps y1..y4 (clamping caused diagonal sawtooth gaps above the baseboard!).
function Arch.DrawUnshearedPanel(panel, asset, panelX, panelY, panelW, panelH, lr, lg, lb, alpha)
    if type(panel.drawTextureAllPoint) ~= "function" then
        if panel.drawTextureScaled then panel:drawTextureScaled(asset.tex, panelX, panelY, panelW, panelH, alpha, lr, lg, lb) end
        return
    end
    local oh = (asset.oh and asset.oh > 0) and asset.oh or (asset.th or 256)
    local ts = (oh >= 192) and 2 or 1
    local tw = max(1, asset.tw or (32 * ts))
    local th = max(1, asset.th or (96 * ts))
    -- Real Tiles2x.pack wall slant is (tw - 4*ts) * 0.48 (~28px on 66x227 walls).
    local skewPx = min(th * 0.34, max(0, tw - 4 * ts) * 0.48)
    local skewFrac = skewPx / th
    local shiftY = panelH * skewFrac / max(0.25, 1.0 - skewFrac)
    local isN = (asset.isNorth ~= false)
    local y1, y2, y3, y4
    if isN then
        -- WallN slants DOWN right (L=[1,196] R=[29,224]): lift right side up.
        y1, y2, y3, y4 = panelY, panelY - shiftY, panelY + panelH, panelY + panelH + shiftY
    else
        -- WallW slants UP right (L=[29,224] R=[1,196]): lift left side up.
        y1, y2, y3, y4 = panelY - shiftY, panelY, panelY + panelH + shiftY, panelY + panelH
    end
    Arch.DrawQuad(panel, asset.tex, panelX, y1, panelX + panelW, y2, panelX + panelW, y3, panelX, y4, lr, lg, lb, alpha)
end

local function drawCleanDoor(panel, door, dx, dy, dW, dH, wallBotY, alpha, lr, lg, lb, sky, isHouseExterior)
    local style = door.kind or "wood"
    panel:drawRect(dx - 3, dy - 3, dW + 6, dH + 3, alpha * 0.90, lr * 0.18, lg * 0.18, lb * 0.20)
    if isHouseExterior then
        panel:drawRect(dx - 6, dy - 6, dW + 12, 5, alpha * 0.94, lr * 0.16, lg * 0.17, lb * 0.20)
        panel:drawRect(dx - 8, wallBotY - 3, dW + 16, 6, alpha * 0.94, lr * 0.54, lg * 0.54, lb * 0.52)
    end
    if style == "garage" then
        panel:drawRect(dx, dy, dW, dH, alpha * 0.98, lr * 0.62, lg * 0.62, lb * 0.60)
        for ry = dy + 5, wallBotY - 4, 6 do panel:drawRect(dx + 2, ry, dW - 4, 1, alpha * 0.36, 0.08, 0.08, 0.10) end
    elseif style == "glass" then
        panel:drawRect(dx, dy, dW, dH, alpha * 0.96, lr * 0.34, lg * 0.36, lb * 0.38)
        local gx, gy, gw, gh = dx + 4, dy + 4, max(8, dW - 8), max(12, dH - 12)
        Arch.DrawGradient(panel, gx, gy, gw, gh, alpha * 0.96, 4, sky.topR,sky.topG,sky.topB, sky.horR,sky.horG,sky.horB)
        panel:drawRect(gx + 1, gy + 1, max(4, floor(gw * 0.38)), max(6, floor(gh * 0.55)), alpha * 0.18, 0.92, 0.96, 1.0)
        panel:drawRect(dx, dy + floor(dH * 0.56), dW, 3, alpha * 0.85, lr * 0.26, lg * 0.26, lb * 0.28)
    elseif style == "metal" then
        panel:drawRect(dx, dy, dW, dH, alpha * 0.98, lr * 0.44, lg * 0.46, lb * 0.48)
        panel:drawRect(dx + 3, dy + 3, dW - 6, dH - 6, alpha * 0.28, 0.04, 0.05, 0.06)
        panel:drawRect(dx + 2, dy + floor(dH * 0.50), dW - 4, 2, alpha * 0.35, 0.06, 0.06, 0.08)
    else
        panel:drawRect(dx, dy, dW, dH, alpha * 0.98, lr * 0.48, lg * 0.36, lb * 0.24)
        local insetW = max(6, floor((dW - 10) * 0.44))
        panel:drawRect(dx + 4, dy + 6, insetW, floor(dH * 0.36), alpha * 0.26, 0.08, 0.05, 0.03)
        panel:drawRect(dx + dW - 4 - insetW, dy + 6, insetW, floor(dH * 0.36), alpha * 0.26, 0.08, 0.05, 0.03)
        panel:drawRect(dx + 4, dy + floor(dH * 0.50), insetW, floor(dH * 0.36), alpha * 0.26, 0.08, 0.05, 0.03)
        panel:drawRect(dx + dW - 4 - insetW, dy + floor(dH * 0.50), insetW, floor(dH * 0.36), alpha * 0.26, 0.08, 0.05, 0.03)
    end
    if style ~= "garage" then
        panel:drawRect(dx + dW - 7, dy + floor(dH * 0.52), 4, 4, alpha * 0.92, lr * 0.82, lg * 0.72, lb * 0.38)
    end
end

function Arch.DrawOpeningsOnWall(panel, doors, windows, zoneX, zoneW, wallBotY, wallH, panX, alpha, lr, lg, lb, sky, isHouseExterior, hasCurtains, weather, anchorZ, windowLit)
    local narrow = (zoneW < 340)
    if doors and #doors > 0 then
        local dLim = min(#doors, (narrow or isHouseExterior) and 1 or #DOOR_SLOTS)
        for i = 1, dLim do
            local door = doors[i]
            local style = door.kind or "wood"
            local dH = max(36, floor(wallH * ((style == "garage") and 0.78 or 0.80)))
            local wRatio = (style == "garage") and 1.18 or ((style == "glass") and 0.56 or 0.48)
            local dW = max(24, floor(dH * wRatio))
            local slotX = isHouseExterior and 0.50 or (narrow and 0.28 or DOOR_SLOTS[i])
            local dx = zoneX + floor(zoneW * slotX - dW * 0.5 + panX * 0.24)
            drawCleanDoor(panel, door, dx, wallBotY - dH, dW, dH, wallBotY, alpha, lr, lg, lb, sky, isHouseExterior)
        end
    end
    if windows and #windows > 0 then
        local wLim = min(#windows, narrow and 1 or #WINDOW_SLOTS)
        local sillY = wallBotY - floor(wallH * 0.28)
        for i = 1, wLim do
            local winH = max(26, floor(wallH * 0.46))
            local winW = max(28, floor(winH * 0.84))
            local slotX = isHouseExterior and ((i == 1) and (narrow and 0.76 or 0.22) or 0.78) or (narrow and 0.66 or WINDOW_SLOTS[i])
            local wx = zoneX + floor(zoneW * slotX - winW * 0.5 + panX * 0.26)
            local wy = sillY - winH
            if isHouseExterior then
                local shW = max(5, floor(winW * 0.20))
                panel:drawRect(wx - shW - 2, wy, shW, winH, alpha * 0.92, lr * 0.16, lg * 0.24, lb * 0.22)
                panel:drawRect(wx + winW + 2, wy, shW, winH, alpha * 0.92, lr * 0.16, lg * 0.24, lb * 0.22)
            end
            local fColR, fColG, fColB = lr * 0.34, lg * 0.28, lb * 0.22
            panel:drawRect(wx - 2, wy - 2, winW + 4, winH + 4, alpha * 0.96, fColR, fColG, fColB)
            local pad = 4
            local gx, gy, gw, gh = wx + pad, wy + pad, max(10, winW - pad * 2), max(10, winH - pad * 2)
            if windowLit then
                panel:drawRect(gx, gy, gw, gh, alpha * 0.98, 0.98, 0.84, 0.52)
            else
                Arch.DrawGradient(panel, gx, gy, gw, gh, alpha * 0.98, 5, sky.topR,sky.topG,sky.topB, sky.midR,sky.midG,sky.midB, sky.horR,sky.horG,sky.horB)
                if (sky.starAlpha or 0) > 0.18 then
                    local sa = sky.starAlpha * alpha
                    panel:drawRect(gx + floor(gw * 0.22), gy + floor(gh * 0.20), 2, 2, sa * 0.85, 0.95, 0.97, 1.0)
                    panel:drawRect(gx + floor(gw * 0.68), gy + floor(gh * 0.16), 2, 2, sa * 0.72, 0.95, 0.97, 1.0)
                    panel:drawRect(gx + floor(gw * 0.44), gy + floor(gh * 0.34), 1, 1, sa * 0.68, 0.92, 0.96, 1.0)
                end
                -- High-altitude windows (z >= 1) show distant sky/rooftops instead of ground lawn!
                if (anchorZ or 0) >= 1 then
                    panel:drawRect(gx, gy + floor(gh * 0.80), gw, max(3, ceil(gh * 0.20)), alpha * 0.60, sky.horR * 0.44, sky.horG * 0.46, sky.horB * 0.52)
                else
                    panel:drawRect(gx, gy + floor(gh * 0.74), gw, max(4, ceil(gh * 0.26)), alpha * 0.78, sky.horR * 0.22, sky.horG * 0.28, sky.horB * 0.22)
                end
                -- Subtle rain/snow streaks visible outside indoor window glass!
                if (not isHouseExterior) and weather then
                    if weather.rain and weather.rain > 0.15 then
                        local ra = alpha * math.min(0.65, weather.rain * 0.60)
                        for ri = 0, 3 do
                            local rx = gx + 3 + ((ri * 11) % max(4, gw - 6))
                            local ry = gy + 2 + ((ri * 9) % max(4, gh - 12))
                            panel:drawRect(rx, ry, 1, 9, ra, 0.80, 0.88, 0.98)
                        end
                    elseif weather.snow and weather.snow > 0.15 then
                        local sa = alpha * math.min(0.75, weather.snow * 0.72)
                        for si = 0, 4 do
                            local sx = gx + 3 + ((si * 9) % max(4, gw - 6))
                            local sy = gy + 3 + ((si * 13) % max(4, gh - 6))
                            panel:drawRect(sx, sy, 2, 2, sa, 0.94, 0.96, 1.0)
                        end
                    end
                    if weather.fog and weather.fog > 0.25 then
                        panel:drawRect(gx, gy, gw, gh, alpha * math.min(0.36, weather.fog * 0.34), 0.78, 0.82, 0.86)
                    end
                end
            end
            panel:drawRect(gx + 2, gy + 2, max(4, floor(gw * 0.34)), max(4, floor(gh * 0.56)), alpha * 0.20, 0.92, 0.96, 1.0)
            panel:drawRect(wx + floor(winW * 0.5) - 1, gy, 3, gh, alpha * 0.94, fColR * 1.15, fColG * 1.15, fColB * 1.15)
            panel:drawRect(gx, wy + floor(winH * 0.5) - 1, gw, 3, alpha * 0.94, fColR * 1.15, fColG * 1.15, fColB * 1.15)
            panel:drawRect(wx - 4, sillY - 1, winW + 8, 5, alpha * 0.92, lr * 0.56, lg * 0.54, lb * 0.52)
            if (not isHouseExterior) and hasCurtains then
                local cW = max(6, floor(winW * 0.24))
                local cR, cG, cB = lr * 0.68, lg * 0.64, lb * 0.56
                panel:drawRect(wx - cW + 2, wy - 4, cW, winH + 10, alpha * 0.94, cR, cG, cB)
                panel:drawRect(wx + winW - 2, wy - 4, cW, winH + 10, alpha * 0.94, cR, cG, cB)
                panel:drawRect(wx - cW, wy - 5, winW + cW * 2, 3, alpha * 0.96, lr * 0.30, lg * 0.24, lb * 0.18)
            end
        end
    end
end

local function drawCounterSegment(panel, rx, rw, cy, cH, wallBotY, step, alpha, bR, bG, bB, tR, tG, tB)
    if rw <= 8 then return end
    panel:drawRect(rx, cy, rw, cH, alpha * 0.98, bR, bG, bB)
    panel:drawRect(rx, cy - 3, rw, 5, alpha * 0.98, tR, tG, tB)
    panel:drawRect(rx, cy - 3, rw, 1, alpha * 0.34, 1.0, 0.98, 0.94)
    panel:drawRect(rx, cy + 2, rw, 2, alpha * 0.48, 0.02, 0.02, 0.02)
    panel:drawRect(rx, cy + floor(cH * 0.26), rw, 2, alpha * 0.38, 0.02, 0.02, 0.02)
    panel:drawRect(rx, wallBotY - 5, rw, 5, alpha * 0.78, 0.02, 0.02, 0.02)
    for px = rx + step, rx + rw - 4, step do panel:drawRect(px, cy + 4, 2, cH - 9, alpha * 0.38, 0.02, 0.02, 0.02) end
end

local function drawCounterRun(panel, snap, backX, backW, wallBotY, wallH, panX, alpha, lr, lg, lb)
    if not snap.hasCounter then return end
    local cH = max(24, floor(wallH * 0.36))
    local cy = wallBotY - cH
    local isComm = (snap.counterStyle == "commercial")
    local bR, bG, bB = isComm and (lr*0.50) or (lr*0.24), isComm and (lg*0.50) or (lg*0.17), isComm and (lb*0.48) or (lb*0.12)
    local tR, tG, tB = isComm and (lr*0.80) or (lr*0.64), isComm and (lg*0.82) or (lg*0.58), isComm and (lb*0.84) or (lb*0.50)
    local hasDoor = (snap.doors and #snap.doors > 0)
    local gapStart, gapEnd = backX + backW, backX + backW
    if hasDoor then
        local dH = max(36, floor(wallH * 0.80))
        local dW = max(24, floor(dH * 0.48))
        local dSlot = (backW < 340) and 0.28 or DOOR_SLOTS[1]
        local dx = backX + floor(backW * dSlot - dW * 0.5 + panX * 0.24)
        gapStart, gapEnd = dx - 4, dx + dW + 4
    end
    local step = max(24, floor(backW * 0.06))
    drawCounterSegment(panel, backX, max(0, min(backX + backW, gapStart) - backX), cy, cH, wallBotY, step, alpha, bR, bG, bB, tR, tG, tB)
    if hasDoor and gapEnd < backX + backW then
        local rX = max(backX, gapEnd)
        drawCounterSegment(panel, rX, (backX + backW) - rX, cy, cH, wallBotY, step, alpha, bR, bG, bB, tR, tG, tB)
    end
end

local function drawStaircase(panel, snap, backX, backW, wallBotY, wallH, panX, alpha, lr, lg, lb)
    if not snap.hasStairs then return end
    local steps = 6
    local stW = max(54, floor(backW * ((backW < 340) and 0.34 or 0.16)))
    local stH = max(46, floor(wallH * 0.78))
    local onLeft = (snap.stairsSide or -1) < 0
    local stX = onLeft and (backX + floor(panX * 0.18)) or (backX + backW - stW + floor(panX * 0.18))
    local stepW, stepH = max(6, floor(stW / steps)), max(6, floor(stH / steps))
    local tR, tG, tB = lr * 0.44, lg * 0.30, lb * 0.18
    local rR, rG, rB = lr * 0.28, lg * 0.19, lb * 0.11
    local sR, sG, sB = lr * 0.20, lg * 0.14, lb * 0.08
    for i = 0, steps - 1 do
        local colH = stepH * (i + 1)
        local cx = onLeft and (stX + (steps - 1 - i) * stepW) or (stX + i * stepW)
        local cy = wallBotY - colH
        panel:drawRect(cx, cy, stepW + 1, colH, alpha * 0.98, rR, rG, rB)
        panel:drawRect(cx - 1, cy, stepW + 2, 4, alpha * 0.98, tR, tG, tB)
        panel:drawRect(cx, cy + 4, stepW, 2, alpha * 0.36, 0.02, 0.01, 0.01)
    end
    local postX = onLeft and (stX + stW - 4) or stX
    local postH = max(24, floor(stepH * 3.2))
    panel:drawRect(postX, wallBotY - postH, 5, postH, alpha * 0.98, sR, sG, sB)
    panel:drawRect(postX - 1, wallBotY - postH - 2, 7, 4, alpha * 0.98, tR, tG, tB)
    panel:drawRect(stX, wallBotY - 2, stW, 5, alpha * 0.56, 0.01, 0.01, 0.01)
end

local function drawSingleWallArt(panel, a, fx, fy, boxW, boxH, lr, lg, lb, alpha)
    panel:drawRect(fx + 2, fy + 3, boxW + 2, boxH + 2, alpha * 0.28, 0.01, 0.01, 0.02)
    local drawQuad = panel.drawTextureAllPoint
    local tw, th = max(1, a.tw or 32), max(1, a.th or 64)
    local oh = (a.oh and a.oh > 0) and a.oh or 256
    if a.isIsoWallArt == true and type(drawQuad) == "function" then
        local skewFrac = clamp((tw * 0.5) / th, 0, 0.42)
        local shiftY = boxH * skewFrac / max(0.2, 1.0 - skewFrac)
        local skewRight = ((a.ox or 0) + tw * 0.5) >= (oh * 0.225)
        local y1, y2, y3, y4
        if skewRight then y1, y2, y3, y4 = fy, fy - shiftY, fy + boxH, fy + boxH + shiftY
        else y1, y2, y3, y4 = fy - shiftY, fy, fy + boxH + shiftY, fy + boxH end
        Arch.DrawQuad(panel, a.tex, fx, y1, fx + boxW, y2, fx + boxW, y3, fx, y4, lr, lg, lb, alpha * 0.98)
    else
        panel:drawRect(fx - 2, fy - 2, boxW + 4, boxH + 4, alpha * 0.96, lr * 0.24, lg * 0.16, lb * 0.10)
        if panel.drawTextureScaled then panel:drawTextureScaled(a.tex, fx, fy, boxW, boxH, alpha * 0.98, lr, lg, lb) end
    end
end

local function drawWallArt(panel, snap, backX, backW, wallBotY, wallH, panX, alpha, lr, lg, lb)
    local art = snap.wallArt
    if not art or #art <= 0 then return end
    local denseUpper = (snap.upperCabs and #snap.upperCabs >= 2)
    local narrow = (backW < 340)
    local hasWin = (snap.windows and #snap.windows > 0)
    local hasDoor = (snap.doors and #snap.doors > 0)
    local lim = min(#art, (denseUpper or narrow) and 1 or 3)
    local slotCount, firstFreeX = 0, nil
    for s = 1, #WALL_ART_SLOTS do
        local frac = WALL_ART_SLOTS[s]
        local clash = false
        if snap.hasStairs and ((snap.stairsSide < 0 and frac < 0.26) or (snap.stairsSide >= 0 and frac > 0.74)) then clash = true end
    if snap.upperCabs and #snap.upperCabs > 0 and (frac < 0.35 or frac > 0.60) then clash = true end
        if hasDoor and abs(frac - DOOR_SLOTS[1]) < 0.12 then clash = true end
        if hasWin and abs(frac - WINDOW_SLOTS[1]) < 0.12 then clash = true end
        if (not clash) or narrow then slotCount = slotCount + 1; if not firstFreeX then firstFreeX = frac end end
    end
    local willStack = (not narrow) and (lim > slotCount) and (wallH >= 110) and (firstFreeX ~= nil)
    local centerY = wallBotY - floor(wallH * (denseUpper and 0.50 or 0.58))
    local used = 0
    for s = 1, #WALL_ART_SLOTS do
        if used >= lim then break end
        local frac = WALL_ART_SLOTS[s]
        local clash = false
        if snap.hasStairs and ((snap.stairsSide < 0 and frac < 0.26) or (snap.stairsSide >= 0 and frac > 0.74)) then clash = true end
    if snap.upperCabs and #snap.upperCabs > 0 and (frac < 0.35 or frac > 0.60) then clash = true end
        if hasDoor and abs(frac - DOOR_SLOTS[1]) < 0.12 then clash = true end
        if hasWin and abs(frac - WINDOW_SLOTS[1]) < 0.12 then clash = true end
        if (not clash) or narrow then
            used = used + 1
            local a = art[used]
            local tw, th = max(1, a.tw or 32), max(1, a.th or 64)
            local aspect = clamp((tw * 1.40) / max(1, th - tw * 0.5), 0.58, 1.45)
            local isStackTop = willStack and (used == 1)
            local boxH = max(22, floor(wallH * (isStackTop and 0.27 or 0.34)))
            local boxW = max(20, floor(boxH * aspect))
            local cy = isStackTop and (wallBotY - floor(wallH * 0.72)) or centerY
            local fx = backX + floor(backW * frac - boxW * 0.5 + panX * 0.24)
            local fy = cy - floor(boxH * 0.5)
            drawSingleWallArt(panel, a, fx, fy, boxW, boxH, lr, lg, lb, alpha)
            if isStackTop and used < lim then
                used = used + 1
                local b = art[used]
                local btw, bth = max(1, b.tw or 32), max(1, b.th or 64)
                local baspect = clamp((btw * 1.40) / max(1, bth - btw * 0.5), 0.58, 1.45)
                local bh = max(22, floor(wallH * 0.27))
                local bw = max(20, floor(bh * baspect))
                local bx = backX + floor(backW * frac - bw * 0.5 + panX * 0.24)
                local by = wallBotY - floor(wallH * 0.36) - floor(bh * 0.5)
                if by < (fy + boxH + 8) then by = fy + boxH + 8 end
                if (by + bh) <= (wallBotY - 6) then drawSingleWallArt(panel, b, bx, by, bw, bh, lr, lg, lb, alpha) end
            end
        end
    end
end

-- Soft ambient room glow when indoors & dark near a lamp, fireplace/stove, or TV (zero allocs!).
local function drawInteriorAmbientGlow(panel, snap, backX, backW, y, wallH, alpha, isNight, tSec)
    if not snap.hasAmbientLight or not isNight then return end
    local kind = snap.ambientLightKind
    local gxFrac = ((snap.ambientLightSide or -1) < 0) and 0.24 or 0.76
    local gcx = backX + floor(backW * gxFrac)
    local gcy = y + floor(wallH * 0.42)
    local gR, gG, gB, pulse = 1.0, 0.80, 0.46, 1.0
    if kind == "fire" then
        gR, gG, gB = 1.0, 0.56, 0.22
        pulse = 0.84 + 0.16 * sin(tSec * 6.5)
    elseif kind == "tv" then
        gR, gG, gB = 0.50, 0.76, 1.0
        pulse = 0.90 + 0.10 * sin(tSec * 4.2)
    end
    local rOuter = max(48, floor(wallH * 0.85))
    local rInner = max(26, floor(wallH * 0.46))
    panel:drawRect(gcx - rOuter, max(y, gcy - floor(rOuter * 0.65)), rOuter * 2, min(wallH, floor(rOuter * 1.3)), alpha * 0.08 * pulse, gR, gG, gB)
    panel:drawRect(gcx - rInner, max(y, gcy - floor(rInner * 0.65)), rInner * 2, min(wallH, floor(rInner * 1.3)), alpha * 0.13 * pulse, gR, gG, gB)
end

local function isWallSlotBlocked(snap, frac, narrow)
    if narrow then return false end
    if snap.hasStairs and ((snap.stairsSide < 0 and frac < 0.26) or (snap.stairsSide >= 0 and frac > 0.74)) then return true end
    if snap.doors and #snap.doors > 0 and abs(frac - DOOR_SLOTS[1]) < 0.12 then return true end
    if snap.windows and #snap.windows > 0 and abs(frac - WINDOW_SLOTS[1]) < 0.12 then return true end
    return false
end

local function drawUpperCabinetsAndMounts(panel, snap, backX, backW, wallBotY, wallH, panX, alpha, lr, lg, lb)
    local narrow = (backW < 340)
    -- 1. HIGH_WALL_CAB tier (upper kitchen cabinets & range hoods aligned above counter line!).
    local upper = snap.upperCabs
    if upper and #upper > 0 then
        local cabH = max(24, floor(wallH * 0.30))
        local cabY = wallBotY - floor(wallH * 0.92)
        local lim = min(#upper, narrow and 2 or 5)
        local slots = { 0.16, 0.30, 0.64, 0.78, 0.89 }
        local used = 0
        for s = 1, #slots do
            if used >= lim then break end
            local frac = slots[s]
            if not isWallSlotBlocked(snap, frac, narrow) then
                used = used + 1
                local a = upper[used]
                if not a then break end
                local dw = max(26, floor(cabH * Mounts.AspectFor(a.kind)))
                local dx = backX + floor(backW * frac - dw * 0.5 + panX * 0.22)
                Mounts.Draw(panel, a.kind, dx, cabY, dw, cabH, lr, lg, lb, alpha)
            end
        end
    end
    -- 2. SURFACE_TOP tier (microwaves, coffee makers, toasters, radios, lamps seated FLUSH on counter top!).
    local surf = snap.surfaceProps
    if surf and #surf > 0 and snap.hasCounter then
        local cH = max(24, floor(wallH * 0.38))
        local counterTopY = wallBotY - cH - 3
        local lim = min(#surf, narrow and 2 or 4)
        local slots = { 0.16, 0.30, 0.72, 0.86 }
        local used = 0
        for s = 1, #slots do
            if used >= lim then break end
            local frac = slots[s]
            if not (snap.doors and #snap.doors > 0 and abs(frac - DOOR_SLOTS[1]) < 0.11) then
                used = used + 1
                local a = surf[used]
                if not a then break end
                local dh = max(16, floor(wallH * 0.18))
                local dw = max(16, floor(dh * Mounts.AspectFor(a.kind)))
                local dx = backX + floor(backW * frac - dw * 0.5 + panX * 0.24)
                panel:drawRect(dx + 1, counterTopY - 2, dw - 2, 3, alpha * 0.38, 0.02, 0.02, 0.03)
                Mounts.Draw(panel, a.kind, dx, counterTopY - dh, dw, dh, lr, lg, lb, alpha)
            end
        end
    end
    -- 3. MID_WALL_MOUNT tier (wall TVs, shelves, clocks, mirrors in collision-free slots!).
    local mounts = snap.wallMounts
    if mounts and #mounts > 0 then
        local lim = min(#mounts, narrow and 1 or 4)
        local slots = { 0.20, 0.38, 0.68, 0.84 }
        local used = 0
        for s = 1, #slots do
            if used >= lim then break end
            local frac = slots[s]
            if not isWallSlotBlocked(snap, frac, narrow) then
                used = used + 1
                local a = mounts[used]
                if not a then break end
                local dh = max(20, floor(wallH * ((a.kind == "clock") and 0.18 or 0.26)))
                local dw = max(18, floor(dh * Mounts.AspectFor(a.kind)))
                local cy = wallBotY - floor(wallH * 0.62)
                local dx = backX + floor(backW * frac - dw * 0.5 + panX * 0.24)
                Mounts.Draw(panel, a.kind, dx, cy - floor(dh * 0.5), dw, dh, lr, lg, lb, alpha)
            end
        end
    end
end

function Arch.DrawFourWallRoom(panel, snap, x, y, w, wallBotY, panX, alpha, lr, lg, lb, sky, isNight, tSec, weather)
    local wallH = max(24, wallBotY - y)
    local az = snap.anchorZ or 0
    local isBasement = (az < 0)
    local rM, gM, bM = isBasement and (lr * 0.62) or lr, isBasement and (lg * 0.64) or lg, isBasement and (lb * 0.68) or lb
    Arch.DrawGradient(panel, x, y, w, wallH, alpha, CEIL_STRIPS, rM*0.16,gM*0.17,bM*0.19, rM*0.30,gM*0.30,bM*0.32)
    local sideW = floor(w * 0.08)
    local backX, backW = x + sideW, w - sideW * 2
    -- Aspect-correct natural wall tiling (eliminates 3x horizontal stretch!).
    local targetTileW = max(72, floor(wallH * 0.64))
    local panelCount = max(4, min(12, ceil(backW / targetTileW)))
    local stepW = floor(backW / panelCount)
    local panelW = stepW + 8
    local wallShift = floor(panX * 0.22)
    panel:drawRect(backX - 2, y, backW + 4, wallH, alpha * 0.98, lr * 0.42, lg * 0.42, lb * 0.44)
    if #snap.walls > 0 then
        local primaryWall = snap.walls[1]
        -- Slight 12% background dimming separates walls cleanly from foreground furniture/cabinets (0 extra draw calls!).
        local wR, wG, wB = lr * 0.88, lg * 0.88, lb * 0.89
        for i = 0, panelCount - 1 do Arch.DrawUnshearedPanel(panel, primaryWall, backX + i * stepW + wallShift, y, panelW, wallH, wR, wG, wB, alpha * 0.98) end
        Arch.DrawUnshearedPanel(panel, primaryWall, x, y, sideW + 4, wallH, wR * 0.84, wG * 0.84, wB * 0.86, alpha * 0.98)
        Arch.DrawUnshearedPanel(panel, primaryWall, x + w - sideW - 4, y, sideW + 6, wallH, wR * 0.84, wG * 0.84, wB * 0.86, alpha * 0.98)
    else
        for i = 0, panelCount - 1 do
            local px = backX + i * stepW + wallShift
            panel:drawRect(px, y, panelW, wallH, alpha * 0.94, lr * 0.34, lg * 0.35, lb * 0.37)
            panel:drawRect(px, y, 2, wallH, alpha * 0.35, 0.02, 0.02, 0.03)
        end
        panel:drawRect(x, y, sideW + 2, wallH, alpha * 0.96, lr * 0.24, lg * 0.25, lb * 0.27)
        panel:drawRect(x + w - sideW - 2, y, sideW + 2, wallH, alpha * 0.96, lr * 0.24, lg * 0.25, lb * 0.27)
    end
    local wainH = max(18, floor(wallH * 0.30))
    local wainY = wallBotY - wainH
    if snap.role == "residential" or snap.role == "commercial" then
        panel:drawRect(x, wainY, w, wainH, alpha * 0.34, lr * 0.26, lg * 0.17, lb * 0.10)
        panel:drawRect(x, wainY - 2, w, 4, alpha * 0.62, lr * 0.34, lg * 0.22, lb * 0.13)
        panel:drawRect(x, wainY + 2, w, 2, alpha * 0.26, 0.02, 0.01, 0.01)
    else
        panel:drawRect(x, wainY, w, wainH, alpha * 0.20, lr * 0.14, lg * 0.15, lb * 0.17)
        panel:drawRect(x, wainY - 1, w, 3, alpha * 0.42, lr * 0.22, lg * 0.23, lb * 0.25)
    end
    drawInteriorAmbientGlow(panel, snap, backX, backW, y, wallH, alpha, isNight and (snap.hasPower ~= false or snap.ambientLightKind == "fire"), tSec or 0)
    panel:drawRect(backX - 2, y, 3, wallH, alpha * 0.42, 0.02, 0.02, 0.03)
    panel:drawRect(backX + backW - 1, y, 3, wallH, alpha * 0.42, 0.02, 0.02, 0.03)
    if isBasement then
        -- Underground basement: exposed ceiling joists, overhead pipe duct, NO sky windows!
        panel:drawRect(x, y, w, 10, alpha * 0.94, 0.08, 0.09, 0.10)
        for jx = x + 16, x + w - 16, 48 do panel:drawRect(jx, y, 6, 14, alpha * 0.88, 0.14, 0.13, 0.12) end
        panel:drawRect(x, y + 12, w, 4, alpha * 0.92, rM * 0.40, gM * 0.42, bM * 0.44)
        Arch.DrawOpeningsOnWall(panel, snap.doors, nil, backX, backW, wallBotY, wallH, panX, alpha, rM, gM, bM, sky, false, false, nil, az, false)
    else
        Arch.DrawOpeningsOnWall(panel, snap.doors, snap.windows, backX, backW, wallBotY, wallH, panX, alpha, lr, lg, lb, sky, false, snap.hasCurtains == true, weather, az, false)
    end
    drawWallArt(panel, snap, backX, backW, wallBotY, wallH, panX, alpha, lr, lg, lb)
    drawCounterRun(panel, snap, backX, backW, wallBotY, wallH, panX, alpha, lr, lg, lb)
    drawUpperCabinetsAndMounts(panel, snap, backX, backW, wallBotY, wallH, panX, alpha, lr, lg, lb)
    drawStaircase(panel, snap, backX, backW, wallBotY, wallH, panX, alpha, lr, lg, lb)
    panel:drawRect(x, y, w, 5, alpha * 0.65, 0.02, 0.02, 0.03)
    panel:drawRect(x, wallBotY - 5, w, 6, alpha * 0.72, 0.02, 0.02, 0.03)
end

return Arch
