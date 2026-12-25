-- PZS1 v2 bulk-chunked binary shard reader over java.io.DataInputStream.
-- Reads 28-byte header + 24 KB bulk chunks via readUTF, verifies payloadBytes
-- and CRC32 BEFORE decoding any tables, then parses primitives in pure Lua.

local P = require "PsychopatzCore/Storage/PsychopatzBinaryPrimitives"
local Values = require "PsychopatzCore/Storage/PsychopatzBinaryValues"

local BinaryReader = {}

local byte = string.byte
local sub = string.sub
local concat = table.concat

local function streamRemaining(stream)
    if type(stream.available) ~= "function" then return nil end
    local ok, n = pcall(stream.available, stream)
    return ok and tonumber(n) or nil
end

function BinaryReader.peekHeader(codec, stream)
    local avail = streamRemaining(stream)
    if avail ~= nil and avail < 28 then
        return nil, "truncated_header"
    end
    local ok, magic, fmt, schemaVersion, flags, sectionCount, generation, payloadBytes, rawCrc = pcall(function()
        return stream:readInt(), stream:readUnsignedShort(), stream:readUnsignedShort(),
            stream:readUnsignedShort(), stream:readUnsignedShort(), stream:readLong(),
            stream:readInt(), stream:readInt()
    end)
    if not ok then return nil, tostring(magic) end
    if magic ~= codec.MAGIC then return nil, "bad_magic" end
    if fmt ~= codec.FORMAT_VERSION then return nil, "format_version_mismatch:" .. tostring(fmt) end
    if payloadBytes < 0 then return nil, "negative_payload_bytes" end
    local expectedCrc = rawCrc < 0 and (rawCrc + 4294967296) or rawCrc
    return {
        magic = magic,
        formatVersion = fmt,
        schemaVersion = schemaVersion,
        flags = flags,
        sectionCount = sectionCount,
        generation = generation,
        payloadBytes = payloadBytes,
        expectedCrc = expectedCrc,
    }
end

function BinaryReader.new(codec, stream)
    local header, hErr = BinaryReader.peekHeader(codec, stream)
    if not header then return nil, hErr end

    local availCount = streamRemaining(stream)
    if availCount ~= nil and availCount < 2 then
        return nil, "truncated_chunk_count"
    end
    local okCount, chunkCount = pcall(stream.readUnsignedShort, stream)
    if not okCount then return nil, tostring(chunkCount) end

    local payload
    if chunkCount == 0 then
        payload = ""
    else
        local chunks = {}
        for i = 1, chunkCount do
            local availChunk = streamRemaining(stream)
            if availChunk ~= nil and availChunk < 2 then
                return nil, "truncated_chunk"
            end
            local okChunk, chunk = pcall(stream.readUTF, stream)
            if not okChunk then return nil, tostring(chunk) end
            chunks[i] = chunk
        end
        payload = chunkCount == 1 and chunks[1] or concat(chunks)
    end

    local payloadLen = #payload
    if payloadLen ~= header.payloadBytes then
        return nil, "payload_length_mismatch"
    end
    if P.crc32(payload) ~= header.expectedCrc then
        return nil, "crc32_mismatch"
    end

    local pos = 1
    local stringTable = {}
    local r = {}

    local function need(n)
        local start = pos
        local nextPos = start + n
        if nextPos - 1 > payloadLen then error("EOFException") end
        pos = nextPos
        return start
    end

    function r:readBool()
        return byte(payload, need(1)) ~= 0
    end
    function r:readU8()
        return byte(payload, need(1))
    end
    function r:readI8()
        local v = byte(payload, need(1))
        return v >= 128 and (v - 256) or v
    end
    function r:readU16()
        local i = need(2)
        local b1, b2 = byte(payload, i, i + 1)
        return b1 * 256 + b2
    end
    function r:readI16()
        local v = r:readU16()
        return v >= 32768 and (v - 65536) or v
    end
    function r:readU32()
        local i = need(4)
        local b1, b2, b3, b4 = byte(payload, i, i + 3)
        return ((b1 * 256 + b2) * 256 + b3) * 256 + b4
    end
    function r:readI32()
        local v = r:readU32()
        return v >= 2147483648 and (v - 4294967296) or v
    end
    function r:readI64()
        return P.unpackI64(payload, need(8))
    end
    function r:readF32()
        return P.unpackF32(payload, need(4))
    end
    function r:readF64()
        return P.unpackF64(payload, need(8))
    end
    function r:readScaledI16(scale) return r:readI16() / (scale or 1000) end
    function r:readScaledU16(scale) return r:readU16() / (scale or 1000) end
    function r:readBitmask() return r:readU32() end
    function r:readEnum(reverseMap)
        local code = r:readU8()
        return type(reverseMap) == "table" and reverseMap[code] or code
    end
    function r:readString()
        local tag = r:readU8()
        if tag == 0 then return nil end
        if tag == 1 then return "" end
        local len
        if tag <= 253 then
            len = tag - 1
        elseif tag == 254 or tag == 65533 then
            -- 65533 (U+FFFD) also reads earlier Kahlua2 shards written when
            -- "\254" was a raw source literal before BYTE_CHAR[254].
            len = r:readU16()
        else
            len = r:readU32()
        end
        local i = need(len)
        return P.fromUtf8Bytes(sub(payload, i, i + len - 1))
    end
    function r:readInterned()
        local idx = r:readU16()
        return idx == 0 and nil or stringTable[idx]
    end
    function r:readValue(depth) return Values.read(r, depth) end

    if pos + header.sectionCount * 12 - 1 > payloadLen then
        return nil, "truncated_directory"
    end
    local okDir, dirErr = pcall(function()
        local directory = {}
        for i = 1, header.sectionCount do
            directory[i] = {
                id = r:readU16(),
                flags = r:readU16(),
                offset = r:readU32(),
                length = r:readU32(),
            }
        end
        header.directory = directory
        if header.sectionCount > 0 and directory[1].id == codec.SECTION_STRINGS then
            local count = r:readU16()
            for i = 1, count do stringTable[i] = r:readString() or "" end
        end
    end)
    if not okDir then return nil, tostring(dirErr) end

    r.header = header
    function r:verifyIntegrity()
        if pos > payloadLen + 1 then return false, "payload_overread" end
        return true
    end
    return r
end

return BinaryReader
