local MsgInput = PsychopatzConversationMsgInput
local Internal = MsgInput.Internal

local ConversationPart = PsychopatzConversationPart

local function measureText(str)
    str = tostring(str or "")
    local tm = type(getTextManager) == "function" and getTextManager() or nil
    local font = UIFont and UIFont.Small or nil
    if tm and font and type(tm.MeasureStringX) == "function" then
        local ok, w = pcall(tm.MeasureStringX, tm, font, str)
        if ok and tonumber(w) then return tonumber(w) end
    end
    return #str * 7
end

local function fontHeight()
    local tm = type(getTextManager) == "function" and getTextManager() or nil
    local font = UIFont and UIFont.Small or nil
    if tm and font and type(tm.MeasureStringY) == "function" then
        local ok, h = pcall(tm.MeasureStringY, tm, font, "Ag")
        if ok and tonumber(h) and tonumber(h) > 0 then return tonumber(h) end
    end
    return 15
end

local function fitTitle(str, maxTextW)
    str = tostring(str or "")
    if measureText(str) <= maxTextW then return str end
    local clipped = str
    while #clipped > 3 and measureText(clipped .. "...") > maxTextW do
        clipped = string.sub(clipped, 1, #clipped - 1)
    end
    return clipped .. "..."
end

local function wrapLine(text, maxWidth)
    text = tostring(text or "")
    if text == "" then return {} end
    if measureText(text) <= maxWidth then return { text } end
    local out = {}
    local cur = ""
    for word in string.gmatch(text, "%S+") do
        local candidate = cur == "" and word or (cur .. " " .. word)
        if cur ~= "" and measureText(candidate) > maxWidth then
            out[#out + 1] = cur
            cur = word
        else
            cur = candidate
        end
    end
    if cur ~= "" then out[#out + 1] = cur end
    return out
end

function Internal.buildTranscriptLines(component, maxWidth)
    local maxLines = math.max(0, tonumber(component.maxTranscriptLines) or 4)
    if maxLines <= 0 then return {} end
    local entries = component.transcript
    local lines = {}
    if type(entries) == "table" and #entries > 0 then
        local lastIdx = #entries
        for i = 1, lastIdx do
            local e = entries[i]
            local speaker = tostring(e and e.speaker or "npc")
            local prefix = speaker == "player"
                and "You: "
                or (tostring(e and e.name or "Contact") .. ": ")
            local bodyText = tostring(e and e.text or "")
            local wrapped = wrapLine(prefix .. bodyText, maxWidth)
            for j = 1, #wrapped do
                lines[#lines + 1] = {
                    text = wrapped[j],
                    speaker = speaker,
                    isLatestEntry = (i == lastIdx),
                    prefix = (j == 1) and prefix or nil,
                    entryText = bodyText,
                }
            end
        end
    elseif tostring(component.statusText or "") ~= "" then
        local wrapped = wrapLine(component.statusText, maxWidth)
        for j = 1, #wrapped do
            lines[#lines + 1] = {
                text = wrapped[j],
                speaker = "status",
            }
        end
    end
    if #lines > maxLines then
        local trimmed = {}
        local startIdx = #lines - maxLines + 1
        for i = startIdx, #lines do
            trimmed[#trimmed + 1] = lines[i]
        end
        return trimmed
    end
    return lines
end

function MsgInput:insertNewline()
    if not self.entry or not self.entry.setText then return false end

    local value = self.entry.getInternalText
        and self.entry:getInternalText()
        or self.entry:getText()
    value = tostring(value or "")

    if self.maxInputLength and #value >= self.maxInputLength then
        return false
    end

    local lineCount = select(2, string.gsub(value, "\n", "")) + 1
    if self.maxInputLines and lineCount >= self.maxInputLines then
        return false
    end

    local cursor = #value
    if self.entry.getCursorPos then
        cursor = tonumber(self.entry:getCursorPos()) or cursor
    end
    cursor = math.max(0, math.min(cursor, #value))

    local nextValue = string.sub(value, 1, cursor)
        .. "\n" .. string.sub(value, cursor + 1)
    self.entry:setText(nextValue)
    if self.entry.setCursorPos then
        self.entry:setCursorPos(cursor + 1)
    end
    self:onTextChanged()
    return true
end

function MsgInput:onPartResize()
    if ConversationPart.onPartResize then
        ConversationPart.onPartResize(self)
    end
    if not self.entry or not self.sendButton then return end
    local modeCount = #self.modeButtons
    local controlCount = modeCount + (self.toggleButton and 1 or 0)
    local acCount = tonumber(self._visibleAutocompleteCount) or 0
    local acRowH = 20
    local acGap = 4
    local availW = math.max(80, self.width - 20)
    local baseTopY = controlCount > 0 and 54 or 30

    -- Compact wrapped transcript strip above input (when entries/status exist)
    local transcriptLines = Internal.buildTranscriptLines(self, availW - 4)
    self._transcriptLines = transcriptLines
    local lineH = fontHeight()
    local transcriptH = 0
    if #transcriptLines > 0 then
        transcriptH = #transcriptLines * lineH + 8
        self.transcriptY = baseTopY
        self.transcriptHeight = transcriptH
        baseTopY = baseTopY + transcriptH + 4
    else
        self.transcriptY = nil
        self.transcriptHeight = 0
    end

    local acRowCount = 0
    if acCount > 0 and type(self.autocompleteButtons) == "table" then
        local maxRows = 2
        local curRow = 1
        local curX = 10
        local curY = baseTopY
        local rightLimit = 10 + availW
        for i = 1, acCount do
            local btn = self.autocompleteButtons[i]
            if btn then
                local fullTitle = tostring(btn._fullAutocompleteTitle or btn.title or "")
                local iconPad = tonumber(btn._autocompleteIconPad) or 0
                local desiredW = math.max(36, math.min(availW, math.ceil(measureText(fullTitle)) + 14 + iconPad))
                if curX > 10 and (curX + desiredW) > rightLimit then
                    curRow = curRow + 1
                    curX = 10
                    curY = baseTopY + (curRow - 1) * (acRowH + acGap)
                end
                if curRow > maxRows then
                    btn:setVisible(false)
                    btn:setEnable(false)
                else
                    local finalW = math.min(desiredW, rightLimit - curX)
                    local fitted = fitTitle(fullTitle, math.max(18, finalW - 10 - iconPad))
                    if btn.setTitle then btn:setTitle(fitted) end
                    btn:setX(curX)
                    btn:setY(curY)
                    btn:setWidth(finalW)
                    btn:setHeight(acRowH)
                    btn:setVisible(true)
                    btn:setEnable(true)
                    curX = curX + finalW + acGap
                    if curRow > acRowCount then acRowCount = curRow end
                end
            end
        end
    end
    local acTotalH = acRowCount > 0 and (acRowCount * acRowH + (acRowCount - 1) * acGap + 4) or 0
    local inputY = baseTopY + acTotalH
    local showSwitch = self._showTargetSwitch == true
        and self.prevTargetButton ~= nil and self.nextTargetButton ~= nil
    local entryX = showSwitch and 38 or 10
    local width = math.max(80, self.width - (showSwitch and 156 or 104))
    self.inputY = inputY
    if self.prevTargetButton then
        self.prevTargetButton:setX(10)
        self.prevTargetButton:setY(inputY)
        self.prevTargetButton:setWidth(24)
        self.prevTargetButton:setHeight(26)
    end
    if self.nextTargetButton then
        self.nextTargetButton:setX(math.max(entryX + 84, self.width - 114))
        self.nextTargetButton:setY(inputY)
        self.nextTargetButton:setWidth(24)
        self.nextTargetButton:setHeight(26)
    end
    self.entry:setX(entryX)
    self.entry:setY(inputY)
    self.entry:setWidth(width)
    self.entry:setHeight(self.inputHeight or 26)
    self.sendButton:setX(math.max(10, self.width - 86))
    self.sendButton:setY(inputY)
    self.sendButton:setWidth(76)
    self.sendButton:setHeight(26)
    local modeWidth
    local modeX = 10
    local modeGap = 4
    if controlCount > 0 then
        modeWidth = math.max(
            40,
            math.floor((self.width - 20 - modeGap * (controlCount - 1))
                / controlCount)
        )
        for _, definition in ipairs(self.modeButtons) do
            definition.button:setX(modeX)
            definition.button:setY(29)
            definition.button:setWidth(modeWidth)
            definition.button:setHeight(20)
            modeX = modeX + modeWidth + modeGap
        end
        if self.toggleButton then
            self.toggleButton.button:setX(modeX)
            self.toggleButton.button:setY(29)
            self.toggleButton.button:setWidth(modeWidth)
            self.toggleButton.button:setHeight(20)
        end
    end
    if self.closeButton then
        self.closeButton:setX(math.max(10, self.width - 29))
        self.closeButton:setY(3)
        self.closeButton:setWidth(20)
        self.closeButton:setHeight(18)
    end
    if self.expandButton then
        local rightOffset = self.closeButton and 71 or 48
        self.expandButton:setX(math.max(10, self.width - rightOffset))
        self.expandButton:setY(3)
        self.expandButton:setWidth(38)
        self.expandButton:setHeight(18)
    end

    -- Quick replies: flow-wrapped horizontal pills (default) or vertical stack
    local replyCount = tonumber(self._visibleQuickReplyCount) or 0
    local replyRowH = 22
    local replyGap = 4
    local replyStartY = inputY + (self.inputHeight or 26) + 6
    local repliesHeight = 0
    if replyCount > 0 then
        local usePills = (self.quickReplyLayout ~= "stack")
        if usePills then
            local curX = 10
            local curY = replyStartY
            local rightLimit = 10 + availW
            local rowCount = 1
            for i = 1, replyCount do
                local btn = self.quickReplyButtons and self.quickReplyButtons[i] or nil
                if btn then
                    local fullTitle = tostring(btn._fullQuickReplyTitle or btn.title or "")
                    local desiredW = math.max(52, math.min(availW, math.ceil(measureText(fullTitle)) + 18))
                    if curX > 10 and (curX + desiredW) > rightLimit then
                        rowCount = rowCount + 1
                        curX = 10
                        curY = replyStartY + (rowCount - 1) * (replyRowH + replyGap)
                    end
                    local finalW = math.min(desiredW, rightLimit - curX)
                    local fitted = fitTitle(fullTitle, math.max(24, finalW - 12))
                    if btn.setTitle then btn:setTitle(fitted) end
                    btn:setX(curX)
                    btn:setY(curY)
                    btn:setWidth(finalW)
                    btn:setHeight(replyRowH)
                    curX = curX + finalW + replyGap
                end
            end
            repliesHeight = 6 + rowCount * replyRowH + math.max(0, rowCount - 1) * replyGap
        else
            local replyY = replyStartY
            for i = 1, replyCount do
                local btn = self.quickReplyButtons and self.quickReplyButtons[i] or nil
                if btn then
                    local fullTitle = tostring(btn._fullQuickReplyTitle or btn.title or "")
                    if btn.setTitle then btn:setTitle(fitTitle(fullTitle, math.max(24, availW - 12))) end
                    btn:setX(10)
                    btn:setY(replyY)
                    btn:setWidth(availW)
                    btn:setHeight(replyRowH)
                    replyY = replyY + replyRowH + replyGap
                end
            end
            repliesHeight = 6 + replyCount * replyRowH + math.max(0, replyCount - 1) * replyGap
        end
    end

    if not self.resizingForText then
        self:resizeForText()
        local baseH = (self.inputY or 30) + (self.inputHeight or 26) + 10
        local targetH = math.max(self.minimumHeight or 82, baseH + repliesHeight)
        if math.abs((self.height or 0) - targetH) > 1 then
            self.resizingForText = true
            self:setHeight(targetH)
            self.resizingForText = false
            if self.owner and type(self.owner.onMsgInputHeightChanged) == "function" then
                self.owner:onMsgInputHeightChanged(self, targetH)
            end
        end
    end
end

local function wrappedLines(value, charsPerLine)
    local lines = 0
    local line
    value = tostring(value or "")
    charsPerLine = math.max(1, tonumber(charsPerLine) or 1)
    for line in string.gmatch(value .. "\n", "([^\n]*)\n") do
        lines = lines + math.max(1, math.ceil(#line / charsPerLine))
    end
    return math.max(1, lines)
end

function MsgInput:resizeForText()
    if not self.entry or not self.multiline then return end
    local width = math.max(80, self.entry:getWidth() - 16)
    local charsPerLine = math.floor(width / 8)
    local lines = wrappedLines(self.entry:getText(), charsPerLine)
    lines = math.min(self.maxInputLines or lines, lines)
    local lineHeight = self.lineHeight or 16
    local desired = 26 + math.max(0, lines - 1) * lineHeight
    desired = math.min(self.maxInputHeight or desired, desired)
    if desired == self.inputHeight then return end
    self.inputHeight = desired
    self.resizingForText = true
    self:onPartResize()
    self.resizingForText = false
end

function MsgInput:onTextChanged()
    self:resizeForText()
    if type(self.refreshAutocomplete) == "function" then
        self:refreshAutocomplete()
    end
end

return Internal
