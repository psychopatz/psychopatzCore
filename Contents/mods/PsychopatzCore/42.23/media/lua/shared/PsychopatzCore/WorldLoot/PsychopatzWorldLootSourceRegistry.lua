-- WorldLoot source adapter registry backed by PC_Registry.
local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.WorldLoot = PsychopatzCore.WorldLoot or {}

local Registry = PsychopatzCore.WorldLoot.SourceRegistry or {
    byType = {}, order = {},
}
PsychopatzCore.WorldLoot.SourceRegistry = Registry

local REQUIRED = {
    "Discover", "IsValid", "ListItems", "CreateStore", "GetLocation",
}

local function validateAdapter(adapter)
    for index = 1, #REQUIRED do
        if type(adapter[REQUIRED[index]]) ~= "function" then
            return false, "adapter_method_required:" .. REQUIRED[index]
        end
    end
    return true
end

local REG = PC_Registry.GetOrCreate("PsychopatzCore.WorldLootSources", {
    onDuplicate = "replace",
    orderBy = "order_asc",
    validate = validateAdapter,
})
Registry.Registry = REG

function Registry.Register(adapter, opts)
    local sourceType = type(adapter) == "table"
        and tostring(adapter.sourceType or "") or ""
    if sourceType == "" then return false, "source_type_required" end
    local ok, res = REG:Register(sourceType, adapter, opts)
    if not ok then return false, res end
    if not Registry.byType[sourceType] then
        Registry.order[#Registry.order + 1] = sourceType
    end
    Registry.byType[sourceType] = adapter
    return true, adapter
end

function Registry.Extend(sourceType, patch, opts)
    return REG:Extend(sourceType, patch, opts)
end

function Registry.Get(sourceType)
    return Registry.byType[tostring(sourceType or "")]
end

function Registry.List(policy)
    local output = {}
    policy = type(policy) == "table" and policy or {}
    for index = 1, #Registry.order do
        local sourceType = Registry.order[index]
        local adapter = Registry.byType[sourceType]
        local policyKey = adapter.policyKey or sourceType
        if policy[policyKey] == true then output[#output + 1] = adapter end
    end
    return output
end

return Registry
