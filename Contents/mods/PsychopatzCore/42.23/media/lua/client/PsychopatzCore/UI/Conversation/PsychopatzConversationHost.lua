-- Unified conversation session host & active-host registry.
-- Kahlua2 / Lua 5.1 safe.

require "PsychopatzCore/UI/Conversation/PsychopatzConversationLifecycle"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationSession"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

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

local function matchesActorInList(list, aKey, sKey)
    if type(list) ~= "table" then return false end
    if aKey ~= "" and list[aKey] == true then return true end
    if sKey ~= "" and list[sKey] == true then return true end
    for i = 1, #list do
        local raw = list[i]
        local entry = type(raw) == "table"
            and tostring(raw.actorID or raw.id or raw.npcID or "")
            or tostring(raw or "")
        if entry ~= "" and (entry == aKey or entry == sKey) then return true end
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
        if matchesActorInList(spec.groupActorIDs, aKey, sKey) then return true end
        if matchesActorInList(spec.squadMembers, aKey, sKey) then return true end
    end
    if host.session then
        local sessID = tostring(host.session.npcID or "")
        if sessID ~= "" and (sessID == aKey or sessID == sKey) then return true end
        if matchesActorInList(host.session.participants, aKey, sKey) then return true end
    end
    return false
end

function Conversation.RegisterActiveHost(host)
    if not host then return false end
    local list = Conversation._activeHosts
    for i = #list, 1, -1 do
        if list[i] == host then table.remove(list, i) end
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
        if hostMatchesActor(h, aKey, sKey) then return h end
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
    local part = { messages = {}, typingSpeaker = nil }
    function part:setMessages(messages) self.messages = messages or {} end
    function part:addMessage(message) self.messages[#self.messages + 1] = message end
    function part:setTyping(speaker) self.typingSpeaker = speaker end
    return part
end

local function makeHeadlessChoicesPart()
    local part = { choices = {} }
    function part:setChoices(choices) self.choices = choices or {} end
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
        if type(snapshot.factionPresentation) == "table" then ctx.factionPresentation = snapshot.factionPresentation end
        if type(snapshot.factionBanner) == "table" then ctx.factionBanner = snapshot.factionBanner end
        if type(snapshot.factionColor) == "table" then ctx.factionColor = snapshot.factionColor end
    end
    if snapshot.roleKnown == true and snapshot.knownRoleID then
        ctx.roleKnown = true
        ctx.knownRoleID = snapshot.knownRoleID
        ctx.knownRoleLabel = snapshot.knownRoleLabel
    end
    if type(ctx.knowledge) == "table" then
        for k, v in pairs(snapshot) do ctx.knowledge[k] = v end
    end
end

Host.Internal = {
    safeCall = safeCall,
    applyChannelToSpec = applyChannelToSpec,
    emitEvent = emitEvent,
}

require "PsychopatzCore/UI/Conversation/PsychopatzConversationHost_Refresh"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationHost_Mirror"

function Host.New(spec, options)
    options = type(options) == "table" and options or {}
    local view = options.view
    local surface = options.surface or (view and "full" or nil)
    local normalizedSpec, channel = applyChannelToSpec(spec, surface)
    local isHeadless = view == nil

    local host = setmetatable({
        spec = normalizedSpec, channel = channel, surface = channel.surface,
        view = view, headless = isHeadless, session = nil,
        closed = false, closing = false,
        lifecycleStarted = false, lifecycleFinished = false,
        lifecycleState = nil, closeReason = nil,
        historyPart = (view and view.historyPart) or options.historyPart or makeHeadlessHistoryPart(),
        choicesPart = (view and view.choicesPart) or options.choicesPart or makeHeadlessChoicesPart(),
        portraitPart = view and view.portraitPart or nil,
        squadStage = view and view.squadStage or nil,
        extensionParts = (view and view.extensionParts) or options.extensionParts or {},
        _onEvent = options.onEvent,
        _skipLifecycle = options.skipLifecycle == true,
        _skipSessionUpdate = options.skipSessionUpdate == true,
        _dirty = false, _dirtyActorID = nil,
        _knowledgeRevision = nil, _unsubscribeKnowledge = nil,
        _statusText = "", _transcript = {},
    }, Host)

    if view then view.host = host end

    if not host._skipLifecycle then
        local started, reason = Lifecycle and Lifecycle.Begin and Lifecycle.Begin(host) or true
        if not started then
            host.closed = true
            host.lifecycleError = reason or "lifecycle_rejected"
            return host
        end
    end

    host.session = Conversation.Session.New(view or host, normalizedSpec)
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
    if self.session then self.session.view = view end
end

function Host:onKnowledgeChanged(actorID, snapshot, sourceActorID)
    if self.closed or self.closing then return end
    local aKey = tostring(actorID or "")
    local sKey = tostring(sourceActorID or "")
    if not hostMatchesActor(self, aKey, sKey) then return end
    if type(snapshot) == "table" then
        self._knowledgeRevision = tonumber(snapshot.revision) or self._knowledgeRevision
        local ctx = self.spec and self.spec.context or nil
        if type(ctx) == "table" then syncKnowledgeIntoContext(ctx, snapshot) end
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
    return self.closed ~= true and self.closing ~= true
        and self.session ~= nil and self.session.busy ~= true
        and #(self.session.queue or {}) == 0
end

function Host:updateLifecycle()
    if self.closed or self.lifecycleFinished then return nil end
    local interruption = Lifecycle and Lifecycle.Update and Lifecycle.Update(self.view or self) or nil
    if interruption then self:close(interruption) end
    return interruption
end

function Host:submitText(value, widget)
    local spec = self.spec or {}
    local target = self.view or self
    if type(spec.onSubmit) == "function" then return spec.onSubmit(target, value, widget, self) end
    if type(spec.onInlineSubmit) == "function" then return spec.onInlineSubmit(target, value, widget, self) end
    local Input = Conversation.ActorInput
    if not Input or type(Input.Submit) ~= "function" then return false, "actor_input_unavailable" end
    return Input.Submit(target, value, widget)
end

function Host:selectChoice(choiceOrID)
    if self.closed or not self.session or not self:isConversationInteractive() then return false end
    local choice = choiceOrID
    if type(choiceOrID) ~= "table" then
        local targetID = tostring(choiceOrID or "")
        local list = self.choicesPart and self.choicesPart.choices or {}
        choice = nil
        for i = 1, #list do
            local item = list[i]
            if type(item) == "table" and tostring(item.id or "") == targetID then choice = item; break end
        end
    end
    if not choice or choice.enabled == false then return false end
    if type(self.spec.onSelectChoice) == "function" then return self.spec.onSelectChoice(self, choice) end
    return self.session:selectChoice(choice)
end

function Host:getSnapshot()
    local label = self:resolveSpeakerLabel()
    local title = (self.spec and self.spec.inlineTitle and tostring(self.spec.inlineTitle) ~= "")
        and tostring(self.spec.inlineTitle) or label
    return {
        speakerLabel = label, title = title, channel = self.channel,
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
            if type(item) == "table" then activeChoiceIDs[#activeChoiceIDs + 1] = tostring(item.id or i) end
        end
    end
    local pendingCount = 0
    if session and type(session.pendingChoices) == "table" then pendingCount = #session.pendingChoices
    elseif session and type(session.pendingChoices) == "function" then pendingCount = -1 end
    local caps = {}
    if type(ch.capabilities) == "table" then
        for k, v in pairs(ch.capabilities) do if v == true then caps[#caps + 1] = k end end
        Util.sort(caps)
    end
    return {
        surface = self.surface, medium = ch.medium, isRemote = ch.isRemote == true,
        signalQuality = ch.signalQuality, freqKhz = ch.freqKhz, capabilities = caps,
        npcID = session and session.npcID or (self.spec and self.spec.npcID or nil),
        sourceActorID = self.spec and self.spec.sourceActorID or nil,
        knowledgeRevision = self._knowledgeRevision,
        currentNodeID = session and session.currentNodeID or nil,
        busy = session ~= nil and session.busy == true,
        queueLength = session and #(session.queue or {}) or 0,
        pendingChoicesCount = pendingCount, activeChoiceIDs = activeChoiceIDs,
        dirty = self._dirty == true, lastSocialAct = self._lastSocialAct,
        hostilityCount = tonumber(self._hostilityCount) or 0, lastSocialState = self._lastSocialState,
    }
end

function Host:close(reason)
    if self.closed then return false end
    self.closed = true
    self.closeReason = reason or self.closeReason or "host_closed"
    if self.session and type(self.session.resolveAbandon) == "function" then
        self.session:resolveAbandon(self.closeReason)
    end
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
