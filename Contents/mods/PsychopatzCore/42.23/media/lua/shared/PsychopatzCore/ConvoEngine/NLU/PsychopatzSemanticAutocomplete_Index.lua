-- PsychopatzSemanticAutocomplete_Index: capability-aware phrase/word index
-- with pre-indexed phraseMeta (intent/action/topic/capabilitiesRequired/modes)
-- and wordMeta for O(1) pre-proposal gating and fast keystroke scoring.
-- Kahlua2-safe Lua 5.1; <= 345 LOC.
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
local PHYSICAL_COMPANION_ACTIONS = {
    FOLLOW = true, STAY = true, WAIT_AT = true, GUARD = true, CAMP = true,
    FETCH = true, STORE = true, DROP = true, SIT = true, STAND = true,
    POSTURE = true, INTERACT = true, EQUIP = true, SCAVENGE = true,
    HAUL_CORPSES = true, OPEN_INVENTORY = true, BOARD_VEHICLE = true,
    EXIT_VEHICLE = true, RETREAT = true, CARRY_ALLY = true, ATTACK = true,
    HOLD_FIRE = true, DEPOSIT_STORAGE = true, DEPOSIT_STORAGE_RETURN = true,
    MOVE_TO = true, FLANK = true, COVER_ME = true, STEALTH = true,
    OFFER_MEDICAL_AID = true, HEAL = true, EAT = true, DRINK = true, SLEEP = true,
}

local indexState = {
    rev = -1, datasetCount = -1, topicRev = -1,
    phrasesByP2 = {}, wordsByP1 = {}, wordsByLen = {},
    knownWords = {}, wordRoles = {}, phraseRoles = {},
    phraseMeta = {}, wordMeta = {},
}

function Internal.ResetIndex()
    indexState.rev = -1
    indexState.datasetCount = -1
    indexState.topicRev = -1
end

local function normalizeList(raw)
    if type(raw) == "string" and raw ~= "" then return { string.lower(raw) } end
    if type(raw) ~= "table" or #raw == 0 then return nil end
    local out = {}
    for i = 1, #raw do
        if type(raw[i]) == "string" and raw[i] ~= "" then out[#out + 1] = string.lower(raw[i]) end
    end
    return #out > 0 and out or nil
end

local function mergeMeta(map, key, meta)
    if not key or key == "" or type(meta) ~= "table" then return end
    local existing = map[key]
    if not existing then
        map[key] = {
            intent = meta.intent, speechAct = meta.speechAct, action = meta.action,
            topic = meta.topic, owner = meta.owner, confidence = meta.confidence,
            capabilitiesRequired = meta.capabilitiesRequired, modes = meta.modes,
        }
        return
    end
    -- If ANY source of this phrase/word is unrestricted, widen to unrestricted.
    if existing.capabilitiesRequired ~= nil and meta.capabilitiesRequired == nil then
        existing.capabilitiesRequired = nil
    end
    if existing.modes ~= nil and meta.modes == nil then
        existing.modes = nil
    end
    if not existing.intent and meta.intent then existing.intent = meta.intent end
    if not existing.speechAct and meta.speechAct then existing.speechAct = meta.speechAct end
    if not existing.action and meta.action then existing.action = meta.action end
    if not existing.topic and meta.topic then existing.topic = meta.topic end
    if (tonumber(meta.confidence) or 0) > (tonumber(existing.confidence) or 0) then
        existing.confidence = meta.confidence
    end
end

local function addPhrase(phrasesByP2, seenPhrases, phraseMeta, raw, meta)
    if type(raw) ~= "string" then return nil end
    local norm = (Semantics.Normalizer or Normalizer).NormalizePhrase(raw)
    if #norm < 3 or #norm > 48 then return nil end
    if meta then mergeMeta(phraseMeta, norm, meta) end
    if seenPhrases[norm] then return norm end
    seenPhrases[norm] = true
    local p2 = string.sub(norm, 1, 2)
    local bucket = phrasesByP2[p2]
    if not bucket then bucket = {}; phrasesByP2[p2] = bucket end
    if #bucket < 256 then bucket[#bucket + 1] = norm end
    return norm
end

local function addWord(wordsByP1, wordsByLen, knownWords, wordMeta, raw, meta)
    if type(raw) ~= "string" then return end
    local w = string.lower(trim(raw))
    if #w < 2 or #w > 24 then return end
    if not string.match(w, "^[%a][%a'%-]*$") then return end
    if meta then
        mergeMeta(wordMeta, w, { capabilitiesRequired = meta.capabilitiesRequired, modes = meta.modes })
    elseif wordMeta[w] then
        wordMeta[w].capabilitiesRequired = nil
        wordMeta[w].modes = nil
    end
    if knownWords[w] then return end
    knownWords[w] = true
    local p1 = string.sub(w, 1, 1)
    local bucket = wordsByP1[p1]
    if not bucket then bucket = {}; wordsByP1[p1] = bucket end
    if #bucket < 512 then bucket[#bucket + 1] = w end
    if wordsByLen then
        local wLen = #w
        local lenBucket = wordsByLen[wLen]
        if not lenBucket then lenBucket = {}; wordsByLen[wLen] = lenBucket end
        if #lenBucket < 512 then lenBucket[#lenBucket + 1] = w end
    end
end

local function inferMetaFromEmit(emit, explicitCaps, explicitModes, owner, conf)
    emit = type(emit) == "table" and emit or {}
    local caps = normalizeList(explicitCaps)
    local modes = normalizeList(explicitModes)
    local act = emit.action and string.upper(tostring(emit.action)) or nil
    if not caps and act and PHYSICAL_COMPANION_ACTIONS[act] then
        caps = { "hoomans.companion_orders" }
        modes = modes or { "in_person" }
    end
    return {
        intent = emit.intent, speechAct = emit.speechAct or emit.intent,
        action = act, topic = emit.topic, owner = owner,
        confidence = tonumber(conf) or 0.88,
        capabilitiesRequired = caps, modes = modes,
    }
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

    local phrasesByP2, wordsByP1, wordsByLen = {}, {}, {}
    local knownWords, wordRoles, phraseRoles = {}, {}, {}
    local phraseMeta, wordMeta, seenPhrases = {}, {}, {}

    local patterns = reg.GetPatterns and reg.GetPatterns() or {}
    for i = 1, #patterns do
        local pat = patterns[i]
        if type(pat) == "table" and type(pat.match) == "table" then
            local pMeta = inferMetaFromEmit(
                pat.emit or pat.output,
                pat.capabilitiesRequired or pat.capabilityRequired,
                pat.modes, pat.owner, pat.confidence
            )
            local allLit, parts = true, {}
            for j = 1, #pat.match do
                local r = Rules.normalizeRule(pat.match[j])
                if r and r.kind == "literal" and r.optional ~= true and r.capture == nil and r.value then
                    parts[#parts + 1] = r.value
                else
                    allLit = false
                    if r and r.kind == "literal" and r.value then
                        addWord(wordsByP1, wordsByLen, knownWords, wordMeta, r.value, pMeta)
                    end
                end
            end
            if allLit and #parts > 0 then
                addPhrase(phrasesByP2, seenPhrases, phraseMeta, table.concat(parts, " "), pMeta)
                for j = 1, #parts do addWord(wordsByP1, wordsByLen, knownWords, wordMeta, parts[j], pMeta) end
            end
        end
    end

    if ic and type(ic.Datasets) == "table" then
        for _, ds in pairs(ic.Datasets) do
            if type(ds) == "table" and type(ds.exact) == "table" then
                for phrase, intentKey in pairs(ds.exact) do
                    local spec = type(ds.intents) == "table" and ds.intents[intentKey] or nil
                    local dMeta = inferMetaFromEmit(
                        spec,
                        (spec and spec.capabilitiesRequired) or ds.capabilitiesRequired,
                        (spec and spec.modes) or ds.modes,
                        (spec and spec.owner) or ds.owner,
                        0.88
                    )
                    addPhrase(phrasesByP2, seenPhrases, phraseMeta, phrase, dMeta)
                    for w in string.gmatch(phrase, "%S+") do
                        addWord(wordsByP1, wordsByLen, knownWords, wordMeta, w, dMeta)
                    end
                end
            end
        end
    end

    local concepts = reg.Concepts or {}
    for _, def in pairs(concepts) do
        if type(def) == "table" and type(def.aliases) == "table" then
            local cMeta = { capabilitiesRequired = normalizeList(def.capabilitiesRequired), modes = normalizeList(def.modes) }
            for i = 1, #def.aliases do
                local alias = def.aliases[i]
                if type(alias) == "string" then
                    if string.find(alias, " ", 1, true) then
                        for w in string.gmatch(alias, "%S+") do addWord(wordsByP1, wordsByLen, knownWords, wordMeta, w, cMeta) end
                    else
                        addWord(wordsByP1, wordsByLen, knownWords, wordMeta, alias, cMeta)
                    end
                end
            end
        end
    end

    if tr and type(tr.Topics) == "table" then
        local function tagRoles(map, key, roles)
            if type(roles) ~= "table" or not key or key == "" then return end
            local hasAny = false
            for _ in pairs(roles) do hasAny = true; break end
            if not hasAny then return end
            local bucket = map[key]
            if not bucket then bucket = {}; map[key] = bucket end
            for r, on in pairs(roles) do if on then bucket[tostring(r)] = true end end
        end
        for topicKey, rec in pairs(tr.Topics) do
            if type(rec) == "table" and rec.suggest ~= false then
                local roles = rec.roles
                local tMeta = {
                    intent = rec.intent or "QUESTION", speechAct = rec.speechAct or rec.intent or "QUESTION",
                    action = rec.action, topic = rec.topic or topicKey, owner = rec.owner, confidence = 0.88,
                    capabilitiesRequired = normalizeList(rec.capabilitiesRequired or rec.capabilityRequired),
                    modes = normalizeList(rec.modes),
                }
                for _, utt in ipairs(rec.utterances or {}) do
                    if type(utt) == "string" then
                        local norm = addPhrase(phrasesByP2, seenPhrases, phraseMeta, utt, tMeta)
                        if norm then tagRoles(phraseRoles, norm, roles) end
                        for w in string.gmatch(utt, "%S+") do
                            addWord(wordsByP1, wordsByLen, knownWords, wordMeta, w, tMeta)
                            local wl = string.lower(trim(w))
                            if wl ~= "" then tagRoles(wordRoles, wl, roles) end
                        end
                    end
                end
                for _, kw in ipairs(rec.keywords or {}) do
                    if type(kw) == "string" then
                        if string.find(kw, " ", 1, true) then
                            local norm = addPhrase(phrasesByP2, seenPhrases, phraseMeta, kw, tMeta)
                            if norm then tagRoles(phraseRoles, norm, roles) end
                            for w in string.gmatch(kw, "%S+") do
                                addWord(wordsByP1, wordsByLen, knownWords, wordMeta, w, tMeta)
                                local wl = string.lower(trim(w))
                                if wl ~= "" then tagRoles(wordRoles, wl, roles) end
                            end
                        else
                            addWord(wordsByP1, wordsByLen, knownWords, wordMeta, kw, tMeta)
                            local kl = string.lower(trim(kw))
                            if kl ~= "" then tagRoles(wordRoles, kl, roles) end
                        end
                    end
                end
            end
        end
    end

    for _, bucket in pairs(phrasesByP2) do PC_Util.sort(bucket, compareByLenAscThenText) end
    for _, bucket in pairs(wordsByP1) do PC_Util.sort(bucket, compareByLenAscThenText) end
    for _, bucket in pairs(wordsByLen) do PC_Util.sort(bucket) end

    indexState.rev, indexState.datasetCount, indexState.topicRev = rev, dsCount, topicRev
    indexState.phrasesByP2, indexState.wordsByP1, indexState.wordsByLen = phrasesByP2, wordsByP1, wordsByLen
    indexState.knownWords, indexState.wordRoles, indexState.phraseRoles = knownWords, wordRoles, phraseRoles
    indexState.phraseMeta, indexState.wordMeta = phraseMeta, wordMeta
    return indexState
end

function Internal.NextExpectedRules(pattern, prefixSymbols)
    local rawRules = type(pattern) == "table" and pattern.match or nil
    if type(rawRules) ~= "table" or #rawRules == 0 then return nil end
    local rIdx, sIdx, activePhraseRule = 1, 1, nil
    while sIdx <= #prefixSymbols and rIdx <= #rawRules do
        local rule = Rules.normalizeRule(rawRules[rIdx])
        if not rule then return nil end
        if rule.kind == "any_phrase" then
            local maxT = tonumber(rule.maxTokens) or 4
            if (#prefixSymbols - sIdx + 1) < maxT then
                activePhraseRule = rule; sIdx = #prefixSymbols + 1; break
            else
                sIdx = sIdx + maxT; rIdx = rIdx + 1
            end
        elseif Rules.matchesRule(rule, prefixSymbols[sIdx]) then
            rIdx, sIdx = rIdx + 1, sIdx + 1
        elseif rule.optional == true then
            rIdx = rIdx + 1
        else
            return nil
        end
    end
    if sIdx <= #prefixSymbols then return nil end
    local out = {}
    if activePhraseRule then out[1] = activePhraseRule; return out end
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
    if ITEM_SLOT_NAMES[string.lower(tostring(rule.capture or ""))] then return true end
    local emit = type(pattern) == "table" and (pattern.emit or pattern.output) or nil
    local act = type(emit) == "table" and string.upper(tostring(emit.action or "")) or ""
    return (rule.kind == "any_phrase" or rule.kind == "any_concept" or rule.kind == "any") and ITEM_ACTIONS[act] == true
end

function Internal.RuleExpectsActor(rule)
    return type(rule) == "table" and ACTOR_SLOT_NAMES[string.lower(tostring(rule.capture or ""))] == true
end
