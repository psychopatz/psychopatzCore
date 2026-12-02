-- PZS1 binary shard reader over java.io.DataInputStream with incremental CRC32.

local P = require "PsychopatzCore/Storage/PsychopatzBinaryPrimitives"
local Values = require "PsychopatzCore/Storage/PsychopatzBinaryValues"

local BinaryReader = {}

function BinaryReader.new(codec, stream)
    local crc = P.crc32Init()
    local bytesRead = 0
    local stringTable = {}
    local r = {}

    local function track(canonical)
        bytesRead = bytesRead + #canonical
        crc = P.crc32UpdateBytes(crc, canonical)
    end

    local function trackByte(b)
        bytesRead = bytesRead + 1
        crc = P.crc32UpdateByte(crc, b)
    end

    function r:readBool()
        local v = stream:readBoolean()
        trackByte(v and 1 or 0)
        return v
    end
    function r:readU8()
        local v = stream:readUnsignedByte()
        trackByte(v)
        return v
    end
    function r:readI8()
        local v = stream:readByte()
        trackByte(v < 0 and (v + 256) or v)
        return v
    end
    function r:readU16()
        local v = stream:readUnsignedShort()
        track(P.packU16(v))
        return v
    end
    function r:readI16()
        local v = stream:readShort()
        track(P.packI16(v))
        return v
    end
    function r:readI32()
        local v = stream:readInt()
        track(P.packI32(v))
        return v
    end
    function r:readU32()
        local v = stream:readInt()
        local u = v < 0 and (v + 4294967296) or v
        track(P.packU32(u))
        return u
    end
    function r:readI64()
        local v = stream:readLong()
        track(P.packI64(v))
        return v
    end
    function r:readF32()
        local v = P.snapF32(stream:readFloat())
        track(P.packF32(v))
        return v
    end
    function r:readF64()
        local v = stream:readDouble()
        if v ~= v then v = 0 end
        track(P.packF64(v))
        return v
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
        local count = tag == 255 and r:readU16() or tag
        if count == 1 then
            local s = stream:readUTF()
            track(P.canonicalStringFrame(s))
            return s
        end
        local parts = {}
        for i = 1, count do
            local s = stream:readUTF()
            track(P.canonicalStringFrame(s))
            parts[i] = s
        end
        return table.concat(parts)
    end
    function r:readInterned()
        local idx = r:readU16()
        return idx == 0 and nil or stringTable[idx]
    end
    function r:readValue(depth) return Values.read(r, depth) end

    local ok, headerOrErr = pcall(function()
        local magic = stream:readInt()
        if magic ~= codec.MAGIC then error("bad_magic") end
        local fmt = stream:readUnsignedShort()
        if fmt ~= codec.FORMAT_VERSION then error("format_version_mismatch:" .. tostring(fmt)) end
        local schemaVersion = stream:readUnsignedShort()
        local flags = stream:readUnsignedShort()
        local sectionCount = stream:readUnsignedShort()
        local generation = stream:readLong()
        local payloadBytes = stream:readInt()
        if payloadBytes < 0 then error("negative_payload_bytes") end
        local rawCrc = stream:readInt()
        local expectedCrc = rawCrc < 0 and (rawCrc + 4294967296) or rawCrc
        local directory = {}
        for i = 1, sectionCount do
            directory[i] = {
                id = r:readU16(),
                flags = r:readU16(),
                offset = r:readU32(),
                length = r:readU32(),
            }
        end
        if sectionCount > 0 and directory[1].id == codec.SECTION_STRINGS then
            local count = r:readU16()
            for i = 1, count do stringTable[i] = r:readString() or "" end
        end
        return {
            magic = magic,
            formatVersion = fmt,
            schemaVersion = schemaVersion,
            flags = flags,
            sectionCount = sectionCount,
            generation = generation,
            payloadBytes = payloadBytes,
            expectedCrc = expectedCrc,
            directory = directory,
        }
    end)
    if not ok then return nil, tostring(headerOrErr) end
    r.header = headerOrErr
    function r:verifyIntegrity()
        if bytesRead ~= r.header.payloadBytes then return false, "payload_length_mismatch" end
        if P.crc32Final(crc) ~= r.header.expectedCrc then return false, "crc32_mismatch" end
        return true
    end
    return r
end

return BinaryReader
