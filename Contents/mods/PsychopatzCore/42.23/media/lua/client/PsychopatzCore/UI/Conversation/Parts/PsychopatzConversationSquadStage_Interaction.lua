-- Overlay layers, avatar interaction, speech pulses, and rendering for SquadStage.

local Stage = PsychopatzConversationSquadStage
local Conversation = PsychopatzCore.Conversation
local Backdrop = Conversation.Backdrop
local Overlay = Conversation.SquadStageOverlay
local Internal = Stage.Internal
local nowMillis = Internal.nowMillis
local applyMemberStance = Internal.applyMemberStance

function Stage:ensureNameplateLayer()
    if not ISPanel or type(ISPanel.new) ~= "function" then return nil end
    self:ensureCRTOverlayLayer()
    local headerH = tonumber(self.headerHeight) or 24
    local innerTop = headerH + 2
    local innerH = math.max(80, self.height - innerTop - Stage.PLATE_RESERVE)
    if self.nameplateLayer then
        self.nameplateLayer:setX(0)
        self.nameplateLayer:setY(innerTop)
        self.nameplateLayer:setWidth(self.width)
        self.nameplateLayer:setHeight(innerH)
        self:removeChild(self.nameplateLayer)
        self:addChild(self.nameplateLayer)
        return self.nameplateLayer
    end
    local stageSelf = self
    local layer = ISPanel:new(0, innerTop, self.width, innerH)
    layer:initialise()
    layer:instantiate()
    layer.background = false
    layer.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    layer.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    function layer:render()
        local ov = Overlay or (PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.SquadStageOverlay)
        if ov and type(ov.Render) == "function" then ov.Render(self, stageSelf) end
    end
    function layer:onMouseMove(dx, dy)
        local ov = Overlay or (PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.SquadStageOverlay)
        if ov and type(ov.OnMouseMove) == "function" then ov.OnMouseMove(self, stageSelf, dx, dy) end
    end
    function layer:onMouseMoveOutside()
        local ov = Overlay or (PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.SquadStageOverlay)
        if ov and type(ov.OnMouseMoveOutside) == "function" then ov.OnMouseMoveOutside(stageSelf) end
    end
    function layer:onMouseDown(mx, my)
        local ov = Overlay or (PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.SquadStageOverlay)
        if ov and type(ov.OnMouseDown) == "function" then return ov.OnMouseDown(self, stageSelf, mx, my) end
        return false
    end
    self.nameplateLayer = layer
    self:addChild(layer)
    return layer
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
            for sy = 0, self.height - 1, 3 do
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

function Stage:getActiveSlot()
    for i = 1, #(self.slots or {}) do
        local s = self.slots[i]
        if s and s.actorID == tostring(self.activeActorID or "") then
            return s, i
        end
    end
    return self.slots[1], 1
end

function Stage:closeActionMenu(immediate)
    if self.actionMenuOpen == true and immediate ~= true then
        self._closingSlot = self:getActiveSlot()
        self._menuCloseAt = nowMillis()
    else
        self._closingSlot = nil
        self._menuCloseAt = nil
    end
    self.actionMenuOpen = false
    self._hoveredAction = nil
end

function Stage:onAvatarClicked(index)
    local slot = self.slots and self.slots[index] or nil
    if not slot then return false end
    if type(self.yieldAmbientBanter) == "function" then self:yieldAmbientBanter() end
    local alreadyActive = tostring(self.activeActorID or "") == slot.actorID
    if alreadyActive then
        if self.actionMenuOpen then
            self:closeActionMenu()
        else
            self._closingSlot = nil
            self._menuCloseAt = nil
            self.actionMenuOpen = true
            self._menuOpenAt = nowMillis()
        end
        return true
    end
    self:selectMemberIndex(index)
    self._closingSlot = nil
    self._menuCloseAt = nil
    self.actionMenuOpen = true
    self._menuOpenAt = nowMillis()
    return true
end

function Stage:selectMemberIndex(index)
    local slot = self.slots and self.slots[index] or nil
    if not slot then return false end
    if tostring(self.activeActorID or "") == slot.actorID then return true end
    if type(self.yieldAmbientBanter) == "function" then self:yieldAmbientBanter() end
    self.activeActorID = slot.actorID
    self:layoutSlots(true)
    if not slot.walkingUntil and not slot.standUpUntil then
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

function Stage:pulseSpeech(actorID, text, explicitGesture)
    local key = tostring(actorID or self.activeActorID or "")
    local slot = nil
    if key ~= "" then
        for i = 1, #(self.slots or {}) do
            if self.slots[i] and self.slots[i].actorID == key then
                slot = self.slots[i]
                break
            end
        end
    end
    if not slot then slot = self:getActiveSlot() end
    if not slot then return false end
    slot.lastSpokenAt = nowMillis()
    if slot.panel and type(slot.panel.pulseSpeech) == "function" then
        pcall(slot.panel.pulseSpeech, slot.panel, tostring(text or ""), explicitGesture)
    end
    return true
end

function Stage:pushAmbientLine(speakerID, speakerName, text)
    text = tostring(text or "")
    if text == "" then return false end
    local host = self.owner and self.owner.host or nil
    if host and type(host.mirrorAmbientLine) == "function" then
        local ok = host:mirrorAmbientLine(speakerID, speakerName, text, {
            source = "squad_ambient",
            skipInlineOverhead = true,
        })
        return ok == true
    end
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
        self:pulseSpeech(speakerID, text)
        return true
    elseif type(session.queueMessage) == "function" then
        session:queueMessage("npc", payload)
        self:pulseSpeech(speakerID, text)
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

function Stage:prerender()
    local shouldPause = (self.isVisible and not self:isVisible())
        or (self.owner and (self.owner.closing == true or self.owner.paused == true or self.owner.suspended == true))
    self:setAnimationsPaused(shouldPause)
    PsychopatzConversationPart.prerender(self)
    local alpha = self:getContentOpacity()
    if alpha <= 0.001 then return end
    if not shouldPause then
        local now = nowMillis()
        if type(self.stepSlotPostureTransitions) == "function" then
            self:stepSlotPostureTransitions(now)
        end
        self:stepGlide()
        self:refreshEnvironment(false)
        self:refreshThreatState(false)
        self:stepIdleBehaviors()
        if type(self.stepAmbientBanter) == "function" then
            self:stepAmbientBanter(now)
        end
    end
    local headerH = self.headerHeight or 24
    local bgX, bgY = 3, headerH + 1
    local bgW = math.max(1, self.width - 6)
    local bgH = math.max(1, self.height - headerH - 4)
    local bd = Backdrop or (PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.Backdrop)
    local ep = self:entranceProgress()
    local overscan = math.floor(bgW * 0.12)
    local introDrift = (1 - ep) * 0.025
    local panX = math.floor(((self._bgPanCurrent or 0) + introDrift) * bgW)
    if bd and type(bd.Draw) == "function" and self.backdropState then
        local opts = self._backdropDrawOpts
        opts.paused = shouldPause
        opts.entranceProgress = ep
        opts.overscan = overscan
        opts.panX = panX
        opts.bottomOffset = Stage.PLATE_RESERVE
        opts.staticAlphaScale = 0.94
        opts.useForeground = true
        opts.spotlight = nil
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
            local bd = Backdrop or (PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.Backdrop)
            local seamY = (bd and type(bd.GetFloorSeamY) == "function" and self.backdropState)
                and bd.GetFloorSeamY(self.backdropState, (self.headerHeight or 24) + 1, math.max(1, self.width - 6), math.max(1, self.height - (self.headerHeight or 24) - 4), Stage.PLATE_RESERVE)
                or (b.y + math.floor(b.h * 0.75))
            local footY = math.max(seamY + (isFront and 14 or 6), b.y + math.floor(b.h * (isFront and 0.94 or 0.82)))
            footY = math.min(b.y + b.h - 2, footY)
            local seatedScale = (slot.postureState == "seated" or slot.postureState == "sitting_down") and 1.24 or 1.0
            local baseW = math.floor(b.w * (isFront and 0.34 or 0.27) * walkPulse * seatedScale)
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
