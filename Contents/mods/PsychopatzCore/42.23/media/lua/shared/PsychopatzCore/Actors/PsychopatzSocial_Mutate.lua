-- Relationship mutations, bonds, extensions, compaction, and recalculation for PsychopatzSocial.
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local function _sortAsc(a, b) return a < b end
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local Retention = require "PsychopatzCore/Actors/PsychopatzSocialRetention"
local Projections = require "PsychopatzCore/Actors/PsychopatzSocialProjections"
local SocialBonds = require "PsychopatzCore/Actors/PsychopatzSocialBonds"

return function(Social, Internal)
    local VALID_STATES = Internal.VALID_STATES
    local bounded = Internal.bounded
    local resolveTargetKey = Internal.resolveTargetKey
    local lookupRelationshipRef = Internal.lookupRelationshipRef
    local copyMemory = Internal.copyMemory
    local normalizeCooldowns = Internal.normalizeCooldowns
    local normalizeSaturation = Internal.normalizeSaturation
    local cloneRelationshipWithMemories = Internal.cloneRelationshipWithMemories

    function Social.CompactHistoricalEdge(state, target, tombstoneOrInfo)
        if type(state) ~= "table" then return nil, "state_required" end
        local rel, normalized = lookupRelationshipRef(state, target)
        if not normalized then return nil, "target_key_invalid" end
        if not rel then return nil, "relationship_not_found" end
        local info = type(tombstoneOrInfo) == "table" and tombstoneOrInfo or {}
        rel.historical = true
        rel.targetLifecycleStatus = info.lifecycleStatus or info.status or rel.targetLifecycleStatus or "TOMBSTONE"
        if tonumber(info.lifecycleRevision) ~= nil then
            rel.targetLifecycleRevision = math.max(0, math.floor(tonumber(info.lifecycleRevision)))
        end
        local label = info.displayLabel or info.historicalLabel
        if type(label) == "string" and label ~= "" then
            rel.historicalLabel = string.sub(label, 1, 64)
        end
        local role = info.kind or info.historicalRole
        if type(role) == "string" and role ~= "" then
            rel.historicalRole = string.sub(role, 1, 32)
        end
        local reason = info.reasonClass or info.historicalReason
        if type(reason) == "string" and reason ~= "" then
            rel.historicalReason = string.sub(reason, 1, 48)
        end
        if tonumber(info.retiredAt) ~= nil then
            rel.retiredAt = tonumber(info.retiredAt)
        end
        -- Strip runtime throttling chatter on dead targets; durable consequences survive.
        rel.cooldowns = nil
        rel.saturation = nil
        rel.memories = nil
        rel.revision = (tonumber(rel.revision) or 0) + 1
        state.revision = (tonumber(state.revision) or 0) + 1
        Social.InvalidateMemoryIndex(state)
        return Util.clone(rel)
    end

    function Social.PruneDefaultEdges(state, options)
        if type(state) ~= "table" or type(state.relationships) ~= "table" then
            return 0
        end
        options = type(options) == "table" and options or {}
        local targetSet = nil
        if type(options.targets) == "table" then
            targetSet = {}
            for _, t in ipairs(options.targets) do
                targetSet[t] = true
            end
        end
        local keys = {}
        for k in pairs(state.relationships) do
            if not targetSet or targetSet[k] then
                keys[#keys + 1] = k
            end
        end
        PC_Util.sort(keys, _sortAsc)
        local removed = 0
        for i = 1, #keys do
            local k = keys[i]
            local rel = state.relationships[k]
            if not Social.IsSignificantEdge(state, k, rel, options) then
                state.relationships[k] = nil
                removed = removed + 1
            end
        end
        if removed > 0 then
            state.revision = (tonumber(state.revision) or 0) + 1
            Social.InvalidateMemoryIndex(state)
        end
        return removed
    end

    function Social.RemoveMemory(state, memoryID, authority)
        if authority ~= "server" then return nil, "server_authority_required" end
        if type(state) ~= "table" or type(memoryID) ~= "string" or memoryID == "" then
            return nil, "memory_id_required"
        end
        local bank = state.memoryBank or {}
        local removed = false
        for idx = #bank, 1, -1 do
            if bank[idx].id == memoryID then
                table.remove(bank, idx)
                removed = true
            end
        end
        if not removed then
            return nil, "memory_not_found"
        end
        state.revision = (tonumber(state.revision) or 0) + 1
        Social.InvalidateMemoryIndex(state)
        return true
    end

    function Social.GetOrCreate(state, target)
        local normalized = resolveTargetKey(target)
        if not normalized then return nil, "target_key_invalid" end
        if state and state.aliases and state.aliases[normalized] then
            normalized = state.aliases[normalized]
        end
        state.relationships = state.relationships or {}
        state.memoryBank = state.memoryBank or {}
        if not state.relationships[normalized] then
            state.relationships[normalized] = {
                targetKey = normalized,
                approval = 0,
                respect = 0,
                familiarity = 0,
                revision = 0,
                extensions = {},
            }
        else
            state.relationships[normalized].extensions =
                state.relationships[normalized].extensions or {}
            state.relationships[normalized].memories = nil
        end
        return state.relationships[normalized]
    end

    function Social.MutateRelationship(state, target, mutatorFn, authority, expectedRevision)
        if authority ~= "server" then return nil, "server_authority_required" end
        if type(state) ~= "table" then return nil, "state_required" end
        if type(mutatorFn) ~= "function" then return nil, "mutator_fn_required" end

        local normalized = resolveTargetKey(target)
        if not normalized then return nil, "target_key_invalid" end
        if state and state.aliases and state.aliases[normalized] then
            normalized = state.aliases[normalized]
        end

        local rel = Social.GetOrCreate(state, normalized)
        if expectedRevision ~= nil and tonumber(expectedRevision) ~= tonumber(rel.revision) then
            return nil, "relationship_revision_conflict"
        end

        local oldApp = tonumber(rel.approval) or 0
        local oldResp = tonumber(rel.respect) or 0
        local cloneRel = Util.clone(rel)
        cloneRel.memories = Social.GetMemoriesForTarget(state, normalized)
        local ok, mutated = pcall(mutatorFn, cloneRel)
        if not ok or type(mutated) ~= "table" then
            return nil, "mutation_failed"
        end

        if mutated.baselineApproval ~= nil then
            rel.baselineApproval = bounded(mutated.baselineApproval, Social.MIN_APPROVAL, Social.MAX_APPROVAL)
        end
        if mutated.baselineRespect ~= nil then
            rel.baselineRespect = bounded(mutated.baselineRespect, Social.MIN_RESPECT, Social.MAX_RESPECT)
        end
        if mutated.approval ~= nil then
            rel.approval = bounded(mutated.approval, Social.MIN_APPROVAL, Social.MAX_APPROVAL)
        end
        if mutated.respect ~= nil then
            rel.respect = bounded(mutated.respect, Social.MIN_RESPECT, Social.MAX_RESPECT)
        end
        if mutated.familiarity ~= nil then
            rel.familiarity = bounded(mutated.familiarity, Social.MIN_FAMILIARITY, Social.MAX_FAMILIARITY)
        end
        if type(mutated.state) == "string" and VALID_STATES[mutated.state] then
            rel.state = mutated.state
        end
        if type(mutated.previousState) == "string" and VALID_STATES[mutated.previousState] then
            rel.previousState = mutated.previousState
        end
        if tonumber(mutated.lastEvaluatedAt) ~= nil then
            rel.lastEvaluatedAt = tonumber(mutated.lastEvaluatedAt)
        end
        if mutated.cooldowns ~= nil then
            rel.cooldowns = normalizeCooldowns(mutated.cooldowns)
        end
        if mutated.saturation ~= nil then
            rel.saturation = normalizeSaturation(mutated.saturation)
        end
        if mutated.historical ~= nil then
            rel.historical = mutated.historical == true and true or nil
        end
        if mutated.historicalPin ~= nil then
            rel.historicalPin = mutated.historicalPin == true and true or nil
        end
        if type(mutated.targetLifecycleStatus) == "string" and mutated.targetLifecycleStatus ~= "" then
            rel.targetLifecycleStatus = mutated.targetLifecycleStatus
        end
        if tonumber(mutated.targetLifecycleRevision) ~= nil then
            rel.targetLifecycleRevision = math.max(0, math.floor(tonumber(mutated.targetLifecycleRevision)))
        end
        if mutated.bond ~= nil then
            rel.bond = SocialBonds.Normalize(mutated.bond, { omitEmpty = true })
        end

        local existingMemories = {}
        for _, m in ipairs(state.memoryBank or {}) do
            local id = m.id or m.eventID
            if id then existingMemories[id] = true end
        end
        local addedMemories = 0
        for _, m in ipairs(mutated.memories or {}) do
            local id = m.id or m.eventID
            if id and not existingMemories[id] then
                local normalizedMem = copyMemory(m, normalized)
                if normalizedMem then
                    existingMemories[id] = true
                    addedMemories = addedMemories + 1
                    Retention.ConsolidateOrInsertMemory(state, normalizedMem, { consolidate = false })
                end
            end
        end
        if addedMemories == 0 then
            local deltaApp = (tonumber(rel.approval) or 0) - oldApp
            local deltaResp = (tonumber(rel.respect) or 0) - oldResp
            if deltaApp ~= 0 and (rel.baselineApproval ~= nil or mutated.baselineApproval ~= nil) then
                rel.baselineApproval = bounded((tonumber(rel.baselineApproval) or 0) + deltaApp,
                    Social.MIN_APPROVAL, Social.MAX_APPROVAL)
            end
            if deltaResp ~= 0 and (rel.baselineRespect ~= nil or mutated.baselineRespect ~= nil) then
                rel.baselineRespect = bounded((tonumber(rel.baselineRespect) or 0) + deltaResp,
                    Social.MIN_RESPECT, Social.MAX_RESPECT)
            end
        end

        rel.extensions = rel.extensions or {}
        if type(mutated.extensions) == "table" then
            for extID, extVal in pairs(mutated.extensions) do
                if type(extVal) == "table" then
                    rel.extensions[extID] = Util.clone(extVal)
                elseif extVal == nil then
                    rel.extensions[extID] = nil
                end
            end
        end

        rel.memories = nil
        rel.revision = (tonumber(rel.revision) or 0) + 1
        state.revision = (tonumber(state.revision) or 0) + 1
        Social.InvalidateMemoryIndex(state)
        return cloneRelationshipWithMemories(state, rel, normalized)
    end

    function Social.SetBond(state, target, bondSpec, authority, options)
        if authority ~= "server" then return nil, "server_authority_required" end
        if type(state) ~= "table" then return nil, "state_required" end
        local normalized = resolveTargetKey(target)
        if not normalized then return nil, "target_key_invalid" end
        if state.aliases and state.aliases[normalized] then
            normalized = state.aliases[normalized]
        end
        local desired = SocialBonds.Normalize(bondSpec, { omitEmpty = true })
        if not desired then return nil, "invalid_bond" end
        local rel = Social.GetOrCreate(state, normalized)
        options = type(options) == "table" and options or {}
        if options.force ~= true and SocialBonds.IsActive(rel.bond) then
            local ok, reason = SocialBonds.CanTransition(rel.bond, desired)
            if not ok then return nil, reason end
        end
        if options.worldAgeHours ~= nil and desired.establishedAt == 0 then
            desired.establishedAt = math.max(0, tonumber(options.worldAgeHours) or 0)
        end
        rel.bond = desired
        rel.knowsName = true
        rel.revision = (tonumber(rel.revision) or 0) + 1
        state.revision = (tonumber(state.revision) or 0) + 1
        Social.InvalidateMemoryIndex(state)
        return Util.clone(rel.bond), "bond_updated"
    end

    function Social.SetExtension(state, target, extensionID, payload, authority, expectedRevision)
        if authority ~= "server" then return nil, "server_authority_required" end
        if type(state) ~= "table" then return nil, "state_required" end
        if type(extensionID) ~= "string" or extensionID == "" then
            return nil, "extension_id_required"
        end
        if expectedRevision ~= nil
            and tonumber(expectedRevision) ~= tonumber(state.revision)
        then
            return nil, "revision_conflict"
        end
        if target == nil or target == "" then
            state.extensions = state.extensions or {}
            if payload == nil then
                state.extensions[extensionID] = nil
            else
                if type(payload) ~= "table" then return nil, "payload_table_required" end
                state.extensions[extensionID] = Util.clone(payload)
            end
            state.revision = (tonumber(state.revision) or 0) + 1
            return Util.clone(state)
        end
        local normalized = resolveTargetKey(target)
        if not normalized then return nil, "target_key_invalid" end
        if state and state.aliases and state.aliases[normalized] then
            normalized = state.aliases[normalized]
        end
        local rel, reason = Social.GetOrCreate(state, normalized)
        if not rel then return nil, reason end
        rel.extensions = rel.extensions or {}
        if payload == nil then
            rel.extensions[extensionID] = nil
        else
            if type(payload) ~= "table" then return nil, "payload_table_required" end
            rel.extensions[extensionID] = Util.clone(payload)
        end
        rel.revision = (tonumber(rel.revision) or 0) + 1
        state.revision = (tonumber(state.revision) or 0) + 1
        return Util.clone(state)
    end

    function Social.SetPersonality(state, personality, authority, expectedRevision)
        if authority ~= "server" then return nil, "server_authority_required" end
        if type(personality) ~= "table" then return nil, "personality_required" end
        if expectedRevision ~= nil
            and tonumber(expectedRevision) ~= tonumber(state.revision)
        then return nil, "revision_conflict" end
        state.personality = Util.clone(personality)
        state.revision = (tonumber(state.revision) or 0) + 1
        return Util.clone(state)
    end

    function Social.RecalculateRelationship(state, target, worldAgeHours, options)
        if type(state) ~= "table" then return nil, "state_required" end
        local rel, normalized = lookupRelationshipRef(state, target)
        if not normalized then return nil, "target_key_invalid" end
        if not rel then return nil, "relationship_not_found" end

        options = type(options) == "table" and options or {}
        Retention.PruneMemories(state, worldAgeHours, options)
        Social.InvalidateMemoryIndex(state)

        local usesBaselines = rel.baselineApproval ~= nil or rel.baselineRespect ~= nil
            or options.recalculateFromBaselines == true
        if usesBaselines then
            local app = tonumber(rel.baselineApproval) or 0
            local resp = tonumber(rel.baselineRespect) or 0
            for _, mem in ipairs(state.memoryBank or {}) do
                if mem.aboutKey == normalized then
                    local str = Retention.CalculateMemoryStrength(mem, worldAgeHours)
                    app = app + ((tonumber(mem.approvalEffect) or 0) * str)
                    resp = resp + ((tonumber(mem.respectEffect) or 0) * str)
                end
            end
            rel.approval = bounded(app, Social.MIN_APPROVAL, Social.MAX_APPROVAL)
            rel.respect = bounded(resp, Social.MIN_RESPECT, Social.MAX_RESPECT)
        end
        local nextState = Projections.ResolveState(rel)
        if rel.state ~= nil or options.updateState == true then
            if nextState ~= rel.state then
                rel.previousState = rel.state or "unknown"
                rel.state = nextState
            end
        end
        if worldAgeHours ~= nil then
            rel.lastEvaluatedAt = tonumber(worldAgeHours)
        end
        return cloneRelationshipWithMemories(state, rel, normalized, options)
    end
end
