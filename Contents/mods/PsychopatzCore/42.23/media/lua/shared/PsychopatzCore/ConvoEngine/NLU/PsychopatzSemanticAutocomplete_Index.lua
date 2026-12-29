-- PsychopatzSemanticAutocomplete_Index: vocabulary index and expected-rule discovery.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Rules = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticPatternMatcher_Rules"
local Semantics = PsychopatzCore.ConvoEngine.NLU
local Registry = Semantics.Registry
local Normalizer = Semantics.Normalizer
local IntentClassifier = Semantics.IntentClassifier
local Autocomplete = Semantics.Autocomplete
local Internal = Autocomplete.Internal
local trim = Internal.Trim

local function compareByLenAscThenText(a, b)
    if #a ~= #b then return #a < #b end
    return a < b
end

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

function Internal.ResetIndex()
    indexState.rev = -1
    indexState.datasetCount = -1
    indexState.topicRev = -1
end

local function addPhrase(phrasesByP2, seenPhrases, raw)
    if type(raw) ~= "string" then return end
    local norm = (Semantics.Normalizer or Normalizer).NormalizePhrase(raw)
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

function Internal.EnsureIndex()
    local reg = Semantics.Registry or Registry
    local normMod = Semantics.Normalizer or Normalizer
    local ic = Semantics.IntentClassifier or IntentClassifier
    local rev = reg.GetRevision and reg.GetRevision() or 0
    local dsCount = ic and ic.DatasetOrder and #ic.DatasetOrder or 0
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

    local patterns = reg.GetPatterns and reg.GetPatterns() or {}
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

    if ic and type(ic.Datasets) == "table" then
        for _, ds in pairs(ic.Datasets) do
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

    local concepts = reg.Concepts or {}
    for _, def in pairs(concepts) do
        if type(def) == "table" and type(def.aliases) == "table" then
            for i = 1, #def.aliases do
                local alias = def.aliases[i]
                if type(alias) == "string" then
                    if string.find(alias, " ", 1, true) then
                        -- Concept aliases are sub-clause building blocks (e.g. "carry any",
                        -- "canned food"), not standalone executable utterances; index their
                        -- words for word completion without polluting standalone phrase chips.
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
                        local norm = normMod.NormalizePhrase(utt)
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
                            local norm = normMod.NormalizePhrase(kw)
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
        PC_Util.sort(bucket)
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

function Internal.NextExpectedRules(pattern, prefixSymbols)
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

function Internal.RuleExpectsItem(rule, pattern)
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

function Internal.RuleExpectsActor(rule)
    if type(rule) ~= "table" then return false end
    local cap = string.lower(tostring(rule.capture or ""))
    return ACTOR_SLOT_NAMES[cap] == true
end
