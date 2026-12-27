local MsgInput = PsychopatzConversationMsgInput
local Internal = MsgInput.Internal

local UI = Internal.UI
local resolved = Internal.resolved
local optionTitle = Internal.optionTitle
local notifyNativeControlState = Internal.notifyNativeControlState

function MsgInput:setMode(mode, notify)
    mode = mode or self.inputMode
    for _, definition in ipairs(self.modeButtons or {}) do
        if definition.mode == mode then
            local previous = self.inputMode
            if notify and type(self.onModeChanged) == "function" then
                local accepted = self.onModeChanged(
                    self.owner,
                    mode,
                    self
                )
                if accepted == false then
                    self.inputMode = previous
                    self:updateModeButtonStyles("mode_rejected")
                    return false
                end
            end
            -- Integrations can reject a mode while rebuilding their
            -- recipients. Commit the visual selection only after that
            -- transaction succeeds, so a rejected click never flashes a
            -- mode that was not actually selected.
            self.inputMode = mode
            self:updateModeButtonStyles("mode_committed")
            if type(self.onModeCommitted) == "function" then
                self.onModeCommitted(self.owner, mode, self)
            end
            return true
        end
    end
    return false
end

function MsgInput:onModePressed(mode)
    return self:setMode(mode, true)
end

function MsgInput:setToggle(value, notify)
    if not self.toggleButton then return false end
    local previous = self.toggleValue
    self.toggleValue = value == true
    self:updateToggleButton()
    if notify and type(self.onToggleChanged) == "function" then
        local accepted = self.onToggleChanged(
            self.owner,
            self.toggleValue,
            self
        )
        if accepted == false then
            self.toggleValue = previous
            self:updateToggleButton()
            return false
        end
    end
    return true
end

function MsgInput:onTogglePressed()
    return self:setToggle(not self.toggleValue, true)
end

function MsgInput:onSubmit()
    local value = self.entry and self.entry:getText() or ""
    local accepted = type(self.submit) == "function"
        and self.submit(self.owner, value, self) == true
    if accepted and self.entry then self.entry:setText("") end
    if type(self.clearAutocomplete) == "function" then
        self:clearAutocomplete()
    end
    self:refreshControls()
    return accepted
end

local function autocompleteParticipantsFor(component)
    local owner = component and component.owner or nil
    if type(owner) ~= "table" then return nil end
    local ctx = type(owner.spec) == "table" and owner.spec.context or nil
    if type(ctx) == "table" and type(ctx.groupParticipants) == "table"
        and #ctx.groupParticipants > 0
    then
        return ctx.groupParticipants
    end
    local group = owner.groupConversation
    if type(group) == "table" and type(group.members) == "table" and #group.members > 0 then
        local out = {}
        for i = 1, #group.members do
            local m = group.members[i]
            if type(m) == "table" and m.id ~= nil then
                out[#out + 1] = { id = m.id, name = m.name, firstName = m.firstName }
            end
        end
        if #out > 0 then return out end
    end
    local npcID = owner.spec and owner.spec.npcID or nil
    if npcID and PNC and PNC.Network and PNC.Network.ClientState
        and PNC.Network.ClientState.npcPresentations
    then
        local pres = PNC.Network.ClientState.npcPresentations[tostring(npcID)]
        if type(pres) == "table"
            and (pres.state == "known" or pres.canAskName == false)
            and type(pres.displayName) == "string" and pres.displayName ~= ""
        then
            return { { id = npcID, fullName = pres.displayName, name = pres.displayName } }
        end
    end
    return nil
end

local function extractSpokenUtterance(choice)
    if type(choice) ~= "table" or choice.enabled == false then return nil end
    if choice.isBackout == true or choice.isNavigation == true then return nil end
    local src = type(choice.source) == "table" and choice.source or nil
    local frame = src and type(src.semanticFrame) == "table"
        and src.semanticFrame or nil
    if frame then
        local kind = tostring(frame.kind or "")
        if kind == "semantic_back_click_frame"
            or kind == "semantic_navigation_frame"
            or kind == "semantic_group_frame"
        then
            return nil
        end
        local spoken = frame.utterance or frame.utteranceFallback or frame.textFallback
        if type(spoken) == "string" and spoken ~= "" then
            return spoken
        end
        return nil
    end
    local explicit = choice.utterance or choice.spokenText
    if type(explicit) == "string" and explicit ~= "" then
        return explicit
    end
    return nil
end

local function autocompleteSuggestionsFor(component)
    local owner = component and component.owner or nil
    if type(owner) ~= "table" then return nil end
    local sources = {
        owner.semanticSuggestionRows,
        owner.choicesPart and owner.choicesPart.choices,
        owner.session and owner.session.presentedChoices,
    }
    local out = {}
    local seen = {}
    for s = 1, #sources do
        local list = sources[s]
        if type(list) == "table" then
            for i = 1, #list do
                local spoken = extractSpokenUtterance(list[i])
                if spoken then
                    local key = string.lower(spoken)
                    if not seen[key] then
                        seen[key] = true
                        out[#out + 1] = spoken
                    end
                end
            end
        end
    end
    return #out > 0 and out or nil
end

local function formatAutocompleteChipTitle(item, rawInput)
    local ac = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU
        and PsychopatzCore.ConvoEngine.NLU.Autocomplete or nil
    if ac and type(ac.FormatChipTitle) == "function" then
        return ac.FormatChipTitle(item, rawInput)
    end
    if type(item) ~= "table" then return "" end
    local label = tostring(item.label or "")
    if item.kind == "inventory" then return "[" .. label .. "]" end
    if item.kind == "autocorrect" then return "~" .. label end
    if item.kind == "participant" then return "@" .. label end
    if item.kind == "node" then return ">> " .. label end
    -- For phrase completions that repeat what the player already typed
    -- (e.g. "what is your" -> "what is your name"), show just the concise
    -- suffix ("+ name") so chips stay short and readable in narrow inline boxes.
    local typed = tostring(rawInput or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local typedLower = string.lower(typed)
    local labelLower = string.lower(label)
    if #typedLower >= 3 and string.sub(labelLower, 1, #typedLower) == typedLower then
        local rest = string.sub(label, #typedLower + 1):gsub("^%s+", "")
        if rest ~= "" then
            return "+ " .. rest
        end
    end
    return label
end

function MsgInput:applyAutocompleteSuggestion(item)
    if type(item) ~= "table" or not self.entry then return false end
    local replacement = tostring(item.replacement or "")
    if replacement == "" then return false end
    if self.entry.setText then
        self.entry:setText(replacement)
    end
    if self.entry.setCursorPos then
        self.entry:setCursorPos(#replacement)
    end
    self:focusInput(false)
    self:onTextChanged()
    return true
end

function MsgInput:clearAutocomplete()
    self._autocompleteItems = {}
    local prev = tonumber(self._visibleAutocompleteCount) or 0
    self._visibleAutocompleteCount = 0
    for i = 1, #(self.autocompleteButtons or {}) do
        local btn = self.autocompleteButtons[i]
        if btn then
            btn:setVisible(false)
            btn:setEnable(false)
        end
    end
    if prev > 0 and type(self.onPartResize) == "function" then
        self:onPartResize()
    end
    return prev > 0
end

function MsgInput:refreshAutocomplete()
    if self.options and self.options.enableAutocomplete == false then
        return self:clearAutocomplete()
    end
    local ac = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU
        and PsychopatzCore.ConvoEngine.NLU.Autocomplete or nil
    if not ac or type(ac.Suggest) ~= "function" or not self.entry then
        return false
    end
    local raw = (self.entry.getInternalText and self.entry:getInternalText())
        or (self.entry.getText and self.entry:getText())
        or ""
    local owner = self.owner
    local specCtx = owner and owner.spec and owner.spec.context or nil
    local items = ac.Suggest(raw, {
        limit = 4,
        groupParticipants = autocompleteParticipantsFor(self),
        activeSuggestions = autocompleteSuggestionsFor(self),
        context = specCtx,
        capabilities = specCtx and specCtx.capabilities or nil,
        player = specCtx and specCtx.player or nil,
    })
    self._autocompleteItems = items
    self.autocompleteButtons = self.autocompleteButtons or {}
    local prevCount = tonumber(self._visibleAutocompleteCount) or 0
    local count = #items
    for i = 1, count do
        local item = items[i]
        local title = formatAutocompleteChipTitle(item, raw)
        local btn = self.autocompleteButtons[i]
        if not btn then
            btn = UI.CreateButton(self, {
                id = "autocomplete_" .. tostring(i),
                title = title,
                target = self,
                onclick = function()
                    local current = self._autocompleteItems and self._autocompleteItems[i]
                    if current then self:applyAutocompleteSuggestion(current) end
                end,
                variant = "quiet",
                width = 80,
                height = 20,
            })
            self.autocompleteButtons[i] = btn
        else
            btn:setTitle(title)
        end
        btn._fullAutocompleteTitle = title
        local confPct = math.floor(((tonumber(item.confidence) or 0) * 100) + 0.5)
        local tag = item.action or item.intent or item.kind or ""
        btn.tooltip = confPct > 0
            and (tostring(item.replacement) .. " (" .. tostring(confPct) .. "% " .. tostring(tag) .. ")")
            or tostring(item.replacement)
        btn:setVisible(true)
        btn:setEnable(true)
    end
    for i = count + 1, #self.autocompleteButtons do
        local btn = self.autocompleteButtons[i]
        if btn then
            btn:setVisible(false)
            btn:setEnable(false)
        end
    end
    self._visibleAutocompleteCount = count
    if (count ~= prevCount or count > 0) and type(self.onPartResize) == "function" then
        self:onPartResize()
    end
    return count ~= prevCount
end

function MsgInput:onClosePressed()
    if type(self.onClose) == "function" then
        self.onClose(self.owner, self)
    end
end

function MsgInput:onExpandPressed()
    if type(self.onExpand) == "function" then
        self.onExpand(self.owner, self)
    end
end

function MsgInput:onPrevTargetPressed()
    if type(self.onPrevTarget) == "function" then
        self.onPrevTarget(self.owner, self)
    end
end

function MsgInput:onNextTargetPressed()
    if type(self.onNextTarget) == "function" then
        self.onNextTarget(self.owner, self)
    end
end

function MsgInput:onQuickReplyPressed(choiceID)
    if self.owner
        and type(self.owner.isConversationInteractive) == "function"
        and not self.owner:isConversationInteractive()
    then
        return false
    end
    if type(self.onQuickReply) == "function" and choiceID and choiceID ~= "" then
        self.onQuickReply(self.owner, choiceID, self)
        self._refreshDirty = true
        self:refreshControls()
    end
end

local function transcriptSignature(entries)
    if type(entries) ~= "table" or #entries == 0 then return "" end
    local parts = {}
    for i = 1, #entries do
        local e = entries[i]
        parts[i] = tostring(e and e.speaker or "") .. ":" .. tostring(e and e.text or "")
    end
    return table.concat(parts, "\n")
end

local function quickReplySignature(rows)
    if type(rows) ~= "table" or #rows == 0 then return "" end
    local parts = {}
    for i = 1, #rows do
        local r = rows[i]
        parts[i] = tostring(r and r.id or "") .. "=" .. tostring(r and (r.label or r.text) or "")
            .. ":" .. tostring(r and r.enabled ~= false)
            .. ":" .. tostring(r and r.isFarewell == true)
            .. ":" .. tostring(r and r.variant or "")
    end
    return table.concat(parts, "|")
end

function MsgInput:syncQuickReplies(rows, enabled)
    rows = type(rows) == "table" and rows or {}
    self.quickReplyButtons = self.quickReplyButtons or {}
    local previousCount = self._visibleQuickReplyCount or 0
    local sig = quickReplySignature(rows)
    local changed = (previousCount ~= #rows) or (self._quickReplySig ~= sig)
    self._quickReplySig = sig
    local count = #rows
    for i = 1, count do
        local row = rows[i]
        local id = tostring(row.id or "")
        local title = tostring(row.label or row.text or id)
        local isFarewell = row.semanticRole == "farewell"
            or row.isFarewell == true
            or row.variant == "danger"
            or id == "goodbye"
        local isSpecial = (not isFarewell) and (row.variant == "warning" or row.variant == "special")
        local button = self.quickReplyButtons[i]
        if not button then
            button = UI.CreateButton(self, {
                id = "quickReply_" .. tostring(i),
                title = title,
                target = self,
                onclick = function()
                    self:onQuickReplyPressed(button._quickReplyID)
                end,
                variant = isFarewell and "danger" or (isSpecial and "warning" or "quiet"),
                width = math.max(80, (self.width or 280) - 20),
            })
            self.quickReplyButtons[i] = button
        end
        button._quickReplyID = id
        button._fullQuickReplyTitle = title
        if button.setTitle then button:setTitle(title) else button.title = title end
        local tip = type(row.tooltip) == "string" and row.tooltip ~= "" and row.tooltip or nil
        if button.setTooltip then
            button:setTooltip(tip)
        else
            button.tooltip = tip
        end
        local desiredVariant = isFarewell and "danger"
            or isSpecial and "warning"
            or (row.variant == "primary" or row.variant == "positive") and "primary"
            or "quiet"
        if button.psychopatzVariant ~= desiredVariant and UI and UI.SetButtonVariant then
            UI.SetButtonVariant(button, desiredVariant)
        end
        if isFarewell then
            button.backgroundColor = { r = 0.24, g = 0.05, b = 0.05, a = 0.90 }
            button.backgroundColorMouseOver = { r = 0.45, g = 0.09, b = 0.09, a = 0.96 }
            button.borderColor = { r = 0.88, g = 0.24, b = 0.24, a = 0.88 }
            button.backgroundColorEnabled = { r = 0.24, g = 0.05, b = 0.05, a = 0.90 }
            button.borderColorEnabled = { r = 0.88, g = 0.24, b = 0.24, a = 0.88 }
        elseif isSpecial then
            button.backgroundColor = { r = 0.24, g = 0.18, b = 0.04, a = 0.90 }
            button.backgroundColorMouseOver = { r = 0.42, g = 0.31, b = 0.07, a = 0.96 }
            button.borderColor = { r = 0.92, g = 0.74, b = 0.18, a = 0.92 }
            button.backgroundColorEnabled = { r = 0.24, g = 0.18, b = 0.04, a = 0.90 }
            button.borderColorEnabled = { r = 0.92, g = 0.74, b = 0.18, a = 0.92 }
            button.textColor = { r = 0.98, g = 0.88, b = 0.45, a = 1.0 }
        elseif UI and UI.SetButtonVariant then
            -- Clear any stale farewell/special colors when a pooled button slot is reused
            button.backgroundColor = nil
            button.backgroundColorMouseOver = nil
            button.borderColor = nil
            UI.SetButtonVariant(button, desiredVariant)
        end
        button:setVisible(true)
        if button.setEnable then
            button:setEnable(enabled and row.enabled ~= false)
        end
    end
    for i = count + 1, #self.quickReplyButtons do
        local button = self.quickReplyButtons[i]
        if button then
            button._quickReplyID = nil
            button._fullQuickReplyTitle = nil
            button:setVisible(false)
        end
    end
    self._visibleQuickReplyCount = count
    self.quickReplies = rows
    return changed
end

function MsgInput:refreshControls(force)
    -- Compact inputs are standalone UI roots, so they do not receive
    -- the normal PsychopatzWindow theme traversal. Reconcile a changed theme
    -- before native ISButton:setEnable() can restore its enabled-color cache.
    local themeChanged = self:refreshTheme()
    if themeChanged then self.lastConversationOpacitySignature = nil end
    local state = type(self.getStateCallback) == "function"
        and self.getStateCallback(self.owner, self) or {}
    local enabled = state.enabled == true
    local visible = state.visible ~= false
    local showSwitch = state.hasMultipleTargets == true
    local statusText = tostring(state.statusText or "")
    local transcript = type(state.transcript) == "table" and state.transcript or nil
    local tSig = transcriptSignature(transcript)
    local rSig = quickReplySignature(state.quickReplies)
    local sendKey = tostring(state.sendKey or self.options.sendKey or "UI_PsychopatzConversation_LLM_Send")
    local sendTitle = tostring(state.sendTitle or self.options.sendTitle or "SEND")
    local signature = tostring(visible) .. "|" .. tostring(enabled) .. "|"
        .. tostring(showSwitch) .. "|" .. sendKey .. "|" .. sendTitle .. "|"
        .. statusText .. "|" .. tSig .. "|" .. rSig .. "|"
        .. tostring(self.inputMode or "") .. "|" .. tostring(self.toggleValue == true)
    if not force and not themeChanged and not self._refreshDirty
        and self._refreshSignature == signature
    then
        return false
    end
    self._refreshSignature = signature
    self._refreshDirty = false

    self:setVisible(visible)
    if self.entry and self.entry.setEditable then
        self.entry:setEditable(enabled)
    end
    if self.sendButton then
        self.sendButton:setTitle(resolved(
            self.resolveText,
            sendKey,
            sendTitle
        ))
        notifyNativeControlState(self, "before_send_setEnable", self.sendButton)
        self.sendButton:setEnable(enabled)
        notifyNativeControlState(self, "after_send_setEnable", self.sendButton)
    end
    if self.closeButton then
        notifyNativeControlState(self, "before_close_setEnable", self.closeButton)
        self.closeButton:setEnable(true)
        notifyNativeControlState(self, "after_close_setEnable", self.closeButton)
    end
    if self.expandButton then
        self.expandButton:setEnable(visible)
    end
    local switchChanged = (self._showTargetSwitch ~= showSwitch)
    self._showTargetSwitch = showSwitch
    if self.prevTargetButton then
        self.prevTargetButton:setVisible(showSwitch)
        self.prevTargetButton:setEnable(enabled and showSwitch)
    end
    if self.nextTargetButton then
        self.nextTargetButton:setVisible(showSwitch)
        self.nextTargetButton:setEnable(enabled and showSwitch)
    end
    local transcriptChanged = (self._lastTranscriptSig ~= tSig)
        or (self.statusText ~= statusText)
    self._lastTranscriptSig = tSig
    self.transcript = transcript or {}
    self.statusText = statusText
    local repliesChanged = self:syncQuickReplies(state.quickReplies, enabled)
    if (switchChanged or repliesChanged or transcriptChanged)
        and type(self.onPartResize) == "function"
    then
        self:onPartResize()
    end
    for _, definition in ipairs(self.modeButtons or {}) do
        notifyNativeControlState(
            self,
            "before_mode_setEnable_" .. tostring(definition.mode),
            definition.button
        )
        definition.button:setEnable(enabled)
        notifyNativeControlState(
            self,
            "after_mode_setEnable_" .. tostring(definition.mode),
            definition.button
        )
    end
    if self.toggleButton then
        notifyNativeControlState(
            self,
            "before_toggle_setEnable",
            self.toggleButton.button
        )
        self.toggleButton.button:setEnable(enabled)
        notifyNativeControlState(
            self,
            "after_toggle_setEnable",
            self.toggleButton.button
        )
    end
    -- ISButton:setEnable() restores its cached native colors. Apply the
    -- logical selection styles after that restore, otherwise a refresh can
    -- leave the old mode painted blue while inputMode has already changed.
    self:updateModeButtonStyles("controls_refresh")
    self:updateToggleButton()
    self:refreshOpacity()
    return true
end

function MsgInput:focusInput(ignoreFirst)
    if not self.entry then return end
    if self.entry.setEditable then self.entry:setEditable(true) end
    if self.entry.focus then self.entry:focus() end
    if ignoreFirst == true and self.entry.ignoreFirstInput then
        self.entry:ignoreFirstInput()
    end
end

function MsgInput:blurInput()
    if self.entry and self.entry.unfocus then
        self.entry:unfocus()
        return true
    end
    return false
end

function MsgInput:onKeyPress(key)
    -- Panic drop: Escape immediately ends an active inline/radio call.
    if Keyboard and key == Keyboard.KEY_ESCAPE and type(self.onClose) == "function" then
        self:onClosePressed()
        return true
    end
    -- Tab accepts the top autocomplete / autocorrect suggestion chip.
    if Keyboard and key == Keyboard.KEY_TAB
        and type(self._autocompleteItems) == "table" and self._autocompleteItems[1]
    then
        return self:applyAutocompleteSuggestion(self._autocompleteItems[1])
    end
    return false
end

return Internal
