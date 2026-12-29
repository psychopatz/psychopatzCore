-- PsychopatzSemanticRegistry_Index: ordered pattern sorting and anchor/phrase indexing.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Semantics = PsychopatzCore.ConvoEngine.NLU
local Normalizer = Semantics.Normalizer
local Registry = Semantics.Registry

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

local function comparePatternOrder(left, right)
    local leftPattern = Registry.Patterns[left]
    local rightPattern = Registry.Patterns[right]
    local leftPriority = leftPattern and leftPattern.priority or 0
    local rightPriority = rightPattern and rightPattern.priority or 0
    if leftPriority ~= rightPriority then return leftPriority > rightPriority end
    return tostring(left) < tostring(right)
end

local function compareByOrder(a, b)
    return (a.order or 0) < (b.order or 0)
end

local function sortPatterns()
    PC_Util.sort(Registry.PatternOrder, comparePatternOrder)
    refreshOrderedPatterns()
    Registry._patternsDirty = false
end

local function extractPatternAnchor(pattern)
    local normMod = Semantics.Normalizer or Normalizer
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
                local norm = normMod.NormalizePhrase(rule)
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
                local norm = normMod.NormalizePhrase(rule.literal or rule.value)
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
    local normMod = Semantics.Normalizer or Normalizer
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
            local norm = normMod.NormalizePhrase(r)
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
            local norm = normMod.NormalizePhrase(lit)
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

local SCRATCH_ENTRIES = {}
local SCRATCH_SEEN = {}

local function addBucketStatic(bucket, entries, seen)
    if type(bucket) ~= "table" then return end
    for i = 1, #bucket do
        local entry = bucket[i]
        local ord = entry.order
        if not seen[ord] then
            seen[ord] = true
            entries[#entries + 1] = entry
        end
    end
end

function Registry.GetCandidatePatterns(symbols, normalized)
    local idx = ensurePatternIndex()
    local entries = SCRATCH_ENTRIES
    local seen = SCRATCH_SEEN
    for i = #entries, 1, -1 do
        seen[entries[i].order] = nil
        entries[i] = nil
    end

    addBucketStatic(idx.unanchored, entries, seen)

    if type(normalized) == "table"
        and type(normalized.normalizedText) == "string"
        and normalized.normalizedText ~= ""
        and idx.byExactPhrase
    then
        addBucketStatic(idx.byExactPhrase[normalized.normalizedText], entries, seen)
    end

    if type(symbols) == "table" then
        for i = 1, #symbols do
            local sym = symbols[i]
            if type(sym) == "table" then
                if sym.id ~= nil then
                    addBucketStatic(idx.byConcept[tostring(sym.id)], entries, seen)
                end
                if type(sym.allCandidates) == "table" then
                    for j = 1, #sym.allCandidates do
                        addBucketStatic(idx.byConcept[tostring(sym.allCandidates[j])], entries, seen)
                    end
                end
                if type(sym.text) == "string" and sym.text ~= "" then
                    local sp = string.find(sym.text, " ", 1, true)
                    local firstWord = sp and string.sub(sym.text, 1, sp - 1) or sym.text
                    if firstWord ~= "" then addBucketStatic(idx.byLiteral[firstWord], entries, seen) end
                end
            end
        end
    end

    if type(normalized) == "table" then
        local tokens = normalized.tokens
        local lemmas = normalized.lemmas
        if type(tokens) == "table" then
            for i = 1, #tokens do
                local tok = tokens[i]
                addBucketStatic(idx.byLiteral[tok], entries, seen)
                if type(lemmas) == "table" and lemmas[i] ~= nil and lemmas[i] ~= tok then
                    addBucketStatic(idx.byLiteral[lemmas[i]], entries, seen)
                end
            end
        end
    end

    if #entries > 1 then
        PC_Util.sort(entries, compareByOrder)
    end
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

refreshOrderedPatterns()
