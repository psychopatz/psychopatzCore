-- Bounded recursive dynamic Lua value encoder/decoder for PZS1 v2 binary streams.
-- Automatically interns string map keys and repeated short strings (<= 64 bytes)
-- into SECTION_STRINGS with graceful fallback to VAL_STR when table hits 65,535.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local BinaryValues = {}

local floor = math.floor
local VAL_NIL, VAL_FALSE, VAL_TRUE, VAL_INT = 0, 1, 2, 3
local VAL_DOUBLE, VAL_STR, VAL_ARRAY, VAL_MAP, VAL_INTERNED_STR = 4, 5, 6, 7, 8
local AUTO_INTERN_MAX_BYTES = 64

local function _sortMapKeys(a, b)
    local ta, tb = type(a), type(b)
    if ta == tb then return a < b end
    return ta < tb
end

local function writeStringVal(w, str, forceIntern)
    if (forceIntern or #str <= AUTO_INTERN_MAX_BYTES) and w.tryIntern then
        local idx = w:tryIntern(str)
        if idx then
            w:writeU8(VAL_INTERNED_STR)
            w:writeU16(idx)
            return
        end
    end
    w:writeU8(VAL_STR)
    w:writeString(str)
end

function BinaryValues.write(w, val, depth)
    depth = (depth or 0) + 1
    if depth > 16 or val == nil then w:writeU8(VAL_NIL); return end
    local t = type(val)
    if t == "boolean" then
        w:writeU8(val and VAL_TRUE or VAL_FALSE)
    elseif t == "number" then
        if val == val and val >= -2147483648 and val <= 2147483647 and floor(val) == val and (val ~= 0 or 1 / val > 0) then
            w:writeU8(VAL_INT)
            w:writeI32(val)
        else
            w:writeU8(VAL_DOUBLE)
            w:writeF64(val)
        end
    elseif t == "string" then
        writeStringVal(w, val, false)
    elseif t == "table" then
        local count, maxIdx, isArr = 0, 0, true
        for k, _ in pairs(val) do
            count = count + 1
            if type(k) ~= "number" or k < 1 or floor(k) ~= k then
                isArr = false
            elseif k > maxIdx then
                maxIdx = k
            end
        end
        if isArr and count == maxIdx then
            if count > 65535 then error("binary_values_array_overflow:" .. tostring(count)) end
            w:writeU8(VAL_ARRAY)
            w:writeU16(count)
            for i = 1, count do BinaryValues.write(w, val[i], depth) end
        else
            w:writeU8(VAL_MAP)
            local keys = {}
            for k, _ in pairs(val) do
                if type(k) == "string" or type(k) == "number" then
                    keys[#keys + 1] = k
                end
            end
            if #keys > 65535 then error("binary_values_map_overflow:" .. tostring(#keys)) end
            PC_Util.sort(keys, _sortMapKeys)
            w:writeU16(#keys)
            for i = 1, #keys do
                local k = keys[i]
                if type(k) == "string" then
                    writeStringVal(w, k, true)
                else
                    BinaryValues.write(w, k, depth)
                end
                BinaryValues.write(w, val[k], depth)
            end
        end
    else
        w:writeU8(VAL_NIL)
    end
end

function BinaryValues.read(r, depth)
    depth = (depth or 0) + 1
    if depth > 16 then error("value_depth_exceeded") end
    local tag = r:readU8()
    if tag == VAL_NIL then return nil
    elseif tag == VAL_FALSE then return false
    elseif tag == VAL_TRUE then return true
    elseif tag == VAL_INT then return r:readI32()
    elseif tag == VAL_DOUBLE then return r:readF64()
    elseif tag == VAL_STR then return r:readString()
    elseif tag == VAL_INTERNED_STR then return r:readInterned()
    elseif tag == VAL_ARRAY then
        local count = r:readU16()
        local arr = {}
        for i = 1, count do arr[i] = BinaryValues.read(r, depth) end
        return arr
    elseif tag == VAL_MAP then
        local count = r:readU16()
        local map = {}
        for _ = 1, count do
            local k = BinaryValues.read(r, depth)
            local v = BinaryValues.read(r, depth)
            if k ~= nil then map[k] = v end
        end
        return map
    end
    error("unknown_value_tag:" .. tostring(tag))
end

return BinaryValues
