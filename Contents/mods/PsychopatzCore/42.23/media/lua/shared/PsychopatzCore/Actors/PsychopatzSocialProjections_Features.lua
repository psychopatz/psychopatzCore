-- Shared decision feature extraction, personality normalization, and target identity views.
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local Retention = require "PsychopatzCore/Actors/PsychopatzSocialRetention"

return function(_, Internal)
    local clamp = Internal.clamp
    local round3 = Internal.round3

    local PERSONALITY_DIMENSIONS = {
        "caution",
        "aggression",
        "forgiveness",
        "sociability",
        "materialism",
        "greed",
        "compassion",
        "bravery",
        "loyalty",
    }

    local function tableUsesScale100(tbl)
        if type(tbl) ~= "table" then return false end
        if tbl.scale == 100 then return true end
        for _, v in pairs(tbl) do
            if type(v) == "number" and v > 1 then return true end
        end
        return false
    end

    local function toUnit(raw, scale100)
        local n = tonumber(raw)
        if n == nil then return nil end
        if scale100 or n > 1 then n = n / 100 end
        return round3(clamp(n, 0, 1))
    end

    function Internal.compactMemoryView(memory, effStrength)
        return {
            id = memory.id,
            lastEventID = memory.lastEventID,
            type = memory.type or "event",
            retentionClass = Retention.EffectiveClass(memory),
            refStrength = memory.refStrength,
            aboutKey = memory.aboutKey,
            subjectKey = memory.subjectKey,
            degradedLabel = memory.degradedLabel,
            salience = Retention.MemorySalience(memory),
            effectiveStrength = effStrength,
            confidence = tonumber(memory.confidence)
                or Retention.DefaultConfidence(memory.sourceMode, memory.knowledgeSource),
            sourceMode = Retention.NormalizeSourceMode(memory.sourceMode, memory.knowledgeSource),
            sourceKey = memory.sourceKey,
            count = tonumber(memory.count) or 1,
            createdAt = memory.createdAt,
            firstCreatedAt = memory.firstCreatedAt,
            approvalEffect = tonumber(memory.approvalEffect) or 0,
            respectEffect = tonumber(memory.respectEffect) or 0,
            familiarityEffect = tonumber(memory.familiarityEffect) or 0,
            consolidationKey = memory.consolidationKey,
            shareable = memory.shareable == true,
        }
    end

    local function pickUnit(overrides, ov100, pers, pers100, key)
        if overrides[key] ~= nil then return toUnit(overrides[key], ov100) end
        if pers[key] ~= nil then return toUnit(pers[key], pers100) end
        return nil
    end

    local function normalizePersonality(state)
        local pers = type(state and state.personality) == "table" and state.personality or {}
        local overrides = type(state and state.personalityOverrides) == "table"
            and state.personalityOverrides or {}
        local pers100 = tableUsesScale100(pers)
        local ov100 = tableUsesScale100(overrides)
        local out = {}
        for _, dim in ipairs(PERSONALITY_DIMENSIONS) do
            local val = pickUnit(overrides, ov100, pers, pers100, dim)
            if val == nil and dim == "materialism" then
                val = pickUnit(overrides, ov100, pers, pers100, "greed")
            elseif val == nil and dim == "greed" then
                val = pickUnit(overrides, ov100, pers, pers100, "materialism")
            elseif val == nil and dim == "caution" then
                local b = pickUnit(overrides, ov100, pers, pers100, "bravery")
                if b ~= nil then val = round3(clamp(1 - b, 0, 1)) end
            elseif val == nil and dim == "bravery" then
                local c = pickUnit(overrides, ov100, pers, pers100, "caution")
                if c ~= nil then val = round3(clamp(1 - c, 0, 1)) end
            end
            out[dim] = val ~= nil and val or 0.5
        end
        for k, v in pairs(pers) do
            if out[k] == nil and type(k) == "string" and type(v) == "number" and k ~= "scale" then
                out[k] = toUnit(v, pers100) or 0.5
            end
        end
        for k, v in pairs(overrides) do
            if type(k) == "string" and type(v) == "number" and k ~= "scale" then
                out[k] = toUnit(v, ov100) or 0.5
            end
        end
        return out
    end

    function Internal.buildDecisionFeatures(params)
        local exists = params.exists == true
        local approval = tonumber(params.approval) or 0
        local respect = tonumber(params.respect) or 0
        local familiarity = tonumber(params.familiarity) or 0
        local grievance = tonumber(params.grievance) or 0
        local assistance = tonumber(params.assistance) or 0
        local directCount = tonumber(params.directCount) or 0
        local witnessedCount = tonumber(params.witnessedCount) or 0
        local hearsayCount = tonumber(params.hearsayCount) or 0
        local anchorCount = tonumber(params.anchorCount) or 0
        local activeCount = tonumber(params.activeCount) or 0
        local episodeCount = tonumber(params.episodeCount) or 0
        local relRev = tonumber(params.relationshipRevision) or 0
        local socialRev = tonumber(params.socialRevision) or 0
        local totalEvidenceCount = directCount + witnessedCount + hearsayCount

        local trustSignal = 0
        local grievancePressure = 0
        local assistanceHistory = 0
        local familiaritySignal = 0
        local cautionSignal = 0
        local provenanceConfidence = 0
        local directWitness = false
        local hearsayOnly = false

        if exists then
            trustSignal = round3(clamp(
                (approval * 0.45) + (respect * 0.35) + (familiarity * 0.20)
                + (assistance * 0.18) - (grievance * 0.65),
                -100,
                100
            ))
            grievancePressure = round3(clamp(grievance, 0, 100))
            assistanceHistory = round3(clamp(assistance, 0, 100))
            familiaritySignal = round3(clamp(familiarity, 0, 100))
            local evidenceCaution = directCount > 0 and 15 or (hearsayCount > 0 and 6 or 0)
            cautionSignal = round3(clamp(
                (grievance * 0.8) + evidenceCaution - (math.max(0, approval) * 0.15),
                0,
                100
            ))
            if totalEvidenceCount > 0 then
                provenanceConfidence = round3(clamp(
                    ((directCount * 1.0) + (witnessedCount * 0.85) + (hearsayCount * 0.55))
                    / totalEvidenceCount,
                    0,
                    1
                ))
            end
            directWitness = (directCount > 0 or witnessedCount > 0)
            hearsayOnly = (hearsayCount > 0 and directCount == 0 and witnessedCount == 0)
        end

        local personality = normalizePersonality(params.state)
        local features = {
            trustSignal = trustSignal,
            grievancePressure = grievancePressure,
            assistanceHistory = assistanceHistory,
            familiaritySignal = familiaritySignal,
            cautionSignal = cautionSignal,
            provenanceConfidence = provenanceConfidence,
            directWitness = directWitness,
            hearsayOnly = hearsayOnly,
            directEvidenceCount = directCount,
            witnessedEvidenceCount = witnessedCount,
            hearsayEvidenceCount = hearsayCount,
            anchorCount = anchorCount,
            activeMemoryCount = activeCount,
            consolidatedEpisodeCount = episodeCount,
            relationshipRevision = relRev,
            socialRevision = socialRev,
            personality = Util.clone(personality),
        }
        return {
            trustSignal = trustSignal,
            grievancePressure = grievancePressure,
            assistanceHistory = assistanceHistory,
            familiaritySignal = familiaritySignal,
            cautionSignal = cautionSignal,
            provenanceConfidence = provenanceConfidence,
            directWitness = directWitness,
            hearsayOnly = hearsayOnly,
            personality = personality,
            features = features,
        }
    end

    function Internal.resolveTargetIdentity(options, rel, normalizedTarget)
        local reg = type(options) == "table" and options.registry or nil
        local proj = (type(reg) == "table" and type(reg.ProjectIdentity) == "function")
            and reg:ProjectIdentity(normalizedTarget) or nil
        local status = (proj and proj.status)
            or (type(rel) == "table" and rel.targetLifecycleStatus)
            or nil
        local rev = (proj and proj.lifecycleRevision)
            or (type(rel) == "table" and rel.targetLifecycleRevision)
            or nil
        local label = type(rel) == "table"
            and (rel.degradedLabel or rel.historicalLabel)
            or nil
        if not status then return nil end

        local referenceMode = nil
        if status == "LIVE" then
            referenceMode = "LIVE_ENTITY"
        elseif status == "RETIRED" then
            referenceMode = "HISTORICAL_NAMED"
        elseif status == "FORGOTTEN" then
            referenceMode = (type(label) == "string" and label ~= "")
                and "LABEL_ONLY" or "ANONYMOUS"
        end

        return {
            ref = (proj and proj.ref) or normalizedTarget,
            status = status,
            referenceMode = referenceMode,
            lifecycleRevision = tonumber(rev) or 0,
            displayName = status ~= "FORGOTTEN" and (proj and proj.displayName or label) or nil,
            role = proj and proj.role or (status == "FORGOTTEN" and label or nil),
            degradedLabel = status == "FORGOTTEN" and (label or "someone") or nil,
            retiredAt = status == "RETIRED" and proj and proj.retiredAt or nil,
            reason = status == "RETIRED" and proj and proj.reason or nil,
        }
    end
end
