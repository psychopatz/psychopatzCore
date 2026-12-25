-- Ledger CRUD, container, equipment state, and validation methods for PsychopatzActorInventory.
local Inventory = require "PsychopatzCore/Inventory/PsychopatzInventory"
local C = Inventory.Constants
local ItemRecord = Inventory.ItemRecord
local Types = Inventory.ItemTypeRegistry
local PCUtil = require "PsychopatzCore/Collections/PC_Util"

return function(_, Internal)
    local Ledger = Internal.Ledger
    local ActorInventory = Internal.ActorInventory
    local clone = Internal.clone
    local cloneRecord = Internal.cloneRecord
    local cloneEntry = Internal.cloneEntry
    local text = Internal.text
    local normalizeRecord = Internal.normalizeRecord
    local containsID = Internal.containsID

    local function compareEntriesByItemId(left, right)
        return left.itemId < right.itemId
    end

    function Ledger:_find(itemId)
        for index = 1, #self.items do
            if self.items[index].itemId == itemId then return index, self.items[index] end
        end
        return nil, nil
    end

    function Ledger:_appendDelta(delta)
        self.deltas[#self.deltas + 1] = clone(delta)
    end

    function Ledger:_add(spec, trackDelta)
        spec = type(spec) == "table" and spec or {}
        local record, reason = normalizeRecord(spec)
        if not record then return nil, reason end
        local itemId = text(spec.itemId, nil)
        if not itemId then
            itemId = self.ownerActorId .. ":item:" .. tostring(self.nextItemOrdinal)
        end
        if containsID(self.items, itemId) then return nil, "duplicate_item_id" end
        self.nextItemOrdinal = self.nextItemOrdinal + 1
        local fullType = text(spec.fullType, Types.getFullType(record[C.TYPE_ID]))
        if not fullType then return nil, "full_type_required" end
        local metadata = clone(spec.metadata or {})
        local pncMeta = type(metadata.pnc) == "table" and metadata.pnc or nil
        local templateKey = text(spec.key, text(spec.templateKey, nil))
        local prefContainer = text(spec.preferredContainer, nil)
        if templateKey or prefContainer then
            pncMeta = pncMeta or {}
            if templateKey and pncMeta.templateKey == nil then
                pncMeta.templateKey = templateKey
            end
            if prefContainer and pncMeta.preferredContainer == nil then
                pncMeta.preferredContainer = prefContainer
            end
            metadata.pnc = pncMeta
        end
        local entry = {
            itemId = itemId,
            fullType = fullType,
            record = record,
            containerId = text(spec.containerId, nil),
            wornSlot = text(spec.wornSlot, nil),
            equippedSlot = text(spec.equippedSlot, text(spec.equipSlot, nil)),
            attachedSlot = text(spec.attachedSlot, nil),
            metadata = metadata,
        }
        self.items[#self.items + 1] = entry
        if trackDelta then self:_appendDelta({ op = "upsert", item = entry }) end
        return cloneEntry(entry)
    end

    function Ledger:List()
        local output = {}
        for index = 1, #self.items do output[index] = cloneEntry(self.items[index]) end
        PCUtil.sort(output, compareEntriesByItemId)
        return output
    end

    function Ledger:Get(itemId)
        local _, entry = self:_find(itemId)
        if not entry then return nil, "item_not_found" end
        return cloneEntry(entry)
    end

    function Ledger:Count()
        return #self.items
    end

    function Ledger:Add(spec)
        local entry, reason = self:_add(spec, true)
        if not entry then return nil, reason end
        self.revision = self.revision + 1
        return entry
    end

    function Ledger:Update(itemId, patch)
        local index, entry = self:_find(itemId)
        if not entry then return nil, "item_not_found" end
        if type(patch) ~= "table" then return nil, "patch_required" end
        local nextEntry = cloneEntry(entry)
        if patch.record then
            local valid, reason = ItemRecord.validate(patch.record)
            if not valid then return nil, reason end
            nextEntry.record = cloneRecord(patch.record)
        end
        for _, key in ipairs({ "fullType", "containerId", "wornSlot",
            "equippedSlot", "attachedSlot", "metadata" }) do
            if patch[key] ~= nil then nextEntry[key] = clone(patch[key]) end
        end
        if nextEntry.fullType == "" or type(nextEntry.fullType) ~= "string" then
            return nil, "full_type_required"
        end
        self.items[index] = nextEntry
        self:_appendDelta({ op = "upsert", item = nextEntry })
        self.revision = self.revision + 1
        return cloneEntry(nextEntry)
    end

    function Ledger:ReplaceItemType(itemId, fullType)
        local index, entry = self:_find(itemId)
        if not entry then return nil, "item_not_found" end
        fullType = text(fullType, nil)
        if not fullType then return nil, "full_type_required" end
        local typeId = Types.getId(fullType, true)
        if not typeId then return nil, "item_type_unavailable" end

        local nextEntry = cloneEntry(entry)
        nextEntry.fullType = fullType
        nextEntry.record[C.TYPE_ID] = typeId
        self.items[index] = nextEntry
        self:_appendDelta({ op = "upsert", item = nextEntry })
        self.revision = self.revision + 1
        return cloneEntry(nextEntry)
    end

    function Ledger:Remove(itemId)
        local index = self:_find(itemId)
        if not index then return nil, "item_not_found" end
        for _, category in ipairs({ "worn", "equipped", "attached" }) do
            for slot, currentID in pairs(self.equipment[category]) do
                if currentID == itemId then self.equipment[category][slot] = nil end
            end
        end
        table.remove(self.items, index)
        self:_appendDelta({ op = "remove", itemId = itemId })
        self.revision = self.revision + 1
        return true
    end

    function Ledger:SetContainer(itemId, containerId)
        local index, entry = self:_find(itemId)
        if not entry then return nil, "item_not_found" end
        if containerId ~= nil and not self:_find(containerId) then
            return nil, "container_not_found"
        end
        local nextEntry = cloneEntry(entry)
        nextEntry.containerId = text(containerId, nil)
        self.items[index] = nextEntry
        self:_appendDelta({ op = "upsert", item = nextEntry })
        self.revision = self.revision + 1
        return cloneEntry(nextEntry)
    end

    function Ledger:SetEquipment(itemId, slot, category)
        category = category or "worn"
        if not self.equipment[category] then return nil, "equipment_category_invalid" end
        slot = text(slot, nil)
        if not slot then return nil, "equipment_slot_required" end
        local _, entry = self:_find(itemId)
        if not entry then return nil, "item_not_found" end
        local previous = self.equipment[category][slot]
        if previous and previous ~= itemId then
            local _, previousEntry = self:_find(previous)
            if previousEntry then
                if category == "worn" then previousEntry.wornSlot = nil end
                if category == "equipped" then previousEntry.equippedSlot = nil end
                if category == "attached" then previousEntry.attachedSlot = nil end
            end
        end
        for oldSlot, currentID in pairs(self.equipment[category]) do
            if currentID == itemId then self.equipment[category][oldSlot] = nil end
        end
        self.equipment[category][slot] = itemId
        if category == "worn" then entry.wornSlot = slot end
        if category == "equipped" then entry.equippedSlot = slot end
        if category == "attached" then entry.attachedSlot = slot end
        self:_appendDelta({ op = "upsert", item = entry })
        self:_appendDelta({ op = "equipment", equipment = self.equipment })
        self.revision = self.revision + 1
        return cloneEntry(entry)
    end

    local function applyEquipmentState(self, state)
        state = type(state) == "table" and state or {}
        local nextState = { worn = {}, equipped = {}, attached = {} }
        local byID = {}
        for index = 1, #self.items do
            local entry = self.items[index]
            byID[entry.itemId] = entry
            entry.wornSlot = nil
            entry.equippedSlot = nil
            entry.attachedSlot = nil
        end
        for _, category in ipairs({ "worn", "equipped", "attached" }) do
            for slot, itemId in pairs(state[category] or {}) do
                slot = text(slot, nil)
                itemId = text(itemId, nil)
                local entry = itemId and byID[itemId] or nil
                if not slot or not entry then
                    return nil, "equipment_reference_invalid"
                end
                nextState[category][slot] = itemId
                if category == "worn" then entry.wornSlot = slot end
                if category == "equipped" then entry.equippedSlot = slot end
                if category == "attached" then entry.attachedSlot = slot end
            end
        end
        self.equipment = nextState
        return true
    end

    Internal.applyEquipmentState = applyEquipmentState

    function Ledger:SetEquipmentState(state)
        local applied, reason = applyEquipmentState(self, state)
        if not applied then return nil, reason end
        self:_appendDelta({ op = "equipment", equipment = self.equipment })
        self.revision = self.revision + 1
        return true
    end

    function Ledger:Validate()
        if tonumber(self.schemaVersion) ~= ActorInventory.SCHEMA_VERSION
            or tonumber(self.metadataSchema) ~= ActorInventory.METADATA_SCHEMA
        then return false, "inventory_schema_mismatch" end
        if text(self.ownerActorId, nil) == nil
            or (type(self.seed) ~= "string" and type(self.seed) ~= "number")
        then
            return false, "inventory_identity_required"
        end
        local seen = {}
        for index = 1, #self.items do
            local entry = self.items[index]
            if type(entry) ~= "table" or text(entry.itemId, nil) == nil
                or seen[entry.itemId] or type(entry.fullType) ~= "string"
            then return false, "item_identity_invalid" end
            seen[entry.itemId] = true
            local valid, reason = ItemRecord.validate(entry.record)
            if not valid then return false, reason end
            if entry.containerId and not seen[entry.containerId] then
                local _, container = self:_find(entry.containerId)
                if not container then return false, "container_not_found" end
            end
        end
        for _, category in ipairs({ "worn", "equipped", "attached" }) do
            for slot, itemId in pairs(self.equipment[category] or {}) do
                if text(slot, nil) == nil or not seen[itemId] then
                    return false, "equipment_reference_invalid"
                end
            end
        end
        return true
    end
end
