-- Crisp straight 2D front-elevation prop renderer for PsychopatzConversationBackdrop.
-- Eliminates awkward diamond-tilted isometric cubes for universal vanilla & modded
-- furniture families: crates, boxes, bins, barrels, lockers, cabinets, shelves,
-- vending machines, fridges, stoves, washers, desks, chairs, sofas, generators, TVs, speakers.
-- Zero per-frame allocations, zero hot-path pcalls, Kahlua2-safe Lua 5.1.

require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop_Props_Exterior"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Conversation = PsychopatzCore.Conversation
local PropsExt = Conversation.BackdropPropsExterior
local Props = Conversation.BackdropProps or {}
Conversation.BackdropProps = Props

local floor, max, min = math.floor, math.max, math.min

-- Default natural width/height aspect for each straight 2D prop elevation.
local ASPECT_MAP = {
    crate = 1.02, cardboard_box = 1.06, trash_bin = 0.70, barrel = 0.68,
    locker = 0.46, cabinet = 0.72, vending = 0.60, bookshelf = 0.66,
    fridge = 0.56, stove = 0.92, washer = 0.88, desk = 1.38,
    chair = 0.64, sofa = 1.65, generator = 1.24, tv = 1.18, speaker = 0.54,
    bed = 1.52, toilet = 0.62, sink = 0.82, floor_lamp = 0.44,
}

function Props.AspectFor(kind, spanTiles)
    local base = ASPECT_MAP[kind] or (PropsExt.ASPECT_MAP and PropsExt.ASPECT_MAP[kind]) or 0.90
    local span = tonumber(spanTiles) or 1
    if span > 1 then
        -- Wide multi-tile benches/sofas/beds/tables expand gently without colliding with NPCs.
        return min(2.35, base * (1.0 + (span - 1) * 0.24))
    end
    return base
end

-- Compact low props safe to render in the outer foreground corners IN FRONT of NPCs.
function Props.IsForegroundEligible(kind, heightRatio)
    if kind == "crate" or kind == "cardboard_box" or kind == "trash_bin"
        or kind == "barrel" or kind == "generator" or kind == "chair"
        or (PropsExt.FOREGROUND_KINDS and PropsExt.FOREGROUND_KINDS[kind])
    then return true end
    return (tonumber(heightRatio) or 1) <= 0.48
end

function Props.Draw(panel, kind, dx, dy, dw, dh, lr, lg, lb, alpha)
    if kind == "crate" then
        local wR, wG, wB = lr * 0.44, lg * 0.30, lb * 0.16
        local fR, fG, fB = lr * 0.32, lg * 0.21, lb * 0.11
        local bR, bG, bB = lr * 0.50, lg * 0.52, lb * 0.54
        panel:drawRect(dx, dy, dw, dh, alpha * 0.98, wR, wG, wB)
        panel:drawRect(dx, dy, dw, 4, alpha * 0.98, fR, fG, fB)
        panel:drawRect(dx, dy + dh - 4, dw, 4, alpha * 0.98, fR, fG, fB)
        panel:drawRect(dx, dy, 4, dh, alpha * 0.98, fR, fG, fB)
        panel:drawRect(dx + dw - 4, dy, 4, dh, alpha * 0.98, fR, fG, fB)
        local pStep = max(6, floor((dh - 8) / 3))
        for py = dy + 4 + pStep, dy + dh - 6, pStep do panel:drawRect(dx + 4, py, dw - 8, 1, alpha * 0.46, 0.04, 0.02, 0.01) end
        panel:drawRect(dx + 4, dy + floor(dh * 0.46), dw - 8, 3, alpha * 0.64, fR, fG, fB)
        local cSz = max(4, floor(min(dw, dh) * 0.14))
        panel:drawRect(dx, dy, cSz, cSz, alpha * 0.95, bR, bG, bB)
        panel:drawRect(dx + dw - cSz, dy, cSz, cSz, alpha * 0.95, bR, bG, bB)
        panel:drawRect(dx, dy + dh - cSz, cSz, cSz, alpha * 0.95, bR, bG, bB)
        panel:drawRect(dx + dw - cSz, dy + dh - cSz, cSz, cSz, alpha * 0.95, bR, bG, bB)
    elseif kind == "cardboard_box" then
        local cR, cG, cB = lr * 0.60, lg * 0.46, lb * 0.28
        panel:drawRect(dx, dy, dw, dh, alpha * 0.98, cR, cG, cB)
        panel:drawRect(dx, dy, dw, 4, alpha * 0.96, cR * 0.80, cG * 0.80, cB * 0.80)
        panel:drawRect(dx + floor(dw * 0.44), dy, max(5, floor(dw * 0.12)), floor(dh * 0.36), alpha * 0.82, lr * 0.72, lg * 0.62, lb * 0.44)
        panel:drawRect(dx, dy + dh - 3, dw, 3, alpha * 0.38, 0.06, 0.04, 0.02)
    elseif kind == "trash_bin" then
        local mR, mG, mB = lr * 0.40, lg * 0.44, lb * 0.46
        panel:drawRect(dx + 2, dy + 6, dw - 4, dh - 6, alpha * 0.98, mR, mG, mB)
        panel:drawRect(dx, dy, dw, 7, alpha * 0.98, mR * 1.15, mG * 1.15, mB * 1.15)
        panel:drawRect(dx + floor(dw * 0.34), dy - 3, max(8, floor(dw * 0.32)), 3, alpha * 0.96, mR * 0.85, mG * 0.85, mB * 0.85)
        for px = dx + 6, dx + dw - 6, 6 do panel:drawRect(px, dy + 9, 1, dh - 12, alpha * 0.32, 0.06, 0.06, 0.08) end
    elseif kind == "barrel" then
        local dR, dG, dB = lr * 0.30, lg * 0.38, lb * 0.44
        panel:drawRect(dx, dy, dw, dh, alpha * 0.98, dR, dG, dB)
        panel:drawRect(dx - 1, dy + floor(dh * 0.30), dw + 2, 3, alpha * 0.92, dR * 1.25, dG * 1.25, dB * 1.25)
        panel:drawRect(dx - 1, dy + floor(dh * 0.68), dw + 2, 3, alpha * 0.92, dR * 1.25, dG * 1.25, dB * 1.25)
        panel:drawRect(dx, dy, dw, 3, alpha * 0.96, dR * 0.72, dG * 0.72, dB * 0.72)
    elseif kind == "locker" then
        local mR, mG, mB = lr * 0.32, lg * 0.37, lb * 0.43
        panel:drawRect(dx, dy, dw, dh, alpha * 0.98, mR, mG, mB)
        panel:drawRect(dx, dy, dw, 3, alpha * 0.96, mR * 1.18, mG * 1.18, mB * 1.18)
        panel:drawRect(dx + 3, dy + 5, dw - 6, dh - 8, alpha * 0.24, 0.04, 0.05, 0.06)
        local ventY = dy + floor(dh * 0.14)
        for v = 0, 2 do panel:drawRect(dx + 6, ventY + v * 4, max(8, dw - 12), 2, alpha * 0.46, 0.03, 0.04, 0.05) end
        panel:drawRect(dx + dw - 7, dy + floor(dh * 0.46), 3, max(6, floor(dh * 0.10)), alpha * 0.90, lr * 0.74, lg * 0.76, lb * 0.80)
        panel:drawRect(dx, dy + dh - 4, dw, 4, alpha * 0.65, 0.02, 0.02, 0.03)
    elseif kind == "cabinet" then
        local cR, cG, cB = lr * 0.36, lg * 0.36, lb * 0.38
        panel:drawRect(dx, dy, dw, dh, alpha * 0.98, cR, cG, cB)
        panel:drawRect(dx - 1, dy, dw + 2, 4, alpha * 0.96, cR * 1.22, cG * 1.22, cB * 1.22)
        local rows = (dh >= 64) and 3 or 2
        local rH = floor((dh - 8) / rows)
        for r = 0, rows - 1 do
            local ry = dy + 5 + r * rH
            panel:drawRect(dx + 3, ry, dw - 6, max(4, rH - 3), alpha * 0.22, 0.03, 0.03, 0.04)
            panel:drawRect(dx + floor(dw * 0.38), ry + floor(rH * 0.42), max(6, floor(dw * 0.24)), 2, alpha * 0.86, lr * 0.76, lg * 0.76, lb * 0.78)
        end
        panel:drawRect(dx, dy + dh - 4, dw, 4, alpha * 0.68, 0.02, 0.02, 0.03)
    elseif kind == "bookshelf" then
        local wR, wG, wB = lr * 0.34, lg * 0.22, lb * 0.12
        panel:drawRect(dx, dy, dw, dh, alpha * 0.98, wR, wG, wB)
        panel:drawRect(dx + 4, dy + 4, max(4, dw - 8), max(4, dh - 8), alpha * 0.92, wR * 0.42, wG * 0.42, wB * 0.42)
        local shelves = (dh >= 68) and 4 or 3
        local sStep = floor((dh - 8) / shelves)
        for s = 1, shelves - 1 do
            local sy = dy + 4 + s * sStep
            panel:drawRect(dx + 3, sy, dw - 6, 3, alpha * 0.98, wR * 1.05, wG * 1.05, wB * 1.05)
            local bx = dx + 6
            while bx < dx + dw - 10 do
                local bh = max(5, sStep - 6)
                local col = (bx + s * 3) % 3
                local bR = (col == 0) and (lr*0.56) or ((col == 1) and (lr*0.24) or (lr*0.26))
                local bG = (col == 0) and (lg*0.20) or ((col == 1) and (lg*0.42) or (lg*0.30))
                local bB = (col == 0) and (lb*0.18) or ((col == 1) and (lb*0.26) or (lb*0.50))
                panel:drawRect(bx, sy - bh, 4, bh, alpha * 0.92, bR, bG, bB)
                bx = bx + 6
            end
        end
    elseif kind == "vending" then
        local vR, vG, vB = lr * 0.22, lg * 0.34, lb * 0.56
        panel:drawRect(dx, dy, dw, dh, alpha * 0.98, vR, vG, vB)
        panel:drawRect(dx + 4, dy + 5, max(8, dw - 8), floor(dh * 0.56), alpha * 0.92, lr * 0.72, lg * 0.80, lb * 0.92)
        panel:drawRect(dx + 6, dy + floor(dh * 0.24), max(6, dw - 12), 2, alpha * 0.45, 0.08, 0.12, 0.18)
        panel:drawRect(dx + 6, dy + floor(dh * 0.42), max(6, dw - 12), 2, alpha * 0.45, 0.08, 0.12, 0.18)
        panel:drawRect(dx + 5, dy + floor(dh * 0.72), max(8, dw - 10), floor(dh * 0.16), alpha * 0.88, 0.05, 0.06, 0.08)
    elseif kind == "fridge" then
        local fR, fG, fB = lr * 0.78, lg * 0.80, lb * 0.82
        panel:drawRect(dx, dy, dw, dh, alpha * 0.98, fR, fG, fB)
        panel:drawRect(dx, dy + floor(dh * 0.32), dw, 2, alpha * 0.46, 0.12, 0.14, 0.16)
        panel:drawRect(dx + dw - 6, dy + floor(dh * 0.14), 3, floor(dh * 0.12), alpha * 0.86, 0.30, 0.32, 0.34)
        panel:drawRect(dx + dw - 6, dy + floor(dh * 0.42), 3, floor(dh * 0.18), alpha * 0.86, 0.30, 0.32, 0.34)
        panel:drawRect(dx, dy + dh - 4, dw, 4, alpha * 0.70, 0.05, 0.05, 0.06)
    elseif kind == "stove" or kind == "washer" then
        local aR, aG, aB = lr * 0.76, lg * 0.78, lb * 0.80
        panel:drawRect(dx, dy, dw, dh, alpha * 0.98, aR, aG, aB)
        panel:drawRect(dx, dy, dw, 7, alpha * 0.96, aR * 0.86, aG * 0.86, aB * 0.86)
        if kind == "stove" then
            panel:drawRect(dx + 5, dy + floor(dh * 0.30), max(8, dw - 10), floor(dh * 0.46), alpha * 0.90, 0.08, 0.09, 0.11)
            panel:drawRect(dx + 8, dy + floor(dh * 0.24), max(8, dw - 16), 3, alpha * 0.88, 0.40, 0.42, 0.44)
        else
            local pz = max(12, floor(min(dw, dh) * 0.44))
            panel:drawRect(dx + floor((dw - pz) * 0.5), dy + floor(dh * 0.32), pz, pz, alpha * 0.88, 0.12, 0.18, 0.24)
        end
        panel:drawRect(dx, dy + dh - 4, dw, 4, alpha * 0.65, 0.04, 0.04, 0.05)
    elseif kind == "desk" then
        local wR, wG, wB = lr * 0.44, lg * 0.30, lb * 0.18
        panel:drawRect(dx, dy, dw, 6, alpha * 0.98, wR * 1.15, wG * 1.15, wB * 1.15)
        panel:drawRect(dx + 3, dy + 6, 5, dh - 6, alpha * 0.96, wR * 0.80, wG * 0.80, wB * 0.80)
        panel:drawRect(dx + dw - 8, dy + 6, 5, dh - 6, alpha * 0.96, wR * 0.80, wG * 0.80, wB * 0.80)
        panel:drawRect(dx + 8, dy + 6, max(6, floor(dw * 0.28)), floor(dh * 0.44), alpha * 0.92, wR * 0.92, wG * 0.92, wB * 0.92)
    elseif kind == "chair" then
        local wR, wG, wB = lr * 0.42, lg * 0.28, lb * 0.16
        panel:drawRect(dx + 2, dy, dw - 4, floor(dh * 0.46), alpha * 0.96, wR, wG, wB)
        panel:drawRect(dx, dy + floor(dh * 0.48), dw, 5, alpha * 0.98, wR * 1.15, wG * 1.15, wB * 1.15)
        panel:drawRect(dx + 2, dy + floor(dh * 0.48) + 5, 4, max(4, dh - floor(dh * 0.48) - 5), alpha * 0.96, wR * 0.80, wG * 0.80, wB * 0.80)
        panel:drawRect(dx + dw - 6, dy + floor(dh * 0.48) + 5, 4, max(4, dh - floor(dh * 0.48) - 5), alpha * 0.96, wR * 0.80, wG * 0.80, wB * 0.80)
    elseif kind == "sofa" then
        local sR, sG, sB = lr * 0.40, lg * 0.24, lb * 0.18
        panel:drawRect(dx + 6, dy, max(8, dw - 12), floor(dh * 0.56), alpha * 0.98, sR, sG, sB)
        panel:drawRect(dx, dy + floor(dh * 0.36), dw, floor(dh * 0.54), alpha * 0.98, sR * 1.12, sG * 1.12, sB * 1.12)
        panel:drawRect(dx, dy + floor(dh * 0.34), 7, floor(dh * 0.56), alpha * 0.96, sR * 0.85, sG * 0.85, sB * 0.85)
        panel:drawRect(dx + dw - 7, dy + floor(dh * 0.34), 7, floor(dh * 0.56), alpha * 0.96, sR * 0.85, sG * 0.85, sB * 0.85)
        panel:drawRect(dx + 3, dy + dh - 5, 5, 5, alpha * 0.95, 0.08, 0.05, 0.03)
        panel:drawRect(dx + dw - 8, dy + dh - 5, 5, 5, alpha * 0.95, 0.08, 0.05, 0.03)
    elseif kind == "generator" then
        panel:drawRect(dx, dy + 4, dw, dh - 4, alpha * 0.98, lr * 0.62, lg * 0.18, lb * 0.16)
        panel:drawRect(dx + 2, dy, dw - 4, 5, alpha * 0.96, lr * 0.20, lg * 0.22, lb * 0.24)
        panel:drawRect(dx + 5, dy + 9, floor(dw * 0.44), max(6, dh - 16), alpha * 0.92, 0.12, 0.13, 0.15)
        panel:drawRect(dx + 3, dy + dh - 4, dw - 6, 4, alpha * 0.88, 0.05, 0.05, 0.06)
    elseif kind == "tv" then
        panel:drawRect(dx, dy + floor(dh * 0.56), dw, floor(dh * 0.44), alpha * 0.98, lr * 0.24, lg * 0.22, lb * 0.20)
        panel:drawRect(dx + 2, dy, max(8, dw - 4), floor(dh * 0.58), alpha * 0.98, 0.14, 0.16, 0.18)
        panel:drawRect(dx + 5, dy + 4, max(6, dw - 10), floor(dh * 0.46), alpha * 0.92, lr * 0.26, lg * 0.32, lb * 0.38)
    elseif kind == "bed" then
        local fR, fG, fB = lr * 0.36, lg * 0.24, lb * 0.14
        local bR, bG, bB = lr * 0.30, lg * 0.40, lb * 0.56
        panel:drawRect(dx, dy, 6, dh, alpha * 0.98, fR, fG, fB)
        panel:drawRect(dx + dw - 5, dy + floor(dh * 0.44), 5, floor(dh * 0.56), alpha * 0.98, fR, fG, fB)
        panel:drawRect(dx + 6, dy + floor(dh * 0.52), max(10, dw - 11), floor(dh * 0.34), alpha * 0.98, bR, bG, bB)
        panel:drawRect(dx + 6, dy + floor(dh * 0.36), max(8, floor(dw * 0.26)), floor(dh * 0.18), alpha * 0.98, lr * 0.88, lg * 0.86, lb * 0.82)
        panel:drawRect(dx + 6, dy + floor(dh * 0.84), max(10, dw - 11), floor(dh * 0.10), alpha * 0.96, fR, fG, fB)
    elseif kind == "toilet" then
        local pR, pG, pB = lr * 0.86, lg * 0.88, lb * 0.90
        panel:drawRect(dx + 2, dy, max(10, dw - 4), floor(dh * 0.46), alpha * 0.98, pR * 0.94, pG * 0.94, pB * 0.94)
        panel:drawRect(dx, dy + floor(dh * 0.46), dw, floor(dh * 0.26), alpha * 0.98, pR, pG, pB)
        panel:drawRect(dx + floor(dw * 0.22), dy + floor(dh * 0.72), max(8, floor(dw * 0.56)), floor(dh * 0.28), alpha * 0.96, pR * 0.88, pG * 0.88, pB * 0.88)
        panel:drawRect(dx, dy + floor(dh * 0.44), dw, 3, alpha * 0.40, 0.16, 0.18, 0.20)
    elseif kind == "sink" then
        local pR, pG, pB = lr * 0.86, lg * 0.88, lb * 0.90
        panel:drawRect(dx + floor(dw * 0.30), dy + floor(dh * 0.46), max(8, floor(dw * 0.40)), floor(dh * 0.54), alpha * 0.96, pR * 0.86, pG * 0.86, pB * 0.86)
        panel:drawRect(dx, dy + floor(dh * 0.26), dw, floor(dh * 0.22), alpha * 0.98, pR, pG, pB)
        panel:drawRect(dx + floor(dw * 0.42), dy + floor(dh * 0.08), max(4, floor(dw * 0.16)), floor(dh * 0.18), alpha * 0.94, lr * 0.60, lg * 0.62, lb * 0.66)
        panel:drawRect(dx + floor(dw * 0.34), dy + floor(dh * 0.08), max(8, floor(dw * 0.32)), 3, alpha * 0.96, lr * 0.68, lg * 0.70, lb * 0.74)
    elseif kind == "floor_lamp" then
        local poleX = dx + floor(dw * 0.5) - 2
        panel:drawRect(dx + floor(dw * 0.22), dy + dh - 5, max(10, floor(dw * 0.56)), 5, alpha * 0.98, lr * 0.30, lg * 0.26, lb * 0.20)
        panel:drawRect(poleX, dy + floor(dh * 0.26), 4, floor(dh * 0.74) - 4, alpha * 0.98, lr * 0.42, lg * 0.36, lb * 0.26)
        panel:drawRect(dx + 2, dy, max(12, dw - 4), floor(dh * 0.28), alpha * 0.98, lr * 0.88, lg * 0.78, lb * 0.56)
        panel:drawRect(dx, dy + floor(dh * 0.26), dw, 2, alpha * 0.55, 0.28, 0.22, 0.14)
    elseif kind == "speaker" then
        panel:drawRect(dx, dy, dw, dh, alpha * 0.98, 0.12, 0.12, 0.14)
        local c1 = max(8, floor(dw * 0.56))
        panel:drawRect(dx + floor((dw - c1) * 0.5), dy + floor(dh * 0.18), c1, c1, alpha * 0.86, 0.24, 0.24, 0.28)
        panel:drawRect(dx + floor((dw - c1) * 0.5), dy + floor(dh * 0.54), c1, c1, alpha * 0.86, 0.24, 0.24, 0.28)
    else
        PropsExt.Draw(panel, kind, dx, dy, dw, dh, lr, lg, lb, alpha)
    end
end

return Props
