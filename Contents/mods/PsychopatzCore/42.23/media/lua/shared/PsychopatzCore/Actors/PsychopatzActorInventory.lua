local Inventory = require "PsychopatzCore/Inventory/PsychopatzInventory"
local C = Inventory.Constants
local ItemRecord = Inventory.ItemRecord
local Types = Inventory.ItemTypeRegistry
local ItemUtil = require "PsychopatzCore/Inventory/PsychopatzInventoryUtil"

local ActorInventory = {}
local Internal = {}
local Ledger = {}
Ledger.__index = Ledger

ActorInventory.SCHEMA_VERSION = 1
ActorInventory.METADATA_SCHEMA = 2
ActorInventory.DEFAULT_STARTER_VERSION = 1

local DEFAULT_STARTERS = {
    {
        fullType = "Base.Tshirt_DefaultTEXTURE_TINT",
        quantity = 1,
        wornSlot = "Tshirt",
    },
    {
        fullType = "Base.Trousers_Denim",
        quantity = 1,
        wornSlot = "Pants",
    },
    {
        fullType = "Base.Shoes_Random",
        quantity = 1,
        wornSlot = "Shoes",
    },
}

local function clone(value)
    return ItemUtil.copy(value)
end

local function cloneRecord(record)
    return ItemRecord.clone(record)
end

local function cloneEntry(entry)
    local output = {}
    for key, value in pairs(entry or {}) do
        if key == "record" then output[key] = cloneRecord(value)
        else output[key] = clone(value) end
    end
    return output
end

local function text(value, fallback)
    if type(value) ~= "string" or value == "" then return fallback end
    return value
end

local function normalizeMode(mode)
    mode = tostring(mode or "FULL")
    if mode == "SEED_ONLY" or mode == "BASELINE_DELTA" or mode == "FULL" then
        return mode
    end
    return nil
end

local function defaultStarters()
    return clone(DEFAULT_STARTERS)
end

local function hasTableEntries(tbl)
    if type(tbl) ~= "table" then return false end
    for _ in pairs(tbl) do return true end
    return false
end

local function makeVirtualRecord(spec)
    local fullType = text(spec.fullType, text(spec.type, nil))
    if not fullType then return nil, "full_type_required" end
    local typeId = Types.getId(fullType, true)
    if not typeId then return nil, "item_type_unavailable" end
    local flags = tonumber(spec.flags)
    local state = type(spec.state) == "table" and clone(spec.state) or nil
    local codecId = tonumber(spec.codecId) or C.CODEC_GENERIC
    if flags == nil and state == nil then
        flags = 0
        state = {}
        if tonumber(spec.cond) ~= nil then
            flags = flags + C.FLAG_CONDITION
            state[#state + 1] = tonumber(spec.cond)
        end
        if tonumber(spec.uses) ~= nil then
            flags = flags + C.FLAG_USED_DELTA
            state[#state + 1] = tonumber(spec.uses)
        end
        if spec.fav == true then
            flags = flags + C.FLAG_FAVORITE
        end
        if text(spec.customName, nil) ~= nil then
            flags = flags + C.FLAG_CUSTOM_NAME
            state[#state + 1] = tostring(spec.customName)
        end
        if hasTableEntries(spec.itemState) then
            flags = flags + C.FLAG_MOD_DATA
            state[#state + 1] = clone(spec.itemState)
        end
        if tonumber(spec.ammoCount) ~= nil then
            flags = flags + C.FLAG_AMMO
            state[#state + 1] = { math.max(0, math.floor(tonumber(spec.ammoCount))), nil, nil }
            if codecId == C.CODEC_GENERIC then codecId = C.CODEC_WEAPON end
        end
    end
    return ItemRecord.new(typeId, spec.quantity or spec.stack or 1, flags or 0,
        codecId, state or {},
        spec.unitWeight or 0, spec.stackDiscriminator)
end

local function normalizeRecord(spec)
    local record
    local reason
    if type(spec.record) == "table" then
        record = cloneRecord(spec.record)
    elseif spec.item ~= nil then
        record, reason = Inventory.encodeItem(spec.item, spec.quantity)
    else
        record, reason = makeVirtualRecord(spec)
    end
    if not record then return nil, reason or "item_record_required" end
    local valid
    valid, reason = ItemRecord.validate(record)
    if not valid then return nil, reason end
    return record
end

local function entryDefinition(entry)
    local def = {
        itemId = entry.itemId,
        fullType = entry.fullType,
        quantity = entry.record[C.QUANTITY],
        unitWeight = entry.record[C.UNIT_WEIGHT],
        containerId = entry.containerId,
        wornSlot = entry.wornSlot,
        equippedSlot = entry.equippedSlot,
        attachedSlot = entry.attachedSlot,
    }
    local flags = tonumber(entry.record[C.FLAGS]) or 0
    if flags ~= 0 then
        def.flags = flags
        def.codecId = entry.record[C.CODEC_ID]
        def.state = clone(entry.record[C.STATE] or {})
    end
    if hasTableEntries(entry.metadata) then
        def.metadata = clone(entry.metadata)
    end
    return def
end

local function containsID(items, itemId)
    for index = 1, #items do
        if items[index].itemId == itemId then return true end
    end
    return false
end

Internal.ActorInventory = ActorInventory
Internal.Ledger = Ledger
Internal.clone = clone
Internal.cloneRecord = cloneRecord
Internal.cloneEntry = cloneEntry
Internal.text = text
Internal.normalizeMode = normalizeMode
Internal.normalizeRecord = normalizeRecord
Internal.containsID = containsID

do local _m = require "PsychopatzCore/Actors/PsychopatzActorInventory_Ledger"; _m(ActorInventory, Internal) end
do local _m = require "PsychopatzCore/Actors/PsychopatzActorInventory_Codec"; _m(ActorInventory, Internal) end

function ActorInventory.new(options)
    options = type(options) == "table" and options or {}
    local ownerActorId = text(options.actorId, nil)
    if not ownerActorId then return nil, "actor_id_required" end
    local seed = options.seed
    if type(seed) ~= "string" and type(seed) ~= "number" then seed = ownerActorId end
    local starterVersion = tonumber(options.starterVersion)
        or ActorInventory.DEFAULT_STARTER_VERSION
    local usesDefaultStarters = options.starterItems == nil
    local self = setmetatable({
        schemaVersion = ActorInventory.SCHEMA_VERSION,
        metadataSchema = ActorInventory.METADATA_SCHEMA,
        ownerActorId = ownerActorId,
        seed = seed,
        starterVersion = starterVersion,
        baselineKind = usesDefaultStarters and "default" or "explicit",
        revision = 0,
        nextItemOrdinal = 1,
        items = {},
        baselineItems = {},
        baselineDefinitions = {},
        deltas = {},
        equipment = { worn = {}, equipped = {}, attached = {} },
    }, Ledger)

    local starters = options.starterItems
    if starters == nil then starters = defaultStarters() end
    if type(starters) ~= "table" then return nil, "starter_items_required" end
    for index = 1, #starters do
        local starter = clone(starters[index])
        if not starter.itemId then
            starter.itemId = ownerActorId .. ":starter:" .. tostring(index)
        end
        local entry, reason = self:_add(starter, false)
        if not entry then return nil, reason end
        self.baselineDefinitions[#self.baselineDefinitions + 1] = entryDefinition(entry)
        if entry.wornSlot then self.equipment.worn[entry.wornSlot] = entry.itemId end
        if entry.equippedSlot then self.equipment.equipped[entry.equippedSlot] = entry.itemId end
        if entry.attachedSlot then self.equipment.attached[entry.attachedSlot] = entry.itemId end
    end
    self.baselineItems = self:List()
    self.revision = 1
    return self
end

function ActorInventory.CreateForActor(actorId, seed, options)
    options = clone(options or {})
    options.actorId = actorId
    options.seed = seed
    return ActorInventory.new(options)
end

ActorInventory.Ledger = Ledger
ActorInventory.DefaultStarters = defaultStarters
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ActorInventory = ActorInventory
return ActorInventory
