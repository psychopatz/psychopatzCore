-- PsychopatzSemanticAutocomplete_Scoring: O(1) capability/channel gating,
-- grievance-aware repair boosting, item-slot focus inference, and fast pre-indexed scoring.
-- Kahlua2-safe Lua 5.1; <= 205 LOC.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Channel = require "PsychopatzCore/Conversation/PsychopatzConversationChannel"
local Semantics = PsychopatzCore.ConvoEngine.NLU
local Parser = Semantics.Parser
local Confidence = Semantics.Confidence
local Normalizer = Semantics.Normalizer
local Autocomplete = Semantics.Autocomplete
local Internal = Autocomplete.Internal
local trim = Internal.Trim

local REPAIR_INTENTS = {
    APOLOGIZE = true, DEESCALATE = true, WHY_MAD = true, HOW_TO_FIX = true, PEACE_OFFERING = true,
}
local SMALL_TALK_INTENTS = {
    GREET = true, JOKE = true, FLIRT = true, COMPLIMENT = true,
}
local SMALL_TALK_TOPICS = {
    small_talk = true, banter = true, humor = true, flirt = true, greeting = true,
}

function Internal.ResolveGateContext(options)
    options = type(options) == "table" and options or {}
    local ctx = type(options.context) == "table" and options.context or nil
    local hasExplicitContext = options.capabilities ~= nil
        or options.dtStandalone == true or options.profile == "dt_standalone"
        or options.mode ~= nil or options.channel ~= nil or options.strictCapabilities == true
        or (ctx ~= nil and (ctx.capabilities ~= nil or ctx.channel ~= nil or ctx.channelMedium ~= nil
            or ctx.conversationMode ~= nil or ctx.mode ~= nil or ctx.dtStandalone == true
            or ctx.traderRole ~= nil or ctx.role ~= nil or ctx.actorRole ~= nil))
        or (rawget(_G, "PNC") == nil and rawget(_G, "DTCommon") ~= nil)

    if not hasExplicitContext then
        return false, nil, "in_person"
    end

    local probe = {}
    if ctx then for k, v in pairs(ctx) do probe[k] = v end end
    if options.capabilities ~= nil then probe.capabilities = options.capabilities end
    if options.channel ~= nil then probe.channel = options.channel end
    if options.mode ~= nil then probe.mode = options.mode end
    if options.dtStandalone == true then probe.dtStandalone = true end
    if options.profile ~= nil then probe.profile = options.profile end
    -- Clear memoized cache on scratch probe so fresh options take effect immediately.
    probe._resolvedCapabilities = nil
    probe._resolvedCapKey = nil
    local capSet, resolved = Channel.ResolveForContext(probe)
    return true, capSet, (resolved and resolved.medium) or "in_person"
end

function Internal.IsAllowedByGate(meta, gatingEnabled, capSet, medium)
    if not gatingEnabled or type(meta) ~= "table" then return true end
    local reqCaps = meta.capabilitiesRequired
    if type(reqCaps) == "table" and #reqCaps > 0 then
        for i = 1, #reqCaps do
            if not Channel.HasCapabilityInSet(capSet, reqCaps[i]) then return false end
        end
    end
    local reqModes = meta.modes
    if type(reqModes) == "table" and #reqModes > 0 then
        local modeOk = false
        for i = 1, #reqModes do
            local m = string.lower(tostring(reqModes[i] or ""))
            if m == medium or (m == "face_to_face" and medium == "in_person") then
                modeOk = true; break
            end
        end
        if not modeOk then return false end
    end
    return true
end

function Internal.HasUnresolvedGrievance(options)
    local ctx = type(options) == "table" and type(options.context) == "table" and options.context or nil
    if not ctx then return false end
    if ctx.hasUnresolvedGrievance == true then return true end
    if type(ctx.gist) == "table" and ctx.gist.unresolvedOffense ~= nil then return true end
    if string.lower(tostring(ctx.feelingFamily or "")) == "aversive" and (tonumber(ctx.padV) or 0) <= -20 then
        return true
    end
    return false
end

function Internal.ApplyGrievanceBias(proposal, meta, hasGrievance)
    if not hasGrievance then return true end
    local intent = string.upper(tostring((meta and (meta.intent or meta.speechAct)) or proposal.intent or ""))
    local topic = string.lower(tostring((meta and meta.topic) or proposal.topic or ""))
    local lowerText = string.lower(tostring(proposal.replacement or proposal.label or ""))
    if REPAIR_INTENTS[intent]
        or string.find(lowerText, "sorry", 1, true) ~= nil
        or string.find(lowerText, "apolog", 1, true) ~= nil
        or string.find(lowerText, "peace offering", 1, true) ~= nil
        or string.find(lowerText, "make it right", 1, true) ~= nil
        or string.find(lowerText, "why are you mad", 1, true) ~= nil
    then
        proposal.priorBoost = (proposal.priorBoost or 0) + 0.25
        return true
    end
    if SMALL_TALK_INTENTS[intent] or SMALL_TALK_TOPICS[topic] then
        return false
    end
    return true
end

function Internal.InferItemFocusAndSlot(prefixRaw)
    local pl = string.lower(trim(prefixRaw))
    if pl == "" then return "either", false end
    local pClean = string.gsub(pl, "'", "")
    if string.find(pClean, "do you have", 1, true) or string.find(pClean, "got any", 1, true)
        or string.find(pClean, "have any", 1, true) or string.find(pClean, "what do you have", 1, true)
        or string.find(pClean, "show me", 1, true) or string.find(pClean, "can i get", 1, true)
        or string.find(pClean, "looking for", 1, true) or string.find(pClean, "want to buy", 1, true)
        or string.find(pClean, "sell me", 1, true) or string.match(pClean, "^buy%s*") or string.match(pClean, "^got%s+")
    then
        return "npc", true
    end
    if string.find(pClean, "heres", 1, true) or string.find(pClean, "here is", 1, true)
        or string.find(pClean, "here are", 1, true) or string.find(pClean, "here have", 1, true)
        or string.find(pClean, "here, have", 1, true) or string.find(pClean, "have some", 1, true)
        or string.find(pClean, "have a", 1, true) or string.find(pClean, "take this", 1, true)
        or string.find(pClean, "take these", 1, true) or string.find(pClean, "give you", 1, true)
        or string.find(pClean, "brought you", 1, true) or string.find(pClean, "peace offering", 1, true)
        or string.find(pClean, "want my", 1, true) or string.find(pClean, "you might need", 1, true)
        or string.find(pClean, "for you", 1, true) or string.find(pClean, "are you buying", 1, true)
        or string.find(pClean, "do you buy", 1, true) or string.find(pClean, "will you buy", 1, true)
        or string.find(pClean, "want to sell", 1, true) or string.match(pClean, "^give%s*")
        or string.match(pClean, "^gift%s*") or string.match(pClean, "^take%s+") or string.match(pClean, "^offer%s*")
        or string.match(pClean, "^hand%s+") or string.match(pClean, "^pass%s+") or string.match(pClean, "^share%s+")
        or string.match(pClean, "^sell%s+")
    then
        return "player", true
    end
    return "either", false
end

function Internal.ScoreProposalFast(proposal, idx, parseOptions, stats)
    local confMod = Semantics.Confidence or Confidence
    local normMod = Semantics.Normalizer or Normalizer
    local cleanRep = trim(proposal.replacement)
    local normRep = normMod and type(normMod.NormalizePhrase) == "function"
        and normMod.NormalizePhrase(cleanRep) or string.lower(cleanRep)

    -- Fast O(1) path: pre-indexed phrase/shortcut/suggestion metadata (0 parser calls).
    local meta = proposal._meta or (idx and idx.phraseMeta and idx.phraseMeta[normRep]) or nil
    if type(meta) == "table" and (meta.intent ~= nil or meta.action ~= nil or meta.topic ~= nil) then
        local conf = tonumber(meta.confidence) or 0.88
        proposal.confidence = conf
        proposal.confidenceBand = confMod and confMod.Band(conf) or "HIGH"
        proposal.intent = meta.intent
        proposal.speechAct = meta.speechAct or meta.intent
        proposal.action = meta.action
        proposal.topic = meta.topic
        proposal.rankScore = conf + (proposal.priorBoost or 0)
        if stats then stats.fastIndexed = stats.fastIndexed + 1 end
        return proposal
    end

    -- Fast O(1) path for single-word completion/autocorrect chips without a sentence prefix.
    if (proposal.kind == "word" or proposal.kind == "autocorrect" or proposal.kind == "participant")
        and not string.find(cleanRep, " ", 1, true)
    then
        local conf = (proposal.kind == "autocorrect") and 0.60 or 0.62
        proposal.confidence = conf
        proposal.confidenceBand = confMod and confMod.Band(conf) or "MEDIUM"
        proposal.rankScore = conf + (proposal.priorBoost or 0)
        if stats then stats.fastIndexed = stats.fastIndexed + 1 end
        return proposal
    end

    local parserMod = Semantics.Parser or Parser
    if stats then stats.parserCalls = stats.parserCalls + 1 end
    local bundle = parserMod and type(parserMod.ParseCandidates) == "function"
        and parserMod.ParseCandidates(proposal.replacement, parseOptions) or nil
    local sel = type(bundle) == "table" and bundle.selected or nil
    local ir = type(sel) == "table" and sel.ir or nil
    local conf = sel and (tonumber(sel.confidence) or 0) or 0
    proposal.confidence = conf
    proposal.confidenceBand = confMod and confMod.Band(conf) or "NONE"
    proposal.intent = ir and ir.intent or nil
    proposal.speechAct = ir and ir.speechAct or nil
    proposal.action = ir and ir.action or nil
    proposal.topic = ir and ir.topic or nil
    proposal.patternID = sel and sel.patternID or nil
    proposal.rankScore = conf + (proposal.priorBoost or 0)
    return proposal
end
