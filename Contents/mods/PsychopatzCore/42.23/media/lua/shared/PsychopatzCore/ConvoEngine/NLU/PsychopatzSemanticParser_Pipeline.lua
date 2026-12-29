-- PsychopatzSemanticParser_Pipeline: Parser.ParseCandidates multi-tier parse pipeline.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Semantics = PsychopatzCore.ConvoEngine.NLU
local Parser = Semantics.Parser
local Internal = Parser.Internal

local recordMissedTelemetry = Internal.RecordMissedTelemetry
local applyClauseFrameToIR = Internal.ApplyClauseFrameToIR
local candidateLimit = Internal.CandidateLimit
local collectCandidates = Internal.CollectCandidates
local bestCandidate = Internal.BestCandidate
local candidateComparator = Internal.CandidateComparator
local candidateDescriptor = Internal.CandidateDescriptor
local appendCandidate = Internal.AppendCandidate
local isWeakRawSelection = Internal.IsWeakRawSelection
local isBetterSelectedCandidate = Internal.IsBetterSelectedCandidate
local syncParseCacheRev = Internal.SyncParseCacheRev
local parseCacheKey = Internal.ParseCacheKey
local getCachedParse = Internal.GetCachedParse
local storeParseCache = Internal.StoreParseCache

local SOCIAL_LEAD_PATTERNS = {
    { needle = "sorry about earlier", act = "APOLOGIZE", tone = "contrite", prefix = true },
    { needle = "sorry i ", act = "APOLOGIZE", tone = "contrite", prefix = true },
    { needle = "sorry for ", act = "APOLOGIZE", tone = "contrite", prefix = true },
    { needle = "sorry", act = "APOLOGIZE", tone = "contrite", prefix = false },
    { needle = "my bad", act = "APOLOGIZE", tone = "contrite", prefix = true },
    { needle = "i'm sorry", act = "APOLOGIZE", tone = "contrite", prefix = true },
    { needle = "im sorry", act = "APOLOGIZE", tone = "contrite", prefix = true },
    { needle = "thank you for ", act = "THANK", tone = "grateful", prefix = true },
    { needle = "thanks for ", act = "THANK", tone = "grateful", prefix = true },
    { needle = "thank you", act = "THANK", tone = "grateful", prefix = true },
    { needle = "thanks", act = "THANK", tone = "grateful", prefix = true },
    { needle = "forget the ", act = "DISMISS", tone = "brisk", prefix = true },
    { needle = "forget about ", act = "DISMISS", tone = "brisk", prefix = true },
    { needle = "never mind the ", act = "DISMISS", tone = "brisk", prefix = true },
    { needle = "nevermind ", act = "DISMISS", tone = "brisk", prefix = true },
    { needle = "never mind", act = "DISMISS", tone = "brisk", prefix = false },
    { needle = "fuck it", act = "RESOLVE", tone = "blunt", prefix = false },
    { needle = "screw it", act = "RESOLVE", tone = "blunt", prefix = false },
    { needle = "alright", act = "ACKNOWLEDGE", tone = "calm", prefix = false },
    { needle = "fine", act = "ACKNOWLEDGE", tone = "guarded", prefix = false },
}

local function splitSocialLead(rawText)
    if type(rawText) ~= "string" then return nil, nil end
    local sepIdx = string.find(rawText, ",", 1, true)
        or string.find(rawText, ";", 1, true)
        or string.find(rawText, " - ", 1, true)
    if not sepIdx or sepIdx < 3 then return nil, nil end
    local head = string.lower((string.sub(rawText, 1, sepIdx - 1):gsub("^%s+", ""):gsub("%s+$", "")))
    local tail = (string.sub(rawText, sepIdx + 1):gsub("^[%s%-]+", ""):gsub("%s+$", ""))
    if tail == "" or #tail < 3 then return nil, nil end
    for i = 1, #SOCIAL_LEAD_PATTERNS do
        local p = SOCIAL_LEAD_PATTERNS[i]
        if head == p.needle or (p.prefix and string.sub(head, 1, #p.needle) == p.needle) then
            return { act = p.act, tone = p.tone, raw = head }, tail
        end
    end
    return nil, nil
end

local function applyReranker(bundle, options)
    local Reranker = Semantics.DialogueStateReranker
    if type(Reranker) ~= "table" then
        local ok, mod = pcall(require, "PsychopatzCore/ConvoEngine/NLU/DialogueStateReranker")
        if ok and type(mod) == "table" then Reranker = mod end
    end
    if type(Reranker) == "table" and type(Reranker.Rerank) == "function" then
        return Reranker.Rerank(bundle, options)
    end
    return bundle
end

function Parser.ParseCandidates(text, options)
    local IR = Semantics.IR
    local Normalizer = Semantics.Normalizer
    local Registry = Semantics.Registry
    local SurfaceRecovery = Semantics.SurfaceRecovery
    local FollowUp = Semantics.FollowUp
    local ClausePreParser = Semantics.ClausePreParser
    local VerbFrameParser = Semantics.VerbFrameParser
    local IntentClassifier = Semantics.IntentClassifier
    local Confidence = Semantics.Confidence
    local ConceptMatcher = Semantics.ConceptMatcher

    options = type(options) == "table" and options or {}
    local rev = Registry.GetRevision()
    syncParseCacheRev(rev)
    local limit = candidateLimit(options)
    local cacheKey = parseCacheKey(text, options, limit)
    if cacheKey then
        local cached = getCachedParse(cacheKey)
        if cached ~= nil then return IR.Clone(cached) end
    end

    local socialLead, socialTail = nil, nil
    if options._socialLeadPass ~= true and options._clauseCorePass ~= true then
        socialLead, socialTail = splitSocialLead(text)
        if socialLead and socialTail then
            local tailLow = string.lower(socialTail)
            if socialLead.act == "THANK" and (
                string.find(tailLow, "watch the road", 1, true) ~= nil
                or string.find(tailLow, "stay safe", 1, true) ~= nil
                or string.find(tailLow, "take care", 1, true) ~= nil
            ) then
                socialTail = socialLead.raw
            end
            local tailOpts = {}
            for k, v in pairs(options) do tailOpts[k] = v end
            tailOpts._socialLeadPass = true
            local tailBundle = Parser.ParseCandidates(socialTail, tailOpts)
            if type(tailBundle) == "table" and type(tailBundle.selected) == "table" then
                tailBundle.rawText = tostring(text or "")
                tailBundle.selected.rawText = tostring(text or "")
                tailBundle.selected.socialLead = socialLead
                if type(tailBundle.candidates) == "table" then
                    for i = 1, #tailBundle.candidates do
                        local c = tailBundle.candidates[i]
                        if type(c) == "table" and type(c.ir) == "table" then
                            c.ir.rawText = tostring(text or "")
                            c.ir.socialLead = socialLead
                        end
                    end
                end
                if cacheKey then storeParseCache(cacheKey, IR.Clone(tailBundle)) end
                return tailBundle
            end
        end
    end

    local reusedNormalized = nil
    if options._clauseCorePass ~= true
        and options.enableClausePreParser ~= false
        and type(ClausePreParser) == "table"
        and type(ClausePreParser.Analyze) == "function"
    then
        local clauseInput = text
        local preNorm = nil
        if type(Normalizer) == "table" and type(Normalizer.Normalize) == "function" then
            preNorm = Normalizer.Normalize(text, options)
            if type(preNorm) == "table"
                and (preNorm.expandedShorthand == true or preNorm.collapsedElongation == true)
                and type(preNorm.normalizedText) == "string"
                and preNorm.normalizedText ~= ""
            then
                clauseInput = preNorm.normalizedText
            end
        end
        local clauseFrame = ClausePreParser.Analyze(clauseInput, options.groupParticipants)
        local hasCleanCore = type(clauseFrame) == "table"
            and clauseFrame.changed == true
            and type(clauseFrame.coreText) == "string"
            and clauseFrame.coreText ~= ""
            and string.lower(clauseFrame.coreText) ~= string.lower(tostring(text or ""))
        if hasCleanCore then
            local rawOpts = {}
            for k, v in pairs(options) do rawOpts[k] = v end
            rawOpts._clauseCorePass = true
            rawOpts._preNormalized = preNorm
            rawOpts.enableVerbFrames = false
            local rawBundle = Parser.ParseCandidates(text, rawOpts)
            local chosen = rawBundle
            if isWeakRawSelection(rawBundle) then
                local coreOpts = {}
                for k, v in pairs(options) do coreOpts[k] = v end
                coreOpts._clauseCorePass = true
                if clauseFrame.negated == true then
                    coreOpts.negated = true
                end
                local coreBundle = Parser.ParseCandidates(clauseFrame.coreText, coreOpts)
                if type(coreBundle) == "table" and type(coreBundle.selected) == "table"
                    and (type(rawBundle) ~= "table"
                        or type(rawBundle.selected) ~= "table"
                        or isBetterSelectedCandidate(coreBundle.selected, rawBundle.selected))
                then
                    coreBundle.rawText = tostring(text or "")
                    coreBundle.diagnostics = type(coreBundle.diagnostics) == "table"
                        and coreBundle.diagnostics or {}
                    coreBundle.diagnostics.clausePreParsed = true
                    coreBundle.diagnostics.clauseCoreText = clauseFrame.coreText
                    for i = 1, #(coreBundle.candidates or {}) do
                        local cand = coreBundle.candidates[i]
                        if type(cand) == "table" and type(cand.ir) == "table" then
                            cand.ir.rawText = tostring(text or "")
                            applyClauseFrameToIR(cand.ir, clauseFrame)
                        end
                    end
                    chosen = coreBundle
                end
            end
            if options._annotatorsApplied ~= true and options._profanityAnnotated ~= true then
                chosen = Internal.RunPragmaticAnnotators(text, chosen, options)
                chosen = applyReranker(chosen, options)
            end
            if type(IntentClassifier) == "table" and type(IntentClassifier.Classify) == "function"
                and options.enableIntentClassifier ~= false
            then
                local selConf = chosen and chosen.selected and tonumber(chosen.selected.confidence) or 0
                local selPass = chosen and chosen.selected and tostring(chosen.selected.pass or "") or ""
                if selConf < 0.50 or selPass == "verb_frame" or selPass == "intent_classifier" then
                    local icFull = IntentClassifier.Classify(preNorm or Normalizer.Normalize(text, options), options)
                    if type(icFull) == "table" and type(icFull.ir) == "table"
                        and (tonumber(icFull.confidence) or 0) >= 0.85
                    then
                        icFull.pass = icFull.pass or "intent_classifier"
                        icFull.patternID = icFull.patternID or icFull.patternId
                        icFull.selected = true
                        chosen.candidates = { icFull }
                        chosen.selected = icFull
                        chosen.selectedIndex = 1
                        chosen.diagnostics = type(chosen.diagnostics) == "table" and chosen.diagnostics or {}
                        chosen.diagnostics.noMatch = false
                        chosen.diagnostics.selectedPattern = icFull.patternID
                        chosen.diagnostics.selectedPass = icFull.pass
                        chosen.diagnostics.selectedConfidence = icFull.confidence
                    end
                end
            end
            recordMissedTelemetry(text, clauseFrame.coreText, chosen)
            if cacheKey and type(chosen) == "table" then
                storeParseCache(cacheKey, IR.Clone(chosen))
            end
            return chosen
        end
        reusedNormalized = preNorm
    end

    local normalized = reusedNormalized
        or options._preNormalized
        or Normalizer.Normalize(text, options)
    local function candidatePatternsFor(symbols, norm)
        if type(Registry.GetCandidatePatterns) == "function" then
            return Registry.GetCandidatePatterns(symbols, norm)
        end
        return Registry.GetPatterns()
    end
    local exactOptions = { enableFuzzy = false }

    local exactSymbols = ConceptMatcher.Build(normalized, exactOptions)
    local exactAnalysis = ConceptMatcher.Analysis(normalized, exactSymbols)
    local exactMatches = collectCandidates(
        candidatePatternsFor(exactSymbols, normalized),
        exactSymbols, normalized, "exact", exactAnalysis, nil, options
    )
    local exactBest = bestCandidate(exactMatches)

    local fuzzyMatches = {}
    local fuzzyCapture = exactBest and exactBest.pattern
        and exactBest.pattern.allowFuzzyCapture == true
        and exactBest.match and exactBest.match.unresolvedCount > 0
    if options.enableFuzzy ~= false and (not exactBest or fuzzyCapture) then
        local fuzzySymbols = ConceptMatcher.Build(normalized, options)
        local fuzzyAnalysis = ConceptMatcher.Analysis(normalized, fuzzySymbols)
        fuzzyMatches = collectCandidates(
            candidatePatternsFor(fuzzySymbols, normalized),
            fuzzySymbols, normalized, "fuzzy", fuzzyAnalysis, nil, options
        )
    end

    local recoveryVariants = {}
    local recoveryMatches = {}
    if not exactBest and #fuzzyMatches == 0
        and type(normalized.cleanTokens) == "table"
        and #normalized.cleanTokens > 0
        and #normalized.cleanTokens < #(normalized.tokens or {})
    then
        local strippedNormalized = {
            rawText = normalized.rawText,
            normalizedText = table.concat(normalized.cleanTokens, " "),
            tokens = normalized.cleanTokens,
            lemmas = normalized.lemmas,
            cleanTokens = normalized.cleanTokens,
            playerTone = normalized.playerTone,
            truncated = normalized.truncated,
        }
        local strippedSymbols = ConceptMatcher.Build(strippedNormalized, options)
        local strippedAnalysis = ConceptMatcher.Analysis(strippedNormalized, strippedSymbols)
        local strippedCandidates = collectCandidates(
            candidatePatternsFor(strippedSymbols, strippedNormalized),
            strippedSymbols, strippedNormalized, "fuzzy", strippedAnalysis, nil, options
        )
        for _, candidate in ipairs(strippedCandidates) do
            fuzzyMatches[#fuzzyMatches + 1] = candidate
        end
    end
    if not exactBest and options.enableSurfaceRecovery ~= false
        and SurfaceRecovery
        and type(SurfaceRecovery.Generate) == "function"
    then
        recoveryVariants = SurfaceRecovery.Generate(normalized, options)
        for _, recovery in ipairs(recoveryVariants) do
            local recovered = recovery.normalized
            local recoveredSymbols = ConceptMatcher.Build(recovered, exactOptions)
            local recoveredAnalysis = ConceptMatcher.Analysis(recovered, recoveredSymbols)
            local matches = collectCandidates(
                candidatePatternsFor(recoveredSymbols, recovered),
                recoveredSymbols, recovered, "recovered", recoveredAnalysis, recovery, options
            )
            for _, candidate in ipairs(matches) do
                recoveryMatches[#recoveryMatches + 1] = candidate
            end
        end
    end

    local rawCandidates = {}
    for _, candidate in ipairs(exactMatches) do appendCandidate(rawCandidates, candidate) end
    for _, candidate in ipairs(fuzzyMatches) do appendCandidate(rawCandidates, candidate) end
    for _, candidate in ipairs(recoveryMatches) do appendCandidate(rawCandidates, candidate) end

    if #rawCandidates == 0
        and (options.enableVerbFrames ~= false or options.enableIntentClassifier ~= false)
    then
        local vfCandidate = nil
        if options.enableVerbFrames ~= false
            and type(VerbFrameParser) == "table"
            and type(VerbFrameParser.Parse) == "function"
        then
            vfCandidate = VerbFrameParser.Parse(normalized, exactSymbols, options)
        end
        if options.enableIntentClassifier ~= false
            and type(IntentClassifier) == "table"
            and type(IntentClassifier.Classify) == "function"
        then
            local icCandidate = IntentClassifier.Classify(normalized, options)
            local icExact = type(icCandidate) == "table"
                and type(icCandidate.ir) == "table"
                and type(icCandidate.ir.diagnostics) == "table"
                and icCandidate.ir.diagnostics.matchKind == "exact_phrase"
            if type(icCandidate) == "table" and (
                not vfCandidate
                or icExact
                or (tonumber(icCandidate.score) or 0) > (tonumber(vfCandidate.score) or 0)
                or (tonumber(icCandidate.confidence) or 0) >= (tonumber(vfCandidate.confidence) or 0)
            ) then
                vfCandidate = icCandidate
            end
        end
        if type(vfCandidate) == "table" and type(vfCandidate.ir) == "table" then
            vfCandidate.pass = vfCandidate.pass or vfCandidate.source or "verb_frame"
            vfCandidate.patternID = vfCandidate.patternID or vfCandidate.patternId
            vfCandidate.selected = true
            vfCandidate.ir.confidenceBand = Confidence.Band(vfCandidate.confidence)
            vfCandidate.ir.diagnostics.recommendedRoute =
                Confidence.Route(vfCandidate.confidence, options.thresholds)
            local vfResult = {
                schemaVersion = Parser.CANDIDATE_VERSION,
                kind = "semantic_parse_candidates",
                rawText = normalized.rawText,
                normalizedText = normalized.normalizedText,
                candidates = { vfCandidate },
                selected = vfCandidate,
                selectedIndex = 1,
                diagnostics = {
                    parser = "lua_verb_frame",
                    registryRevision = Registry.GetRevision(),
                    candidateLimit = limit,
                    candidateCount = 1,
                    exactCandidateCount = 0,
                    fuzzyCandidateCount = 0,
                    recoveredCandidateCount = 0,
                    verbFrameCandidateCount = 1,
                    recoveryVariantCount = #recoveryVariants,
                    truncated = normalized.truncated == true,
                    ambiguous = false,
                    noMatch = false,
                },
            }
            if options._clauseCorePass ~= true and options._annotatorsApplied ~= true and options._profanityAnnotated ~= true then
                vfResult = Internal.RunPragmaticAnnotators(text, vfResult, options)
                vfResult = applyReranker(vfResult, options)
            end
            storeParseCache(cacheKey, IR.Clone(vfResult))
            return vfResult
        end
    end

    local selectedRaw, selectedTie = bestCandidate(rawCandidates)
    PC_Util.sort(rawCandidates, candidateComparator)

    local result = {
        schemaVersion = Parser.CANDIDATE_VERSION,
        kind = "semantic_parse_candidates",
        rawText = normalized.rawText,
        normalizedText = normalized.normalizedText,
        candidates = {},
        selected = nil,
        selectedIndex = nil,
        diagnostics = {
            parser = "lua_deterministic",
            registryRevision = Registry.GetRevision(),
            candidateLimit = limit,
            candidateCount = #rawCandidates,
            exactCandidateCount = #exactMatches,
            fuzzyCandidateCount = #fuzzyMatches,
            recoveredCandidateCount = #recoveryMatches,
            recoveryVariantCount = #recoveryVariants,
            truncated = normalized.truncated == true,
            ambiguous = selectedTie == true,
            noMatch = selectedRaw == nil,
        },
    }

    for index = 1, #rawCandidates do
        if #result.candidates >= limit then break end
        local raw = rawCandidates[index]
        local descriptor = candidateDescriptor(raw)
        result.candidates[#result.candidates + 1] = descriptor
        if raw == selectedRaw then
            result.selected = descriptor
            result.selectedIndex = #result.candidates
        end
    end

    if selectedRaw and not result.selected then
        local descriptor = candidateDescriptor(selectedRaw)
        if #result.candidates >= limit then
            result.candidates[#result.candidates] = descriptor
            result.selectedIndex = #result.candidates
        else
            result.candidates[#result.candidates + 1] = descriptor
            result.selectedIndex = #result.candidates
        end
        result.selected = descriptor
    end

    if result.selected then
        result.selected.selected = true
        local sel = result.selected
        local selUnmatched = type(sel.match) == "table"
            and (tonumber(sel.match.unmatchedCount) or 0) or 0
        local weakPattern = sel.pass ~= "exact"
            or (tonumber(sel.confidence) or 0) < 0.80
            or selUnmatched > 0
        if weakPattern
            and options.enableVerbFrames ~= false
            and type(VerbFrameParser) == "table"
            and type(VerbFrameParser.Parse) == "function"
        then
            local vfFused = VerbFrameParser.Parse(normalized, exactSymbols, options)
            local icFused = nil
            if options.enableIntentClassifier ~= false
                and type(IntentClassifier) == "table"
                and type(IntentClassifier.Classify) == "function"
            then
                icFused = IntentClassifier.Classify(normalized, options)
            end
            local icExact = type(icFused) == "table"
                and type(icFused.ir) == "table"
                and type(icFused.ir.diagnostics) == "table"
                and icFused.ir.diagnostics.matchKind == "exact_phrase"
            local fused = vfFused
            if type(icFused) == "table" and (
                not vfFused
                or icExact
                or (tonumber(icFused.score) or 0) > (tonumber(vfFused.score) or 0)
            ) then
                fused = icFused
            end
            if type(fused) == "table" and type(fused.ir) == "table" then
                fused.pass = fused.pass or fused.source or "verb_frame"
                fused.patternID = fused.patternID or fused.patternId
                fused.ir.confidenceBand = Confidence.Band(fused.confidence)
                fused.ir.diagnostics = type(fused.ir.diagnostics) == "table"
                    and fused.ir.diagnostics or {}
                fused.ir.diagnostics.recommendedRoute =
                    Confidence.Route(fused.confidence, options.thresholds)
                if #result.candidates < limit then
                    result.candidates[#result.candidates + 1] = fused
                else
                    result.candidates[#result.candidates] = fused
                end
                result.diagnostics.candidateCount = #result.candidates
                result.diagnostics.multiTierFused = true
                if (tonumber(fused.confidence) or 0) > (tonumber(sel.confidence) or 0) + 0.05
                    and (sel.pass ~= "exact" or selUnmatched > 0)
                then
                    sel.selected = false
                    fused.selected = true
                    result.selected = fused
                    result.selectedIndex = #result.candidates
                    selectedTie = false
                end
            end
        end
        if selectedTie then
            local confidence = Confidence.Clamp(result.selected.score - 0.15)
            result.selected.confidence = confidence
            result.selected.ir.confidence = confidence
            result.selected.ir.confidenceBand = Confidence.Band(confidence)
            result.selected.ir.diagnostics.ambiguousIntent = true
            result.selected.ir.diagnostics.candidateTie = true
        end
        result.diagnostics.selectedPattern = result.selected.patternID
        result.diagnostics.selectedPass = result.selected.pass
        result.diagnostics.selectedConfidence = result.selected.confidence
        result.diagnostics.selectedRecovered = result.selected.recovered == true
        result.diagnostics.selectedRecovery = IR.Clone(result.selected.surfaceRecovery)
        if normalized.playerTone and normalized.playerTone ~= "neutral"
            and type(result.selected.ir) == "table"
        then
            result.selected.ir.socialContext = result.selected.ir.socialContext or {}
            result.selected.ir.socialContext.playerTone = normalized.playerTone
            result.selected.ir.socialContext.playerRude = normalized.playerRude == true
            result.selected.ir.socialContext.playerShouting = normalized.playerShouting == true
            result.selected.ir.socialContext.playerPolite = normalized.playerPolite == true
        end
        if normalized.quantity ~= nil and type(result.selected.ir) == "table" then
            result.selected.ir.slots = result.selected.ir.slots or {}
            if result.selected.ir.slots.quantity == nil then
                result.selected.ir.slots.quantity = normalized.quantity
            end
        end
    elseif options.context ~= nil and FollowUp and type(FollowUp.Resolve) == "function" then
        local fuIR = FollowUp.Resolve(normalized, options.context)
        if type(fuIR) == "table" then
            local desc = {
                patternID = "core.followup." .. tostring(fuIR.slots and fuIR.slots.dialogueAct or "generic"),
                pass = "followup",
                score = fuIR.confidence or 0.82,
                confidence = fuIR.confidence or 0.82,
                selected = true,
                recovered = false,
                ir = fuIR,
            }
            result.candidates[#result.candidates + 1] = desc
            result.selected = desc
            result.selectedIndex = #result.candidates
            result.diagnostics.candidateCount = #result.candidates
            result.diagnostics.noMatch = false
            result.diagnostics.selectedPattern = desc.patternID
            result.diagnostics.selectedPass = "followup"
            result.diagnostics.selectedConfidence = desc.confidence
            result.diagnostics.ellipticalFollowUp = true
        end
    end
    result.diagnostics.playerTone = normalized.playerTone or "neutral"
    result.diagnostics.quantity = normalized.quantity
    if options._clauseCorePass ~= true and options._annotatorsApplied ~= true and options._profanityAnnotated ~= true then
        local selConf = result.selected and tonumber(result.selected.confidence) or 0
        local selIntent = result.selected and result.selected.ir and tostring(result.selected.ir.intent or "") or ""
        if (not result.selected or selConf < 0.75 or selIntent == "" or selIntent == "ASK_CLARIFICATION")
            and options._profanityStripped ~= true
        then
            local stripped, changed = Internal.TryPreStripWithAnnotators(text)
            if changed and stripped and stripped ~= "" then
                local retryOpts = {}
                for k, v in pairs(options) do retryOpts[k] = v end
                retryOpts._profanityStripped = true
                retryOpts._profanityAnnotated = true
                retryOpts._annotatorsApplied = true
                local retryRes = Parser.ParseCandidates(stripped, retryOpts)
                if type(retryRes) == "table" and retryRes.selected and retryRes.selected.ir then
                    retryRes.selected.ir.socialContext = type(retryRes.selected.ir.socialContext) == "table"
                        and retryRes.selected.ir.socialContext or {}
                    retryRes.selected.ir.socialContext.playerTone = "rough"
                    retryRes.selected.ir.socialContext.profaneModifier = true
                    retryRes.selected.ir.socialContext.playerRude = true
                    retryRes.diagnostics = type(retryRes.diagnostics) == "table" and retryRes.diagnostics or {}
                    retryRes.diagnostics.playerTone = "rough"
                    result = retryRes
                end
            end
        end
        result = Internal.RunPragmaticAnnotators(text, result, options)
        result = applyReranker(result, options)
        local postSel = result and result.selected or nil
        local postConf = postSel and tonumber(postSel.confidence) or 0
        if (not postSel or postConf < 0.50)
            and options.enableIntentClassifier ~= false
            and type(IntentClassifier) == "table"
            and type(IntentClassifier.Classify) == "function"
        then
            local rescue = IntentClassifier.Classify(normalized, options)
            if type(rescue) == "table" and type(rescue.ir) == "table"
                and (tonumber(rescue.confidence) or 0) >= 0.70
            then
                rescue.pass = rescue.pass or "intent_classifier"
                rescue.patternID = rescue.patternID or rescue.patternId
                rescue.selected = true
                result.candidates = type(result.candidates) == "table" and result.candidates or {}
                table.insert(result.candidates, 1, rescue)
                result.selected = rescue
                result.selectedIndex = 1
                result.diagnostics = type(result.diagnostics) == "table" and result.diagnostics or {}
                result.diagnostics.noMatch = false
                result.diagnostics.selectedPattern = rescue.patternID
                result.diagnostics.selectedPass = rescue.pass
                result.diagnostics.selectedConfidence = rescue.confidence
                result.diagnostics.rerankRescued = true
            end
        end
    end
    if options._clauseCorePass ~= true then
        recordMissedTelemetry(text, nil, result)
    end
    if cacheKey then
        storeParseCache(cacheKey, IR.Clone(result))
    end
    return result
end
