local Chat = PsychopatzConversationChat
local Internal = Chat.Internal
local Text = Internal.Text
local TextReveal = Internal.TextReveal
local DebugTrace = Internal.DebugTrace
local traceEnabled = Internal.traceEnabled
local fontHeight = Internal.fontHeight
local wrap = Internal.wrap

local function resolveActivePortraitForMessage(chat, message)
    local owner = chat and chat.owner or nil
    if type(owner) ~= "table" then return nil end
    local overridePart = (owner.host and owner.host.activePortraitPart) or owner.activePortraitPart or nil
    if overridePart and overridePart.portrait then
        return overridePart.portrait
    end
    if owner.squadStage and type(owner.squadStage.slots) == "table" then
        local spk = tostring((type(message) == "table" and (message.speakerID or message.npcUUID)) or "")
        for i = 1, #owner.squadStage.slots do
            local slot = owner.squadStage.slots[i]
            if slot and slot.panel and (spk == "" or tostring(slot.actorID or "") == spk) then
                return slot.panel
            end
        end
        if type(owner.squadStage.getActiveSlot) == "function" then
            local active = owner.squadStage:getActiveSlot()
            if active and active.panel then return active.panel end
        end
    end
    if owner.portraitPart and owner.portraitPart.portrait then
        return owner.portraitPart.portrait
    end
    return nil
end

local function runStage(part, stage, callback)
    if type(part.runRenderStage) == "function" then
        return part:runRenderStage(stage, callback)
    end
    return callback()
end

local function hasRenderableText(message)
    if type(message) ~= "table" then return false end
    local resolved = tostring(Text.Resolve(message.payload or message) or "")
    return string.gsub(string.gsub(resolved, "^%s+", ""), "%s+$", "") ~= ""
end

function Chat:completeActiveReveal()
    local state = self._activeReveal
    if not state or state.complete then return false end
    self._activeReveal = nil
    return TextReveal and TextReveal.Complete(state) == true or false
end

function Chat:hasActiveReveal(now)
    local state = self._activeReveal
    if not state then return false end
    if TextReveal and TextReveal.IsHoldingSession(state, now) then
        return true
    end
    if state.complete then
        self._activeReveal = nil
    end
    return false
end

function Chat:bindActiveRevealTargets(portrait, body)
    local state = self._activeReveal
    if not state or state.complete or not TextReveal then return false end
    return TextReveal.BindTargets(state, portrait, body)
end

function Chat:setMessages(messages)
    self:completeActiveReveal()
    local filtered = {}
    if type(messages) == "table" then
        for i = 1, #messages do
            if hasRenderableText(messages[i]) then
                messages[i].revealComplete = true
                messages[i]._revealState = nil
                filtered[#filtered + 1] = messages[i]
            end
        end
    end
    self.messages = filtered
    self.scrollOffset = 0
    self.layoutDirty = true
end

function Chat:addMessage(message, revealOpts)
    if not hasRenderableText(message) then return false end
    self:completeActiveReveal()
    local isNpc = message.speaker ~= "player"
    if isNpc and message.revealComplete ~= true and TextReveal and TextReveal.IsEnabled() then
        local resolvedText = tostring(Text.Resolve(message.payload or message) or "")
        local opts = type(revealOpts) == "table" and revealOpts or {}
        local portrait = opts.portrait or resolveActivePortraitForMessage(self, message)
        local state = TextReveal.Start(message, {
            text = resolvedText,
            now = opts.now,
            wordsPerSec = opts.wordsPerSec,
            feeling = opts.feeling or message.feeling,
            feelingFamily = opts.feelingFamily or message.feelingFamily,
            intensity = opts.intensity or message.feelingIntensity,
            portrait = portrait,
            body = opts.body,
            speakerID = message.speakerID,
            instant = opts.instant,
        })
        message._revealState = state
        if not state.complete then
            self._activeReveal = state
        end
    else
        message.revealComplete = true
        message._revealState = nil
    end
    self.messages[#self.messages + 1] = message
    self.scrollOffset = 0
    self.layoutDirty = true
    return true
end

function Chat:setTyping(speaker)
    local previous = self.typingSpeaker
    self.typingSpeaker = speaker
    self.layoutDirty = true
    self.typingRenderSignature = nil
    if traceEnabled() and previous ~= speaker then
        DebugTrace.Record({
            source = "PsychopatzCore",
            event = "conversation.typing_state",
            data = {
                previousSpeaker = previous,
                speaker = speaker,
                messageCount = #(self.messages or {}),
                reveal = self.reveal,
                contentAlpha = self:getContentOpacity(),
            },
        })
    end
end

function Chat:buildLayout()
    local available = math.max(80, self.width - 34)
    local bubbleWidth = math.floor(available * 0.78)
    local y = (self.headerHeight or 24) + 11
    local lineH = fontHeight()
    local layouts = {}
    local index
    for index = 1, #self.messages do
        local message = self.messages[index]
        local lines = wrap(Text.Resolve(message.payload or message), bubbleWidth - 24)
        local height = math.max(46, #lines * lineH + 31)
        layouts[#layouts + 1] = {
            message = message,
            lines = lines,
            y = y,
            height = height,
            width = bubbleWidth,
        }
        y = y + height + 8
    end
    if self.typingSpeaker then
        layouts[#layouts + 1] = {
            typing = true,
            speaker = self.typingSpeaker,
            lines = { Text.Resolve({
                key = "UI_PsychopatzConversation_Typing",
                fallback = "...",
            }) },
            y = y,
            height = 39,
            width = math.floor(bubbleWidth * 0.42),
        }
        y = y + 47
    end
    self.messageLayout = layouts
    self.contentHeight = y + 4
    self.maximumScroll = math.max(
        0,
        self.contentHeight - self.height + (self.headerHeight or 24) + 5
    )
    self.scrollOffset = math.max(
        0,
        math.min(self.maximumScroll, self.scrollOffset or 0)
    )
    self.layoutDirty = false
    if traceEnabled() and self.typingSpeaker then
        local typingLayout = layouts[#layouts]
        DebugTrace.Record({
            source = "PsychopatzCore",
            event = "conversation.typing_layout",
            data = {
                speaker = self.typingSpeaker,
                y = typingLayout and typingLayout.y or nil,
                height = typingLayout and typingLayout.height or nil,
                width = typingLayout and typingLayout.width or nil,
                contentHeight = self.contentHeight,
                maximumScroll = self.maximumScroll,
                scrollOffset = self.scrollOffset,
                viewportHeight = self.height,
            },
        })
    end
end

function Chat:prerender()
    runStage(self, "prerender", function()
        PsychopatzConversationPart.prerender(self)
        if self.layoutDirty then self:buildLayout() end
    end)
end

function Chat:onMouseWheel(del)
    if self.editMode then return false end
    if self.layoutDirty then self:buildLayout() end
    self.scrollOffset = math.max(
        0,
        math.min(self.maximumScroll or 0, (self.scrollOffset or 0) + del * 38)
    )
    return true
end

function Chat:onPartResize()
    PsychopatzConversationPart.onPartResize(self)
    self.layoutDirty = true
end

return Internal
