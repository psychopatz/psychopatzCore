-- Unified, self-registering actor trait registry & deterministic generator.
-- Shared across PsychopatzCore, ProjectHoomans, DynamicTrading, and addons.
-- Mods register traits & generation groups without editing Core.
-- Kahlua2-safe Lua 5.1, zero bare table.sort.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ActorTraits = PsychopatzCore.ActorTraits or {}

local Traits = PsychopatzCore.ActorTraits

Traits.VERSION = 1
Traits.Definitions = Traits.Definitions or {}
Traits.Ordered = Traits.Ordered or {}
Traits.Aliases = Traits.Aliases or {}
Traits.GenerationGroups = Traits.GenerationGroups or {}
Traits.GenerationGroupOrder = Traits.GenerationGroupOrder or {}
Traits.Revision = tonumber(Traits.Revision) or 0

local DEFAULT_ICON = "media/ui/Traits/trait_generic.png"

local function copy(value, seen)
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then return seen[value] end
    local out = {}
    seen[value] = out
    for k, v in pairs(value) do
        out[copy(k, seen)] = copy(v, seen)
    end
    return out
end

local function normalizeID(value)
    if type(value) ~= "string" then return nil end
    value = string.lower(value)
    if value == "" or string.find(value, "%s") then return nil end
    return value
end

local function humanize(value)
    local text = tostring(value or "")
    text = string.gsub(text, "^core_", "")
    text = string.gsub(text, "^pnc_", "")
    text = string.gsub(text, "_", " ")
    local words = {}
    for w in string.gmatch(text, "%S+") do
        words[#words + 1] = string.upper(string.sub(w, 1, 1)) .. string.lower(string.sub(w, 2))
    end
    return #words > 0 and table.concat(words, " ") or tostring(value or "")
end

local function tr(key, fallback)
    if type(getText) == "function" and type(key) == "string" and key ~= "" then
        local ok, value = pcall(getText, key)
        if ok and value and value ~= "" and value ~= key then
            return tostring(value)
        end
    end
    return tostring(fallback or "")
end

local function stableHash(text)
    local hash = 5381
    text = tostring(text or "")
    for i = 1, #text do
        hash = ((hash * 33) + string.byte(text, i)) % 2147483647
    end
    return hash
end

function Traits.RegisterGenerationGroup(definition, options)
    options = type(options) == "table" and options or {}
    if type(definition) ~= "table" then return false, "invalid_generation_group" end
    local id = normalizeID(definition.id)
    if not id then return false, "invalid_generation_group_id" end
    local noneWeight = math.max(0, tonumber(definition.noneWeight) or 0)
    local priority = tonumber(definition.priority) or 100
    local existing = Traits.GenerationGroups[id]
    if existing and options.override ~= true then
        return true, id
    end
    local spec = copy(definition)
    spec.id = id
    spec.noneWeight = noneWeight
    spec.priority = priority
    if not existing then
        Traits.GenerationGroupOrder[#Traits.GenerationGroupOrder + 1] = id
    end
    Traits.GenerationGroups[id] = spec
    Traits.Revision = Traits.Revision + 1
    return true, id
end

function Traits.GetGenerationGroups()
    local out = {}
    for i = 1, #Traits.GenerationGroupOrder do
        local id = Traits.GenerationGroupOrder[i]
        local spec = Traits.GenerationGroups[id]
        if spec then out[#out + 1] = copy(spec) end
    end
    PC_Util.sort(out, function(a, b)
        local pa = tonumber(a.priority) or 100
        local pb = tonumber(b.priority) or 100
        if pa ~= pb then return pa < pb end
        return tostring(a.id) < tostring(b.id)
    end)
    return out
end

function Traits.Register(definition, options)
    options = type(options) == "table" and options or {}
    if type(definition) ~= "table" then return false, "invalid_trait_definition" end
    local id = normalizeID(definition.id)
    if not id then return false, "invalid_trait_id" end
    if Traits.Definitions[id] and options.override ~= true then
        return false, "duplicate_trait:" .. id
    end
    local spec = copy(definition)
    spec.id = id
    spec.label = tostring(spec.label or humanize(id))
    spec.description = tostring(spec.description or spec.label)
    spec.iconPath = type(spec.iconPath) == "string" and spec.iconPath ~= ""
        and spec.iconPath or ("media/ui/Traits/trait_" .. id .. ".png")
    spec.priority = tonumber(spec.priority) or 100
    spec.source = tostring(spec.source or "core")
    spec.excludes = type(spec.excludes) == "table" and spec.excludes or {}
    spec.effects = type(spec.effects) == "table" and spec.effects or {}
    if spec.generation and type(spec.generation) == "table" then
        local gID = normalizeID(spec.generation.group)
        if gID then
            spec.generation.group = gID
            spec.generation.weight = math.max(0, tonumber(spec.generation.weight) or 1)
            if not Traits.GenerationGroups[gID] then
                Traits.RegisterGenerationGroup({ id = gID, noneWeight = 35, priority = 100 })
            end
        end
    end
    local isNew = Traits.Definitions[id] == nil
    Traits.Definitions[id] = spec
    Traits.Aliases[id] = id
    if type(spec.aliases) == "table" then
        for i = 1, #spec.aliases do
            local alias = normalizeID(spec.aliases[i])
            if alias then Traits.Aliases[alias] = id end
        end
    end
    if isNew then
        Traits.Ordered[#Traits.Ordered + 1] = id
    end
    Traits.Revision = Traits.Revision + 1
    return true, id
end

function Traits.NormalizeID(value)
    local id = normalizeID(value)
    return id and (Traits.Aliases[id] or (Traits.Definitions[id] and id)) or nil
end

function Traits.GetDefinition(value)
    local id = Traits.NormalizeID(value)
    local def = id and Traits.Definitions[id] or nil
    return def and copy(def) or nil
end

function Traits.List(filter)
    filter = type(filter) == "table" and filter or nil
    local out = {}
    for i = 1, #Traits.Ordered do
        local def = Traits.Definitions[Traits.Ordered[i]]
        if def then
            local ok = true
            if filter and filter.source and def.source ~= filter.source then ok = false end
            if filter and filter.group and (not def.generation or def.generation.group ~= filter.group) then ok = false end
            if ok then out[#out + 1] = copy(def) end
        end
    end
    return out
end

local function conflictsWithAny(candidateDef, pickedSet)
    for i = 1, #(candidateDef.excludes or {}) do
        local otherID = Traits.NormalizeID(candidateDef.excludes[i])
        if otherID and pickedSet[otherID] then return true end
    end
    for existingID in pairs(pickedSet) do
        local existingDef = Traits.Definitions[existingID]
        if existingDef then
            for i = 1, #(existingDef.excludes or {}) do
                if Traits.NormalizeID(existingDef.excludes[i]) == candidateDef.id then
                    return true
                end
            end
        end
    end
    return false
end

-- Deterministic seeded generation across registered generation groups.
-- options.groups = { "trade_style", "trade_temperament" } filters groups.
function Traits.Generate(seed, options)
    options = type(options) == "table" and options or {}
    local allowedGroups = nil
    if type(options.groups) == "table" and #options.groups > 0 then
        allowedGroups = {}
        for i = 1, #options.groups do
            local g = normalizeID(options.groups[i])
            if g then allowedGroups[g] = true end
        end
    end
    local groups = Traits.GetGenerationGroups()
    local picked = {}
    local pickedSet = {}
    for gi = 1, #groups do
        local group = groups[gi]
        if not allowedGroups or allowedGroups[group.id] then
            local candidates = {}
            local totalWeight = tonumber(group.noneWeight) or 0
            for ti = 1, #Traits.Ordered do
                local def = Traits.Definitions[Traits.Ordered[ti]]
                if def and def.generation and def.generation.group == group.id
                    and (tonumber(def.generation.weight) or 0) > 0
                    and not conflictsWithAny(def, pickedSet)
                then
                    candidates[#candidates + 1] = def
                    totalWeight = totalWeight + def.generation.weight
                end
            end
            if #candidates > 0 and totalWeight > 0 then
                local roll = stableHash(tostring(seed or "") .. "|trait:" .. group.id) % math.max(1, math.floor(totalWeight))
                local cursor = tonumber(group.noneWeight) or 0
                if roll >= cursor then
                    for ci = 1, #candidates do
                        cursor = cursor + candidates[ci].generation.weight
                        if roll < cursor then
                            local chosen = candidates[ci].id
                            picked[#picked + 1] = chosen
                            pickedSet[chosen] = true
                            break
                        end
                    end
                end
            end
        end
    end
    return picked
end

-- Aggregate numeric effects across a trait ID list for a channel
-- ("commerce", "personality", "speechStyle", "behavior", etc.).
-- Keys ending in "Mult" multiply together (identity 1.0); others sum (identity 0.0).
function Traits.AggregateModifiers(traitIDs, channel)
    local out = {}
    if type(traitIDs) ~= "table" or type(channel) ~= "string" then return out end
    for i = 1, #traitIDs do
        local raw = traitIDs[i]
        local id = Traits.NormalizeID(type(raw) == "table" and raw.id or raw)
        local def = id and Traits.Definitions[id] or nil
        local bucket = def and def.effects and def.effects[channel] or nil
        if type(bucket) == "table" then
            for k, v in pairs(bucket) do
                local num = tonumber(v)
                if num ~= nil then
                    if string.sub(k, -4) == "Mult" then
                        out[k] = (out[k] or 1.0) * num
                    else
                        out[k] = (out[k] or 0.0) + num
                    end
                end
            end
        end
    end
    return out
end

-- Build UI-ready entries for PsychopatzCharacterWindow Info tab.
function Traits.ResolvePresentationList(traitIDs)
    if type(traitIDs) ~= "table" then return nil end
    local out = {}
    local seen = {}
    for i = 1, #traitIDs do
        local raw = traitIDs[i]
        if type(raw) == "table" and raw.id and raw.label then
            local norm = Traits.NormalizeID(raw.id) or tostring(raw.id)
            if not seen[norm] then
                seen[norm] = true
                out[#out + 1] = {
                    id = norm,
                    label = tostring(raw.label),
                    description = tostring(raw.description or raw.label),
                    iconPath = raw.iconPath or DEFAULT_ICON,
                }
            end
        else
            local id = Traits.NormalizeID(raw)
            local def = id and Traits.Definitions[id] or nil
            if def and not seen[id] then
                seen[id] = true
                out[#out + 1] = {
                    id = id,
                    label = tr(def.labelKey, def.label),
                    description = tr(def.descriptionKey, def.description),
                    iconPath = def.iconPath or DEFAULT_ICON,
                }
            elseif type(raw) == "string" and raw ~= "" and not seen[raw] then
                seen[raw] = true
                out[#out + 1] = {
                    id = raw,
                    label = humanize(raw),
                    description = humanize(raw),
                    iconPath = DEFAULT_ICON,
                }
            end
        end
    end
    PC_Util.sort(out, function(a, b)
        return tostring(a.label or "") < tostring(b.label or "")
    end)
    return out
end

-- Default reusable trade & social generation groups and definitions.
local CORE_GROUPS = {
    { id = "trade_style", noneWeight = 20, priority = 70 },
    { id = "trade_temperament", noneWeight = 30, priority = 80 },
    { id = "trade_focus", noneWeight = 45, priority = 90 },
}

local CORE_TRADE_TRAITS = {
    {
        id = "core_shrewd",
        labelKey = "UI_PC_Trait_Shrewd",
        label = "Shrewd",
        descriptionKey = "UI_PC_Trait_Shrewd_Description",
        description = "Drives a hard bargain. Higher sell prices and lower buy offers.",
        source = "commerce",
        aliases = { "shrewd", "hard_bargainer" },
        excludes = { "core_generous" },
        generation = { group = "trade_style", weight = 28 },
        effects = {
            commerce = { sellPriceMult = 1.12, buyPriceMult = 0.90, haggleBonus = 0.12 },
            personality = { greed = 0.12 },
        },
    },
    {
        id = "core_generous",
        labelKey = "UI_PC_Trait_Generous",
        label = "Generous",
        descriptionKey = "UI_PC_Trait_Generous_Description",
        description = "Offers fairer prices and softens penalties during hard times.",
        source = "commerce",
        aliases = { "generous", "fair_dealer" },
        excludes = { "core_shrewd" },
        generation = { group = "trade_style", weight = 22 },
        effects = {
            commerce = { sellPriceMult = 0.92, buyPriceMult = 1.08, haggleBonus = 0.10 },
            personality = { forgiveness = 0.12, sociability = 0.06 },
        },
    },
    {
        id = "core_thrifty",
        labelKey = "UI_PC_Trait_Thrifty",
        label = "Thrifty",
        descriptionKey = "UI_PC_Trait_Thrifty_Description",
        description = "Watches every dollar closely and dislikes overpaying for stock.",
        source = "commerce",
        aliases = { "thrifty" },
        generation = { group = "trade_style", weight = 20 },
        effects = {
            commerce = { buyPriceMult = 0.88, sellPriceMult = 1.05 },
            personality = { greed = 0.08 },
        },
    },
    {
        id = "core_suspicious",
        labelKey = "UI_PC_Trait_Suspicious",
        label = "Suspicious",
        descriptionKey = "UI_PC_Trait_Suspicious_Description",
        description = "Slow to trust strangers; harder to haggle with until proven reliable.",
        source = "social",
        aliases = { "suspicious" },
        excludes = { "core_trusting" },
        generation = { group = "trade_temperament", weight = 22 },
        effects = {
            commerce = { haggleBonus = -0.15, trustGainMult = 0.80 },
            personality = { sociability = -0.08 },
        },
    },
    {
        id = "core_trusting",
        labelKey = "UI_PC_Trait_Trusting",
        label = "Trusting",
        descriptionKey = "UI_PC_Trait_Trusting_Description",
        description = "Gives newcomers the benefit of the doubt and warms up quickly.",
        source = "social",
        aliases = { "trusting" },
        excludes = { "core_suspicious" },
        generation = { group = "trade_temperament", weight = 20 },
        effects = {
            commerce = { haggleBonus = 0.12, trustGainMult = 1.25 },
            personality = { sociability = 0.10, forgiveness = 0.06 },
        },
    },
    {
        id = "core_chatty",
        labelKey = "UI_PC_Trait_Chatty",
        label = "Chatty",
        descriptionKey = "UI_PC_Trait_Chatty_Description",
        description = "Loves sharing rumors, road warnings, and market gossip.",
        source = "social",
        aliases = { "chatty", "rumor_monger" },
        generation = { group = "trade_temperament", weight = 18 },
        effects = {
            commerce = { gossipShareMult = 1.40 },
            personality = { sociability = 0.12 },
        },
    },
    {
        id = "core_collector",
        labelKey = "UI_PC_Trait_Collector",
        label = "Collector",
        descriptionKey = "UI_PC_Trait_Collector_Description",
        description = "Pays extra for rare finds and unusual salvage.",
        source = "commerce",
        aliases = { "collector" },
        excludes = { "core_pragmatic" },
        generation = { group = "trade_focus", weight = 18 },
        effects = {
            commerce = { rareValueMult = 1.18, buyPriceMult = 1.04 },
        },
    },
    {
        id = "core_pragmatic",
        labelKey = "UI_PC_Trait_Pragmatic",
        label = "Pragmatic",
        descriptionKey = "UI_PC_Trait_Pragmatic_Description",
        description = "Values practical survival gear over trinkets or luxury goods.",
        source = "commerce",
        aliases = { "pragmatic" },
        excludes = { "core_collector" },
        generation = { group = "trade_focus", weight = 22 },
        effects = {
            commerce = { utilityValueMult = 1.12, rareValueMult = 0.92 },
        },
    },
}

for i = 1, #CORE_GROUPS do
    Traits.RegisterGenerationGroup(CORE_GROUPS[i])
end
for i = 1, #CORE_TRADE_TRAITS do
    Traits.Register(CORE_TRADE_TRAITS[i])
end

return Traits
