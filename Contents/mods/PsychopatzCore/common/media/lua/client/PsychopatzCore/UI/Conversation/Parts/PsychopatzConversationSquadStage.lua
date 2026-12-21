-- Reusable Diablo 2 campfire-style panoramic squad stage.
--
-- Features:
--   * Fixed semicircle slot ordering (clicking never reshuffles everyone).
--   * Dynamic 1..6 visible avatars with < / > pagination for larger groups.
--   * Smooth glide/zoom to center hero spotlight + subtle background pan.
--   * Calibrated chest/waist-up framing (zero overflowing feet/knees).
--   * Dedicated nameplate overlay layer added above all 3D models.
--   * Shared Core Environment/Atmosphere + bounded zombie-proximity ALERT.

require "PsychopatzCore/UI/Components/PsychopatzPortraitPanel"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackgrounds"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationAtmosphere"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPart"

PsychopatzConversationSquadStage = PsychopatzConversationPart:derive(
    "PsychopatzConversationSquadStage"
)

local Stage = PsychopatzConversationSquadStage
local Conversation = PsychopatzCore.Conversation
local Backgrounds = Conversation.Backgrounds
local Atmosphere = Conversation.Atmosphere
local Backdrop = Conversation.Backdrop

Stage.MAX_AVATARS = 6
Stage.THREAT_REFRESH_MS = 1500
Stage.THREAT_RADIUS = 14
Stage.MAX_ZOMBIE_SCAN = 32
Stage.GLIDE_MS = 480
Stage.ENTRANCE_MS = 520
Stage.PLATE_RESERVE = 74

local function nowMillis()
    return (getTimeInMillis and tonumber(getTimeInMillis())) or 0
end

local function cloneSpecAsFullBody(spec)
    local out = {}
    for k, v in pairs(type(spec) == "table" and spec or {}) do
        out[k] = v
    end
    out.faceOnly = false
    return out
end

local function easeOutCubic(t)
    t = math.max(0, math.min(1, t))
    local inv = 1 - t
    return 1 - inv * inv * inv
end

-- Returns normalized home slot (cx, widthFrac) for index `i` of `count` in a
-- fixed left-to-right semicircle arc. Ordering NEVER changes on selection.
local function homeSlotNorm(i, count)
    if count <= 1 then
        return 0.50, 0.28
    end
    local span = math.min(0.76, 0.22 * (count - 1))
    local leftEdge = 0.50 - span * 0.5
    local cx = leftEdge + (span * (i - 1) / (count - 1))
    local wFrac = math.max(0.15, math.min(0.24, 0.90 / count))
    return cx, wFrac
end

local function applySlotCamera(panel, targetZoom, targetYOffset, dirName, animate)
    if not panel then return end
    local dir = (IsoDirections and dirName and IsoDirections[dirName])
        or (IsoDirections and IsoDirections.S)
        or panel.direction
    local now = nowMillis()
    if animate and panel.getRenderedCamera then
        local from = panel:getRenderedCamera(now)
        if from then
            panel.cameraTransition = {
                startedAt = now,
                from = {
                    zoom = tonumber(from.zoom) or targetZoom,
                    xOffset = tonumber(from.xOffset) or 0,
                    yOffset = tonumber(from.yOffset) or targetYOffset,
                },
            }
        end
    else
        panel.cameraTransition = nil
    end
    panel.zoom = targetZoom
    panel.xOffset = 0
    panel.yOffset = targetYOffset
    panel.direction = dir
    if type(panel.applyCameraState) == "function" then
        pcall(panel.applyCameraState, panel, now)
    end
end

local function detectNearbyZombieThreat(radius)
    local envSvc = PsychopatzCore and PsychopatzCore.Environment or nil
    if not envSvc then
        local ok, loaded = pcall(require, "PsychopatzCore/World/PsychopatzEnvironment")
        if ok and type(loaded) == "table" then envSvc = loaded end
    end
    if envSvc and type(envSvc.GetNearbyThreat) == "function" then
        return envSvc.GetNearbyThreat(nil, {
            radius = radius or Stage.THREAT_RADIUS,
            maxScan = Stage.MAX_ZOMBIE_SCAN,
        })
    end
    return false, nil
end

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

local function applyMemberStance(slot, alertActive, triggerGreeting)
    local p = slot and slot.panel or nil
    if not p then return end
    local mood = slot.mood or classifyRelationshipMood(slot.member)
    slot.mood = mood
    if p.weaponPoseActive then
        if alertActive or mood == "hostile" then
            if type(p.setWeaponStance) == "function" then
                pcall(p.setWeaponStance, p, "aim")
            elseif type(p.setWeaponPreviewAttacking) == "function" then
                pcall(p.setWeaponPreviewAttacking, p, alertActive)
            end
            if triggerGreeting and mood == "hostile" and type(p.playWeaponEmote) == "function" then
                pcall(p.playWeaponEmote, p, "thumbsdown", 1700)
            end
        else
            if type(p.setWeaponStance) == "function" then
                pcall(p.setWeaponStance, p, "idle")
            end
            if triggerGreeting and type(p.playWeaponEmote) == "function" then
                if mood == "friendly" then
                    pcall(p.playWeaponEmote, p, "wavehi", 1900)
                elseif mood == "cautious" then
                    pcall(p.playWeaponEmote, p, "shrug", 1800)
                else
                    pcall(p.playWeaponEmote, p, "yes", 1600)
                end
            end
        end
        return
    end
    if triggerGreeting and type(p.playAnimation) == "function" then
        if mood == "friendly" then
            p:playAnimation("greeting.wavehi", 1900)
        elseif mood == "hostile" then
            p:playAnimation("reaction.thumbsdown", 1800)
        elseif mood == "cautious" then
            p:playAnimation("reaction.shrug", 1800)
        else
            p:playAnimation("greeting.wavehi", 1700)
        end
    end
end

function Stage:applyAlertStance(alertActive)
    for i = 1, #(self.slots or {}) do
        applyMemberStance(self.slots[i], alertActive == true, false)
    end
end

local IDLE_ROTATION = {
    friendly = { "greeting.wavehi", "reaction.thumbsup", "reaction.yes" },
    neutral = { "idle.yawn", "reaction.shrug", "reaction.thumbsup", "reaction.yes" },
    cautious = { "reaction.shrug", "reaction.no", "idle.yawn" },
    hostile = { "reaction.thumbsdown", "reaction.no" },
}

function Stage:playFarewell()
    local active = self:getActiveSlot()
    local p = active and active.panel or nil
    if not p then return false end
    if p.weaponPoseActive and type(p.playWeaponEmote) == "function" then
        return pcall(p.playWeaponEmote, p, "wavebye", 1600)
    elseif type(p.playAnimation) == "function" then
        return p:playAnimation("greeting.wavebye", 1600)
    end
    return false
end

function Stage:stepIdleBehaviors()
    local now = nowMillis()
    if self._lastIdleStepAt and (now - self._lastIdleStepAt) < 400 then return end
    self._lastIdleStepAt = now
    local alertActive = self._alertActive == true
    for i = 1, #(self.slots or {}) do
        local slot = self.slots[i]
        local p = slot and slot.panel or nil
        if p and not alertActive and not slot.walkingUntil then
            if not slot.nextIdleAt then
                slot.nextIdleAt = now + 2600 + (i * 1900)
            elseif now >= slot.nextIdleAt then
                local mood = slot.mood or classifyRelationshipMood(slot.member)
                slot.mood = mood
                slot.idleTick = (tonumber(slot.idleTick) or 0) + 1
                slot.nextIdleAt = now + 5200 + ((i + slot.idleTick) % 4) * 1400
                local pool = IDLE_ROTATION[mood] or IDLE_ROTATION.neutral
                local gesture = pool[((slot.idleTick - 1) % #pool) + 1]
                if p.weaponPoseActive then
                    if mood == "hostile" then
                        if type(p.setWeaponStance) == "function" then
                            pcall(p.setWeaponStance, p, "aim")
                        end
                    elseif mood == "cautious" and (slot.idleTick % 3 == 0) then
                        if type(p.setWeaponStance) == "function" then
                            pcall(p.setWeaponStance, p, "aim")
                        end
                    elseif gesture == "idle.yawn" and type(p.playWeaponExt) == "function" then
                        pcall(p.playWeaponExt, p, "Yawn")
                    elseif type(p.playWeaponEmote) == "function" then
                        pcall(p.playWeaponEmote, p, gesture, 1800)
                    end
                elseif type(p.playAnimation) == "function" then
                    p:playAnimation(gesture, 2100)
                end
            end
        end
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
        -- Indoors behind walls should not trigger a false zombie ALERT badge.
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

function Stage:pageCount()
    local total = #(self.members or {})
    return math.max(1, math.ceil(total / Stage.MAX_AVATARS))
end

function Stage:visibleSlice()
    local total = #(self.members or {})
    local pages = self:pageCount()
    self.pageIndex = math.max(1, math.min(pages, tonumber(self.pageIndex) or 1))
    local startIdx = (self.pageIndex - 1) * Stage.MAX_AVATARS + 1
    local endIdx = math.min(total, startIdx + Stage.MAX_AVATARS - 1)
    local slice = {}
    for i = startIdx, endIdx do
        slice[#slice + 1] = self.members[i]
    end
    return slice
end

function Stage:shiftPage(delta)
    local pages = self:pageCount()
    if pages <= 1 then return false end
    local nextPage = ((self.pageIndex - 1 + delta) % pages) + 1
    if nextPage == self.pageIndex then return false end
    self.pageIndex = nextPage
    self:buildSlots()
    return true
end

-- Auto-adapting grounded camera derived from AnimatedModel.UIModelCamera:
--   sizeV = 25 - zoom, H_view = sizeV / 22.6274, xScale = slotW / slotH.
--   Active hero stands front & larger (~84% height, boots grounded near bottom).
--   Flanks stand slightly further back (~74% height, slightly higher ground line).
-- When the user resizes ENCOUNTER narrower/taller, horizontalFit prevents arm/gun clipping.
local function computeSlotCamera(slotW, slotH, isActive)
    slotW = math.max(64, tonumber(slotW) or 160)
    slotH = math.max(64, tonumber(slotH) or 200)
    local targetSizeV = isActive and 23.8 or 29.6
    local xScale = slotW / slotH
    -- Keep full shoulder + rifle width inside narrow resized slots.
    local minAspect = isActive and 0.62 or 0.56
    if xScale < minAspect then
        targetSizeV = targetSizeV * (minAspect / math.max(0.25, xScale))
    end
    local zoom = math.max(-22, math.min(6, 25 - targetSizeV))
    -- Anchor feet solidly onto the floor plane (active hero steps visibly closer toward screen!).
    local yOffset = isActive and -0.52 or -0.45
    return zoom, yOffset
end

function Stage:computeSlotTargets()
    local count = #self.slots
    if count == 0 then return end
    local headerH = self.headerHeight or 24
    local innerTop = headerH + 2
    local innerH = math.max(80, self.height - innerTop - Stage.PLATE_RESERVE)
    local activeID = tostring(self.activeActorID or "")
    local now = nowMillis()

    local activeHomeCx = 0.50
    for i = 1, count do
        local slot = self.slots[i]
        local homeCx, wFrac = homeSlotNorm(i, count)
        local isActive = (slot.actorID == activeID) or (activeID == "" and i == 1)
        if isActive then activeHomeCx = homeCx end

        -- Keep everyone in their fixed semicircle order; depth comes from the
        -- auto-adapting ortho camera while every slot spans full innerH.
        local w = math.max(96, math.floor(self.width * (isActive and math.max(wFrac, 0.24) or wFrac)))
        local h = innerH
        local cx = math.floor(self.width * homeCx)
        local tx = math.floor(cx - w * 0.5)
        local ty = innerTop

        local wasFront = slot.isFront == true
        slot.homeCx = homeCx
        slot.cx = cx
        slot.isFront = isActive
        slot.targetBounds = { x = tx, y = ty, w = w, h = h }
        if not slot.bounds then
            slot.bounds = { x = tx, y = ty, w = w, h = h }
        end
        slot.fromBounds = { x = slot.bounds.x, y = slot.bounds.y, w = slot.bounds.w, h = slot.bounds.h }
        slot.glideStartAt = now

        if slot.panel then
            local zoom, yOffset = computeSlotCamera(w, h, isActive)
            applySlotCamera(slot.panel, zoom, yOffset, "S", self._animateNextLayout == true)
            if self._animateNextLayout == true and wasFront ~= isActive
                and type(slot.panel.setWalking) == "function"
            then
                slot.walkingUntil = now + Stage.GLIDE_MS
                pcall(slot.panel.setWalking, slot.panel, true, Stage.GLIDE_MS + 60)
            end
        end
    end

    -- Subtle coherent parallax pan toward active speaker without tearing wall seams.
    self._bgPanFrom = tonumber(self._bgPanCurrent) or 0
    self._bgPanTarget = (0.50 - activeHomeCx) * 0.045
    self._bgPanStartAt = now
end

function Stage:layoutSlots(animate)
    self._animateNextLayout = animate == true
    self:computeSlotTargets()
    if animate ~= true then
        for i = 1, #self.slots do
            local slot = self.slots[i]
            slot.bounds = {
                x = slot.targetBounds.x,
                y = slot.targetBounds.y,
                w = slot.targetBounds.w,
                h = slot.targetBounds.h,
            }
            slot.glideStartAt = nil
            if slot.panel then
                slot.panel:setPortraitBounds(slot.bounds.x, slot.bounds.y, slot.bounds.w, slot.bounds.h)
                if type(slot.panel.applyCameraState) == "function" then
                    pcall(slot.panel.applyCameraState, slot.panel, nowMillis())
                end
            end
        end
        self._bgPanCurrent = self._bgPanTarget or 0
    end
    if self.nameplateLayer then
        self.nameplateLayer:setX(0)
        self.nameplateLayer:setY(self.height - Stage.PLATE_RESERVE)
        self.nameplateLayer:setWidth(self.width)
        self.nameplateLayer:setHeight(Stage.PLATE_RESERVE)
    end
end

function Stage:entranceProgress(now)
    if not self._entranceStartAt then return 1 end
    local elapsed = (now or nowMillis()) - self._entranceStartAt
    if elapsed >= Stage.ENTRANCE_MS then
        self._entranceStartAt = nil
        return 1
    end
    return easeOutCubic(elapsed / Stage.ENTRANCE_MS)
end

function Stage:stepGlide()
    local now = nowMillis()
    local ep = self:entranceProgress(now)
    local introActive = ep < 1
    for i = 1, #(self.slots or {}) do
        local slot = self.slots[i]
        if slot and slot.targetBounds then
            local bx, by, bw, bh
            if slot.glideStartAt and slot.fromBounds then
                local p = easeOutCubic((now - slot.glideStartAt) / Stage.GLIDE_MS)
                bx = math.floor(slot.fromBounds.x + (slot.targetBounds.x - slot.fromBounds.x) * p)
                by = math.floor(slot.fromBounds.y + (slot.targetBounds.y - slot.fromBounds.y) * p)
                bw = math.floor(slot.fromBounds.w + (slot.targetBounds.w - slot.fromBounds.w) * p)
                bh = math.floor(slot.fromBounds.h + (slot.targetBounds.h - slot.fromBounds.h) * p)
                if p >= 1 then
                    slot.glideStartAt = nil
                end
            else
                bx = slot.targetBounds.x
                by = slot.targetBounds.y
                bw = slot.targetBounds.w
                bh = slot.targetBounds.h
            end
            if introActive then
                local drift = 1 - ep
                local spreadX = math.floor(((slot.homeCx or 0.5) - 0.5) * 44 * drift)
                local riseY = math.floor(20 * drift)
                bx = bx + spreadX
                by = by + riseY
            end
            if slot.walkingUntil and now < slot.walkingUntil then
                by = by - math.floor(math.abs(math.sin(now / 95)) * 4)
            end
            slot.bounds = { x = bx, y = by, w = bw, h = bh }
            if slot.panel then
                slot.panel:setPortraitBounds(bx, by, bw, bh)
                if slot.walkingUntil and now >= slot.walkingUntil then
                    slot.walkingUntil = nil
                    if type(slot.panel.setWalking) == "function" then
                        pcall(slot.panel.setWalking, slot.panel, false)
                    end
                    applyMemberStance(slot, self._alertActive == true, slot.isFront == true)
                end
            end
        end
    end
    if self._bgPanStartAt then
        local p = easeOutCubic((now - self._bgPanStartAt) / Stage.GLIDE_MS)
        self._bgPanCurrent = (self._bgPanFrom or 0) + ((self._bgPanTarget or 0) - (self._bgPanFrom or 0)) * p
        if p >= 1 then self._bgPanStartAt = nil end
    end
end

local function installClickBridge(stageSelf, target, slotIndex)
    if not target then return end
    local baseMouseDown = target.onMouseDown
    function target:onMouseDown(mx, my)
        if stageSelf.editMode == true then
            return false
        end
        if stageSelf:selectMemberIndex(slotIndex) then
            return true
        end
        if type(baseMouseDown) == "function" then
            return baseMouseDown(self, mx, my)
        end
        return false
    end
end

function Stage:createAvatarSlot(member, index)
    local panel = PsychopatzPortraitPanel:new(0, 0, 160, 220, {
        showBackground = false,
        showBorder = false,
        faceOnly = false,
        animate = true,
        portraitAnimation = true,
        animSetName = "zombie",
        stateName = "idle",
        zoom = -5.8,
        xOffset = 0,
        yOffset = -0.44,
        padding = 0,
        screenVariant = "none",
    })
    panel:initialise()
    panel:instantiate()
    local spec = cloneSpecAsFullBody(member.portraitSpec)
    local mood = classifyRelationshipMood(member)
    if spec.previewWeaponPose and spec.previewWeaponStance == nil then
        spec.previewWeaponStance = (mood == "hostile" or self._alertActive == true)
            and "aim" or "idle"
    end
    local bound = panel:setTarget(member.character, spec, true)
    if bound == false then
        if panel.modelView and panel.modelView.setVisible then
            panel.modelView:setVisible(false)
        end
        if panel.setVisible then panel:setVisible(false) end
    end
    installClickBridge(self, panel, index)
    installClickBridge(self, panel.modelView, index)
    self:addChild(panel)
    local slot = {
        member = member,
        actorID = tostring(member.actorID or ""),
        role = tostring(member.role or "member"),
        mood = mood,
        displayName = tostring(member.displayName or member.name or "Stranger"),
        panel = panel,
        bounds = { x = 0, y = 0, w = 160, h = 220 },
        cx = 80,
        isFront = false,
        idleTick = 0,
    }
    applyMemberStance(slot, self._alertActive == true, false)
    return slot
end

function Stage:ensureNameplateLayer()
    if not ISPanel or type(ISPanel.new) ~= "function" then return nil end
    self:ensureCRTOverlayLayer()
    if self.nameplateLayer then
        self:removeChild(self.nameplateLayer)
        self:addChild(self.nameplateLayer)
        return self.nameplateLayer
    end
    local stageSelf = self
    local layer = ISPanel:new(0, self.height - Stage.PLATE_RESERVE, self.width, Stage.PLATE_RESERVE)
    layer:initialise()
    layer:instantiate()
    layer.background = false
    layer.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    layer.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    function layer:render()
        local baseAlpha = stageSelf:getContentOpacity()
        if baseAlpha <= 0.001 then return end
        local ep = stageSelf:entranceProgress()
        local alpha = baseAlpha * math.max(0, math.min(1, (ep - 0.18) / 0.82))
        if alpha <= 0.001 then return end
        local accent = stageSelf:getAccentColor()
        local activeID = tostring(stageSelf.activeActorID or "")
        -- Solid grounding bar so model waist/hem blends cleanly with zero overflow.
        self:drawRect(3, 0, math.max(1, self.width - 6), self.height - 2, alpha * 0.94, 0.010, 0.020, 0.022)
        self:drawRect(3, 0, math.max(1, self.width - 6), 1, alpha * 0.55, accent.r, accent.g, accent.b)
        for i = 1, #(stageSelf.slots or {}) do
            local slot = stageSelf.slots[i]
            local b = slot and slot.bounds
            if slot and b then
                local isActive = (slot.actorID == activeID) or (activeID == "" and i == 1)
                local plateW = math.max(118, math.min(196, b.w - 4))
                local plateH = 28
                local cx = slot.cx or (b.x + math.floor(b.w * 0.5))
                local px = math.max(24, math.min(self.width - plateW - 24, cx - math.floor(plateW * 0.5)))
                local py = 6
                slot.plateBounds = { x = px, y = py, w = plateW, h = plateH }
                self:drawRect(px, py, plateW, plateH, alpha * (isActive and 0.96 or 0.72), 0.012, 0.028, 0.026)
                self:drawRectBorder(px, py, plateW, plateH,
                    alpha * (isActive and 0.95 or 0.38), accent.r, accent.g, accent.b)
                if isActive then
                    self:drawRect(px, py, plateW, 2, alpha, accent.r, accent.g, accent.b)
                    -- Measure exact text widths with generous pill spacing.
                    local btnGap = 8
                    local btnY = py + plateH + 6
                    local btnH = 22
                    local talkLabel = "Talk"
                    local viewLabel = "View Character"
                    local tm = getTextManager and getTextManager() or nil
                    local talkW = math.max(66, ((tm and tm.MeasureStringX and tm:MeasureStringX(UIFont.Small, talkLabel)) or (#talkLabel * 7)) + 24)
                    local viewW = math.max(132, ((tm and tm.MeasureStringX and tm:MeasureStringX(UIFont.Small, viewLabel)) or (#viewLabel * 7)) + 26)
                    local totalW = math.max(talkW + btnGap + viewW, plateW + 30)
                    local totalX = math.max(16, math.min(self.width - totalW - 16, cx - math.floor(totalW * 0.5)))
                    viewW = totalW - talkW - btnGap
                    local viewX = totalX + talkW + btnGap
                    slot.talkBounds = { x = totalX, y = btnY, w = talkW, h = btnH }
                    slot.viewCharBounds = { x = viewX, y = btnY, w = viewW, h = btnH }
                    self:drawRect(totalX, btnY, talkW, btnH, alpha * 0.96, 0.05, 0.24, 0.22)
                    self:drawRectBorder(totalX, btnY, talkW, btnH, alpha * 0.95, accent.r, accent.g, accent.b)
                    self:drawTextCentre(talkLabel, totalX + math.floor(talkW * 0.5), btnY + 4,
                        0.98, 1.0, 0.98, alpha, UIFont.Small)
                    self:drawRect(viewX, btnY, viewW, btnH, alpha * 0.94, 0.03, 0.09, 0.11)
                    self:drawRectBorder(viewX, btnY, viewW, btnH, alpha * 0.85, accent.r * 0.85, accent.g * 0.85, accent.b * 0.85)
                    self:drawTextCentre(viewLabel, viewX + math.floor(viewW * 0.5), btnY + 4,
                        0.90, 0.96, 0.96, alpha, UIFont.Small)
                else
                    slot.talkBounds = nil
                    slot.viewCharBounds = nil
                end
                local roleText = string.upper(tostring(slot.role or ""))
                local nameY = roleText ~= "" and (py + 2) or (py + 7)
                self:drawTextCentre(
                    tostring(slot.displayName or "Stranger"),
                    px + math.floor(plateW * 0.5), nameY,
                    isActive and 0.97 or 0.80, isActive and 0.99 or 0.82, isActive and 0.95 or 0.78,
                    alpha, UIFont.Small
                )
                if roleText ~= "" then
                    self:drawTextCentre(
                        roleText,
                        px + math.floor(plateW * 0.5), py + 14,
                        accent.r, accent.g, accent.b,
                        alpha * (isActive and 0.95 or 0.65),
                        UIFont.Tiny or UIFont.Small
                    )
                end
            end
        end
        -- Pagination arrows for squads with > MAX_AVATARS members.
        if stageSelf:pageCount() > 1 then
            self:drawTextCentre("<", 16, 10, accent.r, accent.g, accent.b, alpha, UIFont.Medium or UIFont.Small)
            self:drawTextCentre(">", self.width - 16, 10, accent.r, accent.g, accent.b, alpha, UIFont.Medium or UIFont.Small)
        end
    end
    function layer:onMouseDown(mx, my)
        if stageSelf:pageCount() > 1 then
            if mx <= 28 then return stageSelf:shiftPage(-1) end
            if mx >= self.width - 28 then return stageSelf:shiftPage(1) end
        end
        for i = 1, #(stageSelf.slots or {}) do
            local slot = stageSelf.slots[i]
            local tb = slot and slot.talkBounds
            if tb and mx >= tb.x and mx <= tb.x + tb.w and my >= tb.y and my <= tb.y + tb.h then
                return stageSelf:triggerTalkMember(i)
            end
            local vb = slot and slot.viewCharBounds
            if vb and mx >= vb.x and mx <= vb.x + vb.w and my >= vb.y and my <= vb.y + vb.h then
                return stageSelf:triggerViewCharacter(i)
            end
            local pb = slot and slot.plateBounds
            if pb and mx >= pb.x and mx <= pb.x + pb.w and my >= pb.y and my <= pb.y + pb.h then
                return stageSelf:selectMemberIndex(i)
            end
        end
        return false
    end
    self.nameplateLayer = layer
    self:addChild(layer)
    return layer
end

function Stage:buildSlots()
    for i = 1, #(self.slots or {}) do
        local old = self.slots[i]
        if old and old.panel then
            if old.panel.modelView then
                if old.panel.modelView.javaObject
                    and type(old.panel.modelView.javaObject.setAnimate) == "function"
                then
                    pcall(old.panel.modelView.javaObject.setAnimate, old.panel.modelView.javaObject, false)
                end
                if old.panel.modelView.setVisible then
                    old.panel.modelView:setVisible(false)
                end
            end
            if old.panel.setVisible then old.panel:setVisible(false) end
            self:removeChild(old.panel)
        end
    end
    self.slots = {}
    local visible = self:visibleSlice()
    for i = 1, #visible do
        self.slots[i] = self:createAvatarSlot(visible[i], i)
    end
    self:ensureNameplateLayer()
    self._entranceStartAt = nowMillis()
    self:layoutSlots(false)
    self:stepGlide()
    local activeSlot = self:getActiveSlot()
    if activeSlot and activeSlot.panel and type(activeSlot.panel.setWalking) == "function" then
        activeSlot.walkingUntil = nowMillis() + Stage.ENTRANCE_MS
        pcall(activeSlot.panel.setWalking, activeSlot.panel, true, Stage.ENTRANCE_MS + 60)
    elseif activeSlot then
        applyMemberStance(activeSlot, self._alertActive == true, true)
    end
end

function Stage:createChildren()
    PsychopatzConversationPart.createChildren(self)
    self:resolveBackdrop()
    self:buildSlots()
end

function Stage:getActiveSlot()
    for i = 1, #(self.slots or {}) do
        local s = self.slots[i]
        if s and s.actorID == tostring(self.activeActorID or "") then
            return s, i
        end
    end
    return self.slots[1], 1
end

function Stage:selectMemberIndex(index)
    local slot = self.slots and self.slots[index] or nil
    if not slot then return false end
    if tostring(self.activeActorID or "") == slot.actorID then
        return true
    end
    self.activeActorID = slot.actorID
    self:layoutSlots(true)
    if not slot.walkingUntil then
        applyMemberStance(slot, self._alertActive == true, true)
    end
    if type(self.onSelectMember) == "function" then
        pcall(self.onSelectMember, slot.member, index, slot)
    end
    return true
end

function Stage:triggerTalkMember(index)
    local slot = self.slots and self.slots[index] or self:getActiveSlot()
    if not slot then return false end
    if type(self.onTalkMember) == "function" then
        local ok = pcall(self.onTalkMember, slot.member, index, slot)
        return ok == true
    end
    return false
end

function Stage:triggerViewCharacter(index)
    local slot = self.slots and self.slots[index] or self:getActiveSlot()
    if not slot then return false end
    if type(self.onViewCharacter) == "function" then
        local ok = pcall(self.onViewCharacter, slot.member, index, slot)
        return ok == true
    end
    local cw = PsychopatzCore and PsychopatzCore.CharacterWindow or nil
    if not cw then
        local ok, loaded = pcall(require, "PsychopatzCore/UI/CharacterWindow/PsychopatzCharacterWindow")
        if ok then cw = loaded end
    end
    if cw and type(cw.Open) == "function" then
        cw.Open(slot.actorID, "Info", {
            displayName = slot.displayName,
            role = slot.role,
        })
        return true
    end
    return false
end

function Stage:pushAmbientLine(speakerID, speakerName, text)
    text = tostring(text or "")
    if text == "" then return false end
    local session = self.owner and self.owner.session or nil
    if not session then return false end
    local payload = {
        speakerID = speakerID,
        speakerName = speakerName,
        text = text,
        fallback = text,
        ambient = true,
    }
    if type(session.append) == "function" then
        session:append("npc", payload)
        return true
    elseif type(session.queueMessage) == "function" then
        session:queueMessage("npc", payload)
        return true
    end
    return false
end

function Stage:setActiveActor(actorID, opts)
    local nextID = tostring(actorID or "")
    local changed = nextID ~= "" and tostring(self.activeActorID or "") ~= nextID
    self.activeActorID = nextID
    if changed and #(self.slots or {}) > 0 then
        self:layoutSlots(opts and opts.animate == true)
        local activeSlot = self:getActiveSlot()
        if opts and opts.animate == true and activeSlot then
            applyMemberStance(activeSlot, self._alertActive == true, true)
        end
    end
    return self:getActiveSlot()
end

function Stage:setTitle(title)
    if type(title) == "table" then
        self.title = title
    elseif title ~= nil then
        self.title = { fallback = tostring(title) }
    end
end

function Stage:getScreenVariant()
    if self.temporaryScreenVariant then return self.temporaryScreenVariant end
    if self.screenVariant then return self.screenVariant end
    local settings = PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.Settings or nil
    if settings and type(settings.IsCRTEnabled) == "function" then
        return settings.IsCRTEnabled(true) and "crt" or "subtle"
    end
    return "crt"
end

function Stage:setScreenVariant(variant)
    self.screenVariant = variant
    -- Keep individual actor model panels strictly "none" so no green square
    -- CRT box appears behind/over each character; only the single full-stage
    -- scanline overlay renders across the whole stage.
    for i = 1, #(self.slots or {}) do
        local slot = self.slots[i]
        if slot and slot.panel and slot.panel.setScreenVariant then
            slot.panel:setScreenVariant("none")
        end
    end
end

function Stage:setTemporaryScreenVariant(variant)
    self.temporaryScreenVariant = variant
    self:setScreenVariant(self.screenVariant)
end

function Stage:ensureCRTOverlayLayer()
    if not ISPanel or type(ISPanel.new) ~= "function" then return nil end
    local headerH = tonumber(self.headerHeight) or 24
    local w = math.max(1, self.width - 6)
    local h = math.max(1, self.height - headerH - 4 - Stage.PLATE_RESERVE)
    if self.crtOverlayLayer then
        self.crtOverlayLayer:setX(3)
        self.crtOverlayLayer:setY(headerH + 2)
        self.crtOverlayLayer:setWidth(w)
        self.crtOverlayLayer:setHeight(h)
        self:removeChild(self.crtOverlayLayer)
        self:addChild(self.crtOverlayLayer)
        return self.crtOverlayLayer
    end
    local stageSelf = self
    local layer = ISPanel:new(3, headerH + 2, w, h)
    layer:initialise()
    layer:instantiate()
    layer.background = false
    layer.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    layer.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    layer.crtTexture = getTexture and getTexture("media/ui/Effects/crt.png") or nil
    function layer:onMouseDown() return false end
    function layer:render()
        local variant = stageSelf:getScreenVariant()
        if variant == "none" then return end
        local baseAlpha = stageSelf:getContentOpacity()
        if baseAlpha <= 0.001 then return end
        local settings = PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.Settings or nil
        local intensity = (settings and type(settings.GetCRTIntensity) == "function")
            and settings.GetCRTIntensity(true) or 1.0
        local time = tonumber(getTimeInMillis and getTimeInMillis() or 0) or 0
        if variant == "crt" then
            local flicker = 0.92 + math.sin(time / 83) * 0.05 + math.sin(time / 211) * 0.03
            local lineAlpha = math.max(0, math.min(0.32, 0.16 * intensity * flicker * baseAlpha))
            local step = 3
            for sy = 0, self.height - 1, step do
                self:drawRect(0, sy, self.width, 1, lineAlpha, 0, 0, 0)
            end
            local scanY = math.floor((time / 7) % math.max(1, self.height))
            local barAlpha = math.max(0, math.min(0.35, 0.14 * intensity * baseAlpha))
            self:drawRect(0, scanY, self.width, 2, barAlpha, 0.42, 0.88, 0.78)
        else
            local lineAlpha = math.max(0, math.min(0.12, 0.06 * baseAlpha))
            for sy = 0, self.height - 1, 4 do
                self:drawRect(0, sy, self.width, 1, lineAlpha, 0, 0, 0)
            end
        end
    end
    self:addChild(layer)
    self.crtOverlayLayer = layer
    return layer
end

function Stage:updateMemberDisplayName(actorID, displayName)
    local key = tostring(actorID or "")
    if key == "" or not displayName or tostring(displayName) == "" then return false end
    local text = tostring(displayName)
    local baseName, roleLabel = string.match(text, "^(.-)%s*|%s*(.+)$")
    if not baseName or baseName == "" then
        baseName, roleLabel = string.match(text, "^(.-)%s*·%s*(.+)$")
    end
    if not baseName or baseName == "" then
        baseName = text
        roleLabel = nil
    end
    local updated = false
    for i = 1, #(self.members or {}) do
        if tostring(self.members[i].actorID or "") == key then
            self.members[i].displayName = baseName
            if roleLabel ~= nil then self.members[i].role = roleLabel end
            updated = true
        end
    end
    for i = 1, #(self.slots or {}) do
        if self.slots[i].actorID == key then
            self.slots[i].displayName = baseName
            if roleLabel ~= nil then self.slots[i].role = roleLabel end
            updated = true
        end
    end
    return updated
end

function Stage:setAnimationsPaused(paused)
    paused = paused == true
    if self._animationsPaused == paused then return end
    self._animationsPaused = paused
    for i = 1, #(self.slots or {}) do
        local p = self.slots[i] and self.slots[i].panel or nil
        if p and p.modelView and p.modelView.javaObject
            and type(p.modelView.javaObject.setAnimate) == "function"
        then
            pcall(p.modelView.javaObject.setAnimate, p.modelView.javaObject, not paused)
        end
    end
end

function Stage:onPartResize()
    PsychopatzConversationPart.onPartResize(self)
    self:ensureCRTOverlayLayer()
    self:layoutSlots(false)
end

function Stage:setTarget(character, spec)
    local slot = self:getActiveSlot()
    if slot and slot.panel then
        slot.panel:setTarget(character, cloneSpecAsFullBody(spec), false)
        slot.panel:setViewRegion("torso", false, false)
    end
end

function Stage:prerender()
    local shouldPause = (self.isVisible and not self:isVisible())
        or (self.owner and (self.owner.closing == true or self.owner.paused == true or self.owner.suspended == true))
    self:setAnimationsPaused(shouldPause)
    PsychopatzConversationPart.prerender(self)
    local alpha = self:getContentOpacity()
    if alpha <= 0.001 then return end
    if not shouldPause then
        self:stepGlide()
        self:refreshEnvironment(false)
        self:refreshThreatState(false)
        self:stepIdleBehaviors()
    end
    local headerH = self.headerHeight or 24
    local bgX, bgY = 3, headerH + 1
    local bgW = math.max(1, self.width - 6)
    local bgH = math.max(1, self.height - headerH - 4)
    local bd = Backdrop or (PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.Backdrop)
    local ep = self:entranceProgress()
    local accent = self:getAccentColor()
    local overscan = math.floor(bgW * 0.12)
    local introDrift = (1 - ep) * 0.025
    local panX = math.floor(((self._bgPanCurrent or 0) + introDrift) * bgW)
    local activeSlot = self:getActiveSlot()
    local spotW = math.floor(bgW * 0.28)
    local spotCx = (activeSlot and activeSlot.cx) or math.floor(self.width * 0.5)
    if bd and type(bd.Draw) == "function" and self.backdropState then
        local opts = self._backdropDrawOpts
        local spot = opts.spotlight
        opts.paused = shouldPause
        opts.entranceProgress = ep
        opts.overscan = overscan
        opts.panX = panX
        opts.bottomOffset = Stage.PLATE_RESERVE
        opts.staticAlphaScale = 0.94
        opts.useForeground = true
        spot.cx = spotCx
        spot.width = spotW
        spot.accent = accent
        bd.Draw(self, self.backdropState, bgX, bgY, bgW, bgH, alpha, opts)
    end
    if not self.backdropState or self.backdropState.exposure ~= "remote" then
        self:drawGroundShadows(bgY + bgH - Stage.PLATE_RESERVE, alpha)
    end
    for i = 1, #(self.slots or {}) do
        local slot = self.slots[i]
        if slot and slot.panel and slot.panel.refreshAnimationState then
            slot.panel:refreshAnimationState()
        end
    end
end

function Stage:drawGroundShadows(_, alpha)
    if not self.drawRect or alpha <= 0.001 then return end
    local slots = self.slots
    if not slots or #slots == 0 then return end
    local now = nowMillis()
    for i = 1, #slots do
        local slot = slots[i]
        local b = slot and slot.bounds
        if b then
            local isFront = slot.isFront == true
            local walkPulse = 1.0
            if slot.walkingUntil and now < slot.walkingUntil then
                walkPulse = 1.0 + math.abs(math.sin(now / 95)) * 0.12
            end
            local cx = b.x + math.floor(b.w * 0.5)
            -- Pin shadow center strictly BELOW Backdrop seamY so NPCs never float on walls!
            local bd = Backdrop or (PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.Backdrop)
            local seamY = (bd and type(bd.GetFloorSeamY) == "function" and self.backdropState)
                and bd.GetFloorSeamY(self.backdropState, (self.headerHeight or 24) + 1, math.max(1, self.width - 6), math.max(1, self.height - (self.headerHeight or 24) - 4), Stage.PLATE_RESERVE)
                or (b.y + math.floor(b.h * 0.75))
            local footY = math.max(seamY + (isFront and 14 or 6), b.y + math.floor(b.h * (isFront and 0.94 or 0.82)))
            footY = math.min(b.y + b.h - 2, footY)
            local baseW = math.floor(b.w * (isFront and 0.34 or 0.27) * walkPulse)
            local baseA = alpha * (isFront and 0.38 or 0.28)
            self:drawRect(cx - math.floor(baseW * 0.5), footY - 2, baseW, 4, baseA * 0.42, 0.01, 0.01, 0.02)
            local midW = math.floor(baseW * 0.72)
            self:drawRect(cx - math.floor(midW * 0.5), footY - 3, midW, 6, baseA * 0.62, 0.01, 0.01, 0.02)
            local coreW = math.floor(baseW * 0.44)
            self:drawRect(cx - math.floor(coreW * 0.5), footY - 1, coreW, 3, baseA * 0.85, 0.0, 0.0, 0.01)
        end
    end
end

function Stage:render()
    ISPanel.render(self)
    local alpha = self:getContentOpacity()
    if alpha <= 0.001 or not self.backdropState then return end
    local bd = Backdrop or (PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.Backdrop)
    if bd and type(bd.DrawForeground) == "function" then
        local headerH = self.headerHeight or 24
        bd.DrawForeground(self, self.backdropState, 3, headerH + 1, math.max(1, self.width - 6), math.max(1, self.height - headerH - 4), alpha, self._backdropDrawOpts)
    end
end

function Stage:onMouseDown(x, y)
    if self.editMode == true then
        return PsychopatzConversationPart.onMouseDown(self, x, y)
    end
    for i = 1, #(self.slots or {}) do
        local slot = self.slots[i]
        local b = slot and slot.bounds
        if b and x >= b.x and x <= b.x + b.w and y >= b.y and y <= b.y + b.h then
            return self:selectMemberIndex(i)
        end
    end
    return PsychopatzConversationPart.onMouseDown(self, x, y)
end

function Stage:new(x, y, width, height, options)
    options = options or {}
    options.partID = "portrait"
    options.minimumWidth = options.minimumWidth or 320
    options.minimumHeight = options.minimumHeight or 200
    options.title = options.title or { fallback = "ENCOUNTER" }
    local o = PsychopatzConversationPart.new(self, x, y, width, height, options)
    setmetatable(o, self)
    self.__index = self
    o.members = type(options.members) == "table" and options.members or {}
    o.activeActorID = tostring(options.activeActorID
        or (o.members[1] and o.members[1].actorID) or "")
    o.pageIndex = 1
    o.backgroundID = options.backgroundID or "auto"
    o.onSelectMember = options.onSelectMember
    o.onTalkMember = options.onTalkMember
    o.onViewCharacter = options.onViewCharacter
    o.slots = {}
    o._bgPanCurrent = 0
    o._bgPanTarget = 0
    o._backdropDrawOpts = {
        paused = false,
        entranceProgress = 1,
        overscan = 0,
        panX = 0,
        bottomOffset = Stage.PLATE_RESERVE,
        staticAlphaScale = 0.94,
        spotlight = { cx = 0, width = 0, accent = nil },
    }
    local bd = Backdrop or (PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.Backdrop)
    if bd and type(bd.NewState) == "function" then
        o.backdropState = bd.NewState()
        o.atmosphereState = o.backdropState.atmosphereState
    else
        local atm = Atmosphere or (PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.Atmosphere)
        if atm and type(atm.NewState) == "function" then
            o.atmosphereState = atm.NewState()
        end
    end
    o.portrait = {
        pulseSpeech = function(_, text)
            local active = o:getActiveSlot()
            if active and active.panel and active.panel.pulseSpeech then
                active.panel:pulseSpeech(text)
            end
        end,
        playAnimation = function(_, animID, durationMs)
            local active = o:getActiveSlot()
            if active and active.panel and active.panel.playAnimation then
                return active.panel:playAnimation(animID, durationMs)
            end
            return false
        end,
    }
    return o
end

return Stage
