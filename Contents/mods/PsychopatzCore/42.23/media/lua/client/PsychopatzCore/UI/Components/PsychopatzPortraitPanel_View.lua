local UI = PsychopatzCore.UI
local Layout = UI.Layout
local Descriptor = require
    "PsychopatzCore/UI/Components/PsychopatzPortraitPanel_Descriptor"
local Equipment = require "PsychopatzCore/UI/Components/PsychopatzPortraitPanel_Equipment"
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
    if not model or not model.javaObject then return end
    local camera = self:getRenderedCamera(now or (getTimeInMillis and getTimeInMillis()) or 0)
    model:setZoom(tonumber(camera.zoom) or 14)
    model:setXOffset(tonumber(camera.xOffset) or 0)
    model:setYOffset(tonumber(camera.yOffset) or -0.85)
end

function Window:applyCameraState(now)
    local model = self.modelView
    if not model or not model.javaObject then return end
    model:setDirection(self.direction or (IsoDirections and IsoDirections.S))
    model:setIsometric(self.isometric == true)
    self:applyCameraOffsets(now)
end

function Window:applyViewState()
    local model = self.modelView
    if not model or not model.javaObject then return end
    model.animateEnabled = self.animate ~= false
    local weaponPose = self.targetMode == "equipment_preview" and self.targetSpec.previewWeaponPose
    if weaponPose then
        model:setVariable("Weapon", weaponPose)
        local stance = self.weaponStance or self.targetSpec.previewWeaponStance or "aim"
        model:setState(stance)
    else
        model:setState(self.stateName or "idle")
    end
    self:applyCameraState()
    model:setDoRandomExtAnimations(false)
    if self.portraitAnimationEnabled and not weaponPose then
        self:applyAnimationVariables()
    else
        model:setVariable("bMoving", "false")
        model:setVariable("isMoving", "false")
        model:setVariable("Speed", "0.0")
        model:setVariable("MovementSpeed", "0.0")
    end
    model.javaObject:setAnimate(self.animate ~= false)
end

function Window:setWeaponStance(stance)
    local model = self.modelView
    local weapon = self.targetMode == "equipment_preview" and self.targetSpec.previewWeaponPose
    if not model or not weapon then return false end
    stance = tostring(stance or "idle")
    self.weaponStance = stance
    model:setVariable("Weapon", weapon)
    if stance == "ranged" or stance == "melee" then
        model:setVariable("AimFloorAnim", "false")
        model:setVariable("RangedWeaponEmpty", "false")
        model:setVariable("bDoShove", "false")
        model:setVariable("attackType", "")
    elseif stance == "idle" then
        model:setVariable("Ext", "")
    end
    model:setState(stance)
    return true
end

function Window:playWeaponExt(extName)
    local model = self.modelView
    local weapon = self.targetMode == "equipment_preview" and self.targetSpec.previewWeaponPose
    if not model or not weapon then return false end
    if self.weaponStance == "aim" or self.weaponStance == "ranged" or self.weaponStance == "melee" then
        return false
    end
    model:setVariable("Weapon", weapon)
    model:setVariable("Ext", tostring(extName or "Yawn"))
    model:setState("ext")
    return true
end

function Window:setWeaponPreviewAttacking(attacking)
    local model = self.modelView
    local weapon = self.targetMode == "equipment_preview" and self.targetSpec.previewWeaponPose
    if not model or not weapon then return false end
    if attacking then
        local ranged = weapon == "handgun" or weapon == "firearm"
        return self:setWeaponStance(ranged and "ranged" or "melee")
    else
        return self:setWeaponStance(self.targetSpec.previewWeaponStance or "aim")
    end
end

function Window:applyAnimationVariables(state)
    local model = self.modelView
    if not model or not model.javaObject then return end
    state = tostring(state or self.portraitAnimationState or "idle")
    model:setVariable("PNCPortrait", "true")
    model:setVariable("PNCPortraitState", state)
    model:setVariable("bMoving", "false")
    model:setVariable("isMoving", "false")
    model:setVariable("Speed", "0.0")
    model:setVariable("MovementSpeed", "0.0")
    model:setVariable("WalkSpeed", "0.0")
    model:setVariable("RunSpeed", "0.0")
    model:setState("idle")
end

function Window:setScreenVariant(variant)
    self.screenVariant = normalizeScreenVariant(variant)
end

function Window:getScreenVariant()
    return self.screenVariant or "subtle"
end

function Window:refreshAnimationState(current)
    local now = tonumber(current)
        or (getTimeInMillis and getTimeInMillis() or 0)
    local state = "idle"
    if self.portraitAnimationEnabled ~= true or self.weaponPoseActive then return end
    if self.portraitAnimationUntil
        and now < self.portraitAnimationUntil
    then
        state = self.portraitAnimationState or "idle"
    elseif self.speechAnimationUntil and now < self.speechAnimationUntil then
        state = "speech"
    end
    if self.portraitAnimationUntil and now >= self.portraitAnimationUntil then
        self.portraitAnimationUntil = nil
        self.portraitAnimationState = nil
    end
    if self.modelView and self.animationAppliedState ~= state then
        self.animationAppliedState = state
        self:applyAnimationVariables(state)
    end
end

-- Conversation views can use this lightweight pulse without owning or
-- replacing the portrait renderer. It keeps the reusable model component
-- suitable for map cards and other static consumers.
function Window:pulseSpeech(text)
    local duration = math.max(280, math.min(1200, #tostring(text or "") * 18))
    local current = getTimeInMillis and getTimeInMillis() or 0
    self.speechPulseStartedAt = current
    self.speechPulseUntil = current + duration
    if self.portraitAnimationEnabled then
        self.speechAnimationUntil = current + duration
    end
    self:refreshAnimationState(current)
end

function Window:setWalking(walking, durationMs)
    local model = self.modelView
    if not model or not model.javaObject then return false end
    walking = walking == true
    local weapon = self.targetMode == "equipment_preview" and self.targetSpec.previewWeaponPose
    if weapon then
        self.walkingActive = walking
        if walking then
            model:setVariable("Weapon", weapon)
            model:setVariable("bMoving", "true")
            model:setVariable("isMoving", "true")
            model:setVariable("WalkSpeed", "1.0")
            model:setVariable("Speed", "1.0")
            model:setVariable("MovementSpeed", "1.0")
            model:setState("movement")
        else
            model:setVariable("bMoving", "false")
            model:setVariable("isMoving", "false")
            model:setVariable("WalkSpeed", "0.0")
            model:setVariable("Speed", "0.0")
            model:setVariable("MovementSpeed", "0.0")
            model:setState(self.weaponStance or self.targetSpec.previewWeaponStance or "idle")
        end
        return true
    end
    if self.portraitAnimationEnabled ~= true then return false end
    local current = getTimeInMillis and getTimeInMillis() or 0
    if walking then
        self.walkingActive = true
        self.portraitAnimationState = "walk"
        self.portraitAnimationUntil = current + math.max(250, tonumber(durationMs) or 600)
        self.animationAppliedState = "walk"
        self:applyAnimationVariables("walk")
    else
        self.walkingActive = false
        if self.portraitAnimationState == "walk" then
            self.portraitAnimationState = nil
            self.portraitAnimationUntil = nil
            self.animationAppliedState = "idle"
            self:applyAnimationVariables("idle")
        end
    end
    return true
end

function Window:playAnimation(animationID, durationMs)
    local animation = tostring(animationID or "")
    local state
    local current
    if self.portraitAnimationEnabled ~= true then return false end
    if animation == "greeting.wavehi" or animation == "wavehi" then
        state = "wavehi"
    elseif animation == "reaction.thumbsdown" or animation == "thumbsdown" then
        state = "thumbsdown"
    elseif animation == "idle.yawn" or animation == "yawn" then
        state = "yawn"
    elseif animation == "movement.walk" or animation == "walk" then
        state = "walk"
    else
        return false
    end
    current = getTimeInMillis and getTimeInMillis() or 0
    self.portraitAnimationState = state
    self.portraitAnimationUntil = current
        + math.max(400, tonumber(durationMs) or 2200)
    self:refreshAnimationState(current)
    return true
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
    self.animationAppliedState = nil
    local model = self:ensureModelView()
    if not model then return false end
    if model.javaObject and model.javaObject.clearVariables then
        model.javaObject:clearVariables()
    end
    -- AnimatedModel selects its animation set while binding model data.
    local weaponPose = spec.previewWeaponPose and spec.previewHandItems
    if weaponPose then
        model:setAnimSetName("player")
    elseif self.weaponPoseActive then
        model:setAnimSetName(self.animSetName or "player-avatar")
    end
    self.weaponPoseActive = weaponPose ~= nil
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
            return false
        end
    end
    self:applyViewState()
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

return Window
