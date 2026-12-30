-- Tier-3 Dataset-Backed Intent Classifier (O(1) exact + TF-IDF char-3gram cosine).
-- Pure Lua 5.1 / Kahlua2-safe; zero external dependencies.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
local IR = Semantics.IR or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticIR"
local VerbFrame = Semantics.VerbFrameParser or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticVerbFrameParser"
local Classifier = Semantics.IntentClassifier or {}
Semantics.IntentClassifier = Classifier
require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticIntentClassifier_Slots"

Classifier.VERSION = 1
Classifier.DEFAULT_MIN_SCORE = 0.50
Classifier.DEFAULT_MIN_MARGIN = 0.10
Classifier.DEFAULT_MIN_RATIO = 1.42
Classifier.EXACT_PHRASE_SCORE = 0.88

Classifier.Datasets = Classifier.Datasets or {}
Classifier.DatasetOrder = Classifier.DatasetOrder or {}

local function trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function normalizePhrase(text)
    local s = string.lower(tostring(text or ""))
    s = string.gsub(s, "['’`]", "")
    s = string.gsub(s, "[^%w%s]", " ")
    s = string.gsub(s, "%s+", " ")
    return trim(s)
end

-- Normalize with Normalizer when available so contractions ("who's" -> "who is",
-- "gonna" -> "going to") match exact dataset keys 1:1 with runtime queries.
local function normalizeForDataset(text)
    local norm = Semantics.Normalizer
    if type(norm) == "table" and type(norm.Normalize) == "function" then
        local okN, res = pcall(norm.Normalize, tostring(text or ""))
        if okN and type(res) == "table" and type(res.normalizedText) == "string" and res.normalizedText ~= "" then
            return normalizePhrase(res.normalizedText)
        end
    end
    return normalizePhrase(text)
end

-- Extract token unigrams + token bigrams + padded character 3-grams.
-- Must match tools/compile_intent_dataset.py feature extraction exactly.
local function extractFeatures(normText)
    local counts = {}
    if not normText or normText == "" then return counts end
    local words = {}
    for w in string.gmatch(normText, "%S+") do
        words[#words + 1] = w
        local tk = "w:" .. w
        counts[tk] = (counts[tk] or 0) + 1
        -- Character 3-grams over word boundary "^word$"
        local padded = "^" .. w .. "$"
        local len = #padded
        if len >= 3 then
            for i = 1, len - 2 do
                local g = "g:" .. string.sub(padded, i, i + 2)
                counts[g] = (counts[g] or 0) + 1
            end
        end
    end
    for i = 1, #words - 1 do
        local bk = "b:" .. words[i] .. "_" .. words[i + 1]
        counts[bk] = (counts[bk] or 0) + 1
    end
    return counts
end

-- Compiles a compact raw phrase dataset ({ packID, intents = { { id, intent,
-- speechAct, action, topic, examples = { ... } }, ... } }) into in-memory
-- O(1) exact lookup + TF-IDF prototype vectors once on mod load (< 2ms).
local function buildIndexFromRaw(rawDataset)
    local rawList = rawDataset.intents
    if type(rawList) ~= "table" or #rawList == 0 then return nil end

    local exact = {}
    local docFreq = {}
    local classPhrases = {}
    local classMeta = {}
    local numClasses = 0

    local packCaps = type(rawDataset.capabilitiesRequired) == "table" and rawDataset.capabilitiesRequired or nil
    local packModes = type(rawDataset.modes) == "table" and rawDataset.modes or nil
    local packOwner = rawDataset.owner

    for i = 1, #rawList do
        local entry = rawList[i]
        if type(entry) == "table" and entry.id ~= nil then
            local key = tostring(entry.id)
            numClasses = numClasses + 1
            classMeta[key] = {
                id = key,
                intent = entry.intent or "REQUEST",
                speechAct = entry.speechAct or entry.intent or "REQUEST",
                action = entry.action,
                topic = entry.topic,
                subject = entry.subject,
                socialContext = entry.socialContext,
                capabilitiesRequired = type(entry.capabilitiesRequired) == "table" and entry.capabilitiesRequired or packCaps,
                modes = type(entry.modes) == "table" and entry.modes or packModes,
                owner = entry.owner or packOwner,
            }
            local phrases, seen, classFeats = {}, {}, {}
            local examples = type(entry.examples) == "table" and entry.examples or {}
            for j = 1, #examples do
                local np = normalizePhrase(examples[j])
                local npNorm = normalizeForDataset(examples[j])
                if np ~= "" and not seen[np] then
                    seen[np] = true
                    phrases[#phrases + 1] = np
                    if exact[np] == nil then exact[np] = key end
                    local feats = extractFeatures(np)
                    for fk in pairs(feats) do classFeats[fk] = true end
                end
                if npNorm ~= "" and npNorm ~= np and exact[npNorm] == nil then
                    exact[npNorm] = key
                end
            end
            classPhrases[key] = phrases
            for fk in pairs(classFeats) do
                docFreq[fk] = (docFreq[fk] or 0) + 1
            end
        end
    end

    local idf = {}
    for fk, df in pairs(docFreq) do
        idf[fk] = math.log((numClasses + 1.0) / (df + 0.5)) + 0.5
    end

    local intents = {}
    for key, phrases in pairs(classPhrases) do
        local agg = {}
        for i = 1, #phrases do
            local feats = extractFeatures(phrases[i])
            for fk, tf in pairs(feats) do
                local w = (1.0 + math.log(tf)) * (idf[fk] or 1.0)
                agg[fk] = (agg[fk] or 0) + w
            end
        end
        local n = math.max(1, #phrases)
        local vec, normSq = {}, 0
        for fk, sumW in pairs(agg) do
            local avg = sumW / n
            vec[fk] = avg
            normSq = normSq + (avg * avg)
        end
        local meta = classMeta[key]
        meta.vec = vec
        meta.norm = math.sqrt(normSq)
        intents[key] = meta
    end

    return {
        packID = rawDataset.packID, owner = packOwner,
        capabilitiesRequired = packCaps, modes = packModes,
        exact = exact, idf = idf, intents = intents,
    }
end

function Classifier.RegisterDataset(packID, dataset)
    local id = tostring(packID or "")
    if id == "" or type(dataset) ~= "table" then return false end
    local indexed = dataset
    if type(dataset.idf) ~= "table" and type(dataset.intents) == "table" and dataset.intents[1] ~= nil then
        indexed = buildIndexFromRaw(dataset)
        if not indexed then return false end
    end
    if Classifier.Datasets[id] == nil then
        Classifier.DatasetOrder[#Classifier.DatasetOrder + 1] = id
    end
    Classifier.Datasets[id] = indexed
    return true
end

function Classifier.ResetDatasets()
    Classifier.Datasets = {}
    Classifier.DatasetOrder = {}
    return true
end

local function buildIRCandidate(normalized, spec, score, matchKind, negated)
    local action = spec.action
    if negated and action and VerbFrame and type(VerbFrame.ResolveNegatedAction) == "function" then
        action = VerbFrame.ResolveNegatedAction(action)
    end
    local extracted = Classifier.ExtractImplicitSlots(normalized, action)
    local ir = IR.New({
        rawText = normalized.rawText,
        normalizedText = normalized.normalizedText,
        intent = spec.intent or "REQUEST",
        speechAct = spec.speechAct or spec.intent or "REQUEST",
        action = action,
        topic = spec.topic,
        subject = spec.subject,
        socialContext = type(spec.socialContext) == "table" and IR.Clone(spec.socialContext) or nil,
        target = extracted.target,
        destination = extracted.destination,
        source = extracted.source,
        slots = extracted.quantity ~= nil and { quantity = extracted.quantity } or nil,
        confidence = score,
        provenance = {
            provider = "lua",
            parser = "intent_classifier",
            matchKind = matchKind,
            intentKey = spec.id,
        },
        diagnostics = {
            parser = "lua_intent_classifier",
            intentKey = spec.id,
            matchKind = matchKind,
            coverage = 1,
            noMatch = false,
            negated = negated == true,
        },
    })
    if negated then
        ir.polarity = "negative"
        ir.extensions = type(ir.extensions) == "table" and ir.extensions or {}
        ir.extensions.negated = true
        if action ~= spec.action then
            ir.extensions.originalAction = spec.action
        end
    end
    return {
        patternId = "core.intent_dataset." .. tostring(spec.id or "unknown"),
        source = "intent_classifier",
        score = score,
        confidence = score,
        priority = 55,
        captures = {},
        typedCaptures = {},
        metadata = { intentKey = spec.id, matchKind = matchKind },
        match = {
            consumed = #(normalized.tokens or {}),
            skipped = 0,
            unresolvedCount = 0,
            ambiguousCount = 0,
            fuzzyCount = matchKind == "exact_phrase" and 0 or 1,
            unmatchedCount = 0,
            fullCoverage = true,
        },
        ir = ir,
    }
end

function Classifier.Classify(normalized, options)
    if type(normalized) ~= "table" or #Classifier.DatasetOrder == 0 then return nil end
    options = type(options) == "table" and options or {}
    local rawNorm = normalized.normalizedText or table.concat(normalized.tokens or {}, " ")
    local normText = normalizePhrase(rawNorm)
    if normText == "" then return nil end
    local negated = options.negated == true
    local minScore = tonumber(options.intentMinScore) or Classifier.DEFAULT_MIN_SCORE
    local minMargin = tonumber(options.intentMinMargin) or Classifier.DEFAULT_MIN_MARGIN

    -- 1) O(1) exact normalized phrase lookup across registered datasets
    -- (also checks O(#w) interior adjacent-transposition repair on OOV tokens).
    -- When multiple mods define the same phrase (e.g., "what are you carrying"
    -- as companion OPEN_INVENTORY vs trader stock_query), prefer the dataset
    -- matching the active actor/capabilities while preserving fallback for OOS.
    local ctx = type(options.context) == "table" and options.context or nil
    local capSet = {}
    if type(options.capabilities) == "table" then
        for k, v in pairs(options.capabilities) do
            if type(k) == "number" and type(v) == "string" then capSet[string.lower(v)] = true
            elseif v == true and type(k) == "string" then capSet[string.lower(k)] = true end
        end
    end
    local isTraderCtx = (ctx and (ctx.isTrader == true or ctx.traderRole == "merchant" or ctx.traderRole == "trader"
        or ctx.role == "trader" or ctx.role == "merchant")) or capSet["dt.trade"] == true or capSet["trade"] == true
    local isCompanionCtx = (ctx and (ctx.isCompanion == true or ctx.isColonist == true))
        or capSet["companion.orders"] == true or capSet["hoomans.companion_orders"] == true
    local function exactMatchesContext(spec, ds)
        local owner = tostring((spec and spec.owner) or (ds and ds.owner) or "")
        if owner == "DynamicTrading" then return isTraderCtx end
        if type(spec and spec.capabilitiesRequired) == "table" and #spec.capabilitiesRequired > 0 then
            for ci = 1, #spec.capabilitiesRequired do
                local req = string.lower(tostring(spec.capabilitiesRequired[ci]))
                if capSet[req] == true then return true end
                if req == "hoomans.companion_orders" and isCompanionCtx then return true end
            end
            return false
        end
        return true
    end

    local repairedNorm = nil
    local fallbackSpec = nil
    for d = 1, #Classifier.DatasetOrder do
        local ds = Classifier.Datasets[Classifier.DatasetOrder[d]]
        if type(ds) == "table" and type(ds.exact) == "table" and type(ds.intents) == "table" then
            local exactKey = ds.exact[normText]
            if not exactKey and type(Classifier.RepairTranspositions) == "function" then
                local rep = Classifier.RepairTranspositions(normText, ds.idf)
                if rep then repairedNorm = repairedNorm or rep; exactKey = ds.exact[rep] end
            end
            local spec = exactKey and ds.intents[exactKey] or nil
            if spec then
                if exactMatchesContext(spec, ds) then
                    return buildIRCandidate(normalized, spec, Classifier.EXACT_PHRASE_SCORE, "exact_phrase", negated)
                elseif not fallbackSpec then
                    fallbackSpec = spec
                end
            end
        end
    end
    if fallbackSpec then
        return buildIRCandidate(normalized, fallbackSpec, Classifier.EXACT_PHRASE_SCORE, "exact_phrase", negated)
    end

    -- 2) TF-IDF weighted token + char-3gram cosine similarity against prototypes
    local scoreText = repairedNorm or normText
    if type(Classifier.IsOodForTfidf) == "function" and Classifier.IsOodForTfidf(scoreText) then
        return nil
    end
    local feats = extractFeatures(scoreText)
    local bestSpec, bestScore, secondScore = nil, 0, 0

    for d = 1, #Classifier.DatasetOrder do
        local ds = Classifier.Datasets[Classifier.DatasetOrder[d]]
        local idf = type(ds) == "table" and type(ds.idf) == "table" and ds.idf or nil
        local intents = type(ds) == "table" and type(ds.intents) == "table" and ds.intents or nil
        if idf and intents then
            -- Build query TF-IDF vector once per dataset
            local qVec = {}
            local qNormSq = 0
            for fk, tf in pairs(feats) do
                local wIdf = idf[fk]
                if wIdf then
                    local w = (1 + math.log(tf)) * wIdf
                    qVec[fk] = w
                    qNormSq = qNormSq + (w * w)
                end
            end
            if qNormSq > 0 then
                local qNorm = math.sqrt(qNormSq)
                for _, spec in pairs(intents) do
                    local proto = spec.vec
                    local pNorm = tonumber(spec.norm) or 0
                    if type(proto) == "table" and pNorm > 0 then
                        local dot = 0
                        for fk, qw in pairs(qVec) do
                            local pw = proto[fk]
                            if pw then dot = dot + (qw * pw) end
                        end
                        local sim = dot / (qNorm * pNorm)
                        if sim > bestScore then
                            secondScore = bestScore
                            bestScore = sim
                            bestSpec = spec
                        elseif sim > secondScore then
                            secondScore = sim
                        end
                    end
                end
            end
        end
    end

    if not bestSpec then return nil end
    local margin = bestScore - secondScore
    local minRatio = tonumber(options.intentMinRatio) or Classifier.DEFAULT_MIN_RATIO
    if bestScore < minScore or margin < minMargin or (secondScore > 0 and (bestScore / secondScore) < minRatio) then
        return nil
    end

    -- Map cosine similarity [minScore..1.0] into bounded confidence [0.68..0.80]
    local conf = math.min(0.80, math.max(0.68, 0.68 + (bestScore - minScore) * 0.30))
    return buildIRCandidate(normalized, bestSpec, conf, "tfidf_prototype", negated)
end

return Classifier
