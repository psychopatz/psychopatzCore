local PC_Util = require "PsychopatzCore/Collections/PC_Util"
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
local IR = Semantics.IR
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticIR"
local Normalizer = Semantics.Normalizer
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticNormalizer"
local Registry = Semantics.Registry
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticRegistry"
local SurfaceRecovery = Semantics.SurfaceRecovery
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticSurfaceRecovery"
local FollowUp = Semantics.FollowUp
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticFollowUp"
local GroupAddressing = Semantics.GroupAddressing
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticGroupAddressing"
local ClausePreParser = Semantics.ClausePreParser
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticClausePreParser"
local VerbFrameParser = Semantics.VerbFrameParser
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticVerbFrameParser"
local IntentClassifier = Semantics.IntentClassifier
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticIntentClassifier"
local Confidence = Semantics.Confidence
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticConfidence"
local ConceptMatcher = Semantics.ConceptMatcher
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticConceptMatcher"
local PatternMatcher = Semantics.PatternMatcher
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticPatternMatcher"
local Parser = Semantics.Parser or {}
Semantics.Parser = Parser
local Internal = Parser.Internal or {}
Parser.Internal = Internal

Parser.CANDIDATE_VERSION = 1
Parser.DEFAULT_MAX_CANDIDATES = 8
Parser.MAX_CANDIDATES = 16
Parser.TelemetryEnabled = Parser.TelemetryEnabled == true
Parser.MAX_MISSED_TELEMETRY = 64
Parser._missedTelemetry = Parser._missedTelemetry or {}

function Parser.SetTelemetryEnabled(enabled)
    Parser.TelemetryEnabled = enabled == true
    return Parser.TelemetryEnabled
end

function Parser.GetMissedUtterances()
    local copy = {}
    for i = 1, #Parser._missedTelemetry do
        copy[i] = Parser._missedTelemetry[i]
    end
    return copy
end

function Parser.ResetMissedUtterances()
    Parser._missedTelemetry = {}
    return true
end

function Internal.RecordMissedTelemetry(rawText, coreText, result)
    if Parser.TelemetryEnabled ~= true then return end
    local sel = type(result) == "table" and result.selected or nil
    local conf = sel and (tonumber(sel.confidence) or 0) or 0
    if sel and conf >= 0.65 then return end
    local list = Parser._missedTelemetry
    if #list >= Parser.MAX_MISSED_TELEMETRY then
        table.remove(list, 1)
    end
    list[#list + 1] = {
        rawText = tostring(rawText or ""),
        coreText = coreText and tostring(coreText) or nil,
        confidence = conf,
        selectedPattern = sel and sel.patternID or nil,
        action = sel and sel.ir and sel.ir.action or nil,
        intent = sel and sel.ir and sel.ir.intent or nil,
    }
end

function Internal.BaseDiagnostics(normalized, symbols)
    local diagnostics = {
        parser = "lua_deterministic",
        registryRevision = Registry.GetRevision(),
        noMatch = true,
        ambiguousIntent = false,
        ambiguousConcept = false,
        unresolvedEntity = false,
        fuzzyMatch = false,
        correctedTokens = {},
        unmatchedTokens = {},
    }
    for index = 1, #symbols do
        local symbol = symbols[index]
        diagnostics.unmatchedTokens[#diagnostics.unmatchedTokens + 1] = symbol.text
        if symbol.kind == "concept" and not symbol.id then
            diagnostics.ambiguousConcept = true
        end
    end
    if normalized.truncated then diagnostics.inputTruncated = true end
    return diagnostics
end

local baseDiagnostics = Internal.BaseDiagnostics

function Internal.ApplyClauseFrameToIR(ir, clauseFrame)
    if type(ir) ~= "table" or type(clauseFrame) ~= "table" then return end
    ir.extensions = type(ir.extensions) == "table" and ir.extensions or {}
    if ir.extensions.modality == nil then
        ir.extensions.modality = clauseFrame.modality
    end
    if clauseFrame.negated == true and ir.extensions.negated ~= true then
        ir.polarity = "negative"
        ir.extensions.negated = true
        ir.extensions.negationCue = clauseFrame.negationCue
        if ir.action == "SOCIAL_HUG"
            or ir.action == "SOCIAL_KISS"
            or ir.action == "SOCIAL_KISS_FOREHEAD"
        then
            ir.extensions.originalAction = ir.action
            ir.action = nil
            ir.intent = "REFUSE"
            ir.speechAct = "REFUSE"
        elseif ir.action ~= nil
            and ir.extensions.originalAction == nil
            and type(VerbFrameParser) == "table"
            and type(VerbFrameParser.ResolveNegatedAction) == "function"
        then
            local inv = VerbFrameParser.ResolveNegatedAction(ir.action)
            if inv and inv ~= ir.action then
                ir.extensions.originalAction = ir.action
                ir.action = inv
            end
        end
    end
    if type(clauseFrame.audienceScope) == "table"
        and clauseFrame.audienceScope.scope ~= "DEFAULT"
        and ir.extensions.audienceScope == nil
    then
        ir.extensions.audienceScope = IR.Clone(clauseFrame.audienceScope)
        if clauseFrame.audienceScope.scope == "GROUP" then
            ir.extensions.groupBroadcast = true
        elseif clauseFrame.audienceScope.scope == "INDIVIDUAL"
            and type(clauseFrame.audienceScope.targetIDs) == "table"
            and #clauseFrame.audienceScope.targetIDs == 1
            and ir.extensions.vocativeTargetID == nil
        then
            ir.extensions.vocativeTargetID = clauseFrame.audienceScope.targetIDs[1]
        end
    end
end

local applyClauseFrameToIR = Internal.ApplyClauseFrameToIR

local PARSE_CACHE_MAX = 64
local parseCache = {}
local parseCacheOrder = {}
local parseCacheHead = 1
local parseCacheCount = 0
local parseCacheRev = -1

local function clearParseCache(rev)
    parseCache = {}
    parseCacheOrder = {}
    parseCacheHead = 1
    parseCacheCount = 0
    parseCacheRev = rev
end

function Internal.SyncParseCacheRev(rev)
    if parseCacheRev ~= rev then clearParseCache(rev) end
end

local function participantCacheSig(participants)
    if type(participants) ~= "table" or #participants == 0 then return "" end
    if #participants > 8 then return nil end
    local parts = {}
    for i = 1, #participants do
        local p = participants[i]
        if type(p) ~= "table" then return nil end
        parts[#parts + 1] = tostring(p.id or p.npcID or "") .. ":"
            .. tostring(p.fullName or p.name or p.firstName or "")
    end
    return "|p=" .. table.concat(parts, ",")
end

function Internal.ParseCacheKey(text, options, limit)
    if options.bypassCache == true
        or options.context ~= nil
        or options.capabilities ~= nil
        or options._clauseCorePass == true
    then
        return nil
    end
    local pSig = participantCacheSig(options.groupParticipants)
    if pSig == nil then return nil end
    local raw = tostring(text or "")
    if #raw > 256 then return nil end
    return raw .. "|" .. tostring(limit)
        .. "|" .. (options.enableFuzzy == false and "0" or "1")
        .. "|" .. (options.enableSurfaceRecovery == false and "0" or "1")
        .. "|" .. (options.enableVerbFrames == false and "0" or "1")
        .. "|" .. (options.enableClausePreParser == false and "0" or "1")
        .. "|" .. (options.negated == true and "1" or "0")
        .. pSig
end

function Internal.GetCachedParse(key)
    return parseCache[key]
end

function Internal.StoreParseCache(key, value)
    if not key then return end
    if parseCache[key] == nil then
        if parseCacheCount >= PARSE_CACHE_MAX then
            local oldest = parseCacheOrder[parseCacheHead]
            if oldest ~= nil then parseCache[oldest] = nil end
            parseCacheOrder[parseCacheHead] = key
            parseCacheHead = (parseCacheHead % PARSE_CACHE_MAX) + 1
        else
            local slot = ((parseCacheHead + parseCacheCount - 1) % PARSE_CACHE_MAX) + 1
            parseCacheOrder[slot] = key
            parseCacheCount = parseCacheCount + 1
        end
    end
    parseCache[key] = value
end

function Parser.ResetCache()
    clearParseCache(-1)
    return true
end

local _deps = { PC_Util, SurfaceRecovery, FollowUp, IntentClassifier, PatternMatcher }
require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticParser_Candidates"
require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticParser_Pipeline"

function Parser.Parse(text, options)
    options = type(options) == "table" and options or {}
    local clauseFrame = type(ClausePreParser) == "table"
        and type(ClausePreParser.Analyze) == "function"
        and ClausePreParser.Analyze(text, options.groupParticipants)
        or nil
    local hasClauseAudience = type(clauseFrame) == "table"
        and type(clauseFrame.audienceScope) == "table"
        and clauseFrame.audienceScope.scope ~= nil
        and clauseFrame.audienceScope.scope ~= "DEFAULT"
    local addr = nil
    local parseText = text
    if (type(options.groupParticipants) == "table" or type(options.groupFloor) == "table")
        and type(GroupAddressing) == "table" and type(GroupAddressing.Resolve) == "function"
    then
        addr = GroupAddressing.Resolve(text, options.groupParticipants, options.groupFloor, options)
        if not hasClauseAudience
            and addr and type(addr.cleanedText) == "string" and addr.cleanedText ~= ""
        then
            parseText = addr.cleanedText
        end
    end
    local bundle = Parser.ParseCandidates(parseText, options)
    if type(bundle) == "table" and type(bundle.selected) == "table"
        and type(bundle.selected.ir) == "table"
    then
        local cloned = IR.Clone(bundle.selected.ir)
        if type(cloned) == "table" and (addr or clauseFrame) then
            cloned.extensions = type(cloned.extensions) == "table" and cloned.extensions or {}
            if addr then
                cloned.extensions.addressing = addr
                if addr.broadcast then cloned.extensions.groupBroadcast = true end
                if addr.targetID ~= nil then cloned.extensions.vocativeTargetID = addr.targetID end
                if addr.referencedActorID ~= nil then cloned.extensions.referencedActorID = addr.referencedActorID end
            end
            if clauseFrame then
                applyClauseFrameToIR(cloned, clauseFrame)
            end
        end
        return cloned
    end

    local normalized = Normalizer.Normalize(parseText, options)
    local symbols = ConceptMatcher.Build(normalized, {
        enableFuzzy = false,
    })
    local analysis = ConceptMatcher.Analysis(normalized, symbols)
    local diagnostics = baseDiagnostics(normalized, symbols)
    diagnostics.fuzzyMatch = analysis.fuzzyMatch == true
    diagnostics.correctedTokens = analysis.fuzzyMatches or {}
    diagnostics.recommendedRoute = Confidence.Route(0, options.thresholds)
    diagnostics.coverage = 0
    if type(bundle) == "table" then
        diagnostics.candidateSelection = IR.Clone(bundle.diagnostics) or {}
    end

    return IR.New({
        rawText = normalized.rawText,
        normalizedText = normalized.normalizedText,
        confidence = 0,
        diagnostics = diagnostics,
        analysis = analysis,
        provenance = {
            provider = "lua",
            parser = "deterministic",
        },
    })
end

function Parser.RecognizeConcepts(text, options)
    local normalized = Normalizer.Normalize(text, options)
    local symbols = ConceptMatcher.Build(normalized, options)
    return ConceptMatcher.Analysis(normalized, symbols)
end

return Parser
