-- Unified Core Turn Pipeline Orchestrator (K5 + E1/E2/E3).
-- Wires coherence, entity-linking, fact-provider, spoken-action, mixed-initiative,
-- apology, Grievance Interruption Gate, positive-gist callback, warm-tail stripping,
-- and missed-utterance modules through ONE shared entrypoint across Core/PH/DT/sandbox.
-- Kahlua2-safe Lua 5.1; zero OnTick polling, zero extra ModData save bytes.

local WM = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory"
local Forms = require "PsychopatzCore/ConvoEngine/NLU/ConvoForms"
local Linker = require "PsychopatzCore/ConvoEngine/NLU/FuzzyEntityLinker"
local Reranker = require "PsychopatzCore/ConvoEngine/NLU/DialogueStateReranker"
local MI = require "PsychopatzCore/ConvoEngine/MixedInitiative"
local Collector = require "PsychopatzCore/ConvoEngine/NLU/MissedUtteranceCollector"
local AffectScorer = require "PsychopatzCore/ConvoEngine/NLU/AffectiveFallbackScorer"
local SocialRouter = require "PsychopatzCore/ConvoEngine/SocialDefaultRouter"
local Normalizer = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticNormalizer"
local SocialTurn = require "PsychopatzCore/ConvoEngine/TurnPipeline_Social"
local TurnFacts = require "PsychopatzCore/ConvoEngine/TurnPipeline_Facts"
local MicroPlanner = require "PsychopatzCore/ConvoEngine/MicroPlanner"
local EpistemicRef = require "PsychopatzCore/ConvoEngine/EpistemicReference"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Pipeline = PsychopatzCore.ConvoEngine.TurnPipeline or {}
PsychopatzCore.ConvoEngine.TurnPipeline = Pipeline

Pipeline.VERSION = 2
Pipeline.ResolveGroundedFactReply = TurnFacts.ResolveGroundedFactReply

local _dialogueMod, _repairLoaded
local function getDialogue()
    if _dialogueMod ~= nil then return _dialogueMod or nil end
    local dlg = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue
    if not dlg then
        local ok, loaded = pcall(require, "PsychopatzCore/ConvoEngine/Dialogue")
        dlg = (ok and type(loaded) == "table") and loaded or (PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue) or false
    end
    _dialogueMod = dlg
    return dlg or nil
end

function Pipeline.PreParse(rawText, wm, ctx)
    ctx = type(ctx) == "table" and ctx or {}
    if EpistemicRef and type(EpistemicRef.HydrateTurnTokens) == "function" then
        EpistemicRef.HydrateTurnTokens(ctx, ctx.tokens)
    end
    local out = { rawText = tostring(rawText or ""), entityLinks = nil, formResult = nil }
    if type(ctx.entitySources) == "table" and Linker and type(Linker.LinkText) == "function" then
        local links = Linker.LinkText(out.rawText, ctx.entitySources, 2)
        if type(links) == "table" and #links > 0 then out.entityLinks = links end
    end
    if wm and Forms and type(Forms.GetActiveForm) == "function" and Forms.GetActiveForm(wm) then
        out.formResult = Forms.AdvanceForm(wm, out.rawText, string.find(out.rawText, "?", 1, true) ~= nil)
    end
    return out
end

-- Affective & survival-affordance fallback strictly when no concrete intent matched (conf < 0.60).
function Pipeline.ResolveAffectiveOrAffordanceFallback(rawText, ir, branch, ctx)
    if type(rawText) ~= "string" or rawText == "" then return nil end
    local conf = type(ir) == "table" and (tonumber(ir.confidence) or 0) or 0
    if conf >= 0.60 and branch ~= "ASK_CLARIFICATION" and branch ~= "OOD_DEFLECT" then
        return nil
    end
    if branch ~= "ASK_CLARIFICATION" and branch ~= "OOD_DEFLECT" and conf > 0 then
        return nil
    end
    if not AffectScorer or not SocialRouter then return nil end

    ctx = type(ctx) == "table" and ctx or {}
    local norm = Normalizer and type(Normalizer.Normalize) == "function"
        and Normalizer.Normalize(rawText, {}) or nil

    local affNeed = type(AffectScorer.MatchSurvivalAffordance) == "function"
        and AffectScorer.MatchSurvivalAffordance(rawText, norm) or nil
    if affNeed and affNeed.need then
        local merged = {}
        for k, v in pairs(ctx) do merged[k] = v end
        merged.affordanceNeed = affNeed.need
        local resolved = SocialRouter.Resolve({ intent = "SURVIVAL_AFFORDANCE", rawText = rawText }, merged, { salt = rawText })
        if resolved and type(resolved.text) == "string" and resolved.text ~= "" then
            return {
                kind = "survival_affordance", need = affNeed.need, reply = resolved.text,
                poolID = resolved.poolID, variantID = resolved.variantID,
                branch = "SURVIVAL_AFFORDANCE", source = "TurnPipeline.SurvivalAffordance",
            }
        end
    end

    local aff = type(AffectScorer.Score) == "function" and AffectScorer.Score(rawText, norm) or nil
    if aff and aff.affectKind then
        local merged = {}
        for k, v in pairs(ctx) do merged[k] = v end
        merged.affectKind = aff.affectKind
        local keySubj = string.upper(tostring(aff.affectKind))
        local resolved = SocialRouter.Resolve({ intent = "AFFECT", subject = keySubj, rawText = rawText }, merged, { salt = rawText })
        if resolved and type(resolved.text) == "string" and resolved.text ~= "" then
            return {
                kind = "affective_fallback", affectKind = aff.affectKind, valence = aff.valence,
                reply = resolved.text, poolID = resolved.poolID, variantID = resolved.variantID,
                branch = "AFFECTIVE_FALLBACK", source = "TurnPipeline.AffectiveFallback",
            }
        end
    end
    return nil
end

local CONFLICT_INTENT_SET = { DEESCALATE = true, WHY_MAD = true, HOW_TO_FIX = true, PEACE_OFFERING = true }

local function resolveConflictIntent(ir, branch)
    if type(ir) == "table" then
        local iu = string.upper(tostring(ir.intent or ""))
        if CONFLICT_INTENT_SET[iu] then return iu end
        local su = string.upper(tostring(ir.speechAct or ""))
        if CONFLICT_INTENT_SET[su] then return su end
        local tu = string.upper(tostring(ir.topic or (type(ir.extensions) == "table" and ir.extensions.topic or "")))
        if CONFLICT_INTENT_SET[tu] then return tu end
        local sbu = string.upper(tostring(ir.subject or ""))
        if sbu == "GRIEVANCE_REASON" then return "WHY_MAD"
        elseif sbu == "GRIEVANCE_REMEDY" then return "HOW_TO_FIX"
        elseif sbu == "PEACE_OFFERING" then return "PEACE_OFFERING" end
    end
    if branch == "DEESCALATE_REQUESTED" then return "DEESCALATE"
    elseif branch == "GRIEVANCE_WHY_MAD" then return "WHY_MAD"
    elseif branch == "GRIEVANCE_HOW_TO_FIX" then return "HOW_TO_FIX"
    elseif branch == "PEACE_OFFERING_RADIO" or branch == "PEACE_OFFERING_RECEIVED" then return "PEACE_OFFERING" end
    return nil
end

local function isApologyTurn(ir, ctx)
    if type(ctx.socialTurnResult) == "table" and ctx.socialTurnResult.actID == "APOLOGIZE" then
        return true
    end
    if type(ir) ~= "table" then return false end
    local act = string.upper(tostring(ir.speechAct or ir.intent or ""))
    if act == "APOLOGIZE" or act == "APOLOGY" then return true end
    return type(ir.socialLead) == "table" and string.upper(tostring(ir.socialLead.act or "")) == "APOLOGIZE"
end

-- Post-decision phase: spoken actions, fact overrides, grievance interruption gate,
-- positive gist callbacks, apology reply resolution, warm-tail stripping, MI follow-up.
function Pipeline.PostDecision(rawText, ir, decision, wm, ctx, replyText)
    ctx = type(ctx) == "table" and ctx or {}
    decision = type(decision) == "table" and decision or {}
    local branch = tostring(decision.branch or "")
    local out = {
        reply = replyText,
        actionResult = nil,
        followUp = nil,
        apologyEvaluation = type(ctx.socialTurnResult) == "table" and ctx.socialTurnResult.apologyEvaluation or nil,
        factReply = nil,
        fallbackResult = nil,
        grievanceGate = nil,
        positiveGist = nil,
        strippedWarmTail = false,
    }

    if EpistemicRef and type(EpistemicRef.HydrateTurnTokens) == "function" then
        EpistemicRef.HydrateTurnTokens(ctx, ctx.tokens)
    end

    if (branch == "ASK_CLARIFICATION" or branch == "OOD_DEFLECT")
        and Collector and Collector.Enabled == true
    then
        Collector.Record(rawText, {
            role = ctx.actorRole or ctx.role or "unknown",
            channel = ctx.channelMedium or "face_to_face",
            branch = branch,
        })
    end

    local phBridge = PNC and PNC.ConvoEngine and PNC.ConvoEngine.SpokenActionBridge or nil
    if phBridge and type(phBridge.ResolveSpokenAction) == "function" then
        local res = phBridge.ResolveSpokenAction(ir, ctx)
        if res then
            out.actionResult = res
            if res.deflected and type(res.text) == "string" and res.text ~= "" then
                out.reply = res.text
            end
        end
    end
    local dtBridge = DTCommon and DTCommon.Conversation and DTCommon.Conversation.SpokenActionBridge or nil
    if not out.actionResult and dtBridge and type(dtBridge.ResolveSpokenAction) == "function" then
        local res = dtBridge.ResolveSpokenAction(ir, ctx)
        if res then
            out.actionResult = res
            if res.allowed == false and type(res.text) == "string" and res.text ~= "" then
                out.reply = res.text
            end
        end
    end

    -- Grievance Interruption Gate runs BEFORE generic/wellbeing fallbacks.
    if not out.actionResult and branch ~= "GRIEVANCE_INTERRUPTION"
        and MicroPlanner and type(MicroPlanner.EvaluateGrievanceGate) == "function"
    then
        local gate = MicroPlanner.EvaluateGrievanceGate(ir, ctx, ctx.tokens, rawText)
        if gate and gate.intercepted and type(gate.reply) == "string" and gate.reply ~= "" then
            out.grievanceGate = gate
            out.reply = gate.reply
            branch = gate.branch or "GRIEVANCE_INTERRUPTION"
        end
    end

    -- Live world-truth fact override for weak/generic replies.
    local isGeneric = (out.reply == nil or out.reply == ""
        or out.reply == "Let me think about that."
        or out.reply == "Hard to say right now."
        or branch == "ASK_CLARIFICATION")
    if not out.grievanceGate and isGeneric then
        local fact = TurnFacts.ResolveGroundedFactReply(ir, ctx, wm)
        if fact then
            out.factReply = fact
            out.reply = fact
        end
    end

    -- Survival affordance & distilled affective fallback (ONLY when no concrete intent matched).
    if not out.grievanceGate and not out.factReply and not out.actionResult
        and (branch == "ASK_CLARIFICATION" or branch == "OOD_DEFLECT")
    then
        local fb = Pipeline.ResolveAffectiveOrAffordanceFallback(rawText, ir, branch, ctx)
        if fb and type(fb.reply) == "string" and fb.reply ~= "" then
            out.fallbackResult = fb
            out.reply = fb.reply
            branch = fb.branch
        end
    end

    -- Closed 5-act conflict-repair routing (DEESCALATE, WHY_MAD, HOW_TO_FIX, PEACE_OFFERING).
    local conflictIntent = resolveConflictIntent(ir, branch)
    if conflictIntent and SocialRouter and type(SocialRouter.Resolve) == "function" then
        local cIR = { intent = conflictIntent, rawText = rawText }
        local resolved = SocialRouter.Resolve(cIR, ctx, {
            tokens = ctx.tokens,
            salt = tostring(ctx.actorID or ctx.npcID or "npc") .. ":" .. tostring(rawText or conflictIntent),
        })
        if resolved and type(resolved.text) == "string" and resolved.text ~= "" then
            out.reply = resolved.text
            out.conflictPoolID = resolved.poolID
            out.conflictVariantID = resolved.variantID
            out.conflictBranch = resolved.branch
            if conflictIntent == "DEESCALATE" then out.closeConversation = true end
            branch = resolved.branch or branch
        end
    end

    -- Earned apology evaluation & reply selection (prevents bare "sorry" getting generic accept).
    local Apology = PsychopatzCore and PsychopatzCore.SocialApology or nil
    if not conflictIntent and isApologyTurn(ir, ctx) then
        local apEval = out.apologyEvaluation
        if not apEval and Apology and type(Apology.Evaluate) == "function" then
            apEval = Apology.Evaluate(ctx.actor, ctx.relationship, nil, {
                rawText = rawText, targetKey = ctx.targetKey,
            })
        end
        if type(apEval) == "table" and apEval.outcome ~= "no_grievance" then
            out.apologyEvaluation = apEval
            if apEval.resetsHostility and type(ctx.relationship) == "table" then
                ctx.relationship.hostilityCount = 0
                if ctx.relationship.feeling == "annoyed" then ctx.relationship.feeling = "calm" end
            end
            if type(apEval.topic) == "string" and apEval.topic ~= "" then
                local dlg = getDialogue()
                if dlg and _repairLoaded == nil then
                    _repairLoaded = (type(dlg.HasPool) == "function" and dlg.HasPool("social.act.deescalate"))
                        or (pcall(require, "PsychopatzCore/Dialogue/Social/social_conflict_repair") == true)
                end
                if dlg and type(dlg.Select) == "function" then
                    local apCtx = {}
                    for k, v in pairs(ctx) do apCtx[k] = v end
                    apCtx.topic = apEval.topic
                    local salt = tostring(ctx.actorID or ctx.npcID or "npc") .. ":" .. tostring(rawText or "apology")
                    local line, vid = dlg.Select("social.act.apologize", apCtx, ctx.tokens, salt)
                    if type(line) == "string" and line ~= "" then
                        out.reply = line
                        out.apologyPoolID = "social.act.apologize"
                        out.apologyVariantID = vid
                    end
                end
            end
        end
    end

    -- Positive gist callback on warm wellbeing / greeting check-ins.
    if not conflictIntent and not out.grievanceGate and not out.actionResult and not out.apologyEvaluation
        and MicroPlanner and type(MicroPlanner.ApplyPositiveGistCallback) == "function"
    then
        local pos = MicroPlanner.ApplyPositiveGistCallback(out.reply, ir, ctx, ctx.tokens, rawText)
        if pos and pos.applied and type(pos.reply) == "string" and pos.reply ~= "" then
            out.positiveGist = pos
            out.reply = pos.reply
        end
    end

    -- Universal fallback tail-stripper, consistency guard & aversive/vulnerable re-voicing.
    if type(out.reply) == "string" and out.reply ~= "" and MicroPlanner then
        if type(MicroPlanner.StripWarmTails) == "function" then
            local stripped, didStrip = MicroPlanner.StripWarmTails(out.reply, ctx)
            out.reply, out.strippedWarmTail = stripped, (didStrip == true)
        end
        if type(MicroPlanner.GuardConsistency) == "function" then
            local guarded = MicroPlanner.GuardConsistency(out.reply, ctx, decision)
            if type(guarded) == "string" and guarded ~= "" then out.reply = guarded end
        end
        if type(MicroPlanner.RevoiceNeutralFallback) == "function" then
            local rv, didRv = MicroPlanner.RevoiceNeutralFallback(out.reply, ctx, tostring(ctx.actorID or ctx.npcID or "npc") .. ":" .. tostring(rawText or ""))
            if didRv and type(rv) == "string" and rv ~= "" then out.reply, out.revoicedFallback = rv, true end
        end
    end

    -- Mixed-initiative proactive follow-up (suppressed when aversive or unresolved grievance).
    local aversive = (type(ctx.gist) == "table" and ctx.gist.unresolvedOffense ~= nil)
        or (tonumber(ctx.padV) ~= nil and tonumber(ctx.padV) <= -15)
        or string.lower(tostring(ctx.feelingFamily or "")) == "aversive"
    if not aversive and not out.grievanceGate and wm and MI and type(MI.MaybeFollowUp) == "function"
        and branch ~= "ASK_CLARIFICATION" and branch ~= "OOD_DEFLECT"
        and not (out.actionResult and out.actionResult.deflected)
    then
        local q = MI.MaybeFollowUp(wm, ir, ctx)
        if type(q) == "string" and q ~= "" and type(out.reply) == "string" and out.reply ~= "" then
            out.followUp = q
            out.reply = out.reply .. " " .. q
        end
    end

    if wm and WM then
        if branch == "ASK_CLARIFICATION" or branch == "OOD_DEFLECT" then
            if type(WM.IncrementClarifyStreak) == "function" then WM.IncrementClarifyStreak(wm) end
        elseif type(WM.ResetClarifyStreak) == "function" then
            WM.ResetClarifyStreak(wm)
        end
    end

    return out
end

Pipeline.Rerank = Reranker and Reranker.Rerank or nil
Pipeline.ApplyInteractiveSocialTurn = SocialTurn.ApplyInteractiveSocialTurn
Pipeline.HydrateTokens = EpistemicRef and EpistemicRef.HydrateTurnTokens or nil

return Pipeline
