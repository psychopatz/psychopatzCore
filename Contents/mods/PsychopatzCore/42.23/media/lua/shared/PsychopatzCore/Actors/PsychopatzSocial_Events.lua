-- Authorized social event recording and policy/trait modulation for PsychopatzSocial.
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local Retention = require "PsychopatzCore/Actors/PsychopatzSocialRetention"
local Projections = require "PsychopatzCore/Actors/PsychopatzSocialProjections"

return function(Social, Internal)
    local bounded = Internal.bounded
    local targetKey = Internal.targetKey
    local hasRecentEvent = Internal.hasRecentEvent
    local resolveTargetKey = Internal.resolveTargetKey
    local normalizeRoleRefs = Internal.normalizeRoleRefs

    local function collectTraitSet(source, outSet)
        if type(source) ~= "table" then return end
        for i = 1, #source do
            local name = source[i]
            if type(name) == "string" and name ~= "" then
                outSet[string.lower(name)] = true
            end
        end
        for k, v in pairs(source) do
            if type(k) == "string" and v == true then
                outSet[string.lower(k)] = true
            elseif type(k) == "string" and type(v) == "string" and v ~= "" then
                outSet[string.lower(v)] = true
            end
        end
    end

    local function hasNullifyingTrait(state, event, nullifyingTraits)
        if type(nullifyingTraits) ~= "table" or #nullifyingTraits == 0 then
            return false
        end
        local actorSet = {}
        collectTraitSet(event and event.actorTraits, actorSet)
        collectTraitSet(state and state.traits, actorSet)
        collectTraitSet(state and state.personality and state.personality.traits, actorSet)
        for i = 1, #nullifyingTraits do
            local trait = nullifyingTraits[i]
            if type(trait) == "string" and trait ~= ""
                and actorSet[string.lower(trait)] == true
            then
                return true
            end
        end
        return false
    end

    local function resolvePolicyForEvent(event)
        if type(event.policy) == "table" then return event.policy end
        local policySvc = PsychopatzCore and PsychopatzCore.SocialPolicy
        if policySvc and type(policySvc.Resolve) == "function" then
            return policySvc.Resolve(event.type)
        end
        return nil
    end

    function Social.RecordAuthorizedEvent(state, event)
        if type(state) ~= "table" or type(event) ~= "table" then
            return nil, "event_required"
        end
        if event.authorized ~= true or event.authority ~= "server" then
            return nil, "server_authority_required"
        end
        local normalized = resolveTargetKey(event.targetKey)
        local eventID = event.eventID
        if not normalized then return nil, "target_key_invalid" end
        if state and state.aliases and state.aliases[normalized] then
            normalized = state.aliases[normalized]
        end
        if type(eventID) ~= "string" or eventID == "" then
            return nil, "event_id_required"
        end
        if hasRecentEvent(state, eventID) then return nil, "duplicate_event" end

        local policy = resolvePolicyForEvent(event)
        local nullifyingTraits = event.nullifyingTraits or (policy and policy.nullifyingTraits)
        if hasNullifyingTrait(state, event, nullifyingTraits) then
            state.recentEventIDs = state.recentEventIDs or {}
            state.recentEventIDs[#state.recentEventIDs + 1] = eventID
            while #state.recentEventIDs > Social.MAX_RECENT_EVENTS do
                table.remove(state.recentEventIDs, 1)
            end
            state.revision = (tonumber(state.revision) or 0) + 1
            return Util.clone(state)
        end
        local rawRetention = event.retentionClass or (policy and policy.retentionClass)
        local isPermanent = event.permanent == true or (policy and policy.permanent == true)
        local retentionClass = Retention.NormalizeClass(rawRetention, isPermanent)
        if rawRetention ~= nil and not retentionClass then
            return nil, "retention_class_invalid"
        end

        local rawRefStrength = event.refStrength
        if rawRefStrength == nil and policy and policy.refStrength ~= nil then
            rawRefStrength = policy.refStrength
        end
        local resolvedRefStrength
        if rawRefStrength ~= nil then
            local upper = type(rawRefStrength) == "string" and string.upper(rawRefStrength) or ""
            if not Retention.VALID_REF_STRENGTHS[upper] then
                return nil, "ref_strength_invalid"
            end
            resolvedRefStrength = upper
        else
            resolvedRefStrength = (retentionClass == Retention.ANCHOR or isPermanent)
                and Retention.REF_STRONG or Retention.REF_WEAK
        end

        local relationship, reason = Social.GetOrCreate(state, normalized)
        if not relationship then return nil, reason end

        local eventTime = event.createdAt or event.eventTime
        local worldAge = tonumber(event.worldAgeHours or eventTime)
        local cooldownHours = tonumber(event.cooldownHours or (policy and policy.cooldownHours))
        if cooldownHours and cooldownHours > 0 and worldAge ~= nil then
            local cdKey = tostring(event.cooldownKey or event.type or "event")
            local untilHours = relationship.cooldowns and tonumber(relationship.cooldowns[cdKey])
            if untilHours and worldAge < untilHours then
                return nil, "event_cooldown_active"
            end
            relationship.cooldowns = relationship.cooldowns or {}
            relationship.cooldowns[cdKey] = worldAge + cooldownHours
        end

        local baseEvent = Util.clone(event)
        if baseEvent.approvalDelta == nil and policy and policy.approvalDelta ~= nil then
            baseEvent.approvalDelta = policy.approvalDelta
        end
        if baseEvent.respectDelta == nil and policy and policy.respectDelta ~= nil then
            baseEvent.respectDelta = policy.respectDelta
        end
        if baseEvent.familiarityDelta == nil and policy and policy.familiarityDelta ~= nil then
            baseEvent.familiarityDelta = policy.familiarityDelta
        end
        local mod = Retention.ApplyPersonalityModulation(state.personality, baseEvent, policy)

        local appDelta = mod.approvalDelta
        local respDelta = mod.respectDelta
        local famDelta = mod.familiarityDelta

        local satCaps = event.saturationCaps or (policy and policy.saturationCaps)
        if type(satCaps) == "table" then
            local satKey = tostring(event.saturationKey or event.type or "event")
            relationship.saturation = relationship.saturation or {}
            local sat = relationship.saturation[satKey] or { approval = 0, respect = 0 }
            if satCaps.approval ~= nil then
                local cap = math.abs(tonumber(satCaps.approval) or 0)
                local nextSat = bounded(sat.approval + appDelta, -cap, cap)
                appDelta = nextSat - sat.approval
                sat.approval = nextSat
            end
            if satCaps.respect ~= nil then
                local cap = math.abs(tonumber(satCaps.respect) or 0)
                local nextSat = bounded(sat.respect + respDelta, -cap, cap)
                respDelta = nextSat - sat.respect
                sat.respect = nextSat
            end
            relationship.saturation[satKey] = sat
        end

        local memorySpec = {
            id = eventID,
            type = event.type or "event",
            aboutKey = normalized,
            refStrength = resolvedRefStrength,
            createdAt = eventTime,
            approvalEffect = appDelta,
            respectEffect = respDelta,
            familiarityEffect = famDelta,
            tags = Util.clone(event.tags or {}),
        }
        if event.subjectKey ~= nil then
            memorySpec.subjectKey = resolveTargetKey(event.subjectKey)
        end
        if event.roleRefs ~= nil then
            memorySpec.roleRefs = normalizeRoleRefs(event.roleRefs)
        end
        if retentionClass then
            memorySpec.retentionClass = retentionClass
            if retentionClass == Retention.ANCHOR then memorySpec.permanent = true end
        end
        if mod.salience ~= nil then
            memorySpec.salience = math.floor(bounded(mod.salience, 0, 255))
        end
        if mod.decayPerDay ~= nil then
            memorySpec.decayPerDay = math.max(0, tonumber(mod.decayPerDay) or 0)
        elseif retentionClass == Retention.SHORT then
            memorySpec.decayPerDay = Retention.DEFAULT_DECAY.SHORT
        elseif retentionClass == Retention.LONG then
            memorySpec.decayPerDay = Retention.DEFAULT_DECAY.LONG
        end
        if event.strength ~= nil then
            memorySpec.strength = bounded(event.strength, 0, 1)
        end
        if event.permanent ~= nil then memorySpec.permanent = event.permanent == true end
        if event.shareable ~= nil or (policy and policy.shareable ~= nil) then
            memorySpec.shareable = (event.shareable ~= nil) and (event.shareable == true)
                or (policy and policy.shareable == true)
        end
        if event.knowledgeSource ~= nil then memorySpec.knowledgeSource = event.knowledgeSource end
        if event.sourceMode ~= nil or event.knowledgeSource ~= nil then
            memorySpec.sourceMode = Retention.NormalizeSourceMode(event.sourceMode, event.knowledgeSource)
        end
        if event.sourceKey ~= nil then memorySpec.sourceKey = targetKey(event.sourceKey) end
        local rawSrcRefStrength = event.sourceRefStrength or (policy and policy.sourceRefStrength)
        if rawSrcRefStrength ~= nil then
            memorySpec.sourceRefStrength = Retention.NormalizeRefStrength(rawSrcRefStrength)
        end
        if event.confidence ~= nil then
            memorySpec.confidence = bounded(event.confidence, 0, 1)
        elseif memorySpec.sourceMode == "hearsay" then
            memorySpec.confidence = Retention.DefaultConfidence(memorySpec.sourceMode, memorySpec.knowledgeSource)
        end
        local consolKey = event.consolidationKey or (policy and policy.consolidationKey)
        local consolFamily = event.consolidationFamily or (policy and policy.consolidationFamily)
        if type(consolKey) == "string" and consolKey ~= "" then
            memorySpec.consolidationKey = consolKey
        end
        if type(consolFamily) == "string" and consolFamily ~= "" then
            memorySpec.consolidationFamily = consolFamily
        end

        local insertOpts = {
            worldAgeHours = worldAge,
            maxMemories = event.maxMemories or (policy and policy.maxMemories),
            maxAnchors = event.maxAnchors or (policy and policy.maxAnchors),
            maxShort = event.maxShort or (policy and policy.maxShort),
            maxLong = event.maxLong or (policy and policy.maxLong),
            consolidate = event.consolidate,
            maxConsolidatedApproval = event.maxConsolidatedApproval
                or (policy and policy.maxConsolidatedApproval),
            maxConsolidatedRespect = event.maxConsolidatedRespect
                or (policy and policy.maxConsolidatedRespect),
            maxConsolidatedFamiliarity = event.maxConsolidatedFamiliarity
                or (policy and policy.maxConsolidatedFamiliarity),
            stackLimit = event.stackLimit or (policy and policy.stackLimit),
            stackedEffectMultiplier = event.stackedEffectMultiplier
                or (policy and policy.stackedEffectMultiplier),
        }

        local memResult = Retention.ConsolidateOrInsertMemory(state, memorySpec, insertOpts)
        local effAppDelta = memResult.appliedApprovalDelta ~= nil and memResult.appliedApprovalDelta or appDelta
        local effRespDelta = memResult.appliedRespectDelta ~= nil and memResult.appliedRespectDelta or respDelta
        local effFamDelta = memResult.appliedFamiliarityDelta ~= nil and memResult.appliedFamiliarityDelta or famDelta

        relationship.approval = bounded(relationship.approval + effAppDelta,
            Social.MIN_APPROVAL, Social.MAX_APPROVAL)
        relationship.respect = bounded(relationship.respect + effRespDelta,
            Social.MIN_RESPECT, Social.MAX_RESPECT)
        relationship.familiarity = bounded(relationship.familiarity + effFamDelta,
            Social.MIN_FAMILIARITY, Social.MAX_FAMILIARITY)

        if memResult.status == "scene_ephemeral"
            and (relationship.baselineApproval ~= nil or relationship.baselineRespect ~= nil)
        then
            if effAppDelta ~= 0 then
                relationship.baselineApproval = bounded(
                    (tonumber(relationship.baselineApproval) or 0) + effAppDelta,
                    Social.MIN_APPROVAL, Social.MAX_APPROVAL)
            end
            if effRespDelta ~= 0 then
                relationship.baselineRespect = bounded(
                    (tonumber(relationship.baselineRespect) or 0) + effRespDelta,
                    Social.MIN_RESPECT, Social.MAX_RESPECT)
            end
        end

        if relationship.state ~= nil or (policy and policy.updateState == true) then
            local resolvedState = Projections.ResolveState(relationship)
            if resolvedState ~= relationship.state then
                relationship.previousState = relationship.state or "unknown"
                relationship.state = resolvedState
            end
        end

        relationship.revision = relationship.revision + 1
        relationship.lastEventAt = eventTime
        state.recentEventIDs[#state.recentEventIDs + 1] = eventID
        while #state.recentEventIDs > Social.MAX_RECENT_EVENTS do
            table.remove(state.recentEventIDs, 1)
        end
        state.revision = (tonumber(state.revision) or 0) + 1
        Social.InvalidateMemoryIndex(state)
        return Util.clone(state)
    end
end
