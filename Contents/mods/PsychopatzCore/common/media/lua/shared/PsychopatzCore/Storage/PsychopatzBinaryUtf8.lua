-- UTF-8 & Java DataOutputStream.writeUTF Modified UTF-8 helpers.
-- Detects Kahlua2 UTF-16 Lua strings vs PUC-Lua raw UTF-8 byte strings so
-- logical payloads and on-disk bulk chunks match Java/Python byte-for-byte.

local Utf8 = {
    CHUNK_STRING_LIMIT = 16384,
    BULK_CHUNK_BYTES = 24576,
    MAX_JAVA_UTF_BYTES = 65535,
}

local floor = math.floor
local byte = string.byte
local char = string.char
local sub = string.sub
local concat = table.concat

local ok256, ch256 = pcall(char, 256)
local IS_UTF16 = ok256 and type(ch256) == "string" and byte(ch256, 1) == 256
Utf8.IS_UTF16_STRINGS = IS_UTF16

local BYTE_CHAR = {}
for i = 0, 255 do BYTE_CHAR[i] = char(i) end
Utf8.BYTE_CHAR = BYTE_CHAR

-- Encode a sequence of 16-bit code units into Java Modified UTF-8 bytes.
function Utf8.encodeModifiedUtf8FromCodeUnits(units)
    local out = {}
    for i = 1, #units do
        local c = floor(tonumber(units[i]) or 0) % 65536
        if c >= 1 and c <= 127 then
            out[#out + 1] = BYTE_CHAR[c]
        elseif c == 0 or c <= 2047 then
            out[#out + 1] = BYTE_CHAR[192 + floor(c / 64)] .. BYTE_CHAR[128 + (c % 64)]
        else
            out[#out + 1] = BYTE_CHAR[224 + floor(c / 4096)]
                .. BYTE_CHAR[128 + (floor(c / 64) % 64)]
                .. BYTE_CHAR[128 + (c % 64)]
        end
    end
    return concat(out)
end

-- Encode raw 0..255 bytes as Java Modified UTF-8 (mirrors JVM writeUTF on a 0..255 char string).
function Utf8.encodeModifiedUtf8Bytes(raw)
    local len = #raw
    local clean = true
    for i = 1, len do
        local b = byte(raw, i)
        if b == 0 or b > 127 then clean = false; break end
    end
    if clean then return raw end
    local out, n = {}, 0
    for i = 1, len do
        local b = byte(raw, i)
        if b >= 1 and b <= 127 then
            n = n + 1; out[n] = BYTE_CHAR[b]
        else
            n = n + 1; out[n] = BYTE_CHAR[192 + floor(b / 64)]
            n = n + 1; out[n] = BYTE_CHAR[128 + (b % 64)]
        end
    end
    return concat(out)
end

-- Decode Java Modified UTF-8 bytes back to raw 0..255 bytes (mirrors JVM readUTF).
function Utf8.decodeModifiedUtf8Bytes(encoded)
    local len = #encoded
    local clean = true
    for i = 1, len do
        if byte(encoded, i) > 127 then clean = false; break end
    end
    if clean then return encoded end
    local out, n, i = {}, 0, 1
    while i <= len do
        local b1 = byte(encoded, i)
        if b1 < 128 then
            n = n + 1; out[n] = BYTE_CHAR[b1]
            i = i + 1
        elseif b1 >= 192 and b1 < 224 then
            if i + 1 > len then error("UTFDataFormatException: truncated_2byte") end
            local b2 = byte(encoded, i + 1)
            local v = (b1 - 192) * 64 + (b2 - 128)
            n = n + 1; out[n] = BYTE_CHAR[v % 256]
            i = i + 2
        else
            error("UTFDataFormatException: unexpected_3byte_in_binary_chunk")
        end
    end
    return concat(out)
end

-- Encode a Lua string into standard UTF-8 bytes (0..255) for logical binary payloads.
function Utf8.toUtf8Bytes(str)
    if not IS_UTF16 then return str end
    local len = #str
    local ascii = true
    for i = 1, len do
        if byte(str, i) > 127 then ascii = false; break end
    end
    if ascii then return str end
    local out, n, i = {}, 0, 1
    while i <= len do
        local c = byte(str, i)
        if c <= 127 then
            n = n + 1; out[n] = BYTE_CHAR[c]
            i = i + 1
        elseif c <= 2047 then
            n = n + 1; out[n] = BYTE_CHAR[192 + floor(c / 64)]
            n = n + 1; out[n] = BYTE_CHAR[128 + (c % 64)]
            i = i + 1
        elseif c >= 55296 and c <= 56319 and i < len then
            local c2 = byte(str, i + 1)
            if c2 >= 56320 and c2 <= 57343 then
                local cp = 65536 + (c - 55296) * 1024 + (c2 - 56320)
                n = n + 1; out[n] = BYTE_CHAR[240 + floor(cp / 262144)]
                n = n + 1; out[n] = BYTE_CHAR[128 + (floor(cp / 4096) % 64)]
                n = n + 1; out[n] = BYTE_CHAR[128 + (floor(cp / 64) % 64)]
                n = n + 1; out[n] = BYTE_CHAR[128 + (cp % 64)]
                i = i + 2
            else
                n = n + 1; out[n] = BYTE_CHAR[224 + floor(c / 4096)]
                n = n + 1; out[n] = BYTE_CHAR[128 + (floor(c / 64) % 64)]
                n = n + 1; out[n] = BYTE_CHAR[128 + (c % 64)]
                i = i + 1
            end
        else
            n = n + 1; out[n] = BYTE_CHAR[224 + floor(c / 4096)]
            n = n + 1; out[n] = BYTE_CHAR[128 + (floor(c / 64) % 64)]
            n = n + 1; out[n] = BYTE_CHAR[128 + (c % 64)]
            i = i + 1
        end
    end
    return concat(out)
end

-- Decode standard UTF-8 bytes (0..255) back into a Lua string (UTF-16 on Kahlua2).
function Utf8.fromUtf8Bytes(raw)
    if not IS_UTF16 then return raw end
    local len = #raw
    local ascii = true
    for i = 1, len do
        if byte(raw, i) > 127 then ascii = false; break end
    end
    if ascii then return raw end
    local out, n, i = {}, 0, 1
    while i <= len do
        local b1 = byte(raw, i)
        if b1 < 128 then
            n = n + 1; out[n] = BYTE_CHAR[b1]
            i = i + 1
        elseif b1 < 224 and i + 1 <= len then
            local b2 = byte(raw, i + 1)
            local cp = (b1 - 192) * 64 + (b2 - 128)
            n = n + 1; out[n] = char(cp)
            i = i + 2
        elseif b1 < 240 and i + 2 <= len then
            local b2, b3 = byte(raw, i + 1, i + 2)
            local cp = (b1 - 224) * 4096 + (b2 - 128) * 64 + (b3 - 128)
            n = n + 1; out[n] = char(cp)
            i = i + 3
        elseif b1 < 248 and i + 3 <= len then
            local b2, b3, b4 = byte(raw, i + 1, i + 3)
            local cp = ((b1 - 240) * 64 + (b2 - 128)) * 4096 + (b3 - 128) * 64 + (b4 - 128) - 65536
            if cp >= 0 and cp <= 1048575 then
                n = n + 1; out[n] = char(55296 + floor(cp / 1024))
                n = n + 1; out[n] = char(56320 + (cp % 1024))
            else
                n = n + 1; out[n] = "?"
            end
            i = i + 4
        else
            n = n + 1; out[n] = "?"
            i = i + 1
        end
    end
    return concat(out)
end

function Utf8.splitBulkChunks(payload, maxBytes)
    maxBytes = maxBytes or Utf8.BULK_CHUNK_BYTES
    local len = #payload
    if len == 0 then return {} end
    if len <= maxBytes then return { payload } end
    local chunks, pos = {}, 1
    while pos <= len do
        local endPos = pos + maxBytes - 1
        if endPos > len then endPos = len end
        chunks[#chunks + 1] = sub(payload, pos, endPos)
        pos = endPos + 1
    end
    return chunks
end

return Utf8
