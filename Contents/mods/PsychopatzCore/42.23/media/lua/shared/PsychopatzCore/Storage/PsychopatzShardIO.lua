-- Crash-safe A/B binary shard I/O over PsychopatzStorageBackend.
-- Peeks 28-byte headers first, decodes only the highest generation on healthy loads.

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

function ShardIO.slotPaths(basePath) return basePath .. ".a.bin", basePath .. ".b.bin" end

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
    local writer = BinaryCodec.newShardWriter({ schemaVersion = schemaVersion, generation = nextGen, usesCatalog = usesCatalog })
    local okEnc, encErr = pcall(encodeFn, writer)
    if not okEnc then state.diag.errors = state.diag.errors + 1; return false, "encode_error:" .. tostring(encErr) end
    local okPrep, prep = pcall(writer.finalize, writer)
    if not okPrep then state.diag.errors = state.diag.errors + 1; return false, "finalize_error:" .. tostring(prep) end
    local sig = string.format("%.0f:%.0f", prep.payloadBytes, prep.finalCrc)
    if options and options.skipIfUnchanged == true and state.shardGen[basePath] ~= nil and state.shardSig and state.shardSig[basePath] == sig then
        return true, 0, state.shardGen[basePath], true
    end
    if usesCatalog and state.flushCatalog then
        local okCat, catErr = state.flushCatalog()
        if not okCat then state.diag.errors = state.diag.errors + 1; return false, "catalog_flush_error:" .. tostring(catErr) end
    end
    local stream, sErr = Backend.openDataOutput(targetPath)
    if not stream then state.diag.errors = state.diag.errors + 1; return false, sErr end
    local okW, bytesW = pcall(writer.writePrepared, writer, stream, prep); pcall(stream.close, stream)
    if not okW then state.diag.errors = state.diag.errors + 1; return false, "stream_write_error:" .. tostring(bytesW) end
    state.shardGen[basePath] = nextGen; if state.shardSig then state.shardSig[basePath] = sig end
    state.knownShards[basePath] = true; state.diag.commits = state.diag.commits + 1
    state.diag.bytesWritten = state.diag.bytesWritten + (tonumber(bytesW) or 0)
    return true, bytesW, nextGen, false
end

function ShardIO.peekSlot(path, expectedSchema)
    if not Backend.exists(path) then return nil, "missing" end
    local s, e = Backend.openDataInput(path); if not s then return nil, e or "open_failed" end
    local hdr, hErr = BinaryCodec.peekHeader(s); pcall(s.close, s)
    if not hdr then return nil, hErr end
    if hdr.schemaVersion ~= expectedSchema then return nil, "schema_version_mismatch", hdr.generation end
    return hdr, nil, hdr.generation
end

function ShardIO.probeSlot(path, expectedSchema, decodeFn)
    if not Backend.exists(path) then return nil, "missing" end
    local s, e = Backend.openDataInput(path); if not s then return nil, e or "open_failed" end
    local r, rErr = BinaryCodec.newShardReader(s); pcall(s.close, s)
    if not r then return nil, rErr end
    if r.header.schemaVersion ~= expectedSchema then return nil, "schema_version_mismatch", r.header.generation end
    local okD, res = pcall(decodeFn, r)
    if not okD then return nil, "decode_error:" .. tostring(res), r.header.generation end
    local okI, iErr = r:verifyIntegrity()
    if not okI then return nil, iErr, r.header.generation end
    return { generation = r.header.generation, data = res, sig = string.format("%.0f:%.0f", r.header.payloadBytes, r.header.expectedCrc) }
end

function ShardIO.readShard(state, basePath, expectedSchema, decodeFn, storeId)
    local slotA, slotB = ShardIO.slotPaths(basePath)
    local existsA = Backend.exists(slotA)
    local existsB = Backend.exists(slotB)
    if not existsA and not existsB then
        return nil, "missing"
    end

    local errA, errB, genA, genB = "missing", "missing", nil, nil
    local best, recovered = nil, false

    -- Fast path: when only one slot exists, probe it directly in a single file open
    -- (avoids 2x file open + 28 unbuffered header syscalls on PZ ModStorage DataInputStream).
    if existsA and not existsB then
        local res, err, gen = ShardIO.probeSlot(slotA, expectedSchema, decodeFn)
        if res then best = res else errA, genA = err, gen end
    elseif existsB and not existsA then
        local res, err, gen = ShardIO.probeSlot(slotB, expectedSchema, decodeFn)
        if res then best = res else errB, genB = err, gen end
    else
        local hdrA, pErrA, pGenA = ShardIO.peekSlot(slotA, expectedSchema)
        local hdrB, pErrB, pGenB = ShardIO.peekSlot(slotB, expectedSchema)
        errA, errB, genA, genB = pErrA, pErrB, pGenA, pGenB

        local candidates = {}
        if hdrA and hdrB then
            local first, second = { slot = "a", path = slotA }, { slot = "b", path = slotB }
            if hdrA.generation < hdrB.generation then first, second = second, first end
            candidates[1], candidates[2] = first, second
        elseif hdrA then candidates[1] = { slot = "a", path = slotA }
        elseif hdrB then candidates[1] = { slot = "b", path = slotB } end

        for i = 1, #candidates do
            local cand = candidates[i]
            local res, err = ShardIO.probeSlot(cand.path, expectedSchema, decodeFn)
            if res then
                best = res
                local otherErr = cand.slot == "a" and errB or errA
                if i > 1 or (otherErr ~= nil and otherErr ~= "missing") then recovered = true end
                break
            end
            if cand.slot == "a" then errA = err else errB = err end
        end
    end

    if best then
        state.shardGen[basePath] = best.generation
        if state.shardSig then state.shardSig[basePath] = best.sig end
        state.knownShards[basePath] = true
        if recovered then
            state.diag.recoveries = state.diag.recoveries + 1
            if storeId then local st = state.storeStats(storeId); st.recoveries = st.recoveries + 1 end
            print("[PsychopatzCore.Storage] WARN slot_recovered base=" .. basePath
                .. " gen=" .. tostring(best.generation) .. " errA=" .. tostring(errA) .. " errB=" .. tostring(errB))
        end
        return best.data, recovered and "recovered" or "ok"
    end

    if errA == "missing" and errB == "missing" then return nil, "missing" end
    state.diag.resets = state.diag.resets + 1
    if storeId then local st = state.storeStats(storeId); st.resets = st.resets + 1 end
    print("[PsychopatzCore.Storage] WARN store_reset base=" .. basePath
        .. " errA=" .. tostring(errA) .. " errB=" .. tostring(errB) .. " genA=" .. tostring(genA) .. " genB=" .. tostring(genB))
    local a, b = tostring(errA or ""), tostring(errB or "")
    if string.find(a, "format_version_mismatch", 1, true) or string.find(b, "format_version_mismatch", 1, true) then
        return nil, "format_version_mismatch"
    end
    if a == "schema_version_mismatch" or b == "schema_version_mismatch" then return nil, "schema_version_mismatch" end
    return nil, "corrupt_reset"
end

return ShardIO
