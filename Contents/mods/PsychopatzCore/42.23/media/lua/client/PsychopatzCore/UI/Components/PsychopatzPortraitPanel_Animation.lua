-- Unified single-AnimSet ("zombie" / "idle") animation, weapon-stance, posture,
-- and dynamic-prop controller for PsychopatzPortraitPanel.
-- Retires the legacy "player" AnimSet switch & weaponPoseActive lockout so armed
-- and unarmed portraits share every idle, gesture, sit/stand, and consumable clip.
-- Kahlua2-safe Lua 5.1.

local Equipment = require "PsychopatzCore/UI/Components/PsychopatzPortraitPanel_Equipment"
local Animations = require "PsychopatzCore/Performance/PsychopatzPerformanceAnimations"
local FacialCatalog = require "PsychopatzCore/Performance/PsychopatzFacialCatalog"
require "PsychopatzCore/Definitions/Animations/CoreGestures"
require "PsychopatzCore/Definitions/Animations/CoreEmotions"
require "PsychopatzCore/Definitions/Animations/CoreIdles"

local Window = PsychopatzPortraitPanel

local RESTING_MOOD_STATE_BY_FAMILY = {
    positive = "idle_positive",
    vulnerable = "idle_vulnerable",
    aversive = "idle_aversive",
    baseline = "idle_calm",
}

local UNARMED_MOOD_STATES = {
    idle_calm = true,
    idle_positive = true,
    idle_vulnerable = true,
    idle_aversive = true,
}

local VALID_WEAPON_POSES = {
    firearm = "firearm",
    handgun = "handgun",
    ["2handed"] = "2handed",
}

local function normalizeWeaponPose(raw)
    if type(raw) ~= "string" then return "unarmed" end
    return VALID_WEAPON_POSES[string.lower(raw)] or "unarmed"
end

function Window:getActivePortraitWeapon()
    if self._tempPropState and self._tempPropState.stowWeapon == true then
        return "unarmed"
    end
    local spec = self.targetSpec
    if type(spec) == "table" and spec.previewWeaponPose and spec.previewHandItems then
        return normalizeWeaponPose(spec.previewWeaponPose)
    end
    return "unarmed"
end

function Window:hasArmedPreviewWeapon()
    local spec = self.targetSpec
    return type(spec) == "table" and spec.previewWeaponPose ~= nil and spec.previewHandItems ~= nil
end

function Window:applyAnimationVariables(state)
    local model = self.modelView
    if not model or not model.javaObject then return end
    local weapon = self:getActivePortraitWeapon()
    state = tostring(state or self.portraitAnimationState or "idle")
    if weapon ~= "unarmed" and UNARMED_MOOD_STATES[state] then
        state = "idle"
    end
    model:setVariable("PNCPortrait", "true")
    model:setVariable("PNCPortraitWeapon", weapon)
    model:setVariable("PNCPortraitState", state)
    model:setVariable("bMoving", "false")
    model:setVariable("isMoving", "false")
    model:setVariable("Speed", "0.0")
    model:setVariable("MovementSpeed", "0.0")
    model:setVariable("WalkSpeed", "0.0")
    model:setVariable("RunSpeed", "0.0")
    model:setState("idle")
end

function Window:setWeaponStance(stance)
    local model = self.modelView
    if not model or not self:hasArmedPreviewWeapon() then return false end
    stance = string.lower(tostring(stance or "idle"))
    self.weaponStance = stance
    if stance == "aim" then
        self.weaponStanceState = "weapon_aim"
    elseif stance == "ranged" or stance == "melee" or stance == "attack" then
        self.weaponStanceState = "weapon_attack"
    else
        self.weaponStance = "idle"
        self.weaponStanceState = nil
    end
    self.animationAppliedState = nil
    self.animationAppliedWeapon = nil
    if self.portraitAnimationEnabled == true then
        self:refreshAnimationState()
    else
        local applied = self.weaponStanceState or "idle"
        self.animationAppliedState = applied
        self.animationAppliedWeapon = self:getActivePortraitWeapon()
        self:applyAnimationVariables(applied)
    end
    return true
end

function Window:setWeaponPreviewAttacking(attacking)
    local spec = self.targetSpec
    local weapon = spec and spec.previewWeaponPose or nil
    if not self.modelView or not weapon then return false end
    if attacking then
        local ranged = weapon == "handgun" or weapon == "firearm"
        return self:setWeaponStance(ranged and "ranged" or "melee")
    end
    return self:setWeaponStance(spec.previewWeaponStance or "aim")
end

function Window:playWeaponExt(extName)
    if not self:hasArmedPreviewWeapon() then return false end
    if self.weaponStanceState == "weapon_aim" or self.weaponStanceState == "weapon_attack" then
        return false
    end
    local key = string.lower(tostring(extName or "yawn"))
    if key == "yawn" then
        return self:playAnimation("idle.yawn", 2400)
    end
    return self:playAnimation("idle.ext_01", 2600)
end

function Window:playWeaponEmote(emoteName, durationMs)
    if not self:hasArmedPreviewWeapon() or self.walkingActive then return false end
    if self.weaponStanceState == "weapon_aim" or self.weaponStanceState == "weapon_attack" then
        return false
    end
    return self:playAnimation(emoteName, durationMs)
end

function Window:setPostureState(state)
    if state == nil or tostring(state) == "" then
        self.postureOverrideState = nil
    else
        self.postureOverrideState = tostring(state)
    end
    self.animationAppliedState = nil
    self:refreshAnimationState()
    return self.postureOverrideState
end

function Window:setTemporaryProp(fullTypeOrItem, opts)
    opts = type(opts) == "table" and opts or {}
    local ok = Equipment.SetTemporaryProp(self, fullTypeOrItem, opts)
    if not ok then return false end
    if opts.facialActivity and type(self.setFacialActivity) == "function" then
        self._tempPropFacialOwned = true
        self:setFacialActivity(opts.facialActivity)
    end
    self.animationAppliedWeapon = nil
    self:refreshAnimationState()
    return true
end

function Window:clearTemporaryProp()
    local cleared = Equipment.ClearTemporaryProp(self)
    if self._tempPropFacialOwned then
        self._tempPropFacialOwned = nil
        if type(self.clearFacialActivity) == "function" then
            self:clearFacialActivity()
        end
    end
    if cleared then
        self.animationAppliedWeapon = nil
        self:refreshAnimationState()
    end
    return cleared
end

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
    if self.portraitAnimationEnabled == true then
        self:refreshAnimationState()
    end
    return nextIdle
end

function Window:refreshAnimationState(current)
    local now = tonumber(current) or (getTimeInMillis and getTimeInMillis() or 0)
    if self.weaponStanceState == "weapon_attack" then
        -- Active attack preview (e.g. NPCAuthoring) is never interrupted by generic idles.
        local weapon = self:getActivePortraitWeapon()
        if self.modelView and (self.animationAppliedState ~= "weapon_attack" or self.animationAppliedWeapon ~= weapon) then
            self.animationAppliedState = "weapon_attack"
            self.animationAppliedWeapon = weapon
            self:applyAnimationVariables("weapon_attack")
        end
        return
    end
    if self.portraitAnimationEnabled ~= true then
        if self.weaponStanceState and self.modelView then
            local weapon = self:getActivePortraitWeapon()
            if self.animationAppliedState ~= self.weaponStanceState or self.animationAppliedWeapon ~= weapon then
                self.animationAppliedState = self.weaponStanceState
                self.animationAppliedWeapon = weapon
                self:applyAnimationVariables(self.weaponStanceState)
            end
        end
        return
    end

    local resting = self.postureOverrideState or self.weaponStanceState or self.restingIdleState or "idle"
    local state = resting
    if self.walkingActive == true then
        state = "walk"
    elseif self.portraitAnimationUntil and now < self.portraitAnimationUntil then
        state = self.portraitAnimationState or resting
    elseif self.speechAnimationUntil and now < self.speechAnimationUntil then
        state = "speech"
    end
    if self.portraitAnimationUntil and now >= self.portraitAnimationUntil then
        self.portraitAnimationUntil = nil
        self.portraitAnimationState = nil
    end

    local weapon = self:getActivePortraitWeapon()
    if self.modelView and (self.animationAppliedState ~= state or self.animationAppliedWeapon ~= weapon) then
        self.animationAppliedState = state
        self.animationAppliedWeapon = weapon
        self:applyAnimationVariables(state)
    end
end

function Window:pulseSpeech(text, explicitGesture, opts)
    local duration = math.max(280, math.min(1200, #tostring(text or "") * 18))
    local current = getTimeInMillis and getTimeInMillis() or 0
    self.speechPulseStartedAt = current
    self.speechPulseUntil = current + duration
    local gesture = type(explicitGesture) == "string" and explicitGesture ~= "" and explicitGesture or nil
    if not gesture then
        local picked = Animations and Animations.PickVariant
            and Animations.PickVariant("emotion.calm", {
                actorID = tostring(self.targetKey or "portrait"),
                intensity = "mild",
                requirePortrait = true,
            }) or nil
        gesture = (picked and picked.id) or "yes"
    end
    if self.startFacialSpeech and type(text) == "string" and text ~= "" then
        local speechOpts = type(opts) == "table" and opts or nil
        if not (speechOpts and speechOpts.skipFacialSpeech == true) then
            self:startFacialSpeech(text, speechOpts)
        end
    end
    if self.portraitAnimationEnabled then
        self.speechAnimationUntil = current + duration
        if not self.postureOverrideState and self.weaponStanceState ~= "weapon_aim" then
            self:playAnimation(gesture, math.max(1200, duration + 400))
        end
    end
    self:refreshAnimationState(current)
end

function Window:setWalking(walking, durationMs)
    local model = self.modelView
    if not model or not model.javaObject then return false end
    walking = walking == true
    local current = getTimeInMillis and getTimeInMillis() or 0
    if self.portraitAnimationEnabled ~= true and not self:hasArmedPreviewWeapon() then
        return false
    end
    self.walkingActive = walking
    if walking then
        self.portraitAnimationState = "walk"
        self.portraitAnimationUntil = current + math.max(250, tonumber(durationMs) or 600)
        self.animationAppliedState = "walk"
        self.animationAppliedWeapon = self:getActivePortraitWeapon()
        self:applyAnimationVariables("walk")
    else
        if self.portraitAnimationState == "walk" then
            self.portraitAnimationState = nil
            self.portraitAnimationUntil = nil
        end
        self.animationAppliedState = nil
        self:refreshAnimationState(current)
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

return Window
