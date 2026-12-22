-- Single canonical server-authoritative Project Zomboid container replication adapter.
-- Centralizes Build 42.23-RC4+ server-only container globals (sendAddItemToContainer,
-- sendAddItemsToContainer, sendRemoveItemFromContainer, sendRemoveItemsFromContainer,
-- sendReplaceItemInContainer) behind PsychopatzCore.RuntimeRole.IsServer() so pure MP
-- clients and singleplayer never invoke server replication packets directly.

PsychopatzCore = PsychopatzCore or {}

local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"

local ContainerSync = rawget(PsychopatzCore, "ContainerSync") or {}
rawset(PsychopatzCore, "ContainerSync", ContainerSync)
local existingInventory = rawget(PsychopatzCore, "Inventory")
if type(existingInventory) == "table" then
    existingInventory.ContainerSync = ContainerSync
end

function ContainerSync.IsMultiplayerServer()
    return RuntimeRole.IsServer() == true
end

function ContainerSync.SyncAddedItem(container, item)
    if not container or not item then
        return false, "invalid_args"
    end
    if not ContainerSync.IsMultiplayerServer() then
        return false, "not_server"
    end
    if type(sendAddItemToContainer) ~= "function" then
        return false, "unavailable"
    end
    local ok = pcall(sendAddItemToContainer, container, item)
    return ok == true, ok == true and "synced" or "transmit_failed"
end

function ContainerSync.SyncAddedItems(container, items, fallbackItems)
    if not container or not items or not ContainerSync.IsMultiplayerServer() then
        return false
    end
    local isJavaList = type(items) ~= "table" or type(items.size) == "function"
    if isJavaList and type(sendAddItemsToContainer) == "function" then
        local ok = pcall(sendAddItemsToContainer, container, items)
        return ok == true
    end
    if type(sendAddItemToContainer) ~= "function" then
        return false
    end
    local sent = false
    if isJavaList and type(items.size) == "function" and type(items.get) == "function" then
        local count = tonumber(items:size()) or 0
        for index = 0, count - 1 do
            local entry = items:get(index)
            if entry then
                if pcall(sendAddItemToContainer, container, entry) then
                    sent = true
                end
            end
        end
        return sent
    end
    local list = type(fallbackItems) == "table" and fallbackItems or items
    if type(list) == "table" then
        for index = 1, #list do
            local entry = list[index]
            local item = type(entry) == "table" and entry.item or entry
            if item then
                if pcall(sendAddItemToContainer, container, item) then
                    sent = true
                end
            end
        end
    end
    return sent
end

function ContainerSync.SyncRemovedItem(container, item)
    if not container or not item then
        return false, "invalid_args"
    end
    if not ContainerSync.IsMultiplayerServer() then
        return false, "not_server"
    end
    if type(sendRemoveItemFromContainer) ~= "function" then
        return false, "unavailable"
    end
    local ok = pcall(sendRemoveItemFromContainer, container, item)
    return ok == true, ok == true and "synced" or "transmit_failed"
end

function ContainerSync.SyncRemovedItems(container, items)
    if not container or not items or not ContainerSync.IsMultiplayerServer() then
        return false
    end
    local isJavaList = type(items) ~= "table" or type(items.size) == "function"
    if isJavaList and type(sendRemoveItemsFromContainer) == "function" then
        local ok = pcall(sendRemoveItemsFromContainer, container, items)
        return ok == true
    end
    if type(sendRemoveItemFromContainer) ~= "function" then
        return false
    end
    local sent = false
    if isJavaList and type(items.size) == "function" and type(items.get) == "function" then
        local count = tonumber(items:size()) or 0
        for index = 0, count - 1 do
            local entry = items:get(index)
            if entry then
                if pcall(sendRemoveItemFromContainer, container, entry) then
                    sent = true
                end
            end
        end
        return sent
    end
    if type(items) == "table" then
        for index = 1, #items do
            local entry = items[index]
            if entry then
                if pcall(sendRemoveItemFromContainer, container, entry) then
                    sent = true
                end
            end
        end
    end
    return sent
end

function ContainerSync.SyncReplacedItem(container, oldItem, newItem)
    if not container or not oldItem or not newItem or not ContainerSync.IsMultiplayerServer() then
        return false
    end
    if type(sendReplaceItemInContainer) ~= "function" then
        return false
    end
    local ok = pcall(sendReplaceItemInContainer, container, oldItem, newItem)
    return ok == true
end

function ContainerSync.RemoveAndSync(container, item, shouldSync)
    if not container or not item then
        return false, "invalid_remove"
    end
    local removed = false
    if type(container.DoRemoveItem) == "function" then
        local ok, result = pcall(container.DoRemoveItem, container, item)
        removed = ok and result ~= false
    elseif type(container.Remove) == "function" then
        local ok, result = pcall(container.Remove, container, item)
        removed = ok and result ~= false
    elseif type(container.RemoveItem) == "function" then
        local ok, result = pcall(container.RemoveItem, container, item)
        removed = ok and result ~= false
    end
    if not removed then
        return false, "container_remove_failed"
    end
    if shouldSync ~= false then
        ContainerSync.SyncRemovedItem(container, item)
    end
    return true
end

return ContainerSync
