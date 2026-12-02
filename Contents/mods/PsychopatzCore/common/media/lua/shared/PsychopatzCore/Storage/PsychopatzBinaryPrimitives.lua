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
local log = math.log
local byte = string.byte
local char = string.char
local sub = string.sub
local huge = math.huge
local LN2 = log(2)

-- Kahlua2's MathLib.frexp uses 32-bit `1 << (int)exp`, overflowing for
-- exp >= 31 (e.g. getTimeInMillis timestamps) and negative exponents (x < 1).
-- Pure IEEE-754 double frexp/ldexp using exact powers of two avoids it.
local function safeLdexp(m, e)
    if m == 0 or m ~= m or m == huge or m == -huge then return m end
    if e > 1023 then
        m = m * (2 ^ 1023)
        e = e - 1023
        if e > 1023 then return m > 0 and huge or -huge end
    elseif e < -1022 then
        m = m * (2 ^ -1022)
        e = e + 1022
        if e < -1022 then return 0 end
    end
    return m * (2 ^ e)
end

local function safeFrexp(x)
    local exp = floor(log(x) / LN2) + 1
    local mant
    if exp < -1022 then
        mant = (x * (2 ^ 54)) * (2 ^ (-exp - 54))
    elseif exp > 1023 then
        mant = (x * 0.5) * (2 ^ (1 - exp))
    else
        mant = x * (2 ^ -exp)
    end
    while mant >= 1 do mant = mant * 0.5; exp = exp + 1 end
    while mant < 0.5 do mant = mant * 2; exp = exp - 1 end
    return mant, exp
end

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
    local mant, exp = safeFrexp(x)
    exp = exp + 126
    local sig
    if exp <= 0 then
        sig = floor(safeLdexp(mant, 23 + exp) + 0.5)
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
        return sig == 0 and 0 or (sign * safeLdexp(sig / 8388608, -126))
    elseif exp == 255 then
        return sig == 0 and (sign * huge) or 0
    end
    return sign * safeLdexp(1 + sig / 8388608, exp - 127)
end

function Primitives.packF64(x)
    x = tonumber(x) or 0
    if x ~= x or x == 0 then return "\0\0\0\0\0\0\0\0" end
    local sign = 0
    if x < 0 then sign = 128; x = -x end
    if x == huge then return char(sign + 127, 240, 0, 0, 0, 0, 0, 0) end
    local mant, exp = safeFrexp(x)
    exp = exp + 1022
    local sig
    if exp <= 0 then
        sig = floor(safeLdexp(mant, 52 + exp) + 0.5)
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
        return sig == 0 and 0 or (sign * safeLdexp(sig / 4503599627370496, -1022))
    elseif exp == 2047 then
        return sig == 0 and (sign * huge) or 0
    end
    return sign * safeLdexp(1 + sig / 4503599627370496, exp - 1023)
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
