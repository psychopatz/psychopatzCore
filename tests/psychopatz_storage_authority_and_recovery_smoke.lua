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

-- 5. Bug 1 regression: A/B even-generation WorldCatalog & manifest must never roll back to stale slot B
do
    roleServer, roleClient = false, false
    StoreManager.reset()
    local uuid = WorldAnchor.resolveOrCreate({ anchorTable = {} })
    StoreManager.mountWorld(uuid, { saveName = "ABPureDecode" })

    -- Gen 1 -> catalog.b.bin + manifest.b.bin
    local id1 = WorldCatalog.getId(WorldCatalog.DOMAINS.ITEMS, "Base.Gen1Item", true)
    T.truthy(id1)
    StoreManager.flushAll()

    -- Gen 2 -> catalog.a.bin + manifest.a.bin (higher generation in slot A)
    local id2 = WorldCatalog.getId(WorldCatalog.DOMAINS.ITEMS, "Base.Gen2Item", true)
    T.truthy(id2)
    StoreManager.registerStore({
        storeId = "core.ab_gen2", namespace = "core", scope = "world",
        baseName = "ab_gen2", schemaVersion = 1,
        onEncode = function(w) w:beginSection(1, 0):writeU16(42) end,
        onDecode = function(r) return r:readU16() end,
    })
    StoreManager.commitShard("core.ab_gen2")
    StoreManager.commitShard("core.ab_gen2")
    StoreManager.flushAll()

    -- Unmount & remount: slot A (gen 2) is probed first, slot B (gen 1) second.
    -- Pure decoding must keep gen 2 live state intact.
    StoreManager.unmountWorld()
    T.equal(StoreManager.getMountedWorldUuid(), nil, "unmountWorld clears mountedUuid")
    T.equal(WorldCatalog.getId(WorldCatalog.DOMAINS.ITEMS, "Base.Gen2Item", false), nil, "unmountWorld resets WorldCatalog")

    StoreManager.mountWorld(uuid, { saveName = "ABPureDecode" })
    T.equal(WorldCatalog.getId(WorldCatalog.DOMAINS.ITEMS, "Base.Gen2Item", false), id2,
        "remount keeps gen 2 WorldCatalog entry instead of rolling back to slot B gen 1")
    T.equal(WorldCatalog.getValue(WorldCatalog.DOMAINS.ITEMS, id2), "Base.Gen2Item")

    -- Corrupt slot B payload so CRC fails after decode: gen 2 must remain unpolluted
    mem:flipByte("worlds/" .. uuid .. "/catalog.b.bin", 36)
    StoreManager.mountWorld(uuid, { saveName = "ABPureDecode" })
    T.equal(WorldCatalog.getId(WorldCatalog.DOMAINS.ITEMS, "Base.Gen2Item", false), id2,
        "corrupt slot B does not pollute live WorldCatalog")
end

-- 6. Bug 3 regression: OnPostSave manifest ordering, OnMainMenuEnter unmount, MP client WorldAnchorRequest
do
    roleServer, roleClient = false, false
    StoreManager.reset()
    local uuid = WorldAnchor.resolveOrCreate({ anchorTable = {} })
    StoreManager.mountWorld(uuid, { saveName = "LifecycleOrder" })

    StoreManager.registerStore({
        storeId = "core.late_save", namespace = "core", scope = "world",
        baseName = "late_save", schemaVersion = 1,
        onEncode = function(w) w:beginSection(1, 0):writeString("saved-in-OnSave") end,
        onDecode = function(r) return r:readString() end,
    })

    -- Simulate a feature mod committing during OnSave, followed by OnPostSave
    fireEvent("OnSave")
    StoreManager.commitShard("core.late_save")
    fireEvent("OnPostSave")
    local entry = StoreManager.listWorlds().worlds[uuid]
    T.truthy(entry, "world entry written on OnPostSave")
    local hasLate = false
    for i = 1, #(entry.shards or {}) do
        if string.find(entry.shards[i], "late_save", 1, true) then hasLate = true end
    end
    T.truthy(hasLate, "OnPostSave captures shards committed during OnSave with zero lag")

    -- OnMainMenuEnter flushes & unmounts cleanly so SP state never leaks into MP
    fireEvent("OnMainMenuEnter")
    T.equal(StoreManager.getMountedWorldUuid(), nil, "OnMainMenuEnter unmounts world")
    T.equal(WorldAnchor.getActiveUuid(), nil, "OnMainMenuEnter clears WorldAnchor")

    -- Pure MP client requests WorldAnchor on OnCreatePlayer until synced
    roleServer, roleClient = false, true
    local sentClientCmds = {}
    sendClientCommand = function(mod, cmd, args)
        sentClientCmds[#sentClientCmds + 1] = { mod = mod, cmd = cmd, args = args }
    end
    fireEvent("OnCreatePlayer", 0, {})
    T.equal(#sentClientCmds, 1, "pure client requests WorldAnchor on OnCreatePlayer")
    T.equal(sentClientCmds[1].mod, WorldAnchor.COMMAND_MODULE)
    T.equal(sentClientCmds[1].cmd, WorldAnchor.COMMAND_REQUEST)

    -- After sync arrives, subsequent OnCreatePlayer does not spam requests
    fireEvent("OnServerCommand", WorldAnchor.COMMAND_MODULE, WorldAnchor.COMMAND_SYNC, {
        schemaVersion = 1, worldUuid = uuid,
    })
    fireEvent("OnCreatePlayer", 0, {})
    T.equal(#sentClientCmds, 1, "synced client does not re-request WorldAnchor")
    sendClientCommand = nil
end

-- 7. Dedicated Server: atomic WorldCatalog-before-shard flush & EveryTenMinutes/EveryOneMinute checkpointing
do
    roleServer, roleClient = true, false
    StoreManager.reset()
    local clock = 1000
    StoreManager.setClock(function() return clock end)
    Storage._lastServerCheckpointMs = 0

    local uuid = WorldAnchor.resolveOrCreate({ anchorTable = {} })
    StoreManager.mountWorld(uuid, { saveName = "DedicatedMPCheckpoint" })

    -- 7a. Atomic catalog flush BEFORE dependent shard commit (even if catalog ID minted inside encodeFn)
    local mintedId
    StoreManager.registerStore({
        storeId = "core.ds_dep", namespace = "core", scope = "world",
        baseName = "ds_dep", schemaVersion = 1, usesCatalog = true,
        onEncode = function(w)
            mintedId = WorldCatalog.getId(WorldCatalog.DOMAINS.ITEMS, "Base.ServerOnlyAxe", true)
            w:beginSection(1, 0):writeU32(mintedId)
        end,
        onDecode = function(r) return r:readU32() end,
    })
    local okDep = StoreManager.commitShard("core.ds_dep")
    T.truthy(okDep, "dependent shard commit succeeded on dedicated server")
    T.falsy(WorldCatalog.isDirty(), "WorldCatalog flushed atomically before dependent shard commit")
    T.truthy(Backend.exists("worlds/" .. uuid .. "/catalog.b.bin"), "catalog persisted on disk without OnSave")

    -- Simulate abrupt server crash/restart right after commitShard (never ran OnSave/flushAll)
    WorldCatalog.reset()
    StoreManager.mountWorld(uuid, { saveName = "DedicatedMPCheckpoint" })
    T.equal(WorldCatalog.getValue(WorldCatalog.DOMAINS.ITEMS, mintedId), "Base.ServerOnlyAxe",
        "catalog ID survives abrupt dedicated server restart with zero dangling refs")

    -- 7b. Dedicated Server periodic checkpoint via EveryTenMinutes & EveryOneMinute (no OnSave/OnPostSave)
    local dsValue = "v1"
    StoreManager.registerStore({
        storeId = "core.ds_periodic", namespace = "core", scope = "world",
        baseName = "ds_periodic", schemaVersion = 1,
        onEncode = function(w) w:beginSection(1, 0):writeString(dsValue) end,
        onDecode = function(r) return r:readString() end,
    })
    StoreManager.registerSaveCallback("test.ds_periodic", function()
        StoreManager.commitShard("core.ds_periodic", nil, nil, nil, { skipIfUnchanged = true })
    end)
    StoreManager.registerSaveCallback("test.ds_faulty", function()
        error("simulated_mod_callback_fault")
    end)

    -- First EveryTenMinutes checkpoints dirty shard + writes manifest/worlds/index.json despite faulty peer
    fireEvent("EveryTenMinutes")
    T.equal(StoreManager.loadShard("core.ds_periodic"), "v1", "EveryTenMinutes persisted dedicated server store")
    T.truthy(StoreManager.listWorlds().worlds[uuid], "EveryTenMinutes updated worlds/index.json on dedicated server")
    T.truthy(StoreManager.getDiagnostics().errors >= 1, "faulty callback recorded without blocking checkpoint")

    -- Second EveryTenMinutes with zero mutations performs ZERO disk writes (both shard & manifest skipped)
    local commitsAfterFirst = StoreManager.getDiagnostics().commits
    fireEvent("EveryTenMinutes")
    T.equal(StoreManager.getDiagnostics().commits, commitsAfterFirst,
        "idle dedicated server checkpoint writes zero shards and skips redundant manifest")

    -- Real-time day fallback: mutating state + advancing wall clock >= 60s triggers EveryOneMinute checkpoint
    dsValue = "v2-realtime"
    clock = clock + Storage.DEDICATED_CHECKPOINT_INTERVAL_MS
    fireEvent("EveryOneMinute")
    T.equal(StoreManager.loadShard("core.ds_periodic"), "v2-realtime",
        "EveryOneMinute wall-clock gate checkpoints mutated store on dedicated server")

    -- SP (isServer=false) does NOT run dedicated server periodic checkpoints
    roleServer, roleClient = false, false
    dsValue = "v3-sp-only"
    fireEvent("EveryTenMinutes")
    T.equal(StoreManager.loadShard("core.ds_periodic"), "v2-realtime",
        "SP does not trigger dedicated-server EveryTenMinutes checkpoint")

    -- Confirm misleading client-only events are NOT registered by PsychopatzStorage
    T.equal(eventHandlers["OnServerStartSaving"], nil, "OnServerStartSaving must not be hooked")
    T.equal(eventHandlers["OnServerFinishSaving"], nil, "OnServerFinishSaving must not be hooked")
    StoreManager.setClock(nil)
end

T.ok("psychopatz_storage_authority_and_recovery_smoke: ok")
