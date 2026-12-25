-- Normalization, settlement resolution, and scope indexing for ScopedWorldEvents.
local Role = {}

function Role.attach(ScopedWorldEvents)
    local I = ScopedWorldEvents.Internal
    local PC_Util = I.PC_Util
    local Util = I.Util
    local Fact = I.Fact
    local function sortAsc(a, b) return a < b end

    function I.effectSpecFor(key)
        local known = ScopedWorldEvents.EFFECT_SPECS[key]
        if known then return known end
        if string.sub(key, -10) == "Multiplier" then
            return { mode = "multiplier", neutral = 1, min = 0.1, max = 4 }
        end
        return { mode = "additive", neutral = 0, min = -2, max = 2 }
    end

    local function normalizeTags(raw)
        local seen, list = {}, {}
        if type(raw) ~= "table" then return list end
        for key, val in pairs(raw) do
            local tag = nil
            if type(key) == "number" then tag = I.safeID(val, 64)
            elseif val == true then tag = I.safeID(key, 64) end
            if tag and not seen[tag] then
                seen[tag] = true
                list[#list + 1] = tag
            end
        end
        PC_Util.sort(list, sortAsc)
        while #list > ScopedWorldEvents.MAX_SEMANTIC_TAGS do table.remove(list) end
        return list
    end

    local function normalizeEffects(raw)
        local out, keys = {}, {}
        if type(raw) ~= "table" then return out end
        for key in pairs(raw) do
            local name = I.safeID(key, 64)
            if name then keys[#keys + 1] = name end
        end
        PC_Util.sort(keys, sortAsc)
        for index = 1, math.min(#keys, ScopedWorldEvents.MAX_EFFECT_KEYS) do
            local key = keys[index]
            local spec = I.effectSpecFor(key)
            local val = I.clamp(raw[key], spec.min, spec.max, nil)
            if val ~= nil then out[key] = val end
        end
        return out
    end

    local function normalizeMetadata(raw, depth)
        if raw == nil then return nil end
        depth = depth or 0
        local kind = type(raw)
        if kind == "boolean" then return raw end
        if kind == "number" then return I.finite(raw, nil) end
        if kind == "string" then return I.safeText(raw, 160) end
        if kind ~= "table" or depth >= 2 then return nil end
        local out, count = {}, 0
        for key, child in pairs(raw) do
            if type(key) == "string" or type(key) == "number" then
                count = count + 1
                if count > ScopedWorldEvents.MAX_METADATA_KEYS then break end
                local norm = normalizeMetadata(child, depth + 1)
                if norm ~= nil then out[key] = norm end
            end
        end
        return out
    end

    local function addUniqueID(seen, list, candidate)
        local id = I.safeID(candidate)
        if id and not seen[id] then
            seen[id] = true
            list[#list + 1] = id
        end
    end

    local function collectSettlementsFromCommunities(seen, list, communities, scope, scopeID, spec)
        for key, comm in pairs(communities) do
            if type(comm) == "table" then
                local cid = comm.id or comm.communityID or (type(key) == "string" and key or nil)
                if scope == "region" and comm.regionID == scopeID then
                    addUniqueID(seen, list, cid)
                elseif scope == "faction" and comm.factionID == scopeID then
                    addUniqueID(seen, list, cid)
                elseif scope == "local_area" and spec.x ~= nil and spec.y ~= nil
                    and spec.radius ~= nil and type(comm.home) == "table"
                then
                    local dx = (tonumber(comm.home.x) or 0) - tonumber(spec.x)
                    local dy = (tonumber(comm.home.y) or 0) - tonumber(spec.y)
                    local rad = math.max(0, tonumber(spec.radius) or 0)
                    if dx * dx + dy * dy <= rad * rad then
                        addUniqueID(seen, list, cid)
                    end
                end
            end
        end
    end

    local function resolveAffectedSettlements(registry, scope, scopeID, spec, opts)
        local seen, list = {}, {}
        if type(spec.affectedSettlements) == "table" then
            for key, val in pairs(spec.affectedSettlements) do
                if type(key) == "number" then addUniqueID(seen, list, val)
                elseif val == true then addUniqueID(seen, list, key) end
            end
        end
        if scope == "settlement" and scopeID then addUniqueID(seen, list, scopeID) end
        local resolver = (type(opts) == "table" and type(opts.resolveSettlements) == "function"
            and opts.resolveSettlements) or registry._settlementResolver
        if type(resolver) == "function" then
            local resolved = resolver(scope, scopeID, spec)
            if type(resolved) == "table" then
                for key, val in pairs(resolved) do
                    if type(key) == "number" then addUniqueID(seen, list, val)
                    elseif val == true then addUniqueID(seen, list, key) end
                end
            end
        elseif type(opts) == "table" then
            local communities = opts.communities or opts.settlements
            if type(communities) == "table" then
                collectSettlementsFromCommunities(seen, list, communities, scope, scopeID, spec)
            end
        end
        PC_Util.sort(list, sortAsc)
        while #list > ScopedWorldEvents.MAX_AFFECTED_SETTLEMENTS do table.remove(list) end
        return list
    end

    local function stableEventID(eventType, scope, scopeID, startsAt, source)
        return table.concat({
            "wev", eventType, scope, scopeID or "global", tostring(startsAt),
            tostring(Util.hash(source .. ":" .. eventType .. ":" .. tostring(scopeID or "global"))),
        }, ":")
    end

    function I.buildEvent(registry, spec, opts)
        if type(spec) ~= "table" then return nil, "event_spec_required" end
        local eventType = I.safeID(spec.eventType, 64)
        if not eventType then return nil, "event_type_required" end
        local scope = tostring(spec.scope or "")
        if not ScopedWorldEvents.SCOPES[scope] then return nil, "event_scope_invalid" end

        local rawScopeID = spec.scopeID or spec.scopeId
        if not rawScopeID then
            if scope == "region" then rawScopeID = spec.regionID or spec.regionId
            elseif scope == "faction" then rawScopeID = spec.factionID or spec.factionId
            elseif scope == "settlement" then rawScopeID = spec.settlementID or spec.settlementId
            elseif scope == "local_area" then rawScopeID = spec.localAreaID or spec.locationID end
        end
        local scopeID = I.safeID(rawScopeID)
        if scope == "global" then scopeID = scopeID or "global"
        elseif not scopeID then return nil, "event_scope_id_required" end

        local provenance = spec.provenance ~= nil and tostring(spec.provenance) or "public"
        if not Fact.PROVENANCE[provenance] then return nil, "event_provenance_invalid" end

        local startsAt = math.max(0, I.finite(spec.startsAt, 0))
        local endsAt = nil
        if spec.endsAt ~= nil then
            endsAt = I.finite(spec.endsAt, nil)
            if endsAt == nil then return nil, "event_ends_at_invalid" end
            if endsAt < startsAt then endsAt = startsAt end
        end

        local source = I.safeText(spec.source, ScopedWorldEvents.MAX_SOURCE_LENGTH) or "unknown"
        local eventID = I.safeID(spec.eventID or spec.eventId or spec.id)
            or stableEventID(eventType, scope, scopeID, startsAt, source)

        return {
            eventID = eventID,
            eventType = eventType,
            semanticTags = normalizeTags(spec.semanticTags),
            scope = scope,
            scopeID = scopeID,
            affectedSettlements = resolveAffectedSettlements(registry, scope, scopeID, spec, opts),
            startsAt = startsAt,
            endsAt = endsAt,
            severity = I.clamp(spec.severity, 0, 1, 0.5),
            source = source,
            provenance = provenance,
            effects = normalizeEffects(spec.effects),
            metadata = normalizeMetadata(spec.metadata),
        }
    end

    function I.normalizeQueryFilter(opts)
        opts = type(opts) == "table" and opts or {}
        local scope = opts.scope
        local regionID = opts.regionID or (scope == "region" and opts.scopeID or nil)
        local factionID = opts.factionID or (scope == "faction" and opts.scopeID or nil)
        local settlementID = opts.settlementID or (scope == "settlement" and opts.scopeID or nil)
        local localAreaID = opts.localAreaID or (scope == "local_area" and opts.scopeID or nil)
        local globalOnly = opts.global == true
            and not regionID and not factionID and not settlementID and not localAreaID
        local includeGlobal = (opts.global ~= false) and (opts.includeGlobal ~= false)
            and (opts.exactScope ~= true)
        return {
            scope = scope,
            regionID = I.safeID(regionID),
            factionID = I.safeID(factionID),
            settlementID = I.safeID(settlementID),
            localAreaID = I.safeID(localAreaID),
            effectTag = I.safeID(opts.effectTag, 64),
            eventType = I.safeID(opts.eventType, 64),
            source = opts.source,
            globalOnly = globalOnly,
            includeGlobal = includeGlobal,
        }
    end

    local function addToBucket(map, key, eventID)
        if not key then return end
        local bucket = map[key]
        if not bucket then bucket = {}; map[key] = bucket end
        bucket[eventID] = true
    end

    local function removeFromBucket(map, key, eventID)
        local bucket = key and map[key]
        if not bucket then return end
        bucket[eventID] = nil
        if I.isEmpty(bucket) then map[key] = nil end
    end

    function I.indexEvent(reg, ev)
        local id = ev.eventID
        if ev.scope == "global" then reg._byScopeGlobal[id] = true
        elseif ev.scope == "region" then addToBucket(reg._byRegion, ev.scopeID, id)
        elseif ev.scope == "faction" then addToBucket(reg._byFaction, ev.scopeID, id)
        elseif ev.scope == "local_area" then addToBucket(reg._byLocalArea, ev.scopeID, id) end
        for i = 1, #ev.affectedSettlements do
            addToBucket(reg._bySettlement, ev.affectedSettlements[i], id)
        end
        for i = 1, #ev.semanticTags do
            addToBucket(reg._byEffectTag, ev.semanticTags[i], id)
        end
        for key in pairs(ev.effects) do addToBucket(reg._byEffectTag, key, id) end
    end

    function I.unindexEvent(reg, ev)
        local id = ev.eventID
        reg._byScopeGlobal[id] = nil
        if ev.scope == "region" then removeFromBucket(reg._byRegion, ev.scopeID, id)
        elseif ev.scope == "faction" then removeFromBucket(reg._byFaction, ev.scopeID, id)
        elseif ev.scope == "local_area" then removeFromBucket(reg._byLocalArea, ev.scopeID, id) end
        for i = 1, #ev.affectedSettlements do
            removeFromBucket(reg._bySettlement, ev.affectedSettlements[i], id)
        end
        for i = 1, #ev.semanticTags do
            removeFromBucket(reg._byEffectTag, ev.semanticTags[i], id)
        end
        for key in pairs(ev.effects) do removeFromBucket(reg._byEffectTag, key, id) end
    end
end

return Role
