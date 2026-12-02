-- Pure Lua 5.1 / Kahlua2 bitwise, IEEE 802.3 CRC32, and FNV-1a 32-bit hashing.
-- Uses precomputed nibble LUTs (zero loops per byte, zero Lua 5.3 operators).

local Hash = {}

local floor = math.floor
local byte = string.byte

-- 16x16 nibble XOR/AND tables (256 entries each) and byte-to-nibble splits.
local XOR4, AND4 = {}, {}
for a = 0, 15 do
    for b = 0, 15 do
        local x, y, rX, rA, bit = a, b, 0, 0, 1
        for _ = 1, 4 do
            local bx, by = x % 2, y % 2
            if bx ~= by then rX = rX + bit end
            if bx == 1 and by == 1 then rA = rA + bit end
            x = floor(x / 2)
            y = floor(y / 2)
            bit = bit * 2
        end
        XOR4[a * 16 + b] = rX
        AND4[a * 16 + b] = rA
    end
end

local HI16, LO16, HI_NIB, LO_NIB = {}, {}, {}, {}
for i = 0, 255 do
    local hi = floor(i / 16)
    local lo = i % 16
    HI_NIB[i] = hi
    LO_NIB[i] = lo
    HI16[i] = hi * 16
    LO16[i] = lo * 16
end

local function bxor8(a, b)
    return XOR4[HI16[a] + HI_NIB[b]] * 16 + XOR4[LO16[a] + LO_NIB[b]]
end

local function band8(a, b)
    return AND4[HI16[a] + HI_NIB[b]] * 16 + AND4[LO16[a] + LO_NIB[b]]
end

local function bxor32(a, b)
    a = floor(a) % 4294967296
    b = floor(b) % 4294967296
    local a0 = a % 256; a = (a - a0) / 256
    local a1 = a % 256; a = (a - a1) / 256
    local a2 = a % 256; local a3 = (a - a2) / 256
    local b0 = b % 256; b = (b - b0) / 256
    local b1 = b % 256; b = (b - b1) / 256
    local b2 = b % 256; local b3 = (b - b2) / 256
    return bxor8(a0, b0) + bxor8(a1, b1) * 256 + bxor8(a2, b2) * 65536 + bxor8(a3, b3) * 16777216
end

local function band32(a, b)
    a = floor(a) % 4294967296
    b = floor(b) % 4294967296
    local a0 = a % 256; a = (a - a0) / 256
    local a1 = a % 256; a = (a - a1) / 256
    local a2 = a % 256; local a3 = (a - a2) / 256
    local b0 = b % 256; b = (b - b0) / 256
    local b1 = b % 256; b = (b - b1) / 256
    local b2 = b % 256; local b3 = (b - b2) / 256
    return band8(a0, b0) + band8(a1, b1) * 256 + band8(a2, b2) * 65536 + band8(a3, b3) * 16777216
end

Hash.bxor32 = bxor32
Hash.band32 = band32

-- Precompute byte-split IEEE 802.3 CRC32 tables (polynomial 0xEDB88320).
local T0_H, T0_L, T1_H, T1_L, T2_H, T2_L, T3 = {}, {}, {}, {}, {}, {}, {}
for i = 0, 255 do
    local c = i
    for _ = 1, 8 do
        if (c % 2) == 1 then
            c = bxor32(floor(c / 2), 3988292384)
        else
            c = floor(c / 2)
        end
    end
    local b0 = c % 256; c = (c - b0) / 256
    local b1 = c % 256; c = (c - b1) / 256
    local b2 = c % 256; local b3 = (c - b2) / 256
    T0_H[i], T0_L[i] = HI_NIB[b0], LO_NIB[b0]
    T1_H[i], T1_L[i] = HI_NIB[b1], LO_NIB[b1]
    T2_H[i], T2_L[i] = HI_NIB[b2], LO_NIB[b2]
    T3[i] = b3
end

function Hash.crc32Init()
    return 4294967295
end

function Hash.crc32UpdateByte(crc, b)
    local c0 = crc % 256; crc = (crc - c0) / 256
    local c1 = crc % 256; crc = (crc - c1) / 256
    local c2 = crc % 256; local c3 = (crc - c2) / 256
    b = b % 256
    local idx = XOR4[HI16[c0] + HI_NIB[b]] * 16 + XOR4[LO16[c0] + LO_NIB[b]]
    c0 = XOR4[HI16[c1] + T0_H[idx]] * 16 + XOR4[LO16[c1] + T0_L[idx]]
    c1 = XOR4[HI16[c2] + T1_H[idx]] * 16 + XOR4[LO16[c2] + T1_L[idx]]
    c2 = XOR4[HI16[c3] + T2_H[idx]] * 16 + XOR4[LO16[c3] + T2_L[idx]]
    return c0 + c1 * 256 + c2 * 65536 + T3[idx] * 16777216
end

function Hash.crc32UpdateBytes(crc, str)
    local c0 = crc % 256; crc = (crc - c0) / 256
    local c1 = crc % 256; crc = (crc - c1) / 256
    local c2 = crc % 256; local c3 = (crc - c2) / 256
    for i = 1, #str do
        local b = byte(str, i)
        if b > 255 then
            local lo = b % 256
            local idx = XOR4[HI16[c0] + HI_NIB[lo]] * 16 + XOR4[LO16[c0] + LO_NIB[lo]]
            c0 = XOR4[HI16[c1] + T0_H[idx]] * 16 + XOR4[LO16[c1] + T0_L[idx]]
            c1 = XOR4[HI16[c2] + T1_H[idx]] * 16 + XOR4[LO16[c2] + T1_L[idx]]
            c2 = XOR4[HI16[c3] + T2_H[idx]] * 16 + XOR4[LO16[c3] + T2_L[idx]]
            c3 = T3[idx]
            b = floor(b / 256) % 256
        end
        local idx = XOR4[HI16[c0] + HI_NIB[b]] * 16 + XOR4[LO16[c0] + LO_NIB[b]]
        c0 = XOR4[HI16[c1] + T0_H[idx]] * 16 + XOR4[LO16[c1] + T0_L[idx]]
        c1 = XOR4[HI16[c2] + T1_H[idx]] * 16 + XOR4[LO16[c2] + T1_L[idx]]
        c2 = XOR4[HI16[c3] + T2_H[idx]] * 16 + XOR4[LO16[c3] + T2_L[idx]]
        c3 = T3[idx]
    end
    return c0 + c1 * 256 + c2 * 65536 + c3 * 16777216
end

function Hash.crc32Final(crc)
    return 4294967295 - crc
end

function Hash.crc32(str)
    return 4294967295 - Hash.crc32UpdateBytes(4294967295, str)
end

-- Deterministic FNV-1a 32-bit hash for bucket assignment.
function Hash.fnv1a32(str)
    local text = tostring(str or "")
    local h = 2166136261
    for i = 1, #text do
        local lo8 = h % 256
        h = (h - lo8) + bxor8(lo8, byte(text, i) % 256)
        local lo = h % 65536
        local hi = (h - lo) / 65536
        local pLo = lo * 16777619
        local pHi = (hi * 16777619) % 65536
        h = (pLo + pHi * 65536) % 4294967296
    end
    return h
end

function Hash.bucketIndex(entityId, bucketCount)
    local count = math.max(1, floor(tonumber(bucketCount) or 1))
    return Hash.fnv1a32(entityId) % count
end

return Hash
