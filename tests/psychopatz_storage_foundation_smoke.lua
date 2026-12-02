-- Offline smoke test: binary codec round-trip fidelity (primitives, >16KB UTF-8
-- chunked strings, bitmasks, enums, interned strings, WorldCatalog IDs,
-- SchemaCodec default elision & pipeline, and nested virtual inventories).

local T = require "tests/support/test"
T.addPackagePaths()

isClient = function() return false end
isServer = function() return false end

local Storage = require "PsychopatzCore/Storage/PsychopatzStorage"
local Inventory = require "PsychopatzCore/Inventory/PsychopatzInventory"

local Backend = Storage.Backend
local MemoryBackend = Storage.MemoryBackend
local BinaryCodec = Storage.BinaryCodec
local WorldCatalog = Storage.WorldCatalog
local SchemaCodec = Storage.SchemaCodec
local InvC = Inventory.Constants

local mem = MemoryBackend.new()
Backend.setOverride(mem)

-- 1. Path safety validation
do
    local okPath, err = Backend.normalizePath("../escape.bin")
    T.falsy(okPath, "reject parent traversal")
    T.equal(err, "parent_traversal_forbidden")

    okPath, err = Backend.normalizePath("/etc/passwd")
    T.falsy(okPath, "reject absolute path")
    T.equal(err, "absolute_path_forbidden")

    okPath, err = Backend.normalizePath("local/core/bad.exe")
    T.falsy(okPath, "reject forbidden ext")
    T.equal(err, "forbidden_extension")

    okPath, err = Backend.normalizePath("local/core/CON.json")
    T.falsy(okPath, "reject reserved OS name")
    T.equal(err, "reserved_name_forbidden")

    okPath = Backend.normalizePath("local/hoomans/opera_exports/scene1.lua")
    T.equal(okPath, "local/hoomans/opera_exports/scene1.lua", "allow .lua export")
end

-- 2. Raw BinaryCodec primitives + >16KB UTF-8 chunked string + interning
do
    local multiByte = string.rep("A\226\156\147B\240\159\148\165", 10000) -- ~90KB (> 65,535 writeUTF limit!)
    T.truthy(#multiByte > 70000, "test string must exceed Java 65,535 writeUTF cap")

    local ROLE_ENUM = { TRADER = 1, GUARD = 2, MEDIC = 3 }
    local ROLE_REV = { [1] = "TRADER", [2] = "GUARD", [3] = "MEDIC" }

    local writer = BinaryCodec.newShardWriter({
        schemaVersion = 7,
        generation = 42,
        usesCatalog = true,
    })
    local sec = writer:beginSection(1, 0)
    sec:writeBool(true)
    sec:writeBool(false)
    sec:writeU8(251)
    sec:writeI8(-120)
    sec:writeU16(60123)
    sec:writeI16(-29876)
    sec:writeI32(-123456789)
    sec:writeU32(3123456789)
    sec:writeI64(1735689600123)
    sec:writeF32(123.5)
    sec:writeF64(987654.3210987)
    sec:writeScaledI16(-0.425, 1000)
    sec:writeScaledU16(0.875, 1000)
    sec:writeBitmask(2047)
    sec:writeEnum("MEDIC", ROLE_ENUM)
    sec:writeInterned("Base.Bandage")
    sec:writeInterned("Base.Axe")
    sec:writeInterned("Base.Bandage")
    sec:writeString(nil)
    sec:writeString("")
    sec:writeString(multiByte)
    sec:writeValue({ nested = { 1, 2.5, true, "ok" }, flag = false })

    local out = Backend.openDataOutput("local/core/prim_test.bin")
    T.truthy(out, "openDataOutput")
    local writtenBytes, crc = writer:writeToStream(out)
    out:close()
    T.truthy(writtenBytes > #multiByte, "written bytes include envelope")
    T.truthy(crc >= 0, "valid crc32")

    local inp = Backend.openDataInput("local/core/prim_test.bin")
    local reader, rErr = BinaryCodec.newShardReader(inp)
    T.truthy(reader, "newShardReader: " .. tostring(rErr))
    T.equal(reader.header.schemaVersion, 7)
    T.equal(reader.header.generation, 42)

    T.equal(reader:readBool(), true)
    T.equal(reader:readBool(), false)
    T.equal(reader:readU8(), 251)
    T.equal(reader:readI8(), -120)
    T.equal(reader:readU16(), 60123)
    T.equal(reader:readI16(), -29876)
    T.equal(reader:readI32(), -123456789)
    T.equal(reader:readU32(), 3123456789)
    T.equal(reader:readI64(), 1735689600123)
    T.near(reader:readF32(), 123.5, 1e-4)
    T.near(reader:readF64(), 987654.3210987, 1e-7)
    T.near(reader:readScaledI16(1000), -0.425, 1e-3)
    T.near(reader:readScaledU16(1000), 0.875, 1e-3)
    T.equal(reader:readBitmask(), 2047)
    T.equal(reader:readEnum(ROLE_REV), "MEDIC")
    T.equal(reader:readInterned(), "Base.Bandage")
    T.equal(reader:readInterned(), "Base.Axe")
    T.equal(reader:readInterned(), "Base.Bandage")
    T.equal(reader:readString(), nil)
    T.equal(reader:readString(), "")
    T.equal(reader:readString(), multiByte, "70KB+ UTF-8 chunked round-trip")
    local val = reader:readValue()
    T.equal(val.flag, false)
    T.equal(val.nested[1], 1)
    T.near(val.nested[2], 2.5, 1e-6)
    T.equal(val.nested[4], "ok")

    local okInt, intErr = reader:verifyIntegrity()
    inp:close()
    T.truthy(okInt, "CRC32 integrity check: " .. tostring(intErr))
end

-- 3. WorldCatalog + ItemTypeRegistry lockstep + SchemaCodec + Inventory binary round-trip
do
    WorldCatalog.reset()
    Inventory.ItemTypeRegistry.load(nil)

    local axeId = Inventory.getItemTypeId("Base.Axe", true)
    local bandId = Inventory.getItemTypeId("Base.Bandage", true)
    T.equal(WorldCatalog.getId(WorldCatalog.DOMAINS.ITEMS, "Base.Axe", false), axeId, "catalog mirrors ItemTypeRegistry")
    T.equal(WorldCatalog.getValue(WorldCatalog.DOMAINS.ITEMS, bandId), "Base.Bandage")

    local archId = WorldCatalog.getId(WorldCatalog.DOMAINS.ARCHETYPES, "archetype.scavenger", true)
    T.truthy(archId > 0, "archetype catalog ID")

    local vstore = Inventory.createVirtualInventory({ maxWeight = 45, revision = 9 })
    vstore:add(Inventory.ItemRecord.new(axeId, 1, InvC.FLAG_CONDITION, InvC.CODEC_WEAPON, { condition = 8, conditionMax = 10 }, 3.0))
    vstore:add(Inventory.ItemRecord.new(bandId, 5, 0, InvC.CODEC_GENERIC, {}, 0.1))

    local actorSchema = SchemaCodec.defineSchema({
        id = "test.actor",
        schemaVersion = 2,
        fields = {
            { name = "actorId", type = "string", required = true },
            { name = "archetype", type = "catalog", domain = WorldCatalog.DOMAINS.ARCHETYPES },
            { name = "state", type = "enum", enum = { IDLE = 1, ACTIVE = 2 }, default = "IDLE" },
            { name = "morale", type = "scaled_i16", scale = 1000, default = 0 },
            { name = "inv", type = "inventory" },
            { name = "tags", type = "array", itemField = { type = "catalog", domain = WorldCatalog.DOMAINS.TAGS }, maxItems = 8 },
        },
        prepare = function(rec)
            rec.prepared = true
            return rec
        end,
    })

    -- Pipeline aborts before apply when required field is missing
    local applied = false
    local pOk, pErr = SchemaCodec.runPipeline(actorSchema, { morale = 0.2 }, function() applied = true end)
    T.falsy(pOk, "pipeline rejects invalid record")
    T.falsy(applied, "apply never ran on validation failure")
    T.contains(pErr, "missing_required_field")

    -- Default-value elision: record with defaults encodes smaller than populated record
    local defaultRec = { actorId = "a-1", state = "IDLE", morale = 0 }
    local fullRec = {
        actorId = "a-2",
        archetype = "archetype.scavenger",
        state = "ACTIVE",
        morale = 0.625,
        inv = vstore,
        tags = { "survivor", "caravan" },
    }

    local wDef = BinaryCodec.newShardWriter({ schemaVersion = 2, generation = 1 })
    SchemaCodec.encodeRecord(actorSchema, defaultRec, wDef:beginSection(1, 0), WorldCatalog)
    local outDef = Backend.openDataOutput("local/core/schema_def.bin")
    local defBytes = wDef:writeToStream(outDef)
    outDef:close()

    local wFull = BinaryCodec.newShardWriter({ schemaVersion = 2, generation = 1, usesCatalog = true })
    SchemaCodec.encodeRecord(actorSchema, fullRec, wFull:beginSection(1, 0), WorldCatalog)
    local outFull = Backend.openDataOutput("local/core/schema_full.bin")
    local fullBytes = wFull:writeToStream(outFull)
    outFull:close()
    T.truthy(defBytes < fullBytes, "default-value elision reduces payload size")

    local inpFull = Backend.openDataInput("local/core/schema_full.bin")
    local rFull = BinaryCodec.newShardReader(inpFull)
    local decoded, dErr = SchemaCodec.decodeRecord(actorSchema, rFull, WorldCatalog)
    T.truthy(decoded, "decode full schema: " .. tostring(dErr))
    T.truthy(rFull:verifyIntegrity(), "schema shard integrity")
    inpFull:close()

    T.equal(decoded.actorId, "a-2")
    T.equal(decoded.archetype, "archetype.scavenger")
    T.equal(decoded.state, "ACTIVE")
    T.near(decoded.morale, 0.625, 1e-3)
    T.equal(decoded.tags[1], "survivor")
    T.equal(decoded.tags[2], "caravan")

    local restoredInv, invErr = Inventory.Serializer.deserialize(decoded.inv)
    T.truthy(restoredInv, "Inventory.Serializer.deserialize restored binary envelope: " .. tostring(invErr))
    T.equal(restoredInv.revision, vstore.revision)
    T.equal(restoredInv.maxWeight, 45)
    T.equal(#restoredInv.records, 2)
    T.equal(restoredInv.records[1][InvC.TYPE_ID], axeId)
    T.equal(restoredInv.records[1][InvC.STATE].condition, 8)
    T.equal(restoredInv.records[2][InvC.QUANTITY], 5)

    -- Strict schema version mismatch returns error
    local wrongSchema = SchemaCodec.defineSchema({ id = "test.actor.v3", schemaVersion = 3, fields = {} })
    local inpWrong = Backend.openDataInput("local/core/schema_def.bin")
    local rWrong = BinaryCodec.newShardReader(inpWrong)
    local badRec, badErr = SchemaCodec.decodeRecord(wrongSchema, rWrong, WorldCatalog)
    inpWrong:close()
    T.falsy(badRec, "reject schema version mismatch")
    T.contains(badErr, "schema_version_mismatch")
end

-- 4. Kahlua2-safe IEEE-754 float/double packing (timestamps >= 2^31, < 1, subnormals)
-- and UTF-16 code unit (>255) safety in CRC32 / FNV-1a.
do
    local P = require "PsychopatzCore/Storage/PsychopatzBinaryPrimitives"
    local doubles = {
        0, 1, -1, 0.5, -0.125, 42.23, 2147483648, 1764672239000,
        -1764672239000, 1e-308, 1e-315, 5e-324, 1e308, math.huge, -math.huge,
    }
    for _, x in ipairs(doubles) do
        local packed = P.packF64(x)
        T.equal(#packed, 8, "packF64 8 bytes for " .. tostring(x))
        for i = 1, 8 do
            local b = string.byte(packed, i)
            T.truthy(b >= 0 and b <= 255, "packF64 byte range for " .. tostring(x))
        end
        T.equal(P.unpackF64(packed, 1), x, "unpackF64 exact round-trip for " .. tostring(x))
    end
    local floats = { 0, 1, -1, 0.5, -0.125, 1e-40, 1e30, math.huge, -math.huge }
    for _, x in ipairs(floats) do
        local packed = P.packF32(x)
        T.equal(#packed, 4, "packF32 4 bytes for " .. tostring(x))
        for i = 1, 4 do
            local b = string.byte(packed, i)
            T.truthy(b >= 0 and b <= 255, "packF32 byte range for " .. tostring(x))
        end
        T.near(P.unpackF32(packed, 1), x == math.huge and math.huge or x, math.abs(x) * 1e-6 + 1e-38)
    end
end

-- 5. Bug 2 regression: exact Java Modified UTF-8 encoding + U16 overflow guards
do
    local P = require "PsychopatzCore/Storage/PsychopatzBinaryPrimitives"
    -- ASCII 'A', NUL (0x0000 -> C0 80), 'é' (0x00E9 -> C3 A9), em-dash (0x2014 -> E2 80 94), '中' (0x4E2D -> E4 B8 AD)
    local enc = P.encodeModifiedUtf8FromCodeUnits({ 65, 0, 0x00E9, 0x2014, 0x4E2D })
    local expected = string.char(65, 192, 128, 195, 169, 226, 128, 148, 228, 184, 173)
    T.equal(enc, expected, "encodeModifiedUtf8FromCodeUnits matches Java DataOutputStream.writeUTF")

    -- Non-ASCII string round-trip & CRC32 integrity
    local utfText = "José — 中 — Kumusta"
    local wU = BinaryCodec.newShardWriter({ schemaVersion = 1, generation = 1 })
    wU:beginSection(1, 0):writeString(utfText)
    local outU = Backend.openDataOutput("local/core/utf8_smoke.bin")
    wU:writeToStream(outU)
    outU:close()
    local inU = Backend.openDataInput("local/core/utf8_smoke.bin")
    local rU = BinaryCodec.newShardReader(inU)
    T.equal(rU:readString(), utfText, "non-ASCII string round-trip")
    T.truthy(rU:verifyIntegrity(), "non-ASCII shard integrity")
    inU:close()

    -- U16 overflow guards throw loudly instead of silently wrapping mod 65536
    local bigArr = {}
    for i = 1, 65536 do bigArr[i] = 1 end
    local wArr = BinaryCodec.newShardWriter({ schemaVersion = 1, generation = 1 })
    local secArr = wArr:beginSection(1, 0)
    local okArr, errArr = pcall(secArr.writeValue, secArr, bigArr)
    T.falsy(okArr, "array > 65535 must error instead of wrapping U16")
    T.contains(tostring(errArr), "binary_values_array_overflow")
end

T.ok("psychopatz_storage_foundation_smoke: ok")
