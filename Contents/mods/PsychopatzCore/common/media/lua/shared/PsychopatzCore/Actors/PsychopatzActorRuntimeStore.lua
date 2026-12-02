-- Unified ModStorage binary sharded persistence for PsychopatzCore.Actors.
-- Partitions actors across 16 deterministic FNV-1a buckets split into cold
-- (identity/appearance/persona/source) and hot (inventory/social/world/lease/
-- knowledge/extensions) shards, plus an actors_tombstones metadata shard.

local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
local GC = require "PsychopatzCore/Actors/PsychopatzActorGC"
local Persistence = require "PsychopatzCore/Actors/PsychopatzActorPersistence"
local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
local Backend = require "PsychopatzCore/Storage/PsychopatzStorageBackend"
local P = require "PsychopatzCore/Storage/PsychopatzBinaryPrimitives"

local Store = {
    STORE_ID = "core.actors",
    META_STORE_ID = "core.actors_tombstones",
    BUCKET_COUNT = 16,
    SCHEMA_VERSION = 1,
    Registry = nil,
    Loaded = false,
    HooksInstalled = false,
    LastResult = nil,
}

local function authority()
    return RuntimeRole.AllowsServerCode()
end

local function worldAgeHours()
    if type(getGameTime) == "function" then
        local gt = getGameTime()
        if gt and type(gt.getWorldAgeHours) == "function" then
            local h = tonumber(gt:getWorldAgeHours())
            if h and h == h and h ~= math.huge and h ~= -math.huge then
                return math.max(0, h)
            end
        end
    end
    return 0
end

local function ensureRegistered()
    if not StoreManager.getStore(Store.STORE_ID) then
        StoreManager.registerStore({
            storeId = Store.STORE_ID,
            namespace = "core",
            scope = "world",
            baseName = "actors",
            bucketCount = Store.BUCKET_COUNT,
            hotCold = true,
            priority = 20,
            schemaVersion = Store.SCHEMA_VERSION,
        })
    end
    if not StoreManager.getStore(Store.META_STORE_ID) then
        StoreManager.registerStore({
            storeId = Store.META_STORE_ID,
            namespace = "core",
            scope = "world",
            baseName = "actors_tombstones",
            priority = 21,
            schemaVersion = Store.SCHEMA_VERSION,
        })
    end
end

local function splitColdHot(compactActor)
    local cold = {
        actorId = compactActor.actorId,
        ownerMod = compactActor.ownerMod,
        identity = compactActor.identity,
        appearance = compactActor.appearance,
        persona = compactActor.persona,
        source = compactActor.source,
    }
    local hot = {
        actorId = compactActor.actorId,
        revision = compactActor.revision,
        lifecycleRevision = compactActor.lifecycleRevision,
        personalInventory = compactActor.personalInventory,
        social = compactActor.social,
        world = compactActor.world,
        providerLease = compactActor.providerLease,
        knowledge = compactActor.knowledge,
        extensions = compactActor.extensions,
    }
    return cold, hot
end

local function mergeColdHot(cold, hot)
    local merged = {
        schema = Persistence.ACTOR_SCHEMA,
        schemaVersion = Persistence.ACTOR_SCHEMA_VERSION,
        actorId = cold.actorId,
        ownerMod = cold.ownerMod,
        identity = cold.identity,
        appearance = cold.appearance,
        persona = cold.persona,
        source = cold.source,
        revision = hot and hot.revision or 1,
        lifecycleRevision = hot and hot.lifecycleRevision or nil,
        personalInventory = hot and hot.personalInventory or nil,
        social = hot and hot.social or nil,
        world = hot and hot.world or nil,
        providerLease = hot and hot.providerLease or nil,
        knowledge = hot and hot.knowledge or nil,
        extensions = hot and hot.extensions or nil,
    }
    return merged
end

local function collectRecords(registry)
    if type(registry.List) == "function" then
        return registry:List()
    end
    local out = {}
    for _, actor in pairs(registry.actors or {}) do
        out[#out + 1] = actor
    end
    table.sort(out, function(a, b) return tostring(a.actorId) < tostring(b.actorId) end)
    return out
end

function Store.Load()
    if not authority() then return false, "server_authority_required" end
    if not Store.Registry then return false, "actor_registry_unattached" end
    if not Backend.isAvailable() then return false, "storage_unavailable" end
    ensureRegistered()
    local uuid, mErr = StoreManager.ensureWorldMounted()
    if not uuid then return false, mErr end

    local meta, status = StoreManager.loadShard(Store.META_STORE_ID, nil, nil, function(r)
        return {
            revision = r:readU32(),
            lifecycleRevision = r:readU32(),
            activeBuckets = r:readU16(),
            gcMeta = r:readValue(),
            tombstones = r:readValue(),
        }
    end)
    if not meta then
        if status == "missing" then
            Store.LastResult = { action = "load", accepted = true, reason = "empty" }
            return true, "empty"
        end
        Store.LastResult = { action = "load", accepted = false, reason = status }
        return false, status
    end

    local actors = {}
    for b = 0, Store.BUCKET_COUNT - 1 do
        if P.band32(meta.activeBuckets, 2 ^ b) ~= 0 then
            local coldList = StoreManager.loadShard(Store.STORE_ID, "cold", b, function(r)
                local count = r:readU16()
                local list = {}
                for i = 1, count do list[i] = r:readValue() end
                return list
            end)
            local hotMap = StoreManager.loadShard(Store.STORE_ID, "hot", b, function(r)
                local count = r:readU16()
                local map = {}
                for _ = 1, count do
                    local id = r:readString()
                    map[id] = r:readValue()
                end
                return map
            end)
            if type(coldList) == "table" then
                for i = 1, #coldList do
                    local cold = coldList[i]
                    if type(cold) == "table" and cold.actorId then
                        actors[#actors + 1] = mergeColdHot(cold, hotMap and hotMap[cold.actorId] or nil)
                    end
                end
            end
        end
    end

    local payload = {
        schema = Persistence.SCHEMA,
        schemaVersion = Persistence.SCHEMA_VERSION,
        revision = meta.revision,
        lifecycleRevision = meta.lifecycleRevision > 0 and meta.lifecycleRevision or nil,
        gcMeta = meta.gcMeta,
        tombstones = meta.tombstones,
        actors = actors,
    }
    local ok, reason = Store.Registry:Load(payload)
    Store.LastResult = { action = "load", accepted = ok == true, reason = reason }
    if ok then
        Store.Loaded = true
        if type(Store.Registry.TombstoneCount) == "function" then
            GC.ReconcileOnLoad(Store.Registry, { authority = "server", now = worldAgeHours() })
        end
    end
    return ok, reason
end

function Store.Save()
    if not authority() then return false, "server_authority_required" end
    if not Store.Registry then return false, "actor_registry_unattached" end
    if not Backend.isAvailable() then return false, "storage_unavailable" end
    ensureRegistered()
    local uuid, mErr = StoreManager.ensureWorldMounted()
    if not uuid then return false, mErr end

    if type(Store.Registry.TombstoneCount) == "function" then
        local gcState = Store.Registry._gcState
        if Store.Registry:TombstoneCount() >= GC.TOMBSTONE_THRESHOLD
            or (type(gcState) == "table" and gcState.phase ~= "idle")
        then
            GC.Step(Store.Registry, {
                authority = "server",
                budget = GC.DEFAULT_SLICE_BUDGET,
                now = worldAgeHours(),
            })
        end
    end

    local records = collectRecords(Store.Registry)
    if #records > Persistence.MAX_ACTORS then
        Store.LastResult = { action = "save", accepted = false, reason = "registry_actor_limit" }
        return false, "registry_actor_limit"
    end

    local coldBuckets, hotBuckets = {}, {}
    local activeMask = 0
    for i = 1, #records do
        local compact, err = Persistence.EncodeActor(records[i])
        if not compact then
            Store.LastResult = { action = "save", accepted = false, reason = err }
            return false, err
        end
        local b = P.bucketIndex(compact.actorId, Store.BUCKET_COUNT)
        if not coldBuckets[b] then
            coldBuckets[b], hotBuckets[b] = {}, {}
            activeMask = activeMask + (2 ^ b)
        end
        local cold, hot = splitColdHot(compact)
        coldBuckets[b][#coldBuckets[b] + 1] = cold
        hotBuckets[b][#hotBuckets[b] + 1] = hot
    end

    local skipOpts = { skipIfUnchanged = true }
    for b = 0, Store.BUCKET_COUNT - 1 do
        if coldBuckets[b] then
            local cList, hList = coldBuckets[b], hotBuckets[b]
            local okC, errC = StoreManager.commitShard(Store.STORE_ID, "cold", b, function(w)
                local sec = w:beginSection(1, 0)
                sec:writeU16(#cList)
                for i = 1, #cList do sec:writeValue(cList[i]) end
            end, skipOpts)
            if not okC then return false, errC end
            local okH, errH = StoreManager.commitShard(Store.STORE_ID, "hot", b, function(w)
                local sec = w:beginSection(1, 0)
                sec:writeU16(#hList)
                for i = 1, #hList do
                    sec:writeString(hList[i].actorId)
                    sec:writeValue(hList[i])
                end
            end, skipOpts)
            if not okH then return false, errH end
        end
    end

    local tombstones = {}
    if type(Store.Registry.ListTombstones) == "function" then
        tombstones = Store.Registry:ListTombstones()
    elseif type(Store.Registry.tombstones) == "table" then
        for _, ts in pairs(Store.Registry.tombstones) do tombstones[#tombstones + 1] = ts end
    end
    local gcMeta = Store.Registry.gcMeta or nil
    local okM, errM = StoreManager.commitShard(Store.META_STORE_ID, nil, nil, function(w)
        local sec = w:beginSection(1, 0)
        sec:writeU32(math.max(0, math.floor(tonumber(Store.Registry.revision) or 0)))
        sec:writeU32(math.max(0, math.floor(tonumber(Store.Registry.lifecycleRevision) or 0)))
        sec:writeU16(activeMask)
        sec:writeValue(gcMeta)
        sec:writeValue(#tombstones > 0 and tombstones or nil)
    end, skipOpts)
    if not okM then
        Store.LastResult = { action = "save", accepted = false, reason = errM }
        return false, errM
    end
    Store.LastResult = { action = "save", accepted = true }
    return true
end

local function installHooks()
    if Store.HooksInstalled or not authority() then return end
    Store.HooksInstalled = true
    if Events and Events.OnInitGlobalModData and type(Events.OnInitGlobalModData.Add) == "function" then
        Events.OnInitGlobalModData.Add(function() Store.Load() end)
    end
    if Events and Events.OnSave and type(Events.OnSave.Add) == "function" then
        Events.OnSave.Add(function() Store.Save() end)
    end
    StoreManager.registerSaveCallback(Store.STORE_ID, function()
        if authority() and Store.Registry then Store.Save() end
    end)
    if Events and Events.EveryDays and type(Events.EveryDays.Add) == "function" then
        Events.EveryDays.Add(function()
            if not authority() or not Store.Registry then return end
            if type(Store.Registry.TombstoneCount) == "function"
                and Store.Registry:TombstoneCount() > 0
            then
                GC.Step(Store.Registry, {
                    authority = "server",
                    budget = GC.DEFAULT_SLICE_BUDGET,
                    now = worldAgeHours(),
                })
            end
        end)
    end
end

function Store.Attach(registry)
    if type(registry) ~= "table"
        or type(registry.Save) ~= "function"
        or type(registry.Load) ~= "function"
    then
        return false, "actor_registry_required"
    end
    Store.Registry = registry
    ensureRegistered()
    installHooks()
    if Backend.isAvailable() and StoreManager.getMountedWorldUuid() then
        local ok, reason = Store.Load()
        if not ok and reason ~= "empty" then return false, reason end
    end
    return true
end

return Store
