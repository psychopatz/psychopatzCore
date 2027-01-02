-- Environment atmosphere, threat detection, and idle stance helpers for SquadStage.

local Stage = PsychopatzConversationSquadStage
local Conversation = PsychopatzCore.Conversation
local Backgrounds = Conversation.Backgrounds
local Atmosphere = Conversation.Atmosphere
local Backdrop = Conversation.Backdrop
local Internal = Stage.Internal
local nowMillis = Internal.nowMillis

local function detectNearbyZombieThreat(radius)
    local pCache = PsychopatzCore and PsychopatzCore.PerceptionCache or nil
    if not pCache then
        local ok, loaded = pcall(require, "PsychopatzCore/World/PsychopatzPerceptionCache")
        if ok and type(loaded) == "table" then pCache = loaded end
    end
    if pCache and type(pCache.GetThreatSnapshot) == "function" then
        local snap = pCache.GetThreatSnapshot(nil, {
            ambientRadius = radius or Stage.THREAT_RADIUS,
        })
        return snap.hasAny == true, snap.nearestAnyDist
    end
    return false, nil
end

local function classifyRelationshipMood(member)
    local rel = type(member and member.relationship) == "table" and member.relationship or {}
    local approval = tonumber(rel.approval) or 0
    local trust = tonumber(rel.trust) or 0
    local role = tostring(member and member.role or "member")
    if rel.hostile == true or approval <= -15 or trust <= -10 then
        return "hostile"
    end
    if approval >= 45 or trust >= 35 then
        return "friendly"
    end
    if role ~= "merchant" and approval < 15 then
        return "cautious"
    end
    return "neutral"
end

local function applySlotFacialFeeling(slot, alertActive)
    local p = slot and slot.panel or nil
    if not p or type(p.setFacialFeeling) ~= "function" then return end
    local member = slot.member
    local explicitFeeling = type(member) == "table" and (
        member.feeling
        or (type(member.portraitSpec) == "table" and member.portraitSpec.feeling)
    ) or nil
    local explicitIntensity = type(member) == "table" and (
        member.feelingIntensity
        or (type(member.portraitSpec) == "table" and member.portraitSpec.feelingIntensity)
    ) or "moderate"
    local mood = slot.mood or classifyRelationshipMood(member)
    local desired = explicitFeeling
    if alertActive then
        desired = (mood == "hostile") and "angry" or "afraid"
        explicitIntensity = "strong"
    elseif not desired or desired == "" then
        if mood == "hostile" then
            desired = "angry"
        elseif mood == "friendly" then
            desired = "happy"
        elseif mood == "cautious" then
            desired = "suspicious"
        else
            desired = "calm"
        end
    end
    pcall(p.setFacialFeeling, p, desired, explicitIntensity)
end

local function applyMemberStance(slot, alertActive, triggerGreeting)
    local p = slot and slot.panel or nil
    if not p then return end
    local mood = slot.mood or classifyRelationshipMood(slot.member)
    slot.mood = mood
    applySlotFacialFeeling(slot, alertActive == true)
    local hasWeapon = type(p.hasArmedPreviewWeapon) == "function" and p:hasArmedPreviewWeapon() == true
    if hasWeapon and type(p.setWeaponStance) == "function" then
        if alertActive or mood == "hostile" then
            pcall(p.setWeaponStance, p, "aim")
        else
            pcall(p.setWeaponStance, p, "idle")
        end
    end
    if triggerGreeting and type(p.playAnimation) == "function" then
        if mood == "friendly" then
            p:playAnimation("greeting.wavehi", 1900)
        elseif mood == "hostile" then
            p:playAnimation("reaction.thumbsdown", 1800)
        elseif mood == "cautious" then
            p:playAnimation("reaction.shrug", 1800)
        else
            p:playAnimation("reaction.yes", 1700)
        end
    end
end

Internal.classifyRelationshipMood = classifyRelationshipMood
Internal.applyMemberStance = applyMemberStance

function Stage:refreshEnvironment(force)
    local bd = Backdrop or (PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.Backdrop)
    local spec = self.owner and self.owner.spec or nil
    if bd and type(bd.Refresh) == "function" then
        if not self.backdropState and type(bd.NewState) == "function" then
            self.backdropState = bd.NewState()
        end
        if self.backdropState then
            bd.Refresh(self.backdropState, spec, force)
            self.atmosphereState = self.backdropState.atmosphereState
            self._env = self.backdropState.env
            self._effectiveTint = self.backdropState.effectiveTint
            self._envLabel = self.backdropState.label or self.backdropState.envLabel
            self._resolvedBackgroundID = self.backdropState.resolvedBackgroundID
            self._backgroundTexture = self.backdropState.staticTexture
            self._backgroundTint = self.backdropState.staticTint
            return self._env
        end
    end
    local atm = Atmosphere or (PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.Atmosphere)
    if not atm or type(atm.Refresh) ~= "function" then return nil end
    if not self.atmosphereState then self.atmosphereState = atm.NewState() end
    atm.Refresh(self.atmosphereState, self._backgroundTint, spec, force)
    self._env = self.atmosphereState.env
    self._effectiveTint = self.atmosphereState.effectiveTint
    self._envLabel = self.atmosphereState.label
    return self._env
end

function Stage:playFarewell()
    local active = self:getActiveSlot()
    local p = active and active.panel or nil
    if not p then return false end
    if type(p.playAnimation) == "function" then
        return p:playAnimation("greeting.wavebye", 1600)
    end
    return false
end

function Stage:stepIdleBehaviors()
    if type(self.stepUnifiedIdleBehaviors) == "function" then
        return self:stepUnifiedIdleBehaviors(nowMillis())
    end
end

function Stage:refreshThreatState(force, forcedThreat)
    local now = nowMillis()
    if force ~= true and self._lastThreatAt and (now - self._lastThreatAt) < Stage.THREAT_REFRESH_MS then
        return self._alertActive == true
    end
    self._lastThreatAt = now
    local threat, dist
    if forcedThreat ~= nil then
        threat = forcedThreat == true
    elseif self._env and self._env.indoors == true then
        threat, dist = detectNearbyZombieThreat(6)
    else
        threat, dist = detectNearbyZombieThreat(Stage.THREAT_RADIUS)
    end
    local prev = self._alertActive == true
    self._alertActive = threat == true
    self._nearestZombieDist = dist
    if prev ~= self._alertActive then
        self:applyAlertStance(self._alertActive)
    end
    return self._alertActive
end

function Stage:resolveBackdrop()
    local bd = Backdrop or (PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.Backdrop)
    if bd and type(bd.Configure) == "function" then
        if not self.backdropState and type(bd.NewState) == "function" then
            self.backdropState = bd.NewState()
        end
        if self.backdropState then
            local spec = self.owner and self.owner.spec or nil
            bd.Configure(self.backdropState, {
                backgroundID = self.backgroundID or "auto",
                anchor = (spec and (spec.sceneAnchor or spec.character)) or nil,
                lockAnchor = true,
                halfU = bd.STAGE_HALF_U or 5,
                halfV = bd.STAGE_HALF_V or 5,
                maxCommands = bd.STAGE_MAX_COMMANDS or 180,
            })
            self:refreshEnvironment(true)
            return
        end
    end
    local id = self.backgroundID
    if not id or id == "auto" then
        id = Backgrounds and Backgrounds.ForWorldHour and Backgrounds.ForWorldHour() or "twilight"
    end
    self._resolvedBackgroundID = id
    local def = Backgrounds and Backgrounds.Get and Backgrounds.Get(id) or nil
    if def and def.texture and getTexture then
        self._backgroundTexture = getTexture(def.texture)
    else
        self._backgroundTexture = nil
    end
    self._backgroundTint = (def and def.tint) or { r = 0.85, g = 0.90, b = 0.95 }
    self:refreshEnvironment(true)
end

function Stage:setBackground(id)
    self.backgroundID = id or "auto"
    self:resolveBackdrop()
end
