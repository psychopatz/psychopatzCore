require "TimedActions/ISAttachItemHotbar"
local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"

-- Build 42 can lose the active Kahlua call frame when setAttachedItem() is
-- invoked directly from the attach animation event. Walkies reliably expose
-- this on the belt. Defer completion by one tick so vanilla perform() makes
-- the actual attachment from the normal timed-action update context.
local pendingCompletions = {}
local tickInstalled = false
local pendingClothingUpdates = {}
local clothingTickInstalled = false

local function resolveTickBus()
    local bus = PsychopatzCore and PsychopatzCore.TickBus or nil
    if bus then return bus end
    local mod = require "PsychopatzCore/Events/PC_TickBus"
    return (PsychopatzCore and PsychopatzCore.TickBus) or (type(mod) == "table" and mod.TickBus) or nil
end

local function flushPendingClothingUpdates()
    local pending = pendingClothingUpdates
    pendingClothingUpdates = {}
    local tickBus = resolveTickBus()
    if tickBus and type(tickBus.Unsubscribe) == "function" then
        tickBus.Unsubscribe("pc.walkie_hotbar.clothing")
    end
    clothingTickInstalled = false
    if type(triggerEvent) ~= "function" then return end
    for index = 1, #pending do
        local chr = pending[index]
        if chr then
            pcall(triggerEvent, "OnClothingUpdated", chr)
        end
    end
end

local function deferClothingUpdate(chr)
    if not chr then return end
    for index = 1, #pendingClothingUpdates do
        if pendingClothingUpdates[index] == chr then return end
    end
    pendingClothingUpdates[#pendingClothingUpdates + 1] = chr
    if clothingTickInstalled then return end
    local tickBus = resolveTickBus()
    if tickBus and type(tickBus.Subscribe) == "function" then
        clothingTickInstalled = true
        tickBus.Subscribe("pc.walkie_hotbar.clothing", flushPendingClothingUpdates, { priority = 40 })
    end
end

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
    local tickBus = resolveTickBus()
    if tickBus and type(tickBus.Unsubscribe) == "function" then
        tickBus.Unsubscribe("pc.walkie_hotbar.completion")
    end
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
    local tickBus = resolveTickBus()
    if tickBus and type(tickBus.Subscribe) == "function" then
        tickInstalled = true
        tickBus.Subscribe("pc.walkie_hotbar.completion", completePendingWalkies, { priority = 40 })
    end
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
        local isMPClient = RuntimeRole.IsClient()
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
        if didTouch and not RuntimeRole.IsServer()
            and chr.isLocalPlayer and chr:isLocalPlayer()
        then
            deferClothingUpdate(chr)
        end

        if ISBaseTimedAction and type(ISBaseTimedAction.perform) == "function" then
            ISBaseTimedAction.perform(self)
        end
    end
end

local function installUnequipGuard()
    if not ISUnequipAction then
        pcall(require, "TimedActions/ISUnequipAction")
    end
    if not ISUnequipAction or type(ISUnequipAction.perform) ~= "function" then
        return false
    end
    if ISUnequipAction._psychopatzWalkieUnequipGuardInstalled then return true end
    ISUnequipAction._psychopatzWalkieUnequipGuardInstalled = true
    local vanillaUnequipPerform = ISUnequipAction.perform
    local vanillaUnequipAnimEvent = ISUnequipAction.animEvent

    if type(vanillaUnequipAnimEvent) == "function" then
        function ISUnequipAction:animEvent(event, parameter)
            if event == "attachConnect" and isWalkieItem(self.item)
                and not RuntimeRole.IsClient()
            then
                local hotbar = type(getPlayerHotbar) == "function"
                    and self.character and self.character.getPlayerNum
                    and getPlayerHotbar(self.character:getPlayerNum()) or nil
                local chr = hotbar and hotbar.chr or self.character
                local slot = self.item and self.item.getAttachedToModel
                    and self.item:getAttachedToModel() or nil
                if slot and chr and chr.getAttachedItems then
                    safeSetAttachedItem(chr, slot, self.item)
                end
                if self.setOverrideHandModels then
                    self:setOverrideHandModels(nil, nil)
                end
                if self.maxTime == -1 then
                    deferCompletion(self)
                end
                return
            end
            return vanillaUnequipAnimEvent(self, event, parameter)
        end
    end

    function ISUnequipAction:perform()
        local isMPClient = RuntimeRole.IsClient()
        if not isWalkieItem(self.item) or isMPClient then
            return vanillaUnequipPerform(self)
        end
        if self.sound then
            if self.character and self.character.stopOrTriggerSound then
                self.character:stopOrTriggerSound(self.sound)
            end
        end
        if self.item and self.item.getUnequipSound and self.item:getUnequipSound()
            and self.character and self.character.getEmitter
        then
            self.sound = self.character:getEmitter():playSound(self.item:getUnequipSound())
        end
        if self.item and self.item.getContainer and self.item:getContainer() ~= nil then
            self.item:getContainer():setDrawDirty(true)
        end
        if self.item and self.item.setJobDelta then
            self.item:setJobDelta(0.0)
        end
        if self.fromHotbar and self.character and self.character.getPlayerNum then
            local hotbar = type(getPlayerHotbar) == "function"
                and getPlayerHotbar(self.character:getPlayerNum()) or nil
            local chr = hotbar and hotbar.chr or self.character
            local slot = self.item and self.item.getAttachedToModel
                and self.item:getAttachedToModel() or nil
            if slot and chr and chr.getAttachedItems then
                safeSetAttachedItem(chr, slot, self.item)
            elseif slot and chr and chr.setAttachedItem then
                pcall(chr.setAttachedItem, chr, slot, self.item)
            end
            if self.setOverrideHandModels then
                self:setOverrideHandModels(nil, nil)
            end
        end
        if ISInventoryPage then ISInventoryPage.renderDirty = true end
        deferClothingUpdate(self.character)
        if ISBaseTimedAction and type(ISBaseTimedAction.perform) == "function" then
            ISBaseTimedAction.perform(self)
        end
    end
    return true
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
            local chr = self and self.chr or nil
            if chr and chr.getAttachedItems then
                local targetSlot = slot
                if slotDef and slotDef.name == "Back"
                    and self.replacements
                    and item.getAttachmentType
                    and self.replacements[item:getAttachmentType()]
                then
                    targetSlot = self.replacements[item:getAttachmentType()]
                end
                if not targetSlot or targetSlot == "null" then
                    if self.removeItem then self:removeItem(item, false) end
                    return
                end
                safeSetAttachedItem(chr, targetSlot, item)
                if item.setAttachedSlot then item:setAttachedSlot(slotIndex) end
                if item.setAttachedSlotType and slotDef then
                    item:setAttachedSlotType(slotDef.type)
                end
                if item.setAttachedToModel then item:setAttachedToModel(targetSlot) end
                if self.reloadIcons then self:reloadIcons() end
                if not RuntimeRole.IsServer()
                    and chr.isLocalPlayer and chr:isLocalPlayer()
                then
                    deferClothingUpdate(chr)
                end
                return
            end
            discardStaleHotbarWalkie(self, item)
            return
        end
        return vanillaHotbarAttachItem(
            self, item, slot, slotIndex, slotDef, doAnim)
    end
    return true
end

local function retryHotbarGuard()
    local hOK = installHotbarGuard()
    local uOK = installUnequipGuard()
    if not (hOK and uOK) then return end
    if Events and Events.OnGameStart and type(Events.OnGameStart.Remove) == "function" then
        Events.OnGameStart.Remove(retryHotbarGuard)
    end
    local tickBus = resolveTickBus()
    if tickBus and type(tickBus.Unsubscribe) == "function" then
        tickBus.Unsubscribe("pc.walkie_hotbar.retry")
    end
end

if not (installHotbarGuard() and installUnequipGuard()) then
    if Events and Events.OnGameStart and type(Events.OnGameStart.Add) == "function" then
        Events.OnGameStart.Add(retryHotbarGuard)
    end
    local tickBus = resolveTickBus()
    if tickBus and type(tickBus.Subscribe) == "function" then
        tickBus.Subscribe("pc.walkie_hotbar.retry", retryHotbarGuard, { priority = 90 })
    end
end

return ISAttachItemHotbar
