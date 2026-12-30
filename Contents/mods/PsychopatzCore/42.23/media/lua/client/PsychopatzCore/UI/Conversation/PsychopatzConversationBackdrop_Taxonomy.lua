-- Pure Build 42 & mod-agnostic sprite classification taxonomy for PsychopatzConversationBackdrop.
-- Zero world mutation, zero per-frame allocations, Kahlua2-safe Lua 5.1.

require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop_Catalog"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Conversation = PsychopatzCore.Conversation
local Catalog = Conversation.BackdropCatalog
local Taxonomy = Conversation.BackdropTaxonomy or {}
Conversation.BackdropTaxonomy = Taxonomy

Taxonomy.EXCLUDED_OVERLAY_FLAGS = {
    "WallOverlay", "FloorOverlay", "attachedFloor",
    "attachedCeiling", "attachedSurface", "invisible",
    "attachedN", "attachedS", "attachedE", "attachedW",
    "attachedNW", "attachedSE",
}
Taxonomy.WINDOW_FLAGS = { "windowN", "windowW", "WindowN", "WindowW" }
Taxonomy.DOOR_FLAGS = { "doorN", "doorW", "DoorWallN", "DoorWallW", "DoubleDoor1", "DoubleDoor2" }
Taxonomy.WALL_FLAGS = { "WallN", "WallW", "WallNW", "cutN", "cutW", "WallNTrans", "WallWTrans" }
Taxonomy.TRANSIENT_NAMES = {
    Player = true, Zombie = true, Survivor = true,
    WorldInventoryItem = true, DeadBody = true,
}
Taxonomy.CUSTOM_RULES = { fence = {}, hedge = {}, foliage = {}, counter = {}, art = {}, hero = {} }

-- Mod extension hook: register a custom substring -> value rule without editing PsychopatzCore.
function Taxonomy.RegisterRule(category, matchStr, result)
    local bucket = Taxonomy.CUSTOM_RULES[category]
    if type(bucket) ~= "table" or type(matchStr) ~= "string" or matchStr == "" then return false end
    bucket[string.lower(matchStr)] = (result == nil) and true or result
    return true
end

local function matchCustomRule(category, lk)
    local bucket = Taxonomy.CUSTOM_RULES[category]
    if not bucket then return nil end
    for pat, val in pairs(bucket) do
        if lk:find(pat, 1, true) ~= nil then return val end
    end
    return nil
end

local function getPropStr(pr, name)
    local fn = pr and pr.get or nil
    if type(fn) ~= "function" then return nil end
    local v = fn(pr, name)
    if type(v) == "string" and v ~= "" then return v end
    return nil
end

local function clamp(v, lo, hi) local n = tonumber(v) or lo; return n < lo and lo or (n > hi and hi or n) end

-- Universal dynamic proportion solver using packed PZ texture metrics (no per-sprite height tables!).
-- Returns realTs, heightRatio (vs 1 wall = 96*ts), elevRatio (off floor), placement ("ground"/"elevated"/"wall").
function Taxonomy.ComputeProportions(tw, th, ox, oy, ow, oh, isFlatEdge)
    local cOw = tonumber(ow) or 0
    local cOh = tonumber(oh) or th or 256
    local realTs = ((cOw >= 96 and cOw <= 160) or (cOw == 0 and cOh >= 192)) and 2 or 1
    local wallU = 96 * realTs
    local w = tonumber(tw) or (32 * realTs)
    local h = tonumber(th) or wallU
    local rawH = isFlatEdge and math.max(16 * realTs, h - 16 * realTs) or math.max(16 * realTs, h - math.min(h * 0.48, w * 0.28))
    local heightRatio = clamp(rawH / wallU, 0.14, isFlatEdge and 1.20 or 1.80)
    local botY = (tonumber(oy) or 0) + h
    local elevRatio = (cOh >= 64) and clamp((cOh * 0.88 - botY) / wallU, 0, 1.0) or 0
    local placement = (elevRatio > 0.35) and "wall" or ((elevRatio > 0.10) and "elevated" or "ground")
    return realTs, heightRatio, elevRatio, placement
end

-- Property-first hero furniture classifier: renders universal boxy/standing iso items
-- as crisp straight 2D front elevations instead of diamond-tilted blocks!
function Taxonomy.ClassifyHeroProp(key, pr)
    local lk = string.lower(key or "")
    local custom = matchCustomRule("hero", lk)
    if custom then return custom end
    local cn = string.lower(getPropStr(pr, "CustomName") or "")
    local gn = string.lower(getPropStr(pr, "GroupName") or "")
    local mat = string.lower(getPropStr(pr, "Material") or "")
    local all = cn .. " " .. gn .. " " .. lk
    -- Exact multi-purpose vanilla sheet index overrides first (trashcontainers, street_decoration, park, lighting_indoor).
    local idxKind = Catalog.ClassifyIndexOverride(key)
    if idxKind == false then return nil end
    if idxKind then return idxKind end
    if all:find("cardboard", 1, true) or cn:find("moving box", 1, true) then return "cardboard_box" end
    if all:find("dumpster", 1, true) then return "dumpster" end
    if all:find("picnic", 1, true) then return "picnic_table" end
    if all:find("bench", 1, true) then return "bench" end
    if all:find("pew", 1, true) then return "pew" end
    if all:find("trash", 1, true) or all:find("garbage", 1, true) or cn:find("bin", 1, true)
        or lk:find("fixtures_bathroom_01_5", 1, true) or lk:find("location_community_school_01_3", 1, true)
    then return (mat:find("concrete", 1, true) or mat:find("stone", 1, true)) and "concrete_bin" or "trash_bin" end
    if all:find("mailbox", 1, true) or all:find("postbox", 1, true) then return "mailbox" end
    if all:find("hydrant", 1, true) then return "hydrant" end
    if all:find("gas pump", 1, true) or all:find("fuel pump", 1, true) then return "gas_pump" end
    if all:find("atm", 1, true) then return "atm" end
    if all:find("tombstone", 1, true) or all:find("gravestone", 1, true) or all:find("headstone", 1, true) then return "tombstone" end
    if all:find("tent", 1, true) then return "tent" end
    if all:find("campfire", 1, true) then return "campfire" end
    if all:find("hay", 1, true) and all:find("bale", 1, true) then return "hay_bale" end
    if all:find("pallet", 1, true) then return "pallet" end
    if all:find("planter", 1, true) then return "planter" end
    if all:find("water tank", 1, true) then return "water_tank" end
    if all:find("barrel", 1, true) or all:find("drum", 1, true) then return "barrel" end
    if all:find("generator", 1, true) or lk:find("appliances_misc_01_", 1, true) then return "generator" end
    if all:find("vending", 1, true) or all:find("arcade", 1, true) or all:find("pop machine", 1, true) then return "vending" end
    if all:find("fridge", 1, true) or all:find("refrigerat", 1, true) or all:find("freezer", 1, true) then return "fridge" end
    if all:find("stove", 1, true) or all:find("oven", 1, true) or all:find("appliances_cooking", 1, true) then return "stove" end
    if all:find("washer", 1, true) or all:find("dryer", 1, true) or all:find("appliances_laundry", 1, true) then return "washer" end
    if all:find("locker", 1, true) or lk:find("location_community_school_01_0", 1, true)
        or lk:find("location_community_school_01_1", 1, true)
    then return "locker" end
    if all:find("bookcase", 1, true) or all:find("bookshelf", 1, true) or all:find("shelv", 1, true)
        or lk:find("furniture_shelving_", 1, true)
    then return "bookshelf" end
    if all:find("cabinet", 1, true) or all:find("filing", 1, true) or all:find("dresser", 1, true)
        or all:find("drawers", 1, true) or all:find("nightstand", 1, true)
        or lk:find("furniture_storage_", 1, true)
    then return "cabinet" end
    if all:find("television", 1, true) or cn == "tv" or lk:find("appliances_television", 1, true) then return "tv" end
    if all:find("speaker", 1, true) or all:find("stereo", 1, true) then return "speaker" end
    if all:find("sofa", 1, true) or all:find("couch", 1, true) or all:find("armchair", 1, true) or all:find("loveseat", 1, true) then return "sofa" end
    if all:find("bed", 1, true) and not all:find("flowerbed", 1, true) then return "bed" end
    if all:find("toilet", 1, true) or lk:find("fixtures_bathroom_01_0", 1, true) or lk:find("fixtures_bathroom_01_1", 1, true) then return "toilet" end
    if all:find("sink", 1, true) or lk:find("fixtures_sinks_", 1, true) then return "sink" end
    if (all:find("lamp", 1, true) and not all:find("lighting_outdoor", 1, true))
        or lk:find("lighting_indoor_01_56", 1, true) or lk:find("lighting_indoor_01_57", 1, true) or lk:find("lighting_indoor_01_58", 1, true)
        or lk:find("lighting_indoor_03_2", 1, true) or lk:find("lighting_indoor_03_3", 1, true) or lk:find("lighting_indoor_03_5", 1, true)
    then return "floor_lamp" end
    if all:find("desk", 1, true) or all:find("workbench", 1, true) then return "desk" end
    if all:find("crate", 1, true) or lk:find("carpentry_01_16", 1, true)
        or lk:find("carpentry_01_17", 1, true) or lk:find("carpentry_01_18", 1, true)
    then
        if not mat:find("cardboard", 1, true) then return "crate" end
        return "cardboard_box"
    end
    -- Complete 282-family vanilla Build 42 catalog fallback (eliminates diamond-tilted cubes!).
    local tier = Catalog.Lookup(key)
    if type(tier) == "string" and tier:sub(1, 5) == "hero:" then
        return tier:sub(6)
    end
    return nil
end

function Taxonomy.IsPlanarSignKey(key)
    local tier = Catalog.Lookup(key)
    return tier == "planar"
end

function Taxonomy.IsCatalogExcluded(key)
    return Catalog.Lookup(key) == "exclude"
end

function Taxonomy.MaterialTint(pr, key)
    return Catalog.MaterialTint(pr, key)
end

function Taxonomy.HasFlag(props, flagName)
    local fn = props and props.has or nil
    if type(fn) ~= "function" then return false end
    local flag = IsoFlagType and IsoFlagType[flagName] or nil
    if flag ~= nil then return fn(props, flag) == true end
    return fn(props, flagName) == true
end

function Taxonomy.HasAnyFlag(props, list)
    if not props then return false end
    for i = 1, #list do if Taxonomy.HasFlag(props, list[i]) then return true end end
    return false
end

function Taxonomy.InferWallIsNorth(ox, tw, ts, pr)
    -- Prefer real ox geometry when present; fall back to explicit WallN/WallW flags on custom/mod walls.
    if ox ~= nil and tw ~= nil then
        local center = (ox or 0) + (tw or 0) * 0.5
        if center >= (32 * ts) then return true end
        if (ox or 0) <= 8 * ts and (tw or 0) >= 24 * ts then return false end
    end
    if pr then
        if Taxonomy.HasFlag(pr, "WallN") and not Taxonomy.HasFlag(pr, "WallW") then return true end
        if Taxonomy.HasFlag(pr, "WallW") and not Taxonomy.HasFlag(pr, "WallN") then return false end
    end
    return ((ox or 0) + (tw or 0) * 0.5) >= (32 * ts)
end

function Taxonomy.IsCleanSingleFaceWall(pr, tw, th, ts, key)
    if Taxonomy.HasFlag(pr, "WallNW") then return false end
    if tw > 42 * ts or th < 48 * ts then return false end
    if Taxonomy.HasFlag(pr, "WallNTrans") or Taxonomy.HasFlag(pr, "WallWTrans")
        or Taxonomy.HasFlag(pr, "windowN") or Taxonomy.HasFlag(pr, "windowW")
        or Taxonomy.HasFlag(pr, "WindowN") or Taxonomy.HasFlag(pr, "WindowW")
        or Taxonomy.HasFlag(pr, "DoorWallN") or Taxonomy.HasFlag(pr, "DoorWallW")
        or Taxonomy.HasFlag(pr, "transparentN") or Taxonomy.HasFlag(pr, "transparentW")
    then return false end
    local lk = string.lower(key or "")
    if lk:find("garage", 1, true) or lk:find("window", 1, true)
        or lk:find("door", 1, true) or lk:find("cutout", 1, true)
        or lk:find("frame", 1, true)
    then return false end
    return true
end

function Taxonomy.IsWaterLike(pr, key)
    if Taxonomy.HasFlag(pr, "water") then return true end
    local lk = string.lower(key or "")
    return lk:find("water", 1, true) ~= nil or lk:find("blends_natural_02_", 1, true) ~= nil
end

function Taxonomy.IsHedgeKey(key)
    local lk = string.lower(key or "")
    if lk:find("hedge", 1, true) ~= nil or lk:find("boxwood", 1, true) ~= nil then return true, false, false end
    local idx = tonumber(lk:match("f_bushes_2_(%d+)"))
    if idx ~= nil then
        if idx >= 0 and idx <= 3 then return true, true, false end
        if idx >= 4 and idx <= 7 then return true, false, false end
        if (idx >= 10 and idx <= 13) or idx == 20 or idx == 21 then return true, true, true end
        if (idx >= 14 and idx <= 17) or idx == 22 or idx == 23 then return true, false, true end
        return false, false, false
    end
    local vIdx = tonumber(lk:match("vegetation_ornamental_%d+_(%d+)"))
    if vIdx ~= nil then
        if (vIdx >= 0 and vIdx <= 3) or vIdx == 10 or vIdx == 11 then return true, true, false end
        if (vIdx >= 4 and vIdx <= 7) or vIdx == 12 or vIdx == 13 then return true, false, false end
    end
    return false, false, false
end

function Taxonomy.IsFoliageKey(key)
    local lk = string.lower(key or "")
    if lk:find("newgrass", 1, true) ~= nil or lk:find("bushes", 1, true) ~= nil
        or lk:find("flowerbed", 1, true) ~= nil or lk:find("d_plants", 1, true) ~= nil
        or lk:find("weed", 1, true) ~= nil or lk:find("fern", 1, true) ~= nil
        or lk:find("hedge", 1, true) ~= nil or lk:find("vegetation_foliage", 1, true) ~= nil
        or lk:find("vegetation_gardening", 1, true) ~= nil or lk:find("vegetation_farm", 1, true) ~= nil
        or lk:find("vegetation_indoor", 1, true) ~= nil or lk:find("vegetation_drying", 1, true) ~= nil
        or lk:find("foraging", 1, true) ~= nil or lk:find("shrub", 1, true) ~= nil
        or lk:find("clover", 1, true) ~= nil or lk:find("wildflower", 1, true) ~= nil
        or lk:find("lavender", 1, true) ~= nil
    then return true end
    local vIdx = tonumber(lk:match("vegetation_ornamental_%d+_(%d+)"))
    if vIdx ~= nil and (vIdx == 8 or vIdx == 9 or (vIdx >= 16 and vIdx <= 23) or (vIdx >= 32 and vIdx <= 39)) then
        return true
    end
    return false
end

function Taxonomy.IsFloatingWallMount(oy, th, oh)
    if oh and oh >= 64 then
        return ((oy or 0) + th) < (oh * 0.84)
    end
    return false
end

function Taxonomy.IsInvalidFloorTile(tw, th, ts, key)
    if tw < 58 * ts or th < 30 * ts or th > 34 * ts then return true end
    local lk = string.lower(key or "")
    if lk == "blends_street_01_2" or lk == "blends_street_01_8" then return true end
    return false
end

function Taxonomy.ComputeFenceHeightRatio(th, oh, key)
    local realTs = (oh and oh >= 192) and 2 or 1
    local rawH = tonumber(th) or (96 * realTs)
    local lk = string.lower(key or "")
    if lk:find("fencing_damaged_01_", 1, true) and rawH > 236 * (realTs * 0.5) then
        local idx = tonumber(lk:match("fencing_damaged_01_(%d+)"))
        if idx and idx >= 8 and idx <= 15 then rawH = 54 * realTs end
    end
    local effH = math.max(24 * realTs, rawH - 16 * realTs)
    return math.max(0.28, math.min(0.98, effH / (96 * realTs)))
end

function Taxonomy.ClassifyFenceStyle(key, pr)
    local lk = string.lower(key or "")
    local custom = matchCustomRule("fence", lk)
    if type(custom) == "string" then return custom end
    if pr then
        local mat = string.lower(getPropStr(pr, "Material") or "")
        local gn = string.lower(getPropStr(pr, "GroupName") or "")
        local cn = string.lower(getPropStr(pr, "CustomName") or "")
        local combined = mat .. " " .. gn .. " " .. cn
        if combined:find("chain", 1, true) or combined:find("wire", 1, true) then return "chainlink" end
        if combined:find("barbed", 1, true) or combined:find("razor", 1, true) then return "mesh_barbed" end
        if combined:find("sandbag", 1, true) or combined:find("gabion", 1, true) then return "sandbag" end
        if combined:find("balustrade", 1, true) then return "balustrade" end
        if combined:find("concrete", 1, true) then return "concrete" end
        if combined:find("brick", 1, true) or combined:find("stone", 1, true) then return "brick" end
        if combined:find("white", 1, true) and combined:find("wood", 1, true) then return "white_wood" end
        if combined:find("metal", 1, true) or combined:find("iron", 1, true) or combined:find("steel", 1, true) then return "iron" end
    end
    if lk:find("sandbag", 1, true) or lk:find("gabion", 1, true) then return "sandbag" end
    if lk:find("balustrade", 1, true) then return "balustrade" end
    if lk:find("barbed", 1, true) or lk:find("razor", 1, true) then return "mesh_barbed" end
    if lk:find("brick", 1, true) or lk:find("stone", 1, true) then return "brick" end
    if lk:find("concrete", 1, true) then return "concrete" end
    if lk:find("chain", 1, true) or lk:find("wire", 1, true) then return "chainlink" end
    if lk:find("iron", 1, true) then return "iron" end
    if lk:find("white", 1, true) and (lk:find("wood", 1, true) or lk:find("picket", 1, true) or lk:find("fence", 1, true)) then return "white_wood" end
    if lk:find("carpentry", 1, true) or lk:find("wood", 1, true) or lk:find("picket", 1, true) or lk:find("plank", 1, true) then return "wood" end
    local gIdx = tonumber(lk:match("fixtures_doors_fences_%d+_(%d+)"))
    if gIdx ~= nil then
        if gIdx >= 128 then return "chainlink" end
        if gIdx >= 112 then return "ranch_metal" end
        if gIdx >= 96 then return "wood" end
        if gIdx >= 80 then return "iron" end
        if gIdx >= 64 then return "chainlink" end
        if gIdx >= 48 then return "wood" end
        if gIdx >= 24 then return "iron" end
        if gIdx >= 16 then return "chainlink" end
        if gIdx >= 8 then return "white_wood" end
        return "iron"
    end
    local idx = tonumber(lk:match("fencing_01_(%d+)"))
    if idx ~= nil then
        if idx >= 120 then return "wood" end
        if idx >= 112 then return "barrier" end
        if idx >= 104 then return "balustrade" end
        if idx >= 96 then return "sandbag" end
        if idx >= 88 then return "mesh_barbed" end
        if idx >= 80 then return "mesh_panel" end
        if idx >= 72 then return "wood" end
        if idx >= 64 then return "iron" end
        if idx >= 56 then return "chainlink" end
        if idx >= 48 then return "security" end
        if idx >= 40 then return "concrete" end
        if idx >= 32 then return "wood" end
        if idx >= 24 then return "chainlink" end
        if idx >= 16 then return "ranch" end
        if idx >= 8 then return "wood" end
        return "iron"
    end
    if lk:find("fencing_burnt_", 1, true) then return "burnt_wood" end
    if lk:find("fencing_damaged_06_", 1, true) then return "mesh_barbed" end
    if lk:find("fencing_damaged_05_", 1, true) then return "mesh_panel" end
    if lk:find("fencing_damaged_04_", 1, true) then return "iron" end
    if lk:find("fencing_damaged_03_", 1, true) or lk:find("fencing_damaged_01b_", 1, true) then return "white_wood" end
    if lk:find("fencing_damaged_02_", 1, true) then return "chainlink" end
    local dIdx = tonumber(lk:match("fencing_damaged_01_(%d+)"))
    if dIdx ~= nil then
        if (dIdx >= 0 and dIdx <= 7) or (dIdx >= 96 and dIdx <= 103) then return "iron" end
        if dIdx >= 8 and dIdx <= 15 then return "white_wood" end
        if dIdx >= 24 and dIdx <= 39 then return "chainlink" end
        return "wood"
    end
    local rIdx = tonumber(lk:match("fixtures_railings_01_(%d+)"))
    if rIdx ~= nil then
        if (rIdx >= 64 and rIdx <= 79) or (rIdx >= 128 and rIdx <= 143) then return "white_wood" end
        if (rIdx >= 32 and rIdx <= 63) or (rIdx >= 80 and rIdx <= 111) then return "wood" end
        return "iron"
    end
    return "wood"
end

function Taxonomy.IsPoleOrLampKey(key, tw, th, ts)
    local lk = string.lower(key or "")
    if lk:find("lighting_outdoor_01", 1, true) then
        local idx = tonumber(lk:match("lighting_outdoor_01_(%d+)"))
        if idx ~= nil and idx >= 24 and idx <= 47 then return false end
        return th >= 52 * ts
    end
    if lk:find("street_decoration_01_", 1, true) then
        local idx = tonumber(lk:match("street_decoration_01_(%d+)"))
        -- Only tall street signs/poles (_0..7, _8..11, _22..24) belong in poles; mailboxes (_18..21) & bollards (_12..16) are waist-high props!
        if idx ~= nil and ((idx >= 0 and idx <= 11) or idx == 22 or idx == 24) and th >= 42 * ts then return true end
        return false
    end
    if lk:find("lamppost", 1, true) or lk:find("streetlight", 1, true) or lk:find("flagpole", 1, true) then
        return th >= 48 * ts
    end
    return false
end

function Taxonomy.IsGroundDecorKey(key)
    local lk = string.lower(key or "")
    if lk:find("boulders_", 1, true) or lk:find("stone", 1, true) or lk:find("rock", 1, true) then return "stone" end
    if lk:find("d_trash_", 1, true) or lk:find("trash&junk", 1, true) or lk:find("trash_01_", 1, true) then return "garbage" end
    if lk:find("street_decoration_01_", 1, true) then
        local idx = tonumber(lk:match("street_decoration_01_(%d+)"))
        if idx ~= nil and idx >= 32 and idx <= 47 then return "tube" end
    end
    if lk:find("wheelstop", 1, true) or lk:find("curb", 1, true) or lk:find("pipe", 1, true) or lk:find("tube", 1, true) then
        return "tube"
    end
    return nil
end

function Taxonomy.IsStairsKey(objName, key)
    if objName == "Stairs" then return true end
    local lk = string.lower(key or "")
    return lk:find("fixtures_stairs", 1, true) ~= nil or lk:find("stairs", 1, true) ~= nil
end

function Taxonomy.IsWallArtKey(key)
    local lk = string.lower(key or "")
    if lk:find("walls_decoration_%d+_on", 1, false) or lk:find("_on_", 1, true) then return false end
    return lk:find("walls_decoration_", 1, true) ~= nil
        or lk:find("painting", 1, true) ~= nil or lk:find("picture", 1, true) ~= nil
        or lk:find("poster", 1, true) ~= nil or lk:find("tapestry", 1, true) ~= nil
        or lk:find("banner", 1, true) ~= nil or lk:find("art_", 1, true) ~= nil
end

function Taxonomy.IsExcludedScatterKey(key)
    local lk = string.lower(key or "")
    if lk:find("overlay_counters", 1, true) ~= nil then return true end
    local bIdx = tonumber(lk:match("f_bushes_1_(%d+)"))
    if bIdx ~= nil and ((bIdx >= 32 and bIdx <= 63) or (bIdx >= 88 and bIdx <= 95) or (bIdx >= 120 and bIdx <= 125)) then
        return true
    end
    return Catalog.Lookup(key) == "exclude"
end

function Taxonomy.IsCounterKey(key)
    local lk = string.lower(key or "")
    return lk:find("fixtures_counters_", 1, true) ~= nil
        or (lk:find("counter", 1, true) ~= nil and lk:find("overlay", 1, true) == nil)
end

function Taxonomy.IsFenceKey(key, pr)
    local lk = string.lower(key or "")
    if matchCustomRule("fence", lk) ~= nil then return true end
    if pr then
        -- Property-first mod compatibility: HoppableN/W (not window/bed/chair) => automatic fence/low barrier!
        if (Taxonomy.HasFlag(pr, "HoppableN") or Taxonomy.HasFlag(pr, "HoppableW"))
            and not (Taxonomy.HasFlag(pr, "windowN") or Taxonomy.HasFlag(pr, "windowW")
                or Taxonomy.HasFlag(pr, "bed") or Taxonomy.HasFlag(pr, "IsStackable"))
        then return true end
        local cn = string.lower(getPropStr(pr, "CustomName") or "")
        local gn = string.lower(getPropStr(pr, "GroupName") or "")
        if cn:find("fence", 1, true) or gn:find("fence", 1, true) or cn:find("railing", 1, true) then return true end
    end
    return lk:find("fencing_", 1, true) ~= nil or lk:find("fence", 1, true) ~= nil
        or lk:find("picket", 1, true) ~= nil or lk:find("railing", 1, true) ~= nil
        or lk:find("fixtures_doors_fences", 1, true) ~= nil
end

function Taxonomy.ClassifyDoorStyle(key)
    local lk = string.lower(key or "")
    if lk:find("fences", 1, true) or lk:find("gate", 1, true) then return "gate" end
    if lk:find("garage", 1, true) then return "garage" end
    if lk:find("glass", 1, true) or lk:find("store", 1, true) or lk:find("diner", 1, true) then return "glass" end
    if lk:find("commercial", 1, true) or lk:find("indus", 1, true) or lk:find("metal", 1, true) or lk:find("steel", 1, true) then return "metal" end
    return "wood"
end

function Taxonomy.IsSmallSignOrSliver(tw, th, key)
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

-- Detect warm/cool indoor ambient light props (lamps, TVs, fireplaces/stoves), honoring live power/lit state!
function Taxonomy.DetectInteriorLightSource(objName, key, obj)
    local lk = string.lower(key or "")
    local kind = nil
    if objName == "LightSwitch" or lk:find("lighting_indoor", 1, true) or lk:find("lamp", 1, true) then
        kind = "lamp"
    elseif objName == "Fireplace" or lk:find("fireplace", 1, true) or lk:find("campfire", 1, true)
        or lk:find("woodstove", 1, true) or lk:find("antique_oven", 1, true)
    then kind = "fire"
    elseif objName == "Television" or lk:find("appliances_television", 1, true) or lk:find("television", 1, true) then
        kind = "tv"
    end
    if not kind then return nil end
    -- Respect live off/blackout states when the PZ IsoObject exposes isActivated / isLit / isOn.
    if obj ~= nil then
        if type(obj.isLit) == "function" then return (obj:isLit() == true) and kind or nil end
        if type(obj.isActivated) == "function" then return (obj:isActivated() == true) and kind or nil end
        if type(obj.isOn) == "function" then return (obj:isOn() == true) and kind or nil end
    end
    return kind
end

return Taxonomy
