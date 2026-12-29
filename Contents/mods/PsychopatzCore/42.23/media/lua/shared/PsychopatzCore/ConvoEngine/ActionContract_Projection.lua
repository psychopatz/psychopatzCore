-- ActionContract_Projection: sanitization, input type checks, and public result projection.
-- Cohesive internal slice loaded by ActionContract.lua (<= 225 LOC, Kahlua2-safe).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local Projection = {}

function Projection.CloneShallow(tbl)
    if type(tbl) ~= "table" then return {} end
    local copy = {}
    for k, v in pairs(tbl) do copy[k] = v end
    return copy
end

function Projection.SanitizeValue(value, depth)
    depth = depth or 0
    if depth > 4 then return nil end
    local t = type(value)
    if t == "string" or t == "number" or t == "boolean" then return value end
    if t ~= "table" then return nil end
    local output = {}
    for k, v in pairs(value) do
        local keyStr = string.lower(tostring(k))
        if type(k) ~= "function" and type(v) ~= "function"
            and type(v) ~= "thread" and type(v) ~= "userdata"
            and string.find(keyStr, "private", 1, true) == nil
            and string.find(keyStr, "secret", 1, true) == nil
            and string.find(keyStr, "undiscovered", 1, true) == nil
            and keyStr ~= "lua" and keyStr ~= "callback" and keyStr ~= "java"
        then
            local sanitized = Projection.SanitizeValue(v, depth + 1)
            if sanitized ~= nil then output[k] = sanitized end
        end
    end
    return output
end

function Projection.ResolveContextPath(IR, context, path)
    if not IR.IsPublicContextPath(path) then return nil end
    local current = type(context) == "table" and context or nil
    for segment in string.gmatch(tostring(path or ""), "[^%.]+") do
        if type(current) ~= "table" or current[segment] == nil then return nil end
        current = current[segment]
    end
    return current
end

function Projection.ResolveWithValue(IR, rawVal, context)
    if type(rawVal) ~= "string" then return Projection.SanitizeValue(rawVal, 0) end
    if string.sub(rawVal, 1, 6) == "$slot." then
        return Projection.ResolveContextPath(IR, context, "slot." .. string.sub(rawVal, 7))
    end
    if rawVal == "$target" then return Projection.SanitizeValue(context and context.target or nil, 0) end
    if string.sub(rawVal, 1, 8) == "$target." then
        return Projection.ResolveContextPath(IR, context, "target." .. string.sub(rawVal, 9))
    end
    if string.sub(rawVal, 1, 9) == "$context." then
        return Projection.ResolveContextPath(IR, context, string.sub(rawVal, 10))
    end
    return rawVal
end

function Projection.MatchesInputType(value, expectedType)
    if expectedType == nil or expectedType == "" then return true end
    if expectedType == "location" or expectedType == "entity.location" then
        return type(value) == "table" or type(value) == "string"
    end
    if expectedType == "entity" or string.sub(tostring(expectedType), 1, 7) == "entity." then
        return type(value) == "string" or type(value) == "number" or type(value) == "table"
    end
    if expectedType == "boolean" then return type(value) == "boolean" end
    if expectedType == "number" or expectedType == "integer" then return type(value) == "number" end
    if expectedType == "string" then return type(value) == "string" end
    if expectedType == "table" then return type(value) == "table" end
    return true
end

function Projection.NormalizeReasonClass(reason, outcome)
    local lower = string.lower(tostring(reason or ""))
    if lower == "" then return tostring(outcome or "unknown") end
    if string.find(lower, "out_of_range", 1, true) then return "out_of_range" end
    if string.find(lower, "stale", 1, true) or string.find(lower, "invalid", 1, true) then return "stale_or_invalid" end
    if string.find(lower, "hint", 1, true) or string.find(lower, "visible", 1, true)
        or string.find(lower, "no_safe_room", 1, true) or string.find(lower, "unresolved", 1, true)
    then
        return "target_unavailable"
    end
    if string.find(lower, "unavailable", 1, true) or string.find(lower, "busy", 1, true) then return "unavailable" end
    if string.find(lower, "capab", 1, true) or string.find(lower, "authority", 1, true)
        or string.find(lower, "permission", 1, true)
    then
        return "permission_denied"
    end
    return lower
end

function Projection.ProjectResult(ActionContract, contractOrID, rawResult, requestID)
    local contract = type(contractOrID) == "table" and contractOrID or ActionContract.Get(contractOrID)
    rawResult = type(rawResult) == "table" and rawResult or {}
    local rawStatus = string.lower(tostring(rawResult.status or ""))
    if rawStatus == "" then
        rawStatus = (rawResult.accepted == true) and "accepted" or ((rawResult.accepted == false) and "rejected" or "failed")
    end
    local outcomeMap = type(contract) == "table" and contract.outcomeMap or ActionContract.DEFAULT_OUTCOME_MAP
    local outcome = string.lower(tostring(
        outcomeMap[rawStatus] or ActionContract.DEFAULT_OUTCOME_MAP[rawStatus]
        or rawResult.outcome or (contract and contract.defaultOutcome)
        or (rawResult.accepted == true and "accepted" or "rejected")
    ))
    local reason = rawResult.reason ~= nil and tostring(rawResult.reason) or nil
    local reasonClass = rawResult.reasonClass ~= nil and tostring(rawResult.reasonClass)
        or Projection.NormalizeReasonClass(reason, outcome)

    local publicData = {}
    local allowedData = type(contract) == "table" and type(contract.resultSchema) == "table" and contract.resultSchema or {}
    local rawData = type(rawResult.data) == "table" and rawResult.data or rawResult
    local keys = {}
    for k in pairs(allowedData) do keys[#keys + 1] = tostring(k) end
    PC_Util.sort(keys)
    local count = 0
    for i = 1, #keys do
        if count >= ActionContract.MAX_DATA_KEYS then break end
        local key = keys[i]
        local val = rawData[key]
        if val == nil and type(rawResult.details) == "table" then val = rawResult.details[key] end
        if val ~= nil then
            local safe = Projection.SanitizeValue(val, 0)
            if safe ~= nil then publicData[key] = safe; count = count + 1 end
        end
    end

    local affected = nil
    if type(rawResult.affected) == "number" then
        affected = rawResult.affected
    elseif type(rawResult.affected) == "table" then
        affected = {}
        for i = 1, math.min(#rawResult.affected, ActionContract.MAX_AFFECTED) do
            local entry = Projection.SanitizeValue(rawResult.affected[i], 0)
            if entry ~= nil then affected[#affected + 1] = entry end
        end
    end

    return {
        requestID = tostring(requestID or rawResult.requestID or ""),
        actionID = contract and contract.id or rawResult.actionID,
        status = rawStatus,
        outcome = outcome,
        accepted = rawResult.accepted == true or outcome == "queued" or outcome == "accepted" or outcome == "completed" or outcome == "pending",
        reason = reason,
        reasonClass = reasonClass,
        target = Projection.SanitizeValue(rawResult.target, 0),
        affected = affected,
        data = publicData,
    }
end

return Projection
