-- Pure Lua 5.1 big-endian integer/IEEE-754 float packers and UTF-8 chunking.

local Hash = require "PsychopatzCore/Storage/PsychopatzBinaryHash"

local Primitives = {
    CHUNK_STRING_LIMIT = 16384,
    MAX_JAVA_UTF_BYTES = 65535,
    bxor32 = Hash.bxor32,
    band32 = Hash.band32,
    crc32Init = Hash.crc32Init,
    crc32UpdateByte = Hash.crc32UpdateByte,
    crc32UpdateBytes = Hash.crc32UpdateBytes,
    crc32Final = Hash.crc32Final,
    crc32 = Hash.crc32,
    fnv1a32 = Hash.fnv1a32,
    bucketIndex = Hash.bucketIndex,
}

local floor = math.floor
local frexp = math.frexp
local ldexp = math.ldexp
local byte = string.byte
local char = string.char
local sub = string.sub
local huge = math.huge

function Primitives.packU16(v)
    v = floor(v) % 65536
    return char(floor(v / 256) % 256, v % 256)
end

function Primitives.packI16(v)
    v = floor(v)
    if v < 0 then v = v + 65536 end
    return Primitives.packU16(v)
end

function Primitives.packU32(v)
    v = floor(v) % 4294967296
    return char(
        floor(v / 16777216) % 256,
        floor(v / 65536) % 256,
        floor(v / 256) % 256,
        v % 256
    )
end

function Primitives.packI32(v)
    v = floor(v)
    if v < 0 then v = v + 4294967296 end
    return Primitives.packU32(v)
end

function Primitives.packI64(v)
    v = floor(v)
    local lo, hi
    if v < 0 then
        local mag = -v - 1
        lo = 4294967295 - (mag % 4294967296)
        hi = 4294967295 - floor(mag / 4294967296)
    else
        lo = v % 4294967296
        hi = floor(v / 4294967296)
    end
    return Primitives.packU32(hi) .. Primitives.packU32(lo)
end

function Primitives.unpackI64(s, pos)
    pos = pos or 1
    local b1, b2, b3, b4, b5, b6, b7, b8 = byte(s, pos, pos + 7)
    local hi = ((b1 * 256 + b2) * 256 + b3) * 256 + b4
    local lo = ((b5 * 256 + b6) * 256 + b7) * 256 + b8
    if b1 >= 128 then
        return -((4294967295 - hi) * 4294967296 + (4294967295 - lo) + 1)
    end
    return hi * 4294967296 + lo
end

function Primitives.packF32(x)
    x = tonumber(x) or 0
    if x ~= x or x == 0 then return "\0\0\0\0" end
    local sign = 0
    if x < 0 then sign = 128; x = -x end
    if x == huge then return char(sign + 127, 128, 0, 0) end
    local mant, exp = frexp(x)
    exp = exp + 126
    local sig
    if exp <= 0 then
        sig = floor(ldexp(mant, 24 + exp) + 0.5)
        exp = 0
    else
        sig = floor((mant * 2 - 1) * 8388608 + 0.5)
        if sig >= 8388608 then sig = 0; exp = exp + 1 end
    end
    if exp >= 255 then return char(sign + 127, 128, 0, 0) end
    return char(
        sign + floor(exp / 2),
        (exp % 2) * 128 + floor(sig / 65536) % 128,
        floor(sig / 256) % 256,
        sig % 256
    )
end

function Primitives.unpackF32(s, pos)
    pos = pos or 1
    local b1, b2, b3, b4 = byte(s, pos, pos + 3)
    local sign = b1 >= 128 and -1 or 1
    local exp = (b1 % 128) * 2 + floor(b2 / 128)
    local sig = ((b2 % 128) * 256 + b3) * 256 + b4
    if exp == 0 then
        return sig == 0 and 0 or (sign * ldexp(sig / 8388608, -126))
    elseif exp == 255 then
        return sig == 0 and (sign * huge) or 0
    end
    return sign * ldexp(1 + sig / 8388608, exp - 127)
end

function Primitives.packF64(x)
    x = tonumber(x) or 0
    if x ~= x or x == 0 then return "\0\0\0\0\0\0\0\0" end
    local sign = 0
    if x < 0 then sign = 128; x = -x end
    if x == huge then return char(sign + 127, 240, 0, 0, 0, 0, 0, 0) end
    local mant, exp = frexp(x)
    exp = exp + 1022
    local sig
    if exp <= 0 then
        sig = floor(ldexp(mant, 53 + exp) + 0.5)
        exp = 0
    else
        sig = floor((mant * 2 - 1) * 4503599627370496 + 0.5)
        if sig >= 4503599627370496 then sig = 0; exp = exp + 1 end
    end
    if exp >= 2047 then return char(sign + 127, 240, 0, 0, 0, 0, 0, 0) end
    local hi20 = floor(sig / 4294967296)
    local lo32 = sig % 4294967296
    return char(
        sign + floor(exp / 16),
        (exp % 16) * 16 + floor(hi20 / 65536) % 16,
        floor(hi20 / 256) % 256,
        hi20 % 256,
        floor(lo32 / 16777216) % 256,
        floor(lo32 / 65536) % 256,
        floor(lo32 / 256) % 256,
        lo32 % 256
    )
end

function Primitives.unpackF64(s, pos)
    pos = pos or 1
    local b1, b2, b3, b4, b5, b6, b7, b8 = byte(s, pos, pos + 7)
    local sign = b1 >= 128 and -1 or 1
    local exp = (b1 % 128) * 16 + floor(b2 / 16)
    local hi20 = ((b2 % 16) * 256 + b3) * 256 + b4
    local lo32 = ((b5 * 256 + b6) * 256 + b7) * 256 + b8
    local sig = hi20 * 4294967296 + lo32
    if exp == 0 then
        return sig == 0 and 0 or (sign * ldexp(sig / 4503599627370496, -1022))
    elseif exp == 2047 then
        return sig == 0 and (sign * huge) or 0
    end
    return sign * ldexp(1 + sig / 4503599627370496, exp - 1023)
end

function Primitives.snapF32(x)
    return Primitives.unpackF32(Primitives.packF32(x), 1)
end

function Primitives.splitUtf8Chunks(str, maxBytes)
    maxBytes = maxBytes or Primitives.CHUNK_STRING_LIMIT
    if #str <= maxBytes then return { str } end
    local chunks, len, pos = {}, #str, 1
    while pos <= len do
        local endPos = pos + maxBytes - 1
        if endPos >= len then
            chunks[#chunks + 1] = sub(str, pos, len)
            break
        end
        while endPos >= pos do
            local nb = byte(str, endPos + 1)
            if nb and nb >= 128 and nb <= 191 then endPos = endPos - 1 else break end
        end
        if endPos < pos then endPos = pos + maxBytes - 1 end
        chunks[#chunks + 1] = sub(str, pos, endPos)
        pos = endPos + 1
    end
    return chunks
end

function Primitives.canonicalStringFrame(chunk)
    return Primitives.packU16(#chunk) .. chunk
end

return Primitives
