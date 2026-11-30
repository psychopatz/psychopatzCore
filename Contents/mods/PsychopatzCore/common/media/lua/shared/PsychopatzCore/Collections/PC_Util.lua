-- Shared Kahlua-safe utilities: non-recursive heapsort and scratch-table helpers.
PsychopatzCore = PsychopatzCore or {}

local Util = PsychopatzCore.Util or {}
PsychopatzCore.Util = Util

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

return Util
