-- Runtime Lua 5.1 / Kahlua2 parity guard for the canonical Psychopatz test kernel.
-- Enforces Lua 5.1 runtime, blocks bare table.sort(t) without comparator,
-- and prevents Lua 5.3-only stdlib leaks (e.g. table.unpack).

local Guard = {}

local installed = false
local strictSort = true
local origSort = table.sort

function Guard.Version()
    return tostring(_VERSION or "unknown")
end

function Guard.IsLua51()
    return _VERSION == "Lua 5.1"
end

function Guard.IsInstalled()
    return installed
end

function Guard.SetStrictSort(enabled)
    strictSort = enabled ~= false
end

function Guard.RawSort(list, comp)
    return origSort(list, comp)
end

function Guard.Install(opts)
    opts = opts or {}
    if not Guard.IsLua51() and os.getenv("PZ_TEST_ALLOW_NON51") ~= "1" and not opts.allowNon51 then
        error(
            "Kahlua2 guard: expected Lua 5.1 runtime, got "
                .. Guard.Version()
                .. " (install lua5.1 or set PZ_TEST_ALLOW_NON51=1)",
            2
        )
    end

    if installed then
        return Guard
    end

    -- Block Lua 5.2+/5.3 table.unpack if ever executed under a newer interpreter.
    if rawget(table, "unpack") ~= nil then
        table.unpack = nil
    end

    -- Enforce explicit strict-weak-ordering comparator on table.sort (Kahlua2 quicksort_nocomp stack hazard).
    table.sort = function(list, comp)
        if strictSort and type(comp) ~= "function" then
            error(
                "Kahlua2 guard: bare table.sort(t) without comparator is forbidden; "
                    .. "use PC_Util.sort / PNC.Core.Sort or pass an explicit comparator",
                2
            )
        end
        if strictSort and type(list) == "table" and #list >= 1 then
            local n = #list
            local sampleIdx = { 1 }
            if n >= 3 then
                sampleIdx[#sampleIdx + 1] = math.floor((n + 1) / 2)
            end
            if n >= 2 then
                sampleIdx[#sampleIdx + 1] = n
            end
            for i = 1, #sampleIdx do
                local v = list[sampleIdx[i]]
                if v ~= nil and comp(v, v) then
                    error(
                        "Kahlua2 guard: table.sort comparator must be strict weak ordering "
                            .. "(comp(x, x) returned true; avoid <= or >=)",
                        2
                    )
                end
            end
            for i = 1, #sampleIdx - 1 do
                for j = i + 1, #sampleIdx do
                    local a = list[sampleIdx[i]]
                    local b = list[sampleIdx[j]]
                    if a ~= nil and b ~= nil and comp(a, b) and comp(b, a) then
                        error(
                            "Kahlua2 guard: table.sort comparator is not asymmetric "
                                .. "(comp(a, b) and comp(b, a) both true)",
                            2
                        )
                    end
                end
            end
        end
        return origSort(list, comp)
    end

    installed = true
    return Guard
end

return Guard
