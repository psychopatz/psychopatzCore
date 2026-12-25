-- In-memory ModStorage mock backend for offline Lua smoke tests.
-- Mirrors PZ 42.23-RC4 ModStorage + DataOutputStream/DataInputStream big-endian I/O,
-- validName() path guards, Java Modified UTF-8 writeUTF/readUTF (0..255 bytes, 65,535-byte cap), and stats.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local function _sortAsc(a, b) return a < b end
local P = require "PsychopatzCore/Storage/PsychopatzBinaryPrimitives"

local MemoryBackend = {}

local floor, byte, char, sub = math.floor, string.byte, string.char, string.sub

local FORBIDDEN_EXT = {
    exe = true, com = true, bat = true, cmd = true, msi = true, scr = true,
    pif = true, lnk = true, reg = true, dll = true, ps1 = true, vbs = true,
    vbe = true, js = true, jse = true, wsf = true, wsh = true, jar = true,
    sh = true, command = true, app = true, dylib = true, so = true,
}

local RESERVED_NAME = {
    con = true, prn = true, aux = true, nul = true,
    com1 = true, com2 = true, com3 = true, com4 = true, com5 = true,
    com6 = true, com7 = true, com8 = true, com9 = true,
    lpt1 = true, lpt2 = true, lpt3 = true, lpt4 = true, lpt5 = true,
    lpt6 = true, lpt7 = true, lpt8 = true, lpt9 = true,
}

local function validName(name)
    if type(name) ~= "string" or name == "" then
        error("IllegalArgumentException: Invalid storage file name: " .. tostring(name))
    end
    if string.find(name, "\0", 1, true) then
        error("IllegalArgumentException: Null character present in file/path name")
    end
    if string.find(name, "..", 1, true) then
        error("IllegalArgumentException: Invalid storage file name: " .. tostring(name))
    end
    local normalized = string.gsub(name, "\\", "/")
    if sub(normalized, 1, 1) == "/" or string.find(normalized, "^[A-Za-z]:") then
        error("IllegalArgumentException: Invalid storage file name: " .. tostring(name))
    end
    for segment in string.gmatch(normalized, "[^/]+") do
        local lower = string.lower(segment)
        local rawStem = string.match(lower, "^([^.]+)") or lower
        local stem = string.gsub(rawStem, "[.%s]+$", "")
        if RESERVED_NAME[stem] then
            error("IllegalArgumentException: Forbidden storage file name: " .. tostring(name))
        end
        local ext = string.match(lower, "%.([^.]+)$")
        if ext and FORBIDDEN_EXT[ext] then
            error("IllegalArgumentException: Forbidden storage file name: " .. tostring(name))
        end
    end
    return normalized
end

local function newDataOutput(files, path, stats)
    local chunks, closed = {}, false
    local function push(s)
        if closed then error("stream_closed") end
        chunks[#chunks + 1] = s
    end
    local function cw() stats.writeCalls = stats.writeCalls + 1 end
    local s = {}
    function s:writeBoolean(v) cw(); push(v and "\1" or "\0") end
    function s:writeByte(v) cw(); push(char(floor(v) % 256)) end
    function s:writeShort(v) cw(); push(P.packI16(v)) end
    function s:writeInt(v) cw(); push(P.packI32(v)) end
    function s:writeLong(v) cw(); push(P.packI64(v)) end
    function s:writeFloat(v) cw(); push(P.packF32(v)) end
    function s:writeDouble(v) cw(); push(P.packF64(v)) end
    function s:writeUTF(str)
        cw(); stats.writeUtfCalls = stats.writeUtfCalls + 1
        local enc = P.encodeModifiedUtf8Bytes(tostring(str or ""))
        if #enc > P.MAX_JAVA_UTF_BYTES then
            error("UTFDataFormatException: encoded string too long: " .. tostring(#enc))
        end
        push(P.packU16(#enc))
        if #enc > 0 then push(enc) end
    end
    function s:flush()
        cw()
        if not closed then files[path] = table.concat(chunks) end
    end
    function s:close()
        if not closed then files[path] = table.concat(chunks); closed = true end
    end
    return s
end

local function newDataInput(raw, stats)
    local pos, len, closed = 1, #raw, false
    local function need(n)
        if closed then error("stream_closed") end
        if pos + n - 1 > len then error("EOFException") end
        local start = pos; pos = pos + n; return start
    end
    local function cr() stats.readCalls = stats.readCalls + 1 end
    local s = {}
    function s:available() return closed and 0 or math.max(0, len - pos + 1) end
    function s:readBoolean() cr(); return byte(raw, need(1)) ~= 0 end
    function s:readByte() cr(); local v = byte(raw, need(1)); return v >= 128 and (v - 256) or v end
    function s:readUnsignedByte() cr(); return byte(raw, need(1)) end
    function s:readShort()
        cr(); local i = need(2); local b1, b2 = byte(raw, i, i + 1)
        local v = b1 * 256 + b2; return v >= 32768 and (v - 65536) or v
    end
    function s:readUnsignedShort()
        cr(); local i = need(2); local b1, b2 = byte(raw, i, i + 1)
        return b1 * 256 + b2
    end
    function s:readInt()
        cr(); local i = need(4); local b1, b2, b3, b4 = byte(raw, i, i + 3)
        local v = ((b1 * 256 + b2) * 256 + b3) * 256 + b4
        return v >= 2147483648 and (v - 4294967296) or v
    end
    function s:readLong() cr(); return P.unpackI64(raw, need(8)) end
    function s:readFloat() cr(); return P.unpackF32(raw, need(4)) end
    function s:readDouble() cr(); return P.unpackF64(raw, need(8)) end
    function s:readUTF()
        cr(); stats.readUtfCalls = stats.readUtfCalls + 1
        local iLen = need(2); local b1, b2 = byte(raw, iLen, iLen + 1)
        local n = b1 * 256 + b2
        if n == 0 then return "" end
        local i = need(n)
        return P.decodeModifiedUtf8Bytes(sub(raw, i, i + n - 1))
    end
    function s:close() closed = true end
    return s
end

local function newTextWriter(files, path, append)
    local buf, closed = (append and files[path]) and { files[path] } or {}, false
    local w = {}
    function w:write(s) if closed then error("writer_closed") end; buf[#buf + 1] = tostring(s or "") end
    function w:writeln(s) if closed then error("writer_closed") end; buf[#buf + 1] = tostring(s or "") .. "\n" end
    function w:close() if not closed then files[path] = table.concat(buf); closed = true end end
    return w
end

local function newTextReader(raw)
    local lines, idx, pos, len = {}, 1, 1, #raw
    while pos <= len do
        local nl = string.find(raw, "\n", pos, true)
        local line = nl and sub(raw, pos, nl - 1) or sub(raw, pos, len)
        if sub(line, -1) == "\r" then line = sub(line, 1, -2) end
        lines[#lines + 1] = line
        if not nl then break end
        pos = nl + 1
    end
    local r = {}
    function r:readLine() local l = lines[idx]; if l == nil then return nil end; idx = idx + 1; return l end
    function r:close() idx = #lines + 1 end
    return r
end

function MemoryBackend.new(opts)
    opts = opts or {}
    local files = opts.files or {}
    local stats = { readCalls = 0, writeCalls = 0, readUtfCalls = 0, writeUtfCalls = 0, opensRead = 0, opensWrite = 0 }
    local mock = {
        files = files,
        stats = stats,
        writeCount = 0,
        readCount = 0,
    }

    function mock:resetStats()
        stats.readCalls, stats.writeCalls = 0, 0
        stats.readUtfCalls, stats.writeUtfCalls = 0, 0
        stats.opensRead, stats.opensWrite = 0, 0
    end
    function mock:dataOutput(path)
        local norm = validName(path)
        mock.writeCount, stats.opensWrite = mock.writeCount + 1, stats.opensWrite + 1
        return newDataOutput(files, norm, stats)
    end
    function mock:dataInput(path)
        local norm = validName(path)
        local raw = files[norm]; if raw == nil then return nil end
        mock.readCount, stats.opensRead = mock.readCount + 1, stats.opensRead + 1
        return newDataInput(raw, stats)
    end
    function mock:writer(path)
        local norm = validName(path)
        mock.writeCount = mock.writeCount + 1
        return newTextWriter(files, norm, false)
    end
    function mock:appender(path)
        local norm = validName(path)
        mock.writeCount = mock.writeCount + 1
        return newTextWriter(files, norm, true)
    end
    function mock:reader(path)
        local norm = validName(path)
        local raw = files[norm]; if raw == nil then return nil end
        mock.readCount = mock.readCount + 1; return newTextReader(raw)
    end
    function mock:exists(path)
        local norm = validName(path)
        return files[norm] ~= nil
    end
    function mock:delete(path)
        local norm = validName(path)
        if files[norm] == nil then return false end
        files[norm] = nil
        return true
    end
    function mock:list(dir)
        local norm = validName(dir)
        local prefix = string.gsub(norm, "/+$", "") .. "/"
        local out, seen = {}, {}
        for path in pairs(files) do
            if sub(path, 1, #prefix) == prefix then
                local rest = sub(path, #prefix + 1)
                if rest ~= "" and not string.find(rest, "/", 1, true) and not seen[rest] then
                    seen[rest] = true; out[#out + 1] = rest
                end
            end
        end
        PC_Util.sort(out, _sortAsc); return out
    end
    function mock:corruptBytes(path, rawBytes) files[path] = rawBytes end
    function mock:truncateFile(path, keepBytes)
        local raw = files[path]
        if raw then files[path] = sub(raw, 1, math.max(0, floor(keepBytes or 0))) end
    end
    function mock:flipByte(path, offset)
        local raw = files[path]
        if not raw or offset < 1 or offset > #raw then return false end
        files[path] = sub(raw, 1, offset - 1) .. char((byte(raw, offset) + 1) % 256) .. sub(raw, offset + 1)
        return true
    end
    return mock
end

return MemoryBackend
