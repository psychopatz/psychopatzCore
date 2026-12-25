-- Shared Kahlua2-safe utilities: non-recursive heapsort, scratch-table pools,
-- safe Java/table introspection, iterative payload flatness validation, and
-- structured boundary fault containment.

PsychopatzCore = PsychopatzCore or {}

local Util = PsychopatzCore.Util or {}
PsychopatzCore.Util = Util

Util._boundaries = Util._boundaries or {}

local function defaultLess(a, b)
    return a < b
end

-- Non-recursive heapsort safe for Kahlua's shallow coroutine stack (avoids
-- table.sort's recursive quicksort_comp overflowing on sequential/sorted IDs)
-- and avoids allocating an inline closure when no comparator is supplied.
function Util.sort(list, comp)
    if type(list) ~= "table" then return list end
    local n = #list
    if n <= 1 then return list end
    local lt = comp or defaultLess
    local startIdx
    local endIdx
    local root
    local child
    local swap
    for startIdx = math.floor(n / 2), 1, -1 do
        root = startIdx
        while root * 2 <= n do
            child = root * 2
            swap = root
            if lt(list[swap], list[child]) then
                swap = child
            end
            if child + 1 <= n and lt(list[swap], list[child + 1]) then
                swap = child + 1
            end
            if swap == root then
                break
            end
            list[root], list[swap] = list[swap], list[root]
            root = swap
        end
    end
    for endIdx = n, 2, -1 do
        list[endIdx], list[1] = list[1], list[endIdx]
        root = 1
        local limit = endIdx - 1
        while root * 2 <= limit do
            child = root * 2
            swap = root
            if lt(list[swap], list[child]) then
                swap = child
            end
            if child + 1 <= limit and lt(list[swap], list[child + 1]) then
                swap = child + 1
            end
            if swap == root then
                break
            end
            list[root], list[swap] = list[swap], list[root]
            root = swap
        end
    end
    return list
end

function Util.clearArray(list, fromIndex)
    if type(list) ~= "table" then return list end
    local start = tonumber(fromIndex) or 1
    if start < 1 then start = 1 end
    for i = #list, start, -1 do
        list[i] = nil
    end
    return list
end

function Util.clearTable(tbl)
    if type(tbl) ~= "table" then return tbl end
    for k in pairs(tbl) do
        tbl[k] = nil
    end
    return tbl
end

function Util.acquireBuffer(pool)
    if type(pool) == "table" and #pool > 0 then
        local buf = pool[#pool]
        pool[#pool] = nil
        return buf
    end
    return {}
end

function Util.releaseBuffer(pool, buf, maxPooled)
    if type(pool) ~= "table" or type(buf) ~= "table" then return end
    Util.clearArray(buf, 1)
    local cap = tonumber(maxPooled) or 16
    if #pool < cap then
        pool[#pool + 1] = buf
    end
end

function Util.sortedKeys(tbl, outList, comp)
    local out = type(outList) == "table" and outList or {}
    if type(tbl) ~= "table" then
        Util.clearArray(out, 1)
        return out
    end
    local count = 0
    for k in pairs(tbl) do
        count = count + 1
        out[count] = k
    end
    Util.clearArray(out, count + 1)
    if count > 1 then
        Util.sort(out, comp)
    end
    return out
end

function Util.hasMethod(obj, name)
    if type(name) ~= "string" or name == "" then
        return false
    end
    local kind = type(obj)
    if kind ~= "table" and kind ~= "userdata" then
        return false
    end
    return type(obj[name]) == "function"
end

function Util.className(obj)
    if obj == nil then
        return "nil"
    end
    if type(typeof) == "function" then
        local t = typeof(obj)
        if type(t) == "string" and t ~= "" then
            return t
        end
    end
    if type(getClassSimpleName) == "function" then
        local simple = getClassSimpleName(obj)
        if type(simple) == "string" and simple ~= "" then
            return simple
        end
    end
    if Util.hasMethod(obj, "getClass") then
        local cls = obj:getClass()
        if cls and Util.hasMethod(cls, "getSimpleName") then
            local name = cls:getSimpleName()
            if type(name) == "string" and name ~= "" then
                return name
            end
        end
    end
    if type(obj) == "table" then
        if type(obj.__class) == "string" and obj.__class ~= "" then
            return obj.__class
        end
        if type(obj._class) == "string" and obj._class ~= "" then
            return obj._class
        end
    end
    return type(obj)
end

function Util.isClass(obj, expectedName)
    if obj == nil or type(expectedName) ~= "string" or expectedName == "" then
        return false
    end
    local actual = Util.className(obj)
    if actual == expectedName then
        return true
    end
    local suffix = "." .. expectedName
    if #actual > #suffix and string.sub(actual, -#suffix) == suffix then
        return true
    end
    return false
end

local function isFiniteNumber(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

-- Iterative (non-recursive) flatness validator for transport and persistence
-- payloads. Rejects userdata, functions, threads, non-finite numbers, cycles,
-- excessive nesting depth, non-primitive keys, mixed string+number keys, and
-- sparse numeric arrays.
function Util.assertFlatPayload(tbl, maxDepth, maxNodes)
    if type(tbl) ~= "table" then
        return false, "payload_not_table"
    end
    local depthLimit = tonumber(maxDepth) or 8
    local nodeLimit = tonumber(maxNodes) or 4096
    local stackTbl = { tbl }
    local stackDepth = { 1 }
    local stackPhase = { 0 } -- 0 = enter, 1 = exit
    local inStack = {}
    local top = 1
    local nodesVisited = 0

    while top > 0 do
        local current = stackTbl[top]
        local depth = stackDepth[top]
        local phase = stackPhase[top]

        if phase == 1 then
            inStack[current] = nil
            stackTbl[top] = nil
            stackDepth[top] = nil
            stackPhase[top] = nil
            top = top - 1
        else
            if depth > depthLimit then
                return false, "payload_max_depth_exceeded"
            end
            nodesVisited = nodesVisited + 1
            if nodesVisited > nodeLimit then
                return false, "payload_max_nodes_exceeded"
            end
            inStack[current] = true
            stackPhase[top] = 1

            local hasStringKey = false
            local numCount = 0
            local minInt = nil
            local maxInt = nil

            for k, v in pairs(current) do
                local kt = type(k)
                if kt == "string" then
                    hasStringKey = true
                elseif kt == "number" then
                    if not isFiniteNumber(k) or math.floor(k) ~= k or k < 1 then
                        return false, "payload_invalid_numeric_key"
                    end
                    numCount = numCount + 1
                    if minInt == nil or k < minInt then minInt = k end
                    if maxInt == nil or k > maxInt then maxInt = k end
                else
                    return false, "payload_invalid_key_type:" .. kt
                end

                local vt = type(v)
                if vt == "string" or vt == "boolean" then
                    -- valid primitive
                elseif vt == "number" then
                    if not isFiniteNumber(v) then
                        return false, "payload_non_finite_number"
                    end
                elseif vt == "table" then
                    if inStack[v] then
                        return false, "payload_cycle_detected"
                    end
                    top = top + 1
                    stackTbl[top] = v
                    stackDepth[top] = depth + 1
                    stackPhase[top] = 0
                else
                    return false, "payload_invalid_value_type:" .. vt
                end
            end

            if hasStringKey and numCount > 0 then
                return false, "payload_mixed_key_types"
            end
            if numCount > 0 and (minInt ~= 1 or maxInt ~= numCount) then
                return false, "payload_sparse_array"
            end
        end
    end

    return true, nil
end

local function isPowerOfTwo(n)
    if n <= 1 then return true end
    local v = 1
    while v < n do
        v = v * 2
    end
    return v == n
end

local function logBoundaryFailure(boundaryId, errText, count)
    local msg = "[PsychopatzCore][Boundary][DEGRADED] id="
        .. tostring(boundaryId)
        .. " count=" .. tostring(count)
        .. " err=" .. tostring(errText)
    if PsychopatzCore and type(PsychopatzCore.LogWarn) == "function" then
        PsychopatzCore.LogWarn(msg)
    elseif type(print) == "function" then
        print(msg)
    end
end

local function finishBoundary(boundaryId, ok, ...)
    local rec = Util._boundaries[boundaryId]
    if ok then
        if not rec then
            Util._boundaries[boundaryId] = {
                id = boundaryId,
                status = "OK",
                errorCount = 0,
                lastError = nil,
            }
        end
        return true, ...
    end
    local errVal = ...
    local errText = tostring(errVal or "unknown_error")
    if not rec then
        rec = {
            id = boundaryId,
            status = "DEGRADED",
            errorCount = 0,
            lastError = nil,
        }
        Util._boundaries[boundaryId] = rec
    end
    rec.status = "DEGRADED"
    rec.errorCount = rec.errorCount + 1
    rec.lastError = errText
    if isPowerOfTwo(rec.errorCount) then
        logBoundaryFailure(boundaryId, errText, rec.errorCount)
    end
    return false, errText
end

-- Sanctioned boundary fault containment helper. Zero allocations on the
-- happy path once the boundary record exists.
function Util.safeBoundary(boundaryId, fn, ...)
    local key = tostring(boundaryId or "unnamed_boundary")
    if type(fn) ~= "function" then
        return finishBoundary(key, false, "boundary_callback_not_function")
    end
    return finishBoundary(key, pcall(fn, ...))
end

function Util.GetBoundaryStatus(boundaryId)
    return Util._boundaries[tostring(boundaryId or "")]
end

function Util.GetAllBoundaryStatuses()
    return Util._boundaries
end

function Util.ResetBoundariesForTests()
    Util._boundaries = {}
    return true
end

-- Canonical zero-allocation sort comparators (replaces per-file copies).
function Util.compareAsc(a, b)
    return a < b
end

function Util.compareDesc(a, b)
    return a > b
end

function Util.compareStringAsc(a, b)
    return tostring(a) < tostring(b)
end

function Util.compareMixedAsc(a, b)
    if type(a) == "number" and type(b) == "number" then
        return a < b
    end
    return tostring(a) < tostring(b)
end

function Util.compareIdAsc(a, b)
    return tostring(a.id) < tostring(b.id)
end

function Util.compareIdSafeAsc(a, b)
    return tostring(a.id or "") < tostring(b.id or "")
end

-- Canonical value, string, table, and clock primitives.
Util.isFinite = isFiniteNumber

function Util.finite(value, fallback)
    local n = tonumber(value)
    if n == nil or n ~= n or n == math.huge or n == -math.huge then
        return fallback
    end
    return n
end

function Util.clamp(value, minVal, maxVal)
    local n = tonumber(value)
    if n == nil or n ~= n or n < minVal then
        return minVal
    end
    if n > maxVal then
        return maxVal
    end
    return n
end

function Util.trim(value)
    return string.match(tostring(value or ""), "^%s*(.-)%s*$") or ""
end

function Util.shallowCopy(tbl)
    if type(tbl) ~= "table" then return {} end
    local out = {}
    for k, v in pairs(tbl) do
        out[k] = v
    end
    return out
end

function Util.nowMs(override)
    if override ~= nil then
        return tonumber(override) or 0
    end
    if type(getTimestampMs) == "function" then
        local ok, v = pcall(getTimestampMs)
        if ok and tonumber(v) then return tonumber(v) end
    end
    if type(getTimeInMillis) == "function" then
        local ok, v = pcall(getTimeInMillis)
        if ok and tonumber(v) then return tonumber(v) end
    end
    return 0
end

function Util.worldAgeHours(override)
    if override ~= nil then
        local n = tonumber(override)
        return n and math.max(0, n) or 0
    end
    if type(getGameTime) == "function" then
        local ok, gt = pcall(getGameTime)
        if ok and gt and type(gt.getWorldAgeHours) == "function" then
            local okH, h = pcall(gt.getWorldAgeHours, gt)
            if okH and tonumber(h) then
                return math.max(0, tonumber(h))
            end
        end
    end
    return 0
end

return Util
