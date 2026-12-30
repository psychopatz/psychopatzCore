-- Straight 2D front-elevation renderer for UPPER CABINETS, WALL MOUNTS, and SURFACE-TOP props:
--   HIGH_WALL_CAB:  upper_cab, range_hood
--   MID_WALL_MOUNT: wall_shelf, wall_tv, clock, mirror
--   SURFACE_TOP:    microwave, coffee_maker, toaster, table_lamp, radio
-- Zero per-frame allocations, Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Conversation = PsychopatzCore.Conversation
local Mounts = Conversation.BackdropPropsMounts or {}
Conversation.BackdropPropsMounts = Mounts

local floor, max = math.floor, math.max

Mounts.ASPECT_MAP = {
    upper_cab = 1.15, range_hood = 1.65, wall_shelf = 1.85,
    wall_tv = 1.62, clock = 1.00, mirror = 0.72,
    microwave = 1.48, coffee_maker = 0.78, toaster = 1.24,
    table_lamp = 0.72, radio = 1.56,
}

function Mounts.AspectFor(kind)
    return Mounts.ASPECT_MAP[kind] or 1.00
end

function Mounts.ClassifyMount(key, tier)
    local lk = string.lower(key or "")
    if tier == "HIGH_WALL_CAB" then
        if lk:find("hood", 1, true) or lk:find("appliances_cooking_01_6", 1, true) then return "range_hood" end
        if lk:find("fixtures_counters", 1, true) or lk:find("cabinet", 1, true) then return "upper_cab" end
        return "wall_shelf"
    elseif tier == "SURFACE_TOP" then
        if lk:find("microwave", 1, true) or lk:find("appliances_cooking_01_2", 1, true) then return "microwave" end
        if lk:find("coffee", 1, true) or lk:find("espresso", 1, true) or lk:find("kettle", 1, true) then return "coffee_maker" end
        if lk:find("toaster", 1, true) then return "toaster" end
        if lk:find("radio", 1, true) or lk:find("stereo", 1, true) or lk:find("appliances_radio", 1, true) then return "radio" end
        if lk:find("lighting_indoor", 1, true) or lk:find("lamp", 1, true) then return "table_lamp" end
        if lk:find("television", 1, true) or lk:find("appliances_television", 1, true) then return "wall_tv" end
        return "microwave"
    elseif tier == "MID_WALL_MOUNT" then
        if lk:find("clock", 1, true) then return "clock" end
        if lk:find("mirror", 1, true) or lk:find("walls_decoration_01_0", 1, true) then return "mirror" end
        if lk:find("television", 1, true) or lk:find("appliances_television", 1, true) then return "wall_tv" end
        if lk:find("shelv", 1, true) or lk:find("rack", 1, true) then return "wall_shelf" end
        if lk:find("fixtures_counters", 1, true) or lk:find("cabinet", 1, true) then return "upper_cab" end
    end
    return nil
end

function Mounts.Draw(panel, kind, dx, dy, dw, dh, lr, lg, lb, alpha)
    if kind == "upper_cab" then
        local wR, wG, wB = lr * 0.42, lg * 0.30, lb * 0.19
        panel:drawRect(dx, dy, dw, dh, alpha * 0.98, wR, wG, wB)
        panel:drawRect(dx, dy, dw, 3, alpha * 0.96, wR * 1.18, wG * 1.18, wB * 1.18)
        panel:drawRect(dx, dy + dh - 3, dw, 3, alpha * 0.90, 0.04, 0.03, 0.02)
        local mid = dx + floor(dw * 0.5)
        panel:drawRect(mid - 1, dy + 3, 2, dh - 6, alpha * 0.55, 0.04, 0.03, 0.02)
        panel:drawRect(mid - 5, dy + dh - 10, 2, 5, alpha * 0.88, lr * 0.78, lg * 0.76, lb * 0.72)
        panel:drawRect(mid + 3, dy + dh - 10, 2, 5, alpha * 0.88, lr * 0.78, lg * 0.76, lb * 0.72)
    elseif kind == "range_hood" then
        local mR, mG, mB = lr * 0.68, lg * 0.70, lb * 0.72
        panel:drawRect(dx + floor(dw * 0.24), dy, floor(dw * 0.52), floor(dh * 0.56), alpha * 0.98, mR * 0.90, mG * 0.90, mB * 0.92)
        panel:drawRect(dx, dy + floor(dh * 0.52), dw, floor(dh * 0.48), alpha * 0.98, mR, mG, mB)
        panel:drawRect(dx + 4, dy + dh - 3, dw - 8, 3, alpha * 0.65, 0.08, 0.09, 0.10)
    elseif kind == "wall_shelf" then
        local wR, wG, wB = lr * 0.40, lg * 0.26, lb * 0.14
        panel:drawRect(dx, dy + dh - 4, dw, 4, alpha * 0.98, wR, wG, wB)
        panel:drawRect(dx + 4, dy + dh, 3, 4, alpha * 0.92, 0.14, 0.14, 0.16)
        panel:drawRect(dx + dw - 7, dy + dh, 3, 4, alpha * 0.92, 0.14, 0.14, 0.16)
        -- Books & jars resting cleanly on shelf top.
        panel:drawRect(dx + 6, dy + 4, max(4, floor(dw * 0.12)), dh - 8, alpha * 0.94, lr * 0.58, lg * 0.22, lb * 0.18)
        panel:drawRect(dx + 6 + max(6, floor(dw * 0.14)), dy + 6, max(4, floor(dw * 0.10)), dh - 10, alpha * 0.94, lr * 0.24, lg * 0.42, lb * 0.52)
        panel:drawRect(dx + dw - 14, dy + 6, 8, dh - 10, alpha * 0.92, lr * 0.72, lg * 0.68, lb * 0.58)
    elseif kind == "wall_tv" then
        panel:drawRect(dx, dy, dw, dh, alpha * 0.98, 0.08, 0.09, 0.11)
        panel:drawRect(dx + 3, dy + 3, max(8, dw - 6), max(6, dh - 6), alpha * 0.96, lr * 0.18, lg * 0.26, lb * 0.36)
        panel:drawRect(dx + 5, dy + 4, max(6, floor(dw * 0.28)), max(4, floor(dh * 0.28)), alpha * 0.18, 0.90, 0.95, 1.0)
    elseif kind == "clock" then
        panel:drawRect(dx, dy, dw, dh, alpha * 0.98, lr * 0.24, lg * 0.18, lb * 0.14)
        panel:drawRect(dx + 2, dy + 2, max(6, dw - 4), max(6, dh - 4), alpha * 0.98, lr * 0.92, lg * 0.90, lb * 0.86)
        local cx, cy = dx + floor(dw * 0.5), dy + floor(dh * 0.5)
        panel:drawRect(cx, cy - floor(dh * 0.28), 2, floor(dh * 0.30), alpha * 0.95, 0.08, 0.08, 0.10)
        panel:drawRect(cx, cy, floor(dw * 0.24), 2, alpha * 0.95, 0.08, 0.08, 0.10)
    elseif kind == "mirror" then
        panel:drawRect(dx, dy, dw, dh, alpha * 0.98, lr * 0.52, lg * 0.42, lb * 0.28)
        panel:drawRect(dx + 3, dy + 3, max(6, dw - 6), max(6, dh - 6), alpha * 0.98, lr * 0.64, lg * 0.72, lb * 0.78)
        panel:drawRect(dx + 5, dy + 5, max(3, floor(dw * 0.26)), max(6, floor(dh * 0.62)), alpha * 0.24, 0.95, 0.98, 1.0)
    elseif kind == "microwave" then
        local mR, mG, mB = lr * 0.78, lg * 0.80, lb * 0.82
        panel:drawRect(dx, dy, dw, dh, alpha * 0.98, mR, mG, mB)
        panel:drawRect(dx + 3, dy + 3, max(6, floor(dw * 0.62)), max(4, dh - 6), alpha * 0.94, 0.08, 0.10, 0.12)
        panel:drawRect(dx + floor(dw * 0.72), dy + 4, max(4, floor(dw * 0.20)), max(3, floor(dh * 0.36)), alpha * 0.88, 0.14, 0.32, 0.22)
    elseif kind == "coffee_maker" then
        panel:drawRect(dx, dy, dw, dh, alpha * 0.98, lr * 0.18, lg * 0.19, lb * 0.21)
        panel:drawRect(dx + 3, dy + floor(dh * 0.46), max(6, dw - 6), floor(dh * 0.48), alpha * 0.92, lr * 0.52, lg * 0.58, lb * 0.62)
        panel:drawRect(dx + 4, dy + floor(dh * 0.62), max(4, dw - 8), floor(dh * 0.28), alpha * 0.88, 0.14, 0.08, 0.05)
    elseif kind == "toaster" then
        panel:drawRect(dx, dy + 2, dw, dh - 2, alpha * 0.98, lr * 0.76, lg * 0.78, lb * 0.82)
        panel:drawRect(dx + 3, dy, dw - 6, 3, alpha * 0.88, 0.12, 0.12, 0.14)
    elseif kind == "radio" then
        panel:drawRect(dx, dy, dw, dh, alpha * 0.98, lr * 0.28, lg * 0.24, lb * 0.20)
        panel:drawRect(dx + 3, dy + 3, floor(dw * 0.42), max(4, dh - 6), alpha * 0.86, 0.12, 0.12, 0.14)
        panel:drawRect(dx + floor(dw * 0.52), dy + 4, max(5, floor(dw * 0.38)), max(3, floor(dh * 0.28)), alpha * 0.90, lr * 0.76, lg * 0.64, lb * 0.32)
    else
        -- table_lamp
        local px = dx + floor(dw * 0.5) - 2
        panel:drawRect(dx + floor(dw * 0.22), dy + dh - 5, max(8, floor(dw * 0.56)), 5, alpha * 0.98, lr * 0.38, lg * 0.32, lb * 0.24)
        panel:drawRect(px, dy + floor(dh * 0.48), 4, floor(dh * 0.52) - 4, alpha * 0.96, lr * 0.52, lg * 0.46, lb * 0.34)
        panel:drawRect(dx + 2, dy, max(10, dw - 4), floor(dh * 0.48), alpha * 0.98, lr * 0.90, lg * 0.80, lb * 0.58)
    end
end

return Mounts
