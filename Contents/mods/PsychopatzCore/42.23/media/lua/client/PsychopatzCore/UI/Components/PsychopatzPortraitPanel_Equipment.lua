-- UI3DModel copies a character's attachment models when binding. Keep a single
-- panel-local detached IsoZombie body whenever equipment OR dynamic props /
-- portrait animations are active so Facial and Equipment mutate and rebind the
-- exact same body in-place (zero frame-0 snap, zero flicker).
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next()).

local Equipment = {}
local handGroup
local propItemCache = {}

local function getHandGroup()
    if not handGroup then
        handGroup = AttachedLocationGroup.new("PsychopatzPortraitHands")
        handGroup:getOrCreateLocation("primary"):setAttachmentName("Bip01_Prop1")
        handGroup:getOrCreateLocation("secondary"):setAttachmentName("Bip01_Prop2")
    end
    return handGroup
end

local function createHandAttachments()
    return AttachedItems.new(getHandGroup())
end

local function resolveNativeHumanGroup()
    if AttachedLocations and type(AttachedLocations.getGroup) == "function" then
        return AttachedLocations.getGroup("Human")
    end
    return nil
end

local function resolvePropItem(fullTypeOrItem)
    if fullTypeOrItem == nil then return nil end
    if type(fullTypeOrItem) ~= "string" then return fullTypeOrItem end
    if fullTypeOrItem == "" then return nil end
    local cached = propItemCache[fullTypeOrItem]
    if cached ~= nil then return cached or nil end
    if type(instanceItem) ~= "function" then return nil end
    local ok, item = pcall(instanceItem, fullTypeOrItem)
    if ok and item then
        propItemCache[fullTypeOrItem] = item
        return item
    end
    propItemCache[fullTypeOrItem] = false
    return nil
end

local function attachStowedItems(attachments, stowed, useHandGroup)
    if type(stowed) ~= "table" then return end
    local native = resolveNativeHumanGroup()
    if not native then return end
    local hg = useHandGroup and getHandGroup() or nil
    for slot, item in pairs(stowed) do
        if item then
            if useHandGroup and hg then
                local location = native:getLocation(slot)
                if location then
                    local id = "stowed:" .. tostring(slot)
                    hg:getOrCreateLocation(id):setAttachmentName(location:getAttachmentName())
                    attachments:setItem(id, item)
                end
            else
                attachments:setItem(slot, item)
            end
        end
    end
end

local function buildAttachmentsForState(baseSpec, tempProp)
    local held = baseSpec and baseSpec.held or nil
    local stowed = baseSpec and baseSpec.stowed or nil
    local weaponPose = baseSpec and baseSpec.weaponPose or nil
    local stowWeapon = tempProp ~= nil and tempProp.stowWeapon == true
    local propItem = tempProp and tempProp.item or nil
    local propHand = tempProp and tempProp.hand or "secondary"

    local needHandGroup = (held ~= nil and not stowWeapon) or (propItem ~= nil)
    local attachments
    if needHandGroup then
        attachments = createHandAttachments()
    else
        local native = resolveNativeHumanGroup()
        attachments = native and AttachedItems.new(native) or createHandAttachments()
        needHandGroup = (native == nil)
    end

    if held and not stowWeapon then
        for slot, item in pairs(held) do
            if item then
                attachments:setItem(weaponPose and "primary" or slot, item)
            end
        end
    end

    if stowed then
        attachStowedItems(attachments, stowed, needHandGroup)
    end

    if stowWeapon and held then
        -- Move the held weapon onto Back when no existing Back item occupies it.
        local hasBack = type(stowed) == "table" and (stowed.Back ~= nil or stowed["Rifle On Back"] ~= nil)
        if not hasBack then
            local native = resolveNativeHumanGroup()
            local backLoc = native and native:getLocation("Back") or nil
            if backLoc then
                local firstHeld = nil
                for _, item in pairs(held) do
                    if item then firstHeld = item; break end
                end
                if firstHeld then
                    if needHandGroup then
                        local hg = getHandGroup()
                        hg:getOrCreateLocation("stowed:Back"):setAttachmentName(backLoc:getAttachmentName())
                        attachments:setItem("stowed:Back", firstHeld)
                    else
                        attachments:setItem("Back", firstHeld)
                    end
                end
            end
        end
    end

    if propItem then
        local targetHand = (propHand == "primary") and "primary" or "secondary"
        attachments:setItem(targetHand, propItem)
    end

    return attachments
end

function Equipment.Build(panel, descriptor, spec)
    spec = type(spec) == "table" and spec or {}
    local held, stowed = spec.previewHandItems, spec.previewStowedItems
    local needsDynamicBody = panel.portraitAnimationEnabled == true or spec.supportDynamicProps == true
    if not held and not stowed and not needsDynamicBody then
        panel._equipmentBaseSpec = nil
        panel._tempPropState = nil
        return nil
    end
    if not IsoZombie or not AttachedLocationGroup or not AttachedItems then
        panel._equipmentBaseSpec = nil
        panel._tempPropState = nil
        return nil
    end

    local body = panel.equipmentPreviewBody
    if not body then
        -- Null cell keeps this body completely out of world lists.
        body = IsoZombie.new(nil)
        panel.equipmentPreviewBody = body
    end

    body:setFemale(spec.isFemale == true)
    body:getHumanVisual():copyFrom(descriptor:getHumanVisual())
    if descriptor.getWornItems and body.getItemVisuals then
        local worn = descriptor:getWornItems()
        if worn and worn.getItemVisuals then
            worn:getItemVisuals(body:getItemVisuals())
        end
    end

    panel._equipmentBaseSpec = {
        held = held,
        stowed = stowed,
        weaponPose = spec.previewWeaponPose,
        isFemale = spec.isFemale == true,
    }
    panel._tempPropState = nil

    local attachments = buildAttachmentsForState(panel._equipmentBaseSpec, nil)
    body:setAttachedItems(attachments)
    return body
end

function Equipment.SetTemporaryProp(panel, fullTypeOrItem, opts)
    if not panel or not panel.equipmentPreviewBody or not AttachedLocationGroup or not AttachedItems then
        return false
    end
    opts = type(opts) == "table" and opts or {}
    local item = resolvePropItem(fullTypeOrItem)
    local hand = (opts.hand == "primary") and "primary" or "secondary"
    local stowWeapon = opts.stowWeapon ~= false
    local propKey = tostring(fullTypeOrItem or "") .. "|" .. hand .. "|" .. tostring(stowWeapon)
    if panel._tempPropState and panel._tempPropState.key == propKey then
        return true
    end

    panel._tempPropState = {
        key = propKey,
        fullType = type(fullTypeOrItem) == "string" and fullTypeOrItem or nil,
        item = item,
        hand = hand,
        stowWeapon = stowWeapon,
        facialActivity = opts.facialActivity,
    }

    local attachments = buildAttachmentsForState(panel._equipmentBaseSpec, panel._tempPropState)
    panel.equipmentPreviewBody:setAttachedItems(attachments)
    -- Rebind in-place on fixed AnimSet "zombie" / state "idle": AnimatedModel
    -- invokes DoCharacterModelEquipped() with reset=false (zero frame-0 snap).
    if panel.modelView and type(panel.modelView.setCharacter) == "function" then
        panel.modelView:setCharacter(panel.equipmentPreviewBody)
    end
    return true
end

function Equipment.ClearTemporaryProp(panel)
    if not panel or not panel._tempPropState then return false end
    panel._tempPropState = nil
    if panel.equipmentPreviewBody and AttachedLocationGroup and AttachedItems then
        local attachments = buildAttachmentsForState(panel._equipmentBaseSpec, nil)
        panel.equipmentPreviewBody:setAttachedItems(attachments)
        if panel.modelView and type(panel.modelView.setCharacter) == "function" then
            panel.modelView:setCharacter(panel.equipmentPreviewBody)
        end
    end
    return true
end

function Equipment.ClearPropCache()
    propItemCache = {}
end

return Equipment
