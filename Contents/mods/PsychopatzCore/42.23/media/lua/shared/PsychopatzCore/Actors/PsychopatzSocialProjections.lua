local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local Retention = require "PsychopatzCore/Actors/PsychopatzSocialRetention"
local SocialBonds = require "PsychopatzCore/Actors/PsychopatzSocialBonds"

PsychopatzCore = PsychopatzCore or {}

local existingActors = rawget(PsychopatzCore, "Actors")
local Projections = (type(existingActors) == "table" and rawget(existingActors, "SocialProjections"))
    or rawget(PsychopatzCore, "SocialProjections")
    or {}
if type(existingActors) == "table" then
    existingActors.SocialProjections = Projections
end
PsychopatzCore.SocialProjections = Projections

local Internal = {}
local function finiteNumber(value)
    value = tonumber(value)
    if value == nil or value ~= value
        or value == math.huge or value == -math.huge
    then
        return 0
    end
    return value
end

local function compareRankedMemory(a, b)
    if a.priority ~= b.priority then return a.priority > b.priority end
    if a.createdAt ~= b.createdAt then return a.createdAt > b.createdAt end
    if a.seq ~= b.seq then return a.seq > b.seq end
    return tostring(a.view and a.view.id or "") < tostring(b.view and b.view.id or "")
end

local function clamp(value, low, high)
    value = tonumber(value) or low
    if value ~= value or value == math.huge or value == -math.huge then
        return low
    end
    return math.max(low, math.min(high, value))
end

local function round3(value)
    value = tonumber(value) or 0
    return math.floor(value * 1000 + 0.5) / 1000
end

Internal.finiteNumber = finiteNumber
Internal.clamp = clamp
Internal.round3 = round3

do local _m = require "PsychopatzCore/Actors/PsychopatzSocialProjections_Circle"; _m(Projections, Internal) end
do local _m = require "PsychopatzCore/Actors/PsychopatzSocialProjections_Features"; _m(Projections, Internal) end

function Projections.ResolveState(relationship)
    if type(relationship) ~= "table" then return "unknown" end
    local app = tonumber(relationship.approval) or 0
    local resp = tonumber(relationship.respect) or 0
    local fam = tonumber(relationship.familiarity) or 0
    local current = tostring(relationship.state or "unknown")
    if fam <= 0 and app == 0 and resp == 0 and current == "unknown" then
        return "unknown"
    end
    if app <= -50 or (app <= -35 and resp <= -20) or (current == "enemy" and app < -25) then
        return "enemy"
    end
    if (app <= -15 and resp >= -10) or (current == "rival" and app < -5) then
        return "rival"
    end
    if (app >= 45 and fam >= 20) or (current == "friend" and app >= 25 and fam >= 15) then
        return "friend"
    end
    return "neutral"
end

function Projections.ResolveAttitude(approval, respect)
    local app = tonumber(approval) or 0
    local resp = tonumber(respect) or 0
    if app >= 25 and resp >= 25 then return "alliance" end
    if app >= 10 and resp >= 10 then return "fondness" end
    if resp >= 20 and app <= -10 then return "fear" end
    if app <= -25 and resp <= -20 then return "hostility" end
    if resp <= -20 then return "contempt" end
    if app <= -15 then return "disliked" end
    if resp >= 15 then return "respect" end
    return "neutral"
end

local compactMemoryView = Internal.compactMemoryView
local buildDecisionFeatures = Internal.buildDecisionFeatures
local resolveTargetIdentity = Internal.resolveTargetIdentity

function Projections.QueryCandidateProjection(state, target, options, lookupRelFn, getMemoriesFn)
    options = type(options) == "table" and options or {}
    local worldAgeHours = tonumber(options.worldAgeHours)
    local maxMemories = math.floor(clamp(options.maxMemories or 8, 0, 16))
    local rel, normalizedTarget = lookupRelFn(state, target)
    local socialRevision = tonumber(state and state.revision) or 0
    if not normalizedTarget then
        return nil, "target_key_invalid"
    end
    local targetIdentity = resolveTargetIdentity(options, rel, normalizedTarget)
    if not rel then
        local emptyDecision = buildDecisionFeatures({
            exists = false,
            state = state,
            relationshipRevision = 0,
            socialRevision = socialRevision,
        })
        if targetIdentity then
            emptyDecision.features.targetLifecycleStatus = targetIdentity.status
            emptyDecision.features.targetLifecycleRevision = targetIdentity.lifecycleRevision
            emptyDecision.features.historical = false
        end
        return {
            schemaVersion = 1,
            exists = false,
            targetKey = normalizedTarget,
            approval = 0,
            respect = 0,
            familiarity = 0,
            state = "unknown",
            previousState = "unknown",
            attitude = "neutral",
            revision = 0,
            relationshipRevision = 0,
            socialRevision = socialRevision,
            historical = false,
            historicalPin = false,
            targetLifecycleStatus = targetIdentity and targetIdentity.status or nil,
            targetLifecycleRevision = targetIdentity and targetIdentity.lifecycleRevision or nil,
            targetIdentity = targetIdentity,
            referenceMode = targetIdentity and targetIdentity.referenceMode or nil,
            lastEventAt = nil,
            grievanceScore = 0,
            assistanceScore = 0,
            directEvidenceCount = 0,
            witnessedEvidenceCount = 0,
            hearsayEvidenceCount = 0,
            anchorCount = 0,
            activeMemoryCount = 0,
            consolidatedEpisodeCount = 0,
            trustSignal = emptyDecision.trustSignal,
            grievancePressure = emptyDecision.grievancePressure,
            assistanceHistory = emptyDecision.assistanceHistory,
            familiaritySignal = emptyDecision.familiaritySignal,
            cautionSignal = emptyDecision.cautionSignal,
            provenanceConfidence = emptyDecision.provenanceConfidence,
            directWitness = emptyDecision.directWitness,
            hearsayOnly = emptyDecision.hearsayOnly,
            personality = emptyDecision.personality,
            features = emptyDecision.features,
            memories = {},
            extension = nil,
        }
    end

    local grievance, assistance = 0, 0
    local directCount, witnessedCount, hearsayCount = 0, 0, 0
    local anchorCount, activeCount, episodeCount = 0, 0, 0
    local topAnchorType, topAnchorTarget, topAnchorSalience = nil, nil, -1
    local ranked = {}

    local memories
    if type(getMemoriesFn) == "function" then
        memories = getMemoriesFn(state, normalizedTarget)
    else
        memories = rel.memories or {}
    end
    for _, mem in ipairs(memories or {}) do
        local str = Retention.CalculateMemoryStrength(mem, worldAgeHours)
        if str > 0 then
            activeCount = activeCount + 1
            local cls = Retention.EffectiveClass(mem)
            if cls == Retention.ANCHOR then
                anchorCount = anchorCount + 1
                local sal = Retention.MemorySalience(mem)
                if sal > topAnchorSalience then
                    topAnchorSalience = sal
                    topAnchorType = mem.type
                    topAnchorTarget = mem.subjectKey or mem.aboutKey
                end
            end
            local cnt = tonumber(mem.count) or 1
            episodeCount = episodeCount + cnt
            local mode = Retention.NormalizeSourceMode(mem.sourceMode, mem.knowledgeSource)
            if mode == "direct" then
                directCount = directCount + 1
            elseif mode == "witnessed" then
                witnessedCount = witnessedCount + 1
            elseif mode == "hearsay" then
                hearsayCount = hearsayCount + 1
            end
            local conf = clamp(tonumber(mem.confidence)
                or Retention.DefaultConfidence(mem.sourceMode, mem.knowledgeSource), 0, 1)
            local appEff = tonumber(mem.approvalEffect) or 0
            local respEff = tonumber(mem.respectEffect) or 0
            local weighted = (appEff + (respEff * 0.5)) * str * conf
            if weighted < 0 then
                grievance = grievance + math.abs(weighted)
            elseif weighted > 0 then
                assistance = assistance + weighted
            end
            if maxMemories > 0 then
                local priority = str * (Retention.MemorySalience(mem) / 100) * conf
                ranked[#ranked + 1] = {
                    view = compactMemoryView(mem, str),
                    priority = priority,
                    createdAt = tonumber(mem.createdAt) or 0,
                    seq = tonumber(mem.eventSequence) or 0,
                }
            end
        end
    end

    if #ranked > 1 then
        PCUtil.sort(ranked, compareRankedMemory)
    end

    local memoriesOut = {}
    for index = 1, math.min(maxMemories, #ranked) do
        memoriesOut[index] = ranked[index].view
    end

    local ext = nil
    if type(options.extensionID) == "string" and options.extensionID ~= ""
        and type(rel.extensions) == "table" and rel.extensions[options.extensionID] ~= nil
    then
        ext = Util.clone(rel.extensions[options.extensionID])
    end

    local approvalVal = tonumber(rel.approval) or 0
    local respectVal = tonumber(rel.respect) or 0
    local familiarityVal = tonumber(rel.familiarity) or 0
    local relRev = tonumber(rel.revision) or 0
    local decision = buildDecisionFeatures({
        exists = true,
        state = state,
        approval = approvalVal,
        respect = respectVal,
        familiarity = familiarityVal,
        grievance = grievance,
        assistance = assistance,
        directCount = directCount,
        witnessedCount = witnessedCount,
        hearsayCount = hearsayCount,
        anchorCount = anchorCount,
        activeCount = activeCount,
        episodeCount = episodeCount,
        relationshipRevision = relRev,
        socialRevision = socialRevision,
    })

    local resolvedState = (rel.state and rel.state ~= "") and rel.state or Projections.ResolveState(rel)
    local resolvedTargetStatus = (targetIdentity and targetIdentity.status) or rel.targetLifecycleStatus
    local resolvedTargetRev = (targetIdentity and targetIdentity.lifecycleRevision) or rel.targetLifecycleRevision
    decision.features.historical = rel.historical == true
    decision.features.targetLifecycleStatus = resolvedTargetStatus
    decision.features.targetLifecycleRevision = resolvedTargetRev
    local resolvedBond = nil
    if SocialBonds.IsActive(rel.bond) then
        resolvedBond = Util.clone(rel.bond)
    elseif type(rel.extensions) == "table"
        and type(rel.extensions.ProjectHoomans) == "table"
        and SocialBonds.IsActive(rel.extensions.ProjectHoomans.bond)
    then
        resolvedBond = SocialBonds.Normalize(rel.extensions.ProjectHoomans.bond, { omitEmpty = true })
    end

    return {
        schemaVersion = 1,
        exists = true,
        targetKey = normalizedTarget,
        approval = approvalVal,
        respect = respectVal,
        familiarity = familiarityVal,
        state = resolvedState,
        previousState = rel.previousState or "unknown",
        attitude = Projections.ResolveAttitude(approvalVal, respectVal),
        bond = resolvedBond,
        topAnchorType = topAnchorType,
        topAnchorTarget = topAnchorTarget,
        revision = relRev,
        relationshipRevision = relRev,
        socialRevision = socialRevision,
        historical = rel.historical == true,
        historicalPin = rel.historicalPin == true,
        historicalLabel = rel.historicalLabel,
        degradedLabel = rel.degradedLabel or rel.historicalLabel,
        targetLifecycleStatus = resolvedTargetStatus,
        targetLifecycleRevision = resolvedTargetRev,
        targetIdentity = targetIdentity,
        referenceMode = targetIdentity and targetIdentity.referenceMode or nil,
        lastEventAt = rel.lastEventAt,
        grievanceScore = grievance,
        assistanceScore = assistance,
        directEvidenceCount = directCount,
        witnessedEvidenceCount = witnessedCount,
        hearsayEvidenceCount = hearsayCount,
        anchorCount = anchorCount,
        activeMemoryCount = activeCount,
        consolidatedEpisodeCount = episodeCount,
        trustSignal = decision.trustSignal,
        grievancePressure = decision.grievancePressure,
        assistanceHistory = decision.assistanceHistory,
        familiaritySignal = decision.familiaritySignal,
        cautionSignal = decision.cautionSignal,
        provenanceConfidence = decision.provenanceConfidence,
        directWitness = decision.directWitness,
        hearsayOnly = decision.hearsayOnly,
        personality = decision.personality,
        features = decision.features,
        memories = memoriesOut,
        extension = ext,
    }
end

return Projections
