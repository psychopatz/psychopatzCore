local Protocol = require "PsychopatzCore/Bridge/PsychopatzBridgeProtocol"
local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
local Backend = require "PsychopatzCore/Storage/PsychopatzStorageBackend"
local Transport = {}

Transport.SLOT_COUNT = 16
Transport.REQUEST_ROOT = "bridge/requests/"
Transport.RESPONSE_ROOT = "bridge/responses/"
Transport.STATE_ROOT = "bridge/state/"

local function readFile(path, maximum)
    if not Backend.isAvailable() then return nil end
    local text, err = StoreManager.loadLocalText("core", path, maximum)
    if not text then
        if err and string.find(tostring(err), "text_limit_exceeded", 1, true) then
            return nil, "size_limit"
        end
        return nil
    end
    return text
end

local function writeFile(path, value)
    if not Backend.isAvailable() then return false end
    return StoreManager.saveLocalText("core", path, tostring(value or ""), false) == true
end

local function slotName(slot)
    return string.format("slot-%02d", slot)
end

function Transport.ReadRequest(slot)
    local name = slotName(slot)
    if readFile(Transport.RESPONSE_ROOT .. name .. ".ready.txt", 32) then return nil end
    local text, reason = readFile(Transport.REQUEST_ROOT .. name .. ".json", Protocol.MAX_REQUEST_BYTES)
    if not text then return nil, reason end
    local request, parseReason = Protocol.Decode(text)
    if not request then return { request_id = "invalid" .. tostring(slot) }, parseReason end
    return request
end

function Transport.WriteResponse(slot, response)
    local encoded, reason = Protocol.Encode(response)
    if not encoded then return false, reason end
    local name = slotName(slot)
    if not writeFile(Transport.RESPONSE_ROOT .. name .. ".json", encoded) then return false, "write_failed" end
    if not writeFile(Transport.RESPONSE_ROOT .. name .. ".ready.txt", response.request_id) then
        return false, "marker_failed"
    end
    return true
end

function Transport.WriteRuntime(runtime)
    local encoded, reason = Protocol.Encode(runtime)
    if not encoded then return false, reason end
    if not writeFile(Transport.STATE_ROOT .. "runtime.json", encoded) then return false, "write_failed" end
    return writeFile(Transport.STATE_ROOT .. "runtime.ready.txt", runtime.runtime_id)
end

return Transport
