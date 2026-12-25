-- Payload encoding, decoding, baseline reconstruction, and compaction for PsychopatzActorInventory.
local Inventory = require "PsychopatzCore/Inventory/PsychopatzInventory"
local C = Inventory.Constants
local ItemRecord = Inventory.ItemRecord

return function(ActorInventory, Internal)
    local Ledger = Internal.Ledger
    local clone = Internal.clone
    local cloneEntry = Internal.cloneEntry
    local normalizeMode = Internal.normalizeMode
    local applyEquipmentState = Internal.applyEquipmentState

    local function sameValue(left, right, seen)
        if type(left) ~= type(right) then return false end
        if type(left) ~= "table" then return left == right end
        seen = seen or {}
        if seen[left] == right then return true end
        seen[left] = right
        for key, value in pairs(left) do
            if not sameValue(value, right[key], seen) then return false end
        end
        for key in pairs(right) do
            if left[key] == nil then return false end
        end
        return true
    end

    local function equipmentFromItems(items)
        local equipment = { worn = {}, equipped = {}, attached = {} }
        for index = 1, #(items or {}) do
            local entry = items[index]
            if entry.wornSlot then equipment.worn[entry.wornSlot] = entry.itemId end
            if entry.equippedSlot then equipment.equipped[entry.equippedSlot] = entry.itemId end
            if entry.attachedSlot then equipment.attached[entry.attachedSlot] = entry.itemId end
        end
        return equipment
    end

    local function refreshNextOrdinal(self)
        local prefix = tostring(self.ownerActorId) .. ":item:"
        local maximum = 0
        for index = 1, #self.items do
            local itemId = tostring(self.items[index].itemId or "")
            if string.sub(itemId, 1, #prefix) == prefix then
                local ordinal = tonumber(string.sub(itemId, #prefix + 1))
                if ordinal and ordinal > maximum then maximum = ordinal end
            end
        end
        self.nextItemOrdinal = math.max(self.nextItemOrdinal or 1, maximum + 1)
    end

    function Ledger:_seedCompatible()
        if not sameValue(self:List(), self.baselineItems or {}) then return false end
        if not sameValue(self.equipment or {}, equipmentFromItems(self.baselineItems or {})) then
            return false
        end
        if self.baselineKind == "default" then
            for index = 1, #(self.baselineItems or {}) do
                local entry = self.baselineItems[index]
                if tonumber(entry.record[C.FLAGS]) ~= 0
                    or #(entry.record[C.STATE] or {}) > 0
                then return false end
            end
        end
        return true
    end

    function Ledger:ToPayload(mode)
        mode = normalizeMode(mode)
        if not mode then return nil, "inventory_mode_invalid" end
        local valid, reason = self:Validate()
        if not valid then return nil, reason end
        if mode == "SEED_ONLY" and not self:_seedCompatible() then
            return nil, "seed_only_not_compatible"
        end
        local payload = {
            schema = "PsychopatzCore.NPC.Inventory",
            schemaVersion = self.schemaVersion,
            metadataSchema = self.metadataSchema,
            ownerActorId = self.ownerActorId,
            seed = self.seed,
            starterVersion = self.starterVersion,
            mode = mode,
            revision = self.revision,
            equipment = clone(self.equipment),
        }
        if mode == "SEED_ONLY" then
            if self.baselineKind == "default"
                and tonumber(self.starterVersion) == ActorInventory.DEFAULT_STARTER_VERSION
            then
                payload.baseline = { kind = "default" }
            else
                payload.baseline = { kind = "explicit", definitions = clone(self.baselineDefinitions) }
            end
        elseif mode == "BASELINE_DELTA" then
            payload.baseline = {
                kind = self.baselineKind,
                items = clone(self.baselineItems),
                definitions = clone(self.baselineDefinitions),
            }
            payload.deltas = clone(self.deltas)
        else
            payload.items = self:List()
            payload.baseline = { definitions = clone(self.baselineDefinitions) }
        end
        return payload
    end

    local function loadItems(self, items)
        self.items = {}
        self.nextItemOrdinal = 1
        for index = 1, #(items or {}) do
            local entry = cloneEntry(items[index])
            local valid, reason = ItemRecord.validate(entry.record)
            if not valid then return false, reason end
            if not entry.itemId or self:_find(entry.itemId) then return false, "duplicate_item_id" end
            self.items[#self.items + 1] = entry
            self.nextItemOrdinal = self.nextItemOrdinal + 1
        end
        return true
    end

    local function applyDelta(self, delta)
        if type(delta) ~= "table" then return false, "delta_invalid" end
        if delta.op == "upsert" then
            local item = delta.item
            local index = item and self:_find(item.itemId)
            if index then self.items[index] = cloneEntry(item)
            else self.items[#self.items + 1] = cloneEntry(item) end
            return true
        end
        if delta.op == "remove" then
            local index = self:_find(delta.itemId)
            if index then table.remove(self.items, index) end
            return true
        end
        if delta.op == "equipment" then
            self.equipment = clone(delta.equipment or {})
            return true
        end
        return false, "delta_operation_invalid"
    end

    function ActorInventory.Decode(payload)
        if type(payload) ~= "table"
            or payload.schema ~= "PsychopatzCore.NPC.Inventory"
            or tonumber(payload.schemaVersion) ~= ActorInventory.SCHEMA_VERSION
            or tonumber(payload.metadataSchema) ~= ActorInventory.METADATA_SCHEMA
        then return nil, "inventory_schema_mismatch" end
        local mode = normalizeMode(payload.mode)
        if not mode then return nil, "inventory_mode_invalid" end
        local baseline = type(payload.baseline) == "table" and payload.baseline or {}
        local seedUsesDefault = mode == "SEED_ONLY"
            and baseline.kind == "default"
            and baseline.definitions == nil
        local options = {
            actorId = payload.ownerActorId,
            seed = payload.seed,
            starterVersion = payload.starterVersion,
        }
        if mode == "SEED_ONLY" then
            if not seedUsesDefault then options.starterItems = baseline.definitions or {} end
        else
            options.starterItems = {}
        end
        local self, reason = ActorInventory.new(options)
        if not self then return nil, reason end
        if baseline.kind == "default" or baseline.kind == "explicit" then
            self.baselineKind = baseline.kind
        end
        if not seedUsesDefault then
            self.baselineDefinitions = clone(baseline.definitions or self.baselineDefinitions or {})
        end
        if mode == "SEED_ONLY" then
            if not seedUsesDefault and #self.items ~= #(baseline.definitions or {}) then
                return nil, "seed_baseline_mismatch"
            end
        elseif mode == "BASELINE_DELTA" then
            local ok
            self.baselineItems = clone(baseline.items or {})
            self.deltas = clone(payload.deltas or {})
            ok, reason = loadItems(self, self.baselineItems)
            if not ok then return nil, reason end
            for index = 1, #self.deltas do
                ok, reason = applyDelta(self, self.deltas[index])
                if not ok then return nil, reason end
            end
            refreshNextOrdinal(self)
        else
            local ok
            ok, reason = loadItems(self, payload.items)
            if not ok then return nil, reason end
            refreshNextOrdinal(self)
        end
        -- Equipment deltas can change slots without upserting the affected items.
        local applied
        applied, reason = applyEquipmentState(self, payload.equipment or self.equipment)
        if not applied then return nil, reason end
        self.revision = tonumber(payload.revision) or 0
        local valid
        valid, reason = self:Validate()
        if not valid then return nil, reason end
        return self
    end

    function ActorInventory.ValidatePayload(payload)
        local ledger, reason = ActorInventory.Decode(payload)
        if not ledger then return false, reason end
        return ledger:Validate()
    end

    local function baselineEquivalent(payload, ledger)
        if type(payload) ~= "table" or not ledger then return false end
        return sameValue(payload.items or {}, ledger:List())
            and sameValue(payload.equipment or {}, ledger.equipment or {})
    end

    function ActorInventory.CreateBaselineFromPayload(payload)
        local valid, reason = ActorInventory.ValidatePayload(payload)
        if not valid then return nil, reason end
        local mode = normalizeMode(payload.mode)
        if mode == "FULL" then return nil, "full_baseline_not_proven" end
        if mode == "SEED_ONLY" then
            local ledger
            ledger, reason = ActorInventory.Decode(payload)
            if not ledger then return nil, reason end
            ledger.deltas = {}
            ledger.revision = 1
            return ledger
        end
        local baseline = type(payload.baseline) == "table" and payload.baseline or {}
        if type(baseline.items) ~= "table" then return nil, "delta_baseline_missing" end
        local ledger
        ledger, reason = ActorInventory.new({
            actorId = payload.ownerActorId,
            seed = payload.seed,
            starterVersion = payload.starterVersion,
            starterItems = {},
        })
        if not ledger then return nil, reason end
        ledger.baselineKind = baseline.kind == "default" and "default" or "explicit"
        ledger.baselineDefinitions = clone(baseline.definitions or {})
        ledger.baselineItems = clone(baseline.items)
        local ok
        ok, reason = loadItems(ledger, ledger.baselineItems)
        if not ok then return nil, reason end
        ledger.equipment = equipmentFromItems(ledger.baselineItems)
        ledger.deltas = {}
        ledger.revision = 1
        refreshNextOrdinal(ledger)
        ok, reason = ledger:Validate()
        if not ok then return nil, reason end
        return ledger
    end

    function ActorInventory.ToSmallestPayload(ledger)
        if getmetatable(ledger) ~= Ledger then return nil, "inventory_ledger_required" end
        local payload, reason = ledger:ToPayload("SEED_ONLY")
        if payload then return payload, "SEED_ONLY" end
        if reason ~= "seed_only_not_compatible" then return nil, reason end
        payload, reason = ledger:ToPayload("BASELINE_DELTA")
        if payload then return payload, "BASELINE_DELTA" end
        payload, reason = ledger:ToPayload("FULL")
        if payload then return payload, "FULL" end
        return nil, reason
    end

    function ActorInventory.CompactPayload(payload)
        local valid, reason = ActorInventory.ValidatePayload(payload)
        if not valid then return nil, reason end
        local mode = normalizeMode(payload.mode)
        if mode ~= "FULL" then
            return clone(payload), mode == "SEED_ONLY" and "already_seed_only" or "already_delta"
        end
        if tonumber(payload.starterVersion) == ActorInventory.DEFAULT_STARTER_VERSION then
            local baseline = ActorInventory.new({
                actorId = payload.ownerActorId,
                seed = payload.seed,
                starterVersion = payload.starterVersion,
            })
            if baseline and baselineEquivalent(payload, baseline) then
                local compact, compactReason = baseline:ToPayload("SEED_ONLY")
                if compact then return compact, "compacted_default_seed" end
                return nil, compactReason
            end
        end
        local definitions = payload.baseline and payload.baseline.definitions or nil
        if type(definitions) == "table" and #definitions > 0 then
            local baseline, baselineReason = ActorInventory.new({
                actorId = payload.ownerActorId,
                seed = payload.seed,
                starterVersion = payload.starterVersion,
                starterItems = definitions,
            })
            if baseline and baselineEquivalent(payload, baseline) then
                local compact, compactReason = baseline:ToPayload("SEED_ONLY")
                if compact then return compact, "compacted_explicit_seed" end
                return nil, compactReason
            elseif not baseline and baselineReason then
                return clone(payload), "full_retained:" .. tostring(baselineReason)
            end
        end
        return clone(payload), "full_retained"
    end
end
