-- PsychopatzSemanticAutocomplete_Suggest: Autocomplete.Suggest candidate pipeline & scoring.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Semantics = PsychopatzCore.ConvoEngine.NLU
local Registry = Semantics.Registry
local Normalizer = Semantics.Normalizer
local ConceptMatcher = Semantics.ConceptMatcher
local Fuzzy = Semantics.FuzzyMatcher
local Parser = Semantics.Parser
local Confidence = Semantics.Confidence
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

local function scoreWithParser(proposal, parseOptions)
    local parserMod = Semantics.Parser or Parser
    local confMod = Semantics.Confidence or Confidence
    local bundle = parserMod and type(parserMod.ParseCandidates) == "function"
        and parserMod.ParseCandidates(proposal.replacement, parseOptions)
        or nil
    local sel = type(bundle) == "table" and bundle.selected or nil
    local ir = type(sel) == "table" and sel.ir or nil
    local conf = sel and (tonumber(sel.confidence) or 0) or 0
    local band = confMod and type(confMod.Band) == "function"
        and confMod.Band(conf) or "NONE"
    proposal.confidence = conf
    proposal.confidenceBand = band
    proposal.intent = ir and ir.intent or nil
    proposal.speechAct = ir and ir.speechAct or nil
    proposal.action = ir and ir.action or nil
    proposal.patternID = sel and sel.patternID or nil
    proposal.rankScore = conf + (proposal.priorBoost or 0)
    return proposal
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

    local prefixTrimmed = trim(headBeforeWord)
    local expectsItemSlot = false
    local expectsActorSlot = false
    local itemFocus = "either"
    local trailingQtyToken = nil

    local function stripTrailingQuantityPrefix(text)
        local t = trim(text)
        if t == "" then return "", nil end
        local beforeNum, numTok = string.match(t, "^(.-)%s+(%d+)$")
        if beforeNum and numTok then
            return trim(beforeNum), numTok
        end
        local en = PsychopatzCore and PsychopatzCore.ConvoEngine
            and PsychopatzCore.ConvoEngine.Semantics
            and PsychopatzCore.ConvoEngine.Semantics.EnglishNLP or nil
        local numWords = en and en.Pack and en.Pack.numberWords or nil
        local beforeW, lastW = string.match(t, "^(.-)%s+(%a+)$")
        if beforeW and lastW then
            local lw = string.lower(lastW)
            local isQuant = (type(numWords) == "table" and numWords[lw] ~= nil)
                or lw == "a" or lw == "an" or lw == "some" or lw == "few"
                or lw == "several" or lw == "couple" or lw == "half" or lw == "all"
                or lw == "extra" or lw == "more"
            if isQuant then
                local stripped = trim(beforeW)
                -- Handle "a couple of", "a few", "some of"
                local beforeOf = string.match(stripped, "^(.-)%s+of$")
                if beforeOf then stripped = trim(beforeOf) end
                local beforeA = string.match(stripped, "^(.-)%s+a$")
                if beforeA and (lw == "couple" or lw == "few") then stripped = trim(beforeA) end
                return stripped, lw
            end
        end
        return t, nil
    end

    local function inferItemFocusAndSlot(prefixRaw)
        local pl = string.lower(trim(prefixRaw))
        if pl == "" then return "either", false end
        local pClean = string.gsub(pl, "'", "")
        -- Asking / buying / requesting from NPC -> prefer NPC inventory/stock
        if string.find(pClean, "do you have", 1, true)
            or string.find(pClean, "got any", 1, true)
            or string.find(pClean, "have any", 1, true)
            or string.find(pClean, "what do you have", 1, true)
            or string.find(pClean, "show me", 1, true)
            or string.find(pClean, "can i get", 1, true)
            or string.find(pClean, "looking for", 1, true)
            or string.find(pClean, "want to buy", 1, true)
            or string.find(pClean, "sell me", 1, true)
            or string.match(pClean, "^buy%s*")
            or string.match(pClean, "^got%s+")
        then
            return "npc", true
        end
        -- Giving / gifting / offering / selling to NPC -> prefer player inventory
        if string.find(pClean, "heres", 1, true)
            or string.find(pClean, "here is", 1, true)
            or string.find(pClean, "here are", 1, true)
            or string.find(pClean, "here have", 1, true)
            or string.find(pClean, "here, have", 1, true)
            or string.find(pClean, "have some", 1, true)
            or string.find(pClean, "take this", 1, true)
            or string.find(pClean, "give you", 1, true)
            or string.find(pClean, "peace offering", 1, true)
            or string.find(pClean, "want my", 1, true)
            or string.find(pClean, "you might need", 1, true)
            or string.find(pClean, "for you", 1, true)
            or string.find(pClean, "are you buying", 1, true)
            or string.find(pClean, "do you buy", 1, true)
            or string.find(pClean, "will you buy", 1, true)
            or string.find(pClean, "want to sell", 1, true)
            or string.match(pClean, "^give%s*")
            or string.match(pClean, "^gift%s*")
            or string.match(pClean, "^take%s+")
            or string.match(pClean, "^offer%s*")
            or string.match(pClean, "^hand%s+")
            or string.match(pClean, "^pass%s+")
            or string.match(pClean, "^share%s+")
            or string.match(pClean, "^sell%s+")
        then
            return "player", true
        end
        return "either", false
    end

    local effectivePrefix = prefixTrimmed
    if prefixTrimmed ~= "" then
        local stripped, qtyTok = stripTrailingQuantityPrefix(prefixTrimmed)
        if qtyTok and stripped ~= "" then
            effectivePrefix = stripped
            trailingQtyToken = qtyTok
        end
        local inferredFocus, inferredItemSlot = inferItemFocusAndSlot(effectivePrefix)
        itemFocus = inferredFocus
        if inferredItemSlot then
            expectsItemSlot = true
        end
    end

    if effectivePrefix ~= "" then
        local preNorm = normMod.Normalize(effectivePrefix, options)
        local preSyms = cmMod.Build(preNorm, { enableFuzzy = false })
        local candPats = reg.GetCandidatePatterns
            and reg.GetCandidatePatterns(preSyms, preNorm)
            or reg.GetPatterns()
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
            return matched
        end
        if collectNextRules(preSyms, candPats) == 0 and options.enableFuzzy ~= false then
            local fuzzySyms = cmMod.Build(preNorm, { enableFuzzy = true })
            local fuzzyPats = reg.GetCandidatePatterns
                and reg.GetCandidatePatterns(fuzzySyms, preNorm)
                or reg.GetPatterns()
            collectNextRules(fuzzySyms, fuzzyPats)
        end
    end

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
        local editDist = fuzzyMod and fuzzyMod.EditDistance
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

    local sourceCtx = {
        raw = raw,
        trimmed = trimmed,
        lowerTrimmed = lowerTrimmed,
        headBeforeWord = headBeforeWord,
        lastWord = lastWord,
        expectsItemSlot = expectsItemSlot,
        expectsActorSlot = expectsActorSlot,
        itemFocus = itemFocus,
        quantityPrefix = trailingQtyToken,
        options = options,
        propose = propose,
        editDist = fuzzyMod and fuzzyMod.EditDistance or nil,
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

    if lastWord ~= "" and #lastWord >= 3 and not idx.knownWords[lastWord]
        and fuzzyMod and type(fuzzyMod.EditDistance) == "function"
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
            local d = fuzzyMod.EditDistance(lastWord, cand, maxDist)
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
