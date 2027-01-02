-- Camera, target binding, and layout management for PsychopatzPortraitPanel.
-- Animation, weapon stances, and dynamic prop swapping live in
-- PsychopatzPortraitPanel_Animation.lua & PsychopatzPortraitPanel_Equipment.lua.
-- Kahlua2-safe Lua 5.1.

local UI = PsychopatzCore.UI
local Layout = UI.Layout
local Descriptor = require "PsychopatzCore/UI/Components/PsychopatzPortraitPanel_Descriptor"
local Equipment = require "PsychopatzCore/UI/Components/PsychopatzPortraitPanel_Equipment"
require "PsychopatzCore/UI/Components/PsychopatzPortraitPanel_Animation"
local Window = PsychopatzPortraitPanel

local function normalizeScreenVariant(value)
    if value == nil then return nil end
    value = string.lower(tostring(value))
    if value == "crt" or value == "screen" then return "crt" end
    if value == "subtle" or value == "default" or value == "clean" then
        return "subtle"
    end
    if value == "none" or value == "off" then return "none" end
    return nil
end

function Window:applyCameraOffsets(now)
    local model = self.modelView
    if not model or not model.javaObject or self.targetMode == nil then return end
    local camera = self:getRenderedCamera(now or (getTimeInMillis and getTimeInMillis()) or 0)
    model:setZoom(tonumber(camera.zoom) or 14)
    model:setXOffset(tonumber(camera.xOffset) or 0)
    model:setYOffset(tonumber(camera.yOffset) or -0.85)
end

function Window:applyCameraState(now)
    local model = self.modelView
    if not model or not model.javaObject or self.targetMode == nil then return end
    model:setDirection(self.direction or (IsoDirections and IsoDirections.S))
    model:setIsometric(self.isometric == true)
    self:applyCameraOffsets(now)
end

function Window:applyViewState()
    local model = self.modelView
    if not model or not model.javaObject or self.targetMode == nil then return end
    model.animateEnabled = self.animate ~= false
    local hasWeapon = self.targetMode == "equipment_preview"
        and type(self.targetSpec) == "table"
        and self.targetSpec.previewWeaponPose ~= nil
        and self.targetSpec.previewHandItems ~= nil
    if hasWeapon then
        local stance = self.weaponStance or self.targetSpec.previewWeaponStance or "aim"
        self:setWeaponStance(stance)
    elseif self.portraitAnimationEnabled then
        self:applyAnimationVariables(self.postureOverrideState or self.restingIdleState or "idle")
    else
        model:setState(self.stateName or "idle")
        model:setVariable("bMoving", "false")
        model:setVariable("isMoving", "false")
        model:setVariable("Speed", "0.0")
        model:setVariable("MovementSpeed", "0.0")
    end
    self:applyCameraState()
    model:setDoRandomExtAnimations(false)
    model.javaObject:setAnimate(self.animate ~= false)
end

function Window:setScreenVariant(variant)
    self.screenVariant = normalizeScreenVariant(variant)
end

function Window:getScreenVariant()
    return self.screenVariant or "subtle"
end

function Window:setTarget(character, spec, force)
    local key
    local descriptor
    local descriptorFirst
    spec = type(spec) == "table" and spec or {}
    if self.faceOnly == true and spec.faceOnly == nil then
        spec.faceOnly = true
    end
    descriptorFirst = spec.preferDescriptor == true
    key = table.concat({
        tostring(spec.key or Descriptor.Key(spec)),
        tostring(descriptorFirst and "descriptor" or (character or "descriptor")),
    }, "|")
    if force ~= true and self.targetKey == key then return true end
    self.targetKey = key
    self.targetCharacter = character
    self.targetSpec = spec
    self.speechAnimationUntil = nil
    self.portraitAnimationUntil = nil
    self.portraitAnimationState = nil
    self.restingIdleState = nil
    self.postureOverrideState = nil
    self.weaponStance = nil
    self.weaponStanceState = nil
    self.walkingActive = false
    self.animationAppliedState = nil
    self.animationAppliedWeapon = nil
    self._tempPropState = nil
    self._tempPropFacialOwned = nil
    self.weaponPoseActive = false

    local model = self:ensureModelView()
    if not model then return false end
    if model.javaObject and model.javaObject.clearVariables then
        model.javaObject:clearVariables()
    end

    -- Unified single AnimSet ("zombie" / "idle"): armed and unarmed portraits
    -- both run on zombie/idle driven by PNCPortraitWeapon + PNCPortraitState.
    local wantsUnifiedZombie = (spec.previewWeaponPose ~= nil and spec.previewHandItems ~= nil)
        or self.portraitAnimationEnabled == true
    if wantsUnifiedZombie then
        model:setAnimSetName(self.animSetName or "zombie")
    elseif self.animSetName then
        model:setAnimSetName(self.animSetName)
    end

    if not descriptorFirst and Descriptor.IsRenderableCharacter(character) then
        model:setCharacter(character)
        self.targetMode = "character"
    else
        descriptor = Descriptor.Build(spec)
        if descriptor then
            model:setCharacter(nil)
            local previewBody = Equipment.Build(self, descriptor, spec)
            if previewBody then
                model:setCharacter(previewBody)
                self.targetMode = "equipment_preview"
            else
                model:setSurvivorDesc(descriptor)
                self.targetMode = "descriptor"
            end
        elseif spec.outfit then
            model:setOutfitName(spec.outfit, spec.isFemale == true, false)
            self.targetMode = "outfit"
        else
            self.targetMode = nil
            if model.setVisible then model:setVisible(false) end
            return false
        end
    end
    self:applyViewState()
    if self.bindFacialTarget then
        self:bindFacialTarget(character, spec, descriptor)
        if self.stepFacial then self:stepFacial() end
    end
    return true
end

function Window:setPortraitBounds(x, y, width, height)
    local padding = tonumber(self.padding) or 2
    Layout.SetBounds(self, x, y, width, height)
    if self.modelView then
        Layout.SetBounds(
            self.modelView,
            padding,
            padding,
            math.max(1, width - padding * 2),
            math.max(1, height - padding * 2)
        )
    end
end

function Window:onResize()
    if ISPanel.onResize then ISPanel.onResize(self) end
    local padding = tonumber(self.padding) or 2
    if self.modelView then
        Layout.SetBounds(
            self.modelView,
            padding,
            padding,
            math.max(1, self.width - padding * 2),
            math.max(1, self.height - padding * 2)
        )
    end
end

return Window
