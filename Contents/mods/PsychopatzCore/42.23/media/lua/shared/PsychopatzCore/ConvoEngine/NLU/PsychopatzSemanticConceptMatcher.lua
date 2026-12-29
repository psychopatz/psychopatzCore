PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
local Registry = Semantics.Registry
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticRegistry"
local FuzzyMatcher = Semantics.FuzzyMatcher
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticFuzzyMatcher"
local Matcher = Semantics.ConceptMatcher or {}
Semantics.ConceptMatcher = Matcher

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

local function phrase(tokens, first, last)
    if first == last then return tostring(tokens[first] or "") end
    return table.concat(tokens, " ", first, last)
end

local function conceptOwner(entry)
    if type(entry) ~= "table" then return "__default__" end
    if entry.owner ~= nil and entry.owner ~= "" then
        return tostring(entry.owner)
    end
    local concept = entry.id and Registry and Registry.GetConcept
        and Registry.GetConcept(entry.id) or nil
    if type(concept) == "table" and concept.owner ~= nil and concept.owner ~= "" then
        return tostring(concept.owner)
    end
    return "__default__"
end

local function collectAllCandidates(matches)
    local byOwner = {}
    local ownerOrder = {}
    for index = 1, #matches do
        local entry = matches[index]
        local id = entry and entry.id
        if id ~= nil then
            local ownerKey = conceptOwner(entry)
            local prio = tonumber(entry.priority) or 0
            local bucket = byOwner[ownerKey]
            if not bucket then
                bucket = {
                    priority = prio,
                    ids = { id },
                    seen = { [id] = true },
                }
                byOwner[ownerKey] = bucket
                ownerOrder[#ownerOrder + 1] = ownerKey
            elseif prio > bucket.priority then
                bucket.priority = prio
                bucket.ids = { id }
                bucket.seen = { [id] = true }
            elseif prio == bucket.priority and not bucket.seen[id] then
                bucket.ids[#bucket.ids + 1] = id
                bucket.seen[id] = true
            end
        end
    end
    local all = {}
    local seen = {}
    for _, ownerKey in ipairs(ownerOrder) do
        local ids = byOwner[ownerKey].ids
        for _, id in ipairs(ids) do
            if not seen[id] then
                all[#all + 1] = id
                seen[id] = true
            end
        end
    end
    return all
end

local function bestConcept(matches)
    local highestPriority = nil
    local candidateIDs = {}
    local seen = {}
    local index
    local entry
    for index = 1, #matches do
        entry = matches[index]
        if highestPriority == nil or entry.priority > highestPriority then
            highestPriority = entry.priority
            candidateIDs = { entry.id }
            seen = { [entry.id] = true }
        elseif entry.priority == highestPriority and not seen[entry.id] then
            candidateIDs[#candidateIDs + 1] = entry.id
            seen[entry.id] = true
        end
    end
    return #candidateIDs == 1 and candidateIDs[1] or nil, candidateIDs
end

local function bestFuzzyConcept(matches)
    local highestPriority = nil
    local candidateIDs = {}
    local seen = {}
    local index
    local entry
    for index = 1, #matches do
        entry = matches[index]
        if highestPriority == nil or entry.priority > highestPriority then
            highestPriority = entry.priority
            candidateIDs = { entry.id }
            seen = { [entry.id] = true }
        elseif entry.priority == highestPriority and not seen[entry.id] then
            candidateIDs[#candidateIDs + 1] = entry.id
            seen[entry.id] = true
        end
    end
    return #candidateIDs == 1 and candidateIDs[1] or nil, candidateIDs
end

function Matcher.Build(normalized, options)
    local tokens = normalized.tokens or {}
    local symbols = {}
    local maxPhraseTokens = math.max(1, Registry.GetMaxPhraseTokens())
    local fuzzyEnabled = not (
        type(options) == "table" and options.enableFuzzy == false
    )
    local verbFormLookup = Registry.LookupVerbForm
    local tokenIndex = 1

    while tokenIndex <= #tokens do
        local selected
        local length
        -- Pass 1: O(1) exact alias & verb-form longest-match scan
        for length = maxPhraseTokens, 1, -1 do
            local last = tokenIndex + length - 1
            if last <= #tokens then
                local candidatePhrase = phrase(tokens, tokenIndex, last)
                local matches = Registry.LookupAlias(candidatePhrase)
                if #matches > 0 then
                    local id
                    local candidates
                    id, candidates = bestConcept(matches)
                    selected = {
                        kind = "concept",
                        id = id,
                        candidates = candidates,
                        allCandidates = collectAllCandidates(matches),
                        text = candidatePhrase,
                        matchedAlias = candidatePhrase,
                        matchType = "exact",
                        fuzzy = false,
                        editDistance = 0,
                        startToken = tokenIndex,
                        endToken = last,
                    }
                    break
                end

                local verbForm = type(verbFormLookup) == "function"
                    and verbFormLookup(candidatePhrase) or nil
                if type(verbForm) == "table" then
                    selected = {
                        kind = "concept",
                        id = verbForm.concept,
                        candidates = { verbForm.concept },
                        allCandidates = { verbForm.concept },
                        text = candidatePhrase,
                        matchedAlias = candidatePhrase,
                        matchType = "verb_form",
                        fuzzy = false,
                        editDistance = 0,
                        verbForm = {
                            lemma = verbForm.lemma,
                            form = verbForm.form,
                        },
                        startToken = tokenIndex,
                        endToken = last,
                    }
                    break
                end
            end
        end

        -- Pass 2: bounded fuzzy fallback (1 full-span check at token 1 for multi-word
        -- topic/intent typos + 1-word fuzzy per token; O(1) bucketed by first byte & length).
        if not selected and fuzzyEnabled then
            local fuzzy = nil
            local matchedEnd = tokenIndex
            local candidatePhrase = tokens[tokenIndex]
            if tokenIndex == 1 and #tokens >= 2 and #tokens <= maxPhraseTokens then
                local fullPhrase = phrase(tokens, 1, #tokens)
                local fullFuzzy = FuzzyMatcher.Find(fullPhrase, options)
                if fullFuzzy and #fullFuzzy.matches > 0 then
                    fuzzy = fullFuzzy
                    candidatePhrase = fullPhrase
                    matchedEnd = #tokens
                end
            end
            if not fuzzy then
                fuzzy = FuzzyMatcher.Find(candidatePhrase, options)
            end
            if fuzzy and #fuzzy.matches > 0 then
                local id
                local candidates
                id, candidates = bestFuzzyConcept(fuzzy.matches)
                selected = {
                    kind = "concept",
                    id = id,
                    candidates = candidates,
                    allCandidates = collectAllCandidates(fuzzy.matches),
                    text = candidatePhrase,
                    matchedAlias = fuzzy.matches[1].alias,
                    matchType = "fuzzy",
                    fuzzy = true,
                    editDistance = fuzzy.distance,
                    fuzzyScanTruncated = fuzzy.truncated,
                    startToken = tokenIndex,
                    endToken = matchedEnd,
                }
            end
        end

        if selected then
            symbols[#symbols + 1] = selected
            tokenIndex = selected.endToken + 1
        else
            symbols[#symbols + 1] = {
                kind = "literal",
                value = tokens[tokenIndex],
                text = tokens[tokenIndex],
                matchType = "literal",
                fuzzy = false,
                startToken = tokenIndex,
                endToken = tokenIndex,
            }
            tokenIndex = tokenIndex + 1
        end
    end
    return symbols
end

function Matcher.Analysis(normalized, symbols)
    local compact = {}
    local ambiguous = {}
    local fuzzyMatches = {}
    local index
    local symbol
    for index = 1, #symbols do
        symbol = symbols[index]
        compact[index] = {
            kind = symbol.kind,
            id = symbol.id,
            value = symbol.value,
            text = symbol.text,
            candidates = copyValue(symbol.candidates),
            allCandidates = symbol.allCandidates and copyValue(symbol.allCandidates) or nil,
            matchedAlias = symbol.matchedAlias,
            matchType = symbol.matchType,
            verbForm = copyValue(symbol.verbForm),
            fuzzy = symbol.fuzzy == true,
            editDistance = symbol.editDistance,
            startToken = symbol.startToken,
            endToken = symbol.endToken,
        }
        if symbol.kind == "concept" and not symbol.id then
            ambiguous[#ambiguous + 1] = {
                text = symbol.text,
                candidates = copyValue(symbol.candidates),
            }
        end
        if symbol.fuzzy == true then
            fuzzyMatches[#fuzzyMatches + 1] = {
                text = symbol.text,
                matchedAlias = symbol.matchedAlias,
                editDistance = symbol.editDistance,
                candidates = copyValue(symbol.candidates),
            }
        end
    end
    return {
        tokens = copyValue(normalized.tokens),
        symbols = compact,
        ambiguousConcepts = ambiguous,
        fuzzyMatch = #fuzzyMatches > 0,
        fuzzyMatches = fuzzyMatches,
        truncated = normalized.truncated == true,
    }
end

return Matcher
