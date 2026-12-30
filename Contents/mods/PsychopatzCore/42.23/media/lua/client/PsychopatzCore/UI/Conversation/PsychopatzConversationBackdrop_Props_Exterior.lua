-- Straight 2D front-elevation renderer for exterior, street, park, commercial & industrial
-- Build 42 sprite families (bench, concrete_bin, dumpster, picnic_table, table_high/low, pew,
-- tent, campfire, mailbox, hydrant, bollard, gas_pump, atm, display_rack, tombstone, planter,
-- hay_bale, pallet, machinery, water_tank). Zero per-frame allocations, Kahlua2-safe.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Conversation = PsychopatzCore.Conversation
local PropsExt = Conversation.BackdropPropsExterior or {}
Conversation.BackdropPropsExterior = PropsExt

local floor, max = math.floor, math.max

PropsExt.ASPECT_MAP = {
    bench = 1.95, concrete_bin = 0.86, dumpster = 1.62, picnic_table = 1.85,
    table_high = 1.48, table_low = 1.38, pew = 2.05, tent = 1.68,
    campfire = 1.24, mailbox = 0.56, hydrant = 0.58, bollard = 0.42,
    gas_pump = 0.62, atm = 0.64, display_rack = 0.92, tombstone = 0.66,
    planter = 1.26, hay_bale = 1.32, pallet = 1.42, machinery = 1.24,
    water_tank = 0.86,
}

PropsExt.FOREGROUND_KINDS = {
    bench = true, concrete_bin = true, mailbox = true, hydrant = true,
    bollard = true, campfire = true, table_low = true, hay_bale = true,
    pallet = true, planter = true, tombstone = true,
}

function PropsExt.Draw(panel, kind, dx, dy, dw, dh, lr, lg, lb, alpha)
    if kind == "bench" then
        local wR, wG, wB = lr * 0.58, lg * 0.42, lb * 0.24
        local iR, iG, iB = lr * 0.14, lg * 0.15, lb * 0.17
        -- Wrought-iron end frames & legs.
        panel:drawRect(dx + 2, dy + floor(dh * 0.10), 4, floor(dh * 0.90), alpha * 0.98, iR, iG, iB)
        panel:drawRect(dx + dw - 6, dy + floor(dh * 0.10), 4, floor(dh * 0.90), alpha * 0.98, iR, iG, iB)
        panel:drawRect(dx, dy + floor(dh * 0.44), 8, 4, alpha * 0.96, iR * 1.2, iG * 1.2, iB * 1.2)
        panel:drawRect(dx + dw - 8, dy + floor(dh * 0.44), 8, 4, alpha * 0.96, iR * 1.2, iG * 1.2, iB * 1.2)
        -- Horizontal wooden backrest slats + seat slats (matches classic park bench!).
        local slatH = max(3, floor(dh * 0.10))
        for s = 0, 2 do
            local sy = dy + floor(dh * (0.08 + s * 0.13))
            panel:drawRect(dx + 4, sy, dw - 8, slatH, alpha * 0.98, wR * (1.02 - s * 0.06), wG * (1.02 - s * 0.06), wB * (1.02 - s * 0.06))
        end
        panel:drawRect(dx + 2, dy + floor(dh * 0.54), dw - 4, max(6, floor(dh * 0.16)), alpha * 0.98, wR * 1.12, wG * 1.12, wB * 1.12)
        panel:drawRect(dx + 2, dy + floor(dh * 0.68), dw - 4, 2, alpha * 0.50, 0.06, 0.04, 0.02)
        panel:drawRect(dx + floor(dw * 0.48), dy + floor(dh * 0.68), 4, floor(dh * 0.32), alpha * 0.92, iR, iG, iB)
    elseif kind == "concrete_bin" then
        -- Flat straight concrete square outdoor trash bin with flush top chute opening.
        local cR, cG, cB = lr * 0.58, lg * 0.57, lb * 0.55
        panel:drawRect(dx, dy + floor(dh * 0.12), dw, floor(dh * 0.88), alpha * 0.98, cR, cG, cB)
        panel:drawRect(dx - 1, dy, dw + 2, max(6, floor(dh * 0.16)), alpha * 0.98, cR * 1.14, cG * 1.14, cB * 1.14)
        local holeW = max(10, floor(dw * 0.46))
        panel:drawRect(dx + floor((dw - holeW) * 0.5), dy + 2, holeW, max(4, floor(dh * 0.10)), alpha * 0.94, 0.06, 0.06, 0.07)
        -- Subtle concrete block seam lines.
        panel:drawRect(dx + 2, dy + floor(dh * 0.46), dw - 4, 1, alpha * 0.28, 0.14, 0.14, 0.14)
        panel:drawRect(dx + 2, dy + floor(dh * 0.72), dw - 4, 1, alpha * 0.28, 0.14, 0.14, 0.14)
        panel:drawRect(dx, dy + dh - 4, dw, 4, alpha * 0.56, 0.08, 0.08, 0.09)
    elseif kind == "dumpster" then
        local gR, gG, gB = lr * 0.22, lg * 0.34, lb * 0.24
        panel:drawRect(dx, dy + floor(dh * 0.16), dw, floor(dh * 0.80), alpha * 0.98, gR, gG, gB)
        panel:drawRect(dx - 2, dy, dw + 4, max(6, floor(dh * 0.18)), alpha * 0.98, 0.12, 0.13, 0.14)
        panel:drawRect(dx + 4, dy + floor(dh * 0.42), dw - 8, 3, alpha * 0.60, gR * 0.72, gG * 0.72, gB * 0.72)
        panel:drawRect(dx + 4, dy + floor(dh * 0.70), dw - 8, 3, alpha * 0.60, gR * 0.72, gG * 0.72, gB * 0.72)
        panel:drawRect(dx + 4, dy + dh - 5, 6, 5, alpha * 0.96, 0.08, 0.08, 0.09)
        panel:drawRect(dx + dw - 10, dy + dh - 5, 6, 5, alpha * 0.96, 0.08, 0.08, 0.09)
    elseif kind == "picnic_table" then
        local wR, wG, wB = lr * 0.48, lg * 0.34, lb * 0.20
        panel:drawRect(dx + floor(dw * 0.12), dy, floor(dw * 0.76), max(5, floor(dh * 0.14)), alpha * 0.98, wR * 1.08, wG * 1.08, wB * 1.08)
        panel:drawRect(dx, dy + floor(dh * 0.44), dw, max(5, floor(dh * 0.14)), alpha * 0.98, wR * 0.96, wG * 0.96, wB * 0.96)
        panel:drawRect(dx + floor(dw * 0.18), dy + floor(dh * 0.14), 5, floor(dh * 0.86), alpha * 0.96, wR * 0.74, wG * 0.74, wB * 0.74)
        panel:drawRect(dx + floor(dw * 0.78), dy + floor(dh * 0.14), 5, floor(dh * 0.86), alpha * 0.96, wR * 0.74, wG * 0.74, wB * 0.74)
    elseif kind == "table_high" or kind == "table_low" then
        local wR, wG, wB = lr * 0.46, lg * 0.32, lb * 0.18
        local topH = (kind == "table_low") and max(5, floor(dh * 0.20)) or max(5, floor(dh * 0.12))
        panel:drawRect(dx, dy, dw, topH, alpha * 0.98, wR * 1.12, wG * 1.12, wB * 1.12)
        panel:drawRect(dx + 4, dy + topH, 4, dh - topH, alpha * 0.96, wR * 0.78, wG * 0.78, wB * 0.78)
        panel:drawRect(dx + dw - 8, dy + topH, 4, dh - topH, alpha * 0.96, wR * 0.78, wG * 0.78, wB * 0.78)
    elseif kind == "pew" then
        local wR, wG, wB = lr * 0.38, lg * 0.24, lb * 0.14
        panel:drawRect(dx + 2, dy, dw - 4, floor(dh * 0.56), alpha * 0.98, wR, wG, wB)
        panel:drawRect(dx, dy + floor(dh * 0.54), dw, max(6, floor(dh * 0.18)), alpha * 0.98, wR * 1.14, wG * 1.14, wB * 1.14)
        panel:drawRect(dx, dy + floor(dh * 0.30), 6, floor(dh * 0.70), alpha * 0.98, wR * 0.84, wG * 0.84, wB * 0.84)
        panel:drawRect(dx + dw - 6, dy + floor(dh * 0.30), 6, floor(dh * 0.70), alpha * 0.98, wR * 0.84, wG * 0.84, wB * 0.84)
    elseif kind == "tent" then
        local tR, tG, tB = lr * 0.36, lg * 0.44, lb * 0.30
        local rows = 6
        for r = 0, rows - 1 do
            local frac = r / rows
            local rw = max(10, floor(dw * (0.28 + frac * 0.72)))
            local ry = dy + floor(dh * frac)
            local rh = floor(dh / rows) + 1
            panel:drawRect(dx + floor((dw - rw) * 0.5), ry, rw, rh, alpha * 0.98, tR * (1.06 - frac * 0.12), tG * (1.06 - frac * 0.12), tB * (1.06 - frac * 0.12))
        end
        local doorW = max(8, floor(dw * 0.24))
        panel:drawRect(dx + floor((dw - doorW) * 0.5), dy + floor(dh * 0.40), doorW, floor(dh * 0.60), alpha * 0.92, 0.08, 0.09, 0.08)
    elseif kind == "campfire" then
        panel:drawRect(dx + 4, dy + dh - 8, dw - 8, 8, alpha * 0.96, lr * 0.42, lg * 0.40, lb * 0.38)
        panel:drawRect(dx + floor(dw * 0.22), dy + dh - 14, floor(dw * 0.56), 7, alpha * 0.96, lr * 0.28, lg * 0.18, lb * 0.10)
        panel:drawRect(dx + floor(dw * 0.34), dy + floor(dh * 0.36), floor(dw * 0.32), floor(dh * 0.36), alpha * 0.82, 0.96, 0.48, 0.12)
        panel:drawRect(dx + floor(dw * 0.42), dy + floor(dh * 0.18), floor(dw * 0.16), floor(dh * 0.34), alpha * 0.86, 1.0, 0.82, 0.26)
    elseif kind == "mailbox" then
        local bR, bG, bB = lr * 0.20, lg * 0.32, lb * 0.54
        panel:drawRect(dx + 2, dy + floor(dh * 0.06), dw - 4, floor(dh * 0.62), alpha * 0.98, bR, bG, bB)
        panel:drawRect(dx, dy, dw, max(6, floor(dh * 0.14)), alpha * 0.98, bR * 1.15, bG * 1.15, bB * 1.15)
        panel:drawRect(dx + 5, dy + floor(dh * 0.24), max(6, dw - 10), 4, alpha * 0.88, 0.06, 0.08, 0.12)
        panel:drawRect(dx + 4, dy + floor(dh * 0.68), 4, floor(dh * 0.32), alpha * 0.96, bR * 0.72, bG * 0.72, bB * 0.72)
        panel:drawRect(dx + dw - 8, dy + floor(dh * 0.68), 4, floor(dh * 0.32), alpha * 0.96, bR * 0.72, bG * 0.72, bB * 0.72)
    elseif kind == "hydrant" then
        local hR, hG, hB = lr * 0.72, lg * 0.18, lb * 0.16
        local bodyY = dy + floor(dh * 0.18)
        panel:drawRect(dx + floor(dw * 0.22), bodyY, floor(dw * 0.56), max(4, dh - (bodyY - dy) - 4), alpha * 0.98, hR, hG, hB)
        panel:drawRect(dx + floor(dw * 0.14), dy + floor(dh * 0.10), floor(dw * 0.72), max(5, floor(dh * 0.14)), alpha * 0.98, hR * 1.10, hG * 1.10, hB * 1.10)
        panel:drawRect(dx, dy + floor(dh * 0.38), dw, max(5, floor(dh * 0.16)), alpha * 0.96, hR * 0.88, hG * 0.88, hB * 0.88)
        panel:drawRect(dx + floor(dw * 0.12), dy + dh - 5, floor(dw * 0.76), 5, alpha * 0.98, hR * 0.76, hG * 0.76, hB * 0.76)
    elseif kind == "bollard" then
        panel:drawRect(dx + floor(dw * 0.22), dy + 4, max(6, floor(dw * 0.56)), dh - 4, alpha * 0.98, lr * 0.54, lg * 0.54, lb * 0.50)
        panel:drawRect(dx + floor(dw * 0.18), dy, max(8, floor(dw * 0.64)), 6, alpha * 0.98, lr * 0.80, lg * 0.64, lb * 0.18)
    elseif kind == "gas_pump" then
        local pR, pG, pB = lr * 0.78, lg * 0.78, lb * 0.80
        panel:drawRect(dx, dy, dw, dh, alpha * 0.98, pR, pG, pB)
        panel:drawRect(dx, dy, dw, max(8, floor(dh * 0.22)), alpha * 0.98, lr * 0.70, lg * 0.18, lb * 0.16)
        panel:drawRect(dx + 5, dy + floor(dh * 0.28), max(8, dw - 10), floor(dh * 0.22), alpha * 0.92, 0.10, 0.12, 0.16)
        panel:drawRect(dx + 3, dy + dh - 5, dw - 6, 5, alpha * 0.90, 0.14, 0.14, 0.16)
    elseif kind == "atm" then
        panel:drawRect(dx, dy, dw, dh, alpha * 0.98, lr * 0.24, lg * 0.30, lb * 0.42)
        panel:drawRect(dx + 5, dy + floor(dh * 0.16), max(8, dw - 10), floor(dh * 0.28), alpha * 0.94, lr * 0.46, lg * 0.72, lb * 0.88)
        panel:drawRect(dx + 5, dy + floor(dh * 0.52), max(8, dw - 10), floor(dh * 0.14), alpha * 0.86, 0.12, 0.14, 0.18)
    elseif kind == "display_rack" then
        local mR, mG, mB = lr * 0.62, lg * 0.64, lb * 0.66
        panel:drawRect(dx, dy, 4, dh, alpha * 0.98, mR * 0.78, mG * 0.78, mB * 0.78)
        panel:drawRect(dx + dw - 4, dy, 4, dh, alpha * 0.98, mR * 0.78, mG * 0.78, mB * 0.78)
        for s = 0, 3 do
            local sy = dy + 4 + floor(s * (dh - 8) / 3.5)
            panel:drawRect(dx + 2, sy, dw - 4, 3, alpha * 0.96, mR, mG, mB)
            panel:drawRect(dx + 6, sy - 6, max(4, floor((dw - 14) * 0.42)), 6, alpha * 0.88, lr * 0.52, lg * 0.36, lb * 0.26)
            panel:drawRect(dx + floor(dw * 0.54), sy - 5, max(4, floor((dw - 14) * 0.34)), 5, alpha * 0.88, lr * 0.30, lg * 0.46, lb * 0.54)
        end
    elseif kind == "tombstone" then
        local sR, sG, sB = lr * 0.52, lg * 0.53, lb * 0.54
        panel:drawRect(dx + 3, dy + floor(dh * 0.12), dw - 6, floor(dh * 0.80), alpha * 0.98, sR, sG, sB)
        panel:drawRect(dx + floor(dw * 0.18), dy, floor(dw * 0.64), floor(dh * 0.18), alpha * 0.98, sR * 1.06, sG * 1.06, sB * 1.06)
        panel:drawRect(dx, dy + dh - 6, dw, 6, alpha * 0.96, sR * 0.82, sG * 0.82, sB * 0.82)
        panel:drawRect(dx + 7, dy + floor(dh * 0.34), max(6, dw - 14), 2, alpha * 0.38, 0.16, 0.16, 0.18)
    elseif kind == "planter" then
        panel:drawRect(dx, dy + floor(dh * 0.52), dw, floor(dh * 0.48), alpha * 0.98, lr * 0.58, lg * 0.52, lb * 0.46)
        panel:drawRect(dx + 4, dy + floor(dh * 0.18), dw - 8, floor(dh * 0.38), alpha * 0.96, lr * 0.22, lg * 0.44, lb * 0.20)
        panel:drawRect(dx + floor(dw * 0.16), dy, floor(dw * 0.68), floor(dh * 0.28), alpha * 0.96, lr * 0.28, lg * 0.52, lb * 0.24)
    elseif kind == "hay_bale" then
        local hR, hG, hB = lr * 0.72, lg * 0.60, lb * 0.28
        panel:drawRect(dx, dy, dw, dh, alpha * 0.98, hR, hG, hB)
        panel:drawRect(dx + floor(dw * 0.26), dy, 2, dh, alpha * 0.68, hR * 0.56, hG * 0.50, hB * 0.32)
        panel:drawRect(dx + floor(dw * 0.72), dy, 2, dh, alpha * 0.68, hR * 0.56, hG * 0.50, hB * 0.32)
    elseif kind == "pallet" then
        local wR, wG, wB = lr * 0.48, lg * 0.34, lb * 0.20
        panel:drawRect(dx, dy + floor(dh * 0.24), dw, max(4, floor(dh * 0.18)), alpha * 0.98, wR, wG, wB)
        panel:drawRect(dx, dy + dh - 5, dw, 5, alpha * 0.98, wR * 0.84, wG * 0.84, wB * 0.84)
        panel:drawRect(dx + 4, dy + floor(dh * 0.42), 6, floor(dh * 0.58) - 5, alpha * 0.94, wR * 0.68, wG * 0.68, wB * 0.68)
        panel:drawRect(dx + dw - 10, dy + floor(dh * 0.42), 6, floor(dh * 0.58) - 5, alpha * 0.94, wR * 0.68, wG * 0.68, wB * 0.68)
    elseif kind == "water_tank" then
        local mR, mG, mB = lr * 0.46, lg * 0.50, lb * 0.54
        panel:drawRect(dx, dy + floor(dh * 0.08), dw, floor(dh * 0.68), alpha * 0.98, mR, mG, mB)
        panel:drawRect(dx + floor(dw * 0.14), dy, floor(dw * 0.72), floor(dh * 0.12), alpha * 0.98, mR * 1.14, mG * 1.14, mB * 1.14)
        panel:drawRect(dx + 6, dy + floor(dh * 0.76), 5, floor(dh * 0.24), alpha * 0.96, mR * 0.68, mG * 0.68, mB * 0.68)
        panel:drawRect(dx + dw - 11, dy + floor(dh * 0.76), 5, floor(dh * 0.24), alpha * 0.96, mR * 0.68, mG * 0.68, mB * 0.68)
    else
        -- machinery
        local mR, mG, mB = lr * 0.36, lg * 0.40, lb * 0.42
        panel:drawRect(dx, dy + 4, dw, dh - 4, alpha * 0.98, mR, mG, mB)
        panel:drawRect(dx + 3, dy, dw - 6, 6, alpha * 0.96, mR * 0.80, mG * 0.80, mB * 0.80)
        panel:drawRect(dx + 6, dy + floor(dh * 0.20), floor(dw * 0.44), floor(dh * 0.40), alpha * 0.90, 0.12, 0.14, 0.16)
        panel:drawRect(dx + dw - 14, dy + floor(dh * 0.22), 8, 8, alpha * 0.92, lr * 0.72, lg * 0.62, lb * 0.16)
        panel:drawRect(dx + 4, dy + dh - 4, dw - 8, 4, alpha * 0.82, 0.06, 0.06, 0.08)
    end
end

return PropsExt
