-- Native binary serializer for PsychopatzItemRecord and PsychopatzVirtualInventory,
-- wired directly to PsychopatzItemCodecRegistry, PsychopatzInventorySerializer,
-- and WorldCatalog (ITEMS domain).

local WorldCatalog = require "PsychopatzCore/Storage/PsychopatzWorldCatalog"
local InvC = require "PsychopatzCore/Inventory/PsychopatzInventoryConstants"
local ItemCodecs = require "PsychopatzCore/Inventory/PsychopatzItemCodecRegistry"
local ItemRecord = require "PsychopatzCore/Inventory/PsychopatzItemRecord"
local InvSerializer = require "PsychopatzCore/Inventory/PsychopatzInventorySerializer"

local InventoryBinaryCodec = {}

local floor = math.floor

function InventoryBinaryCodec.writeItemRecord(writer, rec, catalog)
    local cat = catalog or WorldCatalog
    local typeId = floor(tonumber(rec[InvC.TYPE_ID]) or 0)
    if typeId <= 0 and type(rec.fullType) == "string" then
        typeId = cat.getId(cat.DOMAINS.ITEMS, rec.fullType, true) or 0
    end
    local codecId = floor(tonumber(rec[InvC.CODEC_ID]) or InvC.CODEC_FALLBACK)
    if not ItemCodecs.byId[codecId] then
        codecId = InvC.CODEC_FALLBACK
    end
    writer:writeU32(typeId)
    writer:writeU32(math.max(1, floor(tonumber(rec[InvC.QUANTITY]) or 1)))
    writer:writeU16(math.max(0, floor(tonumber(rec[InvC.FLAGS]) or 0)))
    writer:writeU8(codecId)
    writer:writeF32(tonumber(rec[InvC.UNIT_WEIGHT]) or 0)

    local state = rec[InvC.STATE]
    local hasState = false
    if type(state) == "table" then
        for _, _ in pairs(state) do
            hasState = true
            break
        end
    end
    writer:writeBool(hasState)
    if hasState then
        writer:writeValue(state)
    end
    local disc = rec[InvC.STACK_DISCRIMINATOR]
    writer:writeBool(disc ~= nil)
    if disc ~= nil then
        writer:writeValue(disc)
    end
end

function InventoryBinaryCodec.readItemRecord(reader)
    local typeId = reader:readU32()
    local quantity = reader:readU32()
    local flags = reader:readU16()
    local codecId = reader:readU8()
    local unitWeight = reader:readF32()
    local hasState = reader:readBool()
    local state = hasState and reader:readValue() or {}
    local hasDisc = reader:readBool()
    local disc = hasDisc and reader:readValue() or nil
    return ItemRecord.new(typeId, quantity, flags, codecId, state, unitWeight, disc)
end

function InventoryBinaryCodec.writeInventory(writer, inv, catalog)
    local payload = inv
    if type(inv) == "table" and type(inv.records) == "table" and payload[1] == nil then
        local encoded, err = InvSerializer.serialize(inv)
        if not encoded then error("inventory_serialize_failed:" .. tostring(err)) end
        payload = encoded
    end
    local records = payload[5] or {}
    writer:writeU8(floor(tonumber(payload[1]) or InvC.VIRTUAL_SCHEMA))
    writer:writeU8(floor(tonumber(payload[2]) or InvC.RECORD_SCHEMA))
    writer:writeU32(math.max(0, floor(tonumber(payload[3]) or 0)))
    local hasMaxWeight = payload[4] ~= nil
    writer:writeBool(hasMaxWeight)
    if hasMaxWeight then writer:writeF32(payload[4]) end
    writer:writeU16(#records)
    for i = 1, #records do
        InventoryBinaryCodec.writeItemRecord(writer, records[i], catalog)
    end
end

function InventoryBinaryCodec.readInventory(reader)
    local vSchema = reader:readU8()
    local rSchema = reader:readU8()
    local revision = reader:readU32()
    local hasMaxWeight = reader:readBool()
    local maxWeight = hasMaxWeight and reader:readF32() or nil
    local count = reader:readU16()
    local records = {}
    for i = 1, count do
        records[i] = InventoryBinaryCodec.readItemRecord(reader)
    end
    return { vSchema, rSchema, revision, maxWeight, records }
end

return InventoryBinaryCodec
