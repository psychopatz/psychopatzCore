-- Java DataOutputStream.writeUTF Modified UTF-8 framing and string chunking.
-- Detects Kahlua2 UTF-16 Lua strings vs PUC-Lua raw UTF-8 byte strings so
-- payloadBytes, section offsets, and CRC32 match Java/Python byte-for-byte.

local Utf8 = {
    CHUNK_STRING_LIMIT = 16384,
    MAX_JAVA_UTF_BYTES = 65535,
}

local floor = math.floor
local byte = string.byte
local char = string.char
local sub = string.sub

local ok256, ch256 = pcall(char, 256)
local IS_UTF16 = ok256 and type(ch256) == "string" and byte(ch256, 1) == 256
Utf8.IS_UTF16_STRINGS = IS_UTF16

local function packU16(v)
    v = floor(v) % 65536
    return char(floor(v / 256) % 256, v % 256)
end

function Utf8.encodeModifiedUtf8FromCodeUnits(units)
    local out = {}
    for i = 1, #units do
        local c = floor(tonumber(units[i]) or 0) % 65536
        if c >= 1 and c <= 127 then
            out[#out + 1] = char(c)
        elseif c == 0 or c <= 2047 then
            out[#out + 1] = char(192 + floor(c / 64), 128 + (c % 64))
        else
            out[#out + 1] = char(224 + floor(c / 4096), 128 + (floor(c / 64) % 64), 128 + (c % 64))
        end
    end
    return table.concat(out)
end

function Utf8.modifiedUtf8ByteLen(chunk)
    local len = #chunk
    if not IS_UTF16 then return len end
    local bytes = 0
    for i = 1, len do
        local c = byte(chunk, i)
        if c >= 1 and c <= 127 then
            bytes = bytes + 1
        elseif c == 0 or c <= 2047 then
            bytes = bytes + 2
        else
            bytes = bytes + 3
        end
    end
    return bytes
end

function Utf8.toModifiedUtf8Bytes(chunk)
    if not IS_UTF16 then return chunk end
    local len = #chunk
    local ascii = true
    for i = 1, len do
        local c = byte(chunk, i)
        if c == 0 or c > 127 then ascii = false; break end
    end
    if ascii then return chunk end
    local out = {}
    for i = 1, len do
        local c = byte(chunk, i)
        if c >= 1 and c <= 127 then
            out[#out + 1] = char(c)
        elseif c == 0 or c <= 2047 then
            out[#out + 1] = char(192 + floor(c / 64), 128 + (c % 64))
        else
            out[#out + 1] = char(224 + floor(c / 4096), 128 + (floor(c / 64) % 64), 128 + (c % 64))
        end
    end
    return table.concat(out)
end

function Utf8.splitUtf8Chunks(str, maxBytes)
    maxBytes = maxBytes or Utf8.CHUNK_STRING_LIMIT
    if #str <= maxBytes then return { str } end
    local chunks, len, pos = {}, #str, 1
    while pos <= len do
        local endPos = pos + maxBytes - 1
        if endPos >= len then
            chunks[#chunks + 1] = sub(str, pos, len)
            break
        end
        if IS_UTF16 then
            local lastC = byte(str, endPos)
            if lastC and lastC >= 55296 and lastC <= 56319 and endPos > pos then
                endPos = endPos - 1
            end
        else
            while endPos >= pos do
                local nb = byte(str, endPos + 1)
                if nb and nb >= 128 and nb <= 191 then endPos = endPos - 1 else break end
            end
            if endPos < pos then endPos = pos + maxBytes - 1 end
        end
        chunks[#chunks + 1] = sub(str, pos, endPos)
        pos = endPos + 1
    end
    return chunks
end

function Utf8.canonicalStringFrame(chunk)
    local raw = Utf8.toModifiedUtf8Bytes(chunk)
    return packU16(#raw) .. raw
end

return Utf8
