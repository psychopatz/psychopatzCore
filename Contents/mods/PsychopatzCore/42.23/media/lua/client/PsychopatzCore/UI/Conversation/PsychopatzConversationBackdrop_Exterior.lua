-- Exterior stage renderer for PsychopatzConversationBackdrop.
-- Handles seasonal sky/ridges/lawn tufts, 3-tier soft moon & sun arcs,
-- smoothly wrapped feathered clouds, exterior facades, water horizon bands,
-- full Build 42 fence families w/ dynamic heights, and flattened hedges.
-- Zero per-frame table allocations, zero hot-path pcalls, Kahlua2-safe Lua 5.1.

require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop_Architecture"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop_Roofing"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Conversation = PsychopatzCore.Conversation
local Arch = Conversation.BackdropArchitecture
local Roofing = Conversation.BackdropRoofing
local Ext = Conversation.BackdropExterior or {}
Conversation.BackdropExterior = Ext

local floor, ceil, max, min, sin = math.floor, math.ceil, math.max, math.min, math.sin
local function clamp(v, lo, hi) local n = tonumber(v) or lo; return n < lo and lo or (n > hi and hi or n) end
local function lerp(a, b, t) return a + (b - a) * t end

local RIDGE_URBAN = { 0.28, 0.42, 0.42, 0.22, 0.56, 0.56, 0.34, 0.20, 0.48, 0.48, 0.30, 0.38 }
local RIDGE_FOREST = {
    0.26, 0.36, 0.48, 0.40, 0.30, 0.44, 0.58, 0.50, 0.34, 0.46, 0.38, 0.28,
    0.42, 0.54, 0.44, 0.32, 0.52, 0.60, 0.46, 0.34, 0.40, 0.48, 0.36, 0.28,
}
local STAR_POOL = {
    { x = 0.06, y = 0.14, s = 2, r = 1.9, p = 0.2 }, { x = 0.12, y = 0.30, s = 1, r = 2.6, p = 1.1 },
    { x = 0.19, y = 0.10, s = 2, r = 1.5, p = 2.4 }, { x = 0.25, y = 0.26, s = 1, r = 3.1, p = 0.7 },
    { x = 0.31, y = 0.18, s = 1, r = 2.1, p = 1.8 }, { x = 0.37, y = 0.08, s = 2, r = 1.7, p = 3.3 },
    { x = 0.43, y = 0.28, s = 1, r = 2.9, p = 0.4 }, { x = 0.48, y = 0.15, s = 1, r = 2.3, p = 2.1 },
    { x = 0.54, y = 0.09, s = 2, r = 1.4, p = 1.5 }, { x = 0.60, y = 0.24, s = 1, r = 2.7, p = 3.0 },
    { x = 0.66, y = 0.13, s = 2, r = 1.8, p = 0.9 }, { x = 0.72, y = 0.32, s = 1, r = 2.2, p = 2.6 },
    { x = 0.78, y = 0.11, s = 1, r = 3.0, p = 1.3 }, { x = 0.84, y = 0.22, s = 2, r = 1.6, p = 2.9 },
    { x = 0.90, y = 0.16, s = 1, r = 2.4, p = 0.5 }, { x = 0.95, y = 0.28, s = 1, r = 2.0, p = 1.7 },
    { x = 0.15, y = 0.42, s = 1, r = 2.5, p = 3.5 }, { x = 0.41, y = 0.40, s = 1, r = 1.9, p = 2.2 },
    { x = 0.63, y = 0.38, s = 1, r = 2.8, p = 0.6 }, { x = 0.87, y = 0.42, s = 1, r = 2.1, p = 1.9 },
}
local CLOUD_POOL = {
    { x = 0.08, y = 0.18, w = 0.20, h = 0.08, spd = 0.010 },
    { x = 0.42, y = 0.11, w = 0.24, h = 0.09, spd = 0.007 },
    { x = 0.78, y = 0.24, w = 0.18, h = 0.07, spd = 0.013 },
    { x = 1.12, y = 0.15, w = 0.22, h = 0.08, spd = 0.009 },
}
local LAWN_TUFT_POOL = {
    { x = 0.05, d = 0.12, h = 7, p = 0.30 }, { x = 0.11, d = 0.44, h = 9, p = 0.46 },
    { x = 0.17, d = 0.26, h = 8, p = 0.38 }, { x = 0.24, d = 0.56, h = 10, p = 0.52 },
    { x = 0.32, d = 0.16, h = 7, p = 0.30 }, { x = 0.40, d = 0.34, h = 8, p = 0.40 },
    { x = 0.48, d = 0.14, h = 6, p = 0.26 }, { x = 0.55, d = 0.38, h = 8, p = 0.42 },
    { x = 0.63, d = 0.18, h = 7, p = 0.32 }, { x = 0.72, d = 0.52, h = 10, p = 0.50 },
    { x = 0.79, d = 0.24, h = 8, p = 0.38 }, { x = 0.87, d = 0.42, h = 9, p = 0.46 },
    { x = 0.94, d = 0.14, h = 7, p = 0.30 },
}

-- Resolve seasonal RGB multipliers (Spring / Summer / Autumn / Winter) zero-alloc.
function Ext.SeasonFoliageRGB(seasonName, lr, lg, lb, isSnow)
    if isSnow then return lr * 0.78, lg * 0.82, lb * 0.88 end
    if seasonName == "Autumn" or seasonName == "Fall" then return lr * 0.34, lg * 0.24, lb * 0.10 end
    if seasonName == "Winter" then return lr * 0.22, lg * 0.25, lb * 0.19 end
    if seasonName == "Spring" then return lr * 0.20, lg * 0.35, lb * 0.12 end
    return lr * 0.18, lg * 0.30, lb * 0.11
end

function Ext.DrawSkyline(panel, x, w, horizonY, skyH, panX, alpha, profile, r, g, b, parallax, heightMul, organic)
    local count = #profile
    local segW = max(organic and 26 or 34, ceil(w / (organic and (count * 1.15) or (count * 0.85)))) + 2
    local reps = ceil(w / segW) + 1
    local baseX = x - segW + (floor(panX * parallax) % segW)
    for i = 0, reps do
        local sh = max(10, floor(skyH * profile[(i % count) + 1] * heightMul))
        panel:drawRect(baseX + i * segW, horizonY - sh, segW + 1, sh + 2, alpha, r, g, b)
    end
end

function Ext.DrawExteriorFacade(panel, snap, x, y, w, seamY, skyH, panX, alpha, lr, lg, lb, sky, isSnowCap, isNight)
    Roofing.DrawFacade(panel, snap, x, y, w, seamY, skyH, panX, alpha, lr, lg, lb, sky, isSnowCap, isNight)
end

-- Elevated rooftop / balcony safety parapet & distant lower rooftops/treetops peeking below horizon (az >= 1).
function Ext.DrawElevatedParapet(panel, x, w, seamY, skyH, panX, alpha, lr, lg, lb, sky)
    local pH = max(20, floor(skyH * 0.24))
    local py = seamY - pH
    -- Distant lower rooftops peeking beneath the railing.
    for i = 0, 5 do
        local rw = max(44, floor(w * 0.14))
        local rx = x + floor(i * (w / 6) + panX * 0.14)
        local rh = max(8, floor(pH * (0.45 + (i % 3) * 0.22)))
        panel:drawRect(rx, seamY - rh, rw, rh, alpha * 0.56, lerp(sky.horR, lr * 0.34, 0.55), lerp(sky.horG, lg * 0.36, 0.55), lerp(sky.horB, lb * 0.40, 0.55))
    end
    -- Safety concrete/metal railing parapet along the rooftop edge.
    panel:drawRect(x, py, w, 4, alpha * 0.96, lr * 0.54, lg * 0.56, lb * 0.58)
    panel:drawRect(x, seamY - max(8, floor(pH * 0.34)), w, max(8, floor(pH * 0.34)), alpha * 0.96, lr * 0.42, lg * 0.44, lb * 0.46)
    for px = x + 12, x + w - 12, 32 do
        panel:drawRect(px, py + 4, 3, pH - max(8, floor(pH * 0.34)) - 2, alpha * 0.92, lr * 0.36, lg * 0.38, lb * 0.40)
    end
end

-- Crisp flat 2D side-profile parked vehicle silhouette (real sq:getVehicleContainer() detection!).
function Ext.DrawParkedVehicle(panel, snap, x, w, seamY, wallUnitPx, panX, alpha, lr, lg, lb, isNight)
    if not snap.hasVehicle then return end
    local kind = snap.vehicleKind or "car"
    local vh = max(36, floor(wallUnitPx * ((kind == "van" or kind == "truck") and 0.68 or 0.54)))
    local vw = max(88, floor(vh * ((kind == "van") and 2.35 or ((kind == "truck") and 2.48 or 2.25))))
    local vx = (snap.vehicleSide < 0) and (x + floor(w * 0.04 + panX * 0.28)) or (x + w - vw - floor(w * 0.04) + floor(panX * 0.28))
    local vy = seamY - vh + 6
    local cR, cG, cB = lr * (snap.vehicleR or 0.56), lg * (snap.vehicleG or 0.22), lb * (snap.vehicleB or 0.20)
    -- Contact shadow under chassis.
    panel:drawRect(vx + 6, seamY + 1, vw - 12, 5, alpha * 0.55, 0.01, 0.01, 0.02)
    -- Lower body + cabin greenhouse.
    local bodyY = vy + floor(vh * 0.42)
    local bodyH = max(14, floor(vh * 0.44))
    panel:drawRect(vx, bodyY, vw, bodyH, alpha * 0.98, cR, cG, cB)
    local cabX = vx + floor(vw * ((kind == "van") and 0.08 or 0.20))
    local cabW = floor(vw * ((kind == "van") and 0.84 or ((kind == "truck") and 0.38 or 0.56)))
    panel:drawRect(cabX, vy, cabW, floor(vh * 0.46), alpha * 0.98, cR * 0.94, cG * 0.94, cB * 0.94)
    panel:drawRect(cabX + 5, vy + 5, max(8, cabW - 10), max(8, floor(vh * 0.34)), alpha * 0.92, 0.14, 0.20, 0.26)
    -- Bumpers & wheels.
    local wr = max(12, floor(vh * 0.28))
    local wy = seamY - wr + 6
    panel:drawRect(vx + floor(vw * 0.16), wy, wr, wr, alpha * 0.98, 0.08, 0.08, 0.09)
    panel:drawRect(vx + floor(vw * 0.16) + 3, wy + 3, max(4, wr - 6), max(4, wr - 6), alpha * 0.94, 0.48, 0.50, 0.52)
    panel:drawRect(vx + floor(vw * 0.72), wy, wr, wr, alpha * 0.98, 0.08, 0.08, 0.09)
    panel:drawRect(vx + floor(vw * 0.72) + 3, wy + 3, max(4, wr - 6), max(4, wr - 6), alpha * 0.94, 0.48, 0.50, 0.52)
    if isNight and snap.hasPower ~= false then
        panel:drawRect(vx + vw - 3, bodyY + 4, 4, 5, alpha * 0.82, 1.0, 0.90, 0.58)
    end
end

-- Soft aerial-perspective distant tree line & neighbor gables (FAR depth band -> zero barrenness!).
local FAR_TREE_X = { 0.08, 0.22, 0.36, 0.64, 0.78, 0.92 }
function Ext.DrawFarTreeLine(panel, snap, x, w, seamY, skyH, panX, alpha, sky, lr, lg, lb, seasonName, isSnowCap)
    local role = snap.role
    if role ~= "open_field" and role ~= "forest" and role ~= "suburban" and role ~= "shoreline" and not snap.hasFarTrees then return end
    local rR, rG, rB = Ext.SeasonFoliageRGB(seasonName, lr, lg, lb, isSnowCap)
    local fR, fG, fB = lerp(sky.horR, rR * 0.72, 0.48), lerp(sky.horG, rG * 0.74, 0.48), lerp(sky.horB, rB * 0.76, 0.48)
    local tR, tG, tB = lerp(sky.horR, lr * 0.24, 0.44), lerp(sky.horG, lg * 0.18, 0.44), lerp(sky.horB, lb * 0.14, 0.44)
    local count = (w < 460) and 3 or ((role == "forest" or (snap.farTreeCount or 0) >= 3) and 6 or 4)
    for i = 1, count do
        local fx = FAR_TREE_X[((i - 1) % #FAR_TREE_X) + 1]
        local th = max(32, floor(skyH * (0.42 + ((i * 7) % 3) * 0.09)))
        local cw = max(24, floor(th * 0.72))
        local cx = x + floor(w * fx + panX * 0.10)
        local trunkH = max(10, floor(th * 0.36))
        panel:drawRect(cx - 2, seamY - trunkH, 5, trunkH, alpha * 0.62, tR, tG, tB)
        panel:drawRect(cx - floor(cw * 0.50), seamY - trunkH - floor(th * 0.42), cw, floor(th * 0.46), alpha * 0.66, fR, fG, fB)
        panel:drawRect(cx - floor(cw * 0.36), seamY - trunkH - floor(th * 0.62), floor(cw * 0.72), floor(th * 0.30), alpha * 0.60, fR * 1.08, fG * 1.08, fB * 1.08)
    end
end

-- Gentle sagging overhead utility wire connecting left & right street poles.
function Ext.DrawOverheadWires(panel, poles, x, w, seamY, skyH, panX, alpha, lr, lg, lb)
    if not poles or #poles < 2 or w < 460 then return end
    local wireY = seamY - floor(skyH * 0.84)
    local segs = 10
    local x1 = x + floor(w * 0.14 + panX * 0.44)
    local x2 = x + floor(w * 0.86 + panX * 0.44)
    local span = x2 - x1
    if span <= 40 then return end
    local segW = ceil(span / segs) + 1
    for i = 0, segs - 1 do
        local u = (i + 0.5) / segs
        local sag = floor(4.0 * u * (1.0 - u) * max(6, floor(skyH * 0.10)))
        panel:drawRect(x1 + floor(i * span / segs), wireY + sag, segW, 1, alpha * 0.56, lr * 0.12, lg * 0.13, lb * 0.15)
    end
end

local function drawHedgeSegment(panel, hx, hw, hy, hH, seamY, step, alpha, tR, tG, tB, mR, mG, mB, bR, bG, bB)
    if hw <= 4 then return end
    panel:drawRect(hx, seamY + 2, hw, 5, alpha * 0.38, 0.01, 0.02, 0.01)
    panel:drawRect(hx, hy, hw, hH, alpha * 0.98, mR, mG, mB)
    panel:drawRect(hx, hy, hw, max(4, floor(hH * 0.26)), alpha * 0.98, tR, tG, tB)
    panel:drawRect(hx, hy + floor(hH * 0.72), hw, max(4, ceil(hH * 0.28)), alpha * 0.96, bR, bG, bB)
    for px = hx + 3, hx + hw - 6, step do panel:drawRect(px, hy + 4, max(6, floor(step * 0.55)), max(4, floor(hH * 0.34)), alpha * 0.28, mR * 1.30, mG * 1.28, mB * 1.18) end
end

local function drawHedgeWings(panel, x, w, leftW, gx2, rightW, seamY, skyH, isTall, isSnow, alpha, lr, lg, lb)
    local hH = max(18, floor(skyH * (isTall and 0.56 or 0.34)))
    local hy = seamY - hH + 5
    local tR, tG, tB = lr * 0.26, lg * 0.42, lb * 0.16
    local mR, mG, mB = lr * 0.19, lg * 0.33, lb * 0.12
    local bR, bG, bB = lr * 0.12, lg * 0.22, lb * 0.08
    if isSnow then tR, tG, tB = lr * 0.86, lg * 0.90, lb * 0.96 end
    local step = max(16, floor(w * 0.024))
    drawHedgeSegment(panel, x, leftW, hy, hH, seamY, step, alpha, tR, tG, tB, mR, mG, mB, bR, bG, bB)
    drawHedgeSegment(panel, gx2, rightW, hy, hH, seamY, step, alpha, tR, tG, tB, mR, mG, mB, bR, bG, bB)
end

local function drawFenceWing(panel, style, wx, ww, fy, fH, alpha, lr, lg, lb)
    if ww <= 4 then return end
    if style == "chainlink" then
        local wireR, wireG, wireB = lr * 0.54, lg * 0.56, lb * 0.60
        panel:drawRect(wx, fy, ww, fH, alpha * 0.14, wireR * 0.65, wireG * 0.65, wireB * 0.70)
        panel:drawRect(wx, fy, ww, 3, alpha * 0.94, wireR, wireG, wireB)
        panel:drawRect(wx, fy + fH - 3, ww, 2, alpha * 0.80, wireR * 0.85, wireG * 0.85, wireB * 0.85)
        if fH >= 64 then panel:drawRect(wx, fy + floor(fH * 0.50), ww, 2, alpha * 0.70, wireR, wireG, wireB) end
        local mStep = (ww >= 280) and 14 or 11
        for px = wx + 2, wx + ww - 2, mStep do panel:drawRect(px, fy + 2, 1, fH - 4, alpha * 0.48, wireR, wireG, wireB) end
        for py = fy + 6, fy + fH - 4, mStep do panel:drawRect(wx, py, ww, 1, alpha * 0.38, wireR, wireG, wireB) end
        local pStep = max(56, floor(ww * 0.20))
        for px = wx, wx + ww - 3, pStep do panel:drawRect(px, fy - 2, 4, fH + 4, alpha * 0.96, wireR * 0.52, wireG * 0.54, wireB * 0.58) end
    elseif style == "mesh_panel" or style == "mesh_barbed" then
        local mR, mG, mB = lr * 0.66, lg * 0.68, lb * 0.72
        panel:drawRect(wx, fy, ww, fH, alpha * 0.16, mR * 0.6, mG * 0.6, mB * 0.6)
        panel:drawRect(wx, fy, ww, 3, alpha * 0.96, mR, mG, mB)
        panel:drawRect(wx, fy + fH - 10, ww, 10, alpha * 0.92, lr * 0.46, lg * 0.46, lb * 0.46)
        local mStep = (ww >= 280) and 12 or 10
        for px = wx + 4, wx + ww - 2, mStep do panel:drawRect(px, fy + 2, 1, fH - 12, alpha * 0.58, mR, mG, mB) end
        for py = fy + 10, fy + fH - 12, 16 do panel:drawRect(wx, py, ww, 1, alpha * 0.42, mR, mG, mB) end
        local pStep = max(56, floor(ww * 0.22))
        for px = wx, wx + ww - 4, pStep do
            panel:drawRect(px, fy - 2, 4, fH + 2, alpha * 0.96, mR * 0.80, mG * 0.82, mB * 0.84)
            panel:drawRect(px - 6, fy + fH - 11, 16, 11, alpha * 0.96, lr * 0.52, lg * 0.52, lb * 0.50)
        end
        if style == "mesh_barbed" then
            for px = wx + 2, wx + ww - 10, 12 do
                panel:drawRect(px, fy - 7, 8, 2, alpha * 0.82, mR, mG, mB)
                panel:drawRect(px + 2, fy - 9, 4, 2, alpha * 0.72, mR, mG, mB)
            end
        end
    elseif style == "security" then
        local gR, gG, gB = lr * 0.22, lg * 0.36, lb * 0.24
        local curbH = max(8, floor(fH * 0.16))
        panel:drawRect(wx, fy + fH - curbH, ww, curbH, alpha * 0.98, lr * 0.52, lg * 0.52, lb * 0.50)
        panel:drawRect(wx, fy + 2, ww, 3, alpha * 0.94, gR, gG, gB)
        for px = wx, wx + ww - 3, 12 do panel:drawRect(px, fy, 3, fH - curbH, alpha * 0.90, lr * 0.34, lg * 0.38, lb * 0.36) end
        local pStep = max(54, floor(ww * 0.20))
        for px = wx, wx + ww - 5, pStep do panel:drawRect(px, fy - 10, 5, fH + 10 - curbH, alpha * 0.98, gR, gG, gB) end
        panel:drawRect(wx, fy - 8, ww, 1, alpha * 0.78, lr * 0.62, lg * 0.64, lb * 0.66)
        panel:drawRect(wx, fy - 4, ww, 1, alpha * 0.78, lr * 0.62, lg * 0.64, lb * 0.66)
    elseif style == "iron" or style == "barrier" then
        local isBar = (style == "barrier")
        local mR, mG, mB = isBar and (lr*0.54) or (lr*0.14), isBar and (lg*0.56) or (lg*0.15), isBar and (lb*0.60) or (lb*0.18)
        panel:drawRect(wx, fy + 2, ww, 3, alpha * 0.94, mR, mG, mB)
        panel:drawRect(wx, fy + fH - (isBar and 8 or 5), ww, 3, alpha * 0.92, mR, mG, mB)
        local pStep = isBar and 12 or 10
        for px = wx, wx + ww - 3, pStep do
            panel:drawRect(px, fy, 3, fH - (isBar and 6 or 0), alpha * 0.96, mR, mG, mB)
            if not isBar and fH >= 60 then panel:drawRect(px + 1, fy - 4, 1, 4, alpha * 0.92, mR, mG, mB) end
        end
    elseif style == "ranch" or style == "ranch_metal" then
        local isMet = (style == "ranch_metal")
        local wR, wG, wB = isMet and (lr*0.28) or (lr*0.44), isMet and (lg*0.36) or (lg*0.32), isMet and (lb*0.26) or (lb*0.20)
        panel:drawRect(wx, fy + floor(fH * 0.18), ww, 3, alpha * 0.92, wR, wG, wB)
        panel:drawRect(wx, fy + floor(fH * 0.50), ww, 3, alpha * 0.92, wR, wG, wB)
        panel:drawRect(wx, fy + floor(fH * 0.80), ww, 3, alpha * 0.88, wR, wG, wB)
        local step = max(46, floor(ww * 0.20))
        for px = wx, wx + ww - 5, step do panel:drawRect(px, fy - 2, 6, fH + 4, alpha * 0.96, wR * 0.85, wG * 0.85, wB * 0.85) end
    elseif style == "balustrade" then
        local sR, sG, sB = lr * 0.72, lg * 0.70, lb * 0.66
        panel:drawRect(wx, fy, ww, 5, alpha * 0.98, sR, sG, sB)
        panel:drawRect(wx, fy + fH - 6, ww, 6, alpha * 0.98, sR * 0.86, sG * 0.86, sB * 0.86)
        for px = wx + 6, wx + ww - 6, 16 do
            panel:drawRect(px, fy + 5, 5, fH - 11, alpha * 0.95, sR * 0.92, sG * 0.92, sB * 0.92)
            panel:drawRect(px - 1, fy + floor(fH * 0.45), 7, max(5, floor(fH * 0.22)), alpha * 0.94, sR * 0.88, sG * 0.88, sB * 0.88)
        end
    elseif style == "sandbag" then
        local bR, bG, bB = lr * 0.58, lg * 0.50, lb * 0.36
        panel:drawRect(wx, fy, ww, fH, alpha * 0.96, bR, bG, bB)
        for py = fy + 8, fy + fH - 4, 9 do panel:drawRect(wx, py, ww, 2, alpha * 0.34, 0.08, 0.06, 0.04) end
        for px = wx + 8, wx + ww - 4, 14 do panel:drawRect(px, fy, 1, fH, alpha * 0.45, lr * 0.22, lg * 0.22, lb * 0.22) end
    elseif style == "concrete" or style == "brick" then
        local bR = (style == "concrete") and (lr * 0.54) or (lr * 0.46)
        local bG = (style == "concrete") and (lg * 0.54) or (lg * 0.30)
        local bB = (style == "concrete") and (lb * 0.56) or (lb * 0.24)
        panel:drawRect(wx, fy, ww, fH, alpha * 0.98, bR, bG, bB)
        panel:drawRect(wx, fy - 3, ww, 4, alpha * 0.96, lr * 0.64, lg * 0.62, lb * 0.58)
        local step = max(18, floor(fH * 0.26))
        for py = fy + step, fy + fH - 4, step do panel:drawRect(wx, py, ww, 2, alpha * 0.26, 0.06, 0.06, 0.08) end
    else
        local isWhite, isBurnt = (style == "white_wood"), (style == "burnt_wood")
        local wR = isWhite and (lr * 0.86) or (isBurnt and (lr * 0.24) or (lr * 0.46))
        local wG = isWhite and (lg * 0.86) or (isBurnt and (lg * 0.22) or (lg * 0.34))
        local wB = isWhite and (lb * 0.82) or (isBurnt and (lb * 0.20) or (lb * 0.22))
        panel:drawRect(wx, fy + floor(fH * 0.22), ww, 4, alpha * 0.92, wR * 0.84, wG * 0.84, wB * 0.84)
        panel:drawRect(wx, fy + floor(fH * 0.68), ww, 4, alpha * 0.92, wR * 0.84, wG * 0.84, wB * 0.84)
        local pStep, boardW = isWhite and 12 or 14, isWhite and 7 or 9
        for px = wx, wx + ww - 4, pStep do
            local bH = isBurnt and (fH - ((px * 7) % max(8, floor(fH * 0.35)))) or fH
            panel:drawRect(px, fy + (fH - bH), min(boardW, wx + ww - px), bH, alpha * 0.96, wR, wG, wB)
        end
    end
end

function Ext.DrawFenceRun(panel, snap, x, w, seamY, skyH, panX, alpha, lr, lg, lb, isSnowCap)
    local hasFence, hasHedge = (snap.fences and #snap.fences > 0), (snap.hasHedge == true)
    if not hasFence and not hasHedge and snap.role ~= "suburban" then return end
    local gateW = floor(w * ((w < 460) and 0.36 or 0.24))
    local gx1 = x + floor((w - gateW) * 0.5 + panX * 0.32)
    local gx2 = gx1 + gateW
    local leftW, rightW = max(0, gx1 - x), max(0, x + w - gx2)
    if hasHedge then
        drawHedgeWings(panel, x, w, leftW, gx2, rightW, seamY, skyH, snap.hedgeTall == true, (snap.hedgeSnow == true) or (isSnowCap == true), alpha, lr, lg, lb)
    end
    if hasFence or snap.role == "suburban" then
        local style = hasFence and (snap.fences[1].kind or "wood") or "wood"
        local hr = (hasFence and snap.fences[1].heightRatio) or 0.44
        local fH = max(18, floor(skyH * 0.76 * hr))
        local fy = seamY - fH + 4
        drawFenceWing(panel, style, x, leftW, fy, fH, alpha, lr, lg, lb)
        drawFenceWing(panel, style, gx2, rightW, fy, fH, alpha, lr, lg, lb)
        -- Real matching gate leaf whenever a gate sprite was sampled (no mysterious empty hole!).
        local hasGate = false
        if snap.fences then
            for fi = 1, #snap.fences do
                if snap.fences[fi].isGate == true then hasGate = true; break end
            end
        end
        if hasGate and gateW > 18 then
            local leafW = max(12, floor(gateW * 0.50) - 2)
            drawFenceWing(panel, style, gx1 + 2, leafW, fy + 2, max(14, fH - 2), alpha * 0.94, lr, lg, lb)
            drawFenceWing(panel, style, gx2 - leafW - 2, leafW, fy + 2, max(14, fH - 2), alpha * 0.94, lr, lg, lb)
            panel:drawRect(gx1 + leafW - 1, fy + floor(fH * 0.45), 6, 4, alpha * 0.96, lr * 0.72, lg * 0.74, lb * 0.76)
        end
        panel:drawRect(gx1 - 4, fy - 4, 6, fH + 6, alpha * 0.96, lr * 0.24, lg * 0.24, lb * 0.26)
        panel:drawRect(gx2 - 2, fy - 4, 6, fH + 6, alpha * 0.96, lr * 0.24, lg * 0.24, lb * 0.26)
    end
end

function Ext.DrawWaterBand(panel, snap, x, w, seamY, playH, alpha, sky, lr, lg, lb)
    if not snap.hasWater then return end
    local waterH = max(24, floor(playH * 0.20))
    local wy = seamY - waterH
    local tR, tG, tB = lerp(sky.horR, 0.08, 0.62), lerp(sky.horG, 0.28, 0.46), lerp(sky.horB, 0.52, 0.66)
    local bR, bG, bB = lerp(sky.midR, 0.05, 0.68), lerp(sky.midG, 0.19, 0.58), lerp(sky.midB, 0.38, 0.72)
    local side = snap.waterSide or 0
    local fadeW = floor(w * 0.18)
    local mainX, mainW = x, w
    if side < 0 then
        mainW = max(12, floor(w * 0.56))
    elseif side > 0 then
        mainW = max(12, floor(w * 0.56))
        mainX = x + w - mainW
    end
    -- Solid core water body.
    Arch.DrawGradient(panel, mainX, wy, mainW, waterH + 2, alpha * 0.96, 6, tR,tG,tB, bR,bG,bB)
    -- Soft feathered inland shoreline taper (eliminates abrupt vertical cutoff!).
    if side ~= 0 and fadeW > 8 then
        local steps = 10
        local stepW = ceil(fadeW / steps)
        for i = 0, steps - 1 do
            local t = 1.0 - ((i + 1) / (steps + 1))
            local sx = (side < 0) and (mainX + mainW + i * stepW) or (mainX - (i + 1) * stepW)
            local sy = wy + floor((1.0 - t) * waterH * 0.24)
            local sh = max(4, seamY - sy + 2)
            local ta = alpha * (t * t * 0.96)
            Arch.DrawGradient(panel, sx, sy, stepW + 1, sh, ta, 3, tR,tG,tB, bR,bG,bB)
            panel:drawRect(sx, sy, stepW + 1, 2, ta * 0.42, lerp(sky.horR, 0.75, 0.40), lerp(sky.horG, 0.85, 0.40), lerp(sky.horB, 0.96, 0.40))
            panel:drawRect(sx, seamY - 4, stepW + 1, 6, ta * 0.76, lr * 0.48, lg * 0.42, lb * 0.30)
        end
    end
    -- Soft horizon blend + specular ripples + wet shoreline bank.
    panel:drawRect(mainX, wy, mainW, 2, alpha * 0.42, lerp(sky.horR, 0.75, 0.40), lerp(sky.horG, 0.85, 0.40), lerp(sky.horB, 0.96, 0.40))
    panel:drawRect(mainX + floor(mainW * 0.08), wy + floor(waterH * 0.24), floor(mainW * 0.22), 2, alpha * 0.42, sky.horR, sky.horG, sky.horB)
    panel:drawRect(mainX + floor(mainW * 0.42), wy + floor(waterH * 0.38), floor(mainW * 0.28), 2, alpha * 0.36, sky.horR, sky.horG, sky.horB)
    panel:drawRect(mainX + floor(mainW * 0.68), wy + floor(waterH * 0.62), floor(mainW * 0.22), 2, alpha * 0.32, sky.horR, sky.horG, sky.horB)
    panel:drawRect(mainX + floor(mainW * 0.18), wy + floor(waterH * 0.74), floor(mainW * 0.24), 2, alpha * 0.30, sky.horR, sky.horG, sky.horB)
    panel:drawRect(mainX, seamY - 4, mainW, 6, alpha * 0.78, lr * 0.48, lg * 0.42, lb * 0.30)
    panel:drawRect(mainX, seamY - 6, mainW, 2, alpha * 0.44, 0.76, 0.82, 0.88)
end

function Ext.DrawLawnTufts(panel, snap, x, w, seamY, floorH, panX, alpha, lr, lg, lb, seasonName, isSnow)
    local role = snap.role
    if role ~= "open_field" and role ~= "forest" and role ~= "suburban" and role ~= "shoreline" then return end
    local gR, gG, gB = Ext.SeasonFoliageRGB(seasonName, lr, lg, lb, isSnow)
    local dR, dG, dB = gR * 0.74, gG * 0.78, gB * 0.72
    local step = (w < 420) and 2 or 1
    local minTy, maxTy = seamY + 4, max(seamY + 4, seamY + floorH - 2)
    for i = 1, #LAWN_TUFT_POOL, step do
        local tf = LAWN_TUFT_POOL[i]
        local ty = seamY + floor(tf.d * floorH)
        if ty < minTy then ty = minTy elseif ty > maxTy then ty = maxTy end
        local tx, th = x + floor(tf.x * w + panX * tf.p), tf.h
        panel:drawRect(tx - 4, ty - floor(th * 0.75), 2, floor(th * 0.80), alpha * 0.68, dR, dG, dB)
        panel:drawRect(tx, ty - th, 2, th, alpha * 0.76, gR, gG, gB)
        panel:drawRect(tx + 4, ty - floor(th * 0.65), 2, floor(th * 0.70), alpha * 0.62, dR, dG, dB)
    end
end

-- Draws a soft rounded octagonal disc (3 overlapping rects) so sun & moon never read as boxy squares.
local function drawRoundedDisc(panel, cx, cy, r, a, cr, cg, cb)
    if r <= 1 or a <= 0.002 then return end
    local rw = max(2, floor(r * 0.72))
    local rh = max(2, floor(r * 0.42))
    panel:drawRect(cx - r, cy - rh, r * 2, rh * 2, a, cr, cg, cb)
    panel:drawRect(cx - rw, cy - rw, rw * 2, rw * 2, a, cr, cg, cb)
    panel:drawRect(cx - rh, cy - r, rh * 2, r * 2, a, cr, cg, cb)
end

function Ext.DrawCelestialSky(panel, state, sky, x, y, w, skyH, alpha, paused, nowMs)
    local tSec = paused and 0 or (nowMs * 0.001)
    local windMul = 1.0 + clamp(sky.wind or 0.15, 0, 1) * 1.8
    if not paused then
        local lastMs = state.cloudLastMs or 0
        local dt = (lastMs > 0) and clamp((nowMs - lastMs) * 0.001, 0, 0.25) or 0
        state.cloudLastMs = nowMs
        state.cloudPhase = ((state.cloudPhase or 0) + dt * windMul) % 10000
    end
    local h = sky.hour or 14.0
    local starA = sky.starAlpha or 0
    if starA > 0.03 then
        for i = 1, #STAR_POOL do
            local st = STAR_POOL[i]
            local tw = paused and 0.85 or (0.65 + 0.35 * sin(tSec * st.r + st.p))
            panel:drawRect(x + floor(st.x * w), y + floor(st.y * skyH), st.s, st.s, alpha * starA * tw * 0.90, 0.94, 0.96, 1.0)
        end
    end
    local sunA = sky.sunAlpha or 0
    if sunA > 0.03 then
        local u = clamp((h - 5.2) / 14.4, 0, 1)
        local arc = 4.0 * u * (1.0 - u)
        local sx, sy, sz = x + floor((0.10 + u * 0.80) * w), y + floor((0.76 - arc * 0.62) * skyH), max(12, floor(skyH * 0.16))
        local low = 1.0 - arc
        local sR, sG, sB = 1.0, lerp(0.96, 0.62, low), lerp(0.84, 0.32, low)
        drawRoundedDisc(panel, sx, sy, sz, alpha * sunA * 0.10, sR, sG * 0.9, sB * 0.7)
        drawRoundedDisc(panel, sx, sy, floor(sz * 0.64), alpha * sunA * 0.24, sR, sG, sB)
        drawRoundedDisc(panel, sx, sy, floor(sz * 0.36), alpha * sunA * 0.92, 1.0, lerp(0.98, 0.82, low), lerp(0.90, 0.56, low))
    end
    -- Soft rounded 3-tier moon halo glow matching the sun (no square halo behind characters).
    local moonA = sky.moonAlpha or 0
    if moonA > 0.03 then
        local mh = (h >= 19.0) and (h - 19.0) or (h + 5.0)
        local u = clamp(mh / 10.8, 0, 1)
        local arc = 4.0 * u * (1.0 - u)
        local mx, my, mz = x + floor((0.14 + u * 0.72) * w), y + floor((0.70 - arc * 0.54) * skyH), max(12, floor(skyH * 0.15))
        drawRoundedDisc(panel, mx, my, mz, alpha * moonA * 0.06, 0.68, 0.78, 0.96)
        drawRoundedDisc(panel, mx, my, floor(mz * 0.58), alpha * moonA * 0.16, 0.78, 0.86, 0.98)
        drawRoundedDisc(panel, mx, my, floor(mz * 0.32), alpha * moonA * 0.86, 0.90, 0.94, 1.0)
    end
    local ov = sky.overcast or 0
    local isNight = (h >= 19.5 or h < 5.5)
    local cR, cG, cB
    if isNight then cR, cG, cB = lerp(sky.midR, 0.42, 0.28), lerp(sky.midG, 0.48, 0.28), lerp(sky.midB, 0.60, 0.30)
    else
        cR, cG, cB = lerp(sky.horR, 0.96, 0.48 * (1 - ov)), lerp(sky.horG, 0.96, 0.48 * (1 - ov)), lerp(sky.horB, 0.98, 0.48 * (1 - ov))
        if ov > 0.35 then cR, cG, cB = cR * 0.68, cG * 0.70, cB * 0.76 end
    end
    local baseA = alpha * clamp((isNight and 0.10 or 0.14) + ov * (isNight and 0.16 or 0.26), 0.08, 0.40)
    local phase = state.cloudPhase or 0
    for i = 1, #CLOUD_POOL do
        local cl = CLOUD_POOL[i]
        local margin = cl.w + 0.06
        local span = 1.0 + margin * 2
        local cxFrac = ((cl.x + phase * cl.spd) % span) - margin
        local cw, ch = max(24, floor(cl.w * w)), max(5, floor(cl.h * skyH))
        local cx, cy = x + floor(cxFrac * w), y + floor(cl.y * skyH)
        panel:drawRect(cx, cy, cw, ch, baseA * 0.42, cR, cG, cB)
        panel:drawRect(cx + floor(cw * 0.10), cy - max(2, floor(ch * 0.35)), floor(cw * 0.80), ch, baseA * 0.56, cR, cG, cB)
        panel:drawRect(cx + floor(cw * 0.24), cy - max(3, floor(ch * 0.70)), floor(cw * 0.48), max(4, floor(ch * 0.78)), baseA * 0.44, cR, cG, cB)
    end
end

Ext.RIDGE_URBAN = RIDGE_URBAN
Ext.RIDGE_FOREST = RIDGE_FOREST
return Ext
