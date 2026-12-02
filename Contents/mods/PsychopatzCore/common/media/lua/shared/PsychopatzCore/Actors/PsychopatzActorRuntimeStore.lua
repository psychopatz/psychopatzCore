-- Unified ModStorage binary sharded persistence for PsychopatzCore.Actors.
-- Partitions actors across 16 FNV-1a buckets split into cold and hot shards
-- with zero-clone dirty-bucket tracking so idle checkpoints are O(1).

local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
local GC = require "PsychopatzCore/Actors/PsychopatzActorGC"
local Persistence = require "PsychopatzCore/Actors/PsychopatzActorPersistence"
local DirtyTracker = require "PsychopatzCore/Actors/PsychopatzActorStoreDirty"
local StoreIO = require "PsychopatzCore/Actors/PsychopatzActorStoreIO"
local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
local Backend = require "PsychopatzCore/Storage/PsychopatzStorageBackend"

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

local dirty = DirtyTracker.new(Store.BUCKET_COUNT)

local function authority() return RuntimeRole.AllowsServerCode() end

local function worldAgeHours()
    if type(getGameTime) == "function" then
        local gt = getGameTime()
        if gt and type(gt.getWorldAgeHours) == "function" then
            local h = tonumber(gt:getWorldAgeHours())
            if h and h == h and h ~= math.huge and h ~= -math.huge then return math.max(0, h) end
        end
    end
    return 0
end

local function ensureRegistered()
    if not StoreManager.getStore(Store.STORE_ID) then
        StoreManager.registerStore({ storeId = Store.STORE_ID, namespace = "core", scope = "world",
            baseName = "actors", bucketCount = Store.BUCKET_COUNT, hotCold = true, priority = 20, schemaVersion = Store.SCHEMA_VERSION })
    end
    if not StoreManager.getStore(Store.META_STORE_ID) then
        StoreManager.registerStore({ storeId = Store.META_STORE_ID, namespace = "core", scope = "world",
            baseName = "actors_tombstones", priority = 21, schemaVersion = Store.SCHEMA_VERSION })
    end
    if type(StoreManager.registerUnmountCallback) == "function" then
        StoreManager.registerUnmountCallback(Store.STORE_ID, function() dirty:reset(); Store.Loaded = false end)
    end
    if authority() then
        StoreManager.registerSaveCallback(Store.STORE_ID, function() if authority() and Store.Registry then Store.Save() end end)
    end
end

function Store.GetDirtyStats() return dirty.stats end
function Store.ResetDirtyStats() dirty:resetStats() end
function Store.ResetDirty() dirty:reset() end

function Store.Load()
    if not authority() then return false, "server_authority_required" end
    if not Store.Registry then return false, "actor_registry_unattached" end
    if not Backend.isAvailable() then return false, "storage_unavailable" end
    ensureRegistered()
    local uuid, mErr = StoreManager.ensureWorldMounted()
    if not uuid then return false, mErr end

    local meta, status = StoreManager.loadShard(Store.META_STORE_ID, nil, nil, function(r)
        return {
            revision = r:readU32(), lifecycleRevision = r:readU32(),
            activeBuckets = r:readU16(), gcMeta = r:readValue(), tombstones = r:readValue(),
        }
    end)
    if not meta then
        if status == "missing" then
            dirty:reset()
            Store.LastResult = { action = "load", accepted = true, reason = "empty" }
            return true, "empty"
        end
        Store.LastResult = { action = "load", accepted = false, reason = status }
        return false, status
    end

    local actors = StoreIO.loadActors(Store.STORE_ID, Store.BUCKET_COUNT, meta.activeBuckets)
    local ok, reason = Store.Registry:Load({
        schema = Persistence.SCHEMA, schemaVersion = Persistence.SCHEMA_VERSION,
        revision = meta.revision,
        lifecycleRevision = meta.lifecycleRevision > 0 and meta.lifecycleRevision or nil,
        gcMeta = meta.gcMeta, tombstones = meta.tombstones, actors = actors,
    })
    Store.LastResult = { action = "load", accepted = ok == true, reason = reason }
    if ok then
        Store.Loaded = true
        dirty:markClean(Store.Registry, meta.activeBuckets)
        if type(Store.Registry.TombstoneCount) == "function" then
            local prevRev = Store.Registry.lifecycleRevision
            GC.ReconcileOnLoad(Store.Registry, { authority = "server", now = worldAgeHours() })
            if Store.Registry.lifecycleRevision ~= prevRev then dirty:markFull() end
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
            local prevLife, prevTomb = Store.Registry.lifecycleRevision, Store.Registry:TombstoneCount()
            GC.Step(Store.Registry, { authority = "server", budget = GC.DEFAULT_SLICE_BUDGET, now = worldAgeHours() })
            if Store.Registry.lifecycleRevision ~= prevLife or Store.Registry:TombstoneCount() ~= prevTomb then
                dirty:markFull()
            end
        end
    end

    if dirty:isIdle(Store.Registry) then
        dirty.stats.idleSkips = dirty.stats.idleSkips + 1
        Store.LastResult = { action = "save", accepted = true, skipped = true }
        return true
    end

    local ok, maskOrErr = StoreIO.saveDirtyBuckets(
        Store.STORE_ID, Store.META_STORE_ID, Store.BUCKET_COUNT, Store.Registry, dirty
    )
    if not ok then
        Store.LastResult = { action = "save", accepted = false, reason = maskOrErr }
        return false, maskOrErr
    end
    dirty:markClean(Store.Registry, maskOrErr)
    Store.LastResult = { action = "save", accepted = true }
    return true
end

local function installHooks()
    if Store.HooksInstalled or not authority() then return end
    Store.HooksInstalled = true
    if Events and Events.OnInitGlobalModData and Events.OnInitGlobalModData.Add then Events.OnInitGlobalModData.Add(function() Store.Load() end) end
    if Events and Events.OnSave and Events.OnSave.Add then Events.OnSave.Add(function() Store.Save() end) end
    StoreManager.registerSaveCallback(Store.STORE_ID, function() if authority() and Store.Registry then Store.Save() end end)
    if Events and Events.EveryDays and Events.EveryDays.Add then
        Events.EveryDays.Add(function()
            if authority() and Store.Registry and type(Store.Registry.TombstoneCount) == "function" and Store.Registry:TombstoneCount() > 0 then
                GC.Step(Store.Registry, { authority = "server", budget = GC.DEFAULT_SLICE_BUDGET, now = worldAgeHours() })
            end
        end)
    end
end

function Store.Attach(registry)
    if type(registry) ~= "table" or type(registry.Save) ~= "function" or type(registry.Load) ~= "function" then
        return false, "actor_registry_required"
    end
    if Store.Registry and type(Store.Registry.SetMutationListener) == "function" then Store.Registry:SetMutationListener(nil) end
    Store.Registry = registry; dirty:reset()
    if type(registry.SetMutationListener) == "function" then
        registry:SetMutationListener(function(kind, id, patch) dirty:onMutation(kind, id, patch) end)
    end
    ensureRegistered(); installHooks()
    if Backend.isAvailable() and StoreManager.getMountedWorldUuid() then
        local ok, reason = Store.Load()
        if not ok and reason ~= "empty" then return false, reason end
    end
    return true
end

return Store
