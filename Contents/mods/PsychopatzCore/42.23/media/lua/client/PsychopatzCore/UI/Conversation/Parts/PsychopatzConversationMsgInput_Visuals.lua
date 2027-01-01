local MsgInput = PsychopatzConversationMsgInput
local Internal = MsgInput.Internal

local UI = Internal.UI
local Opacity = Internal.Opacity
local optionTitle = Internal.optionTitle
local applyControlOpacity = Internal.applyControlOpacity
local TextReveal = require "PsychopatzCore/UI/Conversation/PsychopatzConversationTextReveal"

local function syncTranscriptReveal(panel)
    local entries = panel.transcript
    local count = type(entries) == "table" and #entries or 0
    if count == 0 then
        panel._transcriptRevealSig = nil
        panel._transcriptRevealState = nil
        return nil
    end
    local last = entries[count]
    local speaker = tostring(last and last.speaker or "")
    local text = tostring(last and last.text or "")
    local sig = tostring(count) .. "|" .. speaker .. "|" .. text
    if panel._transcriptRevealSig ~= sig then
        panel._transcriptRevealSig = sig
        if speaker == "npc" and text ~= "" and TextReveal and TextReveal.IsEnabled() then
            panel._transcriptRevealState = TextReveal.Start(last, { text = text })
        else
            panel._transcriptRevealState = nil
        end
    end
    return panel._transcriptRevealState
end

function MsgInput:completeTranscriptReveal()
    if self._transcriptRevealState and TextReveal then
        return TextReveal.Complete(self._transcriptRevealState)
    end
    return false
end

local function runStage(part, stage, callback)
    if type(part.runRenderStage) == "function" then
        return part:runRenderStage(stage, callback)
    end
    return callback()
end

function MsgInput:refreshOpacity()
    local signature = Opacity.GetSignature()
    if self.owner and type(self.owner.getPartOpacitySignature) == "function" then
        signature = tostring(self.owner:getPartOpacitySignature())
    end
    local reveal = tonumber(self.reveal) or 1
    if self.lastConversationOpacitySignature == signature
        and self.lastConversationOpacityReveal == reveal
    then
        return false
    end
    local panelAlpha = self:getBackgroundOpacity()
    local contentAlpha = self:getContentOpacity()
    for _, definition in ipairs(self.modeButtons or {}) do
        applyControlOpacity(definition.button, contentAlpha)
    end
    applyControlOpacity(
        self.toggleButton and self.toggleButton.button,
        contentAlpha
    )
    applyControlOpacity(self.entry, contentAlpha)
    applyControlOpacity(self.sendButton, contentAlpha)
    applyControlOpacity(self.expandButton, contentAlpha)
    applyControlOpacity(self.closeButton, contentAlpha)
    self.conversationPanelOpacity = panelAlpha
    self.conversationContentOpacity = contentAlpha
    self.lastConversationOpacitySignature = signature
    self.lastConversationOpacityReveal = reveal
    return true
end

function MsgInput:prerender()
    runStage(self, "prerender", function()
        PsychopatzConversationPart.prerender(self)
        self:refreshOpacity()
    end)
end

function MsgInput:update()
    -- Full conversation views are driven by ISPanel.update(), while compact
    -- headless hosts refresh this part explicitly from their integration
    -- heartbeat. refreshControls() signature-gates updates so idle frames
    -- do zero redundant button mutations.
    ISPanel.update(self)
    self:refreshControls()
end

function MsgInput:updateModeButtonStyles(event)
    for _, definition in ipairs(self.modeButtons or {}) do
        local desired = definition.mode == self.inputMode
            and "selected" or "quiet"
        local button = definition.button
        -- Reconcile the native button itself, not only the logical input
        -- mode. A control refresh or reconstruction can reset a button
        -- variant while inputMode remains unchanged; a mode-only cache would
        -- then leave one icon selected and the other icon quiet incorrectly.
        if button and button.psychopatzVariant ~= desired then
            UI.SetButtonVariant(button, desired)
        end
    end
    self.styledInputMode = self.inputMode
    if type(self.onVisualRefresh) == "function" then
        self.onVisualRefresh(self.owner, self, event or "mode_buttons")
    end
end

function MsgInput:updateToggleButton()
    local toggle = self.toggleButton
    local definition = toggle and toggle.definition
    if not toggle or not definition then return end
    local title = self.toggleValue
        and definition.alternateTitle or definition.title
    local titleKey = self.toggleValue
        and definition.alternateTitleKey or definition.titleKey
    toggle.button:setTitle(optionTitle(self, {
        id = definition.id or "toggle",
        title = title,
        titleKey = titleKey,
    }))
    UI.SetButtonVariant(
        toggle.button,
        self.toggleValue and "selected" or "quiet"
    )
end

function MsgInput:refreshTheme()
    local theme = UI.Theme
    if not theme or not theme.GetRevision then return false end
    local revision = theme.GetRevision()
    if self.psychopatzThemeRevision == revision then return false end
    if UI.RefreshTheme then UI.RefreshTheme(self) end
    self.psychopatzThemeRevision = revision
    return true
end

function MsgInput:render()
    runStage(self, "render", function()
        ISPanel.render(self)
        local lines = self._transcriptLines
        if type(lines) ~= "table" or #lines == 0 or not self.transcriptY then
            return
        end
        local accent = self:getAccentColor()
        local contentAlpha = self:getContentOpacity()
        local boxY = self.transcriptY
        local boxH = math.max(18, tonumber(self.transcriptHeight) or 20)
        local boxW = math.max(60, (self.width or 280) - 20)
        if self.drawRect then
            self:drawRect(10, boxY, boxW, boxH, contentAlpha * 0.28, 0.01, 0.02, 0.02)
        end
        if self.drawRectBorder then
            self:drawRectBorder(10, boxY, boxW, boxH, contentAlpha * 0.28,
                accent.r, accent.g, accent.b)
        end
        local clipped = false
        if self.setStencilRect then
            self:setStencilRect(12, boxY + 2, math.max(1, boxW - 4), math.max(1, boxH - 4))
            clipped = true
        end
        local lineH = 15
        local tm = type(getTextManager) == "function" and getTextManager() or nil
        if tm and UIFont and UIFont.Small and type(tm.MeasureStringY) == "function" then
            local ok, measured = pcall(tm.MeasureStringY, tm, UIFont.Small, "Ag")
            if ok and tonumber(measured) and tonumber(measured) > 0 then
                lineH = tonumber(measured)
            end
        end
        local revealState = syncTranscriptReveal(self)
        local revealLimit = nil
        local revealStreaming = false
        if revealState and not revealState.complete and TextReveal then
            local visWords, _, _, _, isDone = TextReveal.Sample(revealState)
            if not isDone then
                revealLimit = visWords
                revealStreaming = true
            end
        end
        local remainingLatestWords = revealLimit
        local cursorTipX = nil
        local cursorTipY = nil
        for i = 1, #lines do
            local entry = lines[i]
            local speaker = entry and entry.speaker or "npc"
            local r, g, b
            if speaker == "player" then
                r, g, b = 0.86, 0.90, 0.92
            elseif speaker == "npc" then
                r = math.min(1, accent.r + 0.18)
                g = math.min(1, accent.g + 0.18)
                b = math.min(1, accent.b + 0.18)
            else
                r, g, b = accent.r, accent.g, accent.b
            end
            local drawStr = tostring(entry and entry.text or "")
            local rowY = boxY + 4 + (i - 1) * lineH
            if revealStreaming and entry and entry.isLatestEntry == true then
                local prefix = entry.prefix
                local bodyPart = prefix and string.sub(drawStr, #prefix + 1) or drawStr
                local sliced, used = TextReveal.SliceTextWords(bodyPart, remainingLatestWords or 0)
                remainingLatestWords = (remainingLatestWords or 0) - used
                drawStr = prefix and (prefix .. sliced) or sliced
                if drawStr ~= "" or prefix then
                    self:drawText(drawStr, 15, rowY, r, g, b, contentAlpha * 0.94, UIFont.Small)
                    local wPx = (tm and UIFont and UIFont.Small and type(tm.MeasureStringX) == "function")
                        and (tonumber(tm:MeasureStringX(UIFont.Small, drawStr)) or (#drawStr * 7))
                        or (#drawStr * 7)
                    cursorTipX = 15 + wPx
                    cursorTipY = rowY
                end
            else
                self:drawText(
                    drawStr,
                    15,
                    rowY,
                    r, g, b,
                    contentAlpha * 0.94,
                    UIFont.Small
                )
            end
        end
        if revealStreaming and cursorTipX and cursorTipY and TextReveal.IsCursorEnabled() and self.drawRect then
            local now = getTimeInMillis and getTimeInMillis() or 0
            if (math.floor(now / TextReveal.CURSOR_BLINK_MS) % 2) == 0 then
                self:drawRect(cursorTipX + 2, cursorTipY + 2, 3, math.max(8, lineH - 4),
                    contentAlpha * 0.9, accent.r, accent.g, accent.b)
            end
        end
        if clipped and self.clearStencilRect then
            self:clearStencilRect()
        end
    end)
end

return Internal
