-- Unified, self-registering actor trait registry & deterministic generator.
-- Supports BOTH NPCs and Players (via PsychopatzCore.Traits.RegisterCatalog),
-- mod-activation gating (`requiresMod`), conflict exclusions, and expandable
-- modifier channels (`commerce`, `personality`, `speechStyle`, `behavior`).
-- Core itself stays domain-agnostic; mods register their own trait catalogs.
-- Kahlua2-safe Lua 5.1, zero bare table.sort.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local function compareByPriorityThenId(a, b)
    local pa = tonumber(a.priority) or 100
    local pb = tonumber(b.priority) or 100
    if pa ~= pb then return pa < pb end
    return tostring(a.id) < tostring(b.id)
end

local function compareByLabel(a, b)
    return tostring(a.label or "") < tostring(b.label or "")
end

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
    text = string.gsub(text, "^dt_", "")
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

function Traits.IsModActive(modID)
    if modID == nil or modID == "" then return true end
    local target = tostring(modID)
    -- Check loaded Lua globals first (fast & works in headless tests).
    if type(_G[target]) == "table" then return true end
    if type(getActivatedMods) == "function" then
        local ok, mods = pcall(getActivatedMods)
        if ok and mods and type(mods.contains) == "function" then
            if mods:contains(target) or mods:contains("\\" .. target) then
                return true
            end
            return false
        end
    end
    return true
end

local function appliesToTarget(def, target)
    if not target then return true end
    local list = def and def.appliesTo or nil
    if type(list) ~= "table" or #list == 0 then return true end
    for i = 1, #list do
        if string.lower(tostring(list[i])) == string.lower(target) then
            return true
        end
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
    spec.label = tostring(spec.label or humanize(id))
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

-- Single-call registration for future mods: registers into BOTH ActorTraits
-- (NPC rolling + CharacterWindow display + modifiers) and Core's Build 42
-- player trait registry (PsychopatzCore.Traits.RegisterCatalog).
function Traits.RegisterCatalog(owner, definitions, exclusions, options)
    options = type(options) == "table" and options or {}
    if type(owner) ~= "string" or owner == "" or type(definitions) ~= "table" then
        return false, "invalid_catalog"
    end
    local playerDefs = {}
    for i = 1, #definitions do
        local def = definitions[i]
        if type(def) == "table" then
            if def.requiresMod == nil and options.requiresMod then
                def.requiresMod = options.requiresMod
            end
            Traits.Register(def, { override = options.override == true })
            if Traits.IsEnabled(Traits.Definitions[normalizeID(def.id)], "player")
                and type(def.resource) == "string" and def.resource ~= ""
            then
                playerDefs[#playerDefs + 1] = {
                    id = normalizeID(def.id),
                    resource = def.resource,
                    uiName = tostring(def.uiName or def.labelKey or def.label or def.id),
                    uiDescription = tostring(def.uiDescription or def.descriptionKey or def.description or def.label or def.id),
                    labelKey = def.labelKey,
                    descriptionKey = def.descriptionKey,
                    cost = tonumber(def.cost) or 0,
                    profession = def.profession == true,
                    hidden = def.hidden == true,
                    appliesTo = copy(def.appliesTo),
                }
            end
        end
    end
    local playerTraits = PsychopatzCore and PsychopatzCore.Traits or nil
    if #playerDefs > 0 and playerTraits and type(playerTraits.RegisterCatalog) == "function" then
        pcall(playerTraits.RegisterCatalog, owner, playerDefs, exclusions or {})
    end
    return true, #definitions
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
        if def and Traits.IsEnabled(def, filter and filter.target or nil) then
            local ok = true
            if filter and filter.source and def.source ~= filter.source then ok = false end
            if filter and filter.group and (not def.generation or def.generation.group ~= filter.group) then ok = false end
            if ok then out[#out + 1] = copy(def) end
        end
    end
    return out
end

-- Read all registered traits active on a player object (IsoPlayer).
function Traits.GetPlayerTraits(player)
    local out = {}
    if not player then return out end
    local coreTraits = PsychopatzCore and PsychopatzCore.Traits or nil
    for i = 1, #Traits.Ordered do
        local def = Traits.Definitions[Traits.Ordered[i]]
        if def and Traits.IsEnabled(def, "player") then
            local has = false
            if coreTraits and type(coreTraits.Has) == "function" then
                local ok, result = pcall(coreTraits.Has, player, def.id)
                has = ok and result == true
            elseif type(player.HasTrait) == "function" then
                local ok, result = pcall(player.HasTrait, player, def.id)
                has = ok and result == true
            end
            if has then out[#out + 1] = def.id end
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
                if def and Traits.IsEnabled(def, "npc")
                    and def.generation and def.generation.group == group.id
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

function Traits.AggregateModifiers(traitIDs, channel)
    local out = {}
    if type(traitIDs) ~= "table" or type(channel) ~= "string" then return out end
    for i = 1, #traitIDs do
        local raw = traitIDs[i]
        local id = Traits.NormalizeID(type(raw) == "table" and raw.id or raw)
        local def = id and Traits.Definitions[id] or nil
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
    return out
end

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
    PC_Util.sort(out, compareByLabel)
    return out
end

return Traits
