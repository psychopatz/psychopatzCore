-- Self-registering World Event Archetype Registry (PsychopatzCore).
-- 1 file = 1 event definition with :Register() and :Extend() namespaces
-- (ph.director, dt.market, 3rd-party addons), O(1) trigger indices, schema
-- validation, and shared i18n/ASCII presentation interpolation.
-- 100% RAM-derived (0 bytes persisted), Kahlua2-safe Lua 5.1.

local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local ScopedWorldEvents = require "PsychopatzCore/WorldEvents/PsychopatzScopedWorldEvents"

PsychopatzCore = PsychopatzCore or {}
local Archetypes = rawget(PsychopatzCore, "EventArchetypes") or {}
PsychopatzCore.EventArchetypes = Archetypes

Archetypes.VERSION = 1
Archetypes.VALID_CATEGORIES = {
    resource = true, security = true, weather = true,
    economic = true, social = true, vanilla_shock = true,
}
Archetypes.VALID_TRIGGER_KINDS = {
    pressure = true, vanilla = true, outcome = true,
    market_stress = true, storyteller = true,
}

local REG = PC_Registry.GetOrCreate("PsychopatzCore.WorldEventArchetypes", {
    onDuplicate = "replace",
    orderBy = "id_asc",
})
Archetypes.Registry = REG

local _byTrigger = {}
local _byCategory = {}
local _byTag = {}
local _storyteller = {}
local _revision = 0

local function isTableEmpty(tbl)
    for _ in pairs(tbl) do return false end
    return true
end

local function safeID(v)
    if type(v) ~= "string" then return nil end
    if #v == 0 or #v > 96 or not string.match(v, "^[%w_%-%.:]+$") then return nil end
    return v
end

local function cloneStrings(list)
    local out = {}
    if type(list) ~= "table" then return out end
    for i = 1, #list do
        local s = tostring(list[i] or "")
        if s ~= "" then out[#out + 1] = s end
    end
    return out
end

local function rebuildIndices()
    _byTrigger, _byCategory, _byTag, _storyteller = {}, {}, {}, {}
    local all = REG:List()
    for i = 1, #all do
        local def = all[i]
        local id = def.id
        local cat = tostring(def.category or "resource")
        _byCategory[cat] = _byCategory[cat] or {}
        _byCategory[cat][#_byCategory[cat] + 1] = id

        for t = 1, #(def.semanticTags or {}) do
            local tag = def.semanticTags[t]
            _byTag[tag] = _byTag[tag] or {}
            _byTag[tag][#_byTag[tag] + 1] = id
        end

        local hasStorytellerTrigger = false
        for ti = 1, #(def.triggers or {}) do
            local trig = def.triggers[ti]
            if type(trig) == "table" and trig.kind then
                if trig.kind == "storyteller" then
                    hasStorytellerTrigger = true
                elseif trig.key then
                    local tKey = tostring(trig.kind) .. ":" .. tostring(trig.key)
                    _byTrigger[tKey] = _byTrigger[tKey] or {}
                    _byTrigger[tKey][#_byTrigger[tKey] + 1] = id
                end
            end
        end
        if hasStorytellerTrigger or ((tonumber(def.weight) or 0) > 0 and #(def.triggers or {}) == 0) then
            if (tonumber(def.weight) or 0) > 0 then
                _storyteller[#_storyteller + 1] = id
            end
        end
    end
    _revision = _revision + 1
end

local function validateEffectsMap(effects, errors, prefix)
    if effects == nil then return end
    if type(effects) ~= "table" then
        errors[#errors + 1] = prefix .. "_must_be_table"
        return
    end
    for k, v in pairs(effects) do
        if type(k) ~= "string" or not ScopedWorldEvents.EFFECT_SPECS[k] then
            errors[#errors + 1] = prefix .. "_unknown_effect:" .. tostring(k)
        elseif type(v) ~= "number" or v ~= v then
            errors[#errors + 1] = prefix .. "_non_numeric:" .. tostring(k)
        end
    end
end

function Archetypes.Validate(def)
    local errors = {}
    if type(def) ~= "table" then return false, { "definition_required" } end
    if not safeID(def.id) then errors[#errors + 1] = "invalid_id" end
    if not Archetypes.VALID_CATEGORIES[tostring(def.category or "resource")] then
        errors[#errors + 1] = "invalid_category:" .. tostring(def.category)
    end
    if type(def.allowedScopes) ~= "table" or #def.allowedScopes == 0 then
        errors[#errors + 1] = "allowed_scopes_required"
    else
        for i = 1, #def.allowedScopes do
            if not ScopedWorldEvents.SCOPES[def.allowedScopes[i]] then
                errors[#errors + 1] = "invalid_scope:" .. tostring(def.allowedScopes[i])
            end
        end
    end
    validateEffectsMap(def.effects, errors, "effects")
    if type(def.stages) == "table" then
        for s = 1, #def.stages do
            local st = def.stages[s]
            if type(st) ~= "table" then
                errors[#errors + 1] = "invalid_stage_" .. tostring(s)
            else
                validateEffectsMap(st.effects, errors, "stage_" .. tostring(s) .. "_effects")
            end
        end
    end
    if type(def.triggers) == "table" then
        for ti = 1, #def.triggers do
            local trig = def.triggers[ti]
            if type(trig) ~= "table" or not Archetypes.VALID_TRIGGER_KINDS[tostring(trig.kind or "")] then
                errors[#errors + 1] = "invalid_trigger_" .. tostring(ti)
            end
        end
    end
    if def.extensions ~= nil and not Util.isSerializable(def.extensions) then
        errors[#errors + 1] = "extensions_not_serializable"
    end
    return #errors == 0, errors
end

function Archetypes.Register(id, raw)
    local key = safeID(id or (type(raw) == "table" and raw.id or nil))
    if not key or type(raw) ~= "table" then return false, "event_archetype_invalid" end
    local def = Util.clone(raw)
    def.id = key
    def.schemaVersion = math.max(1, math.floor(tonumber(def.schemaVersion) or 1))
    def.sourceMod = tostring(def.sourceMod or "PsychopatzCore")
    def.label = tostring(def.label or key)
    def.category = tostring(def.category or "resource")
    def.allowedScopes = type(def.allowedScopes) == "table" and cloneStrings(def.allowedScopes) or { "settlement" }
    def.allowGlobal = def.allowGlobal == true
    def.allowPlayerBase = def.allowPlayerBase == true
    def.weight = math.max(0, math.floor(tonumber(def.weight) or 0))
    def.durationHours = math.max(1, tonumber(def.durationHours) or 48)
    def.cooldownHours = math.max(0, tonumber(def.cooldownHours) or 72)
    def.severity = math.max(0, math.min(1, tonumber(def.severity) or 0.5))
    def.bypassQuiet = def.bypassQuiet == true
    def.mutuallyExclusiveWith = cloneStrings(def.mutuallyExclusiveWith)
    def.semanticTags = cloneStrings(def.semanticTags)
    def.triggers = type(def.triggers) == "table" and def.triggers or {}
    def.effects = type(def.effects) == "table" and def.effects or {}
    if isTableEmpty(def.effects) and type(def.stages) == "table"
        and type(def.stages[1]) == "table" and type(def.stages[1].effects) == "table"
    then
        def.effects = Util.clone(def.stages[1].effects)
    end
    def.resolution = type(def.resolution) == "table" and def.resolution or {}
    def.presentation = type(def.presentation) == "table" and def.presentation or {}
    def.extensions = type(def.extensions) == "table" and def.extensions or {}

    local ok, errs = Archetypes.Validate(def)
    if not ok then return false, table.concat(errs, ",") end
    local regOk, regErr = REG:Register(key, def)
    if not regOk then return false, regErr end
    rebuildIndices()
    return true, key
end

function Archetypes.Extend(id, patch)
    local key = safeID(id)
    if not key or type(patch) ~= "table" then return false, "event_archetype_patch_invalid" end
    local existing = REG:Get(key)
    if not existing then return false, "event_archetype_not_found" end
    if patch.extensions ~= nil and not Util.isSerializable(patch.extensions) then
        return false, "extensions_not_serializable"
    end
    local merged = Util.clone(existing)
    if type(patch.extensions) == "table" then
        merged.extensions = merged.extensions or {}
        for ns, val in pairs(patch.extensions) do
            merged.extensions[ns] = Util.clone(val)
        end
    end
    if type(patch.triggers) == "table" then
        for i = 1, #patch.triggers do
            merged.triggers[#merged.triggers + 1] = Util.clone(patch.triggers[i])
        end
    end
    if type(patch.presentation) == "table" then
        for k, v in pairs(patch.presentation) do merged.presentation[k] = v end
    end
    if type(patch.resolution) == "table" then
        for k, v in pairs(patch.resolution) do merged.resolution[k] = Util.clone(v) end
    end
    if type(patch.spatial) == "table" then
        merged.spatial = Util.clone(patch.spatial)
    end
    local ok, errs = Archetypes.Validate(merged)
    if not ok then return false, table.concat(errs, ",") end
    REG:Register(key, merged)
    rebuildIndices()
    return true, key
end

function Archetypes.Get(id) return safeID(id) and REG:Get(id) or nil end
function Archetypes.Has(id) return Archetypes.Get(id) ~= nil end
function Archetypes.List() return REG:List() end
function Archetypes.ListIDs() return REG:Ids() end
function Archetypes.ListByCategory(cat) return _byCategory[tostring(cat or "")] or {} end
function Archetypes.ListByTag(tag) return _byTag[tostring(tag or "")] or {} end
function Archetypes.ListStorytellerCandidates() return _storyteller end
function Archetypes.GetTriggerSubscribers(kind, key)
    return _byTrigger[tostring(kind or "") .. ":" .. tostring(key or "")] or {}
end
function Archetypes.GetRevision() return _revision end

function Archetypes.ValidateAll()
    local all = REG:List()
    local issues = {}
    for i = 1, #all do
        local ok, errs = Archetypes.Validate(all[i])
        if not ok then issues[all[i].id] = errs end
    end
    return isTableEmpty(issues), issues
end

local function interpolate(template, tokens)
    local text = tostring(template or "")
    if type(tokens) ~= "table" or text == "" then return text end
    return (string.gsub(text, "{([%w_]+)}", function(tok)
        local repl = tokens[tok]
        return repl ~= nil and tostring(repl) or ("{" .. tok .. "}")
    end))
end

local function resolveText(key, fallback, tokens)
    local base = tostring(fallback or key or "")
    if key and type(getTextOrNull) == "function" then
        local ok, loc = pcall(getTextOrNull, tostring(key))
        if ok and type(loc) == "string" and loc ~= "" then base = loc end
    end
    return interpolate(base, tokens)
end

function Archetypes.ResolvePresentation(archetypeOrID, tokens)
    local def = type(archetypeOrID) == "table" and archetypeOrID or Archetypes.Get(archetypeOrID)
    local pres = type(def) == "table" and type(def.presentation) == "table" and def.presentation or {}
    local label = def and def.label or tostring(archetypeOrID or "World Event")
    return {
        headline = resolveText(pres.headlineKey, pres.headlineFallback or label, tokens),
        summary = resolveText(pres.descriptionKey, pres.factSummary or pres.headlineFallback or label, tokens),
        radioChannel = tostring(pres.radioChannel or "general"),
        gossipTopic = tostring(pres.gossipTopic or ("event." .. tostring(def and def.id or "generic"))),
        importance = math.max(1, math.min(5, math.floor(tonumber(pres.importance) or 2))),
    }
end

Archetypes.BUILTIN_MODULES = {
    "PsychopatzCore/Definitions/WorldEvents/FoodCrisis",
    "PsychopatzCore/Definitions/WorldEvents/AgriculturalSurplus",
    "PsychopatzCore/Definitions/WorldEvents/WaterCrisis",
    "PsychopatzCore/Definitions/WorldEvents/MedicalOutbreak",
    "PsychopatzCore/Definitions/WorldEvents/PostRaidStrain",
    "PsychopatzCore/Definitions/WorldEvents/BanditTargeting",
    "PsychopatzCore/Definitions/WorldEvents/TradeDisruption",
    "PsychopatzCore/Definitions/WorldEvents/WinterFreeze",
    "PsychopatzCore/Definitions/WorldEvents/TradeBoom",
    "PsychopatzCore/Definitions/WorldEvents/ReliefRecovery",
    "PsychopatzCore/Definitions/WorldEvents/AmmoCrisis",
    "PsychopatzCore/Definitions/WorldEvents/RefugeeInflux",
}

function Archetypes.EnsureBuiltins()
    pcall(require, "PsychopatzCore/WorldEvents/PsychopatzEventTemplates")
    local loaded = 0
    for i = 1, #Archetypes.BUILTIN_MODULES do
        local modPath = Archetypes.BUILTIN_MODULES[i]
        local ok = pcall(require, modPath)
        if ok then loaded = loaded + 1 end
    end
    return loaded
end

function Archetypes.Clear()
    REG:Clear()
    rebuildIndices()
end

return Archetypes
