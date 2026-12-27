require "PsychopatzCore/UI/Conversation/PsychopatzConversationHistory"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationText"
require "PsychopatzCore/Conversation/PsychopatzConversationMessage"
require "PsychopatzCore/Debug/PsychopatzDebugTrace"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = PsychopatzCore.Conversation or {}

local Conversation = PsychopatzCore.Conversation
local History = Conversation.History
local Settings = Conversation.Settings
local Text = Conversation.Text
local Message = Conversation.Message
local Session = Conversation.Session or {}
Conversation.Session = Session

local okPerf, PerformancePipeline = pcall(require, "PsychopatzCore/Performance/PsychopatzPerformancePipeline")
if not okPerf or type(PerformancePipeline) ~= "table" then
    PerformancePipeline = nil
end
local DebugTrace = PsychopatzCore.DebugTrace

local function traceEnabled()
    return DebugTrace and DebugTrace.IsEnabled
        and DebugTrace.IsEnabled() == true
end

local function choiceDiagnostic(session, event, data)
    if not traceEnabled() or not DebugTrace
        or type(DebugTrace.Record) ~= "function"
    then
        return
    end
    data = type(data) == "table" and data or {}
    data.conversationID = session and session.conversationID or nil
    data.npcID = session and session.npcID or nil
    DebugTrace.Record({
        source = "PsychopatzCore",
        event = event,
        data = data,
    })
end

local function now()
    return getTimeInMillis and getTimeInMillis()
        or getTimestampMs and getTimestampMs()
        or (getGameTime and getGameTime()
            and getGameTime():getWorldAgeHours() * 3600000)
        or 0
end

local function isClosed(session)
    local view = session and session.view or nil
    return session and session.closed == true
        or view and (view.lifecycleFinished == true
            or view.closed == true or view.closing == true) or false
end

local function trimActiveMessages(session)
    local limit = tonumber(session and session.spec
        and session.spec.activeMessageLimit)
    local view = session and session.view or nil
    local history = view and view.historyPart or nil
    local messages = history and history.messages or nil
    if not limit or limit < 1 or type(messages) ~= "table" then return end
    limit = math.min(512, math.floor(limit))
    while #messages > limit do table.remove(messages, 1) end
end

local function evaluate(value, context, ...)
    if type(value) == "function" then return value(context, ...) end
    return value
end

function Session.New(view, spec)
    spec = spec or {}
    local context = spec.context or {}
    local persistHistory = spec.persistHistory ~= false
    local self = {
        view = view,
        spec = spec,
        namespace = spec.namespace or "default",
        npcID = spec.npcID or spec.id or "unknown",
        characterUUID = spec.characterUUID or "unbound",
        persistHistory = persistHistory,
        context = context,
        saveUUID = spec.saveUUID
            or (persistHistory and Message.GetSaveID() or "ephemeral"),
        conversationID = spec.conversationID or Message.NewID("conversation"),
        participants = spec.participants or {},
        sequence = 0,
        queue = {},
        busy = false,
        lastNpcMessageAt = nil,
        _afterResponseQueue = {},
    }
    setmetatable(self, { __index = Session })
    return self
end

function Session:loadHistory()
    local messages = self.persistHistory and History.Get(
        self.namespace, self.npcID, self.characterUUID
    ) or {}
    self.view.historyPart:setMessages(messages)
    return messages
end

function Session:start()
    self:loadHistory()
    self:enterNode(self.spec.start or "start", self.spec.suppressStartPrompt == true)
end

function Session:getNode(nodeID)
    local node = self.spec.nodes and self.spec.nodes[nodeID] or nil
    if type(node) == "function" then node = node(self.context, self) end
    return node
end

local function speakerDetails(session, speaker, metadata)
    metadata = metadata or {}
    local source = type(speaker) == "table" and speaker or {}
    local kind = type(speaker) == "string" and speaker
        or source.kind or source.speakerKind or "npc"
    local context = session.context or {}
    local player = kind == "player"
    local speakerID = metadata.speakerID or source.speakerID or source.id
    local speakerName = metadata.speakerName or source.speakerName or source.name
    if player then
        speakerID = speakerID or metadata.playerID or session.characterUUID
        speakerName = speakerName or context.playerName
            or context.playerFullName or session.spec.playerName
    else
        speakerID = speakerID or metadata.npcID or session.npcID
        if not speakerName then
            local host = session.view and session.view.host or nil
            if host and type(host.resolveSpeakerLabel) == "function" then
                local ok, resolved = pcall(host.resolveSpeakerLabel, host)
                if ok and type(resolved) == "string" and resolved ~= "" then
                    speakerName = resolved
                end
            end
        end
        speakerName = speakerName or context.npcName
            or context.npcFullName or session.spec.npcName
    end
    return kind, tostring(speakerID or "unknown-speaker"), speakerName
end

function Session:append(speaker, payload, metadata)
    if isClosed(self) then return nil, "conversation_closed" end
    metadata = metadata or {}
    local kind, speakerID, speakerName = speakerDetails(self, speaker, metadata)
    local portraitAnimation = metadata.portraitAnimation
        or type(metadata.presentationState) == "table"
        and metadata.presentationState.portraitAnimation or nil
    local textPayload = Text.Payload(
        type(speaker) == "table" and (speaker.payload or payload) or payload
    )
    local resolvedText = tostring(Text.Resolve(textPayload) or "")
    local trimmedText = string.gsub(string.gsub(resolvedText, "^%s+", ""), "%s+$", "")
    if trimmedText == "" then
        return nil, "empty_message_text"
    end
    self.sequence = self.sequence + 1
    local message = Message.New({
        conversationID = self.conversationID,
        saveUUID = self.saveUUID,
        sequence = self.sequence,
        messageID = metadata.messageID,
        speaker = kind,
        speakerID = speakerID,
        speakerName = speakerName,
        speakerKind = metadata.speakerKind or kind,
        playerUUID = self.characterUUID,
        npcUUID = self.npcID,
        namespace = self.namespace,
        payload = textPayload,
        text = resolvedText,
        worldAgeHours = metadata.worldAgeHours,
        participants = metadata.participants or self.participants,
        visibility = metadata.visibility,
        provenance = metadata.provenance,
        source = metadata.source,
        deliveryState = metadata.deliveryState,
        presentationState = metadata.presentationState or {
            conversationUI = true,
            nameplate = false,
        },
        portraitAnimation = portraitAnimation,
        performance = metadata.performance,
    })
    if self.persistHistory then
        History.Append(
            self.namespace, self.npcID, kind, message.payload,
            self.characterUUID, message
        )
    end
    Message.Publish(message)
    self.view.historyPart:addMessage(message)
    trimActiveMessages(self)
    if kind == "npc" then
        self.lastNpcMessageAt = now()
    end
    if kind == "npc" then
        if PerformancePipeline and type(PerformancePipeline.HandleConversationMessage) == "function" then
            PerformancePipeline.HandleConversationMessage(message, {
                view = self.view,
                session = self,
                surfaceID = self.conversationID,
            })
        elseif self.view.squadStage
            and type(self.view.squadStage.pulseSpeech) == "function"
        then
            self.view.squadStage:pulseSpeech(speakerID, resolvedText, message.portraitAnimation)
        elseif self.view.portraitPart and self.view.portraitPart.portrait then
            if self.view.portraitPart.portrait.pulseSpeech then
                self.view.portraitPart.portrait:pulseSpeech(
                    Text.Resolve(message.payload),
                    message.portraitAnimation
                )
            elseif message.portraitAnimation
                and self.view.portraitPart.portrait.playAnimation
            then
                self.view.portraitPart.portrait:playAnimation(
                    message.portraitAnimation
                )
            end
        end
    end
    return message
end

function Session:queueAfterResponse(fn)
    if type(fn) ~= "function" then return false end
    if not self.busy and #(self.queue or {}) == 0 and self.pendingNext == nil and self.pendingClose ~= true then
        pcall(fn, self)
        return true
    end
    self._afterResponseQueue = self._afterResponseQueue or {}
    self._afterResponseQueue[#self._afterResponseQueue + 1] = fn
    return true
end

function Session:hasPendingMessages()
    return self.busy == true or #(self.queue or {}) > 0
end

local function refreshExtensionInputControls(session)
    local view = session and session.view or nil
    local inputPart = view and view.extensionParts
        and view.extensionParts.msgInput or nil
    if inputPart and type(inputPart.refreshControls) == "function" then
        inputPart:refreshControls()
    end
end

function Session:interMessagePauseMs()
    return math.max(
        0,
        tonumber(Settings.Get("typingInterMessagePauseMs", 650)) or 650
    )
end

function Session:delayFor(payload)
    payload = Text.Payload(payload)
    if tonumber(payload.delayMs) then return math.max(0, tonumber(payload.delayMs)) end
    local length = #Text.Resolve(payload)
    local rate = math.max(1, tonumber(Settings.Get("typingCharactersPerSecond", 38)) or 38)
    local minimum = math.max(0, tonumber(Settings.Get("typingMinimumMs", 320)) or 320)
    local maximum = math.max(minimum, tonumber(Settings.Get("typingMaximumMs", 1800)) or 1800)
    return math.max(minimum, math.min(maximum, length / rate * 1000))
end

function Session:queueMessage(speaker, payload, metadata)
    if isClosed(self) then return false, "conversation_closed" end
    metadata = metadata or {}
    if payload == nil then return end
    if type(payload) == "table" and payload[1] ~= nil
        and payload.key == nil and payload.text == nil
    then
        local index
        for index = 1, #payload do
            self:queueMessage(speaker, payload[index], metadata)
        end
        return
    end
    local normalizedPayload = Text.Payload(payload)
    local resolvedQueuedText = tostring(Text.Resolve(normalizedPayload) or "")
    if string.gsub(string.gsub(resolvedQueuedText, "^%s+", ""), "%s+$", "") == "" then
        return false, "empty_message_text"
    end
    -- Deduplicate immediate consecutive identical NPC lines (stops repeated greetings
    -- during dirty refreshes / speaker switches / radio reopens).
    if speaker == "npc" and metadata.allowDuplicate ~= true then
        local lastQ = self.queue[#self.queue]
        if lastQ and lastQ.speaker == "npc" then
            local lastQText = tostring(Text.Resolve(lastQ.payload) or "")
            if lastQText == resolvedQueuedText then
                return false, "duplicate_npc_message"
            end
        elseif self.view and self.view.historyPart and type(self.view.historyPart.messages) == "table" then
            local msgs = self.view.historyPart.messages
            local lastM = msgs[#msgs]
            if lastM and lastM.speaker == "npc" then
                local lastMText = tostring(lastM.text or Text.Resolve(lastM.payload) or "")
                if lastMText == resolvedQueuedText then
                    return false, "duplicate_npc_message"
                end
            end
        end
    end
    local currentTime = now()
    local previous = self.queue[#self.queue]
    local readyAt = math.max(currentTime, previous and previous.readyAt or 0)
    local delayMs = 0
    local pauseMs = 0
    local hasExplicitDelay = type(payload) == "table"
        and tonumber(payload.delayMs) ~= nil
    if speaker == "npc" then
        delayMs = self:delayFor(payload)
        if not hasExplicitDelay then
            local gap = self:interMessagePauseMs()
            if previous and previous.speaker == "npc" then
                pauseMs = gap
                readyAt = readyAt + pauseMs
            elseif not previous and self.lastNpcMessageAt
                and (currentTime - self.lastNpcMessageAt) < gap
            then
                local earliest = self.lastNpcMessageAt + gap
                pauseMs = math.max(0, earliest - readyAt)
                readyAt = math.max(readyAt, earliest)
            end
        end
        readyAt = readyAt + delayMs
    end
    self.queue[#self.queue + 1] = {
        speaker = speaker,
        payload = Text.Payload(payload),
        metadata = metadata,
        readyAt = readyAt,
    }
    self.busy = true
    self.view.historyPart:setTyping(self.queue[1] and self.queue[1].speaker or nil)
    refreshExtensionInputControls(self)
    if traceEnabled() then
        DebugTrace.Record({
            source = "PsychopatzCore",
            event = "conversation.reply_queued",
            data = {
                speaker = speaker,
                delayMs = delayMs,
                pauseMs = pauseMs,
                explicitDelay = hasExplicitDelay,
                queueLength = #self.queue,
                readyAt = readyAt,
            },
        })
    end
end

function Session:setPresentedChoices(choices, metadata)
    if not self.view or not self.view.choicesPart
        or type(self.view.choicesPart.setChoices) ~= "function"
    then
        return false, "choices_surface_unavailable"
    end
    choices = type(choices) == "table" and choices or {}
    metadata = type(metadata) == "table" and metadata or {}
    self.choicePresentationState = {
        source = metadata.source or "session",
        revision = metadata.revision,
        authoredCount = tonumber(metadata.authoredCount),
        presentedCount = #choices,
        busy = self.busy == true,
        pending = self.pendingChoices ~= nil,
        presentationError = metadata.presentationError,
    }
    self.view.choicesPart:setChoices(choices)
    choiceDiagnostic(self, "conversation.choices_presented", {
        source = self.choicePresentationState.source,
        revision = self.choicePresentationState.revision,
        authoredCount = self.choicePresentationState.authoredCount,
        presentedCount = self.choicePresentationState.presentedCount,
        busy = self.choicePresentationState.busy,
        pending = self.choicePresentationState.pending,
    })
    return true
end

function Session:clearChoices(reason)
    return self:setPresentedChoices({}, {
        source = reason or "clear",
    })
end

function Session:setChoices(choices)
    choices = evaluate(choices, self.context, self.currentNode, self)
    if type(choices) ~= "table" then
        choices = {}
    end
    local output = {}
    local index
    for index = 1, #choices do
        local choice = choices[index]
        local visible = evaluate(choice.visible, self.context, choice, self) ~= false
        if visible then
            local choiceText = choice.text
            if choiceText == nil and choice.textKey then
                choiceText = {
                    key = choice.textKey,
                    domain = choice.textDomain,
                    args = choice.textArgs,
                }
            end
            output[#output + 1] = {
                id = choice.id or tostring(index),
                text = evaluate(choiceText, self.context, choice, self),
                utterance = choice.utterance,
                spokenText = choice.spokenText,
                response = choice.response,
                next = choice.next,
                suppressNextPrompt = choice.suppressNextPrompt == true,
                isBackout = choice.isBackout == true,
                close = choice.close,
                closeReason = choice.closeReason,
                action = choice.action or choice.onSelect,
                afterResponse = choice.afterResponse,
                variant = choice.variant,
                onHighlightChanged = choice.onHighlightChanged,
                log = choice.log ~= false,
                enabled = evaluate(choice.enabled, self.context, choice, self) ~= false,
                -- A disabled entry may explain itself on hover, for example
                -- "Requires Dynamic Trading mod".
                tooltip = choice.tooltip,
                source = choice,
            }
        end
    end
    local authoredCount = #output
    -- A conversation definition may adapt the normalized authored choices to
    -- another typed, presentation-only choice source. Core remains the owner
    -- of the native choice part and session lifecycle; the callback is a
    -- generic seam for integrations whose contextual choices must survive
    -- pending-message completion and spec refreshes. A failing or non-table
    -- presenter result keeps the authored output intact.
    local presenter = self.view and self.view.spec
        and self.view.spec.choicePresentation or nil
    local presentationError
    local presentedByCallback = false
    if type(presenter) == "function" then
        local ok, presented = pcall(
            presenter, self.view, output, choices, self
        )
        if ok and type(presented) == "table" then
            output = presented
            presentedByCallback = true
        elseif not ok then
            presentationError = tostring(presented)
            choiceDiagnostic(self, "conversation.choice_presentation_error", {
                authoredCount = #output,
                error = presentationError,
            })
        end
    end
    return self:setPresentedChoices(output, {
        source = presentationError and "authored_fallback"
            or presentedByCallback and "choice_presentation" or "session",
        authoredCount = authoredCount,
        presentationError = presentationError,
    })
end

function Session:enterNode(nodeID, suppressPrompt)
    local node = self:getNode(nodeID)
    self.currentNodeID = nodeID
    self.currentNode = node
    self:clearChoices("enter_node")
    if not node then
        self.view:close("missing_node:" .. tostring(nodeID))
        return
    end
    if not suppressPrompt then
        local npc = evaluate(node.npc or node.message, self.context, self)
        if npc then
            self:queueMessage("npc", npc, {
                portraitAnimation = node.portraitAnimation,
            })
        end
    end
    self.pendingChoices = node.choices or {}
    if #self.queue == 0 then
        self:setChoices(self.pendingChoices)
        self.pendingChoices = nil
    end
end

function Session:selectChoice(choice)
    if self.busy or not choice or choice.enabled == false then return false end
    self:clearChoices("select_choice")
    if choice.log ~= false then
        self:append(
            "player",
            evaluate(
                choice.utterance or choice.spokenText or choice.text,
                self.context,
                choice.source,
                self
            )
        )
    end
    evaluate(choice.action, self.context, choice.source, self)
    local response = evaluate(choice.response, self.context, choice.source, self)
    if response then self:queueMessage("npc", response) end
    self.pendingChoiceHadResponse = response ~= nil
    self.pendingSuppressNextPrompt = choice.suppressNextPrompt == true
    self.pendingAfterResponse = choice.afterResponse or (choice.source and choice.source.afterResponse)
    self.pendingNext = evaluate(choice.next, self.context, choice.source, self)
    self.pendingClose = evaluate(choice.close, self.context, choice.source, self) == true
    self.pendingCloseReason = evaluate(
        choice.closeReason,
        self.context,
        choice.source,
        self
    )
    if #self.queue == 0 then self:finishPending() end
    return true
end

function Session:finishPending()
    if #(self.queue or {}) > 0 then return end
    self.busy = false
    self.view.historyPart:setTyping(nil)
    if self.pendingClose then
        self.pendingClose = nil
        self.pendingChoiceHadResponse = nil
        local reason = self.pendingCloseReason or "choice_close"
        self.pendingCloseReason = nil
        self.view:close(reason)
        return
    end
    self.pendingCloseReason = nil
    local afterFn = self.pendingAfterResponse
    self.pendingAfterResponse = nil
    local queuedAfter = self._afterResponseQueue
    local hasQueuedAfter = type(queuedAfter) == "table" and #queuedAfter > 0
    if hasQueuedAfter then
        self._afterResponseQueue = {}
    end
    if type(afterFn) == "function" or hasQueuedAfter then
        local savedNext = self.pendingNext
        local savedHadResp = self.pendingChoiceHadResponse
        local savedSuppress = self.pendingSuppressNextPrompt
        local savedChoices = self.pendingChoices
        self.pendingNext = nil
        self.pendingChoiceHadResponse = nil
        self.pendingSuppressNextPrompt = nil
        self.pendingChoices = nil
        if type(afterFn) == "function" then
            local okAfter, transitioned = pcall(afterFn, self.context, self)
            if okAfter and transitioned == true then
                refreshExtensionInputControls(self)
                return
            end
        end
        if hasQueuedAfter then
            for i = 1, #queuedAfter do
                local fn = queuedAfter[i]
                if type(fn) == "function" then
                    local okQ, transitioned = pcall(fn, self)
                    if okQ and transitioned == true then
                        refreshExtensionInputControls(self)
                        return
                    end
                end
            end
        end
        if self.pendingNext == nil then
            self.pendingNext = savedNext
            self.pendingChoiceHadResponse = savedHadResp
            self.pendingSuppressNextPrompt = savedSuppress
        end
        if self.pendingChoices == nil then
            self.pendingChoices = savedChoices
        end
    end
    if self.pendingNext then
        local nextID = self.pendingNext
        local hadResponse = self.pendingChoiceHadResponse == true
        local suppressNext = self.pendingSuppressNextPrompt == true
        self.pendingNext = nil
        self.pendingChoiceHadResponse = nil
        self.pendingSuppressNextPrompt = nil
        self:enterNode(nextID, suppressNext or (hadResponse and nextID == self.currentNodeID))
        return
    end
    self.pendingChoiceHadResponse = nil
    self.pendingSuppressNextPrompt = nil
    if self.pendingChoices then
        local choices = self.pendingChoices
        self.pendingChoices = nil
        self:setChoices(choices)
    end
    refreshExtensionInputControls(self)
end

function Session:update()
    local queued = self.queue[1]
    local currentTime = now()
    if queued and currentTime >= queued.readyAt then
        local released = queued
        table.remove(self.queue, 1)
        self:append(released.speaker, released.payload, released.metadata)
        queued = self.queue[1]
        self.view.historyPart:setTyping(queued and queued.speaker or nil)
        if traceEnabled() then
            DebugTrace.Record({
                source = "PsychopatzCore",
                event = "conversation.reply_released",
                data = {
                    speaker = released.speaker,
                    delayReadyAt = released.readyAt,
                    releasedAt = currentTime,
                    remaining = #self.queue,
                },
            })
        end
    end
    if #self.queue == 0 and self.busy then self:finishPending() end
end

return Session
