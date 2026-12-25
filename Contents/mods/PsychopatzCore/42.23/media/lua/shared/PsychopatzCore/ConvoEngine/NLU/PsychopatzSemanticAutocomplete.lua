-- Schema-driven, confidence-scored predictive text & autocorrect for Kahlua2.
-- Piggybacks directly on Normalizer, ConceptMatcher, Registry patterns,
-- PatternMatcher rules, Parser.ParseCandidates, and Confidence — zero hardcoded
-- cue tables and zero split grammar. Any new mod pack or nested schema registered
-- with Semantics.Registry is automatically discovered and scored by real parser
-- confidence.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local function _sortAsc(a, b) return a < b end
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
local Registry = Semantics.Registry
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticRegistry"
local Normalizer = Semantics.Normalizer
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticNormalizer"
local ConceptMatcher = Semantics.ConceptMatcher
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticConceptMatcher"
local Rules = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticPatternMatcher_Rules"
local Fuzzy = Semantics.FuzzyMatcher
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticFuzzyMatcher"
local Parser = Semantics.Parser
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticParser"
local Confidence = Semantics.Confidence
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticConfidence"
local IntentClassifier = Semantics.IntentClassifier
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticIntentClassifier"

local Autocomplete = Semantics.Autocomplete or {}
Semantics.Autocomplete = Autocomplete

Autocomplete.VERSION = 2
Autocomplete.DEFAULT_LIMIT = 4
Autocomplete.MAX_LIMIT = 6
Autocomplete.MAX_PROPOSALS = 10
Autocomplete.MAX_INVENTORY_ITEMS = 32
Autocomplete.INVENTORY_CACHE_MS = 2000
Autocomplete.Sources = Autocomplete.Sources or {}
Autocomplete.SourceOrder = Autocomplete.SourceOrder or {}

-- Register a dynamic runtime suggestion source (inventory, participants, trader stock,
-- active story choices, etc.). Static vocabulary stays in Registry / TopicRegistry.
-- fn(ctx) receives { raw, headBeforeWord, lastWord, expectsItemSlot, expectsActorSlot,
--                    options, propose, editDist } and calls propose(label, replacement, kind, priorBoost).
local function compareAutocompleteSources(a, b)
    local ra = Autocomplete.Sources[a]
    local rb = Autocomplete.Sources[b]
    local pa = ra and ra.priority or 50
    local pb = rb and rb.priority or 50
    if pa ~= pb then return pa > pb end
    return tostring(a) < tostring(b)
end

local function compareByLenAscThenText(a, b)
    if #a ~= #b then return #a < #b end
    return a < b
end

local function compareProposals(a, b)
    if math.abs((a.rankScore or 0) - (b.rankScore or 0)) > 0.001 then
        return (a.rankScore or 0) > (b.rankScore or 0)
    end
    if (a.confidence or 0) ~= (b.confidence or 0) then
        return (a.confidence or 0) > (b.confidence or 0)
    end
    return tostring(a.label) < tostring(b.label)
end

function Autocomplete.RegisterSource(id, fn, priority)
    if type(id) ~= "string" or id == "" or type(fn) ~= "function" then
        return false, "invalid_source"
    end
    local rec = {
        id = id,
        fn = fn,
        priority = tonumber(priority) or 50,
    }
    local existed = Autocomplete.Sources[id] ~= nil
    Autocomplete.Sources[id] = rec
    if not existed then
        Autocomplete.SourceOrder[#Autocomplete.SourceOrder + 1] = id
    end
    PC_Util.sort(Autocomplete.SourceOrder, compareAutocompleteSources)
    return true, id
end

function Autocomplete.UnregisterSource(id)
    if type(id) ~= "string" or not Autocomplete.Sources[id] then return false end
    Autocomplete.Sources[id] = nil
    for i = #Autocomplete.SourceOrder, 1, -1 do
        if Autocomplete.SourceOrder[i] == id then
            table.remove(Autocomplete.SourceOrder, i)
        end
    end
    return true
end

function Autocomplete.ListSources()
    local out = {}
    for i = 1, #Autocomplete.SourceOrder do
        out[#out + 1] = Autocomplete.SourceOrder[i]
    end
    return out
end

-- Slot / capture names that denote item-like or actor-like dynamic fillers.
local ITEM_SLOT_NAMES = {
    item = true, object = true, gift = true, supply = true,
    food = true, weapon = true, medicine = true, resource = true,
}
local ITEM_ACTIONS = {
    GIVE = true, OFFER = true, FETCH = true, STORE = true,
    DROP = true, USE = true, TRADE = true,
}
local ACTOR_SLOT_NAMES = {
    recipient = true, actor = true, person = true, npc = true,
    ally = true, addressee = true,
}

local indexState = {
    rev = -1,
    datasetCount = -1,
    topicRev = -1,
    phrasesByP2 = {},
    wordsByP1 = {},
    wordsByLen = {},
    knownWords = {},
    wordRoles = {},
    phraseRoles = {},
}

local MAX_AUTOCORRECT_SCAN = 384

local inventoryCache = {
    at = -99999,
    items = {},
}

local function trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function addPhrase(phrasesByP2, seenPhrases, raw)
    if type(raw) ~= "string" then return end
    local norm = Normalizer.NormalizePhrase(raw)
    if #norm < 3 or #norm > 48 or seenPhrases[norm] then return end
    seenPhrases[norm] = true
    local p2 = string.sub(norm, 1, 2)
    local bucket = phrasesByP2[p2]
    if not bucket then
        bucket = {}
        phrasesByP2[p2] = bucket
    end
    if #bucket < 192 then
        bucket[#bucket + 1] = norm
    end
end

local function addWord(wordsByP1, wordsByLen, knownWords, raw)
    if type(raw) ~= "string" then return end
    local w = string.lower(trim(raw))
    if #w < 2 or #w > 24 or knownWords[w] then return end
    if not string.match(w, "^[%a][%a'%-]*$") then return end
    knownWords[w] = true
    local p1 = string.sub(w, 1, 1)
    local bucket = wordsByP1[p1]
    if not bucket then
        bucket = {}
        wordsByP1[p1] = bucket
    end
    if #bucket < 512 then
        bucket[#bucket + 1] = w
    end
    if wordsByLen then
        local wLen = #w
        local lenBucket = wordsByLen[wLen]
        if not lenBucket then
            lenBucket = {}
            wordsByLen[wLen] = lenBucket
        end
        if #lenBucket < 512 then
            lenBucket[#lenBucket + 1] = w
        end
    end
end

local function ensureIndex()
    local rev = Registry.GetRevision and Registry.GetRevision() or 0
    local dsCount = IntentClassifier and IntentClassifier.DatasetOrder
        and #IntentClassifier.DatasetOrder or 0
    local tr = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.TopicRegistry or nil
    local topicRev = tr and (tonumber(tr.Revision) or 0) or 0
    if indexState.rev == rev and indexState.datasetCount == dsCount and indexState.topicRev == topicRev then
        return indexState
    end

    local phrasesByP2 = {}
    local wordsByP1 = {}
    local wordsByLen = {}
    local knownWords = {}
    local wordRoles = {}
    local phraseRoles = {}
    local seenPhrases = {}

    local patterns = Registry.GetPatterns and Registry.GetPatterns() or {}
    for i = 1, #patterns do
        local pat = patterns[i]
        if type(pat) == "table" and type(pat.match) == "table" then
            local allLit = true
            local parts = {}
            for j = 1, #pat.match do
                local r = Rules.normalizeRule(pat.match[j])
                if r and r.kind == "literal" and r.optional ~= true and r.capture == nil and r.value then
                    parts[#parts + 1] = r.value
                else
                    allLit = false
                    if r and r.kind == "literal" and r.value then
                        addWord(wordsByP1, wordsByLen, knownWords, r.value)
                    end
                end
            end
            if allLit and #parts > 0 then
                local phrase = table.concat(parts, " ")
                addPhrase(phrasesByP2, seenPhrases, phrase)
                for j = 1, #parts do
                    addWord(wordsByP1, wordsByLen, knownWords, parts[j])
                end
            end
        end
    end

    if IntentClassifier and type(IntentClassifier.Datasets) == "table" then
        for _, ds in pairs(IntentClassifier.Datasets) do
            if type(ds) == "table" and type(ds.exact) == "table" then
                for phrase, _ in pairs(ds.exact) do
                    addPhrase(phrasesByP2, seenPhrases, phrase)
                    for w in string.gmatch(phrase, "%S+") do
                        addWord(wordsByP1, wordsByLen, knownWords, w)
                    end
                end
            end
        end
    end

    local concepts = Registry.Concepts or {}
    for _, def in pairs(concepts) do
        if type(def) == "table" and type(def.aliases) == "table" then
            for i = 1, #def.aliases do
                local alias = def.aliases[i]
                if type(alias) == "string" then
                    if string.find(alias, " ", 1, true) then
                        addPhrase(phrasesByP2, seenPhrases, alias)
                        for w in string.gmatch(alias, "%S+") do
                            addWord(wordsByP1, wordsByLen, knownWords, w)
                        end
                    else
                        addWord(wordsByP1, wordsByLen, knownWords, alias)
                    end
                end
            end
        end
    end

    -- Derive suggestions and autocorrect vocabulary directly from registered topics
    -- so keywords (e.g. "buy") and utterances share one source of truth.
    if tr and type(tr.Topics) == "table" then
        local function tagRoles(map, key, roles)
            if type(roles) ~= "table" or not key or key == "" then return end
            local hasAny = false
            for _ in pairs(roles) do hasAny = true break end
            if not hasAny then return end
            local bucket = map[key]
            if not bucket then
                bucket = {}
                map[key] = bucket
            end
            for r, on in pairs(roles) do
                if on then bucket[tostring(r)] = true end
            end
        end
        for _, rec in pairs(tr.Topics) do
            if type(rec) == "table" and rec.suggest ~= false then
                local roles = rec.roles
                for _, utt in ipairs(rec.utterances or {}) do
                    if type(utt) == "string" then
                        local norm = Normalizer.NormalizePhrase(utt)
                        addPhrase(phrasesByP2, seenPhrases, utt)
                        if norm ~= "" then tagRoles(phraseRoles, norm, roles) end
                        for w in string.gmatch(utt, "%S+") do
                            addWord(wordsByP1, wordsByLen, knownWords, w)
                            local wl = string.lower(trim(w))
                            if wl ~= "" then tagRoles(wordRoles, wl, roles) end
                        end
                    end
                end
                for _, kw in ipairs(rec.keywords or {}) do
                    if type(kw) == "string" then
                        if string.find(kw, " ", 1, true) then
                            local norm = Normalizer.NormalizePhrase(kw)
                            addPhrase(phrasesByP2, seenPhrases, kw)
                            if norm ~= "" then tagRoles(phraseRoles, norm, roles) end
                            for w in string.gmatch(kw, "%S+") do
                                addWord(wordsByP1, wordsByLen, knownWords, w)
                                local wl = string.lower(trim(w))
                                if wl ~= "" then tagRoles(wordRoles, wl, roles) end
                            end
                        else
                            addWord(wordsByP1, wordsByLen, knownWords, kw)
                            local kl = string.lower(trim(kw))
                            if kl ~= "" then tagRoles(wordRoles, kl, roles) end
                        end
                    end
                end
            end
        end
    end

    for _, bucket in pairs(phrasesByP2) do
        PC_Util.sort(bucket, compareByLenAscThenText)
    end
    for _, bucket in pairs(wordsByP1) do
        PC_Util.sort(bucket, compareByLenAscThenText)
    end
    for _, bucket in pairs(wordsByLen) do
        PC_Util.sort(bucket, _sortAsc)
    end

    indexState.rev = rev
    indexState.datasetCount = dsCount
    indexState.topicRev = topicRev
    indexState.phrasesByP2 = phrasesByP2
    indexState.wordsByP1 = wordsByP1
    indexState.wordsByLen = wordsByLen
    indexState.knownWords = knownWords
    indexState.wordRoles = wordRoles
    indexState.phraseRoles = phraseRoles
    return indexState
end

local function nowMs()
    if type(getTimeInMillis) == "function" then return tonumber(getTimeInMillis()) or 0 end
    if type(getTimestampMs) == "function" then return tonumber(getTimestampMs()) or 0 end
    return 0
end

local function collectLiveInventoryItems(player)
    local now = nowMs()
    if now > 0 and (now - inventoryCache.at) < Autocomplete.INVENTORY_CACHE_MS
        and #inventoryCache.items > 0
    then
        return inventoryCache.items
    end
    local p = player or (type(getSpecificPlayer) == "function" and getSpecificPlayer(0) or nil)
    if not p or type(p.getInventory) ~= "function" then return {} end
    local okInv, inv = pcall(p.getInventory, p)
    if not okInv or not inv or type(inv.getItems) ~= "function" then return {} end
    local okItems, list = pcall(inv.getItems, inv)
    if not okItems or not list or type(list.size) ~= "function" then return {} end
    local out = {}
    local seen = {}
    local size = math.min(tonumber(list:size()) or 0, 200)
    for i = 0, size - 1 do
        local item = list:get(i)
        if item then
            local name = (type(item.getDisplayName) == "function" and item:getDisplayName())
                or (type(item.getName) == "function" and item:getName())
                or nil
            if type(name) == "string" then
                name = trim(name)
                local key = string.lower(name)
                if name ~= "" and not seen[key] then
                    seen[key] = true
                    out[#out + 1] = name
                    if #out >= Autocomplete.MAX_INVENTORY_ITEMS then break end
                end
            end
        end
    end
    PC_Util.sort(out, _sortAsc)
    inventoryCache.at = now
    inventoryCache.items = out
    return out
end

local function extractParticipantNames(participants)
    local out = {}
    local seen = {}
    if type(participants) ~= "table" then return out end
    local function add(v)
        if type(v) ~= "string" then return end
        local cleaned = trim(v)
        local key = string.lower(cleaned)
        if cleaned == "" or #cleaned < 2 or seen[key]
            or key == "stranger" or key == "unknown"
        then
            return
        end
        seen[key] = true
        out[#out + 1] = cleaned
    end
    for i = 1, #participants do
        local p = participants[i]
        if type(p) == "table" then
            add(p.firstName or p.forename)
            add(p.nickname)
            add(p.name or p.fullName)
            if type(p.name) == "string" then
                local first = string.match(p.name, "^(%S+)")
                if first then add(first) end
            end
        end
    end
    return out
end

-- Check if a pattern's leading rules match `prefixSymbols` and return ALL
-- currently valid next expected rules (leading optional rules plus the next
-- required rule, and any active multi-token `any_phrase` capture). Completely
-- schema-agnostic.
local function nextExpectedRules(pattern, prefixSymbols)
    local rawRules = type(pattern) == "table" and pattern.match or nil
    if type(rawRules) ~= "table" or #rawRules == 0 then return nil end
    local rIdx = 1
    local sIdx = 1
    local activePhraseRule = nil
    while sIdx <= #prefixSymbols and rIdx <= #rawRules do
        local rule = Rules.normalizeRule(rawRules[rIdx])
        if not rule then return nil end
        if rule.kind == "any_phrase" then
            local maxT = tonumber(rule.maxTokens) or 4
            local remaining = #prefixSymbols - sIdx + 1
            if remaining < maxT then
                activePhraseRule = rule
                sIdx = #prefixSymbols + 1
                break
            else
                sIdx = sIdx + maxT
                rIdx = rIdx + 1
            end
        elseif Rules.matchesRule(rule, prefixSymbols[sIdx]) then
            rIdx = rIdx + 1
            sIdx = sIdx + 1
        elseif rule.optional == true then
            rIdx = rIdx + 1
        else
            return nil
        end
    end
    if sIdx <= #prefixSymbols then return nil end
    local out = {}
    if activePhraseRule then
        out[#out + 1] = activePhraseRule
        return out
    end
    while rIdx <= #rawRules do
        local rule = Rules.normalizeRule(rawRules[rIdx])
        if rule then
            out[#out + 1] = rule
            if rule.optional ~= true then break end
        end
        rIdx = rIdx + 1
    end
    return #out > 0 and out or nil
end

local function ruleExpectsItem(rule, pattern)
    if type(rule) ~= "table" then return false end
    local cap = string.lower(tostring(rule.capture or ""))
    if ITEM_SLOT_NAMES[cap] then return true end
    local emit = type(pattern) == "table" and (pattern.emit or pattern.output) or nil
    local act = type(emit) == "table" and string.upper(tostring(emit.action or "")) or ""
    if (rule.kind == "any_phrase" or rule.kind == "any_concept" or rule.kind == "any")
        and ITEM_ACTIONS[act]
    then
        return true
    end
    return false
end

local function ruleExpectsActor(rule)
    if type(rule) ~= "table" then return false end
    local cap = string.lower(tostring(rule.capture or ""))
    return ACTOR_SLOT_NAMES[cap] == true
end

function Autocomplete.ResetCache()
    indexState.rev = -1
    indexState.datasetCount = -1
    indexState.topicRev = -1
    inventoryCache.at = -99999
    inventoryCache.items = {}
    return true
end

function Autocomplete.FormatChipTitle(item, rawInput)
    if type(item) ~= "table" then return "" end
    local label = tostring(item.label or "")
    if item.kind == "inventory" then return "[" .. label .. "]" end
    if item.kind == "autocorrect" then return "~" .. label end
    if item.kind == "participant" then return "@" .. label end
    if item.kind == "node" then return "» " .. label end
    local typed = tostring(rawInput or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local typedLower = string.lower(typed)
    local labelLower = string.lower(label)
    if #typedLower >= 3 and string.sub(labelLower, 1, #typedLower) == typedLower then
        local rest = string.sub(label, #typedLower + 1):gsub("^%s+", "")
        if rest ~= "" then
            return "+ " .. rest
        end
    end
    return label
end

-- Score a candidate completion using the real Parser.ParseCandidates + Confidence
-- pipeline so rankings reflect true semantic understanding and expose live
-- confidence diagnostics.
local function scoreWithParser(proposal, parseOptions)
    local bundle = Parser and type(Parser.ParseCandidates) == "function"
        and Parser.ParseCandidates(proposal.replacement, parseOptions)
        or nil
    local sel = type(bundle) == "table" and bundle.selected or nil
    local ir = type(sel) == "table" and sel.ir or nil
    local conf = sel and (tonumber(sel.confidence) or 0) or 0
    local band = Confidence and type(Confidence.Band) == "function"
        and Confidence.Band(conf) or "NONE"
    proposal.confidence = conf
    proposal.confidenceBand = band
    proposal.intent = ir and ir.intent or nil
    proposal.speechAct = ir and ir.speechAct or nil
    proposal.action = ir and ir.action or nil
    proposal.patternID = sel and sel.patternID or nil
    -- Real parser confidence is the primary rank signal; contextual prior breaks ties.
    proposal.rankScore = conf + (proposal.priorBoost or 0)
    return proposal
end

function Autocomplete.Suggest(rawText, options)
    options = type(options) == "table" and options or {}
    local raw = tostring(rawText or "")
    local trimmed = trim(raw)
    if trimmed == "" then return {} end

    local limit = math.max(1, math.min(
        Autocomplete.MAX_LIMIT,
        math.floor(tonumber(options.limit) or Autocomplete.DEFAULT_LIMIT)
    ))
    local idx = ensureIndex()
    local lowerTrimmed = string.lower(trimmed)
    local endsWithSpace = string.sub(raw, -1) == " "

    local headBeforeWord, lastWord = "", ""
    if endsWithSpace then
        headBeforeWord = raw
        lastWord = ""
    else
        local h, w = string.match(raw, "^(.-)(%S+)$")
        headBeforeWord = h or ""
        lastWord = string.lower(w or "")
    end

    local proposals = {}
    local seenReplacements = {}
    local function propose(label, replacement, kind, priorBoost)
        if #proposals >= Autocomplete.MAX_PROPOSALS then return end
        local cleanRep = trim(replacement)
        local key = string.lower(cleanRep)
        if key == "" or key == lowerTrimmed or seenReplacements[key] then return end
        seenReplacements[key] = true
        proposals[#proposals + 1] = {
            label = tostring(label),
            replacement = tostring(replacement),
            kind = kind,
            priorBoost = priorBoost or 0,
        }
    end

    -- 1) Schema-driven next-rule discovery from ALL registered Registry patterns!
    --    When the user has typed at least one completed token (`headBeforeWord`),
    --    ask the registered grammar what rule comes next (item slot, actor slot,
    --    concept, or literal) — zero hardcoded cue tables.
    local prefixTrimmed = trim(headBeforeWord)
    local expectsItemSlot = false
    local expectsActorSlot = false
    if prefixTrimmed ~= "" then
        local preNorm = Normalizer.Normalize(prefixTrimmed, options)
        local preSyms = ConceptMatcher.Build(preNorm, { enableFuzzy = false })
        local candPats = Registry.GetCandidatePatterns
            and Registry.GetCandidatePatterns(preSyms, preNorm)
            or Registry.GetPatterns()
        local function collectNextRules(syms, pats)
            local matched = 0
            for i = 1, #pats do
                local pat = pats[i]
                local nextRules = nextExpectedRules(pat, syms)
                if nextRules then
                    matched = matched + 1
                    for r = 1, #nextRules do
                        local nextRule = nextRules[r]
                        if ruleExpectsItem(nextRule, pat) then
                            expectsItemSlot = true
                        elseif ruleExpectsActor(nextRule) then
                            expectsActorSlot = true
                        elseif nextRule.kind == "literal" and nextRule.value then
                            local lit = nextRule.value
                            if lastWord == "" or (string.sub(lit, 1, #lastWord) == lastWord and lit ~= lastWord) then
                                propose(lit, headBeforeWord .. lit .. " ", "schema", 0.08)
                            end
                        elseif nextRule.kind == "concept" and nextRule.id then
                            local cDef = Registry.GetConcept and Registry.GetConcept(nextRule.id) or nil
                            if type(cDef) == "table" and type(cDef.aliases) == "table" then
                                for j = 1, math.min(4, #cDef.aliases) do
                                    local al = string.lower(tostring(cDef.aliases[j] or ""))
                                    if al ~= "" and (lastWord == "" or (string.sub(al, 1, #lastWord) == lastWord and al ~= lastWord)) then
                                        propose(al, headBeforeWord .. al, "schema", 0.06)
                                    end
                                end
                            end
                        end
                    end
                end
            end
            return matched
        end
        if collectNextRules(preSyms, candPats) == 0 and options.enableFuzzy ~= false then
            local fuzzySyms = ConceptMatcher.Build(preNorm, { enableFuzzy = true })
            local fuzzyPats = Registry.GetCandidatePatterns
                and Registry.GetCandidatePatterns(fuzzySyms, preNorm)
                or Registry.GetPatterns()
            collectNextRules(fuzzySyms, fuzzyPats)
        end
    end

    -- 0) Active semantic beat/choice spoken utterances + TopicRegistry canonical
    --    suggestions & keywords (actual spoken content, never raw button labels).
    local combinedSuggestions = {}
    if type(options.activeSuggestions) == "table" then
        for i = 1, #options.activeSuggestions do
            combinedSuggestions[#combinedSuggestions + 1] = options.activeSuggestions[i]
        end
    end
    local tr = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.TopicRegistry or nil
    if tr and type(tr.BuildSuggestions) == "function" and type(options.context) == "table" then
        local okTR, trRows = pcall(tr.BuildSuggestions, options.context, { owner = options.owner })
        if okTR and type(trRows) == "table" then
            for i = 1, #trRows do
                combinedSuggestions[#combinedSuggestions + 1] = trRows[i]
            end
        end
    end

    if #combinedSuggestions > 0 then
        local editDist = Fuzzy and Fuzzy.EditDistance
        local probeClean = string.gsub(lowerTrimmed, "'", "")
        local lastClean = string.gsub(lastWord, "'", "")
        for i = 1, #combinedSuggestions do
            local entry = combinedSuggestions[i]
            local utterance = type(entry) == "table"
                and tostring(entry.utterance or entry.spokenText or "")
                or tostring(entry or "")
            local kind = (type(entry) == "table" and entry.kind == "node") and "node" or "suggestion"
            local baseBoost = (type(entry) == "table" and tonumber(entry.boost)) or 0.35
            local kws = type(entry) == "table" and entry.keywords or nil
            utterance = trim(utterance)
            if utterance ~= "" then
                local ul = string.lower(utterance)
                local ulClean = string.gsub(ul, "'", "")
                if ul ~= lowerTrimmed and ulClean ~= probeClean then
                    local kwMatched = false
                    if type(kws) == "table" and #lastClean >= 2 then
                        for k = 1, #kws do
                            local kw = string.lower(tostring(kws[k] or ""))
                            if kw ~= "" and string.sub(kw, 1, #lastClean) == lastClean then
                                kwMatched = true
                                break
                            end
                        end
                    end
                    if string.sub(ul, 1, #lowerTrimmed) == lowerTrimmed
                        or (#probeClean >= 2 and string.sub(ulClean, 1, #probeClean) == probeClean)
                    then
                        propose(utterance, utterance, kind, baseBoost)
                    elseif kwMatched then
                        propose(utterance, utterance, kind, baseBoost - 0.02)
                    elseif #lastClean >= 2 then
                        local matched = false
                        for w in string.gmatch(ulClean, "[%a%-]+") do
                            if string.sub(w, 1, #lastClean) == lastClean then
                                matched = true
                                break
                            elseif #lastClean >= 3 and type(editDist) == "function" then
                                local maxDist = (#lastClean >= 5 and #w >= 5) and 2 or 1
                                if math.abs(#w - #lastClean) <= maxDist then
                                    local d = editDist(lastClean, w, maxDist)
                                    if d and d <= maxDist then
                                        matched = true
                                        break
                                    end
                                end
                            end
                        end
                        if matched then
                            propose(utterance, utterance, kind, baseBoost - 0.07)
                        end
                    end
                end
            end
        end
    end

    -- 2) Run registered dynamic runtime sources (inventory, participants, mod plug-ins).
    local sourceCtx = {
        raw = raw,
        trimmed = trimmed,
        lowerTrimmed = lowerTrimmed,
        headBeforeWord = headBeforeWord,
        lastWord = lastWord,
        expectsItemSlot = expectsItemSlot,
        expectsActorSlot = expectsActorSlot,
        options = options,
        propose = propose,
        editDist = Fuzzy and Fuzzy.EditDistance or nil,
    }
    for i = 1, #Autocomplete.SourceOrder do
        local sid = Autocomplete.SourceOrder[i]
        local rec = Autocomplete.Sources[sid]
        if rec and type(rec.fn) == "function" then
            pcall(rec.fn, sourceCtx)
        end
    end

    local activeRole = type(options.context) == "table" and tostring(options.context.role or "") or ""
    local function roleBonus(map, key)
        if activeRole == "" or type(map) ~= "table" then return 0 end
        local allowed = map[string.lower(tostring(key or ""))]
        if type(allowed) ~= "table" then return 0 end
        return allowed[activeRole] and 0.03 or -0.01
    end

    -- 4) Whole-phrase prefix completion from registered patterns & datasets
    if #lowerTrimmed >= 2 then
        local p2 = string.sub(lowerTrimmed, 1, 2)
        local bucket = idx.phrasesByP2[p2]
        if type(bucket) == "table" then
            local probe = endsWithSpace and (lowerTrimmed .. " ") or lowerTrimmed
            for i = 1, #bucket do
                local phrase = bucket[i]
                if string.sub(phrase, 1, #probe) == probe and phrase ~= lowerTrimmed then
                    propose(phrase, phrase, "phrase", 0.05 + roleBonus(idx.phraseRoles, phrase))
                    if #proposals >= Autocomplete.MAX_PROPOSALS then break end
                end
            end
        end
    end

    -- 5) Damerau-Levenshtein typo autocorrect on unknown trailing word.
    --    Checks same-first-letter bucket first, then bounded length-bucketed
    --    fallback so first-letter typos ("kuy" -> "buy", "qhere" -> "where")
    --    and longer-word distance-2 typos ("destinatn" -> "destination") work.
    if lastWord ~= "" and #lastWord >= 3 and not idx.knownWords[lastWord]
        and Fuzzy and type(Fuzzy.EditDistance) == "function"
    then
        local maxDist = (#lastWord >= 7) and 2 or 1
        local bestDist = maxDist + 1
        local bestWords = {}
        local seenBest = {}
        local scanned = 0
        local function considerWord(cand)
            if not cand or seenBest[cand] then return end
            local diff = math.abs(#cand - #lastWord)
            if diff > maxDist then return end
            scanned = scanned + 1
            local d = Fuzzy.EditDistance(lastWord, cand, maxDist)
            if not d then return end
            if d < bestDist then
                bestDist = d
                bestWords = { cand }
                seenBest = { [cand] = true }
            elseif d == bestDist and #bestWords < 3 then
                bestWords[#bestWords + 1] = cand
                seenBest[cand] = true
            end
        end
        local p1 = string.sub(lastWord, 1, 1)
        local p1Bucket = idx.wordsByP1[p1]
        if type(p1Bucket) == "table" then
            for i = 1, #p1Bucket do
                if scanned >= MAX_AUTOCORRECT_SCAN then break end
                considerWord(p1Bucket[i])
            end
        end
        if bestDist > 1 and type(idx.wordsByLen) == "table" then
            local minLen = math.max(3, #lastWord - maxDist)
            local maxLen = #lastWord + maxDist
            for targetLen = minLen, maxLen do
                local lenBucket = idx.wordsByLen[targetLen]
                if type(lenBucket) == "table" then
                    for i = 1, #lenBucket do
                        if scanned >= MAX_AUTOCORRECT_SCAN then break end
                        considerWord(lenBucket[i])
                    end
                end
                if scanned >= MAX_AUTOCORRECT_SCAN then break end
            end
        end
        for i = 1, #bestWords do
            local w = bestWords[i]
            local boost = (bestDist == 1 and 0.09 or 0.07) + roleBonus(idx.wordRoles, w)
            propose(w, headBeforeWord .. w .. " ", "autocorrect", boost)
        end
    end

    -- 6) Word prefix fallback
    if lastWord ~= "" and #lastWord >= 2 and #proposals < Autocomplete.MAX_PROPOSALS then
        local p1 = string.sub(lastWord, 1, 1)
        local bucket = idx.wordsByP1[p1]
        if type(bucket) == "table" then
            for i = 1, #bucket do
                local cand = bucket[i]
                if string.sub(cand, 1, #lastWord) == lastWord and cand ~= lastWord then
                    propose(cand, headBeforeWord .. cand .. " ", "word", 0.02)
                    if #proposals >= Autocomplete.MAX_PROPOSALS then break end
                end
            end
        end
    end

    -- Score every proposal through the real Parser + Confidence engine!
    local parseOptions = {
        groupParticipants = options.groupParticipants,
        capabilities = options.capabilities,
        context = options.context,
        maxCandidates = 2,
        enableSurfaceRecovery = false,
    }
    for i = 1, #proposals do
        scoreWithParser(proposals[i], parseOptions)
    end

    PC_Util.sort(proposals, compareProposals)

    local output = {}
    local seenLabels = {}
    for i = 1, #proposals do
        if #output >= limit then break end
        local p = proposals[i]
        local lk = string.lower(p.label)
        if not seenLabels[lk] then
            seenLabels[lk] = true
            output[#output + 1] = p
        end
    end
    return output
end

-- Built-in dynamic runtime sources (registered through the same public hook mods use).
Autocomplete.RegisterSource("core.inventory", function(sc)
    if not sc.expectsItemSlot then return end
    local items = type(sc.options.inventoryItems) == "table"
        and sc.options.inventoryItems
        or collectLiveInventoryItems(sc.options.player)
    local lastWord = sc.lastWord
    local headBeforeWord = sc.headBeforeWord
    local editDist = sc.editDist
    for i = 1, #items do
        local itemName = tostring(items[i] or "")
        local itemLower = string.lower(itemName)
        if lastWord == "" then
            sc.propose(itemName, headBeforeWord .. itemLower, "inventory", 0.15)
        elseif string.sub(itemLower, 1, #lastWord) == lastWord then
            sc.propose(itemName, headBeforeWord .. itemLower, "inventory", 0.18)
        elseif string.find(itemLower, lastWord, 1, true) then
            sc.propose(itemName, headBeforeWord .. itemLower, "inventory", 0.14)
        elseif #lastWord >= 3 and type(editDist) == "function" then
            local firstW = string.match(itemLower, "^(%S+)") or itemLower
            local d = editDist(lastWord, firstW, 1)
            if d and d <= 1 then
                sc.propose(itemName, headBeforeWord .. itemLower, "inventory", 0.12)
            end
        end
    end
end, 80)

Autocomplete.RegisterSource("core.participants", function(sc)
    local lastWord = sc.lastWord
    if not (sc.expectsActorSlot or #lastWord >= 2) then return end
    if type(sc.options.groupParticipants) ~= "table" then return end
    local names = extractParticipantNames(sc.options.groupParticipants)
    local headBeforeWord = sc.headBeforeWord
    local editDist = sc.editDist
    for i = 1, #names do
        local name = names[i]
        local nl = string.lower(name)
        if lastWord == "" and sc.expectsActorSlot then
            sc.propose(name, headBeforeWord .. name .. " ", "participant", 0.12)
        elseif lastWord ~= "" and string.sub(nl, 1, #lastWord) == lastWord and nl ~= lastWord then
            sc.propose(name, headBeforeWord .. name, "participant", 0.12)
        elseif #lastWord >= 3 and type(editDist) == "function" then
            local d = editDist(lastWord, nl, 1)
            if d and d == 1 then
                sc.propose(name, headBeforeWord .. name, "participant", 0.10)
            end
        end
    end
end, 70)

return Autocomplete
