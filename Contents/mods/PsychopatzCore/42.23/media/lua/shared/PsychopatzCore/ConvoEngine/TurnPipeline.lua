-- Unified Core Turn Pipeline Orchestrator (K5).
-- Wires ALL K3/K4 coherence, entity-linking, fact-provider, spoken-action,
-- mixed-initiative, apology, and missed-utterance modules through ONE shared
-- entrypoint used by BOTH live gameplay (ProjectHoomans / DynamicTrading) AND
-- convo_sandbox/sandbox_worker.lua.
-- Kahlua2-safe Lua 5.1; zero OnTick polling, zero extra ModData save bytes.

local WM = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory"
local Forms = require "PsychopatzCore/ConvoEngine/NLU/ConvoForms"
local Linker = require "PsychopatzCore/ConvoEngine/NLU/FuzzyEntityLinker"
local Reranker = require "PsychopatzCore/ConvoEngine/NLU/DialogueStateReranker"
local Facts = require "PsychopatzCore/ConvoEngine/Facts/ConvoFactsRegistry"
local MI = require "PsychopatzCore/ConvoEngine/MixedInitiative"
local Collector = require "PsychopatzCore/ConvoEngine/NLU/MissedUtteranceCollector"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Pipeline = PsychopatzCore.ConvoEngine.TurnPipeline or {}
PsychopatzCore.ConvoEngine.TurnPipeline = Pipeline

Pipeline.VERSION = 1

-- Pre-parse phase: fuzzy proper-noun linking + active slot-filling form check.
function Pipeline.PreParse(rawText, wm, ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local out = {
        rawText = tostring(rawText or ""),
        entityLinks = nil,
        formResult = nil,
    }
    if type(ctx.entitySources) == "table" and Linker and type(Linker.LinkText) == "function" then
        local links = Linker.LinkText(out.rawText, ctx.entitySources, 2)
        if type(links) == "table" and #links > 0 then
            out.entityLinks = links
        end
    end
    if wm and Forms and type(Forms.GetActiveForm) == "function" and Forms.GetActiveForm(wm) then
        local isDigression = (string.find(out.rawText, "?", 1, true) ~= nil)
        out.formResult = Forms.AdvanceForm(wm, out.rawText, isDigression)
    end
    return out
end

-- Fact-first grounded reply helper for live world-truth subjects/actions.
function Pipeline.ResolveGroundedFactReply(ir, ctx, wm)
    if type(ir) ~= "table" then return nil end
    ctx = type(ctx) == "table" and ctx or {}
    local action = string.upper(tostring(ir.action or ""))
    local subject = string.upper(tostring(ir.subject or ""))
    local topic = string.lower(tostring(ir.topic or ""))

    if action == "TACTICAL_ASSESS" or subject == "TACTICS" then
        local threat = Facts.Query("core.perception_threat", ctx, { ir = ir, workingMemory = wm })
        if threat and threat.available then
            local count = tonumber(threat.threatCount) or 0
            local bearingSuffix = (type(threat.bearing) == "string" and threat.bearing ~= "")
                and (" " .. threat.bearing) or ""
            if threat.recommendation == "retreat" then
                return "Too many out there (" .. tostring(count) .. bearingSuffix .. ") - we should fall back."
            elseif threat.recommendation == "cautious" then
                return "Counted " .. tostring(count) .. " nearby" .. bearingSuffix .. ". We can take them if we stay sharp."
            elseif threat.recommendation == "hold" then
                local noun = (count == 1) and "walker" or "walkers"
                return "Just " .. tostring(count) .. " " .. noun .. bearingSuffix .. " - we can handle that if we stay sharp."
            elseif threat.recommendation == "clear" then
                return "Looks clear for now - keep your eyes open."
            end
        end
        return "Quiet from where I'm standing - stay sharp and keep your eyes on the corners."
    end

    if subject == "THREAT" or topic == "road_danger" then
        local intel = Facts.Query("core.world_events_intel", ctx, ir)
        if intel and intel.available then
            if intel.provenance == "witnessed" then
                return "Saw it myself: " .. tostring(intel.summary)
            elseif intel.provenance == "rumor" then
                return "Word going around is: " .. tostring(intel.summary)
            end
        end
    end

    if action == "AMMO_CHECK" or subject == "AMMO" then
        local rd = Facts.Query("ph.inventory_readiness", ctx, ir)
        if rd and rd.available then
            local ammo = tonumber(rd.ammoCount) or 0
            local weapon = tostring(rd.primaryWeapon or "none")
            if weapon == "none" or weapon == "" then
                if ammo > 0 then
                    return "Got " .. tostring(ammo) .. " spare rounds on me, though I don't have a firearm readied."
                end
                return "Not carrying a firearm right now - no ammo on me."
            end
            if ammo <= 0 then
                return "Running dry on ammo for my " .. weapon .. " - nothing left in reserve."
            end
            return "Got " .. tostring(ammo) .. " rounds left for my " .. weapon .. "."
        end
        return "Haven't counted my spare rounds - assume I'm running light and save your shots."
    end

    if action == "WEAPON_CHECK" or subject == "WEAPON" then
        local rd = Facts.Query("ph.inventory_readiness", ctx, ir)
        if rd and rd.available then
            local weapon = tostring(rd.primaryWeapon or "none")
            if weapon ~= "none" and weapon ~= "" then
                return "Running with my " .. weapon .. " right now."
            end
            return "Nothing drawn right now - traveling light."
        end
        return "Just whatever I can swing if trouble gets close."
    end

    if action == "DIRECT_NEEDS_CHECK" then
        local rd = Facts.Query("ph.inventory_readiness", ctx, ir)
        if rd and rd.available then
            if rd.hunger >= 0.6 then return "Getting pretty hungry - could use some food soon." end
            if rd.thirst >= 0.6 then return "Parched out here - need water when we get a chance." end
            if rd.fatigue >= 0.7 then return "Running on fumes - could really use some sleep." end
            return "Doing alright on food, water, and rest for now."
        end
    end

    if action == "HAGGLE" or topic == "haggle" or topic == "market_rumors" or topic == "destination" then
        local mk = Facts.Query("dt.market_and_route", ctx, ir)
        if mk and mk.available then
            if topic == "destination" and mk.destination ~= "unknown" then
                return "Heading toward " .. tostring(mk.destination) .. " next - roads are rough."
            elseif topic == "market_rumors" then
                return tostring(mk.scarceCategory) .. " is running scarce right now, so prices are steep."
            end
        end
    end

    return nil
end

-- Post-decision phase: spoken action bridge, radio deflections, mixed-initiative,
-- apology mood clearing, and opt-in missed-utterance recording.
function Pipeline.PostDecision(rawText, ir, decision, wm, ctx, replyText)
    ctx = type(ctx) == "table" and ctx or {}
    decision = type(decision) == "table" and decision or {}
    local branch = tostring(decision.branch or "")
    local out = {
        reply = replyText,
        actionResult = nil,
        followUp = nil,
        apologyEvaluation = nil,
        factReply = nil,
    }

    -- 1. Opt-in missed-utterance collector (0 overhead when OFF)
    if (branch == "ASK_CLARIFICATION" or branch == "OOD_DEFLECT")
        and Collector and Collector.Enabled == true
    then
        Collector.Record(rawText, {
            role = ctx.actorRole or ctx.role or "unknown",
            channel = ctx.channelMedium or "face_to_face",
            branch = branch,
        })
    end

    -- 2. Spoken action bridge (PH / DT — safe nil check preserves DT_STANDALONE)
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

    -- 3. Live world-truth fact override for weak/generic replies
    local isGeneric = (out.reply == nil or out.reply == ""
        or out.reply == "Let me think about that."
        or out.reply == "Hard to say right now."
        or branch == "ASK_CLARIFICATION")
    if isGeneric then
        local fact = Pipeline.ResolveGroundedFactReply(ir, ctx, wm)
        if fact then
            out.factReply = fact
            out.reply = fact
        end
    end

    -- 4. Compound/emotion apology evaluation
    local Apology = PsychopatzCore and PsychopatzCore.SocialApology or nil
    if Apology and type(Apology.Evaluate) == "function"
        and type(ir) == "table" and type(ir.socialLead) == "table"
        and ir.socialLead.act == "APOLOGIZE"
    then
        local apEval = Apology.Evaluate(ctx.actor, ctx.relationship, nil, { rawText = rawText })
        if type(apEval) == "table" and apEval.outcome ~= "no_grievance" then
            out.apologyEvaluation = apEval
            if apEval.resetsHostility and type(ctx.relationship) == "table" then
                ctx.relationship.hostilityCount = 0
                if ctx.relationship.feeling == "annoyed" then
                    ctx.relationship.feeling = "calm"
                end
            end
        end
    end

    -- 5. Mixed-initiative proactive follow-up (cooldown-capped, calm turns only)
    if wm and MI and type(MI.MaybeFollowUp) == "function"
        and branch ~= "ASK_CLARIFICATION" and branch ~= "OOD_DEFLECT"
        and not (out.actionResult and out.actionResult.deflected)
    then
        local q = MI.MaybeFollowUp(wm, ir, ctx)
        if type(q) == "string" and q ~= "" and type(out.reply) == "string" and out.reply ~= "" then
            out.followUp = q
            out.reply = out.reply .. " " .. q
        end
    end

    -- 6. Clarify streak bookkeeping
    if wm and WM then
        if branch == "ASK_CLARIFICATION" or branch == "OOD_DEFLECT" then
            if type(WM.IncrementClarifyStreak) == "function" then WM.IncrementClarifyStreak(wm) end
        elseif type(WM.ResetClarifyStreak) == "function" then
            WM.ResetClarifyStreak(wm)
        end
    end

    return out
end

-- Expose reranker hook cleanly for callers using TurnPipeline as single entrypoint.
Pipeline.Rerank = Reranker and Reranker.Rerank or nil

return Pipeline
