-- Pure Lua 5.1 / Kahlua2 bitwise, IEEE 802.3 CRC32, and FNV-1a 32-bit hashing.
-- Uses arithmetic only (zero Lua 5.3 bitwise operators) for full Kahlua2 safety.

local Hash = {}

local floor = math.floor
local byte = string.byte

local function bxor32(a, b)
    local result = 0
    local bit = 1
    a = floor(a) % 4294967296
    b = floor(b) % 4294967296
    while a > 0 or b > 0 do
        if (a % 2) ~= (b % 2) then
            result = result + bit
        end
        a = floor(a / 2)
        b = floor(b / 2)
        bit = bit * 2
    end
    return result
end

local function band32(a, b)
    local result = 0
    local bit = 1
    a = floor(a) % 4294967296
    b = floor(b) % 4294967296
    while a > 0 and b > 0 do
        if (a % 2) == 1 and (b % 2) == 1 then
            result = result + bit
        end
        a = floor(a / 2)
        b = floor(b / 2)
        bit = bit * 2
    end
    return result
end

Hash.bxor32 = bxor32
Hash.band32 = band32

-- Precompute 256-entry IEEE 802.3 CRC32 table (polynomial 0xEDB88320).
local CRC_TABLE = {}
for i = 0, 255 do
    local c = i
    for _ = 1, 8 do
        if (c % 2) == 1 then
            c = bxor32(floor(c / 2), 3988292384)
        else
            c = floor(c / 2)
        end
    end
    CRC_TABLE[i] = c
end

function Hash.crc32Init()
    return 4294967295
end

function Hash.crc32UpdateByte(crc, b)
    local idx = bxor32(crc % 256, b % 256)
    return bxor32(floor(crc / 256), CRC_TABLE[idx])
end

function Hash.crc32UpdateBytes(crc, str)
    for i = 1, #str do
        local idx = bxor32(crc % 256, byte(str, i))
        crc = bxor32(floor(crc / 256), CRC_TABLE[idx])
    end
    return crc
end

function Hash.crc32Final(crc)
    return bxor32(crc, 4294967295)
end

function Hash.crc32(str)
    return Hash.crc32Final(Hash.crc32UpdateBytes(4294967295, str))
end

-- Deterministic FNV-1a 32-bit hash for bucket assignment.
function Hash.fnv1a32(str)
    local text = tostring(str or "")
    local h = 2166136261
    for i = 1, #text do
        h = bxor32(h, byte(text, i))
        local lo = h % 65536
        local hi = floor(h / 65536)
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
