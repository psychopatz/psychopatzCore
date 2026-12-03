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

    -- Enforce explicit comparator on table.sort (Kahlua2 quicksort_nocomp stack hazard).
    table.sort = function(list, comp)
        if strictSort and type(comp) ~= "function" then
            error(
                "Kahlua2 guard: bare table.sort(t) without comparator is forbidden; "
                    .. "use PC_Util.sort / PNC.Core.Sort or pass an explicit comparator",
                2
            )
        end
        return origSort(list, comp)
    end

    installed = true
    return Guard
end

return Guard
