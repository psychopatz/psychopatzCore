-- Unified store registry, world mount lifecycle, SP/MP authority guard,
-- and delegation to ShardIO, WorldIndex, LocalStore, and FlushScheduler.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Storage = PsychopatzCore.Storage or {}

local ShardIO = require "PsychopatzCore/Storage/PsychopatzShardIO"
local WorldIndex = require "PsychopatzCore/Storage/PsychopatzWorldIndex"
local LocalStore = require "PsychopatzCore/Storage/PsychopatzLocalStore"
local Scheduler = require "PsychopatzCore/Storage/PsychopatzFlushScheduler"
local P = require "PsychopatzCore/Storage/PsychopatzBinaryPrimitives"
local WorldCatalog = require "PsychopatzCore/Storage/PsychopatzWorldCatalog"
local WorldAnchor = require "PsychopatzCore/Storage/PsychopatzWorldAnchor"
local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"

local StoreManager = {
    DEFAULT_PUMP_BUDGET_MS = 3,
    _stores = {},
    _dirtyQueue = {},
    _clock = nil,
    saveLocalJson = LocalStore.saveJson,
    loadLocalJson = LocalStore.loadJson,
    saveLocalText = LocalStore.saveText,
    loadLocalText = LocalStore.loadText,
    existsLocal = LocalStore.exists,
    deleteLocal = LocalStore.delete,
    listLocal = LocalStore.list,
}

local VALID_SCOPE = { ["local"] = true, world = true }
local state = { mountedUuid = nil, mountedMeta = nil, shardGen = {}, knownShards = {}, diag = {} }

local function storeStats(id)
    local s = state.diag.perStore[id]
    if not s then s = { commits = 0, bytes = 0, recoveries = 0, resets = 0 }; state.diag.perStore[id] = s end
    return s
end
state.storeStats = storeStats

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

function StoreManager.setClock(fn) StoreManager._clock = fn end

function StoreManager.reset()
    StoreManager._stores = {}
    StoreManager._dirtyQueue = {}
    state.mountedUuid, state.mountedMeta = nil, nil
    state.shardGen, state.knownShards = {}, {}
    WorldCatalog.reset()
    WorldAnchor.resetState()
    resetDiag()
end

function StoreManager.registerStore(d)
    if type(d) ~= "table" or type(d.storeId) ~= "string" or d.storeId == "" then
        return false, "invalid_store_id"
    end
    if not LocalStore.isValidNamespace(d.namespace) then return false, "invalid_namespace" end
    if not VALID_SCOPE[d.scope] then return false, "invalid_scope" end
    StoreManager._stores[d.storeId] = {
        storeId = d.storeId,
        namespace = d.namespace,
        scope = d.scope,
        format = d.format or "binary",
        baseName = d.baseName or string.gsub(d.storeId, "%.", "_"),
        schemaVersion = math.max(1, math.floor(tonumber(d.schemaVersion) or 1)),
        bucketCount = d.bucketCount and math.max(1, math.floor(tonumber(d.bucketCount))) or nil,
        hotCold = d.hotCold == true,
        priority = math.floor(tonumber(d.priority) or 100),
        clientLocal = d.clientLocal == true,
        usesCatalog = d.usesCatalog ~= false,
        onEncode = d.onEncode,
        onDecode = d.onDecode,
        onReset = d.onReset,
    }
    return true
end

function StoreManager.getStore(id) return StoreManager._stores[id] end

local function canWrite(desc)
    if desc.scope == "local" or desc.clientLocal then return true end
    if RuntimeRole.IsPureClient() then
        state.diag.authorityRejects = state.diag.authorityRejects + 1
        return false, "client_write_forbidden"
    end
    return true
end

function StoreManager.resolveShardBase(desc, tier, bucketIdx)
    local root
    if desc.scope == "local" then
        root = "local/" .. desc.namespace
    else
        local uuid = state.mountedUuid or WorldAnchor.getActiveUuid()
        if not uuid then return nil, "world_not_mounted" end
        root = "worlds/" .. uuid .. "/" .. desc.namespace
    end
    local name = desc.baseName .. ((tier and tier ~= "") and ("_" .. tier) or "")
    if bucketIdx ~= nil then name = name .. string.format("_b%02d", bucketIdx) end
    return root .. "/" .. name
end

function StoreManager.bucketForEntity(storeId, entityId)
    local desc = StoreManager._stores[storeId]
    return (desc and desc.bucketCount) and P.bucketIndex(entityId, desc.bucketCount) or nil
end

function StoreManager.commitShard(storeId, tier, bucketIdx, encodeFn)
    local desc = StoreManager._stores[storeId]
    if not desc then return false, "unknown_store" end
    local okAuth, aErr = canWrite(desc)
    if not okAuth then return false, aErr end
    local basePath, pErr = StoreManager.resolveShardBase(desc, tier, bucketIdx)
    if not basePath then return false, pErr end
    local fn = encodeFn or function(w)
        if type(desc.onEncode) ~= "function" then error("missing_onEncode") end
        desc.onEncode(w, tier, bucketIdx)
    end
    local ok, bytesOrErr, gen = ShardIO.write(state, basePath, desc.schemaVersion, desc.usesCatalog, fn)
    if ok then
        local st = storeStats(storeId)
        st.commits = st.commits + 1
        st.bytes = st.bytes + (tonumber(bytesOrErr) or 0)
    end
    return ok, bytesOrErr, gen
end

function StoreManager.loadShard(storeId, tier, bucketIdx, decodeFn)
    local desc = StoreManager._stores[storeId]
    if not desc then return nil, "unknown_store" end
    local basePath, pErr = StoreManager.resolveShardBase(desc, tier, bucketIdx)
    if not basePath then return nil, pErr end
    local fn = decodeFn or function(r)
        if type(desc.onDecode) ~= "function" then error("missing_onDecode") end
        return desc.onDecode(r, tier, bucketIdx)
    end
    local data, status = ShardIO.readShard(state, basePath, desc.schemaVersion, fn, storeId)
    if data == nil and status ~= "missing" and type(desc.onReset) == "function" then
        pcall(desc.onReset, status, tier, bucketIdx)
    end
    return data, status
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

function StoreManager.flushAll()
    local t0 = nowMs()
    local n = StoreManager.pump(0)
    WorldIndex.writeManifestAndIndex(state, nowMs)
    state.diag.lastFlushMs = nowMs() - t0
    return n
end

function StoreManager.mountWorld(uuid, meta)
    if not WorldAnchor.isValidUuid(uuid) then return false, "invalid_world_uuid" end
    local switchingWorld = state.mountedUuid ~= nil and state.mountedUuid ~= uuid
    state.mountedUuid, state.mountedMeta = uuid, meta or { saveName = WorldAnchor.getSaveName() }
    state.shardGen, state.knownShards, StoreManager._dirtyQueue = {}, {}, {}
    if switchingWorld then
        WorldCatalog.reset()
    end
    WorldIndex.loadWorldMeta(state, uuid)
    return true
end

function StoreManager.getMountedWorldUuid() return state.mountedUuid end
function StoreManager.ensureWorldMounted() return WorldIndex.ensureMounted(state, StoreManager.mountWorld) end
function StoreManager.listWorlds() return WorldIndex.listWorlds() end
function StoreManager.pruneWorld(worldUuid) return WorldIndex.pruneWorld(state, worldUuid) end

function StoreManager.getDiagnostics()
    local out = { mountedWorldUuid = state.mountedUuid, dirtyShardCount = StoreManager.getDirtyCount() }
    for k, v in pairs(state.diag) do out[k] = v end
    return out
end

resetDiag()
PsychopatzCore.Storage.StoreManager = StoreManager
return StoreManager
