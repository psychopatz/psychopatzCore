-- Offline smoke test & benchmark for v2 bulk-chunk binary framing, header-peek A/B
-- recovery, auto key/string interning, zero-clone dirty-bucket checkpoints,
-- Kahlua2/UTF-8 edge cases, and SP+MP lifecycle/authority contracts.

local T = require "tests/support/test"
T.addPackagePaths()

local clientFlag, serverFlag = false, false
isClient = function() return clientFlag end
isServer = function() return serverFlag end

local Storage = require "PsychopatzCore/Storage/PsychopatzStorage"
local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
local RuntimeStore = require "PsychopatzCore/Actors/PsychopatzActorRuntimeStore"
local Persistence = require "PsychopatzCore/Actors/PsychopatzActorPersistence"

local Backend = Storage.Backend
local MemoryBackend = Storage.MemoryBackend
local BinaryCodec = Storage.BinaryCodec
local StoreManager = Storage.StoreManager
local WorldCatalog = Storage.WorldCatalog
local WorldAnchor = Storage.WorldAnchor
local P = require "PsychopatzCore/Storage/PsychopatzBinaryPrimitives"

local mem = MemoryBackend.new()
Backend.setOverride(mem)

local function mountFreshWorld(uuid)
    StoreManager.reset()
    local ok, err = StoreManager.mountWorld(uuid, { saveName = "perf_" .. uuid })
    T.truthy(ok, "mountWorld " .. tostring(err))
end

-- Build 500 realistic repeated-key records (~200 KB logical uninterned data)
local function buildRepeatedDataset(count)
    local out = {}
    for i = 1, count do
        out[i] = {
            actorId = string.format("actor:perf:%04d", i),
            factionId = (i % 2 == 0) and "faction:settlers_north" or "faction:traders_east",
            archetypeId = (i % 3 == 0) and "archetype:farmer" or "archetype:mechanic",
            presenceState = (i % 4 == 0) and "materialized" or "abstract",
            homeSettlementId = "settlement:muldraugh_central",
            standingOrder = "colony_home",
            currentActivity = "tending_crops",
            healthStatus = "healthy",
            moraleBand = "steady",
            lastKnownRegion = "knox_muldraugh",
            notes = string.format("record_payload_%04d_status_nominal_verified", i),
            worldHour = 1000 + i * 0.25,
            revision = i,
            flags = { recruited = true, injured = false, bleeding = false, hungry = false },
        }
    end
    return out
end

local function estimateUninternedKeyBytes(dataset)
    local total = 0
    local function walk(v)
        local tv = type(v)
        if tv == "string" then
            total = total + 3 + #v
        elseif tv == "table" then
            for k, val in pairs(v) do
                walk(k)
                walk(val)
            end
        elseif tv == "number" then
            total = total + 5
        else
            total = total + 1
        end
    end
    walk(dataset)
    return total
end

-- ============================================================================
-- 1. Syscall Bound (< 100 calls) & Key-Interning Compression (>= 50%)
-- ============================================================================
do
    local dataset = buildRepeatedDataset(500)
    local rawEstBytes = estimateUninternedKeyBytes(dataset)
    T.truthy(rawEstBytes >= 180000, "500-record dataset represents ~200 KB uninterned payload")

    mem:resetStats()
    local t0 = os.clock()
    local w = BinaryCodec.newShardWriter({ schemaVersion = 1, generation = 1, usesCatalog = false })
    w:beginSection(1, 0):writeValue(dataset)
    local streamOut = Backend.openDataOutput("local/core/perf_500.a.bin")
    local bytesWritten = w:writeToStream(streamOut)
    streamOut:close()
    local writeMs = (os.clock() - t0) * 1000
    local writeCalls = mem.stats.writeCalls
    local writeUtfCalls = mem.stats.writeUtfCalls

    mem:resetStats()
    local t1 = os.clock()
    local streamIn = Backend.openDataInput("local/core/perf_500.a.bin")
    local reader, rErr = BinaryCodec.newShardReader(streamIn)
    streamIn:close()
    T.truthy(reader, "reader opened: " .. tostring(rErr))
    local decoded = reader:readValue()
    local okInt, iErr = reader:verifyIntegrity()
    local readMs = (os.clock() - t1) * 1000
    local readCalls = mem.stats.readCalls
    local readUtfCalls = mem.stats.readUtfCalls

    T.truthy(okInt, "CRC32 integrity ok: " .. tostring(iErr))
    T.equal(#decoded, 500, "all 500 records decoded")
    T.equal(decoded[1].actorId, "actor:perf:0001")
    T.equal(decoded[250].standingOrder, "colony_home")
    T.equal(decoded[500].actorId, "actor:perf:0500")
    T.equal(decoded[500].flags.recruited, true)

    T.truthy(writeCalls < 100, "writeCalls < 100 (got " .. tostring(writeCalls) .. ")")
    T.truthy(readCalls < 100, "readCalls < 100 (got " .. tostring(readCalls) .. ")")

    local savingsPct = (1 - (bytesWritten / rawEstBytes)) * 100
    T.truthy(savingsPct >= 50, string.format("key interning reduced size by >= 50%% (got %.1f%%)", savingsPct))

    print(string.format(
        "[BENCH] 500-record shard: uninterned_est=%dB v2_disk=%dB savings=%.1f%% writeCalls=%d(utf=%d) readCalls=%d(utf=%d) write=%.2fms read=%.2fms",
        rawEstBytes, bytesWritten, savingsPct, writeCalls, writeUtfCalls, readCalls, readUtfCalls, writeMs, readMs
    ))
end

-- ============================================================================
-- 2. Intern Table 65,535 Cap Graceful Fallback (Real 65,535-Entry Stress Test)
-- ============================================================================
do
    local w = BinaryCodec.newShardWriter({ schemaVersion = 1, generation = 1, usesCatalog = false })
    local sec = w:beginSection(1, 0)
    for i = 1, 65535 do
        local idx = sec:tryIntern("k" .. tostring(i))
        if i == 1 then T.equal(idx, 1, "first interned ID is 1") end
        if i == 65535 then T.equal(idx, 65535, "65535th interned ID succeeds") end
    end
    T.equal(sec:tryIntern("k65536_overflow"), nil, "65536th tryIntern returns nil instead of wrapping/throwing")

    -- BinaryValues must gracefully fall back to inline VAL_STR when intern table is full
    sec:writeValue({ k65536_overflow_key = "k65536_overflow_val", k1 = "k1" })
    local sOut = Backend.openDataOutput("local/core/intern_overflow.a.bin")
    local bytesWritten = w:writeToStream(sOut)
    sOut:close()
    T.truthy(bytesWritten > 0, "65535-entry intern shard wrote cleanly")

    local sIn = Backend.openDataInput("local/core/intern_overflow.a.bin")
    local r, rErr = BinaryCodec.newShardReader(sIn)
    sIn:close()
    T.truthy(r, "65535-entry intern shard opened cleanly: " .. tostring(rErr))
    local val = r:readValue()
    T.truthy(r:verifyIntegrity(), "65535-entry intern shard CRC ok")
    T.equal(val.k65536_overflow_key, "k65536_overflow_val", "overflow key/value fell back to VAL_STR and round-tripped")
    T.equal(val.k1, "k1", "already-interned key/value round-tripped")
end

-- ============================================================================
-- 3. Header-Peek A/B Selection (1 Body Read on Healthy Load + Fallback)
-- ============================================================================
do
    mountFreshWorld("w-a1b2c3d4-00000001-00000001")
    StoreManager.registerStore({
        storeId = "test.ab_peek", namespace = "core", scope = "world",
        baseName = "ab_peek", schemaVersion = 1, usesCatalog = false,
    })
    T.truthy(StoreManager.commitShard("test.ab_peek", nil, nil, function(w)
        w:beginSection(1, 0):writeValue({ gen = 1, tag = "slot_b_gen1" })
    end))
    T.truthy(StoreManager.commitShard("test.ab_peek", nil, nil, function(w)
        w:beginSection(1, 0):writeValue({ gen = 2, tag = "slot_a_gen2" })
    end))

    mem:resetStats()
    local loaded, status = StoreManager.loadShard("test.ab_peek", nil, nil, function(r) return r:readValue() end)
    T.equal(status, "ok", "healthy load returns ok")
    T.equal(loaded.gen, 2, "highest generation (gen 2) selected")
    T.equal(mem.stats.readUtfCalls, 1, "only winning slot body read (1 readUTF, not 2)")

    -- Corrupt gen 2 (.a.bin) body and verify fallback to gen 1 (.b.bin)
    local base = "worlds/w-a1b2c3d4-00000001-00000001/core/ab_peek"
    mem:flipByte(base .. ".a.bin", 34)
    local rec, recStatus = StoreManager.loadShard("test.ab_peek", nil, nil, function(r) return r:readValue() end)
    T.equal(recStatus, "recovered", "corrupt gen 2 recovers gen 1")
    T.equal(rec.gen, 1, "recovered payload matches gen 1")
    T.equal(rec.tag, "slot_b_gen1")
end

-- ============================================================================
-- 4. Idle Checkpoint Zero-Work & 1-Actor Hot-Only Commit (500 Actors)
-- ============================================================================
do
    mountFreshWorld("w-a1b2c3d4-00000002-00000002")
    local reg = Actors.NewRegistry()
    -- Build 500 valid actors via Factory.Generate + bulk Registry:Load (O(N))
    local bulkActors = {}
    for i = 1, 500 do
        local id = string.format("actor:bulk:%04d", i)
        local a = assert(Actors.Factory.Generate({
            actorId = id, ownerMod = "ProjectHoomans", identitySeed = 1000 + i,
        }))
        a.world = { actorId = id, location = { position = { x = 10000 + i, y = 9000 + i, z = 0 } } }
        bulkActors[i] = a
    end
    local okLoad, lErr = reg:Load({
        schema = Persistence.SCHEMA, schemaVersion = Persistence.SCHEMA_VERSION,
        revision = 500, lifecycleRevision = 1, actors = bulkActors,
    })
    T.truthy(okLoad, "bulk load 500 actors: " .. tostring(lErr))

    T.truthy(RuntimeStore.Attach(reg), "attach 500-actor registry")
    RuntimeStore.ResetDirtyStats()
    local tSave0 = os.clock()
    local initCommits = StoreManager.checkpoint("initial_save")
    local initialSaveMs = (os.clock() - tSave0) * 1000
    T.truthy(initCommits >= 33, "initial 500-actor checkpoint committed 16 cold + 16 hot + meta + manifest")

    local initStats = RuntimeStore.GetDirtyStats()
    T.equal(initStats.actorsEncoded, 500, "initial full save encoded all 500 actors")
    T.equal(initStats.coldCommits, 16, "initial full save wrote 16 cold buckets")
    T.equal(initStats.hotCommits, 16, "initial full save wrote 16 hot buckets")

    -- Idle checkpoint: MUST do 0 encodes, 0 commits, 0 manifest rewrites
    RuntimeStore.ResetDirtyStats()
    mem:resetStats()
    local tIdle0 = os.clock()
    local idleCommits = StoreManager.checkpoint("server_every_one_minute")
    local idleMs = (os.clock() - tIdle0) * 1000
    local idleStats = RuntimeStore.GetDirtyStats()

    T.equal(idleCommits, 0, "idle checkpoint performs 0 shard commits")
    T.equal(idleStats.idleSkips, 1, "idle checkpoint hit O(1) idle skip")
    T.equal(idleStats.actorsEncoded, 0, "idle checkpoint encoded 0 actors")
    T.equal(idleStats.coldCommits, 0, "idle checkpoint committed 0 cold buckets")
    T.equal(idleStats.hotCommits, 0, "idle checkpoint committed 0 hot buckets")
    T.equal(idleStats.metaCommits, 0, "idle checkpoint committed 0 meta shards")
    T.equal(mem.stats.writeCalls, 0, "idle checkpoint performed 0 stream writes (0 manifest rewrites)")

    -- Mutate 1 actor's hot field (world) -> 1 hot bucket, 0 cold buckets
    RuntimeStore.ResetDirtyStats()
    mem:resetStats()
    local targetId = "actor:bulk:0250"
    local before = reg:Peek(targetId)
    local updated, cErr = reg:Commit(targetId, {
        world = {
            actorId = targetId,
            location = { position = { x = 12345, y = 6789, z = 1 } },
        },
    }, before.revision, { returnClone = false })
    T.truthy(updated, "hot commit succeeded: " .. tostring(cErr))

    local tHot0 = os.clock()
    local hotCommits = StoreManager.checkpoint("server_every_one_minute")
    local hotMs = (os.clock() - tHot0) * 1000
    local hotStats = RuntimeStore.GetDirtyStats()

    T.equal(hotStats.coldCommits, 0, "1-actor hot mutation committed 0 cold buckets")
    T.equal(hotStats.hotCommits, 1, "1-actor hot mutation committed exactly 1 hot bucket")
    T.equal(hotStats.metaCommits, 1, "1-actor hot mutation updated meta revision once")
    T.truthy(hotStats.actorsEncoded > 0 and hotStats.actorsEncoded < 80,
        "only single dirty bucket actors encoded (got " .. tostring(hotStats.actorsEncoded) .. ")")
    T.truthy(hotCommits >= 1, "checkpoint reported dirty commits")

    -- Reload into a fresh registry and confirm mutated hot position survived
    local reg2 = Actors.NewRegistry()
    RuntimeStore.Attach(reg2)
    T.equal(reg2:Count(), 500, "all 500 actors restored")
    local restored = reg2:Peek(targetId)
    T.equal(restored.world.location.position.x, 12345, "mutated hot x persisted")
    T.equal(restored.world.location.position.y, 6789, "mutated hot y persisted")
    T.equal(restored.world.location.position.z, 1, "mutated hot z persisted")

    print(string.format(
        "[BENCH] 500-actor runtime store: initialSave=%.2fms idleCheckpoint=%.3fms(writes=0) 1actorHotCheckpoint=%.2fms(encoded=%d,hot=1,cold=0)",
        initialSaveMs, idleMs, hotMs, hotStats.actorsEncoded
    ))
end

-- ============================================================================
-- 5. UTF-8 / Embedded-Null / >48KB Multi-Chunk / IEEE-754 Edge Cases
-- ============================================================================
do
    local bigStr = string.rep("A\0José—中\255", 5500) -- > 55 KB, spans 3+ 24 KB chunks
    local payload = {
        ascii = "hello_world_123",
        empty = "",
        embeddedNull = "head\0middle\0\0tail",
        nonAscii = "José — 中 — Kumusta",
        multiChunk = bigStr,
        negOne = -1,
        minI32 = -2147483648,
        maxI32 = 2147483647,
        zero = 0,
        negZero = -0.0,
        subnormal = 5e-324,
        smallFloat = 1e-38,
        epochMs = 1796210569949,
        frac = -123456.789012345,
    }
    local w = BinaryCodec.newShardWriter({ schemaVersion = 1, generation = 1, usesCatalog = false })
    local sec = w:beginSection(1, 0)
    sec:writeValue(payload)
    sec:writeF32(0.0)
    sec:writeF32(-0.0)
    sec:writeF32(1.5e-38)
    sec:writeF64(1796210569949)
    sec:writeI64(-9007199254740991)
    local sOut = Backend.openDataOutput("local/core/edge_cases.a.bin")
    w:writeToStream(sOut)
    sOut:close()

    local sIn = Backend.openDataInput("local/core/edge_cases.a.bin")
    local r = assert(BinaryCodec.newShardReader(sIn))
    sIn:close()
    local out = r:readValue()
    local f0, fNeg0, fSub = r:readF32(), r:readF32(), r:readF32()
    local dEpoch = r:readF64()
    local i64Min = r:readI64()
    T.truthy(r:verifyIntegrity(), "edge cases CRC ok")

    T.equal(out.ascii, payload.ascii)
    T.equal(out.empty, "")
    T.equal(out.embeddedNull, payload.embeddedNull, "embedded NUL bytes preserved")
    T.equal(out.nonAscii, payload.nonAscii, "UTF-8 non-ASCII preserved")
    T.equal(out.multiChunk, bigStr, ">48 KB multi-chunk string preserved byte-for-byte")
    T.equal(out.negOne, -1)
    T.equal(out.minI32, -2147483648)
    T.equal(out.maxI32, 2147483647)
    T.equal(out.zero, 0)
    T.equal(1 / out.negZero, -math.huge, "-0.0 sign bit preserved in F64")
    T.equal(out.subnormal, 5e-324, "IEEE-754 F64 subnormal preserved")
    T.equal(out.epochMs, 1796210569949, "millisecond epoch integer preserved exactly")
    T.equal(f0, 0)
    T.equal(1 / fNeg0, -math.huge, "-0.0 sign bit preserved in F32")
    T.truthy(math.abs(fSub - 1.5e-38) < 1e-44, "small F32 preserved")
    T.equal(dEpoch, 1796210569949)
    T.equal(i64Min, -9007199254740991)
end

-- ============================================================================
-- 6. SP + MP Authority, WorldAnchorSync, Unmount Isolation, DS Catalog & v1 Reject
-- ============================================================================
do
    -- 6a. Pure MP client write rejection + WorldAnchorSync mount
    mountFreshWorld("w-a1b2c3d4-00000003-00000003")
    StoreManager.registerStore({
        storeId = "test.mp_world", namespace = "core", scope = "world",
        baseName = "mp_world", schemaVersion = 1, usesCatalog = true,
    })
    clientFlag, serverFlag = true, false
    local okCli, cliErr = StoreManager.commitShard("test.mp_world", nil, nil, function(w)
        w:beginSection(1, 0):writeValue({ bad = true })
    end)
    T.falsy(okCli, "pure MP client cannot write world shard")
    T.equal(cliErr, "client_write_forbidden")

    local okAnchor = WorldAnchor.setClientWorldUuid("w-a1b2c3d4-00000004-00000004")
    T.truthy(okAnchor, "WorldAnchorSync applies server UUID on client")
    T.equal(WorldAnchor.getActiveUuid(), "w-a1b2c3d4-00000004-00000004")

    -- 6b. Dedicated Server atomic WorldCatalog-before-shard flush
    clientFlag, serverFlag = false, true
    mountFreshWorld("w-a1b2c3d4-00000005-00000005")
    StoreManager.registerStore({
        storeId = "test.ds_shard", namespace = "core", scope = "world",
        baseName = "ds_shard", schemaVersion = 1, usesCatalog = true,
    })
    local catId = WorldCatalog.getId(WorldCatalog.DOMAINS.ITEMS, "Base.Katana", true)
    T.truthy(catId and catId >= 1, "catalog allocated ID")
    T.truthy(WorldCatalog.isDirty(), "catalog dirty before shard commit")
    T.truthy(StoreManager.commitShard("test.ds_shard", nil, nil, function(w)
        w:beginSection(1, 0):writeU16(catId)
    end))
    T.falsy(WorldCatalog.isDirty(), "Dedicated Server commitShard flushed WorldCatalog atomically")

    -- 6c. OnMainMenuEnter / unmountWorld clears WorldCatalog & dirty state (no cross-world leak)
    StoreManager.unmountWorld()
    T.equal(StoreManager.getMountedWorldUuid(), nil, "unmountWorld clears mounted UUID")
    T.equal(WorldCatalog.getId(WorldCatalog.DOMAINS.ITEMS, "Base.Katana", false), nil,
        "unmountWorld clears WorldCatalog entries so world B cannot inherit world A IDs")

    -- 6d. v1 format rejection (format_version_mismatch) + onReset invoked
    clientFlag, serverFlag = false, false
    mountFreshWorld("w-a1b2c3d4-00000006-00000006")
    local resetStatus = nil
    StoreManager.registerStore({
        storeId = "test.v1_legacy", namespace = "core", scope = "world",
        baseName = "v1_legacy", schemaVersion = 1, usesCatalog = false,
        onReset = function(st) resetStatus = st end,
    })
    -- Write raw v1 28-byte header (magic=PZS1, formatVersion=1)
    local v1Raw = P.packU32(BinaryCodec.MAGIC)
        .. P.packU16(1) -- FORMAT_VERSION = 1 (legacy)
        .. P.packU16(1) -- schemaVersion = 1
        .. P.packU16(0) -- flags
        .. P.packU16(0) -- sectionCount
        .. P.packI64(1) -- generation = 1
        .. P.packU32(0) -- payloadBytes = 0
        .. P.packU32(0) -- crc32 = 0
    mem:corruptBytes("worlds/w-a1b2c3d4-00000006-00000006/core/v1_legacy.b.bin", v1Raw)
    -- PZ -debug mode trips a red stack-trace popup on ANY Lua error() even inside pcall.
    -- Verify v1 rejection, bad_magic, and truncated_header return cleanly with 0 error() calls.
    local origError, luaErrorsThrown = error, 0
    error = function(...) luaErrorsThrown = luaErrorsThrown + 1; return origError(...) end
    local v1Data, v1Status = StoreManager.loadShard("test.v1_legacy", nil, nil, function(r) return r:readValue() end)
    mem:corruptBytes("worlds/w-a1b2c3d4-00000006-00000006/core/v1_legacy.b.bin", "NOPE" .. string.rep("\0", 30))
    local badData, badStatus = StoreManager.loadShard("test.v1_legacy", nil, nil, function(r) return r:readValue() end)
    mem:corruptBytes("worlds/w-a1b2c3d4-00000006-00000006/core/v1_legacy.b.bin", "short")
    local truncData, truncStatus = StoreManager.loadShard("test.v1_legacy", nil, nil, function(r) return r:readValue() end)
    error = origError
    T.equal(luaErrorsThrown, 0, "v1 / bad_magic / truncated_header must not throw Lua error() inside pcall")
    T.equal(v1Data, nil, "v1 shard rejected cleanly")
    T.equal(v1Status, "format_version_mismatch", "v1 shard returns format_version_mismatch")
    T.equal(resetStatus, "corrupt_reset", "onReset callback invoked on final corrupt_reset")
    T.equal(badData, nil, "bad_magic shard rejected cleanly")
    T.equal(badStatus, "corrupt_reset")
    T.equal(truncData, nil, "truncated header shard rejected cleanly")
    T.equal(truncStatus, "corrupt_reset")
end

print("psychopatz_storage_perf_and_framing_smoke: PASS")
