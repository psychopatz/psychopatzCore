-- Atmosphere, mood sync, message appending, and reply queueing for Conversation Session.
-- Loaded by PsychopatzConversationSession.lua; attaches Session messaging methods.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Conversation = PsychopatzCore.Conversation
local History = Conversation.History
local Settings = Conversation.Settings
local Text = Conversation.Text
local Message = Conversation.Message
local Session = Conversation.Session or {}
Conversation.Session = Session
local I = Session.Internal or {}
Session.Internal = I

local function getAtmosphere()
    local eng = PsychopatzCore and PsychopatzCore.ConvoEngine or nil
    if eng and type(eng.ConvoAtmosphere) == "table" then return eng.ConvoAtmosphere end
    local ok, mod = pcall(require, "PsychopatzCore/ConvoEngine/PsychopatzConvoAtmosphere")
    return (ok and type(mod) == "table") and mod or nil
end

local function getRepeatHistory()
    local conv = PsychopatzCore and PsychopatzCore.Conversation or nil
    if conv and type(conv.RepeatHistory) == "table" then return conv.RepeatHistory end
    local ok, mod = pcall(require, "PsychopatzCore/Conversation/PsychopatzConversationRepeatHistory")
    return (ok and type(mod) == "table") and mod or nil
end

I.getRepeatHistory = getRepeatHistory

function Session.GetTimeGapGreeting(characterUUID, npcID, relationship, context)
    local rh = getRepeatHistory()
    if not rh or type(rh.GetLastVisitGapHours) ~= "function" then return nil, nil end
    local gap = rh.GetLastVisitGapHours(characterUUID, npcID, type(context) == "table" and context.worldAgeHours or nil)
    if gap == nil then return nil, nil end
    local topic = nil
    if gap < 2.0 then
        topic = "just_talked"
    elseif gap >= 72.0 then
        topic = "days_later"
    end
    if not topic then return nil, gap end
    pcall(require, "PsychopatzCore/Dialogue/Social/repeat_topic")
    local dlg = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue or nil
    if not dlg or type(dlg.HasPool) ~= "function" or not dlg.HasPool("core.social.time_gap_opening") then
        return nil, gap
    end
    local rel = type(relationship) == "table" and relationship or {}
    local app = tonumber(rel.approval) or 0
    local ff = (app <= -15 and "aversive") or (app >= 20 and "positive") or "neutral"
    local line = dlg.Select("core.social.time_gap_opening", {
        actorID = tostring(npcID or "npc"),
        topic = topic,
        feelingFamily = ff,
        bondClass = type(rel.bond) == "table" and rel.bond.class or nil,
        isEstranged = type(rel.bond) == "table" and rel.bond.estranged == true or false,
    })
    return (type(line) == "string" and line ~= "") and line or nil, gap
end

function Session:tickAtmosphere(isRepeat, ir)
    local atmo = getAtmosphere()
    if not atmo or type(atmo.NewPatience) ~= "function" or type(atmo.TickTurn) ~= "function" then
        return nil
    end
    if not self._atmospherePatience then
        self._atmospherePatience = atmo.NewPatience(self.context and self.context.actor or nil, self.context)
    end
    local tick = atmo.TickTurn(self._atmospherePatience, self.context and self.context.actor or nil, self.context, {
        isRepeat = isRepeat == true,
    })
    if type(tick) == "table" and tick.level == "exhausted" and ir ~= nil
        and type(atmo.IsSmallTalkIntent) == "function" and atmo.IsSmallTalkIntent(ir)
    then
        pcall(require, "PsychopatzCore/Dialogue/Social/social_patience")
        local dlg = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue or nil
        local refusal = (dlg and type(dlg.Select) == "function")
            and dlg.Select("social.patience.exhausted", self.context or {})
            or "I've got a lot on my plate - let's pick up the chatting later."
        self:queueMessage("npc", { text = refusal, fallback = refusal }, {
            portraitAnimation = "shrug",
        })
        self.pendingClose = true
        self.pendingCloseReason = "patience_exhausted"
        tick.refused = true
        tick.refusalText = refusal
        tick.closeConversation = true
        return tick
    end
    if type(tick) == "table" and type(tick.wrapCue) == "string" and tick.wrapCue ~= "" then
        self:queueMessage("npc", { text = tick.wrapCue, fallback = tick.wrapCue }, {
            portraitAnimation = "shrug",
        })
    end
    return tick
end

function Session:syncRestingMood()
    local view = self.view
    local overridePortraitPart = (view and view.host and view.host.activePortraitPart)
        or (view and view.activePortraitPart) or nil
    local activePortraitPart = (overridePortraitPart and overridePortraitPart.portrait) and overridePortraitPart
        or (view and view.portraitPart and view.portraitPart.portrait) and view.portraitPart
        or nil
    if not activePortraitPart or not activePortraitPart.portrait
        or type(activePortraitPart.portrait.setRestingMood) ~= "function"
    then
        return false
    end
    local ctx = type(self.context) == "table" and self.context or {}
    local actorConvoCtx = type(ctx.actorConversationContext) == "table" and ctx.actorConversationContext or nil
    local family = (actorConvoCtx and actorConvoCtx.feelingFamily) or ctx.feelingFamily
    if type(family) ~= "string" or family == "" then
        local rawFeeling = (actorConvoCtx and actorConvoCtx.feeling) or ctx.feeling
        local feelingStr = type(rawFeeling) == "table"
            and (rawFeeling.current or rawFeeling.primary or rawFeeling.feeling)
            or (type(rawFeeling) == "string" and rawFeeling or nil)
        if type(rawFeeling) == "table" and type(rawFeeling.family) == "string" and rawFeeling.family ~= "" then
            family = rawFeeling.family
        elseif type(feelingStr) == "string" and feelingStr ~= "" then
            local Feeling = PsychopatzCore and PsychopatzCore.Feeling or nil
            if Feeling and type(Feeling.FamilyOf) == "function" then
                family = Feeling.FamilyOf(feelingStr)
            end
        end
    end
    if type(family) == "string" and family ~= "" then
        pcall(activePortraitPart.portrait.setRestingMood, activePortraitPart.portrait, family)
        return true
    end
    return false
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
    if I.isClosed(self) then return nil, "conversation_closed" end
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
        feeling = metadata.feeling,
        feelingIntensity = metadata.feelingIntensity,
        feelingFamily = metadata.feelingFamily,
    })
    if self.persistHistory then
        History.Append(
            self.namespace, self.npcID, kind, message.payload,
            self.characterUUID, message
        )
    end
    Message.Publish(message)
    self.view.historyPart:addMessage(message)
    I.trimActiveMessages(self)
    local perfPipe = I.PerformancePipeline
    if kind == "player" then
        if perfPipe and type(perfPipe.HandleConversationMessage) == "function" then
            perfPipe.HandleConversationMessage(message, {
                view = self.view,
                session = self,
                surfaceID = self.conversationID,
            })
        end
    elseif kind == "npc" then
        self.lastNpcMessageAt = I.now()
        local overridePortraitPart = (self.view.host and self.view.host.activePortraitPart)
            or self.view.activePortraitPart or nil
        if perfPipe and type(perfPipe.HandleConversationMessage) == "function" then
            perfPipe.HandleConversationMessage(message, {
                view = self.view,
                session = self,
                surfaceID = self.conversationID,
            })
        elseif overridePortraitPart and overridePortraitPart.portrait then
            if overridePortraitPart.portrait.pulseSpeech then
                overridePortraitPart.portrait:pulseSpeech(
                    Text.Resolve(message.payload),
                    message.portraitAnimation
                )
            elseif message.portraitAnimation
                and overridePortraitPart.portrait.playAnimation
            then
                overridePortraitPart.portrait:playAnimation(
                    message.portraitAnimation
                )
            end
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

I.refreshExtensionInputControls = refreshExtensionInputControls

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
    local reveal = Conversation and Conversation.TextReveal or nil
    if reveal and type(reveal.IsEnabled) == "function" and reveal.IsEnabled() then
        -- Word-by-word streaming carries the reading cadence; keep pre-bubble '...' snappy.
        minimum = math.min(minimum, 180)
        maximum = math.min(maximum, 420)
    end
    return math.max(minimum, math.min(maximum, length / rate * 1000))
end

function Session:queueMessage(speaker, payload, metadata)
    if I.isClosed(self) then return false, "conversation_closed" end
    metadata = metadata or {}
    if payload == nil then return end
    if type(payload) == "table" and payload[1] ~= nil
        and payload.key == nil and payload.text == nil
    then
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
    local currentTime = I.now()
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
    if I.traceEnabled() and I.DebugTrace then
        I.DebugTrace.Record({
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

return Session
