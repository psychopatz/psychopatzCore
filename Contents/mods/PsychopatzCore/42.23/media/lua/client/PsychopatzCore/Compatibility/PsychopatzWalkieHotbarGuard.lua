require "TimedActions/ISAttachItemHotbar"

-- Build 42 can lose the active Kahlua call frame when setAttachedItem() is
-- invoked directly from the attach animation event. Walkies reliably expose
-- this on the belt. Defer completion by one tick so vanilla perform() makes
-- the actual attachment from the normal timed-action update context.
local pendingCompletions = {}
local tickInstalled = false

local function isWalkieAction(action)
    local item = action and action.item or nil
    local ok
    local attachmentType
    if not item or type(item.getAttachmentType) ~= "function" then
        return false
    end
    ok, attachmentType = pcall(item.getAttachmentType, item)
    return ok and tostring(attachmentType or "") == "Walkie"
end

local function completePendingWalkies()
    local pending = pendingCompletions
    pendingCompletions = {}
    Events.OnTick.Remove(completePendingWalkies)
    tickInstalled = false

    for index = 1, #pending do
        local action = pending[index]
        if action and action.forceComplete then
            action._psychopatzWalkieCompletionPending = nil
            action:forceComplete()
        end
    end
end

local function deferCompletion(action)
    if action._psychopatzWalkieCompletionPending then return end
    action._psychopatzWalkieCompletionPending = true
    pendingCompletions[#pendingCompletions + 1] = action
    if tickInstalled then return end
    tickInstalled = true
    Events.OnTick.Add(completePendingWalkies)
end

local function discardStaleHotbarWalkie(hotbar, item)
    -- A stale client hotbar entry is not recoverable by calling
    -- setAttachedItem() from this path.  Build 42 can lose the Kahlua return
    -- frame for that void Java call, and wrapping it in pcall still logs the
    -- engine exception.  Remove only the Lua-side attachment metadata; the
    -- item remains in the inventory and can be attached again through the
    -- normal timed-action path.
    if not item then return end
    if item.setAttachedSlot then item:setAttachedSlot(-1) end
    if item.setAttachedSlotType then item:setAttachedSlotType(nil) end
    if item.setAttachedToModel then item:setAttachedToModel(nil) end
    if hotbar and hotbar.reloadIcons then hotbar:reloadIcons() end
end

local function isWalkieItem(item)
    local ok
    local attachmentType
    if not item or type(item.getAttachmentType) ~= "function" then
        return false
    end
    ok, attachmentType = pcall(item.getAttachmentType, item)
    return ok and tostring(attachmentType or "") == "Walkie"
end

local function safeSetAttachedItem(chr, slot, item)
    -- Mirrors IsoGameCharacter.setAttachedItem() without triggering
    -- OnClothingUpdated re-entrantly inside the Java call frame (which can
    -- throw NullPointerException in Kahlua ReturnValues.put on Build 42).
    local attached = chr and chr.getAttachedItems and chr:getAttachedItems() or nil
    if not attached or type(attached.setItem) ~= "function" then
        return false
    end
    local old = attached.getItem and attached:getItem(slot) or nil
    if old and old.isOnGroundOrInAContainer and not old:isOnGroundOrInAContainer()
        and old.removeFromProcessItems
    then
        old:removeFromProcessItems()
    end
    attached:setItem(slot, item)
    if item and item.addToProcessItems then
        item:addToProcessItems()
    end
    if chr.resetEquippedHandsModels then
        chr:resetEquippedHandsModels()
    end
    return true
end

local function safeRemoveAttachedItem(chr, item)
    local attached = chr and chr.getAttachedItems and chr:getAttachedItems() or nil
    if not attached or not item or type(attached.getLocation) ~= "function" then
        return false
    end
    local loc = attached:getLocation(item)
    if loc == nil then return true end
    return safeSetAttachedItem(chr, loc, nil)
end

if not ISAttachItemHotbar._psychopatzWalkieAttachGuardInstalled then
    ISAttachItemHotbar._psychopatzWalkieAttachGuardInstalled = true
    local vanillaAnimEvent = ISAttachItemHotbar.animEvent
    local vanillaPerform = ISAttachItemHotbar.perform

    function ISAttachItemHotbar:animEvent(event, parameter)
        if event ~= "attachConnect" or not isWalkieAction(self) then
            return vanillaAnimEvent(self, event, parameter)
        end

        -- Do not call character:setAttachedItem() here. perform() owns the
        -- attachment bookkeeping, icon refresh, and MP field sync.
        self:setOverrideHandModels(nil, nil)
        if self.character:isEquipped(self.item) then
            self.character:removeFromHands(self.item)
        end

        if self.maxTime == -1 then
            deferCompletion(self)
        end
    end

    function ISAttachItemHotbar:perform()
        local isMPClient = type(isClient) == "function" and isClient() == true
        if not isWalkieAction(self) or isMPClient then
            return vanillaPerform(self)
        end
        local hotbar = self.hotbar
        local chr = hotbar and hotbar.chr or self.character
        if not hotbar or not chr or not chr.getAttachedItems then
            return vanillaPerform(self)
        end

        local didTouch = false
        local prev = hotbar.attachedItems and hotbar.attachedItems[self.slotIndex] or nil
        if prev then
            didTouch = safeRemoveAttachedItem(chr, prev) or didTouch
            if prev.setAttachedSlot then prev:setAttachedSlot(-1) end
            if prev.setAttachedSlotType then prev:setAttachedSlotType(nil) end
            if prev.setAttachedToModel then prev:setAttachedToModel(nil) end
        end

        if self.slotDef and self.slotDef.name == "Back"
            and hotbar.replacements
            and self.item and self.item.getAttachmentType
            and hotbar.replacements[self.item:getAttachmentType()]
        then
            self.slot = hotbar.replacements[self.item:getAttachmentType()]
            if self.slot == "null" then
                hotbar:removeItem(self.item)
                return
            end
        end
        if self.slot == "null" then
            hotbar:removeItem(self.item)
            return
        end

        didTouch = safeSetAttachedItem(chr, self.slot, self.item) or didTouch
        if self.item.setAttachedSlot then self.item:setAttachedSlot(self.slotIndex) end
        if self.item.setAttachedSlotType and self.slotDef then
            self.item:setAttachedSlotType(self.slotDef.type)
        end
        if self.item.setAttachedToModel then self.item:setAttachedToModel(self.slot) end

        if hotbar.reloadIcons then hotbar:reloadIcons() end
        if ISInventoryPage then ISInventoryPage.renderDirty = true end
        if type(syncItemFields) == "function" then
            syncItemFields(self.character, self.item)
        end
        if didTouch and type(triggerEvent) == "function"
            and not (type(isServer) == "function" and isServer() == true)
            and chr.isLocalPlayer and chr:isLocalPlayer()
        then
            triggerEvent("OnClothingUpdated", chr)
        end

        if ISBaseTimedAction and type(ISBaseTimedAction.perform) == "function" then
            ISBaseTimedAction.perform(self)
        end
    end
end

local function installHotbarGuard()
    if not ISHotbar or type(ISHotbar.attachItem) ~= "function" then
        return false
    end
    if ISHotbar._psychopatzWalkieHotbarGuardInstalled then return true end
    ISHotbar._psychopatzWalkieHotbarGuardInstalled = true
    local vanillaHotbarAttachItem = ISHotbar.attachItem
    function ISHotbar:attachItem(item, slot, slotIndex, slotDef, doAnim)
        if doAnim == false and isWalkieItem(item) then
            -- ISHotbar:update() reaches this path while repairing the native
            -- attachment map. Do not call the Java setter from this repair
            -- path; discard the stale metadata and let the user reattach the
            -- inventory item through the normal timed action.
            discardStaleHotbarWalkie(self, item)
            return
        end
        return vanillaHotbarAttachItem(
            self, item, slot, slotIndex, slotDef, doAnim)
    end
    return true
end

local function retryHotbarGuard()
    if not installHotbarGuard() then return end
    if Events.OnGameStart and type(Events.OnGameStart.Remove) == "function" then
        Events.OnGameStart.Remove(retryHotbarGuard)
    end
    if Events.OnTick and type(Events.OnTick.Remove) == "function" then
        Events.OnTick.Remove(retryHotbarGuard)
    end
end

if not installHotbarGuard() then
    if Events.OnGameStart and type(Events.OnGameStart.Add) == "function" then
        Events.OnGameStart.Add(retryHotbarGuard)
    end
    if Events.OnTick and type(Events.OnTick.Add) == "function" then
        Events.OnTick.Add(retryHotbarGuard)
    end
end

return ISAttachItemHotbar
