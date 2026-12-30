-- Unified 4-Band Depth x 6-Tier Vertical Perspective Schema for PsychopatzConversationBackdrop.
-- Single source of truth tying walls, doors, windows, counters, furniture, upper cabinets,
-- rooftop silhouettes, distant trees, and NPC heights into one coherent human-eye-level scale.
-- Zero per-frame allocations, Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Conversation = PsychopatzCore.Conversation
local Schema = Conversation.BackdropSchema or {}
Conversation.BackdropSchema = Schema

local floor, max, min = math.floor, math.max, math.min

Schema.VERSION = 1

-- Single-metric scale law (1 PZ wall = 1.00 = 2.40m, 1.75m human NPC = 0.76 * wall).
Schema.NPC_TO_WALL_RATIO = 0.76
Schema.WALL_METERS = 2.40

Schema.RATIOS = {
    door = 0.85,
    window_top = 0.80,
    window_sill = 0.38,
    fridge = 0.75,
    locker = 0.75,
    bookshelf = 0.74,
    vending = 0.74,
    tall_fence = 0.70,
    wood_fence = 0.54,
    low_fence = 0.36,
    stove = 0.42,
    washer = 0.42,
    counter = 0.38,
    desk = 0.34,
    chair = 0.38,
    bench = 0.34,
    sofa = 0.36,
    bed = 0.34,
    upper_cab_bot = 0.62,
    upper_cab_h = 0.30,
    range_hood_bot = 0.60,
    range_hood_h = 0.22,
}

-- 4 Depth Bands shared across indoors & outdoors (aerial-perspective fog tint baked per band).
Schema.DEPTH_BANDS = {
    FAR  = { order = 1, fog = 0.50, parallax = 0.10 },
    MID  = { order = 2, fog = 0.22, parallax = 0.20 },
    BACK = { order = 3, fog = 0.06, parallax = 0.30 },
    FG   = { order = 4, fog = 0.00, parallax = 0.72 },
}

-- 6 Vertical Elevation Tiers derived from real Build 42 Tiles2x.pack census (oh=256, wall=192px).
Schema.VERTICAL_TIERS = {
    LOW_FLOOR      = { id = "LOW_FLOOR",      maxElev = 0.14, maxH = 94 },
    STD_STANDING   = { id = "STD_STANDING",   maxElev = 0.14, minH = 95, maxH = 144 },
    TALL_STANDING  = { id = "TALL_STANDING",  maxElev = 0.14, minH = 145 },
    SURFACE_TOP    = { id = "SURFACE_TOP",    minElev = 0.14, maxElev = 0.36 },
    MID_WALL_MOUNT = { id = "MID_WALL_MOUNT", minElev = 0.36, maxElev = 0.62 },
    HIGH_WALL_CAB  = { id = "HIGH_WALL_CAB",  minElev = 0.62 },
}

-- Hard per-frame draw budgets for adaptive compactness.
Schema.BUDGET = {
    maxIndoorProps = 8,
    maxOutdoorProps = 8,
    maxSurfaceProps = 4,
    maxWallMounts = 4,
    maxUpperCabs = 5,
    maxFarTrees = 6,
    farRingRadii = { 7, 10 },
    maxBoundaryProbes = 4,
}

-- Compute human-scaled wall unit in pixels directly from the viewport's rendered playH
-- (matches SquadStage flank NPC height = playH * 0.62 -> wallUnitPx = backNpcH / 0.76).
function Schema.WallUnitPx(playH, skyH)
    local backNpcH = max(48, floor(playH * 0.62))
    local ideal = floor(backNpcH / Schema.NPC_TO_WALL_RATIO)
    local ceilingCap = max(64, floor(skyH * 1.12))
    return min(ideal, ceilingCap)
end

-- Classify any real sprite into one of the 6 exact Build 42 vertical elevation tiers.
function Schema.ClassifyTier(elevRatio, th, realTs)
    local elev = tonumber(elevRatio) or 0
    local hNorm = (tonumber(th) or 96) / ((realTs == 1) and 0.5 or 1.0)
    if elev > 0.62 then return "HIGH_WALL_CAB" end
    if elev > 0.36 then return "MID_WALL_MOUNT" end
    if elev > 0.14 then return "SURFACE_TOP" end
    if hNorm >= 145 then return "TALL_STANDING" end
    if hNorm >= 95 then return "STD_STANDING" end
    return "LOW_FLOOR"
end

-- Canonical hero height ratio override for crisp NPC-relative proportions (zero tiny toy fridges!).
function Schema.CanonicalHeightRatio(heroKind, fallbackRatio)
    if heroKind == "fridge" or heroKind == "locker" or heroKind == "bookshelf" or heroKind == "vending" then
        return Schema.RATIOS.fridge
    elseif heroKind == "stove" or heroKind == "washer" or heroKind == "gas_pump" or heroKind == "atm" then
        return max(fallbackRatio or 0.42, Schema.RATIOS.stove)
    elseif heroKind == "bench" or heroKind == "sofa" or heroKind == "bed" or heroKind == "picnic_table" or heroKind == "pew" then
        return max(fallbackRatio or 0.34, Schema.RATIOS.bench)
    elseif heroKind == "concrete_bin" or heroKind == "trash_bin" then
        return 0.38
    elseif heroKind == "crate" or heroKind == "cardboard_box" then
        return min(fallbackRatio or 0.36, 0.36)
    elseif heroKind == "barrel" then
        return min(fallbackRatio or 0.42, 0.44)
    elseif heroKind == "generator" then
        return min(fallbackRatio or 0.36, 0.38)
    elseif heroKind == "mailbox" then
        return 0.46
    elseif heroKind == "bollard" then
        return 0.40
    elseif heroKind == "dumpster" or heroKind == "water_tank" then
        return max(fallbackRatio or 0.56, 0.54)
    elseif heroKind == "floor_lamp" then
        return max(fallbackRatio or 0.64, 0.62)
    end
    return fallbackRatio or 0.44
end

return Schema
