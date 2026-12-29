-- Unified Interactive Social Turn Authority (E1 + E5).
-- Single Core social-act mutation + PAD Feeling + ConversationGist + Utility Outcome
-- pipeline shared by PsychopatzCore, ProjectHoomans, DynamicTrading, and sandbox_worker.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero OnTick, zero split systems).

local RingCache = require "PsychopatzCore/Collections/PC_RingCache"
local SocialActRegistry = require "PsychopatzCore/ConvoEngine/Social/SocialActRegistry"
local SocialConsequences = require "PsychopatzCore/Actors/PsychopatzSocialConsequences"
local SocialApology = require "PsychopatzCore/Actors/PsychopatzSocialApology"
local Feeling = require "PsychopatzCore/Actors/PsychopatzFeeling"
local Personality = require "PsychopatzCore/Actors/PsychopatzActorPersonality"
local SessionMemory = require "PsychopatzCore/ConvoEngine/ConvoSessionMemory"
local SocialUtility = require "PsychopatzCore/ConvoEngine/TurnPipeline_Social_Utility"

local SocialTurn = {}

local MAX_RECENT_TURNS = 32
SocialTurn._recentTurnCache = SocialTurn._recentTurnCache or RingCache.NewMap(MAX_RECENT_TURNS)

local function seenTurnKey(key)
    return type(key) == "string" and key ~= "" and SocialTurn._recentTurnCache:Has(key)
end

local function recordTurnKey(key)
    if type(key) ~= "string" or key == "" then return end
    SocialTurn._recentTurnCache:Put(key, true)
end

function SocialTurn.ResetDedup()
    SocialTurn._recentTurnCache:Clear()
end

local function clamp(v, lo, hi)
    local n = tonumber(v) or 0
    if n < lo then return lo end
    if n > hi then return hi end
    return n
end

local function slotValue(slots, key)
    if type(slots) ~= "table" then return nil end
    local v = slots[key]
    return type(v) == "table" and v.value or v
end

local function resolveActID(ir, branch, explicitActID)
    if type(explicitActID) == "string" and explicitActID ~= "" then return string.upper(explicitActID) end
    local b = tostring(branch or "")
    if b == "GIFT_SELECTION_REQUIRED" or b == "PEACE_OFFERING_RADIO"
        or b == "GIFT_NOT_FOUND" or b == "GIFT_RADIO_BLOCKED"
        or b == "GIFT_AMBIGUOUS" or b == "GIFT_PICKER"
        or b == "GIFT_ROTTEN_BACKFIRE"
    then return nil end
    if type(ir) == "table" then
        if ir.topic == "peace_offering" or ir.subject == "PEACE_OFFERING" then return nil end
        local sc = type(ir.socialContext) == "table" and ir.socialContext or nil
        if sc and sc.selfDirected == true then return "SELF_REFLECTION" end
        if sc and sc.worldDirected == true then return "COMPLAIN" end
        local kind = string.lower(tostring(slotValue(ir.slots, "insultKind") or ""))
        if kind == "hate_speech" then return "HATE_SPEECH" end
        if kind == "vile_harassment" then return "VILE_HARASSMENT" end
        local intentU = string.upper(tostring(ir.intent or ""))
        local saU = string.upper(tostring(ir.speechAct or ""))
        if intentU == "DEESCALATE" or saU == "DEESCALATE" then return "DEESCALATE" end
        if intentU == "APOLOGIZE" or saU == "APOLOGIZE" or saU == "APOLOGY" then return "APOLOGIZE" end
        local regAct = SocialActRegistry.ResolveFromIR(ir)
        if type(regAct) == "table" and regAct.id then return regAct.id end
        if saU ~= "" and saU ~= "QUESTION" and saU ~= "INFORM" and saU ~= "UNKNOWN" then
            if SocialActRegistry.IsRegistered(saU) then return saU end
        end
    end
    if b == "THREAT_RECEIVED" then return "THREATEN" end
    if b == "HOSTILE_REMARK_RECEIVED" then return "HOSTILE_REMARK" end
    if b == "COMPLIMENT_RECEIVED" then return "COMPLIMENT" end
    if b == "DEESCALATE_REQUESTED" then return "DEESCALATE" end
    return nil
end

local CONSEQ_EVENT_BY_ACT = {
    VILE_HARASSMENT = { id = "insult", app = -12, resp = -10, fam = 1, hostility = 1, offense = "vile_harassment", sev = "severe" },
    HATE_SPEECH = { id = "insult", app = -14, resp = -10, fam = 1, hostility = 2, offense = "hate_speech", sev = "severe" },
    THREATEN = { id = "threat", app = -10, resp = -8, fam = 1, hostility = 2, offense = "threat", sev = "severe" },
    INSULT = { id = "insult", app = -4, resp = -3, fam = 1, hostility = 1, offense = "profanity", sev = "moderate" },
    HOSTILE_REMARK = { id = "insult", app = -3, resp = -2, fam = 1, hostility = 1, offense = "profanity", sev = "moderate" },
    MOCK = { id = "insult", app = -3, resp = -2, fam = 1, hostility = 1, offense = "profanity", sev = "mild" },
    APOLOGIZE = { id = "apology", app = 4, resp = 2, fam = 1, hostility = -1 },
    DEESCALATE = { id = "deescalate", app = 0, resp = 1, fam = 0, hostility = 0 },
    COMPLIMENT = { id = "compliment", app = 3, resp = 1, fam = 1, hostility = 0 },
    THANK = { id = "thank", app = 2, resp = 1, fam = 1, hostility = 0 },
    COMFORT = { id = "compliment", app = 4, resp = 1, fam = 1, hostility = 0, goodTag = "sincere_comfort" },
    GIFT = { id = "gift", app = 6, resp = 2, fam = 2, hostility = 0, goodTag = "shared_food" },
    MEDICAL_AID = { id = "medical_aid", app = 12, resp = 8, fam = 4, hostility = 0, goodTag = "healed_me" },
    SAVED = { id = "saved", app = 18, resp = 14, fam = 5, hostility = 0, goodTag = "saved_in_combat" },
    FLIRT = { id = "compliment", app = 2, resp = 0, fam = 1, hostility = 0 },
    JOKE = { id = "compliment", app = 2, resp = 0, fam = 1, hostility = 0 },
    EXPRESS_LOVE = { id = "compliment", app = 4, resp = 1, fam = 2, hostility = 0 },
    MISS_YOU = { id = "compliment", app = 3, resp = 1, fam = 2, hostility = 0 },
}

function SocialTurn.ApplyInteractiveSocialTurn(opts)
    if type(opts) ~= "table" then return nil end
    local actor = opts.actor
    local actorID = tostring(opts.actorID or (type(actor) == "table" and (actor.actorID or actor.id)) or "")
    local targetKey = tostring(opts.targetKey or "player:local")
    local ir = type(opts.ir) == "table" and opts.ir or nil
    local actID = resolveActID(ir, opts.branch, opts.actID)
    if actorID == "" or not actID then return nil end

    local dedupKey = opts.turnKey and (actorID .. "::" .. targetKey .. "::" .. tostring(opts.turnKey)) or nil
    if dedupKey and seenTurnKey(dedupKey) then
        local curGist = SessionMemory.GetGist(actorID, targetKey)
        local wh = tonumber(opts.worldAgeHours) or 0
        local curFeeling = Feeling.Resolve(actor or actorID, {
            actorID = actorID, targetKey = targetKey, relationship = opts.relationship, gist = curGist, worldAgeHours = wh,
        }, { worldAgeHours = wh, targetKey = targetKey, gist = curGist })
        return {
            actID = actID, deduplicated = true, deltas = { approval = 0, respect = 0, familiarity = 0 },
            gist = curGist, feeling = curFeeling, pad = curFeeling and curFeeling.pad or nil,
            legacyMood = curFeeling and curFeeling.legacyMood or "calm",
            stance = curFeeling and curFeeling.stance or "neutral",
        }
    end
    if dedupKey then recordTurnKey(dedupKey) end

    local spec = CONSEQ_EVENT_BY_ACT[actID]
    local rel = type(opts.relationship) == "table" and opts.relationship or nil
    local socialState = type(opts.socialState) == "table" and opts.socialState
        or (type(actor) == "table" and type(actor.social) == "table" and actor.social) or nil
    local nowHours = tonumber(opts.worldAgeHours) or 0
    local insultKind = string.lower(tostring(opts.insultKind or slotValue(ir and ir.slots, "insultKind") or ""))
    local insultSev = string.lower(tostring(opts.insultSeverity or slotValue(ir and ir.slots, "insultSeverity") or ""))
    if insultKind == "vile_harassment" then actID, spec = "VILE_HARASSMENT", CONSEQ_EVENT_BY_ACT.VILE_HARASSMENT
    elseif insultKind == "hate_speech" then actID, spec = "HATE_SPEECH", CONSEQ_EVENT_BY_ACT.HATE_SPEECH end

    local prevGist = SessionMemory.GetGist(actorID, targetKey)
    local curPad = Feeling.GetPAD(actor or actorID, targetKey, { actorID = actorID, relationship = rel, worldAgeHours = nowHours }, nowHours)
    local prof = Personality and type(Personality.Resolve) == "function" and Personality.Resolve(actor) or nil
    local axes = (type(prof) == "table" and type(prof.axes) == "table") and prof.axes or {}

    local apologyEval, deescalateInfo, dApp, dResp, dFam, hostDelta = nil, nil, 0, 0, 0, 0
    local applyMut = opts.applyStatMutation ~= false
    local turnNum = tonumber(opts.turnNumber or opts.turnCount) or 0

    if actID == "APOLOGIZE" then
        local lastAp = prevGist and tonumber(prevGist.lastApologyTurn) or 0
        local isSpam = (lastAp > 0 and turnNum > 0 and (turnNum - lastAp) <= 1)
        -- Cooling bonus from prior gaveSpace only when real time (>= 1h) elapsed; zero instant amnesty.
        local gistForAp = prevGist
        if type(prevGist) == "table" and prevGist.gaveSpace == true then
            local elapsedSpace = nowHours - (tonumber(prevGist.updatedAtHours) or nowHours)
            if elapsedSpace < 1.0 then
                gistForAp = {
                    unresolvedOffense = prevGist.unresolvedOffense, offenseCount = prevGist.offenseCount,
                    offenseSeverity = prevGist.offenseSeverity, tension = prevGist.tension, gaveSpace = false,
                }
            end
        end
        apologyEval = SocialApology.Evaluate(actor, rel, opts.apologyTopic, {
            actorSocial = socialState, targetKey = targetKey, rawText = opts.rawText,
            pad = curPad, gist = gistForAp, bond = rel and rel.bond or opts.bond,
            bondClass = opts.bondClass, isEstranged = opts.isEstranged,
            role = type(actor) == "table" and (actor.role or actor.archetypeID) or opts.role,
            apologySpam = isSpam,
            prevApologyEarned = (prevGist and prevGist.lastApologyEarned == true) or false,
            fedUp = opts.fedUp == true or (rel and (tonumber(rel.hostilityCount) or 0) >= 3)
                or (prevGist and prevGist.offenseSeverity == "severe"),
            baseApproval = 4, baseRespect = 2,
        })
        dApp, dResp = tonumber(apologyEval and apologyEval.approvalDelta) or 0, tonumber(apologyEval and apologyEval.respectDelta) or 0
        dFam = (apologyEval and apologyEval.outcome ~= "no_grievance" and apologyEval.outcome ~= "unforgivable" and apologyEval.outcome ~= "apology_spam") and 1 or 0
        if apologyEval and apologyEval.resetsHostility == true then hostDelta = -99 end
    elseif actID == "DEESCALATE" then
        deescalateInfo = SocialUtility.ResolveDeescalateCooling(actor, axes, curPad, rel, prevGist, opts)
        dApp, dResp, dFam, hostDelta = 0, 1, 0, 0
    elseif spec then
        local baseApp, baseResp, baseFam = spec.app, spec.resp, spec.fam
        if actID == "INSULT" and insultSev == "severe" then baseApp, baseResp = -10, -7
        elseif actID == "INSULT" and insultSev == "mild" then baseApp, baseResp = -3, -2 end
        local computed = SocialConsequences.ComputeDelta(actor, spec.id, { approval = baseApp, respect = baseResp, familiarity = baseFam })
        if actID == "VILE_HARASSMENT" or actID == "HATE_SPEECH" or (actID == "INSULT" and insultSev == "severe") then
            local mult = (type(computed) == "table" and tonumber(computed.multiplier)) or 1.0
            dApp, dResp, dFam = math.ceil(baseApp * mult - 0.5), math.ceil(baseResp * mult - 0.5), baseFam
        elseif type(computed) == "table" then
            dApp, dResp, dFam = tonumber(computed.approval) or baseApp, tonumber(computed.respect) or baseResp, tonumber(computed.familiarity) or baseFam
        else dApp, dResp, dFam = baseApp, baseResp, baseFam end
        hostDelta = tonumber(spec.hostility) or 0
        if actID == "GIFT" and (opts.spoiled == true or opts.repulsive == true) then dApp, dResp, hostDelta = -8, -6, 1 end
    end

    if applyMut and rel then
        rel.approval = clamp((tonumber(rel.approval) or 0) + dApp, -100, 100)
        rel.respect = clamp((tonumber(rel.respect) or 0) + dResp, -100, 100)
        rel.familiarity = clamp((tonumber(rel.familiarity) or 0) + dFam, 0, 100)
        rel.hostilityCount = math.max(0, (tonumber(rel.hostilityCount) or 0) + hostDelta)
        rel.targetKey = rel.targetKey or targetKey
    end

    -- Update Tier-2 ConversationGist (survives cleared chat, 0 extra save bytes!)
    local gist = prevGist
    if actID == "DEESCALATE" then
        gist = SessionMemory.UpdateGist(actorID, targetKey, {
            deescalate = true, gaveSpace = true,
            tensionDrop = deescalateInfo and deescalateInfo.tensionDrop or 15,
            worldAgeHours = nowHours,
        })
    elseif spec and spec.offense then
        local sev = (insultSev == "severe" or insultSev == "moderate" or insultSev == "mild") and insultSev or spec.sev
        if actID == "VILE_HARASSMENT" or actID == "HATE_SPEECH" or actID == "THREATEN" then sev = "severe" end
        gist = SessionMemory.UpdateGist(actorID, targetKey, {
            offense = spec.offense, severity = sev, offenseRef = opts.offenseRef, worldAgeHours = nowHours,
        })
    elseif actID == "APOLOGIZE" and apologyEval then
        local reconciled = (apologyEval.outcome == "accepted" or apologyEval.outcome == "matched_specific")
        local partial = (apologyEval.outcome == "needs_gift_or_deed" and (tonumber(apologyEval.approvalDelta) or 0) >= 2)
        local earned = (tonumber(apologyEval.approvalDelta) or 0) > 0
        if reconciled then
            gist = SessionMemory.UpdateGist(actorID, targetKey, {
                apologyAccepted = true, clearOffense = apologyEval.canClearFedUp == true,
                tensionDrop = 45, lastApologyTurn = turnNum, lastApologyEarned = earned, worldAgeHours = nowHours,
            })
        elseif partial then
            gist = SessionMemory.UpdateGist(actorID, targetKey, {
                apologyAccepted = true, tensionDrop = 22, lastApologyTurn = turnNum, lastApologyEarned = earned, worldAgeHours = nowHours,
            })
        elseif prevGist then
            gist = SessionMemory.UpdateGist(actorID, targetKey, {
                lastTone = "tense", playerStance = "polite", lastApologyTurn = turnNum, lastApologyEarned = false, worldAgeHours = nowHours,
            })
        end
    elseif spec and spec.goodTag and opts.spoiled ~= true and opts.repulsive ~= true then
        local isPeace = opts.isPeaceOffering == true or (actID == "GIFT" and prevGist and prevGist.unresolvedOffense ~= nil)
        gist = SessionMemory.UpdateGist(actorID, targetKey, {
            goodTurnTag = opts.goodTurnTag or spec.goodTag, goodTurnRef = opts.goodTurnRef,
            apologyAccepted = isPeace or nil, tensionDrop = isPeace and 35 or 15, worldAgeHours = nowHours,
        })
    end

    local compacted = false
    if socialState and gist then
        compacted = SessionMemory.CompactGistToSocial(actorID, targetKey, socialState, nowHours) == true
    end

    local curHostility = (rel and tonumber(rel.hostilityCount)) or (gist and tonumber(gist.offenseCount)) or 0
    local curApproval = rel and (tonumber(rel.approval) or 0) or (tonumber(opts.approval) or 0)
    local curRespect = rel and (tonumber(rel.respect) or 0) or (tonumber(opts.respect) or 0)
    local curFam = rel and (tonumber(rel.familiarity) or 0) or (tonumber(opts.familiarity) or 0)
    local isFedUp = (opts.fedUp == true) or (curHostility >= 3) or (curApproval <= -35)
        or (actID == "HATE_SPEECH") or (actID == "VILE_HARASSMENT" and curHostility >= 2)
    if apologyEval and apologyEval.canClearFedUp == true then isFedUp = false end

    Feeling.RecordStimulus(actor or actorID, targetKey, {
        actor = actor, actorID = actorID, actID = actID,
        bond = (rel and rel.bond) or opts.bond,
        bondClass = opts.bondClass, bondKind = opts.bondKind, isEstranged = opts.isEstranged,
        role = type(actor) == "table" and (actor.role or actor.archetypeID) or opts.role,
        insultKind = insultKind ~= "" and insultKind or nil,
        insultSeverity = insultSev ~= "" and insultSev or (spec and spec.sev or nil),
        offenseCount = gist and gist.offenseCount or curHostility,
        hostilityCount = curHostility, fedUp = isFedUp,
        apologyOutcome = apologyEval and apologyEval.outcome or nil,
        apologyAccepted = apologyEval and (apologyEval.outcome == "accepted" or apologyEval.outcome == "matched_specific") or nil,
        specificMatch = apologyEval and apologyEval.specificMatch == true or nil,
        deescalateDA = deescalateInfo and deescalateInfo.dA or nil,
        deescalateDV = deescalateInfo and deescalateInfo.dV or nil,
        isPeaceOffering = opts.isPeaceOffering == true or (actID == "GIFT" and prevGist and prevGist.unresolvedOffense ~= nil),
        spoiled = opts.spoiled == true, repulsive = opts.repulsive == true,
        patienceLevel = opts.patienceLevel, approval = curApproval, respect = curRespect,
        familiarity = curFam, relationship = rel, worldAgeHours = nowHours,
    })

    local resolvedFeeling = Feeling.Resolve(actor or actorID, {
        actorID = actorID, targetKey = targetKey, approval = curApproval, respect = curRespect,
        familiarity = curFam, relationship = rel, hostilityCount = curHostility, fedUp = isFedUp,
        patienceLevel = opts.patienceLevel, gist = gist, worldAgeHours = nowHours,
    }, { worldAgeHours = nowHours, targetKey = targetKey, gist = gist })

    local padV = resolvedFeeling and resolvedFeeling.pad and resolvedFeeling.pad.v or 0
    local coherent = Feeling.ProjectCoherentState(
        resolvedFeeling and resolvedFeeling.pad or nil, gist, rel, rel and rel.bond or nil, actor,
        {
            feeling = resolvedFeeling and resolvedFeeling.feeling or nil,
            feelingIntensity = resolvedFeeling and resolvedFeeling.feelingIntensity or nil,
            approval = curApproval, respect = curRespect, familiarity = curFam,
            hostilityCount = curHostility,
            hostileCutoff = isFedUp or (padV <= -70) or (curApproval <= -40),
            role = type(actor) == "table" and (actor.role or actor.archetypeID) or nil,
        }
    )
    local hostileCutoff = coherent.isCutoff == true or isFedUp or (padV <= -70) or (curApproval <= -40)
    local isRadio = (string.lower(tostring(opts.channelMedium or opts.channel or "in_person")) == "radio")
    local escalationAction, escalationExit, threatOutcome, filteredCutoff, bondProfile = SocialUtility.ResolveEscalation(
        actID, isRadio, hostileCutoff, actor, axes, resolvedFeeling and resolvedFeeling.pad, rel, gist, opts
    )
    if filteredCutoff ~= nil then hostileCutoff = filteredCutoff end

    return {
        actID = actID, deltas = { approval = dApp, respect = dResp, familiarity = dFam },
        apologyEvaluation = apologyEval, deescalateOutcome = deescalateInfo and deescalateInfo.id or nil,
        threatOutcome = threatOutcome, bondProfile = bondProfile, gist = gist, compactedToMemoryBank = compacted,
        feeling = resolvedFeeling, pad = resolvedFeeling and resolvedFeeling.pad or nil,
        legacyMood = coherent.legacyMood, stance = coherent.stance, route = coherent.route,
        canSmallTalk = coherent.canSmallTalk, fedUp = (coherent.legacyMood == "fed_up"),
        hostileCutoff = hostileCutoff, escalationAction = escalationAction, escalationExit = escalationExit,
        closeConversation = (actID == "DEESCALATE") or nil,
        closedReason = (actID == "DEESCALATE") and "deescalated" or nil,
        reconciled = (apologyEval and apologyEval.canReconcile == true) or nil,
        hostilityCount = curHostility,
    }
end

SocialActRegistry.RegisterConsequenceHook("PsychopatzCore.GistSync", function(ev)
    if type(ev) ~= "table" or not ev.actorID then return nil end
    local actID = string.upper(tostring(ev.actID or ""))
    local spec = CONSEQ_EVENT_BY_ACT[actID]
    local targetKey = tostring(ev.targetKey or "player:local")
    if actID == "DEESCALATE" then
        SessionMemory.UpdateGist(ev.actorID, targetKey, { deescalate = true, gaveSpace = true, tensionDrop = 15 })
    elseif spec and spec.offense then
        SessionMemory.UpdateGist(ev.actorID, targetKey, { offense = spec.offense, severity = spec.sev })
    elseif actID == "APOLOGIZE" and (ev.reconciled == true or ev.apologyOutcome == "accepted" or ev.apologyOutcome == "matched_specific") then
        SessionMemory.UpdateGist(ev.actorID, targetKey, { apologyAccepted = true, clearOffense = true })
    elseif spec and spec.goodTag then
        SessionMemory.UpdateGist(ev.actorID, targetKey, { goodTurnTag = spec.goodTag })
    end
    return nil
end, { order = 10 })

return SocialTurn
