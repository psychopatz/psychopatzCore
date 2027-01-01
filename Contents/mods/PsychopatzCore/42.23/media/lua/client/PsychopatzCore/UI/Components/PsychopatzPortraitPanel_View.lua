local UI = PsychopatzCore.UI
local Layout = UI.Layout
local Descriptor = require
    "PsychopatzCore/UI/Components/PsychopatzPortraitPanel_Descriptor"
local Equipment = require "PsychopatzCore/UI/Components/PsychopatzPortraitPanel_Equipment"
local Animations = require "PsychopatzCore/Performance/PsychopatzPerformanceAnimations"
local FacialCatalog = require "PsychopatzCore/Performance/PsychopatzFacialCatalog"
require "PsychopatzCore/Definitions/Animations/CoreGestures"
require "PsychopatzCore/Definitions/Animations/CoreEmotions"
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

local RESTING_MOOD_STATE_BY_FAMILY = {
    positive = "idle_positive",
    vulnerable = "idle_vulnerable",
    aversive = "idle_aversive",
    baseline = "idle_calm",
}

function Window:setRestingMood(family, feeling, intensity)
    local key = string.lower(tostring(family or "baseline"))
    local desired = RESTING_MOOD_STATE_BY_FAMILY[key] or "idle_calm"
    local resolved = Animations and Animations.ResolvePortrait
        and Animations.ResolvePortrait(desired) or nil
    local nextIdle = (resolved and resolved.state) or "idle"
    self.restingIdleState = nextIdle
    if self.setFacialFeeling then
        self:setFacialFeeling(feeling or family, intensity)
    end
    if self.portraitAnimationEnabled == true and not self.weaponPoseActive then
        self:refreshAnimationState()
    end
    return nextIdle
end

function Window:refreshAnimationState(current)
    local now = tonumber(current)
        or (getTimeInMillis and getTimeInMillis() or 0)
    local resting = self.restingIdleState or "idle"
    local state = resting
    if self.portraitAnimationEnabled ~= true or self.weaponPoseActive then return end
    if self.portraitAnimationUntil
        and now < self.portraitAnimationUntil
    then
        state = self.portraitAnimationState or resting
    elseif self.speechAnimationUntil and now < self.speechAnimationUntil then
        state = "speech"
    end
    if self.portraitAnimationUntil and now >= self.portraitAnimationUntil then
        self.portraitAnimationUntil = nil
        self.portraitAnimationState = nil
    end
    if self.weaponEmoteUntil and now >= self.weaponEmoteUntil then
        self.weaponEmoteUntil = nil
        if self.weaponPoseActive and self.modelView and not self.walkingActive then
            self.modelView:setState(self.weaponStance or self.targetSpec.previewWeaponStance or "idle")
        end
    end
    if self.modelView and self.animationAppliedState ~= state then
        self.animationAppliedState = state
        self:applyAnimationVariables(state)
    end
end

-- Conversation views can use this lightweight pulse without owning or
-- replacing the portrait renderer. It keeps the reusable model component
-- suitable for map cards and other static consumers.
local WEAPON_EMOTE_MAP = {
    wavehi = { firearm = "wavehi_Rifle", ["2handed"] = "wavehi_2h", handgun = "wavehi", default = "wavehi" },
    wavebye = { firearm = "ByeRifle", ["2handed"] = "Bye2H", handgun = "bye", default = "bye" },
    thumbsup = { firearm = "thumbsupRifle", ["2handed"] = "thumbsup2H", handgun = "thumbsup", default = "thumbsup" },
    thumbsdown = { firearm = "thumbsdownRifle", ["2handed"] = "thumbsdown2H", handgun = "thumbsdown", default = "thumbsdown" },
    shrug = { firearm = "ShrugRifle", ["2handed"] = "Shrug2H", handgun = "shrug", default = "shrug" },
    yes = { firearm = "yesRifle", ["2handed"] = "yes2h", handgun = "yes", default = "yes" },
    no = { firearm = "noRifle", ["2handed"] = "no2h", handgun = "no", default = "no" },
}

function Window:playWeaponEmote(emoteName, durationMs)
    local model = self.modelView
    local weapon = self.targetMode == "equipment_preview" and self.targetSpec.previewWeaponPose
    if not model or not weapon or self.walkingActive then return false end
    if self.weaponStance == "aim" or self.weaponStance == "ranged" or self.weaponStance == "melee" then
        return false
    end
    local resolved = Animations and Animations.ResolvePortrait
        and Animations.ResolvePortrait(emoteName) or nil
    local map = resolved and resolved.weaponEmote or nil
    if not map then
        local key = string.lower(tostring(emoteName or ""))
        key = string.gsub(key, "^[%w_]+%.", "")
        map = WEAPON_EMOTE_MAP[key]
    end
    if not map then return false end
    local clip = map[weapon] or map.default
    local current = getTimeInMillis and getTimeInMillis() or 0
    self.weaponEmoteUntil = current + math.max(500, tonumber(durationMs) or 1900)
    model:setVariable("Weapon", weapon)
    model:setVariable("Emote", clip)
    model:setState("emote")
    return true
end

function Window:pulseSpeech(text, explicitGesture, opts)
    local duration = math.max(280, math.min(1200, #tostring(text or "") * 18))
    local current = getTimeInMillis and getTimeInMillis() or 0
    self.speechPulseStartedAt = current
    self.speechPulseUntil = current + duration
    local gesture = type(explicitGesture) == "string" and explicitGesture ~= "" and explicitGesture or nil
    if not gesture then
        -- Semantic fallback: pick a non-repeating conversational beat from emotion.calm
        -- rather than scanning English keywords.
        local picked = Animations and Animations.PickVariant
            and Animations.PickVariant("emotion.calm", {
                actorID = tostring(self.targetKey or "portrait"),
                intensity = "mild",
                requirePortrait = true,
            }) or nil
        if picked and picked.id then
            gesture = picked.id
        else
            gesture = "yes"
        end
    end
    if self.startFacialSpeech and type(text) == "string" and text ~= "" then
        local speechOpts = type(opts) == "table" and opts or nil
        if not (speechOpts and speechOpts.skipFacialSpeech == true) then
            self:startFacialSpeech(text, speechOpts)
        end
    end
    if self.weaponPoseActive then
        self:playWeaponEmote(gesture, math.max(1200, duration + 400))
    elseif self.portraitAnimationEnabled then
        self.speechAnimationUntil = current + duration
        self:playAnimation(gesture, math.max(1200, duration + 400))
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
            local resting = self.restingIdleState or "idle"
            self.portraitAnimationState = nil
            self.portraitAnimationUntil = nil
            self.animationAppliedState = resting
            self:applyAnimationVariables(resting)
        end
    end
    return true
end

function Window:playAnimation(animationID, durationMs)
    if self.portraitAnimationEnabled ~= true then return false end
    local resolved = Animations and Animations.ResolvePortrait
        and Animations.ResolvePortrait(animationID) or nil
    local state = resolved and resolved.state or nil
    if not state then return false end
    local current = getTimeInMillis and getTimeInMillis() or 0
    self.portraitAnimationState = state
    self.portraitAnimationUntil = current
        + math.max(400, tonumber(durationMs) or (resolved and resolved.durationMs) or 2200)
    if self.triggerFacialReflex then
        local reflexID = (type(resolved.facial) == "table" and resolved.facial.reflex)
            or FacialCatalog.ResolveReflexForAnimation(resolved.id or animationID)
        if reflexID then
            self:triggerFacialReflex(reflexID, { now = current })
        end
    end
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
    self.restingIdleState = nil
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
