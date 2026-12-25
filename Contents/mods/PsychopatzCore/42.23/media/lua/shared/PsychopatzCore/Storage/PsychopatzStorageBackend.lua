-- Thin adapter over Project Zomboid 42.23+ ModStorage ("PsychopatzCore").
-- This is the sole module across PsychopatzCore, DynamicTrading, and
-- ProjectHoomans permitted to invoke getModStorage().

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local function _sortAsc(a, b) return a < b end
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Storage = PsychopatzCore.Storage or {}

local Backend = {
    MOD_ID = "PsychopatzCore",
    _handle = nil,
    _override = nil,
    _lastError = nil,
}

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

local function normalizePath(path)
    if type(path) ~= "string" or path == "" then
        return nil, "invalid_path"
    end
    if string.find(path, "\0", 1, true) then
        return nil, "null_byte_forbidden"
    end
    local normalized = string.gsub(path, "\\", "/")
    if string.sub(normalized, 1, 1) == "/" or string.find(normalized, "^[A-Za-z]:") then
        return nil, "absolute_path_forbidden"
    end
    if string.find(normalized, "..", 1, true) then
        return nil, "parent_traversal_forbidden"
    end
    for segment in string.gmatch(normalized, "[^/]+") do
        local lower = string.lower(segment)
        local rawStem = string.match(lower, "^([^.]+)") or lower
        local stem = string.gsub(rawStem, "[.%s]+$", "")
        if RESERVED_NAME[stem] then
            return nil, "reserved_name_forbidden"
        end
        local ext = string.match(lower, "%.([^.]+)$")
        if ext and FORBIDDEN_EXT[ext] then
            return nil, "forbidden_extension"
        end
    end
    return normalized
end

Backend.normalizePath = normalizePath

function Backend.setOverride(mockBackend)
    Backend._override = mockBackend
    Backend._handle = nil
    Backend._lastError = nil
end

function Backend.resetHandle()
    Backend._handle = nil
    Backend._lastError = nil
end

function Backend.getLastError()
    return Backend._lastError
end

function Backend.clearLastError()
    Backend._lastError = nil
end

function Backend.getHandle()
    if Backend._override then
        Backend._lastError = nil
        return Backend._override
    end
    if Backend._handle then
        return Backend._handle
    end
    if type(getModStorage) ~= "function" then
        Backend._lastError = "mod_storage_unavailable"
        return nil, Backend._lastError
    end
    local ok, handle = pcall(getModStorage, Backend.MOD_ID)
    if not ok or not handle then
        Backend._lastError = "mod_storage_resolve_failed:" .. tostring(handle)
        return nil, Backend._lastError
    end
    Backend._handle = handle
    Backend._lastError = nil
    return handle
end

function Backend.warmHandle()
    local handle, err = Backend.getHandle()
    return handle ~= nil, err
end

function Backend.isAvailable()
    local handle = Backend.getHandle()
    return handle ~= nil
end

function Backend.openDataOutput(path)
    local norm, err = normalizePath(path)
    if not norm then return nil, err end
    local handle, herr = Backend.getHandle()
    if not handle then return nil, herr end
    local ok, stream = pcall(handle.dataOutput, handle, norm)
    if not ok or not stream then
        return nil, "data_output_failed:" .. tostring(stream)
    end
    return stream
end

function Backend.openDataInput(path)
    local norm, err = normalizePath(path)
    if not norm then return nil, err end
    local handle, herr = Backend.getHandle()
    if not handle then return nil, herr end
    local ok, stream = pcall(handle.dataInput, handle, norm)
    if not ok then
        return nil, "data_input_failed:" .. tostring(stream)
    end
    return stream
end

function Backend.openWriter(path)
    local norm, err = normalizePath(path)
    if not norm then return nil, err end
    local handle, herr = Backend.getHandle()
    if not handle then return nil, herr end
    local ok, writer = pcall(handle.writer, handle, norm)
    if not ok or not writer then
        return nil, "writer_failed:" .. tostring(writer)
    end
    return writer
end

function Backend.openAppender(path)
    local norm, err = normalizePath(path)
    if not norm then return nil, err end
    local handle, herr = Backend.getHandle()
    if not handle then return nil, herr end
    local ok, writer = pcall(handle.appender, handle, norm)
    if not ok or not writer then
        return nil, "appender_failed:" .. tostring(writer)
    end
    return writer
end

function Backend.openReader(path)
    local norm, err = normalizePath(path)
    if not norm then return nil, err end
    local handle, herr = Backend.getHandle()
    if not handle then return nil, herr end
    local ok, reader = pcall(handle.reader, handle, norm)
    if not ok then
        return nil, "reader_failed:" .. tostring(reader)
    end
    return reader
end

function Backend.exists(path)
    local norm = normalizePath(path)
    if not norm then return false end
    local handle = Backend.getHandle()
    if not handle then return false end
    local ok, present = pcall(handle.exists, handle, norm)
    return ok and present == true
end

function Backend.delete(path)
    local norm, err = normalizePath(path)
    if not norm then return false, err end
    local handle, herr = Backend.getHandle()
    if not handle then return false, herr end
    local ok, removed = pcall(handle.delete, handle, norm)
    return ok and removed == true
end

function Backend.list(directory)
    local norm, err = normalizePath(directory)
    if not norm then return {}, err end
    local handle, herr = Backend.getHandle()
    if not handle then return {}, herr end
    local ok, listObj = pcall(handle.list, handle, norm)
    if not ok or not listObj then return {} end
    local result = {}
    if type(listObj) == "table" then
        for i = 1, #listObj do
            result[i] = tostring(listObj[i])
        end
    elseif listObj.size and listObj.get then
        local count = listObj:size()
        for i = 0, count - 1 do
            result[#result + 1] = tostring(listObj:get(i))
        end
    end
    PC_Util.sort(result, _sortAsc)
    return result
end

function Backend.readText(path, maxBytes)
    local reader, err = Backend.openReader(path)
    if not reader then return nil, err end
    local limit = tonumber(maxBytes) or 4194304
    local lines = {}
    local total = 0
    local ok, readErr = pcall(function()
        while true do
            local line = reader:readLine()
            if not line then break end
            total = total + #line + 1
            if total > limit then
                error("text_limit_exceeded")
            end
            lines[#lines + 1] = line
        end
    end)
    pcall(reader.close, reader)
    if not ok then return nil, tostring(readErr) end
    return table.concat(lines, "\n")
end

function Backend.writeText(path, content, append)
    local writer, err
    if append then
        writer, err = Backend.openAppender(path)
    else
        writer, err = Backend.openWriter(path)
    end
    if not writer then return false, err end
    local ok, writeErr = pcall(function()
        writer:write(tostring(content or ""))
    end)
    pcall(writer.close, writer)
    if not ok then return false, tostring(writeErr) end
    return true
end

PsychopatzCore.Storage.Backend = Backend
return Backend
