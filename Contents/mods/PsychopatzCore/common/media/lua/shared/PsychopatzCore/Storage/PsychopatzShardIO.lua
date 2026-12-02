-- Crash-safe A/B double-buffered binary shard I/O over PsychopatzStorageBackend.
-- Alternates .a.bin (even generation) and .b.bin (odd generation), verifies
-- header/schemaVersion/payloadBytes/CRC32, and automatically recovers the
-- highest valid generation when the newer slot is truncated or corrupt.

local Backend = require "PsychopatzCore/Storage/PsychopatzStorageBackend"
local BinaryCodec = require "PsychopatzCore/Storage/PsychopatzBinaryCodec"

local ShardIO = {}

local VALID_SCOPE = { ["local"] = true, world = true }

function ShardIO.buildDescriptor(d, isValidNs)
    if type(d) ~= "table" or type(d.storeId) ~= "string" or d.storeId == "" then return nil, "invalid_store_id" end
    if not isValidNs(d.namespace) then return nil, "invalid_namespace" end
    if not VALID_SCOPE[d.scope] then return nil, "invalid_scope" end
    return {
        storeId = d.storeId, namespace = d.namespace, scope = d.scope, format = d.format or "binary",
        baseName = d.baseName or string.gsub(d.storeId, "%.", "_"),
        schemaVersion = math.max(1, math.floor(tonumber(d.schemaVersion) or 1)),
        bucketCount = d.bucketCount and math.max(1, math.floor(tonumber(d.bucketCount))) or nil,
        hotCold = d.hotCold == true, priority = math.floor(tonumber(d.priority) or 100),
        clientLocal = d.clientLocal == true, usesCatalog = d.usesCatalog ~= false,
        onEncode = d.onEncode, onDecode = d.onDecode, onReset = d.onReset,
    }
end

function ShardIO.slotPaths(basePath)
    return basePath .. ".a.bin", basePath .. ".b.bin"
end

function ShardIO.resolveBase(desc, mountedUuid, activeUuid, tier, bucketIdx)
    local root
    if desc.scope == "local" then
        root = "local/" .. desc.namespace
    else
        local uuid = mountedUuid or activeUuid
        if not uuid then return nil, "world_not_mounted" end
        root = "worlds/" .. uuid .. "/" .. desc.namespace
    end
    local name = desc.baseName .. ((tier and tier ~= "") and ("_" .. tier) or "")
    if bucketIdx ~= nil then name = name .. string.format("_b%02d", bucketIdx) end
    return root .. "/" .. name
end

function ShardIO.write(state, basePath, schemaVersion, usesCatalog, encodeFn, options)
    local nextGen = (state.shardGen[basePath] or 0) + 1
    local slotA, slotB = ShardIO.slotPaths(basePath)
    local targetPath = (nextGen % 2 == 0) and slotA or slotB
    local writer = BinaryCodec.newShardWriter({
        schemaVersion = schemaVersion,
        generation = nextGen,
        usesCatalog = usesCatalog,
    })
    local okEnc, encErr = pcall(encodeFn, writer)
    if not okEnc then
        state.diag.errors = state.diag.errors + 1
        return false, "encode_error:" .. tostring(encErr)
    end
    local okPrep, prep = pcall(writer.finalize, writer)
    if not okPrep then
        state.diag.errors = state.diag.errors + 1
        return false, "finalize_error:" .. tostring(prep)
    end
    local sig = string.format("%.0f:%.0f", prep.payloadBytes, prep.finalCrc)
    if options and options.skipIfUnchanged == true
        and state.shardGen[basePath] ~= nil
        and state.shardSig and state.shardSig[basePath] == sig
    then
        return true, 0, state.shardGen[basePath], true
    end
    if usesCatalog and state.flushCatalog then
        local okCat, catErr = state.flushCatalog()
        if not okCat then
            state.diag.errors = state.diag.errors + 1
            return false, "catalog_flush_error:" .. tostring(catErr)
        end
    end
    local stream, sErr = Backend.openDataOutput(targetPath)
    if not stream then
        state.diag.errors = state.diag.errors + 1
        return false, sErr
    end
    local okWrite, bytesWritten = pcall(writer.writePrepared, writer, stream, prep)
    pcall(stream.close, stream)
    if not okWrite then
        state.diag.errors = state.diag.errors + 1
        return false, "stream_write_error:" .. tostring(bytesWritten)
    end
    state.shardGen[basePath] = nextGen
    if state.shardSig then state.shardSig[basePath] = sig end
    state.knownShards[basePath] = true
    state.diag.commits = state.diag.commits + 1
    state.diag.bytesWritten = state.diag.bytesWritten + (tonumber(bytesWritten) or 0)
    return true, bytesWritten, nextGen, false
end

function ShardIO.probeSlot(path, expectedSchema, decodeFn)
    if not Backend.exists(path) then
        return nil, "missing"
    end
    local stream, sErr = Backend.openDataInput(path)
    if not stream then return nil, sErr or "open_failed" end
    local reader, rErr = BinaryCodec.newShardReader(stream)
    if not reader then
        pcall(stream.close, stream)
        return nil, rErr
    end
    if reader.header.schemaVersion ~= expectedSchema then
        pcall(stream.close, stream)
        return nil, "schema_version_mismatch", reader.header.generation
    end
    local okDec, resultOrErr = pcall(decodeFn, reader)
    pcall(stream.close, stream)
    if not okDec then
        return nil, "decode_error:" .. tostring(resultOrErr), reader.header.generation
    end
    local okInt, intErr = reader:verifyIntegrity()
    if not okInt then
        return nil, intErr, reader.header.generation
    end
    return {
        generation = reader.header.generation,
        data = resultOrErr,
        sig = string.format("%.0f:%.0f", reader.header.payloadBytes, reader.header.expectedCrc),
    }
end

function ShardIO.readShard(state, basePath, expectedSchema, decodeFn, storeId)
    local slotA, slotB = ShardIO.slotPaths(basePath)
    local resA, errA, genA = ShardIO.probeSlot(slotA, expectedSchema, decodeFn)
    local resB, errB, genB = ShardIO.probeSlot(slotB, expectedSchema, decodeFn)

    local best, recovered = nil, false
    if resA and resB then
        best = resA.generation >= resB.generation and resA or resB
    elseif resA then
        best = resA
        if errB ~= "missing" then recovered = true end
    elseif resB then
        best = resB
        if errA ~= "missing" then recovered = true end
    end

    if best then
        state.shardGen[basePath] = best.generation
        if state.shardSig then state.shardSig[basePath] = best.sig end
        state.knownShards[basePath] = true
        if recovered then
            state.diag.recoveries = state.diag.recoveries + 1
            if storeId then
                local st = state.storeStats(storeId)
                st.recoveries = st.recoveries + 1
            end
            print("[PsychopatzCore.Storage] WARN slot_recovered base=" .. basePath
                .. " gen=" .. tostring(best.generation)
                .. " errA=" .. tostring(errA) .. " errB=" .. tostring(errB))
        end
        return best.data, recovered and "recovered" or "ok"
    end

    if errA == "missing" and errB == "missing" then
        return nil, "missing"
    end
    state.diag.resets = state.diag.resets + 1
    if storeId then
        local st = state.storeStats(storeId)
        st.resets = st.resets + 1
    end
    print("[PsychopatzCore.Storage] WARN store_reset base=" .. basePath
        .. " errA=" .. tostring(errA) .. " errB=" .. tostring(errB)
        .. " genA=" .. tostring(genA) .. " genB=" .. tostring(genB))
    return nil, (errA == "schema_version_mismatch" or errB == "schema_version_mismatch")
        and "schema_version_mismatch" or "corrupt_reset"
end

return ShardIO
