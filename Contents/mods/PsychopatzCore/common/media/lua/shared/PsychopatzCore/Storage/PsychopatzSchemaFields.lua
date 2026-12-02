-- Field-level binary encoders/decoders for PsychopatzSchemaCodec.

local WorldCatalog = require "PsychopatzCore/Storage/PsychopatzWorldCatalog"
local InvBin = require "PsychopatzCore/Storage/PsychopatzInventoryBinaryCodec"

local SchemaFields = {}

function SchemaFields.encode(field, val, writer, catalog, encodeRecordFn)
    local ftype = field.type
    local cat = catalog or WorldCatalog
    if ftype == "bool" then writer:writeBool(val == true)
    elseif ftype == "u8" then writer:writeU8(val)
    elseif ftype == "i8" then writer:writeI8(val)
    elseif ftype == "u16" then writer:writeU16(val)
    elseif ftype == "i16" then writer:writeI16(val)
    elseif ftype == "u32" then writer:writeU32(val)
    elseif ftype == "i32" then writer:writeI32(val)
    elseif ftype == "i64" then writer:writeI64(val)
    elseif ftype == "f32" then writer:writeF32(val)
    elseif ftype == "f64" then writer:writeF64(val)
    elseif ftype == "scaled_i16" then writer:writeScaledI16(val, field.scale)
    elseif ftype == "scaled_u16" then writer:writeScaledU16(val, field.scale)
    elseif ftype == "bitmask" then writer:writeBitmask(val)
    elseif ftype == "enum" then writer:writeEnum(val, field.enum)
    elseif ftype == "string" then
        local s = tostring(val)
        if field.maxLen and #s > field.maxLen then s = string.sub(s, 1, field.maxLen) end
        writer:writeString(s)
    elseif ftype == "interned" then writer:writeInterned(val)
    elseif ftype == "catalog" then
        local id = type(val) == "number" and val or (cat.getId(field.domain, val, true) or 0)
        writer:writeU32(id)
    elseif ftype == "item_record" then InvBin.writeItemRecord(writer, val, cat)
    elseif ftype == "inventory" then InvBin.writeInventory(writer, val, cat)
    elseif ftype == "table" then writer:writeValue(val)
    elseif ftype == "schema" then encodeRecordFn(field.schema, val, writer, cat)
    elseif ftype == "array" then
        local list = type(val) == "table" and val or {}
        local limit = field.maxItems and math.min(#list, field.maxItems) or #list
        writer:writeU16(limit)
        for i = 1, limit do
            SchemaFields.encode(field.itemField, list[i], writer, cat, encodeRecordFn)
        end
    else
        error("unsupported_field_type:" .. tostring(ftype))
    end
end

function SchemaFields.decode(field, reader, catalog, decodeRecordFn)
    local ftype = field.type
    local cat = catalog or WorldCatalog
    if ftype == "bool" then return reader:readBool()
    elseif ftype == "u8" then return reader:readU8()
    elseif ftype == "i8" then return reader:readI8()
    elseif ftype == "u16" then return reader:readU16()
    elseif ftype == "i16" then return reader:readI16()
    elseif ftype == "u32" then return reader:readU32()
    elseif ftype == "i32" then return reader:readI32()
    elseif ftype == "i64" then return reader:readI64()
    elseif ftype == "f32" then return reader:readF32()
    elseif ftype == "f64" then return reader:readF64()
    elseif ftype == "scaled_i16" then return reader:readScaledI16(field.scale)
    elseif ftype == "scaled_u16" then return reader:readScaledU16(field.scale)
    elseif ftype == "bitmask" then return reader:readBitmask()
    elseif ftype == "enum" then return reader:readEnum(field.reverseEnum)
    elseif ftype == "string" then return reader:readString()
    elseif ftype == "interned" then return reader:readInterned()
    elseif ftype == "catalog" then
        local id = reader:readU32()
        return field.returnId and id or cat.getValue(field.domain, id)
    elseif ftype == "item_record" then return InvBin.readItemRecord(reader)
    elseif ftype == "inventory" then return InvBin.readInventory(reader)
    elseif ftype == "table" then return reader:readValue()
    elseif ftype == "schema" then return decodeRecordFn(field.schema, reader, cat)
    elseif ftype == "array" then
        local count = reader:readU16()
        local out = {}
        for i = 1, count do
            out[i] = SchemaFields.decode(field.itemField, reader, cat, decodeRecordFn)
        end
        return out
    end
    error("unsupported_field_type:" .. tostring(ftype))
end

return SchemaFields
