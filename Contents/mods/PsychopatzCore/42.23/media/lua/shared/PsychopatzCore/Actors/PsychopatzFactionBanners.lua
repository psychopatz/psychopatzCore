-- Canonical, provider-neutral faction-banner schema, deterministic generator,
-- and contrast helpers for PsychopatzCore, ProjectHoomans, and DynamicTrading.
--
-- Persistent banners contain only stable vanilla Build 42 map-symbol IDs,
-- color IDs, and bounded numeric transforms. Texture objects are resolved
-- strictly client-side by PsychopatzFactionBannerRenderer.
-- Kahlua2-safe Lua 5.1.

local Motifs = require "PsychopatzCore/Actors/PsychopatzFactionMotifs"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.FactionBanners = PsychopatzCore.FactionBanners or {}

local Banners = PsychopatzCore.FactionBanners

Banners.SCHEMA_VERSION = 1
Banners.MAX_LAYERS = 3

Banners.COLORS = {
    black = { r = 0.08, g = 0.08, b = 0.08 },
    gray = { r = 0.38, g = 0.38, b = 0.38 },
    white = { r = 0.92, g = 0.92, b = 0.88 },
    red = { r = 0.72, g = 0.10, b = 0.08 },
    blue = { r = 0.10, g = 0.24, b = 0.62 },
    green = { r = 0.08, g = 0.43, b = 0.16 },
    gold = { r = 0.86, g = 0.60, b = 0.08 },
    orange = { r = 0.88, g = 0.33, b = 0.06 },
    purple = { r = 0.42, g = 0.16, b = 0.56 },
}

Banners.COLOR_IDS = {
    "black", "gray", "white", "red", "blue",
    "green", "gold", "orange", "purple",
}

-- Stable IDs from Build 42's MapSymbolDefinitions. Paths are kept as primitives
-- so the client renderer works without Java definitions.
Banners.SYMBOLS = {
    Asterisk = "media/ui/LootableMaps/map_asterisk.png",
    Checkmark = "media/ui/LootableMaps/map_checkmark.png",
    Club = "media/ui/LootableMaps/map_club.png",
    Diamond = "media/ui/LootableMaps/map_diamond.png",
    Heart = "media/ui/LootableMaps/map_heart.png",
    Spade = "media/ui/LootableMaps/map_spade.png",
    Cross = "media/ui/LootableMaps/map_cross.png",
    Exclamation = "media/ui/LootableMaps/map_exclamation.png",
    Fire = "media/ui/LootableMaps/map_firet.png",
    Leaf = "media/ui/LootableMaps/map_leaf.png",
    Lightning = "media/ui/LootableMaps/map_lightning.png",
    Moon = "media/ui/LootableMaps/map_moon.png",
    Circle = "media/ui/LootableMaps/map_o.png",
    Question = "media/ui/LootableMaps/map_question.png",
    Radiation = "media/ui/LootableMaps/map_radiation.png",
    Skull = "media/ui/LootableMaps/map_skull.png",
    Star = "media/ui/LootableMaps/map_star.png",
    Sun = "media/ui/LootableMaps/map_sun.png",
    Triangle = "media/ui/LootableMaps/map_triangle.png",
    Snowflake = "media/ui/LootableMaps/map_snowflake.png",
    Pawprint = "media/ui/LootableMaps/map_pawprint.png",
    Heartbroken = "media/ui/LootableMaps/map_heartbroken.png",
    Eye = "media/ui/LootableMaps/map_eye.png",
    CrossedSwords = "media/ui/LootableMaps/map_crossedswords.png",
    House = "media/ui/LootableMaps/map_house.png",
    Tree = "media/ui/LootableMaps/map_tree.png",
}

Banners.SYMBOL_IDS = {
    "Asterisk", "Checkmark", "Club", "Diamond", "Heart",
    "Spade", "Cross", "Exclamation", "Fire", "Leaf",
    "Lightning", "Moon", "Circle", "Question", "Radiation",
    "Skull", "Star", "Sun", "Triangle", "Snowflake",
    "Pawprint", "Heartbroken", "Eye", "CrossedSwords",
    "House", "Tree",
}

local ARCHETYPE_SYMBOLS = {
    settler = { "House", "Heart", "Sun", "Tree", "Star", "Checkmark" },
    looter = { "Skull", "CrossedSwords", "Fire", "Lightning", "Spade", "Exclamation" },
    trader = { "Diamond", "Star", "Checkmark", "Circle", "Sun" },
    refugee = { "Heart", "Moon", "Pawprint", "Leaf", "Sun", "Star" },
}

local ARCHETYPE_COLORS = {
    settler = { "green", "blue", "gold" },
    looter = { "red", "black", "orange" },
    trader = { "blue", "gold", "purple" },
    refugee = { "green", "blue", "purple" },
}

local function normalizeArchetypeBucket(archetypeID)
    local raw = string.lower(tostring(archetypeID or ""))
    if ARCHETYPE_SYMBOLS[raw] then return raw end
    if raw:find("trader", 1, true) or raw:find("merchant", 1, true)
        or raw:find("caravan", 1, true) or raw:find("broker", 1, true)
    then return "trader" end
    if raw:find("looter", 1, true) or raw:find("raider", 1, true)
        or raw:find("bandit", 1, true) or raw:find("hostile", 1, true)
    then return "looter" end
    if raw:find("refugee", 1, true) or raw:find("drifter", 1, true) then
        return "refugee"
    end
    return "settler"
end

local function finite(value, fallback)
    value = tonumber(value)
    if value == nil or value ~= value
        or value == math.huge or value == -math.huge
    then
        return tonumber(fallback) or 0
    end
    return value
end

local function clamp(value, minimum, maximum, fallback)
    return math.max(minimum, math.min(maximum, finite(value, fallback)))
end

local function revision(value)
    return math.max(0, math.floor(finite(value, 0)))
end

local function stableNumber(value)
    local hash = 5381
    local source = tostring(value or "")
    for index = 1, #source do
        hash = (hash * 33 + string.byte(source, index)) % 2147483647
    end
    return hash
end

local function pick(values, seed, salt)
    return values[(stableNumber(tostring(seed) .. ":" .. tostring(salt)) % #values) + 1]
end

local function generatedLayer(symbolID, colorID, scale, x, y)
    return {
        symbolID = symbolID,
        colorID = colorID,
        scale = scale,
        offsetX = x,
        offsetY = y,
    }
end

function Banners.Luminance(color)
    if type(color) ~= "table" then return 0.5 end
    local r = tonumber(color.r) or 0.5
    local g = tonumber(color.g) or 0.5
    local b = tonumber(color.b) or 0.5
    return 0.2126 * r + 0.7152 * g + 0.0722 * b
end

-- Computes a guaranteed-readable woven cloth RGB + fold shade RGB that never
-- conflicts with the given banner accent color.
function Banners.PickContrastCloth(accentColor)
    local r = type(accentColor) == "table" and (tonumber(accentColor.r) or 0.86) or 0.86
    local g = type(accentColor) == "table" and (tonumber(accentColor.g) or 0.60) or 0.60
    local b = type(accentColor) == "table" and (tonumber(accentColor.b) or 0.08) or 0.08
    if Banners.Luminance(accentColor) >= 0.42 then
        -- Bright banner -> rich deep woven slate/charcoal cloth.
        local fr = math.min(0.22, r * 0.10 + 0.07)
        local fg = math.min(0.24, g * 0.10 + 0.08)
        local fb = math.min(0.28, b * 0.12 + 0.12)
        return fr, fg, fb, 0.03, 0.03, 0.04
    end
    -- Dark banner -> crisp warm parchment cloth.
    return 0.84, 0.80, 0.72, 0.66, 0.62, 0.54
end

function Banners.GetColor(colorID)
    return Banners.COLORS[tostring(colorID or "")] or Banners.COLORS.white
end

function Banners.GetTexturePath(symbolID)
    return Banners.SYMBOLS[tostring(symbolID or "")]
end

function Banners.ResolvePrimaryColor(banner)
    if type(banner) == "table" and type(banner.layers) == "table" and banner.layers[1] then
        return Banners.GetColor(banner.layers[1].colorID)
    end
    return Banners.COLORS.white
end

function Banners.ContrastRatio(colorA, colorB)
    local lumA, lumB
    if type(colorA) == "table" and colorB == nil and type(colorA.backgroundColorID) == "string" then
        lumA = Banners.Luminance(Banners.GetColor(colorA.backgroundColorID))
        lumB = Banners.Luminance(Banners.ResolvePrimaryColor(colorA))
    else
        lumA = Banners.Luminance(colorA)
        lumB = Banners.Luminance(colorB)
    end
    local hi = math.max(lumA, lumB)
    local lo = math.min(lumA, lumB)
    return (hi + 0.05) / (lo + 0.05), math.abs(lumA - lumB)
end

function Banners.HasReadableContrast(banner, minDelta)
    if type(banner) ~= "table" then return false, 0 end
    local bg = Banners.GetColor(banner.backgroundColorID)
    local fg = Banners.ResolvePrimaryColor(banner)
    local delta = math.abs(Banners.Luminance(bg) - Banners.Luminance(fg))
    return delta >= (tonumber(minDelta) or 0.32), delta
end

function Banners.EnsureReadableContrast(banner, minDelta)
    local normalized = Banners.Normalize(banner)
    local ok = Banners.HasReadableContrast(normalized, minDelta)
    if ok then return normalized end
    local fg = Banners.ResolvePrimaryColor(normalized)
    normalized.backgroundColorID = (Banners.Luminance(fg) >= 0.42) and "black" or "white"
    return normalized
end

function Banners.Generate(archetypeID, seed, factionName)
    local bucket = normalizeArchetypeBucket(archetypeID)
    local symbols = ARCHETYPE_SYMBOLS[bucket] or ARCHETYPE_SYMBOLS.settler
    local colors = ARCHETYPE_COLORS[bucket] or ARCHETYPE_COLORS.settler
    local motifColor, motifSymbol = Motifs.MatchFactionName(factionName)
    local primary = (motifSymbol and Banners.SYMBOLS[motifSymbol]) and motifSymbol
        or pick(symbols, seed, "primary")
    local accent = pick({ "Asterisk", "Circle", "Diamond", "Triangle", "Star" }, seed, "accent")
    local background = (motifColor and Banners.COLORS[motifColor]) and motifColor
        or pick(colors, seed, "background")
    local bgLum = Banners.Luminance(Banners.GetColor(background))
    local foreground
    if bgLum >= 0.42 then
        foreground = "black"
    elseif background == "black" or background == "gray" then
        foreground = pick({ "white", "gold", "red" }, seed, "foreground")
    else
        foreground = pick({ "white", "gold" }, seed, "foreground")
    end
    return {
        schemaVersion = Banners.SCHEMA_VERSION,
        backgroundColorID = background,
        layers = {
            generatedLayer(primary, foreground, 0.76, 0, 0),
            generatedLayer(
                accent,
                pick(colors, seed, "accent_color"),
                0.34,
                ((stableNumber(tostring(seed) .. ":x") % 17) - 8) / 100,
                ((stableNumber(tostring(seed) .. ":y") % 17) - 8) / 100
            ),
        },
        revision = 0,
    }
end

function Banners.NormalizeLayer(value)
    local source = type(value) == "table" and value or {}
    if type(source.symbolID) ~= "string" or not Banners.SYMBOLS[source.symbolID] then
        return nil
    end
    local colorID = Banners.COLORS[source.colorID] and source.colorID or "white"
    return {
        symbolID = source.symbolID,
        colorID = colorID,
        scale = clamp(source.scale, 0.2, 1.0, 0.75),
        offsetX = clamp(source.offsetX, -0.35, 0.35, 0),
        offsetY = clamp(source.offsetY, -0.35, 0.35, 0),
    }
end

function Banners.Normalize(value, archetypeID, seed, factionName)
    local source = type(value) == "table" and value or nil
    local fallback = Banners.Generate(
        archetypeID,
        tostring(seed or archetypeID or "faction"),
        factionName
    )
    if not source then return fallback end
    local output = {
        schemaVersion = Banners.SCHEMA_VERSION,
        backgroundColorID = Banners.COLORS[source.backgroundColorID]
            and source.backgroundColorID or fallback.backgroundColorID,
        layers = {},
        revision = revision(source.revision),
    }
    local rawLayers = type(source.layers) == "table" and source.layers or {}
    for index = 1, math.min(#rawLayers, Banners.MAX_LAYERS) do
        local layer = Banners.NormalizeLayer(rawLayers[index])
        if layer then
            output.layers[#output.layers + 1] = layer
        end
    end
    if #output.layers == 0 then
        output.layers = fallback.layers
    end
    return output
end

return Banners
