local Window = PsychopatzPortraitPanel

function Window:prerender()
    local padding = tonumber(self.padding) or 2
    local current = getTimeInMillis and getTimeInMillis() or 0
    self:applyModelVisibility(self.contentOpacity)
    if (tonumber(self.contentOpacity) or 1) <= 0.001 then return end
    if self.cameraTransition then self:applyCameraOffsets(current) end
    self:refreshAnimationState(current)
    if self.stepFacial then self:stepFacial(current) end
    if self.modelView and self.speechPulseUntil
        and current < self.speechPulseUntil
    then
        local baseY = tonumber(self:getRenderedCamera(current).yOffset) or -0.85
        local fst = self._facialState
        local bobAmp = 0.025
        if fst then
            if fst.mouthOverride == "neutral" or fst.mouthOverride == "smile"
                or fst.mouthOverride == "smirk" or fst.mouthOverride == "frown"
                or fst.mouthOverride == "scowl" or fst.mouthOverride == "flat"
                or fst.mouthOverride == "sneer" or fst.mouthOverride == "tense_o"
            then
                -- Pause head-bob cleanly during silent *stage directions* and punctuation pauses
                bobAmp = 0
            elseif fst.feeling == "sad" or fst.feeling == "guilty" then
                bobAmp = 0.012
            end
        end
        local phase = (current - (self.speechPulseStartedAt or current)) / 90
        self.modelView:setYOffset(baseY + math.sin(phase) * bobAmp)
    elseif self.modelView and self.speechPulseUntil then
        self.speechPulseUntil = nil
        self.modelView:setYOffset(tonumber(self:getRenderedCamera(current).yOffset) or -0.85)
    end
    ISPanel.prerender(self)
    if self.showBackground then
        if self.avatarBackground then
            self:drawTextureScaled(
                self.avatarBackground,
                padding,
                padding,
                math.max(1, self.width - padding * 2),
                math.max(1, self.height - padding * 2),
                1,
                0.4,
                0.4,
                0.4
            )
        else
            self:drawRect(
                padding,
                padding,
                math.max(1, self.width - padding * 2),
                math.max(1, self.height - padding * 2),
                1,
                0.28,
                0.28,
                0.28
            )
        end
    end
    if self.showBorder then
        self:drawRectBorder(
            0,
            0,
            self.width,
            self.height,
            1,
            0.3,
            0.3,
            0.3
        )
    end
end

function Window:render()
    -- UI3DModel can retain its viewport clear surface even after the model
    -- itself is hidden. A fully transparent content layer must skip the child
    -- renderer as well, otherwise it leaves an opaque black rectangle.
    if (tonumber(self.contentOpacity) or 1) <= 0.001 then return end
    local padding = tonumber(self.padding) or 2
    local width = math.max(1, self.width - padding * 2)
    local height = math.max(1, self.height - padding * 2)
    local variant = self:getScreenVariant()
    local alpha
    local time
    local offsetX = padding
    local offsetY = padding

    ISPanel.render(self)
    if variant == "none" or not self.crtTexture then return end
    if variant == "crt" then
        local settings = PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.Settings or nil
        local intensity = (settings and type(settings.GetCRTIntensity) == "function")
            and settings.GetCRTIntensity(false) or 1.0
        time = tonumber(getTimeInMillis and getTimeInMillis() or 0) or 0
        alpha = (tonumber(self.crtOpacity) or 0.52) * intensity
        alpha = alpha * (0.91 + math.sin(time / 83) * 0.055
            + math.sin(time / 211) * 0.035)
        offsetX = offsetX + math.floor(math.sin(time / 127) * 1.5 * intensity)
        offsetY = offsetY + math.floor(math.sin(time / 173) * 1.0 * intensity)
    else
        alpha = tonumber(self.subtleOpacity) or 0.18
    end
    alpha = alpha * (tonumber(self.contentOpacity) or 1)
    alpha = math.max(0, math.min(1, alpha))
    self:drawTextureScaled(
        self.crtTexture,
        offsetX,
        offsetY,
        width,
        height,
        alpha,
        1,
        1,
        1
    )
    if variant == "crt" then
        local scanY = padding + math.floor((time / 7) % height)
        self:drawRect(padding, scanY, width, 2, alpha * 0.24,
            0.42, 0.88, 0.78)
    end
end

return Window
