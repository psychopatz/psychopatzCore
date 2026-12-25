-- PsychopatzSemanticParser_Candidates: candidate collection, scoring, tie-breaking, IR build.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
local IR = Semantics.IR
local Confidence = Semantics.Confidence
local PatternMatcher = Semantics.PatternMatcher
local Parser = Semantics.Parser
local Internal = Parser.Internal
local baseDiagnostics = Internal.BaseDiagnostics

function Internal.CandidatePassTier(candidate)
    if type(candidate) ~= "table" then return 0 end
    local pass = tostring(candidate.pass or "")
    if pass == "exact" then return 4 end
    if pass == "fuzzy" or pass == "recovered" then return 3 end
    if pass == "verb_frame" then return 2 end
    if pass == "intent_classifier" or pass == "followup" then return 1 end
    return 1
end

function Internal.IsWeakRawSelection(bundle)
    if type(bundle) ~= "table" or type(bundle.selected) ~= "table" then
        return true
    end
    local sel = bundle.selected
    if tostring(sel.pass or "") ~= "exact" then
        return true
    end
    local match = type(sel.match) == "table" and sel.match or nil
    if match and ((tonumber(match.unmatchedCount) or 0) > 0
        or (tonumber(match.unresolvedCount) or 0) > 0)
    then
        return true
    end
    if (tonumber(sel.confidence) or 0) < 0.90 then
        return true
    end
    return false
end

function Internal.IsBetterSelectedCandidate(coreSel, rawSel)
    if type(coreSel) ~= "table" then return false end
    if type(rawSel) ~= "table" then return true end
    local coreTier = Internal.CandidatePassTier(coreSel)
    local rawTier = Internal.CandidatePassTier(rawSel)
    if coreTier ~= rawTier then
        return coreTier > rawTier
    end
    local coreConf = tonumber(coreSel.confidence) or 0
    local rawConf = tonumber(rawSel.confidence) or 0
    if coreConf > rawConf + 0.02 then
        return true
    end
    if rawConf > coreConf + 0.02 then
        return false
    end
    local coreMatch = type(coreSel.match) == "table" and coreSel.match or {}
    local rawMatch = type(rawSel.match) == "table" and rawSel.match or {}
    local coreUnmatched = tonumber(coreMatch.unmatchedCount) or 0
    local rawUnmatched = tonumber(rawMatch.unmatchedCount) or 0
    if coreUnmatched ~= rawUnmatched then
        return coreUnmatched < rawUnmatched
    end
    local coreUnresolved = tonumber(coreMatch.unresolvedCount) or 0
    local rawUnresolved = tonumber(rawMatch.unresolvedCount) or 0
    if coreUnresolved ~= rawUnresolved then
        return coreUnresolved < rawUnresolved
    end
    return false
end

function Internal.CandidateLimit(options)
    local limit = math.floor(
        tonumber(options.maxCandidates) or Parser.DEFAULT_MAX_CANDIDATES
    )
    if limit < 1 then return 1 end
    if limit > Parser.MAX_CANDIDATES then return Parser.MAX_CANDIDATES end
    return limit
end

local function hasCapability(caps, capName)
    if not caps then return false end
    if caps[capName] == true then return true end
    for _, c in ipairs(caps) do
        if c == capName then return true end
    end
    return false
end

function Internal.CollectCandidates(
    patterns,
    symbols,
    normalized,
    pass,
    analysis,
    recovery,
    options
)
    local pm = Semantics.PatternMatcher or PatternMatcher
    local confMod = Semantics.Confidence or Confidence
    local output = {}
    local recoveryPenalty = recovery and tonumber(recovery.cost) or 0
    local caps = options and (options.capabilities or (options.context and options.context.capabilities))
    for _, candidatePattern in ipairs(patterns) do
        local pattern = candidatePattern
        local allowed = true
        local req = pattern.capabilityRequired or pattern.capabilitiesRequired
        if req then
            if type(req) == "string" then
                if caps ~= nil then
                    allowed = hasCapability(caps, req)
                elseif options and options.strictCapabilities == true then
                    allowed = false
                end
            elseif type(req) == "table" then
                for _, capName in ipairs(req) do
                    if caps ~= nil then
                        if not hasCapability(caps, capName) then
                            allowed = false
                            break
                        end
                    elseif options and options.strictCapabilities == true then
                        allowed = false
                        break
                    end
                end
            end
        end

        if allowed then
            local match = pm.Match(pattern, symbols, normalized)
            if match then
                local score, details = confMod.Score(pattern, match)
                if recoveryPenalty > 0 then
                    score = confMod.Clamp(score - recoveryPenalty)
                    details.recoveryPenalty = recoveryPenalty
                end
                output[#output + 1] = {
                    pattern = pattern,
                    match = match,
                    score = score,
                    details = details,
                    pass = pass,
                    exact = pass == "exact",
                    fuzzy = pass == "fuzzy"
                        or (tonumber(match.fuzzyCount) or 0) > 0
                        or analysis.fuzzyMatch == true,
                    recovered = recovery ~= nil,
                    recovery = recovery,
                    normalized = normalized,
                    symbols = symbols,
                    analysis = analysis,
                }
            end
        end
    end
    return output
end

local function candidateQuality(candidate)
    local match = candidate and candidate.match or {}
    return {
        unresolved = tonumber(match.unresolvedCount) or 0,
        ambiguous = tonumber(match.ambiguousCount) or 0,
        unmatched = tonumber(match.unmatchedCount) or 0,
        secondary = tonumber(match.secondaryCount) or 0,
        fuzzy = tonumber(match.fuzzyCount) or 0,
    }
end

local function betterEqualScore(candidate, best)
    if not best then return true end
    local left = candidateQuality(candidate)
    local right = candidateQuality(best)
    if left.unresolved ~= right.unresolved then
        return left.unresolved < right.unresolved
    end
    if left.ambiguous ~= right.ambiguous then
        return left.ambiguous < right.ambiguous
    end
    if left.unmatched ~= right.unmatched then
        return left.unmatched < right.unmatched
    end
    if left.secondary ~= right.secondary then
        return left.secondary < right.secondary
    end
    if candidate.exact ~= best.exact then return candidate.exact == true end
    if left.fuzzy ~= right.fuzzy then return left.fuzzy < right.fuzzy end
    return false
end

function Internal.BestCandidate(candidates)
    local best
    local bestScore = -1
    local tie = false
    local tiedPatterns = {}
    for _, candidate in ipairs(candidates) do
        if candidate.score > bestScore + 0.0001 then
            best = candidate
            bestScore = candidate.score
            tie = false
            tiedPatterns = {
                [tostring(candidate.pattern and candidate.pattern.id or "")] = true,
            }
        elseif math.abs(candidate.score - bestScore) <= 0.0001 then
            local patternID = tostring(
                candidate.pattern and candidate.pattern.id or ""
            )
            local bestPatternID = tostring(
                best and best.pattern and best.pattern.id or ""
            )
            if patternID == bestPatternID
                and betterEqualScore(candidate, best)
            then
                best = candidate
            elseif patternID ~= bestPatternID then
                if betterEqualScore(candidate, best) then
                    best = candidate
                    tie = false
                    tiedPatterns = { [patternID] = true }
                elseif not betterEqualScore(best, candidate) then
                    tiedPatterns[patternID] = true
                    tie = true
                end
            end
        end
    end
    return best, tie
end

function Internal.CandidateComparator(left, right)
    if math.abs(left.score - right.score) > 0.0001 then
        return left.score > right.score
    end
    if left.exact ~= right.exact then return left.exact end
    if left.fuzzy ~= right.fuzzy then return left.fuzzy ~= true end
    local leftSecondary = tonumber(left.match and left.match.secondaryCount) or 0
    local rightSecondary = tonumber(right.match and right.match.secondaryCount) or 0
    if leftSecondary ~= rightSecondary then
        return leftSecondary < rightSecondary
    end
    local leftPriority = tonumber(left.pattern.priority) or 0
    local rightPriority = tonumber(right.pattern.priority) or 0
    if leftPriority ~= rightPriority then
        return leftPriority > rightPriority
    end
    if left.pattern.id ~= right.pattern.id then
        return tostring(left.pattern.id) < tostring(right.pattern.id)
    end
    return tostring(left.pass) < tostring(right.pass)
end

local function recoveryProjection(recovery)
    if type(recovery) ~= "table" then return nil end
    return {
        kind = recovery.kind,
        cost = recovery.cost,
        originalNormalizedText = recovery.originalNormalizedText,
        recoveredNormalizedText = recovery.recoveredNormalizedText,
        tokenIndex = recovery.tokenIndex,
        originalToken = recovery.originalToken,
        recoveredSurface = recovery.recoveredSurface,
        conceptID = recovery.conceptID,
        sourceAlias = recovery.sourceAlias,
        mutationSafe = recovery.mutationSafe == true,
    }
end

local function candidateDiagnostics(normalized, symbols, analysis, candidate)
    local confMod = Semantics.Confidence or Confidence
    local diagnostics = baseDiagnostics(normalized, symbols)
    diagnostics.noMatch = false
    diagnostics.matchedPattern = candidate.pattern.id
    diagnostics.candidatePass = candidate.pass
    diagnostics.exactMatch = candidate.exact == true
    diagnostics.fuzzyMatch = candidate.fuzzy == true
    diagnostics.recoveredMatch = candidate.recovered == true
    diagnostics.coverage = candidate.match.fullCoverage and 1
        or (candidate.match.consumed / math.max(1, #symbols))
    diagnostics.unresolvedEntity = candidate.match.unresolvedCount > 0
    diagnostics.ambiguousConcept = candidate.match.ambiguousCount > 0
    diagnostics.unmatchedTokens = {}
    diagnostics.correctedTokens = analysis.fuzzyMatches or {}
    diagnostics.confidenceDetails = candidate.details
    diagnostics.surfaceRecovery = recoveryProjection(candidate.recovery)
    diagnostics.recommendedRoute = confMod.Route(candidate.score, nil)
    diagnostics.matchMetrics = {
        consumed = candidate.match.consumed,
        skipped = candidate.match.skipped,
        unresolvedCount = candidate.match.unresolvedCount,
        ambiguousCount = candidate.match.ambiguousCount,
        fuzzyCount = candidate.match.fuzzyCount,
        unmatchedCount = candidate.match.unmatchedCount,
        fullCoverage = candidate.match.fullCoverage == true,
    }
    return diagnostics
end

local function buildCandidateIR(candidate)
    local irMod = Semantics.IR or IR
    local pm = Semantics.PatternMatcher or PatternMatcher
    local normalized = candidate.normalized
    local symbols = candidate.symbols
    local analysis = irMod.Clone(candidate.analysis) or {}
    local recovery = recoveryProjection(candidate.recovery)
    if recovery then analysis.surfaceRecovery = recovery end

    local emitted = pm.ResolveEmit(
        candidate.pattern.emit or {}, candidate.match.captures
    )
    emitted.rawText = normalized.rawText
    emitted.normalizedText = recovery
        and recovery.originalNormalizedText or normalized.normalizedText
    emitted.confidence = candidate.score
    emitted.analysis = analysis
    emitted.provenance = {
        provider = "lua",
        parser = "deterministic",
        pattern = candidate.pattern.id,
        candidatePass = candidate.pass,
        surfaceRecovery = recovery,
    }
    emitted.diagnostics = candidateDiagnostics(
        normalized, symbols, candidate.analysis, candidate
    )
    return irMod.New(emitted)
end

function Internal.CandidateDescriptor(candidate)
    local irMod = Semantics.IR or IR
    local ir = buildCandidateIR(candidate)
    local match = candidate.match
    return {
        patternID = candidate.pattern.id,
        pass = candidate.pass,
        exact = candidate.exact == true,
        fuzzy = candidate.fuzzy == true,
        recovered = candidate.recovered == true,
        surfaceRecovery = recoveryProjection(candidate.recovery),
        score = candidate.score,
        confidence = candidate.score,
        priority = tonumber(candidate.pattern.priority) or 0,
        captures = irMod.Clone(match.captures) or {},
        typedCaptures = irMod.Clone(match.captures) or {},
        metadata = irMod.Clone(candidate.pattern.metadata) or {},
        match = {
            consumed = match.consumed,
            skipped = match.skipped,
            unresolvedCount = match.unresolvedCount,
            ambiguousCount = match.ambiguousCount,
            fuzzyCount = match.fuzzyCount,
            unmatchedCount = match.unmatchedCount,
            fullCoverage = match.fullCoverage == true,
        },
        ir = ir,
    }
end

function Internal.AppendCandidate(list, candidate)
    list[#list + 1] = candidate
end
