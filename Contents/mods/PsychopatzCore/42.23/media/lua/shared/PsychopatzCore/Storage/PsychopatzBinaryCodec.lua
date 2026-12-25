-- Public facade for the PZS1 (format v2) bulk-chunked binary shard codec.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Storage = PsychopatzCore.Storage or {}

-- Inlined from PsychopatzBinaryWriter.lua
local BinaryWriter = (function()
-- PZS1 v2 bulk-chunked binary shard writer over java.io.DataOutputStream.
-- Serializes all primitives into a pure-Lua raw byte buffer (0..255), hashes
-- once in a single tight pass, and writes 24 KB bulk chunks via writeUTF.

local P = require "PsychopatzCore/Storage/PsychopatzBinaryPrimitives"
local Values = require "PsychopatzCore/Storage/PsychopatzBinaryValues"

local BinaryWriter = {}

local floor = math.floor
local sub = string.sub
local concat = table.concat
local BYTE_CHAR = P.BYTE_CHAR

local function createSectionBuffer(internState)
    local pieces, n = {}, 0
    local function push(s)
        n = n + 1
        pieces[n] = s
    end
    local w = {}
    function w:writeBool(v) push(v == true and "\1" or "\0") end
    function w:writeU8(v) push(BYTE_CHAR[floor(tonumber(v) or 0) % 256]) end
    function w:writeI8(v)
        local x = floor(tonumber(v) or 0)
        if x < -128 then x = -128 elseif x > 127 then x = 127 end
        push(BYTE_CHAR[x < 0 and (x + 256) or x])
    end
    function w:writeU16(v) push(P.packU16(tonumber(v) or 0)) end
    function w:writeI16(v)
        local x = floor(tonumber(v) or 0)
        if x < -32768 then x = -32768 elseif x > 32767 then x = 32767 end
        push(P.packI16(x))
    end
    function w:writeI32(v)
        local x = floor(tonumber(v) or 0)
        if x < -2147483648 then x = -2147483648 elseif x > 2147483647 then x = 2147483647 end
        push(P.packI32(x))
    end
    function w:writeU32(v) push(P.packU32(tonumber(v) or 0)) end
    function w:writeI64(v) push(P.packI64(tonumber(v) or 0)) end
    function w:writeF32(v) push(P.packF32(v)) end
    function w:writeF64(v)
        local x = tonumber(v) or 0
        push(P.packF64(x == x and x or 0))
    end
    function w:writeScaledI16(v, scale) w:writeI16(floor((tonumber(v) or 0) * (scale or 1000) + 0.5)) end
    function w:writeScaledU16(v, scale)
        local s = floor((tonumber(v) or 0) * (scale or 1000) + 0.5)
        w:writeU16(s < 0 and 0 or (s > 65535 and 65535 or s))
    end
    function w:writeBitmask(mask) w:writeU32(mask) end
    function w:writeEnum(val, enumMap)
        w:writeU8(type(enumMap) == "table" and (enumMap[val] or 0) or (tonumber(val) or 0))
    end
    function w:writeString(str)
        if str == nil then push("\0"); return end
        local raw = P.toUtf8Bytes(tostring(str))
        local len = #raw
        if len == 0 then
            push("\1")
        elseif len <= 252 then
            push(BYTE_CHAR[len + 1])
            push(raw)
        elseif len <= 65535 then
            push(BYTE_CHAR[254])
            push(P.packU16(len))
            push(raw)
        else
            push(BYTE_CHAR[255])
            push(P.packU32(len))
            push(raw)
        end
    end
    function w:tryIntern(str)
        if str == nil then return nil end
        local text = tostring(str)
        local idx = internState.map[text]
        if idx then return idx end
        local nextIdx = #internState.list + 1
        if nextIdx > 65535 then return nil end
        internState.list[nextIdx] = text
        internState.map[text] = nextIdx
        return nextIdx
    end
    function w:writeInterned(str)
        if str == nil then w:writeU16(0); return end
        local idx = w:tryIntern(str)
        if not idx then error("intern_table_overflow:" .. tostring(#internState.list + 1)) end
        w:writeU16(idx)
    end
    function w:writeValue(val, depth) Values.write(w, val, depth) end
    function w:_toBytes() return concat(pieces) end
    return w
end

function BinaryWriter.new(codec, options)
    options = options or {}
    local internState = { list = {}, map = {} }
    local sections = {}
    local sw = {
        schemaVersion = floor(tonumber(options.schemaVersion) or 1),
        generation = floor(tonumber(options.generation) or 1),
        usesCatalog = options.usesCatalog == true,
    }
    function sw:beginSection(sectionId, flags)
        local buf = createSectionBuffer(internState)
        sections[#sections + 1] = {
            id = floor(tonumber(sectionId) or 1),
            flags = floor(tonumber(flags) or 0),
            buf = buf,
        }
        return buf
    end
    function sw:finalize()
        local allSections = {}
        local flags = sw.usesCatalog and codec.FLAG_WORLD_CATALOG or 0
        if #internState.list > 0 then
            flags = flags + codec.FLAG_LOCAL_STRINGS
            local strBuf = createSectionBuffer({ list = {}, map = {} })
            strBuf:writeU16(#internState.list)
            for i = 1, #internState.list do strBuf:writeString(internState.list[i]) end
            allSections[1] = { id = codec.SECTION_STRINGS, flags = 0, buf = strBuf }
        end
        for i = 1, #sections do allSections[#allSections + 1] = sections[i] end
        local secCount = #allSections
        if secCount > 65535 then error("section_count_overflow:" .. tostring(secCount)) end
        local dirBytes = secCount * 12
        local offset = dirBytes
        local parts = {}
        local secBodies = {}
        for i = 1, secCount do
            local sec = allSections[i]
            local body = sec.buf:_toBytes()
            local secLen = #body
            secBodies[i] = body
            parts[i] = P.packU16(sec.id) .. P.packU16(sec.flags) .. P.packU32(offset) .. P.packU32(secLen)
            offset = offset + secLen
        end
        for i = 1, secCount do
            parts[secCount + i] = secBodies[i]
        end
        local payload = concat(parts)
        local payloadBytes = #payload
        local finalCrc = P.crc32(payload)
        return {
            payload = payload,
            flags = flags,
            sectionCount = secCount,
            payloadBytes = payloadBytes,
            finalCrc = finalCrc,
        }
    end
    function sw:writePrepared(stream, prep)
        local payload = prep.payload
        local payloadBytes = prep.payloadBytes
        local finalCrc = prep.finalCrc
        local signedCrc = finalCrc >= 2147483648 and (finalCrc - 4294967296) or finalCrc
        local chunkSize = codec.BULK_CHUNK_BYTES or P.BULK_CHUNK_BYTES or 24576
        local chunkCount = payloadBytes == 0 and 0 or floor((payloadBytes + chunkSize - 1) / chunkSize)
        if chunkCount > 65535 then error("payload_chunk_overflow:" .. tostring(chunkCount)) end
        stream:writeInt(codec.MAGIC)
        stream:writeShort(codec.FORMAT_VERSION)
        stream:writeShort(sw.schemaVersion)
        stream:writeShort(prep.flags)
        stream:writeShort(prep.sectionCount)
        stream:writeLong(sw.generation)
        stream:writeInt(payloadBytes)
        stream:writeInt(signedCrc)
        stream:writeShort(chunkCount)
        local pos = 1
        for _ = 1, chunkCount do
            local endPos = pos + chunkSize - 1
            if endPos > payloadBytes then endPos = payloadBytes end
            stream:writeUTF(sub(payload, pos, endPos))
            pos = endPos + 1
        end
        stream:flush()
        return codec.HEADER_BYTES + 2 + payloadBytes, finalCrc
    end
    function sw:writeToStream(stream)
        return sw:writePrepared(stream, sw:finalize())
    end
    return sw
end

return BinaryWriter
end)()local BinaryReader = require "PsychopatzCore/Storage/PsychopatzBinaryReader"

local BinaryCodec = {
    MAGIC = 1348096817, -- 0x505A5331 ("PZS1")
    FORMAT_VERSION = 2,
    HEADER_BYTES = 28,
    BULK_CHUNK_BYTES = 24576,
    FLAG_LOCAL_STRINGS = 1,
    FLAG_WORLD_CATALOG = 2,
    SECTION_STRINGS = 0,
}

function BinaryCodec.newShardWriter(options)
    return BinaryWriter.new(BinaryCodec, options)
end

function BinaryCodec.peekHeader(stream)
    return BinaryReader.peekHeader(BinaryCodec, stream)
end

function BinaryCodec.newShardReader(stream)
    return BinaryReader.new(BinaryCodec, stream)
end

PsychopatzCore.Storage.BinaryCodec = BinaryCodec
return BinaryCodec
