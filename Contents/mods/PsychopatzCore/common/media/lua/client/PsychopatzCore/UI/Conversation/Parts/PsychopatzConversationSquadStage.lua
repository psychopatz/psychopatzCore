-- Reusable panoramic squad stage for abstract/remote encounters.
--
-- Composes PsychopatzCore.Conversation.Backgrounds + up to MAX_AVATARS full-body
-- PsychopatzPortraitPanel slots inside the existing PsychopatzConversationView
-- so abstract squads (e.g. DTAbstract merchant + guards) get live animated
-- avatars, time-of-day backdrop, click-to-select switching, and knowledge-gated
-- nameplates without creating a second conversation window.

require "PsychopatzCore/UI/Components/PsychopatzPortraitPanel"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackgrounds"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationAtmosphere"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPart"

PsychopatzConversationSquadStage = PsychopatzConversationPart:derive(
    "PsychopatzConversationSquadStage"
)

local Stage = PsychopatzConversationSquadStage
local Conversation = PsychopatzCore.Conversation
local Backgrounds = Conversation.Backgrounds
local Atmosphere = Conversation.Atmosphere

Stage.MAX_AVATARS = 4
Stage.THREAT_REFRESH_MS = 1500
Stage.THREAT_RADIUS = 14
Stage.MAX_ZOMBIE_SCAN = 32

-- Normalized formation slots for 1..4 visible avatars.
-- Primary/selected leader stands front-center slightly larger; guards flank behind.
local FORMATIONS = {
    [1] = {
        { cx = 0.50, w = 0.36, h = 0.88, yBottom = 0.90, front = true },
    },
    [2] = {
        { cx = 0.38, w = 0.32, h = 0.88, yBottom = 0.90, front = true },
        { cx = 0.66, w = 0.28, h = 0.78, yBottom = 0.86, front = false },
    },
    [3] = {
        { cx = 0.50, w = 0.32, h = 0.88, yBottom = 0.90, front = true },
        { cx = 0.24, w = 0.26, h = 0.76, yBottom = 0.85, front = false },
        { cx = 0.76, w = 0.26, h = 0.76, yBottom = 0.85, front = false },
    },
    [4] = {
        { cx = 0.50, w = 0.30, h = 0.88, yBottom = 0.90, front = true },
        { cx = 0.22, w = 0.24, h = 0.76, yBottom = 0.85, front = false },
        { cx = 0.78, w = 0.24, h = 0.76, yBottom = 0.85, front = false },
        { cx = 0.36, w = 0.22, h = 0.70, yBottom = 0.82, front = false },
    },
}

local function cloneSpecAsFullBody(spec)
    local out = {}
    for k, v in pairs(type(spec) == "table" and spec or {}) do
        out[k] = v
    end
    out.faceOnly = false
    return out
end

local function orderedMembers(members, activeActorID)
    local list = {}
    local activeEntry = nil
    for i = 1, #(members or {}) do
        local m = members[i]
        if type(m) == "table" then
            if activeActorID and tostring(m.actorID or "") == tostring(activeActorID) and not activeEntry then
                activeEntry = m
            else
                list[#list + 1] = m
            end
        end
    end
    local ordered = {}
    if activeEntry then ordered[#ordered + 1] = activeEntry end
    for i = 1, #list do
        if #ordered >= Stage.MAX_AVATARS then break end
        ordered[#ordered + 1] = list[i]
    end
    return ordered
end

local function nowMillis()
    return (getTimeInMillis and tonumber(getTimeInMillis())) or 0
end

local function detectNearbyZombieThreat(radius)
    local player = (getSpecificPlayer and getSpecificPlayer(0))
        or (getPlayer and getPlayer() or nil)
    if not player then return false, nil end
    local px = player.getX and tonumber(player:getX()) or nil
    local py = player.getY and tonumber(player:getY()) or nil
    if not px or not py then return false, nil end
    local cell = player.getCell and player:getCell() or nil
    local list = cell and cell.getZombieList and cell:getZombieList() or nil
    if not list or type(list.size) ~= "function" then return false, nil end
    local r = tonumber(radius) or Stage.THREAT_RADIUS
    local rSq = r * r
    local count = math.min(tonumber(list:size()) or 0, Stage.MAX_ZOMBIE_SCAN)
    local nearestSq = nil
    for i = 0, count - 1 do
        local z = list:get(i)
        if z and z.getX and z.getY then
            local dx = (tonumber(z:getX()) or 0) - px
            local dy = (tonumber(z:getY()) or 0) - py
            local dSq = dx * dx + dy * dy
            if dSq <= rSq and (not nearestSq or dSq < nearestSq) then
                nearestSq = dSq
            end
        end
    end
    if nearestSq then
        return true, math.sqrt(nearestSq)
    end
    return false, nil
end

function Stage:refreshEnvironment(force)
    local atm = Atmosphere or (PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.Atmosphere)
    if not atm or type(atm.Refresh) ~= "function" then return nil end
    if not self.atmosphereState then self.atmosphereState = atm.NewState() end
    local spec = self.owner and self.owner.spec or nil
    atm.Refresh(self.atmosphereState, self._backgroundTint, spec, force)
    self._env = self.atmosphereState.env
    self._effectiveTint = self.atmosphereState.effectiveTint
    self._envLabel = self.atmosphereState.label
    return self._env
end

function Stage:applyAlertStance(alertActive)
    for i = 1, #(self.slots or {}) do
        local slot = self.slots[i]
        local p = slot and slot.panel or nil
        if p then
            if p.weaponPoseActive and type(p.setWeaponPreviewAttacking) == "function" then
                pcall(p.setWeaponPreviewAttacking, p, alertActive)
            elseif alertActive and slot.role ~= "merchant" and type(p.playAnimation) == "function" then
                p:playAnimation("reaction.thumbsdown", 1600)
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

function Stage:layoutSlots()
    local count = #self.slots
    if count == 0 then return end
    local layout = FORMATIONS[math.min(count, Stage.MAX_AVATARS)] or FORMATIONS[1]
    local headerH = self.headerHeight or 24
    local innerTop = headerH + 4
    local plateReserve = 36
    local innerH = math.max(64, self.height - innerTop - plateReserve - 4)
    local activeID = tostring(self.activeActorID or "")
    -- Map formation slot 1 (front-center) to the active speaker in-place so
    -- switching speakers never destroys or recreates UI3DModel instances.
    local activeSlotIdx = 1
    for i = 1, count do
        if self.slots[i] and self.slots[i].actorID == activeID then
            activeSlotIdx = i
            break
        end
    end
    local formationOrder = {}
    formationOrder[activeSlotIdx] = 1
    local nextPos = 2
    for i = 1, count do
        if i ~= activeSlotIdx then
            formationOrder[i] = nextPos
            nextPos = nextPos + 1
        end
    end
    for i = 1, count do
        local slot = self.slots[i]
        local f = layout[formationOrder[i]] or layout[#layout]
        local w = math.max(64, math.floor(self.width * f.w))
        local h = math.max(64, math.floor(innerH * f.h))
        local x = math.floor(self.width * f.cx - w * 0.5)
        local y = innerTop + math.floor(innerH * f.yBottom - h)
        slot.bounds = { x = x, y = y, w = w, h = h }
        slot.isFront = f.front == true
        if slot.panel then
            slot.panel:setPortraitBounds(x, y, w, h)
        end
    end
end

function Stage:createAvatarSlot(member, index)
    local panel = PsychopatzPortraitPanel:new(0, 0, 120, 180, {
        showBackground = false,
        showBorder = false,
        faceOnly = false,
        animate = true,
        portraitAnimation = true,
        animSetName = "zombie",
        stateName = "idle",
        zoom = -3,
        xOffset = 0,
        yOffset = 0,
        padding = 0,
        screenVariant = "none",
    })
    panel:initialise()
    panel:instantiate()
    local spec = cloneSpecAsFullBody(member.portraitSpec)
    panel:setTarget(member.character, spec, true)
    panel:setViewRegion("body", true, false)
    -- Keep mouse clicks flowing to the squad stage so clicking any avatar selects it.
    local stageSelf = self
    local slotIndex = index
    local baseMouseDown = panel.onMouseDown
    function panel:onMouseDown(mx, my)
        if stageSelf:selectMemberIndex(slotIndex) then
            return true
        end
        if type(baseMouseDown) == "function" then
            return baseMouseDown(self, mx, my)
        end
        return false
    end
    self:addChild(panel)
    return {
        member = member,
        actorID = tostring(member.actorID or ""),
        role = tostring(member.role or "member"),
        displayName = tostring(member.displayName or member.name or "Stranger"),
        panel = panel,
        bounds = { x = 0, y = 0, w = 120, h = 180 },
        isFront = false,
    }
end

function Stage:buildSlots()
    for i = 1, #(self.slots or {}) do
        local old = self.slots[i]
        if old and old.panel then
            if old.panel.modelView and old.panel.modelView.javaObject
                and type(old.panel.modelView.javaObject.setAnimate) == "function"
            then
                pcall(old.panel.modelView.javaObject.setAnimate, old.panel.modelView.javaObject, false)
            end
            self:removeChild(old.panel)
        end
    end
    self.slots = {}
    local visible = orderedMembers(self.members, self.activeActorID)
    -- Add back slots first, primary/front slot last so front avatar draws on top.
    for i = #visible, 1, -1 do
        local slot = self:createAvatarSlot(visible[i], i)
        self.slots[i] = slot
    end
    self:layoutSlots()
    -- Trigger a friendly greeting wave on the active leader when the scene opens.
    local activeSlot = self:getActiveSlot()
    if activeSlot and activeSlot.panel and activeSlot.panel.playAnimation then
        activeSlot.panel:playAnimation("greeting.wavehi", 2200)
    end
end

function Stage:createChildren()
    PsychopatzConversationPart.createChildren(self)
    self:resolveBackdrop()
    self:buildSlots()
end

function Stage:getActiveSlot()
    for i = 1, #self.slots do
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
    self:layoutSlots()
    if slot.panel and slot.panel.playAnimation then
        slot.panel:playAnimation("greeting.wavehi", 1400)
    end
    if type(self.onSelectMember) == "function" then
        pcall(self.onSelectMember, slot.member, index, slot)
    end
    return true
end

function Stage:setActiveActor(actorID, opts)
    local nextID = tostring(actorID or "")
    local changed = nextID ~= "" and tostring(self.activeActorID or "") ~= nextID
    self.activeActorID = nextID
    if changed and #(self.slots or {}) > 0 then
        self:layoutSlots()
        local activeSlot = self:getActiveSlot()
        if opts and opts.animate == true and activeSlot and activeSlot.panel
            and activeSlot.panel.playAnimation
        then
            activeSlot.panel:playAnimation("greeting.wavehi", 1400)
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

function Stage:setScreenVariant()
    -- Compatibility stub with ConversationPortrait part API.
end

function Stage:updateMemberDisplayName(actorID, displayName)
    local key = tostring(actorID or "")
    if key == "" or not displayName or tostring(displayName) == "" then
        return false
    end
    local updated = false
    for i = 1, #(self.members or {}) do
        if tostring(self.members[i].actorID or "") == key then
            self.members[i].displayName = tostring(displayName)
            updated = true
        end
    end
    for i = 1, #(self.slots or {}) do
        if self.slots[i].actorID == key then
            self.slots[i].displayName = tostring(displayName)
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
    self:layoutSlots()
end

function Stage:setTemporaryScreenVariant()
    -- Compatibility stub with ConversationPortrait part API.
end

function Stage:setTarget(character, spec)
    -- Update active member descriptor if caller refreshes speaker state.
    local slot = self:getActiveSlot()
    if slot and slot.panel then
        slot.panel:setTarget(character, cloneSpecAsFullBody(spec), false)
        slot.panel:setViewRegion("body", false, false)
    end
end

function Stage:prerender()
    local shouldPause = (self.isVisible and not self:isVisible())
        or (self.owner and (self.owner.closing == true or self.owner.paused == true))
    self:setAnimationsPaused(shouldPause)
    PsychopatzConversationPart.prerender(self)
    local alpha = self:getContentOpacity()
    if alpha <= 0.001 then return end
    if not shouldPause then
        self:refreshEnvironment(false)
        self:refreshThreatState(false)
    end
    local headerH = self.headerHeight or 24
    if self._backgroundTexture and self.drawTextureScaled then
        local tint = self._effectiveTint or self._backgroundTint or { r = 1, g = 1, b = 1 }
        local bgX, bgY = 3, headerH + 1
        local bgW = math.max(1, self.width - 6)
        local bgH = math.max(1, self.height - headerH - 4)
        self:drawTextureScaled(
            self._backgroundTexture,
            bgX, bgY, bgW, bgH,
            alpha * 0.92, tint.r, tint.g, tint.b
        )
        -- Subtle ground-plane vignette so full-body avatars feel grounded.
        local groundH = math.floor(self.height * 0.24)
        self:drawRect(
            bgX, self.height - groundH,
            bgW, math.max(1, groundH - 3),
            alpha * 0.42, 0.01, 0.02, 0.02
        )
        local atm = Atmosphere or (PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.Atmosphere)
        if atm and type(atm.StepAndDraw) == "function" and self.atmosphereState then
            atm.StepAndDraw(self, self.atmosphereState, bgX, bgY, bgW, bgH, alpha, shouldPause, {
                bottomOffset = 36,
            })
        end
    end
    if self._alertActive then
        local pulse = 0.55 + math.abs(math.sin(nowMillis() / 280)) * 0.45
        self:drawRect(
            3, self.height - 6,
            math.max(1, self.width - 6), 3,
            alpha * 0.72 * pulse, 0.92, 0.24, 0.20
        )
    end
    for i = 1, #(self.slots or {}) do
        local slot = self.slots[i]
        if slot and slot.panel and slot.panel.refreshAnimationState then
            slot.panel:refreshAnimationState()
        end
    end
end

function Stage:render()
    ISPanel.render(self)
    local alpha = self:getContentOpacity()
    if alpha <= 0.001 then return end
    local accent = self:getAccentColor()
    local activeID = tostring(self.activeActorID or "")
    for i = 1, #(self.slots or {}) do
        local slot = self.slots[i]
        local b = slot and slot.bounds
        if slot and b then
            local isActive = (slot.actorID == activeID) or (activeID == "" and i == 1)
            local plateW = math.max(82, math.min(150, b.w - 8))
            local plateH = 30
            local px = b.x + math.floor((b.w - plateW) * 0.5)
            local py = math.min(self.height - plateH - 6, b.y + b.h + 4)
            self:drawRect(px, py, plateW, plateH, alpha * (isActive and 0.90 or 0.68), 0.01, 0.025, 0.022)
            self:drawRectBorder(px, py, plateW, plateH,
                alpha * (isActive and 0.95 or 0.35),
                accent.r, accent.g, accent.b)
            if isActive then
                self:drawRect(px, py, plateW, 2, alpha, accent.r, accent.g, accent.b)
            end
            self:drawTextCentre(
                tostring(slot.displayName or "Stranger"),
                px + math.floor(plateW * 0.5),
                py + 3,
                isActive and 0.96 or 0.78,
                isActive and 0.98 or 0.80,
                isActive and 0.94 or 0.76,
                alpha, UIFont.Small
            )
            self:drawTextCentre(
                string.upper(tostring(slot.role or "")),
                px + math.floor(plateW * 0.5),
                py + 16,
                accent.r, accent.g, accent.b,
                alpha * (isActive and 0.95 or 0.65),
                UIFont.Tiny or UIFont.Small
            )
        end
    end
    -- Compact status chips (weather/night + zombie proximity ALERT) in top-right header.
    local chipRight = self.width - 10
    if self._alertActive then
        local chipW = 54
        local chipX = chipRight - chipW
        self:drawRect(chipX, 4, chipW, 16, alpha * 0.88, 0.36, 0.07, 0.06)
        self:drawRectBorder(chipX, 4, chipW, 16, alpha * 0.95, 0.95, 0.30, 0.24)
        self:drawTextCentre("ALERT", chipX + math.floor(chipW * 0.5), 5,
            1.0, 0.82, 0.78, alpha, UIFont.Tiny or UIFont.Small)
        chipRight = chipX - 6
    end
    if self._envLabel then
        local chipW = 52
        local chipX = chipRight - chipW
        self:drawRect(chipX, 4, chipW, 16, alpha * 0.75, 0.03, 0.05, 0.06)
        self:drawRectBorder(chipX, 4, chipW, 16, alpha * 0.70, accent.r, accent.g, accent.b)
        self:drawTextCentre(self._envLabel, chipX + math.floor(chipW * 0.5), 5,
            0.86, 0.92, 0.90, alpha, UIFont.Tiny or UIFont.Small)
    end
end

function Stage:onMouseDown(x, y)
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
    options.title = options.title or {
        fallback = "ENCOUNTER",
    }
    local o = PsychopatzConversationPart.new(self, x, y, width, height, options)
    setmetatable(o, self)
    self.__index = self
    o.members = type(options.members) == "table" and options.members or {}
    o.activeActorID = tostring(options.activeActorID
        or (o.members[1] and o.members[1].actorID) or "")
    o.backgroundID = options.backgroundID or "auto"
    o.onSelectMember = options.onSelectMember
    o.slots = {}
    local atm = Atmosphere or (PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.Atmosphere)
    if atm and type(atm.NewState) == "function" then
        o.atmosphereState = atm.NewState()
    end
    -- Adapter table matching PsychopatzConversationPortrait.portrait so
    -- ConversationSession:append(...) automatically drives speaking/reaction anims.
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
