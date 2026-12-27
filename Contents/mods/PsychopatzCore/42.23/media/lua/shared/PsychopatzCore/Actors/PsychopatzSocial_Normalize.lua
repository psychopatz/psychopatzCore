-- Normalization, state construction, and schema validation for PsychopatzSocial.
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local Retention = require "PsychopatzCore/Actors/PsychopatzSocialRetention"
local SocialBonds = require "PsychopatzCore/Actors/PsychopatzSocialBonds"

return function(Social, Internal)
    local VALID_STATES = Internal.VALID_STATES
    local bounded = Internal.bounded
    local targetKey = Internal.targetKey

    local function normalizeRoleRefs(roleRefs)
        if type(roleRefs) ~= "table" then return nil end
        local out = {}
        local count = 0
        local keys = {}
        for role in pairs(roleRefs) do
            if type(role) == "string" and role ~= "" then
                keys[#keys + 1] = role
            end
        end
        PC_Util.sort(keys)
        for index = 1, #keys do
            if count >= Social.MAX_ROLE_REFS then break end
            local role = keys[index]
            local ref = roleRefs[role]
            if type(ref) == "table" then
                local entry = {}
                local rk = ref.ref ~= nil and targetKey(ref.ref)
                    or (ref.targetKey ~= nil and targetKey(ref.targetKey) or nil)
                if rk then entry.ref = rk end
                if ref.refStrength ~= nil then
                    entry.refStrength = Retention.NormalizeRefStrength(ref.refStrength)
                end
                if type(ref.label) == "string" and ref.label ~= "" then
                    entry.label = string.sub(ref.label, 1, 64)
                end
                if entry.ref ~= nil or entry.label ~= nil then
                    count = count + 1
                    out[role] = entry
                end
            elseif type(ref) == "string" and ref ~= "" then
                local rk = targetKey(ref)
                if rk then
                    count = count + 1
                    out[role] = { ref = rk }
                end
            end
        end
        if count == 0 then return nil end
        return out
    end

    local function copyMemory(memory, target)
        if type(memory) ~= "table" then return nil, "memory_invalid" end
        local id = memory.id or memory.eventID
        if type(id) ~= "string" or id == "" then return nil, "memory_id_required" end
        local output = Util.clone(memory)
        output.id = id
        output.type = output.type or output.eventType
        local resolvedAbout = target or targetKey(output.aboutKey)
        if resolvedAbout ~= nil then
            output.aboutKey = resolvedAbout
        elseif output.aboutKey ~= nil then
            return nil, "memory_about_key_invalid"
        end
        if output.subjectKey ~= nil then
            output.subjectKey = targetKey(output.subjectKey)
        end
        if output.retentionClass ~= nil then
            local cls = Retention.NormalizeClass(output.retentionClass, output.permanent)
            if not cls then return nil, "memory_retention_invalid" end
            output.retentionClass = cls
            if cls == Retention.ANCHOR then output.permanent = true end
        end
        local effectiveCls = Retention.EffectiveClass(output)
        if output.refStrength ~= nil then
            local upper = type(output.refStrength) == "string" and string.upper(output.refStrength) or ""
            if not Retention.VALID_REF_STRENGTHS[upper] then
                return nil, "memory_ref_strength_invalid"
            end
            output.refStrength = upper
        else
            output.refStrength = (effectiveCls == Retention.ANCHOR or output.permanent == true)
                and Retention.REF_STRONG or Retention.REF_WEAK
        end
        if output.sourceRefStrength ~= nil then
            local upper = type(output.sourceRefStrength) == "string" and string.upper(output.sourceRefStrength) or ""
            if not Retention.VALID_REF_STRENGTHS[upper] then
                return nil, "memory_ref_strength_invalid"
            end
            output.sourceRefStrength = upper
        end
        if output.salience ~= nil then
            output.salience = math.floor(bounded(output.salience, 0, 255))
        end
        if output.confidence ~= nil then
            output.confidence = bounded(output.confidence, 0, 1)
        end
        if output.sourceMode ~= nil then
            output.sourceMode = Retention.NormalizeSourceMode(output.sourceMode, output.knowledgeSource)
        end
        if output.sourceKey ~= nil then
            output.sourceKey = targetKey(output.sourceKey)
        end
        if output.roleRefs ~= nil then
            output.roleRefs = normalizeRoleRefs(output.roleRefs)
        end
        return output
    end

    local function normalizeExtensions(value)
        if type(value) ~= "table" then return {} end
        local output = {}
        local count = 0
        for extKey, extVal in pairs(value) do
            if type(extVal) == "table" then
                count = count + 1
                if count <= Social.MAX_EXTENSIONS_PER_SCOPE then
                    output[tostring(extKey)] = Util.clone(extVal)
                end
            end
        end
        return output
    end

    local function normalizeCooldowns(value)
        if type(value) ~= "table" then return nil end
        local output = {}
        local count = 0
        for k, v in pairs(value) do
            if type(k) == "string" and k ~= "" and tonumber(v) ~= nil then
                count = count + 1
                if count <= Social.MAX_COOLDOWNS then
                    output[k] = tonumber(v)
                end
            end
        end
        return output
    end

    local function normalizeSaturation(value)
        if type(value) ~= "table" then return nil end
        local output = {}
        local count = 0
        for k, v in pairs(value) do
            if type(k) == "string" and k ~= "" and type(v) == "table" then
                count = count + 1
                if count <= Social.MAX_SATURATION then
                    output[k] = {
                        approval = tonumber(v.approval) or 0,
                        respect = tonumber(v.respect) or 0,
                    }
                end
            end
        end
        return output
    end

    local function normalizeRelationship(target, value)
        value = type(value) == "table" and value or {}
        local output = {
            targetKey = target,
            approval = bounded(value.approval, Social.MIN_APPROVAL, Social.MAX_APPROVAL),
            respect = bounded(value.respect, Social.MIN_RESPECT, Social.MAX_RESPECT),
            familiarity = bounded(value.familiarity, Social.MIN_FAMILIARITY,
                Social.MAX_FAMILIARITY),
            revision = math.max(0, math.floor(tonumber(value.revision) or 0)),
            lastEventAt = value.lastEventAt,
            extensions = normalizeExtensions(value.extensions),
        }
        if value.baselineApproval ~= nil then
            output.baselineApproval = bounded(value.baselineApproval, Social.MIN_APPROVAL, Social.MAX_APPROVAL)
        end
        if value.baselineRespect ~= nil then
            output.baselineRespect = bounded(value.baselineRespect, Social.MIN_RESPECT, Social.MAX_RESPECT)
        end
        if type(value.state) == "string" and VALID_STATES[value.state] then
            output.state = value.state
        end
        if type(value.previousState) == "string" and VALID_STATES[value.previousState] then
            output.previousState = value.previousState
        end
        if tonumber(value.lastEvaluatedAt) ~= nil then
            output.lastEvaluatedAt = tonumber(value.lastEvaluatedAt)
        end
        if value.cooldowns ~= nil then
            output.cooldowns = normalizeCooldowns(value.cooldowns)
        end
        if value.saturation ~= nil then
            output.saturation = normalizeSaturation(value.saturation)
        end
        if tonumber(value.hostilityCount) ~= nil and tonumber(value.hostilityCount) > 0 then
            output.hostilityCount = math.min(99, math.floor(tonumber(value.hostilityCount)))
        end
        if tonumber(value.lastInteractionAt) ~= nil then
            output.lastInteractionAt = tonumber(value.lastInteractionAt)
        end
        if value.historical == true then
            output.historical = true
        end
        if value.historicalPin == true then
            output.historicalPin = true
        end
        if value.knowsName == true then
            output.knowsName = true
        end
        if tonumber(value.firstMetAt) ~= nil then
            output.firstMetAt = math.max(0, tonumber(value.firstMetAt))
        end
        if type(value.targetLifecycleStatus) == "string" and value.targetLifecycleStatus ~= "" then
            output.targetLifecycleStatus = value.targetLifecycleStatus
        end
        if tonumber(value.targetLifecycleRevision) ~= nil then
            output.targetLifecycleRevision = math.max(0, math.floor(tonumber(value.targetLifecycleRevision)))
        end
        if type(value.historicalLabel) == "string" and value.historicalLabel ~= "" then
            output.historicalLabel = string.sub(value.historicalLabel, 1, 64)
        end
        if type(value.degradedLabel) == "string" and value.degradedLabel ~= "" then
            output.degradedLabel = string.sub(value.degradedLabel, 1, 64)
        end
        if type(value.historicalRole) == "string" and value.historicalRole ~= "" then
            output.historicalRole = string.sub(value.historicalRole, 1, 32)
        end
        if type(value.historicalReason) == "string" and value.historicalReason ~= "" then
            output.historicalReason = string.sub(value.historicalReason, 1, 48)
        end
        if tonumber(value.retiredAt) ~= nil then
            output.retiredAt = tonumber(value.retiredAt)
        end
        if type(value.bond) == "table" then
            local normalizedBond = SocialBonds.Normalize(value.bond, { omitEmpty = true })
            if normalizedBond then
                output.bond = normalizedBond
            end
        end
        return output
    end

    Internal.normalizeRoleRefs = normalizeRoleRefs
    Internal.copyMemory = copyMemory
    Internal.normalizeExtensions = normalizeExtensions
    Internal.normalizeCooldowns = normalizeCooldowns
    Internal.normalizeSaturation = normalizeSaturation
    Internal.normalizeRelationship = normalizeRelationship

    function Social.NewState(source)
        local input = type(source) == "table" and source or {}
        local relationships = input.relationships or input.entries or {}
        local output = {
            schemaVersion = Social.SCHEMA_VERSION,
            revision = math.max(0, math.floor(tonumber(input.revision) or 0)),
            personality = Util.clone(input.personality or {}),
            personalityOverrides = Util.clone(input.personalityOverrides or {}),
            recentEventIDs = {},
            relationships = {},
            memoryBank = {},
            aliases = Util.clone(input.aliases or {}),
            extensions = normalizeExtensions(input.extensions),
        }
        for index = 1, math.min(#(input.recentEventIDs or {}), Social.MAX_RECENT_EVENTS) do
            output.recentEventIDs[index] = input.recentEventIDs[index]
        end

        local relKeys = {}
        for key in pairs(relationships) do
            relKeys[#relKeys + 1] = key
        end
        PC_Util.sort(relKeys, PC_Util.compareStringAsc)

        local seenMemoryIDs = {}
        local seqCounter = 0
        local function appendMigratedMemory(rawMem, fallbackTarget)
            if type(rawMem) ~= "table" then return nil, "memory_invalid" end
            local copied, reason = copyMemory(rawMem, fallbackTarget)
            if not copied then return nil, reason end
            if Retention.EffectiveClass(copied) == Retention.SCENE then
                return true
            end
            if seenMemoryIDs[copied.id] then
                return true
            end
            seenMemoryIDs[copied.id] = true
            seqCounter = seqCounter + 1
            copied.eventSequence = copied.eventSequence or seqCounter
            output.memoryBank[#output.memoryBank + 1] = copied
            return true
        end

        if type(input.memoryBank) == "table" then
            for index = 1, #input.memoryBank do
                local ok, reason = appendMigratedMemory(input.memoryBank[index], nil)
                if not ok then return nil, reason end
            end
        end

        for _, key in ipairs(relKeys) do
            local value = relationships[key]
            local normalizedKey = targetKey(key)
            if not normalizedKey then return nil, "relationship_target_invalid" end
            local relationship, reason = normalizeRelationship(normalizedKey, value)
            if not relationship then return nil, reason end
            output.relationships[normalizedKey] = relationship
            if type(value) == "table" and type(value.memories) == "table" then
                for index = 1, #value.memories do
                    local ok, memReason = appendMigratedMemory(value.memories[index], normalizedKey)
                    if not ok then return nil, memReason end
                end
            end
        end

        if #output.memoryBank > 0 then
            Retention.PruneMemories(output, nil, {
                promoteEvictedToBaseline = true,
                demoteOverflowAnchors = true,
            })
        end
        return output
    end

    function Social.Validate(state)
        if type(state) ~= "table"
            or tonumber(state.schemaVersion) ~= Social.SCHEMA_VERSION
            or type(state.relationships) ~= "table"
            or type(state.memoryBank) ~= "table"
        then return false, "social_schema_mismatch" end
        if type(state.personality) ~= "table"
            or type(state.personalityOverrides) ~= "table"
            or type(state.recentEventIDs) ~= "table"
        then return false, "social_shape_invalid" end
        if state.extensions ~= nil and type(state.extensions) ~= "table" then
            return false, "social_extensions_invalid"
        end
        if #state.memoryBank > Social.MAX_ACTOR_MEMORIES then
            return false, "memory_bank_limit_exceeded"
        end
        local memoryIDs = {}
        local anchorCount, shortCount, longCount = 0, 0, 0
        for index = 1, #state.memoryBank do
            local memory = state.memoryBank[index]
            if type(memory) ~= "table" or type(memory.id) ~= "string" or memory.id == "" then
                return false, "memory_bank_entry_invalid"
            end
            if memoryIDs[memory.id] then
                return false, "memory_bank_duplicate_id"
            end
            if memory.retentionClass ~= nil and not Retention.VALID_CLASSES[memory.retentionClass] then
                return false, "memory_bank_retention_invalid"
            end
            local cls = Retention.EffectiveClass(memory)
            if cls == Retention.SCENE then
                return false, "memory_bank_scene_forbidden"
            elseif cls == Retention.ANCHOR then
                anchorCount = anchorCount + 1
            elseif cls == Retention.SHORT then
                shortCount = shortCount + 1
            else
                longCount = longCount + 1
            end
            if memory.refStrength ~= nil and not Retention.VALID_REF_STRENGTHS[memory.refStrength] then
                return false, "memory_bank_ref_strength_invalid"
            end
            if memory.aboutKey ~= nil and targetKey(memory.aboutKey) ~= memory.aboutKey then
                return false, "memory_bank_about_key_invalid"
            end
            memoryIDs[memory.id] = true
        end
        if anchorCount > Social.MAX_ANCHOR_MEMORIES
            or shortCount > Social.MAX_SHORT_MEMORIES
            or longCount > Social.MAX_LONG_MEMORIES
        then
            return false, "memory_bank_bucket_limit_exceeded"
        end
        for key, relationship in pairs(state.relationships) do
            if targetKey(key) ~= key or type(relationship) ~= "table" then
                return false, "relationship_target_invalid"
            end
            if relationship.memories ~= nil then
                return false, "relationship_memories_forbidden"
            end
            if bounded(relationship.approval, Social.MIN_APPROVAL,
                Social.MAX_APPROVAL) ~= relationship.approval
                or bounded(relationship.respect, Social.MIN_RESPECT,
                    Social.MAX_RESPECT) ~= relationship.respect
                or bounded(relationship.familiarity, Social.MIN_FAMILIARITY,
                    Social.MAX_FAMILIARITY) ~= relationship.familiarity
            then return false, "relationship_score_invalid" end
            if relationship.extensions ~= nil
                and type(relationship.extensions) ~= "table"
            then
                return false, "relationship_extensions_invalid"
            end
            if relationship.bond ~= nil then
                if type(relationship.bond) ~= "table"
                    or not SocialBonds.IsActive(relationship.bond)
                then
                    return false, "relationship_bond_invalid"
                end
            end
        end
        return true
    end
end
