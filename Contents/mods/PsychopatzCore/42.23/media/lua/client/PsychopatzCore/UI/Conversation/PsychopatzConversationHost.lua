-- Unified conversation session host & active-host registry.
--
-- Single authority over session lifecycle, channel normalization, active-host
-- lookup, event-driven dirty refresh, busy-safe choice updates, speaker label
-- resolution, and on-demand inspector diagnostics across Full View, Radio
-- Inline, and World Inline surfaces.
-- Kahlua2 / Lua 5.1 safe.

require "PsychopatzCore/UI/Conversation/PsychopatzConversationLifecycle"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationSession"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = PsychopatzCore.Conversation or {}

local Channel = require "PsychopatzCore/Conversation/PsychopatzConversationChannel"
local Util = require "PsychopatzCore/Collections/PC_Util"

local Conversation = PsychopatzCore.Conversation
local Lifecycle = Conversation.Lifecycle
local Host = Conversation.Host or {}
Conversation.Host = Host
Host.__index = Host

Conversation._activeHosts = Conversation._activeHosts or {}

local function safeCall(tag, fn, ...)
    if type(fn) ~= "function" then return false, nil end
    if Util and type(Util.safeBoundary) == "function" then
        return Util.safeBoundary(tag, fn, ...)
    end
    local ok, res = pcall(fn, ...)
    return ok, res
end

local function loadSocialLines()
    local social = PsychopatzCore and PsychopatzCore.Conversation
        and PsychopatzCore.Conversation.SocialLines or nil
    if not social then
        local ok, loaded = pcall(require, "PsychopatzCore/Conversation/PsychopatzConversationSocialLines")
        if ok and type(loaded) == "table" then social = loaded end
    end
    return social
end

local function matchesActorInList(list, aKey, sKey)
    if type(list) ~= "table" then return false end
    if aKey ~= "" and list[aKey] == true then return true end
    if sKey ~= "" and list[sKey] == true then return true end
    for i = 1, #list do
        local raw = list[i]
        local entry = type(raw) == "table"
            and tostring(raw.actorID or raw.id or raw.npcID or "")
            or tostring(raw or "")
        if entry ~= "" and (entry == aKey or entry == sKey) then
            return true
        end
    end
    for k, v in pairs(list) do
        if type(k) == "string" and k ~= "" and v ~= false and v ~= nil then
            if k == aKey or k == sKey then return true end
        end
    end
    return false
end

local function hostMatchesActor(host, aKey, sKey)
    if not host or host.closed == true then return false end
    local spec = host.spec
    if type(spec) == "table" then
        local vID = tostring(spec.npcID or spec.id or "")
        local vSrc = tostring(spec.sourceActorID or "")
        if (aKey ~= "" and (vID == aKey or vSrc == aKey))
            or (sKey ~= "" and (vID == sKey or vSrc == sKey))
        then
            return true
        end
        if type(spec.matchActorID) == "function" then
            local ok, matched = safeCall("Conversation.Host.matchActorID", spec.matchActorID, aKey, sKey, host)
            if ok and matched == true then return true end
        end
        if matchesActorInList(spec.groupActorIDs, aKey, sKey) then
            return true
        end
        if matchesActorInList(spec.squadMembers, aKey, sKey) then
            return true
        end
    end
    if host.session then
        local sessID = tostring(host.session.npcID or "")
        if sessID ~= "" and (sessID == aKey or sessID == sKey) then
            return true
        end
        if matchesActorInList(host.session.participants, aKey, sKey) then
            return true
        end
    end
    return false
end

function Conversation.RegisterActiveHost(host)
    if not host then return false end
    local list = Conversation._activeHosts
    for i = #list, 1, -1 do
        if list[i] == host then
            table.remove(list, i)
        end
    end
    list[#list + 1] = host
    return true
end

function Conversation.UnregisterActiveHost(host)
    if not host then return false end
    local list = Conversation._activeHosts
    local removed = false
    for i = #list, 1, -1 do
        if list[i] == host then
            table.remove(list, i)
            removed = true
        end
    end
    return removed
end

function Conversation.GetActiveHosts()
    return Conversation._activeHosts
end

function Conversation.GetActiveHost(actorID, sourceActorID)
    local list = Conversation._activeHosts
    local aKey = tostring(actorID or "")
    local sKey = tostring(sourceActorID or "")
    if aKey == "" and sKey == "" then
        for i = #list, 1, -1 do
            local h = list[i]
            if h and h.closed ~= true then return h end
        end
        return nil
    end
    for i = #list, 1, -1 do
        local h = list[i]
        if hostMatchesActor(h, aKey, sKey) then
            return h
        end
    end
    return nil
end

function Conversation.MarkActorDirty(actorID, sourceActorID)
    local list = Conversation._activeHosts
    local aKey = tostring(actorID or "")
    local sKey = tostring(sourceActorID or "")
    local count = 0
    for i = 1, #list do
        local h = list[i]
        if h and h.closed ~= true then
            if (aKey == "" and sKey == "") or hostMatchesActor(h, aKey, sKey) then
                h._dirty = true
                if aKey ~= "" then h._dirtyActorID = aKey end
                count = count + 1
            end
        end
    end
    return count
end

local function makeHeadlessHistoryPart()
    local part = {
        messages = {},
        typingSpeaker = nil,
    }
    function part:setMessages(messages)
        self.messages = messages or {}
    end
    function part:addMessage(message)
        self.messages[#self.messages + 1] = message
    end
    function part:setTyping(speaker)
        self.typingSpeaker = speaker
    end
    return part
end

local function makeHeadlessChoicesPart()
    local part = {
        choices = {},
    }
    function part:setChoices(choices)
        self.choices = choices or {}
    end
    return part
end

local function applyChannelToSpec(spec, surfaceOverride)
    spec = type(spec) == "table" and spec or {}
    local opts = surfaceOverride and { surface = surfaceOverride } or nil
    local channel = Channel.Resolve(spec, opts)
    spec.channel = channel
    spec.context = type(spec.context) == "table" and spec.context or {}
    Channel.ToDSLContext(channel, spec.context)
    return spec, channel
end

local function emitEvent(host, eventName, payload)
    local cb = host and host._onEvent or nil
    if type(cb) == "function" then
        safeCall("Conversation.Host.onEvent", cb, eventName, payload, host)
    end
end

local function syncKnowledgeIntoContext(ctx, snapshot)
    if type(ctx) ~= "table" or type(snapshot) ~= "table" then return end
    if snapshot.nameKnown == true and snapshot.knownName and snapshot.knownName ~= "" then
        ctx.npcName = snapshot.knownName
        ctx.knownName = snapshot.knownName
        ctx.identityState = "known"
        ctx.identityNameKnown = true
    end
    if snapshot.nicknameKnown == true and snapshot.knownNickname then
        ctx.nicknameKnown = true
        ctx.knownNickname = snapshot.knownNickname
    end
    if snapshot.surnameKnown == true and snapshot.knownSurname then
        ctx.surnameKnown = true
        ctx.knownSurname = snapshot.knownSurname
    end
    if snapshot.factionKnown == true and (snapshot.factionName or type(snapshot.factionBanner) == "table") then
        ctx.factionKnown = true
        ctx.factionID = snapshot.factionID or ctx.factionID
        if snapshot.factionName then ctx.factionName = snapshot.factionName end
        if type(snapshot.factionPresentation) == "table" then
            ctx.factionPresentation = snapshot.factionPresentation
        end
        if type(snapshot.factionBanner) == "table" then
            ctx.factionBanner = snapshot.factionBanner
        end
        if type(snapshot.factionColor) == "table" then
            ctx.factionColor = snapshot.factionColor
        end
    end
    if snapshot.roleKnown == true and snapshot.knownRoleID then
        ctx.roleKnown = true
        ctx.knownRoleID = snapshot.knownRoleID
        ctx.knownRoleLabel = snapshot.knownRoleLabel
    end
    if type(ctx.knowledge) == "table" then
        for k, v in pairs(snapshot) do
            ctx.knowledge[k] = v
        end
    end
end

function Host.New(spec, options)
    options = type(options) == "table" and options or {}
    local view = options.view
    local surface = options.surface or (view and "full" or nil)
    local normalizedSpec, channel = applyChannelToSpec(spec, surface)
    local isHeadless = view == nil

    local host = setmetatable({
        spec = normalizedSpec,
        channel = channel,
        surface = channel.surface,
        view = view,
        headless = isHeadless,
        session = nil,
        closed = false,
        closing = false,
        lifecycleStarted = false,
        lifecycleFinished = false,
        lifecycleState = nil,
        closeReason = nil,
        historyPart = (view and view.historyPart) or options.historyPart or makeHeadlessHistoryPart(),
        choicesPart = (view and view.choicesPart) or options.choicesPart or makeHeadlessChoicesPart(),
        portraitPart = view and view.portraitPart or nil,
        squadStage = view and view.squadStage or nil,
        extensionParts = (view and view.extensionParts) or options.extensionParts or {},
        _onEvent = options.onEvent,
        _skipLifecycle = options.skipLifecycle == true,
        _skipSessionUpdate = options.skipSessionUpdate == true,
        _dirty = false,
        _dirtyActorID = nil,
        _knowledgeRevision = nil,
        _unsubscribeKnowledge = nil,
        _statusText = "",
        _transcript = {},
    }, Host)

    if view then
        view.host = host
    end

    if not host._skipLifecycle then
        local started, reason = Lifecycle and Lifecycle.Begin
            and Lifecycle.Begin(host) or true
        if not started then
            host.closed = true
            host.lifecycleError = reason or "lifecycle_rejected"
            return host
        end
    end

    local sessionOwner = view or host
    host.session = Conversation.Session.New(sessionOwner, normalizedSpec)
    host.session.host = host
    if isHeadless then
        host.session:loadHistory()
        host.session.currentNodeID = normalizedSpec.start or "start"
        host.session.currentNode = host.session:getNode(host.session.currentNodeID)
    end

    local knowledgeClient = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
    if knowledgeClient and type(knowledgeClient.Subscribe) == "function" then
        host._unsubscribeKnowledge = knowledgeClient.Subscribe(function(actorID, snapshot, sourceActorID)
            host:onKnowledgeChanged(actorID, snapshot, sourceActorID)
        end)
    end

    Conversation.RegisterActiveHost(host)
    return host
end

function Host:attachView(view)
    if not view then return end
    self.view = view
    self.headless = false
    if view.historyPart then self.historyPart = view.historyPart end
    if view.choicesPart then self.choicesPart = view.choicesPart end
    if view.portraitPart then self.portraitPart = view.portraitPart end
    if view.squadStage then self.squadStage = view.squadStage end
    if view.extensionParts then self.extensionParts = view.extensionParts end
    if self.session then
        self.session.view = view
    end
end

function Host:onKnowledgeChanged(actorID, snapshot, sourceActorID)
    if self.closed or self.closing then return end
    local aKey = tostring(actorID or "")
    local sKey = tostring(sourceActorID or "")
    if not hostMatchesActor(self, aKey, sKey) then return end
    if type(snapshot) == "table" then
        self._knowledgeRevision = tonumber(snapshot.revision) or self._knowledgeRevision
        local ctx = self.spec and self.spec.context or nil
        if type(ctx) == "table" then
            syncKnowledgeIntoContext(ctx, snapshot)
        end
    end
    self._dirty = true
    self._dirtyActorID = aKey ~= "" and aKey or sKey
end

function Host:markDirty(actorID)
    self._dirty = true
    if actorID then self._dirtyActorID = tostring(actorID) end
end

function Host:hasParticipant(actorID, sourceActorID)
    return hostMatchesActor(self, tostring(actorID or ""), tostring(sourceActorID or ""))
end

local MAX_MIRRORED_EVENTS = 32

function Host:mirrorAmbientLine(actorID, speakerName, text, metadata)
    if self.closed == true or self.closing == true then
        return false, "host_closed"
    end
    local clean = tostring(text or "")
    clean = string.gsub(string.gsub(clean, "^%s+", ""), "%s+$", "")
    if clean == "" then return false, "empty_text" end
    metadata = type(metadata) == "table" and metadata or {}

    local eventID = tostring(metadata.eventID or metadata.messageID or "")
    if eventID ~= "" then
        self._mirroredEventSet = self._mirroredEventSet or {}
        self._mirroredEventOrder = self._mirroredEventOrder or {}
        if self._mirroredEventSet[eventID] == true then
            return false, "duplicate_event"
        end
        self._mirroredEventSet[eventID] = true
        self._mirroredEventOrder[#self._mirroredEventOrder + 1] = eventID
        while #self._mirroredEventOrder > MAX_MIRRORED_EVENTS do
            local evicted = table.remove(self._mirroredEventOrder, 1)
            if evicted ~= nil then self._mirroredEventSet[evicted] = nil end
        end
    end

    local resolvedID = tostring(actorID or (self.spec and self.spec.npcID) or "unknown-speaker")
    local resolvedName = (type(speakerName) == "string" and speakerName ~= "") and speakerName or nil
    if not resolvedName then
        local ctx = self.spec and self.spec.context or nil
        if type(ctx) == "table" and type(ctx.resolveSpeakerName) == "function" then
            local okName, nm = safeCall("Conversation.Host.resolveSpeakerName", ctx.resolveSpeakerName, resolvedID)
            if okName and type(nm) == "string" and nm ~= "" then
                resolvedName = nm
            end
        end
    end
    if not resolvedName then
        resolvedName = self:resolveSpeakerLabel()
    end

    local presState = type(metadata.presentationState) == "table" and {} or nil
    if presState then
        for k, v in pairs(metadata.presentationState) do presState[k] = v end
    else
        presState = {}
    end
    presState.conversationUI = true
    presState.ambient = true
    if presState.skipInlineOverhead == nil then
        presState.skipInlineOverhead = metadata.skipInlineOverhead ~= false
    end

    local Message = Conversation.Message
    local message = nil
    if type(metadata.message) == "table" then
        message = {}
        for k, v in pairs(metadata.message) do message[k] = v end
        message.speaker = message.speaker or "npc"
        message.speakerID = resolvedID
        message.speakerName = resolvedName
        message.text = clean
        message.payload = message.payload or { text = clean, fallback = clean }
        message.ambient = true
        message.presentationState = presState
    elseif Message and type(Message.New) == "function" then
        message = Message.New({
            conversationID = self.session and self.session.conversationID or nil,
            saveUUID = self.session and self.session.saveUUID or "ephemeral",
            messageID = eventID ~= "" and eventID or nil,
            speaker = "npc",
            speakerID = resolvedID,
            speakerName = resolvedName,
            speakerKind = "npc",
            playerUUID = self.session and self.session.characterUUID or "unbound",
            npcUUID = resolvedID,
            namespace = self.session and self.session.namespace or (self.spec and self.spec.namespace) or "default",
            payload = { text = clean, fallback = clean },
            text = clean,
            source = metadata.source or "ambient_mirror",
            presentationState = presState,
        })
        message.ambient = true
    else
        message = {
            messageID = eventID ~= "" and eventID or nil,
            speaker = "npc",
            speakerID = resolvedID,
            speakerName = resolvedName,
            text = clean,
            payload = { text = clean, fallback = clean },
            ambient = true,
            presentationState = presState,
        }
    end

    local history = self.historyPart or (self.view and self.view.historyPart) or nil
    if not history or type(history.addMessage) ~= "function" then
        return false, "history_unavailable"
    end
    history:addMessage(message)

    local limit = tonumber(self.spec and self.spec.activeMessageLimit)
    if limit and limit >= 1 and type(history.messages) == "table" then
        limit = math.min(512, math.floor(limit))
        while #history.messages > limit do table.remove(history.messages, 1) end
    end

    local stage = self.squadStage or (self.view and self.view.squadStage) or nil
    if stage and type(stage.pulseSpeech) == "function" then
        safeCall("Conversation.Host.squadPulseSpeech", stage.pulseSpeech, stage, resolvedID, clean)
    end
    return true, message
end

function Host:start()
    if self.closed or not self.session then return false end
    self.session:start()
    emitEvent(self, "snapshot_changed", self:getSnapshot())
    return true
end

function Host:isConversationInteractive()
    if self.view and self.view ~= self and type(self.view.isConversationInteractive) == "function" then
        return self.view:isConversationInteractive() == true
    end
    local guard = self.spec and self.spec.choiceInteractionGuard
    if type(guard) == "function" then
        local ok, allowed = safeCall("Conversation.Host.choiceInteractionGuard", guard, self)
        if not ok or allowed == false then return false end
    end
    return self.closed ~= true
        and self.closing ~= true
        and self.session ~= nil
        and self.session.busy ~= true
        and #(self.session.queue or {}) == 0
end

function Host:updateLifecycle()
    if self.closed or self.lifecycleFinished then return nil end
    local target = self.view or self
    local interruption = Lifecycle and Lifecycle.Update
        and Lifecycle.Update(target) or nil
    if interruption then
        self:close(interruption)
    end
    return interruption
end

function Host:evaluateNodeChoices(node)
    if type(node) ~= "table" then return {} end
    local nextChoices = node.choices
    if type(nextChoices) == "function" then
        local ok, evaluated = safeCall(
            "Conversation.Host.nodeChoices",
            nextChoices,
            self.session and self.session.context or {},
            self.session
        )
        nextChoices = (ok and type(evaluated) == "table") and evaluated or {}
    end
    return type(nextChoices) == "table" and nextChoices or {}
end

function Host:applyNodeChoices(node)
    if not self.session or type(node) ~= "table" then return false end
    self.session.currentNode = node
    local nextChoices = self:evaluateNodeChoices(node)
    if self.session.pendingChoices ~= nil
        or self.session.busy == true
        or #(self.session.queue or {}) > 0
    then
        self.session.pendingChoices = nextChoices
    else
        self.session:setChoices(nextChoices)
    end
    return true
end

function Host:refreshSpec(newSpec)
    if type(newSpec) ~= "table" then return false end
    local keepSurface = newSpec.surface or self.surface
    local spec, channel = applyChannelToSpec(newSpec, keepSurface)
    self.spec = spec
    self.channel = channel
    self.surface = channel.surface

    if self.session then
        local prevNpcID = tostring(self.session.npcID or "")
        local prevCtx = self.session.context or {}
        local nextNpcID = tostring(spec.npcID or spec.id or self.session.npcID or "")
        local speakerChanged = (prevNpcID ~= "" and nextNpcID ~= "" and prevNpcID ~= nextNpcID)
        local social = nil
        if speakerChanged then
            social = loadSocialLines()
            self.session.pausedActors = self.session.pausedActors or {}
            if social and prevNpcID ~= "" then
                local sayLine, ackLine = social.ResolvePauseSwitch(prevCtx, prevNpcID .. "->" .. nextNpcID)
                if sayLine and type(self.session.append) == "function" then
                    safeCall("Conversation.Host.pauseSay", self.session.append, self.session, "player", sayLine)
                end
                if ackLine and type(self.session.append) == "function" then
                    safeCall("Conversation.Host.pauseAck", self.session.append, self.session, "npc", ackLine)
                end
                self.session.pausedActors[prevNpcID] = true
            end
        end

        self.session.spec = spec
        self.session.context = spec.context or {}
        self.session.npcID = nextNpcID ~= "" and nextNpcID or self.session.npcID
        self.session.characterUUID = spec.characterUUID or self.session.characterUUID

        local nodeID = speakerChanged and (spec.start or "landing") or self.session.currentNodeID
        if speakerChanged and nodeID then
            self.session.currentNodeID = nodeID
        end
        local node = nodeID and spec.nodes and spec.nodes[nodeID] or nil

        if speakerChanged then
            self.session.actorConversationService = nil
            self.session.queue = {}
            self.session.busy = false
            self.session.pendingChoices = nil
            self.session.pendingNext = nil
            self.session.pendingClose = nil
            self.session.pendingCloseReason = nil
            self.session.pendingChoiceHadResponse = nil
            self.session.pendingSuppressNextPrompt = nil
            if type(self.session.clearChoices) == "function" then
                self.session:clearChoices("speaker_switch")
            end
            if self.historyPart and type(self.historyPart.setTyping) == "function" then
                self.historyPart:setTyping(nil)
            end
            local messages = self.session:loadHistory()
            if social and self.session.pausedActors[nextNpcID] == true then
                self.session.pausedActors[nextNpcID] = nil
                local resumeLine = social.ResolveResume(spec.context or {}, nextNpcID)
                if resumeLine and type(self.session.queueMessage) == "function" then
                    self.session:queueMessage("npc", resumeLine)
                end
            elseif type(messages) == "table" and #messages == 0 and node then
                local greeting = node.npc or node.message
                if type(greeting) == "function" then
                    local ok, evaluated = safeCall("Conversation.Host.greeting", greeting, self.session.context, self.session)
                    greeting = ok and evaluated or nil
                end
                if greeting then
                    self.session:queueMessage("npc", greeting, {
                        portraitAnimation = node.portraitAnimation,
                    })
                end
            end
        end

        if node then
            self:applyNodeChoices(node)
        end
    end

    emitEvent(self, "spec_refreshed", self)
    emitEvent(self, "snapshot_changed", self:getSnapshot())
    return true
end

function Host:flushDirty()
    if self._dirty ~= true or self.closed or self.closing then
        return false
    end
    self._dirty = false
    local target = self.view or self
    local spec = self.spec
    if type(spec) == "table" then
        local knowledge = nil
        local kc = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
        if kc and type(kc.Get) == "function" then
            local lookupID = self._dirtyActorID or spec.npcID or spec.sourceActorID
            if lookupID then knowledge = kc.Get(lookupID) end
        end
        if type(spec.rebuildOnDirty) == "function" then
            local ok, rebuilt = safeCall("Conversation.Host.rebuildOnDirty", spec.rebuildOnDirty, target, knowledge, self.channel)
            if ok and type(rebuilt) == "table" then
                return self:refreshSpec(rebuilt)
            end
        elseif type(spec.refreshPresentation) == "function" then
            local ok, refreshed = safeCall("Conversation.Host.refreshPresentation", spec.refreshPresentation, target)
            if ok and type(refreshed) == "table" and refreshed ~= spec then
                return self:refreshSpec(refreshed)
            end
        end
    end
    if self.session and self.session.currentNode then
        self:applyNodeChoices(self.session.currentNode)
    end
    emitEvent(self, "spec_refreshed", self)
    emitEvent(self, "snapshot_changed", self:getSnapshot())
    return true
end

function Host:tick(_nowMs)
    if self.closed or self.closing then return nil end
    if not self._skipLifecycle then
        local interruption = self:updateLifecycle()
        if interruption or self.closed then
            return interruption
        end
    end
    if self._dirty == true then
        self:flushDirty()
    end
    if not self._skipSessionUpdate and self.session and type(self.session.update) == "function" then
        self.session:update()
    end
    return nil
end

function Host:resolveSpeakerLabel()
    local spec = self.spec
    if type(spec) == "table" then
        local ctx = type(spec.context) == "table" and spec.context or nil
        local know = type(spec.knowledge) == "table" and spec.knowledge or (ctx and type(ctx.knowledge) == "table" and ctx.knowledge or nil)
        if type(spec.formatSpeakerLabel) == "function" then
            local ok, label = safeCall("Conversation.Host.formatSpeakerLabel", spec.formatSpeakerLabel, ctx, know, self.channel)
            if ok and type(label) == "string" and label ~= "" then
                return label
            end
        end
        if know and know.nameKnown == true and know.knownName and tostring(know.knownName) ~= "" then
            return tostring(know.knownName)
        end
        if spec.publicName and tostring(spec.publicName) ~= "" then
            return tostring(spec.publicName)
        end
        if ctx and ctx.publicName and tostring(ctx.publicName) ~= "" then
            return tostring(ctx.publicName)
        end
        if know and know.nameKnown == false then
            return "Stranger"
        end
        if spec.npcName and tostring(spec.npcName) ~= "" then
            return tostring(spec.npcName)
        end
        if ctx and ctx.npcName and tostring(ctx.npcName) ~= "" then
            return tostring(ctx.npcName)
        end
    end
    return "Stranger"
end

function Host:submitText(value, widget)
    local spec = self.spec or {}
    local target = self.view or self
    if type(spec.onSubmit) == "function" then
        return spec.onSubmit(target, value, widget, self)
    end
    if type(spec.onInlineSubmit) == "function" then
        return spec.onInlineSubmit(target, value, widget, self)
    end
    local Input = Conversation.ActorInput
    if not Input or type(Input.Submit) ~= "function" then
        return false, "actor_input_unavailable"
    end
    return Input.Submit(target, value, widget)
end

function Host:selectChoice(choiceOrID)
    if self.closed or not self.session then return false end
    if not self:isConversationInteractive() then return false end
    local choice = choiceOrID
    if type(choiceOrID) ~= "table" then
        local targetID = tostring(choiceOrID or "")
        local list = self.choicesPart and self.choicesPart.choices or {}
        choice = nil
        for i = 1, #list do
            local item = list[i]
            if type(item) == "table" and tostring(item.id or "") == targetID then
                choice = item
                break
            end
        end
    end
    if not choice or choice.enabled == false then return false end
    if type(self.spec.onSelectChoice) == "function" then
        return self.spec.onSelectChoice(self, choice)
    end
    return self.session:selectChoice(choice)
end

function Host:getSnapshot()
    local label = self:resolveSpeakerLabel()
    local title = (self.spec and self.spec.inlineTitle and tostring(self.spec.inlineTitle) ~= "")
        and tostring(self.spec.inlineTitle) or label
    return {
        speakerLabel = label,
        title = title,
        channel = self.channel,
        interactive = self:isConversationInteractive(),
        busy = self.session ~= nil and self.session.busy == true,
        statusText = self._statusText or "",
        transcript = self._transcript or {},
        quickReplies = self._quickReplies or {},
        choices = (self.choicesPart and self.choicesPart.choices) or {},
    }
end

function Host:getDiagnostics()
    local session = self.session
    local ch = self.channel or {}
    local activeChoiceIDs = {}
    local presented = self.choicesPart and self.choicesPart.choices or nil
    if type(presented) == "table" then
        for i = 1, #presented do
            local item = presented[i]
            if type(item) == "table" then
                activeChoiceIDs[#activeChoiceIDs + 1] = tostring(item.id or i)
            end
        end
    end
    local pendingCount = 0
    if session and type(session.pendingChoices) == "table" then
        pendingCount = #session.pendingChoices
    elseif session and type(session.pendingChoices) == "function" then
        pendingCount = -1
    end
    local caps = {}
    if type(ch.capabilities) == "table" then
        for k, v in pairs(ch.capabilities) do
            if v == true then caps[#caps + 1] = k end
        end
        Util.sort(caps)
    end
    return {
        surface = self.surface,
        medium = ch.medium,
        isRemote = ch.isRemote == true,
        signalQuality = ch.signalQuality,
        freqKhz = ch.freqKhz,
        capabilities = caps,
        npcID = session and session.npcID or (self.spec and self.spec.npcID or nil),
        sourceActorID = self.spec and self.spec.sourceActorID or nil,
        knowledgeRevision = self._knowledgeRevision,
        currentNodeID = session and session.currentNodeID or nil,
        busy = session ~= nil and session.busy == true,
        queueLength = session and #(session.queue or {}) or 0,
        pendingChoicesCount = pendingCount,
        activeChoiceIDs = activeChoiceIDs,
        dirty = self._dirty == true,
        lastSocialAct = self._lastSocialAct,
        hostilityCount = tonumber(self._hostilityCount) or 0,
        lastSocialState = self._lastSocialState,
    }
end

function Host:close(reason)
    if self.closed then return false end
    self.closed = true
    self.closeReason = reason or self.closeReason or "host_closed"
    if type(self._unsubscribeKnowledge) == "function" then
        self._unsubscribeKnowledge()
        self._unsubscribeKnowledge = nil
    end
    Conversation.UnregisterActiveHost(self)
    if not self._skipLifecycle and Lifecycle and Lifecycle.Finish then
        Lifecycle.Finish(self.view or self, self.closeReason)
    end
    return true
end

function Host:destroy(reason)
    return self:close(reason or "destroyed")
end

return Host
