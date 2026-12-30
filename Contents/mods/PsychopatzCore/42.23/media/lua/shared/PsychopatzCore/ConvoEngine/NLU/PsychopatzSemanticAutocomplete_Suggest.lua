-- PsychopatzSemanticAutocomplete_Suggest: capability/channel-gated Autocomplete.Suggest
-- with prefix-first autocorrect, shared Quantity stripping, and fast pre-indexed scoring.
-- Kahlua2-safe Lua 5.1; <= 315 LOC (scoring/gating helpers in _Scoring.lua).
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Quantity = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticQuantity"
require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticAutocomplete_Scoring"

local Semantics = PsychopatzCore.ConvoEngine.NLU
local Registry = Semantics.Registry
local Normalizer = Semantics.Normalizer
local ConceptMatcher = Semantics.ConceptMatcher
local Fuzzy = Semantics.FuzzyMatcher
local Autocomplete = Semantics.Autocomplete
local Internal = Autocomplete.Internal

local trim = Internal.Trim
local ensureIndex = Internal.EnsureIndex
local nextExpectedRules = Internal.NextExpectedRules
local ruleExpectsItem = Internal.RuleExpectsItem
local ruleExpectsActor = Internal.RuleExpectsActor

local MAX_AUTOCORRECT_SCAN = 384

local function compareProposals(a, b)
    if math.abs((a.rankScore or 0) - (b.rankScore or 0)) > 0.001 then
        return (a.rankScore or 0) > (b.rankScore or 0)
    end
    if (a.confidence or 0) ~= (b.confidence or 0) then
        return (a.confidence or 0) > (b.confidence or 0)
    end
    return tostring(a.label) < tostring(b.label)
end

local function isPatternAllowed(pat, gatingEnabled, capSet, medium)
    if not gatingEnabled or type(pat) ~= "table" then return true end
    local req = pat.capabilitiesRequired or pat.capabilityRequired
    local meta = {
        capabilitiesRequired = type(req) == "string" and { string.lower(req) } or req,
        modes = pat.modes,
    }
    return Internal.IsAllowedByGate(meta, true, capSet, medium)
end

function Autocomplete.Suggest(rawText, options)
    options = type(options) == "table" and options or {}
    local raw = tostring(rawText or "")
    local trimmed = trim(raw)
    if trimmed == "" then return {} end

    local reg = Semantics.Registry or Registry
    local normMod = Semantics.Normalizer or Normalizer
    local cmMod = Semantics.ConceptMatcher or ConceptMatcher
    local fuzzyMod = Semantics.FuzzyMatcher or Fuzzy
    local limit = math.max(1, math.min(Autocomplete.MAX_LIMIT, math.floor(tonumber(options.limit) or Autocomplete.DEFAULT_LIMIT)))
    local idx = ensureIndex()
    local lowerTrimmed = string.lower(trimmed)
    local endsWithSpace = string.sub(raw, -1) == " "

    local gatingEnabled, capSet, medium = Internal.ResolveGateContext(options)
    local hasGrievance = Internal.HasUnresolvedGrievance(options)

    local headBeforeWord, lastWord = "", ""
    if endsWithSpace then
        headBeforeWord, lastWord = raw, ""
    else
        local h, w = string.match(raw, "^(.-)(%S+)$")
        headBeforeWord, lastWord = h or "", string.lower(w or "")
    end

    local proposals, seenReplacements = {}, {}
    local function propose(label, replacement, kind, priorBoost, meta)
        if #proposals >= Autocomplete.MAX_PROPOSALS then return end
        local cleanRep = trim(replacement)
        local key = string.lower(cleanRep)
        local allowExact = type(meta) == "table" and meta.allowExact == true
            and (meta.fullType ~= nil or meta.iconFullType ~= nil)
        if key == "" or (key == lowerTrimmed and not allowExact) then return end
        local dedupeKey = (type(meta) == "table" and meta.fullType) and (key .. "|" .. tostring(meta.fullType)) or key
        if seenReplacements[dedupeKey] then return end
        local effectiveMeta = meta or (idx.phraseMeta and idx.phraseMeta[normMod.NormalizePhrase(cleanRep)]) or nil
        if not Internal.IsAllowedByGate(effectiveMeta, gatingEnabled, capSet, medium) then return end
        local entry = {
            label = tostring(label), replacement = tostring(replacement),
            kind = kind, priorBoost = priorBoost or 0, _meta = effectiveMeta,
        }
        if type(meta) == "table" then
            if meta.fullType ~= nil then entry.fullType = tostring(meta.fullType) end
            if meta.iconFullType ~= nil then entry.iconFullType = tostring(meta.iconFullType) end
            if meta.iconPath ~= nil then entry.iconPath = tostring(meta.iconPath) end
            if meta.category ~= nil and meta.category ~= "" then entry.category = tostring(meta.category) end
            if meta.subcategory ~= nil and meta.subcategory ~= "" then entry.subcategory = tostring(meta.subcategory) end
            if meta.sourceModId ~= nil and meta.sourceModId ~= "" then entry.sourceModId = tostring(meta.sourceModId) end
            if meta.sourceModName ~= nil and meta.sourceModName ~= "" then entry.sourceModName = tostring(meta.sourceModName) end
            if meta.isModded == true then entry.isModded = true end
            if meta.price ~= nil then entry.price = tonumber(meta.price) end
            if meta.qty ~= nil then entry.qty = tonumber(meta.qty) end
            if meta.matchKind ~= nil then entry.matchKind = tostring(meta.matchKind) end
        end
        if not Internal.ApplyGrievanceBias(entry, effectiveMeta, hasGrievance) then return end
        seenReplacements[dedupeKey] = true
        proposals[#proposals + 1] = entry
    end

    local prefixTrimmed = trim(headBeforeWord)
    local expectsItemSlot, expectsActorSlot = false, false
    local itemFocus, trailingQtyToken = "either", nil
    local effectivePrefix = prefixTrimmed
    if prefixTrimmed ~= "" then
        local stripped, qtyTok = Quantity.StripTrailingPrefix(prefixTrimmed)
        if qtyTok and stripped ~= "" then
            effectivePrefix, trailingQtyToken = stripped, qtyTok
        end
        local inferredFocus, inferredItemSlot = Internal.InferItemFocusAndSlot(effectivePrefix)
        itemFocus = inferredFocus
        if inferredItemSlot then expectsItemSlot = true end
    end

    if effectivePrefix ~= "" then
        local preNorm = normMod.Normalize(effectivePrefix, options)
        local preSyms = cmMod.Build(preNorm, { enableFuzzy = false })
        local candPats = reg.GetCandidatePatterns and reg.GetCandidatePatterns(preSyms, preNorm) or reg.GetPatterns()
        local function collectNextRules(syms, pats)
            local matched = 0
            for i = 1, #pats do
                local pat = pats[i]
                if isPatternAllowed(pat, gatingEnabled, capSet, medium) then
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
                                local cDef = reg.GetConcept and reg.GetConcept(nextRule.id) or nil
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
            end
            return matched
        end
        if collectNextRules(preSyms, candPats) == 0 and options.enableFuzzy ~= false then
            local fuzzySyms = cmMod.Build(preNorm, { enableFuzzy = true })
            local fuzzyPats = reg.GetCandidatePatterns and reg.GetCandidatePatterns(fuzzySyms, preNorm) or reg.GetPatterns()
            collectNextRules(fuzzySyms, fuzzyPats)
        end
    end

    local combinedSuggestions = {}
    if type(options.activeSuggestions) == "table" then
        for i = 1, #options.activeSuggestions do combinedSuggestions[#combinedSuggestions + 1] = options.activeSuggestions[i] end
    end
    local tr = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.TopicRegistry or nil
    if tr and type(tr.BuildSuggestions) == "function" and type(options.context) == "table" then
        local okTR, trRows = pcall(tr.BuildSuggestions, options.context, { owner = options.owner })
        if okTR and type(trRows) == "table" then
            for i = 1, #trRows do combinedSuggestions[#combinedSuggestions + 1] = trRows[i] end
        end
    end

    if #combinedSuggestions > 0 then
        local editDist = fuzzyMod and fuzzyMod.EditDistance
        local probeClean, lastClean = string.gsub(lowerTrimmed, "'", ""), string.gsub(lastWord, "'", "")
        for i = 1, #combinedSuggestions do
            local entry = combinedSuggestions[i]
            local utterance = trim(type(entry) == "table" and tostring(entry.utterance or entry.spokenText or "") or tostring(entry or ""))
            local kind = (type(entry) == "table" and entry.kind == "node") and "node" or "suggestion"
            local baseBoost = (type(entry) == "table" and tonumber(entry.boost)) or 0.35
            local kws = type(entry) == "table" and entry.keywords or nil
            local entryMeta = type(entry) == "table" and {
                intent = entry.intent, speechAct = entry.speechAct, action = entry.action,
                topic = entry.topic, capabilitiesRequired = entry.capabilitiesRequired,
                modes = entry.modes, confidence = 0.90,
            } or nil
            if utterance ~= "" then
                local ul = string.lower(utterance)
                local ulClean = string.gsub(ul, "'", "")
                if ul ~= lowerTrimmed and ulClean ~= probeClean then
                    local kwMatched = false
                    if type(kws) == "table" and #lastClean >= 2 then
                        for k = 1, #kws do
                            local kw = string.lower(tostring(kws[k] or ""))
                            if kw ~= "" and string.sub(kw, 1, #lastClean) == lastClean then kwMatched = true; break end
                        end
                    end
                    if string.sub(ul, 1, #lowerTrimmed) == lowerTrimmed
                        or (#probeClean >= 2 and string.sub(ulClean, 1, #probeClean) == probeClean)
                    then
                        propose(utterance, utterance, kind, baseBoost, entryMeta)
                    elseif kwMatched then
                        propose(utterance, utterance, kind, baseBoost - 0.02, entryMeta)
                    elseif #lastClean >= 2 then
                        local matched = false
                        for w in string.gmatch(ulClean, "[%a%-]+") do
                            if string.sub(w, 1, #lastClean) == lastClean then matched = true; break
                            elseif #lastClean >= 3 and type(editDist) == "function" then
                                local maxDist = (#lastClean >= 5 and #w >= 5) and 2 or 1
                                if math.abs(#w - #lastClean) <= maxDist then
                                    local d = editDist(lastClean, w, maxDist)
                                    if d and d <= maxDist then matched = true; break end
                                end
                            end
                        end
                        if matched then propose(utterance, utterance, kind, baseBoost - 0.07, entryMeta) end
                    end
                end
            end
        end
    end

    local sourceCtx = {
        raw = raw, trimmed = trimmed, lowerTrimmed = lowerTrimmed,
        headBeforeWord = headBeforeWord, lastWord = lastWord,
        expectsItemSlot = expectsItemSlot, expectsActorSlot = expectsActorSlot,
        itemFocus = itemFocus, quantityPrefix = trailingQtyToken,
        options = options, propose = propose, editDist = fuzzyMod and fuzzyMod.EditDistance or nil,
        capabilities = capSet, medium = medium,
    }
    for i = 1, #Autocomplete.SourceOrder do
        local rec = Autocomplete.Sources[Autocomplete.SourceOrder[i]]
        if rec and type(rec.fn) == "function" then pcall(rec.fn, sourceCtx) end
    end

    local activeRole = type(options.context) == "table" and tostring(options.context.role or "") or ""
    local function roleBonus(map, key)
        if activeRole == "" or type(map) ~= "table" then return 0 end
        local allowed = map[string.lower(tostring(key or ""))]
        if type(allowed) ~= "table" then return 0 end
        return allowed[activeRole] and 0.03 or -0.01
    end

    if #lowerTrimmed >= 2 then
        local bucket = idx.phrasesByP2[string.sub(lowerTrimmed, 1, 2)]
        if type(bucket) == "table" then
            local probe = endsWithSpace and (lowerTrimmed .. " ") or lowerTrimmed
            for i = 1, #bucket do
                local phrase = bucket[i]
                if string.sub(phrase, 1, #probe) == probe and phrase ~= lowerTrimmed then
                    local pMeta = idx.phraseMeta and idx.phraseMeta[phrase] or nil
                    if Internal.IsAllowedByGate(pMeta, gatingEnabled, capSet, medium) then
                        propose(phrase, phrase, "phrase", 0.05 + roleBonus(idx.phraseRoles, phrase), pMeta)
                        if #proposals >= Autocomplete.MAX_PROPOSALS then break end
                    end
                end
            end
        end
    end

    -- Prefix-first word completion: scan wordsByP1 BEFORE edit-distance autocorrect
    -- so valid prefixes ("sor" -> "sorry", "hag" -> "haggle", "fol" -> "follow") NEVER trigger ~for/~hug/~fog spam.
    local prefixWordHits = 0
    if lastWord ~= "" and #lastWord >= 2 then
        local p1Bucket = idx.wordsByP1[string.sub(lastWord, 1, 1)]
        if type(p1Bucket) == "table" then
            for i = 1, #p1Bucket do
                local cand = p1Bucket[i]
                if string.sub(cand, 1, #lastWord) == lastWord and cand ~= lastWord then
                    local wMeta = idx.wordMeta and idx.wordMeta[cand] or nil
                    if Internal.IsAllowedByGate(wMeta, gatingEnabled, capSet, medium) then
                        prefixWordHits = prefixWordHits + 1
                        if #proposals < Autocomplete.MAX_PROPOSALS then
                            propose(cand, headBeforeWord .. cand .. " ", "word", 0.04 + roleBonus(idx.wordRoles, cand), wMeta)
                        end
                    end
                end
            end
        end
    end

    -- Autocorrect runs ONLY when wordsByP1 had ZERO allowed prefix hits.
    if prefixWordHits == 0 and lastWord ~= "" and #lastWord >= 3 and not idx.knownWords[lastWord]
        and fuzzyMod and type(fuzzyMod.EditDistance) == "function"
    then
        local maxDist = (#lastWord >= 7) and 2 or 1
        local bestDist, bestWords, seenBest, scanned = maxDist + 1, {}, {}, 0
        local function considerWord(cand)
            if not cand or seenBest[cand] then return end
            if math.abs(#cand - #lastWord) > maxDist then return end
            local wMeta = idx.wordMeta and idx.wordMeta[cand] or nil
            if not Internal.IsAllowedByGate(wMeta, gatingEnabled, capSet, medium) then return end
            scanned = scanned + 1
            local d = fuzzyMod.EditDistance(lastWord, cand, maxDist)
            if not d then return end
            if d < bestDist then
                bestDist, bestWords, seenBest = d, { cand }, { [cand] = true }
            elseif d == bestDist and #bestWords < 3 then
                bestWords[#bestWords + 1] = cand; seenBest[cand] = true
            end
        end
        local p1Bucket = idx.wordsByP1[string.sub(lastWord, 1, 1)]
        if type(p1Bucket) == "table" then
            for i = 1, #p1Bucket do
                if scanned >= MAX_AUTOCORRECT_SCAN then break end
                considerWord(p1Bucket[i])
            end
        end
        if bestDist > 1 and type(idx.wordsByLen) == "table" then
            for targetLen = math.max(3, #lastWord - maxDist), #lastWord + maxDist do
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
            propose(w, headBeforeWord .. w .. " ", "autocorrect", (bestDist == 1 and 0.09 or 0.07) + roleBonus(idx.wordRoles, w))
        end
    end

    local parseOptions = {
        groupParticipants = options.groupParticipants, capabilities = capSet or options.capabilities,
        context = options.context, maxCandidates = 2, enableSurfaceRecovery = false,
    }
    local stats = { parserCalls = 0, fastIndexed = 0, total = #proposals }
    for i = 1, #proposals do
        Internal.ScoreProposalFast(proposals[i], idx, parseOptions, stats)
    end
    Autocomplete._lastStats = stats

    PC_Util.sort(proposals, compareProposals)
    local output, seenLabels = {}, {}
    for i = 1, #proposals do
        if #output >= limit then break end
        local p = proposals[i]
        local lk = string.lower(p.label) .. "|" .. tostring(p.fullType or "")
        if not seenLabels[lk] then
            seenLabels[lk] = true
            p._meta = nil
            output[#output + 1] = p
        end
    end
    return output
end
