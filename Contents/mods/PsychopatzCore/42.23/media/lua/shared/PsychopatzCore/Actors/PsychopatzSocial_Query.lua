-- Memory index, read queries, snapshots, and edge significance for PsychopatzSocial.
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local Retention = require "PsychopatzCore/Actors/PsychopatzSocialRetention"
local Projections = require "PsychopatzCore/Actors/PsychopatzSocialProjections"
local SocialBonds = require "PsychopatzCore/Actors/PsychopatzSocialBonds"

return function(Social, Internal)
    local targetKey = Internal.targetKey
    local lookupRelationshipRef = Internal.lookupRelationshipRef

    local memoryIndexCache = {}

    function Social.InvalidateMemoryIndex(state)
        if type(state) ~= "table" then return end
        for idx = #memoryIndexCache, 1, -1 do
            if memoryIndexCache[idx].stateRef == state then
                table.remove(memoryIndexCache, idx)
            end
        end
    end

    function Social.GetMemoryIndexStats()
        return {
            cachedStates = #memoryIndexCache,
            maxCachedStates = Social.MAX_MEMORY_INDEX_CACHE,
            persistedKeysAdded = false,
        }
    end

    local function buildMemoryIndex(state)
        local byTarget = {}
        local byClass = {
            ANCHOR = {},
            LONG = {},
            SHORT = {},
        }
        local byEvent = {}
        local bank = type(state) == "table" and state.memoryBank or nil
        if type(bank) == "table" then
            for index = 1, #bank do
                local mem = bank[index]
                if type(mem) == "table" then
                    if type(mem.aboutKey) == "string" and mem.aboutKey ~= "" then
                        byTarget[mem.aboutKey] = byTarget[mem.aboutKey] or {}
                        byTarget[mem.aboutKey][#byTarget[mem.aboutKey] + 1] = mem
                    end
                    local cls = Retention.EffectiveClass(mem)
                    byClass[cls] = byClass[cls] or {}
                    byClass[cls][#byClass[cls] + 1] = mem
                    if type(mem.type) == "string" and mem.type ~= "" then
                        byEvent[mem.type] = byEvent[mem.type] or {}
                        byEvent[mem.type][#byEvent[mem.type] + 1] = mem
                    end
                end
            end
        end
        return {
            byTarget = byTarget,
            byClass = byClass,
            byEvent = byEvent,
        }
    end

    local function getMemoryIndex(state)
        if type(state) ~= "table" then return buildMemoryIndex(nil) end
        local rev = tonumber(state.revision) or 0
        local count = #(state.memoryBank or {})
        local firstID = state.memoryBank and state.memoryBank[1] and state.memoryBank[1].id or nil
        local lastID = state.memoryBank and count > 0 and state.memoryBank[count] and state.memoryBank[count].id or nil
        for idx = #memoryIndexCache, 1, -1 do
            local entry = memoryIndexCache[idx]
            if entry.stateRef == state
                and entry.revision == rev
                and entry.count == count
                and entry.firstID == firstID
                and entry.lastID == lastID
            then
                return entry.index
            end
        end
        Social.InvalidateMemoryIndex(state)
        local built = buildMemoryIndex(state)
        memoryIndexCache[#memoryIndexCache + 1] = {
            stateRef = state,
            revision = rev,
            count = count,
            firstID = firstID,
            lastID = lastID,
            index = built,
        }
        while #memoryIndexCache > Social.MAX_MEMORY_INDEX_CACHE do
            table.remove(memoryIndexCache, 1)
        end
        return built
    end

    local function memoryMatchesTarget(mem, normalized, includeSubject, includeSource, includeRoles)
        if type(mem) ~= "table" then return false end
        if mem.aboutKey == normalized then return true end
        if includeSubject and mem.subjectKey == normalized then return true end
        if includeSource and mem.sourceKey == normalized then return true end
        if includeRoles and type(mem.roleRefs) == "table" then
            for _, roleEntry in pairs(mem.roleRefs) do
                if type(roleEntry) == "table" and roleEntry.ref == normalized then
                    return true
                end
            end
        end
        return false
    end

    function Social.GetMemoriesForTarget(state, target, options)
        if type(state) ~= "table" then return {} end
        local _, normalized = lookupRelationshipRef(state, target)
        if not normalized then return {} end
        options = type(options) == "table" and options or {}
        local includeSubject = options.includeSubject == true or options.includeAllRoles == true
        local includeSource = options.includeSource == true or options.includeAllRoles == true
        local includeRoles = options.includeRoleRefs == true or options.includeAllRoles == true
        local out = {}
        if not includeSubject and not includeSource and not includeRoles then
            local index = getMemoryIndex(state)
            local list = index.byTarget[normalized] or {}
            for i = 1, #list do
                out[i] = Util.clone(list[i])
            end
            return out
        end
        for i = 1, #(state.memoryBank or {}) do
            local mem = state.memoryBank[i]
            if memoryMatchesTarget(mem, normalized, includeSubject, includeSource, includeRoles) then
                out[#out + 1] = Util.clone(mem)
            end
        end
        return out
    end

    function Social.GetMemoriesByClass(state, retentionClass)
        if type(state) ~= "table" then return {} end
        local cls = Retention.NormalizeClass(retentionClass, false)
        if not cls or cls == Retention.SCENE then return {} end
        local index = getMemoryIndex(state)
        local list = index.byClass[cls] or {}
        local out = {}
        for i = 1, #list do
            out[i] = Util.clone(list[i])
        end
        return out
    end

    function Social.GetMemoriesByEvent(state, eventType)
        if type(state) ~= "table" or type(eventType) ~= "string" or eventType == "" then
            return {}
        end
        local index = getMemoryIndex(state)
        local list = index.byEvent[eventType] or {}
        local out = {}
        for i = 1, #list do
            out[i] = Util.clone(list[i])
        end
        return out
    end

    function Social.GetActorMemoryStats(state)
        if type(state) ~= "table" then return nil, "state_required" end
        local bank = state.memoryBank or {}
        local byClass = { ANCHOR = 0, LONG = 0, SHORT = 0 }
        local byRefStrength = { STRONG = 0, WEAK = 0, LABEL_ONLY = 0 }
        for i = 1, #bank do
            local mem = bank[i]
            if type(mem) == "table" then
                local cls = Retention.EffectiveClass(mem)
                if byClass[cls] ~= nil then
                    byClass[cls] = byClass[cls] + 1
                end
                local rs = Retention.NormalizeRefStrength(mem.refStrength,
                    cls == Retention.ANCHOR and Retention.REF_STRONG or Retention.REF_WEAK)
                byRefStrength[rs] = (byRefStrength[rs] or 0) + 1
            end
        end
        local relCount = 0
        for _ in pairs(state.relationships or {}) do
            relCount = relCount + 1
        end
        return {
            total = #bank,
            maxTotal = Social.MAX_ACTOR_MEMORIES,
            byClass = byClass,
            byRefStrength = byRefStrength,
            relationshipCount = relCount,
        }
    end

    local function hasSignificantExtension(extensions)
        if type(extensions) ~= "table" then return false end
        local hoomans = extensions.ProjectHoomans
        if type(hoomans) == "table" and type(hoomans.bond) == "table" then
            local cls = hoomans.bond.class
            if type(cls) == "string" and cls ~= "" and cls ~= "none" then
                return true
            end
        end
        for extID, extVal in pairs(extensions) do
            if type(extVal) == "table" then
                if extID ~= "ProjectHoomans" then
                    for _ in pairs(extVal) do
                        return true
                    end
                else
                    if hoomans.bond ~= nil and hoomans.bond.class ~= nil and hoomans.bond.class ~= "none" then
                        return true
                    end
                    if type(hoomans.interactionJournal) == "table" and #hoomans.interactionJournal > 0 then
                        return true
                    end
                end
            end
        end
        return false
    end

    function Social.IsSignificantEdge(state, target, rel, options)
        if type(rel) ~= "table" then return false end
        options = type(options) == "table" and options or {}
        if rel.historicalPin == true then return true, "historical_pin" end
        if SocialBonds.IsActive(rel.bond) then return true, "durable_bond" end
        if math.abs(tonumber(rel.approval) or 0) > 0
            or math.abs(tonumber(rel.respect) or 0) > 0
            or (tonumber(rel.baselineApproval) or 0) ~= 0
            or (tonumber(rel.baselineRespect) or 0) ~= 0
        then
            return true, "score_delta"
        end
        local minFam = tonumber(options.minSignificantFamiliarity) or 10
        if (tonumber(rel.familiarity) or 0) >= minFam then
            return true, "familiarity"
        end
        if hasSignificantExtension(rel.extensions) then
            return true, "extension"
        end
        local normalized = targetKey(target) or rel.targetKey
        if type(state) == "table" and normalized then
            for i = 1, #(state.memoryBank or {}) do
                local mem = state.memoryBank[i]
                if memoryMatchesTarget(mem, normalized, true, true, true) then
                    return true, "memory_bank_ref"
                end
            end
        end
        return false
    end

    local function cloneRelationshipWithMemories(state, relationship, normalized, options)
        local out = Util.clone(relationship)
        out.memories = nil
        if not (options and options.includeMemories == false) then
            out.memories = Social.GetMemoriesForTarget(state, normalized)
        end
        return out
    end

    Internal.memoryMatchesTarget = memoryMatchesTarget
    Internal.cloneRelationshipWithMemories = cloneRelationshipWithMemories

    function Social.GetRelationshipSummary(state, target)
        return Social.Get(state, target, { includeMemories = false })
    end

    function Social.Get(state, target, options)
        local relationship, normalized = lookupRelationshipRef(state, target)
        if not normalized then return nil, "target_key_invalid" end
        if not relationship then return nil, "relationship_not_found" end
        return cloneRelationshipWithMemories(state, relationship, normalized, options)
    end

    function Social.GetHotRelationshipSnapshot(state, target, options)
        if type(state) ~= "table" then return nil, "state_required" end
        local relationship, normalized = lookupRelationshipRef(state, target)
        if not normalized then return nil, "target_key_invalid" end
        options = type(options) == "table" and options or {}
        local maxMems = math.max(0, math.min(16, math.floor(tonumber(options.maxMemories) or 4)))
        local socialRev = tonumber(state.revision) or 0
        local identityProj = (type(options.registry) == "table"
            and type(options.registry.ProjectIdentity) == "function")
            and options.registry:ProjectIdentity(normalized) or nil
        if not relationship then
            return {
                exists = false,
                targetKey = normalized,
                approval = 0,
                respect = 0,
                familiarity = 0,
                state = "unknown",
                attitude = "neutral",
                revision = 0,
                relationshipRevision = 0,
                socialRevision = socialRev,
                historical = false,
                historicalPin = false,
                targetLifecycleStatus = identityProj and identityProj.status or nil,
                targetLifecycleRevision = identityProj and identityProj.lifecycleRevision or nil,
                targetDisplayName = (identityProj and identityProj.status ~= "FORGOTTEN")
                    and identityProj.displayName or nil,
                memoryCount = 0,
                strongMemoryCount = 0,
                recentMemories = {},
            }
        end
        local memories = Social.GetMemoriesForTarget(state, normalized)
        local strongCount = 0
        for i = 1, #memories do
            if memories[i].refStrength == Retention.REF_STRONG then
                strongCount = strongCount + 1
            end
        end
        local recent = {}
        local startIdx = math.max(1, #memories - maxMems + 1)
        for i = #memories, startIdx, -1 do
            local m = memories[i]
            recent[#recent + 1] = {
                id = m.id,
                type = m.type,
                retentionClass = Retention.EffectiveClass(m),
                refStrength = m.refStrength,
                aboutKey = m.aboutKey,
                subjectKey = m.subjectKey,
                degradedLabel = m.degradedLabel,
                salience = Retention.MemorySalience(m),
                createdAt = m.createdAt,
                count = m.count or 1,
            }
        end
        local approvalVal = tonumber(relationship.approval) or 0
        local respectVal = tonumber(relationship.respect) or 0
        local relRev = tonumber(relationship.revision) or 0
        local resolvedStatus = (identityProj and identityProj.status)
            or relationship.targetLifecycleStatus
        local resolvedLabel = relationship.degradedLabel or relationship.historicalLabel
        return {
            exists = true,
            targetKey = normalized,
            approval = approvalVal,
            respect = respectVal,
            familiarity = tonumber(relationship.familiarity) or 0,
            state = relationship.state or Projections.ResolveState(relationship),
            attitude = Projections.ResolveAttitude(approvalVal, respectVal),
            bond = SocialBonds.IsActive(relationship.bond) and Util.clone(relationship.bond) or nil,
            revision = relRev,
            relationshipRevision = relRev,
            socialRevision = socialRev,
            historical = relationship.historical == true,
            historicalPin = relationship.historicalPin == true,
            targetLifecycleStatus = resolvedStatus,
            targetLifecycleRevision = (identityProj and identityProj.lifecycleRevision)
                or relationship.targetLifecycleRevision,
            targetDisplayName = (identityProj and identityProj.status ~= "FORGOTTEN"
                and identityProj.displayName) or relationship.historicalLabel,
            degradedLabel = resolvedStatus == "FORGOTTEN"
                and (resolvedLabel or "someone") or nil,
            historicalLabel = relationship.historicalLabel,
            memoryCount = #memories,
            strongMemoryCount = strongCount,
            recentMemories = recent,
        }
    end

    function Social.GetBond(state, target)
        local rel, normalized = lookupRelationshipRef(state, target)
        if not normalized then return nil, "target_key_invalid" end
        if not rel then return nil, "relationship_not_found" end
        if SocialBonds.IsActive(rel.bond) then
            return Util.clone(rel.bond)
        end
        local extBond = type(rel.extensions) == "table"
            and type(rel.extensions.ProjectHoomans) == "table"
            and rel.extensions.ProjectHoomans.bond or nil
        if SocialBonds.IsActive(extBond) then
            return SocialBonds.Normalize(extBond, { omitEmpty = true })
        end
        return nil
    end

    function Social.GetExtension(state, target, extensionID)
        if type(state) ~= "table" then return nil, "state_required" end
        if type(extensionID) ~= "string" or extensionID == "" then
            return nil, "extension_id_required"
        end
        if target == nil or target == "" then
            local ext = state.extensions and state.extensions[extensionID]
            return ext and Util.clone(ext) or nil
        end
        local rel, normalized = lookupRelationshipRef(state, target)
        if not normalized then return nil, "target_key_invalid" end
        if not rel then return nil, "relationship_not_found" end
        local ext = rel.extensions and rel.extensions[extensionID]
        return ext and Util.clone(ext) or nil
    end
end
