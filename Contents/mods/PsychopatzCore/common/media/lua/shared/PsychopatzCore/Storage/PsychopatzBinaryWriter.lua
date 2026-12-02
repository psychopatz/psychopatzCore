-- PZS1 binary shard writer over java.io.DataOutputStream.

local P = require "PsychopatzCore/Storage/PsychopatzBinaryPrimitives"
local Values = require "PsychopatzCore/Storage/PsychopatzBinaryValues"

local BinaryWriter = {}

local floor = math.floor
local OP_BOOL, OP_U8, OP_I8, OP_U16, OP_I16 = 1, 2, 3, 4, 5
local OP_I32, OP_I64, OP_F32, OP_F64, OP_UTF = 6, 7, 8, 9, 10

local function createSectionBuffer(internState)
    local ops, vals, n, bytes = {}, {}, 0, 0
    local function push(op, val, byteLen)
        n = n + 1
        ops[n] = op
        vals[n] = val
        bytes = bytes + byteLen
    end
    local w = {}
    function w:writeBool(v) push(OP_BOOL, v == true, 1) end
    function w:writeU8(v) push(OP_U8, floor(tonumber(v) or 0) % 256, 1) end
    function w:writeI8(v)
        local x = floor(tonumber(v) or 0)
        if x < -128 then x = -128 elseif x > 127 then x = 127 end
        push(OP_I8, x, 1)
    end
    function w:writeU16(v) push(OP_U16, floor(tonumber(v) or 0) % 65536, 2) end
    function w:writeI16(v)
        local x = floor(tonumber(v) or 0)
        if x < -32768 then x = -32768 elseif x > 32767 then x = 32767 end
        push(OP_I16, x, 2)
    end
    function w:writeI32(v)
        local x = floor(tonumber(v) or 0)
        if x < -2147483648 then x = -2147483648 elseif x > 2147483647 then x = 2147483647 end
        push(OP_I32, x, 4)
    end
    function w:writeU32(v)
        local x = floor(tonumber(v) or 0) % 4294967296
        push(OP_I32, x >= 2147483648 and (x - 4294967296) or x, 4)
    end
    function w:writeI64(v) push(OP_I64, floor(tonumber(v) or 0), 8) end
    function w:writeF32(v) push(OP_F32, P.snapF32(v), 4) end
    function w:writeF64(v)
        local x = tonumber(v) or 0
        push(OP_F64, x == x and x or 0, 8)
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
        if str == nil then w:writeU8(0); return end
        local chunks = P.splitUtf8Chunks(tostring(str), P.CHUNK_STRING_LIMIT)
        local count = #chunks
        if count <= 254 then w:writeU8(count) else w:writeU8(255); w:writeU16(count) end
        for i = 1, count do push(OP_UTF, chunks[i], 2 + P.modifiedUtf8ByteLen(chunks[i])) end
    end
    function w:writeInterned(str)
        if str == nil then w:writeU16(0); return end
        local text = tostring(str)
        local idx = internState.map[text]
        if not idx then
            idx = #internState.list + 1
            if idx > 65535 then error("intern_table_overflow:" .. tostring(idx)) end
            internState.list[idx] = text
            internState.map[text] = idx
        end
        w:writeU16(idx)
    end
    function w:writeValue(val, depth) Values.write(w, val, depth) end
    function w:_crcInto(crc)
        for i = 1, n do
            local op, v = ops[i], vals[i]
            if op == OP_BOOL then crc = P.crc32UpdateByte(crc, v and 1 or 0)
            elseif op == OP_U8 or op == OP_I8 then crc = P.crc32UpdateByte(crc, v < 0 and (v + 256) or v)
            elseif op == OP_U16 or op == OP_I16 then crc = P.crc32UpdateBytes(crc, P.packI16(v))
            elseif op == OP_I32 then crc = P.crc32UpdateBytes(crc, P.packI32(v))
            elseif op == OP_I64 then crc = P.crc32UpdateBytes(crc, P.packI64(v))
            elseif op == OP_F32 then crc = P.crc32UpdateBytes(crc, P.packF32(v))
            elseif op == OP_F64 then crc = P.crc32UpdateBytes(crc, P.packF64(v))
            elseif op == OP_UTF then crc = P.crc32UpdateBytes(crc, P.canonicalStringFrame(v))
            end
        end
        return crc
    end
    function w:_flushTo(stream)
        for i = 1, n do
            local op, v = ops[i], vals[i]
            if op == OP_BOOL then stream:writeBoolean(v)
            elseif op == OP_U8 or op == OP_I8 then stream:writeByte(v)
            elseif op == OP_U16 or op == OP_I16 then stream:writeShort(v)
            elseif op == OP_I32 then stream:writeInt(v)
            elseif op == OP_I64 then stream:writeLong(v)
            elseif op == OP_F32 then stream:writeFloat(v)
            elseif op == OP_F64 then stream:writeDouble(v)
            elseif op == OP_UTF then stream:writeUTF(v)
            end
        end
    end
    function w:_byteLen() return bytes end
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
        local dirBytes = #allSections * 12
        local offset, payloadBytes, crc = dirBytes, dirBytes, P.crc32Init()
        for i = 1, #allSections do
            local sec = allSections[i]
            local secLen = sec.buf:_byteLen()
            sec.offset, sec.length = offset, secLen
            offset = offset + secLen
            payloadBytes = payloadBytes + secLen
            crc = P.crc32UpdateBytes(crc,
                P.packU16(sec.id) .. P.packU16(sec.flags) .. P.packU32(sec.offset) .. P.packU32(sec.length))
        end
        for i = 1, #allSections do crc = allSections[i].buf:_crcInto(crc) end
        return {
            allSections = allSections,
            flags = flags,
            payloadBytes = payloadBytes,
            finalCrc = P.crc32Final(crc),
        }
    end
    function sw:writePrepared(stream, prep)
        local allSections = prep.allSections
        local finalCrc = prep.finalCrc
        local signedCrc = finalCrc >= 2147483648 and (finalCrc - 4294967296) or finalCrc
        stream:writeInt(codec.MAGIC)
        stream:writeShort(codec.FORMAT_VERSION)
        stream:writeShort(sw.schemaVersion)
        stream:writeShort(prep.flags)
        stream:writeShort(#allSections)
        stream:writeLong(sw.generation)
        stream:writeInt(prep.payloadBytes)
        stream:writeInt(signedCrc)
        for i = 1, #allSections do
            local sec = allSections[i]
            stream:writeShort(sec.id); stream:writeShort(sec.flags)
            stream:writeInt(sec.offset); stream:writeInt(sec.length)
        end
        for i = 1, #allSections do allSections[i].buf:_flushTo(stream) end
        stream:flush()
        return codec.HEADER_BYTES + prep.payloadBytes, finalCrc
    end
    function sw:writeToStream(stream)
        return sw:writePrepared(stream, sw:finalize())
    end
    return sw
end

return BinaryWriter
