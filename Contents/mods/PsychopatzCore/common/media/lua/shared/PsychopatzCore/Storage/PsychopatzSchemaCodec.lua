-- Declarative schema codec with default-value elision (presence bitmasks),
-- strict schemaVersion checks, validate -> prepare -> apply -> commit pipeline,
-- and native inventory/item-record binary integration.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Storage = PsychopatzCore.Storage or {}

local P = require "PsychopatzCore/Storage/PsychopatzBinaryPrimitives"
local InvBin = require "PsychopatzCore/Storage/PsychopatzInventoryBinaryCodec"
local Fields = require "PsychopatzCore/Storage/PsychopatzSchemaFields"

local SchemaCodec = {
    _schemas = {},
    writeItemRecord = InvBin.writeItemRecord,
    readItemRecord = InvBin.readItemRecord,
    writeInventory = InvBin.writeInventory,
    readInventory = InvBin.readInventory,
}

local floor = math.floor

local function isDefaultValue(val, def)
    return val == nil or (def ~= nil and val == def)
end

function SchemaCodec.defineSchema(spec)
    if type(spec) ~= "table" or type(spec.id) ~= "string" or spec.id == "" then
        error("schema_id_required")
    end
    local fields = {}
    for i = 1, #(spec.fields or {}) do
        local entry = {}
        for k, v in pairs(spec.fields[i]) do entry[k] = v end
        if entry.type == "enum" and type(entry.enum) == "table" and not entry.reverseEnum then
            local rev = {}
            for k, code in pairs(entry.enum) do rev[code] = k end
            entry.reverseEnum = rev
        end
        fields[i] = entry
    end
    local schema = {
        id = spec.id,
        schemaVersion = math.max(1, floor(tonumber(spec.schemaVersion) or 1)),
        fields = fields,
        maskWords = math.ceil(#fields / 32),
        validate = spec.validate,
        prepare = spec.prepare,
    }
    SchemaCodec._schemas[schema.id] = schema
    return schema
end

function SchemaCodec.getSchema(id) return SchemaCodec._schemas[id] end

function SchemaCodec.validateRecord(schema, record)
    if type(record) ~= "table" then return false, "record_not_table" end
    for i = 1, #schema.fields do
        local f = schema.fields[i]
        if f.required and record[f.name] == nil then
            return false, "missing_required_field:" .. tostring(f.name)
        end
    end
    if type(schema.validate) == "function" then
        local ok, reason = schema.validate(record)
        if not ok then return false, reason or "custom_validation_failed" end
    end
    return true
end

function SchemaCodec.encodeRecord(schema, record, writer, catalog)
    local ok, err = SchemaCodec.validateRecord(schema, record)
    if not ok then return false, err end
    writer:writeU16(schema.schemaVersion)
    local words = {}
    for w = 1, schema.maskWords do words[w] = 0 end
    for i = 1, #schema.fields do
        local f = schema.fields[i]
        if not isDefaultValue(record[f.name], f.default) then
            local wordIdx = floor((i - 1) / 32) + 1
            words[wordIdx] = words[wordIdx] + (2 ^ ((i - 1) % 32))
        end
    end
    for w = 1, schema.maskWords do writer:writeU32(words[w]) end
    for i = 1, #schema.fields do
        local f = schema.fields[i]
        if not isDefaultValue(record[f.name], f.default) then
            Fields.encode(f, record[f.name], writer, catalog, SchemaCodec.encodeRecord)
        end
    end
    return true
end

function SchemaCodec.decodeRecord(schema, reader, catalog)
    local version = reader:readU16()
    if version ~= schema.schemaVersion then
        return nil, "schema_version_mismatch:" .. tostring(version) .. "~=" .. tostring(schema.schemaVersion)
    end
    local words = {}
    for w = 1, schema.maskWords do words[w] = reader:readU32() end
    local record = {}
    for i = 1, #schema.fields do
        local f = schema.fields[i]
        local wordIdx = floor((i - 1) / 32) + 1
        if P.band32(words[wordIdx], 2 ^ ((i - 1) % 32)) ~= 0 then
            record[f.name] = Fields.decode(f, reader, catalog, SchemaCodec.decodeRecord)
        elseif f.default ~= nil then
            record[f.name] = f.default
        end
    end
    return record
end

function SchemaCodec.runPipeline(schema, rawInput, applyFn, commitFn)
    local valid, err = SchemaCodec.validateRecord(schema, rawInput)
    if not valid then return false, "validate_failed:" .. tostring(err) end
    local prepared = rawInput
    if type(schema.prepare) == "function" then
        local prepOk, prepVal = pcall(schema.prepare, rawInput)
        if not prepOk or type(prepVal) ~= "table" then
            return false, "prepare_failed:" .. tostring(prepVal)
        end
        prepared = prepVal
    end
    if type(applyFn) == "function" then
        local applyOk, applyRes, applyErr = pcall(applyFn, prepared)
        if not applyOk or applyRes == false then
            return false, "apply_failed:" .. tostring(applyErr or applyRes)
        end
    end
    if type(commitFn) == "function" then
        local commitOk, commitRes, commitErr = pcall(commitFn, prepared)
        if not commitOk or commitRes == false then
            return false, "commit_failed:" .. tostring(commitErr or commitRes)
        end
    end
    return true, prepared
end

PsychopatzCore.Storage.SchemaCodec = SchemaCodec
return SchemaCodec
