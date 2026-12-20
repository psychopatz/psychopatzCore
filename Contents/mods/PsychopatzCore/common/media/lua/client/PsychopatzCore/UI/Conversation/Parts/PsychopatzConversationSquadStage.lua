-- Reusable panoramic squad stage for abstract/remote encounters.
--
-- Composes PsychopatzCore.Conversation.Backgrounds + up to MAX_AVATARS full-body
-- PsychopatzPortraitPanel slots inside the existing PsychopatzConversationView
-- so abstract squads (e.g. DTAbstract merchant + guards) get live animated
-- avatars, time-of-day backdrop, click-to-select switching, and knowledge-gated
-- nameplates without creating a second conversation window.

require "PsychopatzCore/UI/Components/PsychopatzPortraitPanel"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackgrounds"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPart"

PsychopatzConversationSquadStage = PsychopatzConversationPart:derive(
    "PsychopatzConversationSquadStage"
)

local Stage = PsychopatzConversationSquadStage
local Conversation = PsychopatzCore.Conversation
local Backgrounds = Conversation.Backgrounds

Stage.MAX_AVATARS = 4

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
    -- Render back-row slots first visually; active slot sits slightly in front.
    for i = 1, count do
        local slot = self.slots[i]
        local f = layout[i] or layout[#layout]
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
    if slot.panel and slot.panel.playAnimation then
        slot.panel:playAnimation("greeting.wavehi", 1400)
    end
    if type(self.onSelectMember) == "function" then
        pcall(self.onSelectMember, slot.member, index, slot)
    end
    return true
end

function Stage:setActiveActor(actorID)
    self.activeActorID = tostring(actorID or "")
    return self:getActiveSlot()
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
    local headerH = self.headerHeight or 24
    if self._backgroundTexture and self.drawTextureScaled then
        local tint = self._backgroundTint or { r = 1, g = 1, b = 1 }
        self:drawTextureScaled(
            self._backgroundTexture,
            3, headerH + 1,
            math.max(1, self.width - 6),
            math.max(1, self.height - headerH - 4),
            alpha * 0.92, tint.r, tint.g, tint.b
        )
        -- Subtle ground-plane vignette so full-body avatars feel grounded.
        self:drawRect(
            3, self.height - math.floor(self.height * 0.24),
            math.max(1, self.width - 6),
            math.floor(self.height * 0.24) - 3,
            alpha * 0.42, 0.01, 0.02, 0.02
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
