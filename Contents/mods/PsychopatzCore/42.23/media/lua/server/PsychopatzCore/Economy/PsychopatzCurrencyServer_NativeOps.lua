-- Native container/item operations, rollback, and audit helpers for CurrencyServer.
local Role = {}

function Role.attach(Currency, I)
    local ContainerSync = I.ContainerSync
    local Audit = I.Audit

    function I.call(object, methodName, fallback, ...)
        local method = object and object[methodName]
        if type(method) ~= "function" then return fallback end
        local ok, value = pcall(method, object, ...)
        if not ok or value == nil then return fallback end
        return value
    end

    local function syncItemStats(item)
        if item and type(item.syncItemFields) == "function" then pcall(item.syncItemFields, item) end
        if type(sendItemStats) == "function" and item then pcall(sendItemStats, item) end
    end

    local function setNativeQuantity(item, quantity, deferSync)
        local setter = item and item.setCount
        if type(setter) ~= "function" then return false end
        local ok = pcall(setter, item, math.max(1, math.floor(quantity)))
        if not ok then return false end
        local actual = tonumber(I.call(item, "getCount", nil))
        if actual and actual ~= math.floor(quantity) then return false end
        if not deferSync then syncItemStats(item) end
        return true
    end

    function I.removeNativeItem(item)
        local container = I.call(item, "getContainer", nil)
        if not container then return false, "item_not_contained" end
        if not ContainerSync.RemoveAndSync(container, item, true) then
            return false, "physical_remove_failed"
        end
        return true, container
    end

    local function itemInContainer(container, wanted)
        local items = I.call(container, "getItems", nil)
        local size = tonumber(I.call(items, "size", 0)) or 0
        for index = 0, size - 1 do
            if I.call(items, "get", nil, index) == wanted then return true end
        end
        return false
    end

    local function restoreNativeItem(container, item)
        if not container or not item or type(container.AddItem) ~= "function" then return false end
        local ok, added = pcall(container.AddItem, container, item)
        if not ok then return false end
        if added ~= item and not itemInContainer(container, item) then return false end
        local restoredItem = added or item
        ContainerSync.SyncAddedItem(container, restoredItem)
        syncItemStats(restoredItem)
        return true
    end

    function I.removeAddedEntries(entries)
        local ok = true
        for index = #(entries or {}), 1, -1 do
            if not I.removeNativeItem(entries[index].item) then ok = false end
        end
        return ok
    end

    function I.addNativeItems(container, fullType, quantity)
        quantity = math.max(0, math.floor(tonumber(quantity) or 0))
        if quantity < 1 or not container then return nil, "quantity_invalid" end

        local items
        if type(container.AddItems) == "function" then
            local ok
            ok, items = pcall(container.AddItems, container, fullType, quantity)
            if not ok or not items then return nil, "physical_add_failed" end
        elseif type(container.AddItem) == "function" then
            items = {}
            for _ = 1, quantity do
                local ok, item = pcall(container.AddItem, container, fullType)
                if not ok or not item then
                    for index = #items, 1, -1 do I.removeNativeItem(items[index]) end
                    return nil, "physical_add_failed"
                end
                items[#items + 1] = item
            end
        else
            return nil, "physical_add_failed"
        end

        local result = {}
        local isLuaArray = type(items) == "table" and type(items.size) ~= "function"
        local itemCount = isLuaArray and #items or (tonumber(I.call(items, "size", 0)) or 0)
        for index = 0, itemCount - 1 do
            local item = isLuaArray and items[index + 1] or I.call(items, "get", nil, index)
            if item and tostring(I.call(item, "getFullType", "")) == tostring(fullType) then
                result[#result + 1] = {
                    item = item, container = container, quantity = Currency.ItemQuantity(item),
                }
            end
        end
        local addedQuantity = 0
        for index = 1, #result do
            addedQuantity = addedQuantity + Currency.ItemQuantity(result[index].item)
        end
        if addedQuantity ~= quantity then
            I.removeAddedEntries(result)
            return nil, "physical_add_incomplete"
        end
        ContainerSync.SyncAddedItems(container, items, result)
        return result
    end

    function I.removeQuantity(entry, quantity)
        local item = entry and entry.item
        local available = math.max(1, math.floor(tonumber(entry and entry.quantity)
            or Currency.ItemQuantity(item)))
        quantity = math.max(1, math.floor(tonumber(quantity) or 0))
        if quantity > available then return nil, "insufficient_quantity" end

        if quantity < available then
            if not setNativeQuantity(item, available - quantity) then
                return nil, "partial_stack_unsupported"
            end
            return function() return setNativeQuantity(item, available) end
        end

        local ok, containerOrReason = I.removeNativeItem(item)
        if not ok then return nil, containerOrReason end
        local container = containerOrReason
        return function() return restoreNativeItem(container, item) end
    end

    function I.undoAll(undo)
        local ok = true
        for index = #undo, 1, -1 do
            if type(undo[index]) == "function" then
                local callOK, result = pcall(undo[index])
                if not callOK or result == false then ok = false end
            end
        end
        return ok
    end

    function I.makeRestore(undo)
        return function() return I.undoAll(undo) end
    end

    function I.restoreDetails(details)
        if details and type(details.restore) == "function" then
            local ok, result = pcall(details.restore)
            return ok and result ~= false
        end
        return I.undoAll(details and details.undo or {})
    end

    function I.removalFailure(undo, reason, rollbackComplete)
        return false, rollbackComplete and reason or "rollback_failed", {
            undo = undo, restore = I.makeRestore(undo),
            rollbackComplete = rollbackComplete == true,
        }
    end

    function I.auditRecord(operationID, phase, data)
        if operationID and Audit and type(Audit.Record) == "function" then
            Audit.Record(operationID, phase, data)
        end
    end

    function I.auditSnapshot(operationID, phase, snapshot)
        if operationID and Audit and type(Audit.Snapshot) == "function" then
            Audit.Snapshot(operationID, phase, snapshot)
        end
    end

    function I.entriesOf(snapshot, fullType)
        local output = {}
        for index = 1, #(snapshot.items or {}) do
            local entry = snapshot.items[index]
            if entry.fullType == fullType then output[#output + 1] = entry end
        end
        return output
    end

    function I.consumeEntries(snapshot, fullType, quantity, undo)
        local remaining = math.max(0, math.floor(tonumber(quantity) or 0))
        local entries = I.entriesOf(snapshot, fullType)
        for index = #entries, 1, -1 do
            if remaining < 1 then break end
            local entry = entries[index]
            local take = math.min(remaining, entry.quantity)
            local restore, reason = I.removeQuantity(entry, take)
            if not restore then return false, reason, remaining end
            undo[#undo + 1] = restore
            remaining = remaining - take
        end
        return remaining < 1, nil, remaining
    end
end

return Role
