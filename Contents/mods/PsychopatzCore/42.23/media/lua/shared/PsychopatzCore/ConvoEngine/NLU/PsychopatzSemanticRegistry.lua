local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local function _sortAsc(a, b) return a < b end
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
local Normalizer = Semantics.Normalizer
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticNormalizer"
local Registry = Semantics.Registry or {}
Semantics.Registry = Registry
local Internal = Registry.Internal or {}
Registry.Internal = Internal

Registry.VERSION = 1
Registry.Concepts = Registry.Concepts or {}
Registry.Aliases = Registry.Aliases or {}
Registry.VerbForms = Registry.VerbForms or {}
Registry.SpeechActs = Registry.SpeechActs or {}
Registry.Patterns = Registry.Patterns or {}
Registry.PatternOrder = Registry.PatternOrder or {}
Registry.OrderedPatterns = Registry.OrderedPatterns or {}
Registry._patternsDirty = Registry._patternsDirty == true
Registry._patternIndex = nil
Registry._patternIndexRev = -1
Registry.Revision = tonumber(Registry.Revision) or 0
Registry.MaxPhraseTokens = tonumber(Registry.MaxPhraseTokens) or 1
Registry.Conflicts = Registry.Conflicts or {}

local function normalizeAlias(raw)
    if type(raw) ~= "string" then return "" end
    if type(Normalizer.Normalize) == "function" then
        local ok, norm = pcall(Normalizer.Normalize, raw)
        if ok and type(norm) == "table" and type(norm.normalizedText) == "string" and norm.normalizedText ~= "" then
            return norm.normalizedText
        end
    end
    return Normalizer.NormalizePhrase(raw)
end

Registry.NormalizeAlias = normalizeAlias

local function recordConflict(kind, id, existingOwner, newOwner)
    local entry = {
        kind = tostring(kind or "concept"),
        id = tostring(id or ""),
        existingOwner = tostring(existingOwner or "unknown"),
        newOwner = tostring(newOwner or "unknown"),
    }
    if #Registry.Conflicts < 128 then
        Registry.Conflicts[#Registry.Conflicts + 1] = entry
    end
    if print then
        print("[PsychopatzCore][SemanticRegistry][WARN] owner_conflict kind="
            .. entry.kind .. " id=" .. entry.id
            .. " existing=" .. entry.existingOwner .. " new=" .. entry.newOwner)
    end
end

function Internal.CopyValue(value, depth)
    if type(value) ~= "table" then return value end
    depth = tonumber(depth) or 0
    if depth >= 12 then return nil end
    local output = {}
    local key
    local item
    for key, item in pairs(value) do
        output[key] = Internal.CopyValue(item, depth + 1)
    end
    return output
end

local copyValue = Internal.CopyValue

function Internal.BumpRevision()
    Registry.Revision = Registry.Revision + 1
end

local bumpRevision = Internal.BumpRevision

local function removeAliasKey(key, conceptID)
    local entries = Registry.Aliases[key]
    if type(entries) ~= "table" then return end

    local retained = {}
    for index = 1, #entries do
        local entry = entries[index]
        if entry.id ~= conceptID then retained[#retained + 1] = entry end
    end

    if #retained == 0 then
        Registry.Aliases[key] = nil
    else
        Registry.Aliases[key] = retained
    end
end

function Internal.RemoveAlias(alias, conceptID)
    removeAliasKey(alias, conceptID)
    local expanded = normalizeAlias(alias)
    if expanded ~= "" and expanded ~= alias then
        removeAliasKey(expanded, conceptID)
    end
end

local removeAlias = Internal.RemoveAlias

local function aliasesFrom(definition)
    local source = definition.aliases or definition.phrases
    if type(source) == "string" then
        local raw = Normalizer.NormalizePhrase(source)
        return raw ~= "" and { raw } or {}
    end
    if type(source) ~= "table" then return {} end

    local output = {}
    local seen = {}
    local index
    local phrase
    local canon
    for index = 1, #source do
        phrase = Normalizer.NormalizePhrase(source[index])
        canon = normalizeAlias(phrase)
        if phrase ~= "" and not seen[canon] then
            seen[canon] = true
            output[#output + 1] = phrase
        end
    end
    if #output > 0 then return output end

    for _, phraseValue in pairs(source) do
        phrase = Normalizer.NormalizePhrase(phraseValue)
        canon = normalizeAlias(phrase)
        if phrase ~= "" and not seen[canon] then
            seen[canon] = true
            output[#output + 1] = phrase
        end
    end
    PC_Util.sort(output, _sortAsc)
    return output
end

local function insertAliasKey(key, definition)
    local entries = Registry.Aliases[key] or {}
    entries[#entries + 1] = {
        id = definition.id,
        priority = definition.priority,
        owner = definition.owner,
    }
    Registry.Aliases[key] = entries
    local tokenCount = 0
    for _ in string.gmatch(key, "%S+") do tokenCount = tokenCount + 1 end
    if tokenCount > Registry.MaxPhraseTokens then
        Registry.MaxPhraseTokens = tokenCount
    end
end

local function addAlias(alias, definition)
    insertAliasKey(alias, definition)
    local expanded = normalizeAlias(alias)
    if expanded ~= "" and expanded ~= alias then
        insertAliasKey(expanded, definition)
    end
end

function Registry.RegisterConcept(definition)
    if type(definition) ~= "table"
        or type(definition.id) ~= "string"
        or definition.id == ""
    then
        return false, "invalid_concept"
    end

    local aliases = aliasesFrom(definition)
    if #aliases == 0 then return false, "concept_requires_aliases" end

    local existing = Registry.Concepts[definition.id]
    if existing then
        if definition.extend == true then
            return Registry.ExtendConcept(definition.id, aliases, definition.owner, {
                priority = definition.priority,
                kind = definition.kind,
                metadata = definition.metadata,
            })
        end
        local exOwner = existing.owner
        local newOwner = definition.owner
        if exOwner and newOwner and tostring(exOwner) ~= tostring(newOwner) then
            recordConflict("concept", definition.id, exOwner, newOwner)
        end
        for _, oldAlias in ipairs(existing.aliases) do
            removeAlias(oldAlias, definition.id)
        end
    end

    local aliasOwners = {}
    for _, alias in ipairs(aliases) do
        aliasOwners[alias] = definition.owner
    end

    local normalized = {
        id = definition.id,
        aliases = aliases,
        aliasOwners = aliasOwners,
        priority = tonumber(definition.priority) or 0,
        kind = definition.kind or "concept",
        owner = definition.owner,
        metadata = copyValue(definition.metadata) or {},
    }
    Registry.Concepts[normalized.id] = normalized
    for _, alias in ipairs(aliases) do addAlias(alias, normalized) end
    bumpRevision()
    return true, normalized
end

function Registry.ExtendConcept(id, rawAliases, owner, options)
    if type(id) ~= "string" or id == "" then return false, "invalid_concept" end
    options = type(options) == "table" and options or {}
    local incoming = aliasesFrom({ aliases = rawAliases })
    if #incoming == 0 then return false, "concept_requires_aliases" end

    local existing = Registry.Concepts[id]
    if not existing then
        if options.createIfMissing == false then return false, "concept_not_found" end
        return Registry.RegisterConcept({
            id = id,
            aliases = incoming,
            priority = options.priority or 0,
            kind = options.kind or "concept",
            owner = owner,
            metadata = options.metadata,
        })
    end

    existing.aliasOwners = existing.aliasOwners or {}
    local seen = {}
    for _, a in ipairs(existing.aliases or {}) do
        seen[normalizeAlias(a)] = true
    end
    local added = 0
    for _, phrase in ipairs(incoming) do
        local canon = normalizeAlias(phrase)
        if not seen[canon] then
            seen[canon] = true
            existing.aliases[#existing.aliases + 1] = phrase
            existing.aliasOwners[phrase] = owner or existing.owner
            addAlias(phrase, {
                id = id,
                priority = existing.priority,
                owner = owner or existing.owner,
            })
            added = added + 1
        end
    end
    if added > 0 then bumpRevision() end
    return true, existing, added
end

function Registry.GetConcept(id)
    return Registry.Concepts[id]
end

function Registry.RegisterVerbForm(definition)
    if type(definition) ~= "table"
        or type(definition.surface) ~= "string"
        or type(definition.concept) ~= "string"
        or type(definition.lemma) ~= "string"
        or type(definition.form) ~= "string"
    then
        return false, "invalid_verb_form"
    end

    local surface = Normalizer.NormalizePhrase(definition.surface)
    local lemma = Normalizer.NormalizePhrase(definition.lemma)
    local concept = definition.concept
    local form = string.upper(definition.form)
    if surface == "" or lemma == "" or form == "" then
        return false, "invalid_verb_form"
    end
    if not Registry.Concepts[concept] then
        return false, "unknown_verb_form_concept"
    end

    local existing = Registry.VerbForms[surface]
    if type(existing) == "table" then
        if existing.concept ~= concept
            or existing.lemma ~= lemma
            or existing.form ~= form
        then
            return false, "verb_form_conflict"
        end
        return true, existing
    end

    local normalized = {
        surface = surface,
        concept = concept,
        lemma = lemma,
        form = form,
        owner = definition.owner,
    }
    Registry.VerbForms[surface] = normalized

    local tokenCount = 0
    for _ in string.gmatch(surface, "%S+") do tokenCount = tokenCount + 1 end
    if tokenCount > Registry.MaxPhraseTokens then
        Registry.MaxPhraseTokens = tokenCount
    end
    bumpRevision()
    return true, normalized
end

function Registry.LookupVerbForm(surface)
    return Registry.VerbForms[surface]
end

function Registry.GetAliasMatches(phrase)
    phrase = Normalizer.NormalizePhrase(phrase)
    local entries = Registry.Aliases[phrase] or {}
    local output = {}
    for index = 1, #entries do
        local entry = entries[index]
        output[index] = {
            id = entry.id,
            priority = entry.priority,
        }
    end
    return output
end

function Registry.LookupAlias(phrase)
    return Registry.Aliases[phrase] or {}
end

function Registry.GetMaxPhraseTokens()
    return Registry.MaxPhraseTokens
end

function Registry.RegisterSpeechAct(definition, metadata)
    if type(definition) == "string" then
        definition = { id = definition, metadata = metadata }
    end
    if type(definition) ~= "table"
        or type(definition.id) ~= "string"
        or definition.id == ""
    then
        return false, "invalid_speech_act"
    end

    local normalized = {
        id = definition.id,
        owner = definition.owner,
        metadata = copyValue(definition.metadata) or {},
    }
    Registry.SpeechActs[normalized.id] = normalized
    bumpRevision()
    return true, normalized
end

function Registry.GetSpeechAct(id)
    return Registry.SpeechActs[id]
end

function Registry.ListSpeechActs()
    local output = {}
    for id in pairs(Registry.SpeechActs) do output[#output + 1] = id end
    PC_Util.sort(output, _sortAsc)
    return output
end

function Registry.ListConcepts()
    local output = {}
    for id in pairs(Registry.Concepts) do output[#output + 1] = id end
    PC_Util.sort(output, _sortAsc)
    return output
end

function Registry.GetRevision()
    return Registry.Revision
end

function Registry.Reset()
    Registry.Concepts = {}
    Registry.Aliases = {}
    Registry.VerbForms = {}
    Registry.SpeechActs = {}
    Registry.Patterns = {}
    Registry.PatternOrder = {}
    Registry.OrderedPatterns = {}
    Registry._patternsDirty = false
    Registry._patternIndex = nil
    Registry._patternIndexRev = -1
    Registry.MaxPhraseTokens = 1
    bumpRevision()
end

require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticRegistry_Lifecycle"
require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticRegistry_Index"

return Registry
