-- Namespace-scoped local JSON & text helpers over PsychopatzStorageBackend.

local Backend = require "PsychopatzCore/Storage/PsychopatzStorageBackend"
local Json = require "PsychopatzCore/Serialization/PsychopatzJson"

local LocalStore = {}

local VALID_NS = { core = true, trading = true, hoomans = true, marketsense = true }
LocalStore.NAMESPACES = { "core", "trading", "hoomans", "marketsense" }

function LocalStore.isValidNamespace(namespace)
    return VALID_NS[namespace] == true
end

function LocalStore.saveJson(namespace, relPath, data, limits)
    if not VALID_NS[namespace] then return false, "invalid_namespace" end
    return Backend.writeText("local/" .. namespace .. "/" .. relPath, Json.Encode(data, limits), false)
end

function LocalStore.loadJson(namespace, relPath, limits)
    if not VALID_NS[namespace] then return nil, "invalid_namespace" end
    local text, err = Backend.readText("local/" .. namespace .. "/" .. relPath)
    if not text then return nil, err end
    return Json.Decode(text, limits)
end

function LocalStore.saveText(namespace, relPath, content, append)
    if not VALID_NS[namespace] then return false, "invalid_namespace" end
    return Backend.writeText("local/" .. namespace .. "/" .. relPath, content, append == true)
end

function LocalStore.loadText(namespace, relPath, maxBytes)
    if not VALID_NS[namespace] then return nil, "invalid_namespace" end
    return Backend.readText("local/" .. namespace .. "/" .. relPath, maxBytes)
end

function LocalStore.openWriter(namespace, relPath, append)
    if not VALID_NS[namespace] then return nil, "invalid_namespace" end
    local fullPath = "local/" .. namespace .. "/" .. relPath
    if append == true then
        return Backend.openAppender(fullPath)
    end
    return Backend.openWriter(fullPath)
end

function LocalStore.exists(namespace, relPath)
    if not VALID_NS[namespace] then return false end
    return Backend.exists("local/" .. namespace .. "/" .. relPath)
end

function LocalStore.delete(namespace, relPath)
    if not VALID_NS[namespace] then return false, "invalid_namespace" end
    return Backend.delete("local/" .. namespace .. "/" .. relPath)
end

function LocalStore.list(namespace, relDir)
    if not VALID_NS[namespace] then return {}, "invalid_namespace" end
    local suffix = (type(relDir) == "string" and relDir ~= "") and ("/" .. relDir) or ""
    return Backend.list("local/" .. namespace .. suffix)
end

return LocalStore
