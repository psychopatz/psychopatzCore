-- Pluggable Spoken-Action Bridge registry & affective/affordance fallback resolver
-- for TurnPipeline (E7A). Cohesive <= 115 LOC slice; replaces hardcoded PNC/DTCommon globals.
-- Kahlua2-safe Lua 5.1; PC_Util.sort with static comparator.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local AffectScorer = require "PsychopatzCore/ConvoEngine/NLU/AffectiveFallbackScorer"
local SocialRouter = require "PsychopatzCore/ConvoEngine/SocialDefaultRouter"
local Normalizer = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticNormalizer"

local Bridges = {}

local function compareSpokenBridge(a, b)
    if a.priority ~= b.priority then return a.priority < b.priority end
    return a.id < b.id
end

function Bridges.attach(Pipeline)
    Pipeline._spokenActionBridges = Pipeline._spokenActionBridges or {}
    Pipeline._spokenActionBridgeList = Pipeline._spokenActionBridgeList or {}

    local function rebuild()
        local list, n = Pipeline._spokenActionBridgeList, 0
        for _, entry in pairs(Pipeline._spokenActionBridges) do n = n + 1; list[n] = entry end
        for i = #list, n + 1, -1 do list[i] = nil end
        if n > 1 then PC_Util.sort(list, compareSpokenBridge) end
    end

    function Pipeline.RegisterSpokenActionBridge(id, fn, priority)
        id = tostring(id or "")
        if id == "" or type(fn) ~= "function" then return false end
        Pipeline._spokenActionBridges[id] = {
            id = id, fn = fn, priority = tonumber(priority) or 50,
            boundaryLabel = "TurnPipeline.SpokenActionBridge:" .. id,
        }
        rebuild()
        return true
    end

    function Pipeline.UnregisterSpokenActionBridge(id)
        id = tostring(id or "")
        if not Pipeline._spokenActionBridges[id] then return false end
        Pipeline._spokenActionBridges[id] = nil
        rebuild()
        return true
    end

    function Pipeline.ListSpokenActionBridges()
        local out = {}
        local list = Pipeline._spokenActionBridgeList
        for i = 1, #list do out[i] = { id = list[i].id, priority = list[i].priority } end
        return out
    end

    function Pipeline.ResolveSpokenAction(ir, ctx)
        if type(ir) ~= "table" then return nil end
        if (ir.action == nil or ir.action == "")
            and (ir.subject == nil or ir.subject == "")
            and (ir.topic == nil or ir.topic == "")
        then
            return nil
        end
        local list = Pipeline._spokenActionBridgeList
        for i = 1, #list do
            local entry = list[i]
            local ok, res = pcall(entry.fn, ir, ctx)
            if ok and type(res) == "table" then return res end
        end
        return nil
    end

    function Pipeline.ResolveAffectiveOrAffordanceFallback(rawText, ir, branch, ctx)
        if type(rawText) ~= "string" or rawText == "" then return nil end
        local conf = type(ir) == "table" and (tonumber(ir.confidence) or 0) or 0
        if conf >= 0.60 and branch ~= "ASK_CLARIFICATION" and branch ~= "OOD_DEFLECT" then return nil end
        if branch ~= "ASK_CLARIFICATION" and branch ~= "OOD_DEFLECT" and conf > 0 then return nil end
        if not AffectScorer or not SocialRouter then return nil end

        ctx = type(ctx) == "table" and ctx or {}
        local norm = Normalizer and type(Normalizer.Normalize) == "function"
            and Normalizer.Normalize(rawText, {}) or nil

        local affNeed = type(AffectScorer.MatchSurvivalAffordance) == "function"
            and AffectScorer.MatchSurvivalAffordance(rawText, norm, { allowQuestions = true }) or nil
        if affNeed and affNeed.need then
            local causalReply, coherence = type(AffectScorer.ComposeCausalAdvice) == "function"
                and AffectScorer.ComposeCausalAdvice(affNeed, ctx) or nil, nil
            local merged = {}
            for k, v in pairs(ctx) do merged[k] = v end
            merged.affordanceNeed = affNeed.need
            local resolved = SocialRouter.Resolve({ intent = "SURVIVAL_AFFORDANCE", rawText = rawText }, merged, { salt = rawText })
            local finalReply = (type(causalReply) == "string" and causalReply ~= "") and causalReply
                or (resolved and resolved.text) or nil
            if type(finalReply) == "string" and finalReply ~= "" then
                return {
                    kind = "survival_affordance", need = affNeed.need,
                    condition = affNeed.condition, risk = affNeed.risk,
                    remedyItem = affNeed.remedyItem, remedyAction = affNeed.remedyAction,
                    searchRooms = affNeed.searchRooms, skill = affNeed.skill,
                    worldCoherence = coherence,
                    reply = finalReply,
                    poolID = resolved and resolved.poolID or "core.social.survival_affordance",
                    variantID = resolved and resolved.variantID or ("causal_" .. tostring(affNeed.condition or affNeed.need)),
                    branch = "SURVIVAL_AFFORDANCE", source = "TurnPipeline.SurvivalAffordance",
                }
            end
        end

        local aff = type(AffectScorer.Score) == "function" and AffectScorer.Score(rawText, norm) or nil
        if aff and aff.affectKind then
            if type(AffectScorer.ApplyToPAD) == "function" then
                AffectScorer.ApplyToPAD(aff, ctx.actor, ctx.targetKey, ctx)
            end
            local merged = {}
            for k, v in pairs(ctx) do merged[k] = v end
            merged.affectKind = aff.affectKind
            local keySubj = string.upper(tostring(aff.affectKind))
            local resolved = SocialRouter.Resolve({ intent = "AFFECT", subject = keySubj, rawText = rawText }, merged, { salt = rawText })
            if resolved and type(resolved.text) == "string" and resolved.text ~= "" then
                return {
                    kind = "affective_fallback", affectKind = aff.affectKind,
                    vadQuadrant = aff.vadQuadrant,
                    valence = aff.valence, arousal = aff.arousal, dominance = aff.dominance,
                    padDelta = aff.padDelta,
                    reply = resolved.text, poolID = resolved.poolID, variantID = resolved.variantID,
                    branch = "AFFECTIVE_FALLBACK", source = "TurnPipeline.AffectiveFallback",
                }
            end
        end
        return nil
    end

    local SKIP_PRIORITY_CAUSAL_BRANCHES = {
        GIFT_ACCEPTED = true, GIFT_PARTIAL_ACCEPTED = true, GIFT_NOT_FOUND = true,
        GIFT_RADIO_BLOCKED = true, GIFT_AMBIGUOUS = true, GIFT_PICKER = true,
        GIFT_ROTTEN_BACKFIRE = true, ACTION_OUT_OF_SCOPE = true,
        FAREWELL_ACKNOWLEDGED = true, GRIEVANCE_INTERRUPTION = true,
    }

    -- Priority causal survival advice & world-state coherence override so curated
    -- severe medical/hazard symptoms ("I got a deep cut", "generator's sputtering")
    -- aren't shadowed by generic buying_policy/base_chores patterns, and fridge FETCH
    -- orders warn when power has been dead >= 6 days.
    function Pipeline.ResolvePriorityCausalAdvice(rawText, ir, branch, ctx)
        if type(rawText) ~= "string" or rawText == "" or not AffectScorer then return nil end
        if SKIP_PRIORITY_CAUSAL_BRANCHES[tostring(branch or "")] then return nil end
        ctx = type(ctx) == "table" and ctx or {}
        local action = type(ir) == "table" and string.upper(tostring(ir.action or "")) or ""
        local topic = type(ir) == "table" and string.lower(tostring(ir.topic or "")) or ""

        if action == "" then
            if type(AffectScorer.MatchSurvivalAffordance) ~= "function"
                or type(AffectScorer.ComposeCausalAdvice) ~= "function"
            then return nil end
            local norm = Normalizer and type(Normalizer.Normalize) == "function"
                and Normalizer.Normalize(rawText, {}) or nil
            local aff = AffectScorer.MatchSurvivalAffordance(rawText, norm, { allowQuestions = true })
            if not aff or not aff.need then return nil end
            local shouldOverride = (aff.severity == "severe")
                or (branch == "GUARD_REFERRAL")
                or (topic == "buying_policy")
                or (topic == "base_chores")
            if not shouldOverride then return nil end
            local reply, coherence = AffectScorer.ComposeCausalAdvice(aff, ctx)
            if type(reply) == "string" and reply ~= "" then
                ctx.lastSurvivalAffordance = aff
                ctx.lastWorldCoherence = coherence
                return {
                    kind = "survival_affordance", need = aff.need,
                    condition = aff.condition, worldCoherence = coherence,
                    reply = reply, branch = "SURVIVAL_AFFORDANCE",
                    poolID = "core.social.survival_affordance",
                    variantID = "causal_" .. tostring(aff.condition or aff.need),
                    source = "TurnPipeline.CausalSurvival",
                }
            end
            return nil
        end

        if (action == "FETCH" or action == "SCAVENGE" or action == "PICKUP")
            and type(AffectScorer.ComposeFetchWorldWarning) == "function"
        then
            local warnReply, coherence = AffectScorer.ComposeFetchWorldWarning(rawText, ir, ctx)
            if type(warnReply) == "string" and warnReply ~= "" then
                ctx.lastWorldCoherence = coherence
                return {
                    kind = "world_coherence", worldCoherence = coherence,
                    reply = warnReply, branch = branch,
                    source = "TurnPipeline.WorldCoherence",
                }
            end
        end
        return nil
    end
end

return Bridges
