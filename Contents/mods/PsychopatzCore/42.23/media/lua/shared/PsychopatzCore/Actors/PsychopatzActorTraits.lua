-- Unified, self-registering actor trait registry & deterministic generator.
-- Supports BOTH NPCs and Players (via PsychopatzCore.Traits.RegisterCatalog),
-- mod-activation gating (`requiresMod`), conflict exclusions, and expandable
-- modifier channels (`commerce`, `personality`, `speechStyle`, `disclosure`, `behavior`).
-- Auto-normalizes fractional `effects.personality` deltas (|d| <= 1.0 -> x100),
-- aliases `greed -> materialism` and `caution -> -bravery`, hoists top-level
-- `def.speechStyle` into `def.effects.speechStyle`, and caches `AggregateModifiers`
-- via bounded LRU (`MAX = 128`). Kahlua2-safe Lua 5.1, zero bare table.sort.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local function compareByPriorityThenId(a, b)
    local pa = tonumber(a.priority) or 100
    local pb = tonumber(b.priority) or 100
    if pa ~= pb then return pa < pb end
    return tostring(a.id) < tostring(b.id)
end

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ActorTraits = PsychopatzCore.ActorTraits or {}

local Traits = PsychopatzCore.ActorTraits
local Internal = Traits.Internal or {}
Traits.Internal = Internal

Traits.VERSION = 2
Traits.MAX_AGG_CACHE = 128
Traits.Definitions = Traits.Definitions or {}
Traits.Ordered = Traits.Ordered or {}
Traits.Aliases = Traits.Aliases or {}
Traits.GenerationGroups = Traits.GenerationGroups or {}
Traits.GenerationGroupOrder = Traits.GenerationGroupOrder or {}
Traits.Revision = tonumber(Traits.Revision) or 0
Traits._aggCache = Traits._aggCache or {}
Traits._aggOrder = Traits._aggOrder or {}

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
Internal.Copy = copy

local function normalizeID(value)
    if type(value) ~= "string" then return nil end
    value = string.lower(value)
    if value == "" or string.find(value, "%s") then return nil end
    return value
end
Internal.NormalizeID = normalizeID

local function invalidateAggCache()
    Traits._aggCache = {}
    Traits._aggOrder = {}
end

local function scalePersonalityDelta(num)
    if math.abs(num) > 0 and math.abs(num) <= 1.0 then
        local scaled = num * 100
        return (scaled >= 0) and math.floor(scaled + 0.5) or math.ceil(scaled - 0.5)
    end
    return num
end

local function normalizePersonalityEffects(raw)
    if type(raw) ~= "table" then return nil end
    local out = {}
    for k, v in pairs(raw) do
        local num = tonumber(v)
        if num ~= nil and type(k) == "string" then
            local key = string.lower(k)
            local delta = scalePersonalityDelta(num)
            if key == "greed" then
                out.materialism = (out.materialism or 0) + delta
            elseif key == "caution" then
                out.bravery = (out.bravery or 0) - delta
            else
                out[key] = (out[key] or 0) + delta
            end
        end
    end
    return out
end

local function collectNormalizedIDs(traitIDs)
    local ids = {}
    local seen = {}
    if type(traitIDs) ~= "table" then return ids end
    local n = #traitIDs
    if n > 0 then
        for i = 1, n do
            local raw = traitIDs[i]
            local id = Traits.NormalizeID(type(raw) == "table" and raw.id or raw)
                or normalizeID(type(raw) == "table" and raw.id or raw)
            if id and not seen[id] then
                seen[id] = true
                ids[#ids + 1] = id
            end
        end
    else
        for k, v in pairs(traitIDs) do
            local raw = nil
            if type(k) == "number" then
                raw = type(v) == "table" and v.id or v
            elseif v == true and type(k) == "string" then
                raw = k
            elseif type(v) == "table" and type(v.id) == "string" then
                raw = v.id
            end
            local id = Traits.NormalizeID(raw) or normalizeID(raw)
            if id and not seen[id] then
                seen[id] = true
                ids[#ids + 1] = id
            end
        end
    end
    if #ids > 1 then PC_Util.sort(ids, PC_Util.compareAsc) end
    return ids
end

function Traits.IsModActive(modID)
    if modID == nil or modID == "" then return true end
    local target = tostring(modID)
    if type(_G[target]) == "table" then return true end
    if type(getActivatedMods) == "function" then
        local ok, mods = pcall(getActivatedMods)
        if ok and mods and type(mods.contains) == "function" then
            if mods:contains(target) or mods:contains("\\" .. target) then return true end
            return false
        end
    end
    return true
end

local function appliesToTarget(def, target)
    if not target then return true end
    local list = def and def.appliesTo or nil
    if type(list) ~= "table" or #list == 0 then return true end
    local targetLow = string.lower(target)
    for i = 1, #list do
        if string.lower(tostring(list[i])) == targetLow then return true end
    end
    return false
end

function Traits.IsEnabled(def, target)
    if type(def) ~= "table" then return false end
    if not Traits.IsModActive(def.requiresMod) then return false end
    if not appliesToTarget(def, target) then return false end
    return true
end

function Traits.RegisterGenerationGroup(definition, options)
    options = type(options) == "table" and options or {}
    if type(definition) ~= "table" then return false, "invalid_generation_group" end
    local id = normalizeID(definition.id)
    if not id then return false, "invalid_generation_group_id" end
    local existing = Traits.GenerationGroups[id]
    if existing and options.override ~= true then return true, id end
    local spec = copy(definition)
    spec.id = id
    spec.noneWeight = math.max(0, tonumber(definition.noneWeight) or 0)
    spec.priority = tonumber(definition.priority) or 100
    if not existing then
        Traits.GenerationGroupOrder[#Traits.GenerationGroupOrder + 1] = id
    end
    Traits.GenerationGroups[id] = spec
    Traits.Revision = Traits.Revision + 1
    invalidateAggCache()
    return true, id
end

function Traits.GetGenerationGroups()
    local out = {}
    for i = 1, #Traits.GenerationGroupOrder do
        local spec = Traits.GenerationGroups[Traits.GenerationGroupOrder[i]]
        if spec then out[#out + 1] = copy(spec) end
    end
    PC_Util.sort(out, compareByPriorityThenId)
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
    spec.label = tostring(spec.label or (Internal.Humanize and Internal.Humanize(id)) or id)
    spec.description = tostring(spec.description or spec.label)
    spec.iconPath = type(spec.iconPath) == "string" and spec.iconPath ~= ""
        and spec.iconPath or ("media/ui/Traits/trait_" .. id .. ".png")
    spec.priority = tonumber(spec.priority) or 100
    spec.source = tostring(spec.source or "core")
    spec.namespace = tostring(spec.namespace or spec.source)
    spec.appliesTo = type(spec.appliesTo) == "table" and spec.appliesTo or { "npc", "player" }
    spec.cost = tonumber(spec.cost) or 0
    spec.excludes = type(spec.excludes) == "table" and spec.excludes or {}
    spec.effects = type(spec.effects) == "table" and spec.effects or {}
    if type(spec.speechStyle) == "table" then
        local ss = type(spec.effects.speechStyle) == "table" and spec.effects.speechStyle or {}
        for sk, sv in pairs(spec.speechStyle) do
            if ss[sk] == nil then ss[sk] = sv end
        end
        spec.effects.speechStyle = ss
    end
    if type(spec.effects.personality) == "table" then
        spec.effects.personality = normalizePersonalityEffects(spec.effects.personality)
    end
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
    if isNew then Traits.Ordered[#Traits.Ordered + 1] = id end
    Traits.Revision = Traits.Revision + 1
    invalidateAggCache()
    return true, id
end

function Traits.NormalizeID(value)
    local id = normalizeID(value)
    return id and (Traits.Aliases[id] or (Traits.Definitions[id] and id)) or nil
end

-- Zero-allocation read-only definition lookup for hot internal paths.
function Traits.PeekDefinition(value)
    local id = Traits.NormalizeID(value)
    return id and Traits.Definitions[id] or nil
end

function Traits.GetDefinition(value)
    local def = Traits.PeekDefinition(value)
    return def and copy(def) or nil
end

function Traits.Fingerprint(traitIDs)
    local ids = collectNormalizedIDs(traitIDs)
    return (#ids > 0) and table.concat(ids, "|") or ""
end

function Traits.AggregateModifiers(traitIDs, channel)
    if type(traitIDs) ~= "table" or type(channel) ~= "string" or channel == "" then return {} end
    local ids = collectNormalizedIDs(traitIDs)
    if #ids == 0 then return {} end
    local fp = table.concat(ids, "|")
    local cacheKey = tostring(Traits.Revision) .. ":" .. channel .. ":" .. fp
    local hit = Traits._aggCache[cacheKey]
    if hit then return hit end

    local out = {}
    for i = 1, #ids do
        local def = Traits.PeekDefinition(ids[i])
        local bucket = def and Traits.IsEnabled(def, nil) and def.effects and def.effects[channel] or nil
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

    if Traits._aggCache[cacheKey] == nil then
        if #Traits._aggOrder >= Traits.MAX_AGG_CACHE then
            local oldest = table.remove(Traits._aggOrder, 1)
            if oldest ~= nil then Traits._aggCache[oldest] = nil end
        end
        Traits._aggOrder[#Traits._aggOrder + 1] = cacheKey
    end
    Traits._aggCache[cacheKey] = out
    return out
end

local attachRuntime = require "PsychopatzCore/Actors/PsychopatzActorTraits_Runtime"
if type(attachRuntime) == "function" then attachRuntime(Traits, Internal) end

return Traits
