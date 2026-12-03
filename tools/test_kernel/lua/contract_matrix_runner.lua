-- Declarative API & load-order contract matrix runner (Tier 0).
-- Replaces repetitive per-module `*_presence_boundary_smoke.lua` files with
-- one fast, data-driven check preserving exact require-order and symbol checks.

local ContractMatrix = {}

local function resolveNamespace(dotPath)
    local current = _G
    for seg in tostring(dotPath):gmatch("[^%.]+") do
        if type(current) ~= "table" then return nil end
        current = current[seg]
    end
    return current
end

function ContractMatrix.CheckEntry(T, entry)
    local id = entry.id or entry.entryFile or "contract"
    local source = T.read(entry.mod, entry.layer or "shared", entry.entryFile)

    -- 1. Check ordered require statements if specified.
    if entry.providers and #entry.providers > 0 then
        local previous = 0
        local prefix = entry.providerPrefix or ""
        for i = 1, #entry.providers do
            local provider = entry.providers[i]
            local needleDouble = 'require "' .. prefix .. provider .. '"'
            local needleSingle = "require '" .. prefix .. provider .. "'"
            local needleParen = 'require("' .. prefix .. provider .. '")'
            local pos = source:find(needleDouble, 1, true)
                or source:find(needleSingle, 1, true)
                or source:find(needleParen, 1, true)
            T.truthy(pos, id .. ": missing require for " .. prefix .. provider)
            if entry.ordered ~= false then
                T.truthy(pos > previous, id .. ": out-of-order require for " .. prefix .. provider)
                previous = pos
            end
        end
    end

    -- 2. Optionally load entry module and assert exported functions/sub-namespaces.
    if entry.load ~= false then
        if type(entry.setup) == "function" then
            entry.setup(T)
        end
        T.load(entry.mod, entry.layer or "shared", entry.entryFile)

        if entry.namespace then
            local ns = resolveNamespace(entry.namespace)
            T.truthy(type(ns) == "table", id .. ": missing namespace " .. entry.namespace)

            for i = 1, #(entry.functions or {}) do
                local fnName = entry.functions[i]
                T.equal(
                    type(ns[fnName]),
                    "function",
                    id .. ": missing exported function " .. entry.namespace .. "." .. fnName
                )
            end

            for i = 1, #(entry.tables or {}) do
                local tblName = entry.tables[i]
                T.equal(
                    type(ns[tblName]),
                    "table",
                    id .. ": missing exported sub-table " .. entry.namespace .. "." .. tblName
                )
            end
        end
    end
end

function ContractMatrix.Run(T, suiteName, contracts)
    T.suite(suiteName or "api_boundaries", function()
        for i = 1, #contracts do
            local entry = contracts[i]
            local id = entry.id or entry.entryFile or ("entry_" .. tostring(i))
            T.test(id, function()
                ContractMatrix.CheckEntry(T, entry)
            end)
        end
    end)
    return T.finish(suiteName or "api_boundaries")
end

return ContractMatrix
