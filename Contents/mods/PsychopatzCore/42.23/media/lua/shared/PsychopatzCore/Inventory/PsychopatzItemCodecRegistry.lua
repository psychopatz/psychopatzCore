-- Item codec registry backed by PC_Registry (lazy priority_desc compile).
local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"
local C = require "PsychopatzCore/Inventory/PsychopatzInventoryConstants"
local Metrics = require "PsychopatzCore/Inventory/PsychopatzInventoryMetrics"

local Registry = { ordered = {}, byId = {}, byName = {} }

local REG = PC_Registry.GetOrCreate("PsychopatzCore.ItemCodecs", {
    onDuplicate = "reject",
    orderBy = "priority_desc",
    validate = function(definition)
        if type(definition.id) ~= "number"
            or type(definition.name) ~= "string"
            or type(definition.matches) ~= "function"
            or type(definition.encode) ~= "function"
            or type(definition.decode) ~= "function"
        then
            return false, "invalid_codec"
        end
        return true
    end,
})
Registry.Registry = REG

function Registry.register(definition, opts)
    if type(definition) ~= "table" or type(definition.id) ~= "number"
        or type(definition.name) ~= "string" or type(definition.matches) ~= "function"
        or type(definition.encode) ~= "function" or type(definition.decode) ~= "function"
    then
        return false, "invalid_codec"
    end
    if Registry.byId[definition.id] or Registry.byName[definition.name] then
        return false, "duplicate_codec"
    end
    local ok, err = REG:Register(definition.name, definition, opts)
    if not ok then return false, err end
    Registry.byId[definition.id] = definition
    Registry.byName[definition.name] = definition
    Registry.ordered = REG:List()
    return true
end

function Registry.resolve(item)
    local ordered = REG:List()
    Registry.ordered = ordered
    for i = 1, #ordered do
        local codec = ordered[i]
        local ok, matches = pcall(codec.matches, item)
        if ok and matches then
            if codec.id == C.CODEC_FALLBACK then Metrics.increment("codecFallbackCount") end
            return codec
        end
    end
    return Registry.byId[C.CODEC_FALLBACK]
end

function Registry.get(id)
    return Registry.byId[math.floor(tonumber(id) or C.CODEC_FALLBACK)]
        or Registry.byId[C.CODEC_FALLBACK]
end

PsychopatzCore.Inventory.ItemCodecRegistry = Registry
return Registry
