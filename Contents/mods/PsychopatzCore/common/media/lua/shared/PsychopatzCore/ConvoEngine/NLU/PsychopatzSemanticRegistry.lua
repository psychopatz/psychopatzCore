local function _sortAsc(a, b) return a < b end
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
local Normalizer = Semantics.Normalizer
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticNormalizer"
local Registry = Semantics.Registry or {}
Semantics.Registry = Registry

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

local function copyValue(value, depth)
    if type(value) ~= "table" then return value end
    depth = tonumber(depth) or 0
    if depth >= 12 then return nil end
    local output = {}
    local key
    local item
    for key, item in pairs(value) do
        output[key] = copyValue(item, depth + 1)
    end
    return output
end

local function bumpRevision()
    Registry.Revision = Registry.Revision + 1
end

local function removeAlias(alias, conceptID)
    local entries = Registry.Aliases[alias]
    if type(entries) ~= "table" then return end

    local retained = {}
    local index
    local entry
    for index = 1, #entries do
        entry = entries[index]
        if entry.id ~= conceptID then retained[#retained + 1] = entry end
    end

    if #retained == 0 then
        Registry.Aliases[alias] = nil
    else
        Registry.Aliases[alias] = retained
    end
end

local function aliasesFrom(definition)
    local source = definition.aliases or definition.phrases
    if type(source) == "string" then return { source } end
    if type(source) ~= "table" then return {} end

    local output = {}
    local seen = {}
    local index
    local phrase
    for index = 1, #source do
        phrase = Normalizer.NormalizePhrase(source[index])
        if phrase ~= "" and not seen[phrase] then
            seen[phrase] = true
            output[#output + 1] = phrase
        end
    end
    if #output > 0 then return output end

    -- Also accept a keyed vocabulary table for callers that organize aliases
    -- by a human-readable label instead of an array.
    for _, phraseValue in pairs(source) do
        phrase = Normalizer.NormalizePhrase(phraseValue)
        if phrase ~= "" and not seen[phrase] then
            seen[phrase] = true
            output[#output + 1] = phrase
        end
    end
    table.sort(output, _sortAsc)
    return output
end

local function addAlias(alias, definition)
    local entries = Registry.Aliases[alias] or {}
    entries[#entries + 1] = {
        id = definition.id,
        priority = definition.priority,
        owner = definition.owner,
    }
    Registry.Aliases[alias] = entries
    local tokenCount = 0
    for _ in string.gmatch(alias, "%S+") do tokenCount = tokenCount + 1 end
    if tokenCount > Registry.MaxPhraseTokens then
        Registry.MaxPhraseTokens = tokenCount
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
    local oldAlias
    if existing then
        for _, oldAlias in ipairs(existing.aliases) do
            removeAlias(oldAlias, definition.id)
        end
    end

    local normalized = {
        id = definition.id,
        aliases = aliases,
        priority = tonumber(definition.priority) or 0,
        kind = definition.kind or "concept",
        owner = definition.owner,
        metadata = copyValue(definition.metadata) or {},
    }
    Registry.Concepts[normalized.id] = normalized
    local alias
    for _, alias in ipairs(aliases) do addAlias(alias, normalized) end
    bumpRevision()
    return true, normalized
end

function Registry.GetConcept(id)
    return Registry.Concepts[id]
end

-- Inflected verbs live in a separate exact index. Grammar patterns must opt
-- into specific forms before they can satisfy a concept rule.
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

-- Internal hot-path lookup for an already-normalized surface form.
function Registry.LookupVerbForm(surface)
    return Registry.VerbForms[surface]
end

function Registry.GetAliasMatches(phrase)
    phrase = Normalizer.NormalizePhrase(phrase)
    local entries = Registry.Aliases[phrase] or {}
    local output = {}
    local index
    local entry
    for index = 1, #entries do
        entry = entries[index]
        output[index] = {
            id = entry.id,
            priority = entry.priority,
        }
    end
    return output
end

-- Internal hot-path lookup for already-normalized phrases. Callers should not
-- mutate the returned entries.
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
    local id
    for id in pairs(Registry.SpeechActs) do output[#output + 1] = id end
    table.sort(output, _sortAsc)
    return output
end

local function refreshOrderedPatterns()
    Registry.OrderedPatterns = {}
    local index
    local id
    for index = 1, #Registry.PatternOrder do
        id = Registry.PatternOrder[index]
        if Registry.Patterns[id] then
            Registry.OrderedPatterns[#Registry.OrderedPatterns + 1] =
                Registry.Patterns[id]
        end
    end
end

local function sortPatterns()
    table.sort(Registry.PatternOrder, function(left, right)
        local leftPattern = Registry.Patterns[left]
        local rightPattern = Registry.Patterns[right]
        local leftPriority = leftPattern and leftPattern.priority or 0
        local rightPriority = rightPattern and rightPattern.priority or 0
        if leftPriority ~= rightPriority then return leftPriority > rightPriority end
        return tostring(left) < tostring(right)
    end)
    refreshOrderedPatterns()
    Registry._patternsDirty = false
end

function Registry.RegisterPattern(definition)
    if type(definition) ~= "table"
        or type(definition.id) ~= "string"
        or definition.id == ""
        or type(definition.match) ~= "table"
    then
        return false, "invalid_pattern"
    end

    local pattern = copyValue(definition)
    pattern.priority = tonumber(pattern.priority) or 0
    pattern.confidence = tonumber(pattern.confidence) or 0.70
    local isNew = Registry.Patterns[pattern.id] == nil
    Registry.Patterns[pattern.id] = pattern
    if isNew then
        Registry.PatternOrder[#Registry.PatternOrder + 1] = pattern.id
    end
    Registry._patternsDirty = true
    bumpRevision()
    return true, pattern
end

function Registry.UnregisterConcept(id)
    local existing = Registry.Concepts[id]
    if not existing then return false, "concept_not_found" end

    for _, oldAlias in ipairs(existing.aliases or {}) do
        removeAlias(oldAlias, id)
    end
    Registry.Concepts[id] = nil

    for surface, vf in pairs(Registry.VerbForms) do
        if vf.concept == id then
            Registry.VerbForms[surface] = nil
        end
    end

    bumpRevision()
    return true
end

function Registry.UnregisterSpeechAct(id)
    if not Registry.SpeechActs[id] then return false, "speech_act_not_found" end
    Registry.SpeechActs[id] = nil
    bumpRevision()
    return true
end

function Registry.UnregisterPattern(id)
    if not Registry.Patterns[id] then return false, "pattern_not_found" end
    Registry.Patterns[id] = nil

    local newOrder = {}
    for index = 1, #Registry.PatternOrder do
        local pid = Registry.PatternOrder[index]
        if pid ~= id then
            newOrder[#newOrder + 1] = pid
        end
    end
    Registry.PatternOrder = newOrder
    Registry._patternsDirty = true
    bumpRevision()
    return true
end

function Registry.UnregisterVerbForm(surface)
    surface = Normalizer.NormalizePhrase(surface)
    if not Registry.VerbForms[surface] then return false, "verb_form_not_found" end
    Registry.VerbForms[surface] = nil
    bumpRevision()
    return true
end

function Registry.UnregisterByOwner(ownerID)
    if not ownerID or ownerID == "" then return false end
    local count = 0
    for id, concept in pairs(Registry.Concepts) do
        if concept.owner == ownerID then
            Registry.UnregisterConcept(id)
            count = count + 1
        end
    end
    for id, act in pairs(Registry.SpeechActs) do
        if act.owner == ownerID then
            Registry.UnregisterSpeechAct(id)
            count = count + 1
        end
    end
    for id, pat in pairs(Registry.Patterns) do
        if pat.owner == ownerID then
            Registry.UnregisterPattern(id)
            count = count + 1
        end
    end
    for surface, vf in pairs(Registry.VerbForms) do
        if vf.owner == ownerID then
            Registry.UnregisterVerbForm(surface)
            count = count + 1
        end
    end
    return true, count
end

local function extractPatternAnchor(pattern)
    local rules = type(pattern) == "table" and pattern.match or nil
    if type(rules) ~= "table" then return nil, nil end
    local fallbackLiteral = nil
    for i = 1, #rules do
        local rule = rules[i]
        if type(rule) == "string" then
            if string.sub(rule, 1, 1) == "@" then
                local cid = string.sub(rule, 2)
                if cid ~= "" then return "concept", cid end
            else
                local norm = Normalizer.NormalizePhrase(rule)
                local firstWord = string.match(norm, "^(%S+)")
                if firstWord and not fallbackLiteral then
                    fallbackLiteral = firstWord
                end
            end
        elseif type(rule) == "table" and rule.optional ~= true
            and rule.oneOf == nil and rule.anyOf == nil
        then
            local kind = rule.kind
            if kind == "concept" or (not kind and (rule.concept or rule.id)) then
                local cid = tostring(rule.concept or rule.id or "")
                if cid ~= "" then return "concept", cid end
            elseif kind == "literal" or (not kind and (rule.literal or rule.value)) then
                local norm = Normalizer.NormalizePhrase(rule.literal or rule.value)
                local firstWord = string.match(norm, "^(%S+)")
                if firstWord and not fallbackLiteral then
                    fallbackLiteral = firstWord
                end
            end
        end
    end
    if fallbackLiteral then
        return "literal", fallbackLiteral
    end
    return nil, nil
end

local function extractExactLiteralPhrase(pattern)
    if type(pattern) ~= "table" or pattern.allowUnmatched == true then
        return nil
    end
    local matchRules = pattern.match
    if type(matchRules) ~= "table" or #matchRules == 0 then return nil end
    local words = {}
    for i = 1, #matchRules do
        local r = matchRules[i]
        if type(r) == "string" then
            if string.sub(r, 1, 1) == "@" then return nil end
            local norm = Normalizer.NormalizePhrase(r)
            if norm == "" then return nil end
            words[#words + 1] = norm
        elseif type(r) == "table" then
            if r.optional == true or r.capture ~= nil then return nil end
            local lit = nil
            if r.kind == "literal" then
                lit = r.value or r.literal
            elseif r.kind == nil and r.literal ~= nil then
                lit = r.literal
            else
                return nil
            end
            local norm = Normalizer.NormalizePhrase(lit)
            if norm == "" then return nil end
            words[#words + 1] = norm
        else
            return nil
        end
    end
    return table.concat(words, " ")
end

local function buildPatternIndex()
    local byConcept = {}
    local byLiteral = {}
    local byExactPhrase = {}
    local unanchored = {}
    local ordered = Registry.OrderedPatterns
    local anchoredCount = 0
    local exactPhraseCount = 0
    for i = 1, #ordered do
        local pat = ordered[i]
        local entry = { pattern = pat, order = i }
        local exactPhrase = extractExactLiteralPhrase(pat)
        if exactPhrase then
            local bucket = byExactPhrase[exactPhrase]
            if not bucket then
                bucket = {}
                byExactPhrase[exactPhrase] = bucket
            end
            bucket[#bucket + 1] = entry
            exactPhraseCount = exactPhraseCount + 1
        end
        local anchorKind, anchorKey = extractPatternAnchor(pat)
        if anchorKind == "concept" and anchorKey then
            local bucket = byConcept[anchorKey]
            if not bucket then
                bucket = {}
                byConcept[anchorKey] = bucket
            end
            bucket[#bucket + 1] = entry
            anchoredCount = anchoredCount + 1
        elseif anchorKind == "literal" and anchorKey then
            local bucket = byLiteral[anchorKey]
            if not bucket then
                bucket = {}
                byLiteral[anchorKey] = bucket
            end
            bucket[#bucket + 1] = entry
            anchoredCount = anchoredCount + 1
        else
            unanchored[#unanchored + 1] = entry
        end
    end
    Registry._patternIndex = {
        byConcept = byConcept,
        byLiteral = byLiteral,
        byExactPhrase = byExactPhrase,
        unanchored = unanchored,
        totalPatterns = #ordered,
        anchoredCount = anchoredCount,
        exactPhraseCount = exactPhraseCount,
        unanchoredCount = #unanchored,
    }
    Registry._patternIndexRev = Registry.Revision
    return Registry._patternIndex
end

local function ensurePatternIndex()
    if Registry._patternsDirty then sortPatterns() end
    if not Registry._patternIndex or Registry._patternIndexRev ~= Registry.Revision then
        return buildPatternIndex()
    end
    return Registry._patternIndex
end

function Registry.GetPatterns()
    if Registry._patternsDirty then sortPatterns() end
    return Registry.OrderedPatterns
end

function Registry.GetCandidatePatterns(symbols, normalized)
    local idx = ensurePatternIndex()
    local entries = {}
    local seen = {}
    local function addBucket(bucket)
        if type(bucket) ~= "table" then return end
        for i = 1, #bucket do
            local entry = bucket[i]
            if not seen[entry.order] then
                seen[entry.order] = true
                entries[#entries + 1] = entry
            end
        end
    end

    addBucket(idx.unanchored)

    if type(normalized) == "table"
        and type(normalized.normalizedText) == "string"
        and normalized.normalizedText ~= ""
        and idx.byExactPhrase
    then
        addBucket(idx.byExactPhrase[normalized.normalizedText])
    end

    if type(symbols) == "table" then
        for i = 1, #symbols do
            local sym = symbols[i]
            if type(sym) == "table" then
                if sym.id ~= nil then
                    addBucket(idx.byConcept[tostring(sym.id)])
                end
                if type(sym.allCandidates) == "table" then
                    for j = 1, #sym.allCandidates do
                        addBucket(idx.byConcept[tostring(sym.allCandidates[j])])
                    end
                end
                if type(sym.text) == "string" and sym.text ~= "" then
                    local firstWord = string.match(sym.text, "^(%S+)")
                    if firstWord then addBucket(idx.byLiteral[firstWord]) end
                end
            end
        end
    end

    if type(normalized) == "table" then
        local tokens = normalized.tokens
        if type(tokens) == "table" then
            for i = 1, #tokens do
                addBucket(idx.byLiteral[tokens[i]])
            end
        end
        local lemmas = normalized.lemmas
        if type(lemmas) == "table" then
            for i = 1, #lemmas do
                addBucket(idx.byLiteral[lemmas[i]])
            end
        end
    end

    table.sort(entries, function(a, b) return a.order < b.order end)
    local out = {}
    for i = 1, #entries do
        out[i] = entries[i].pattern
    end
    return out
end

function Registry.GetPatternIndexStats()
    local idx = ensurePatternIndex()
    return {
        totalPatterns = idx.totalPatterns,
        anchoredCount = idx.anchoredCount,
        unanchoredCount = idx.unanchoredCount,
    }
end

function Registry.ListConcepts()
    local output = {}
    local id
    for id in pairs(Registry.Concepts) do output[#output + 1] = id end
    table.sort(output, _sortAsc)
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

refreshOrderedPatterns()

return Registry
