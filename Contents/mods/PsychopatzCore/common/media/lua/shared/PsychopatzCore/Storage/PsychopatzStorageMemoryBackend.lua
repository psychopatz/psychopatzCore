-- In-memory ModStorage mock backend for offline Lua smoke tests.
-- Mirrors PZ 42.23 zombie.Lua.ModStorage + java.io.DataOutputStream/DataInputStream
-- big-endian binary semantics, including writeUTF's 65,535-byte limit and
-- ModStorage.list() returning files only (never subdirectories).

local P = require "PsychopatzCore/Storage/PsychopatzBinaryPrimitives"

local MemoryBackend = {}

local floor = math.floor
local byte = string.byte
local char = string.char
local sub = string.sub

local function newDataOutput(files, path)
    local chunks = {}
    local closed = false
    local function push(s)
        if closed then error("stream_closed") end
        chunks[#chunks + 1] = s
    end
    local stream = {}
    function stream:writeBoolean(v) push(v and "\1" or "\0") end
    function stream:writeByte(v) push(char(floor(v) % 256)) end
    function stream:writeShort(v) push(P.packI16(v)) end
    function stream:writeInt(v) push(P.packI32(v)) end
    function stream:writeLong(v) push(P.packI64(v)) end
    function stream:writeFloat(v) push(P.packF32(v)) end
    function stream:writeDouble(v) push(P.packF64(v)) end
    function stream:writeUTF(s)
        s = tostring(s or "")
        if #s > P.MAX_JAVA_UTF_BYTES then
            error("UTFDataFormatException: encoded string too long: " .. tostring(#s))
        end
        push(P.packU16(#s))
        if #s > 0 then push(s) end
    end
    function stream:flush()
        if not closed then
            files[path] = table.concat(chunks)
        end
    end
    function stream:close()
        if not closed then
            files[path] = table.concat(chunks)
            closed = true
        end
    end
    return stream
end

local function newDataInput(raw)
    local pos = 1
    local len = #raw
    local closed = false
    local function need(n)
        if closed then error("stream_closed") end
        if pos + n - 1 > len then error("EOFException") end
        local start = pos
        pos = pos + n
        return start
    end
    local stream = {}
    function stream:readBoolean()
        local i = need(1)
        return byte(raw, i) ~= 0
    end
    function stream:readByte()
        local i = need(1)
        local v = byte(raw, i)
        return v >= 128 and (v - 256) or v
    end
    function stream:readUnsignedByte()
        local i = need(1)
        return byte(raw, i)
    end
    function stream:readShort()
        local i = need(2)
        local b1, b2 = byte(raw, i, i + 1)
        local v = b1 * 256 + b2
        return v >= 32768 and (v - 65536) or v
    end
    function stream:readUnsignedShort()
        local i = need(2)
        local b1, b2 = byte(raw, i, i + 1)
        return b1 * 256 + b2
    end
    function stream:readInt()
        local i = need(4)
        local b1, b2, b3, b4 = byte(raw, i, i + 3)
        local v = ((b1 * 256 + b2) * 256 + b3) * 256 + b4
        return v >= 2147483648 and (v - 4294967296) or v
    end
    function stream:readLong()
        local i = need(8)
        return P.unpackI64(raw, i)
    end
    function stream:readFloat()
        local i = need(4)
        return P.unpackF32(raw, i)
    end
    function stream:readDouble()
        local i = need(8)
        return P.unpackF64(raw, i)
    end
    function stream:readUTF()
        local n = stream:readUnsignedShort()
        if n == 0 then return "" end
        local i = need(n)
        return sub(raw, i, i + n - 1)
    end
    function stream:close()
        closed = true
    end
    return stream
end

local function newTextWriter(files, path, append)
    local buf = {}
    if append and files[path] then
        buf[1] = files[path]
    end
    local closed = false
    local writer = {}
    function writer:write(s)
        if closed then error("writer_closed") end
        buf[#buf + 1] = tostring(s or "")
    end
    function writer:writeln(s)
        if closed then error("writer_closed") end
        buf[#buf + 1] = tostring(s or "") .. "\n"
    end
    function writer:close()
        if not closed then
            files[path] = table.concat(buf)
            closed = true
        end
    end
    return writer
end

local function newTextReader(raw)
    local lines = {}
    local idx = 1
    local pos = 1
    local len = #raw
    while pos <= len do
        local nl = string.find(raw, "\n", pos, true)
        if not nl then
            local tail = sub(raw, pos, len)
            if sub(tail, -1) == "\r" then tail = sub(tail, 1, -2) end
            lines[#lines + 1] = tail
            break
        end
        local line = sub(raw, pos, nl - 1)
        if sub(line, -1) == "\r" then line = sub(line, 1, -2) end
        lines[#lines + 1] = line
        pos = nl + 1
    end
    local reader = {}
    function reader:readLine()
        local line = lines[idx]
        if line == nil then return nil end
        idx = idx + 1
        return line
    end
    function reader:close()
        idx = #lines + 1
    end
    return reader
end

function MemoryBackend.new()
    local files = {}
    local mock = {
        files = files,
        writeCount = 0,
        readCount = 0,
    }

    function mock:dataOutput(path)
        mock.writeCount = mock.writeCount + 1
        return newDataOutput(files, path)
    end

    function mock:dataInput(path)
        local raw = files[path]
        if raw == nil then return nil end
        mock.readCount = mock.readCount + 1
        return newDataInput(raw)
    end

    function mock:writer(path)
        mock.writeCount = mock.writeCount + 1
        return newTextWriter(files, path, false)
    end

    function mock:appender(path)
        mock.writeCount = mock.writeCount + 1
        return newTextWriter(files, path, true)
    end

    function mock:reader(path)
        local raw = files[path]
        if raw == nil then return nil end
        mock.readCount = mock.readCount + 1
        return newTextReader(raw)
    end

    function mock:exists(path)
        return files[path] ~= nil
    end

    function mock:delete(path)
        if files[path] == nil then return false end
        files[path] = nil
        return true
    end

    -- Mirrors ModStorage.list(): returns immediate child file names only.
    function mock:list(dir)
        local prefix = dir == "" and "" or (string.gsub(dir, "/+$", "") .. "/")
        local out = {}
        local seen = {}
        for path, _ in pairs(files) do
            if prefix == "" or sub(path, 1, #prefix) == prefix then
                local rest = sub(path, #prefix + 1)
                if rest ~= "" and not string.find(rest, "/", 1, true) and not seen[rest] then
                    seen[rest] = true
                    out[#out + 1] = rest
                end
            end
        end
        table.sort(out)
        return out
    end

    -- Fault-injection helpers for crash-recovery smoke tests.
    function mock:corruptBytes(path, rawBytes)
        files[path] = rawBytes
    end

    function mock:truncateFile(path, keepBytes)
        local raw = files[path]
        if raw then
            files[path] = sub(raw, 1, math.max(0, floor(keepBytes or 0)))
        end
    end

    function mock:flipByte(path, offset)
        local raw = files[path]
        if not raw or offset < 1 or offset > #raw then return false end
        local b = byte(raw, offset)
        local flipped = (b + 1) % 256
        files[path] = sub(raw, 1, offset - 1) .. char(flipped) .. sub(raw, offset + 1)
        return true
    end

    return mock
end

return MemoryBackend
