local Portrait = PsychopatzConversationPortrait

local function runStage(part, stage, callback)
    if type(part.runRenderStage) == "function" then
        return part:runRenderStage(stage, callback)
    end
    return callback()
end

function Portrait:prerender()
    runStage(self, "prerender", function()
        local reveal = self.reveal or 0
        self:syncScreenVariant()
        if reveal <= 0.18 then
            self.reveal = 0
            PsychopatzConversationPart.prerender(self)
            self.reveal = reveal
        else
            PsychopatzConversationPart.prerender(self)
        end
        local contentAlpha = self:getContentOpacity()
        local accent = self:getAccentColor()
        local contentVisible = contentAlpha > 0.001
        if self.portrait then
            if self.portrait.setContentOpacity then
                self.portrait:setContentOpacity(contentAlpha)
            end
            if self.portrait.setVisible then
                self.portrait:setVisible(contentVisible)
            end
        end
        if reveal <= 0 then
            if self.portrait then self.portrait:setVisible(false) end
            return
        end
        local linePhase = math.min(1, reveal / 0.18)
        local expansion = reveal <= 0.18 and 0 or ((reveal - 0.18) / 0.82)
        expansion = math.max(0, math.min(1, expansion))
        if expansion <= 0 then
            if self.portrait then self.portrait:setVisible(false) end
            if contentVisible then
                self:drawRect(
                    self.width * 0.5 * (1 - linePhase),
                    math.floor(self.height / 2),
                    self.width * linePhase,
                    2,
                    contentAlpha,
                    accent.r,
                    accent.g,
                    accent.b
                )
            end
            return
        end
        local visibleH = math.max(2, self.height * expansion)
        local visibleY = (self.height - visibleH) / 2
        self:setStencilRect(1, visibleY, self.width - 2, visibleH)
        if self.backgroundTexture and contentVisible then
            local baseTint = self.backgroundDefinition.tint or { r = 1, g = 1, b = 1 }
            local tint = baseTint
            local atm = PsychopatzCore and PsychopatzCore.Conversation
                and PsychopatzCore.Conversation.Atmosphere or nil
            local shouldPause = (self.owner and (self.owner.closing == true or self.owner.paused == true))
            if atm and type(atm.Refresh) == "function" and self.atmosphereState then
                atm.Refresh(self.atmosphereState, baseTint, self.owner and self.owner.spec or nil, false)
                tint = self.atmosphereState.effectiveTint or baseTint
            end
            self:drawTextureScaled(
                self.backgroundTexture,
                2,
                2,
                self.width - 4,
                self.height - 4,
                contentAlpha,
                tint.r or 1,
                tint.g or 1,
                tint.b or 1
            )
            if atm and type(atm.StepAndDraw) == "function" and self.atmosphereState then
                atm.StepAndDraw(
                    self, self.atmosphereState,
                    2, 2, math.max(1, self.width - 4), math.max(1, self.height - 4),
                    contentAlpha, shouldPause
                )
            end
        end
        if self.portrait and self.portrait.setVisible then
            self.portrait:setVisible(contentVisible)
        end
    end)
end

function Portrait:render()
    runStage(self, "render", function()
        PsychopatzConversationPortrait.Internal.render(self)
    end)
end

return Portrait
