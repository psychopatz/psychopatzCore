-- Unified store registry, world mount lifecycle, and SP/MP authority guard.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Storage = PsychopatzCore.Storage or {}

local Backend = require "PsychopatzCore/Storage/PsychopatzStorageBackend"
local ShardIO = require "PsychopatzCore/Storage/PsychopatzShardIO"
local WorldIndex = require "PsychopatzCore/Storage/PsychopatzWorldIndex"
local LocalStore = require "PsychopatzCore/Storage/PsychopatzLocalStore"
local Scheduler = require "PsychopatzCore/Storage/PsychopatzFlushScheduler"
local P = require "PsychopatzCore/Storage/PsychopatzBinaryPrimitives"
local WorldCatalog = require "PsychopatzCore/Storage/PsychopatzWorldCatalog"
local WorldAnchor = require "PsychopatzCore/Storage/PsychopatzWorldAnchor"
local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"

local StoreManager = {
    DEFAULT_PUMP_BUDGET_MS = 3, _stores = {}, _dirtyQueue = {}, _saveCallbacks = {}, _unmountCallbacks = {}, _clock = nil, _saveHookEvents = nil,
    saveLocalJson = LocalStore.saveJson, loadLocalJson = LocalStore.loadJson,
    saveLocalText = LocalStore.saveText, loadLocalText = LocalStore.loadText,
    openLocalWriter = LocalStore.openWriter,
    existsLocal = LocalStore.exists, deleteLocal = LocalStore.delete, listLocal = LocalStore.list,
}

local state = { mountedUuid = nil, mountedMeta = nil, shardGen = {}, shardSig = {}, knownShards = {}, lastManifestCommits = nil, diag = {} }

local function storeStats(id)
    local s = state.diag.perStore[id]
    if not s then s = { commits = 0, bytes = 0, recoveries = 0, resets = 0 }; state.diag.perStore[id] = s end
    return s
end
state.storeStats = storeStats
state.flushCatalog = function() return WorldIndex.flushCatalogIfDirty(state) end

local function resetDiag()
    state.diag = { commits = 0, bytesWritten = 0, lastFlushMs = 0, recoveries = 0, resets = 0, authorityRejects = 0, errors = 0, perStore = {} }
end

local function nowMs()
    if type(StoreManager._clock) == "function" then return StoreManager._clock() end
    if type(getTimeInMillis) == "function" then
        local ok, v = pcall(getTimeInMillis)
        if ok and tonumber(v) then return tonumber(v) end
    end
    return 0
end

local function runUnmountCallbacks()
    for _, entry in pairs(StoreManager._unmountCallbacks or {}) do
        local fn = type(entry) == "table" and entry.fn or entry
        if type(fn) == "function" then pcall(fn) end
    end
end
local function clearWorldState()
    StoreManager._dirtyQueue, state.mountedUuid, state.mountedMeta, state.lastManifestCommits = {}, nil, nil, nil
    state.shardGen, state.shardSig, state.knownShards = {}, {}, {}
    WorldCatalog.reset(); WorldAnchor.resetState(); runUnmountCallbacks()
end
function StoreManager.setClock(fn) StoreManager._clock = fn end
function StoreManager.reset()
    StoreManager._stores, StoreManager._saveCallbacks, StoreManager._unmountCallbacks = {}, {}, {}
    clearWorldState(); resetDiag()
end
function StoreManager.registerStore(d)
    local desc, err = ShardIO.buildDescriptor(d, LocalStore.isValidNamespace)
    if not desc then return false, err end
    StoreManager._stores[desc.storeId] = desc; return true
end
function StoreManager.getStore(id) return StoreManager._stores[id] end
local function canWrite(desc)
    if desc.scope == "local" or desc.clientLocal then return true end
    if RuntimeRole.IsPureClient() then state.diag.authorityRejects = state.diag.authorityRejects + 1; return false, "client_write_forbidden" end
    return true
end
function StoreManager.resolveShardBase(desc, tier, bucketIdx)
    return ShardIO.resolveBase(desc, state.mountedUuid, WorldAnchor.getActiveUuid(), tier, bucketIdx)
end
function StoreManager.bucketForEntity(id, entityId)
    local d = StoreManager._stores[id]
    return (d and d.bucketCount) and P.bucketIndex(entityId, d.bucketCount) or nil
end

function StoreManager.commitShard(id, tier, b, encodeFn, opts)
    local d = StoreManager._stores[id]; if not d then return false, "unknown_store" end
    local okA, aErr = canWrite(d); if not okA then return false, aErr end
    local base, pErr = StoreManager.resolveShardBase(d, tier, b); if not base then return false, pErr end
    local fn = encodeFn or function(w) if type(d.onEncode) ~= "function" then error("missing_onEncode") end; d.onEncode(w, tier, b) end
    local ok, n, gen, skip = ShardIO.write(state, base, d.schemaVersion, d.usesCatalog, fn, opts)
    if ok and not skip then local st = storeStats(id); st.commits, st.bytes = st.commits + 1, st.bytes + (tonumber(n) or 0) end
    return ok, n, gen, skip
end
function StoreManager.loadShard(id, tier, b, decodeFn)
    local d = StoreManager._stores[id]; if not d then return nil, "unknown_store" end
    local base, pErr = StoreManager.resolveShardBase(d, tier, b); if not base then return nil, pErr end
    local fn = decodeFn or function(r) if type(d.onDecode) ~= "function" then error("missing_onDecode") end; return d.onDecode(r, tier, b) end
    local data, st = ShardIO.readShard(state, base, d.schemaVersion, fn, id)
    if data == nil and st ~= "missing" and type(d.onReset) == "function" then pcall(d.onReset, st, tier, b) end
    return data, st
end

function StoreManager.markDirty(id, tier, b)
    local d = StoreManager._stores[id]
    if not d then return false, "unknown_store" end
    local ok, err = canWrite(d)
    if not ok then return false, err end
    return Scheduler.markDirty(StoreManager._dirtyQueue, d, tier, b)
end

function StoreManager.getDirtyCount() return Scheduler.getDirtyCount(StoreManager._dirtyQueue, state.mountedUuid) end
function StoreManager.pump(ms) return Scheduler.pump(state, StoreManager._dirtyQueue, StoreManager.commitShard, nowMs, tonumber(ms) or StoreManager.DEFAULT_PUMP_BUDGET_MS) end

function StoreManager.ensureSaveEventHook()
    if type(Events) ~= "table" or type(Events.OnSave) ~= "table" or type(Events.OnSave.Add) ~= "function" then
        return false
    end
    if StoreManager._saveHookEvents == Events.OnSave then
        return true
    end
    StoreManager._saveHookEvents = Events.OnSave
    Events.OnSave.Add(function()
        if not RuntimeRole.AllowsServerCode() then return end
        StoreManager.runSaveCallbacks("on_save")
        if state.mountedUuid then
            StoreManager.pump(0)
        end
    end)
    return true
end

function StoreManager.registerSaveCallback(id, fn, priority)
    local ok, err = Scheduler.registerSaveCallback(StoreManager._saveCallbacks, id, fn, priority)
    if ok then
        StoreManager.ensureSaveEventHook()
    end
    return ok, err
end
function StoreManager.unregisterSaveCallback(id) return Scheduler.unregisterSaveCallback(StoreManager._saveCallbacks, id) end
function StoreManager.registerUnmountCallback(id, fn, priority) return Scheduler.registerSaveCallback(StoreManager._unmountCallbacks, id, fn, priority) end
function StoreManager.unregisterUnmountCallback(id) return Scheduler.unregisterSaveCallback(StoreManager._unmountCallbacks, id) end
function StoreManager.runSaveCallbacks(reason) return Scheduler.runSaveCallbacks(state, StoreManager._saveCallbacks, reason) end

function StoreManager.flushAll(force) return Scheduler.flushAll(state, StoreManager._dirtyQueue, StoreManager.commitShard, nowMs, force) end
function StoreManager.checkpoint(reason)
    if RuntimeRole.IsPureClient() then return 0 end
    return Scheduler.checkpoint(state, StoreManager._dirtyQueue, StoreManager._saveCallbacks, StoreManager.commitShard, StoreManager.ensureWorldMounted, nowMs, reason)
end

function StoreManager.mountWorld(uuid, meta)
    if not WorldAnchor.isValidUuid(uuid) then return false, "invalid_world_uuid" end
    local switching = state.mountedUuid ~= nil and state.mountedUuid ~= uuid
    state.mountedUuid, state.mountedMeta, state.lastManifestCommits = uuid, meta or { saveName = WorldAnchor.getSaveName() }, nil
    state.shardGen, state.shardSig, state.knownShards, StoreManager._dirtyQueue = {}, {}, {}, {}
    if switching then WorldCatalog.reset(); runUnmountCallbacks() end
    WorldIndex.loadWorldMeta(state, uuid)
    return true
end

function StoreManager.unmountWorld()
    if state.mountedUuid then StoreManager.flushAll() end
    clearWorldState()
end

function StoreManager.getMountedWorldUuid() return state.mountedUuid end
function StoreManager.ensureWorldMounted() return WorldIndex.ensureMounted(state, StoreManager.mountWorld) end
function StoreManager.listWorlds() return WorldIndex.listWorlds() end
function StoreManager.pruneWorld(worldUuid) return WorldIndex.pruneWorld(state, worldUuid) end

function StoreManager.getDiagnostics()
    local out = {
        mountedWorldUuid = state.mountedUuid,
        dirtyShardCount = StoreManager.getDirtyCount(),
        backendAvailable = Backend.isAvailable(),
        lastBackendError = Backend.getLastError(),
    }
    for k, v in pairs(state.diag) do out[k] = v end
    return out
end

resetDiag()
PsychopatzCore.Storage.StoreManager = StoreManager
return StoreManager
