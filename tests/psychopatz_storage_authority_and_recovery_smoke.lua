-- Offline smoke test: A/B slot corruption recovery, strict schema version reset,
-- WorldAnchor UUID isolation for identical save names, orphan world prune,
-- dirty-shard time-budgeted pump + OnSave full flush, and SP/MP authority rules.

local T = require "tests/support/test"
T.addPackagePaths()

local roleClient, roleServer = false, false
isClient = function() return roleClient end
isServer = function() return roleServer end

local eventHandlers = {}
Events = setmetatable({}, {
    __index = function(t, k)
        local h = {
            Add = function(fn)
                eventHandlers[k] = eventHandlers[k] or {}
                eventHandlers[k][#eventHandlers[k] + 1] = fn
            end,
        }
        rawset(t, k, h)
        return h
    end,
})

local function fireEvent(name, ...)
    local list = eventHandlers[name] or {}
    for i = 1, #list do list[i](...) end
end

local fakeModData = {}
ModData = {
    getOrCreate = function(key)
        fakeModData[key] = fakeModData[key] or {}
        return fakeModData[key]
    end,
}

local fakeSaveName = "MyDuplicateSave"
getWorld = function()
    return { getWorld = function() return fakeSaveName end }
end

local Storage = require "PsychopatzCore/Storage/PsychopatzStorage"
local Backend = Storage.Backend
local MemoryBackend = Storage.MemoryBackend
local WorldAnchor = Storage.WorldAnchor
local WorldCatalog = Storage.WorldCatalog
local StoreManager = Storage.StoreManager

local mem = MemoryBackend.new()
Backend.setOverride(mem)

-- 1. WorldAnchor UUID isolation: two identical save names never collide
do
    StoreManager.reset()
    local save1Anchor, save2Anchor = {}, {}
    local uuid1, created1 = WorldAnchor.resolveOrCreate({ anchorTable = save1Anchor, seedHint = "MyDuplicateSave" })
    local uuid2, created2 = WorldAnchor.resolveOrCreate({ anchorTable = save2Anchor, seedHint = "MyDuplicateSave" })
    T.truthy(created1 and created2, "both fresh saves mint UUIDs")
    T.truthy(uuid1 ~= uuid2, "identical save names produce distinct worldUuids")

    -- Re-resolving existing anchor returns identical UUID
    local uuid1Again, created1Again = WorldAnchor.resolveOrCreate({ anchorTable = save1Anchor })
    T.equal(uuid1Again, uuid1, "stable UUID on reload")
    T.falsy(created1Again, "existing anchor is not recreated")

    -- Mount world 1, write data, flush
    StoreManager.mountWorld(uuid1, { saveName = "MyDuplicateSave" })
    local val1 = "world-one-secret"
    StoreManager.registerStore({
        storeId = "core.iso_test",
        namespace = "core",
        scope = "world",
        baseName = "iso",
        schemaVersion = 1,
        onEncode = function(w) w:beginSection(1, 0):writeString(val1) end,
        onDecode = function(r) return r:readString() end,
    })
    StoreManager.markDirty("core.iso_test")
    StoreManager.flushAll()

    -- Mount world 2, confirm world 1 data is invisible
    StoreManager.mountWorld(uuid2, { saveName = "MyDuplicateSave" })
    local loadedIn2, statusIn2 = StoreManager.loadShard("core.iso_test")
    T.equal(loadedIn2, nil, "world 2 isolated from world 1")
    T.equal(statusIn2, "missing")

    val1 = "world-two-secret"
    StoreManager.markDirty("core.iso_test")
    StoreManager.flushAll()

    -- Refuse pruning active world 2; allow pruning inactive orphan world 1
    local pruneActiveOk, pruneActiveErr = StoreManager.pruneWorld(uuid2)
    T.falsy(pruneActiveOk, "refuse pruning active world")
    T.equal(pruneActiveErr, "cannot_prune_active_world")

    local worldsBefore = StoreManager.listWorlds().worlds
    T.truthy(worldsBefore[uuid1] and worldsBefore[uuid2], "both worlds indexed in worlds/index.json")

    local pruneOk, deletedCount = StoreManager.pruneWorld(uuid1)
    T.truthy(pruneOk, "orphan world pruned safely")
    T.truthy(deletedCount >= 2, "deleted shard/manifest files")
    T.falsy(StoreManager.listWorlds().worlds[uuid1], "pruned world removed from index")
    T.truthy(StoreManager.listWorlds().worlds[uuid2], "active world preserved")
end

-- 2. A/B double-buffered corruption recovery & strict version mismatch reset
do
    StoreManager.reset()
    local uuid = WorldAnchor.resolveOrCreate({ anchorTable = {} })
    StoreManager.mountWorld(uuid, { saveName = "RecoveryTest" })

    local payload = "gen-1-good"
    local resetReasons = {}
    StoreManager.registerStore({
        storeId = "core.ab_test",
        namespace = "core",
        scope = "world",
        baseName = "ab",
        schemaVersion = 1,
        onEncode = function(w) w:beginSection(1, 0):writeString(payload) end,
        onDecode = function(r) return r:readString() end,
        onReset = function(reason) resetReasons[#resetReasons + 1] = reason end,
    })

    -- Commit gen 1 -> .b.bin, then commit gen 2 -> .a.bin
    local ok1, _, gen1 = StoreManager.commitShard("core.ab_test")
    T.truthy(ok1 and gen1 == 1)
    payload = "gen-2-newer"
    local ok2, _, gen2 = StoreManager.commitShard("core.ab_test")
    T.truthy(ok2 and gen2 == 2)

    local base = "worlds/" .. uuid .. "/core/ab"
    T.truthy(Backend.exists(base .. ".b.bin") and Backend.exists(base .. ".a.bin"), "both A and B slots exist")

    -- Normal load picks gen 2 (.a.bin)
    local loaded, st = StoreManager.loadShard("core.ab_test")
    T.equal(loaded, "gen-2-newer")
    T.equal(st, "ok")

    -- Simulate interrupted/corrupt write in slot A (.a.bin) -> falls back to gen 1 (.b.bin)
    mem:truncateFile(base .. ".a.bin", 32)
    local recVal, recStatus = StoreManager.loadShard("core.ab_test")
    T.equal(recVal, "gen-1-good", "recovers previous valid slot B")
    T.equal(recStatus, "recovered")
    T.equal(StoreManager.getDiagnostics().recoveries, 1)

    -- Flip a byte inside slot B (.b.bin) -> CRC32 fails on both -> clean reset
    mem:flipByte(base .. ".b.bin", 35)
    local badVal, badStatus = StoreManager.loadShard("core.ab_test")
    T.equal(badVal, nil)
    T.equal(badStatus, "corrupt_reset")
    T.equal(resetReasons[#resetReasons], "corrupt_reset")

    -- Commit fresh valid slot under v1, then re-register store as v2 -> strict mismatch reset
    payload = "v1-fresh"
    StoreManager.commitShard("core.ab_test")
    StoreManager.registerStore({
        storeId = "core.ab_test",
        namespace = "core",
        scope = "world",
        baseName = "ab",
        schemaVersion = 2,
        onEncode = function(w) w:beginSection(1, 0):writeString(payload) end,
        onDecode = function(r) return r:readString() end,
        onReset = function(reason) resetReasons[#resetReasons + 1] = reason end,
    })
    local v2Val, v2Status = StoreManager.loadShard("core.ab_test")
    T.equal(v2Val, nil)
    T.equal(v2Status, "schema_version_mismatch")
    T.equal(resetReasons[#resetReasons], "schema_version_mismatch")
end

-- 3. Bucketed dirty-shard time-budgeted pump + OnSave full flush
do
    StoreManager.reset()
    local clock = 0
    StoreManager.setClock(function() return clock end)

    local uuid = WorldAnchor.resolveOrCreate({ anchorTable = {} })
    StoreManager.mountWorld(uuid, { saveName = "BudgetTest" })

    local writtenBuckets = {}
    StoreManager.registerStore({
        storeId = "core.actors",
        namespace = "core",
        scope = "world",
        baseName = "actors",
        bucketCount = 8,
        hotCold = true,
        priority = 20,
        schemaVersion = 1,
        onEncode = function(w, tier, bucketIdx)
            clock = clock + 2 -- simulate 2ms per shard write
            writtenBuckets[#writtenBuckets + 1] = tostring(tier) .. ":" .. tostring(bucketIdx)
            w:beginSection(1, 0):writeU16(bucketIdx)
        end,
        onDecode = function(r) return r:readU16() end,
    })

    WorldCatalog.getId(WorldCatalog.DOMAINS.ITEMS, "Base.Crowbar", true)
    for b = 0, 5 do
        StoreManager.markDirty("core.actors", "hot", b)
    end
    T.equal(StoreManager.getDirtyCount(), 7, "1 catalog + 6 dirty buckets")

    -- Budget 3ms: flushes catalog + at most 2 shards (2ms each -> stops after 2nd shard at 4ms >= 3ms)
    local flushed1 = StoreManager.pump(3)
    T.truthy(flushed1 >= 1 and flushed1 < 7, "budgeted pump stops early: " .. tostring(flushed1))
    T.falsy(WorldCatalog.isDirty(), "WorldCatalog always flushes first")
    T.truthy(StoreManager.getDirtyCount() > 0, "remaining buckets stay queued")

    -- Trigger Events.OnSave -> drains 100% of remaining dirty shards
    fireEvent("OnSave")
    T.equal(StoreManager.getDirtyCount(), 0, "OnSave drains all dirty shards")
    T.equal(#writtenBuckets, 6, "all 6 dirty buckets committed")
    StoreManager.setClock(nil)
end

-- 4. Dedicated server authority vs pure MP client read-only enforcement
do
    StoreManager.reset()
    -- Dedicated server: isServer=true, isClient=false
    roleServer, roleClient = true, false
    local srvUuid = WorldAnchor.resolveOrCreate({ anchorTable = {} })
    T.truthy(WorldAnchor.isValidUuid(srvUuid), "dedicated server mints WorldAnchor")
    StoreManager.mountWorld(srvUuid, { saveName = "DedicatedMP" })

    StoreManager.registerStore({
        storeId = "trading.traders",
        namespace = "trading",
        scope = "world",
        baseName = "traders",
        schemaVersion = 1,
        onEncode = function(w) w:beginSection(1, 0):writeString("server-ok") end,
        onDecode = function(r) return r:readString() end,
    })
    StoreManager.registerStore({
        storeId = "core.convo_ui",
        namespace = "core",
        scope = "world",
        baseName = "convo_ui",
        clientLocal = true,
        schemaVersion = 1,
        onEncode = function(w) w:beginSection(1, 0):writeString("client-chat") end,
        onDecode = function(r) return r:readString() end,
    })
    T.truthy(StoreManager.commitShard("trading.traders"), "dedicated server writes world store")

    -- Switch to pure MP client: isClient=true, isServer=false
    roleServer, roleClient = false, true
    local cliAnchor, cliAnchorErr = WorldAnchor.resolveOrCreate({ anchorTable = {} })
    T.falsy(cliAnchor, "pure client cannot create WorldAnchor")
    T.equal(cliAnchorErr, "client_anchor_forbidden")

    -- Client receives server's worldUuid via OnServerCommand
    fireEvent("OnServerCommand", WorldAnchor.COMMAND_MODULE, WorldAnchor.COMMAND_SYNC, {
        schemaVersion = 1,
        worldUuid = srvUuid,
    })
    T.equal(StoreManager.getMountedWorldUuid(), srvUuid, "client mounted worldUuid from server sync")

    -- Client writes to authoritative world store are rejected
    local cMarkOk, cMarkErr = StoreManager.markDirty("trading.traders")
    T.falsy(cMarkOk, "client markDirty rejected")
    T.equal(cMarkErr, "client_write_forbidden")

    local cCommitOk, cCommitErr = StoreManager.commitShard("trading.traders")
    T.falsy(cCommitOk, "client commitShard rejected")
    T.equal(cCommitErr, "client_write_forbidden")

    local cPruneOk, cPruneErr = StoreManager.pruneWorld("w-00000000-00000000-00000000")
    T.falsy(cPruneOk, "client pruneWorld rejected")
    T.equal(cPruneErr, "client_prune_forbidden")
    T.equal(StoreManager.getDiagnostics().authorityRejects, 3)

    -- Client CAN write local JSON stores and explicitly marked clientLocal per-world caches
    local locOk = StoreManager.saveLocalJson("core", "settings/audio.json", { playerSpeechTTS = true })
    T.truthy(locOk, "client writes local JSON")
    local locRead = StoreManager.loadLocalJson("core", "settings/audio.json")
    T.equal(locRead.playerSpeechTTS, true)

    local cliLocalOk = StoreManager.commitShard("core.convo_ui")
    T.truthy(cliLocalOk, "client writes clientLocal per-world UI cache")
    T.equal(StoreManager.loadShard("core.convo_ui"), "client-chat")
end

T.ok("psychopatz_storage_authority_and_recovery_smoke: ok")
