-- Choice evaluation, spec refresh, dirty flush, ticking, and speaker label resolution.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Host = PsychopatzCore.Conversation.Host
local Internal = Host.Internal
local safeCall = Internal.safeCall
local applyChannelToSpec = Internal.applyChannelToSpec
local emitEvent = Internal.emitEvent

local function loadSocialLines()
    local social = PsychopatzCore and PsychopatzCore.Conversation
        and PsychopatzCore.Conversation.SocialLines or nil
    if not social then
        local ok, loaded = pcall(require, "PsychopatzCore/Conversation/PsychopatzConversationSocialLines")
        if ok and type(loaded) == "table" then social = loaded end
    end
    return social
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
            if social and prevNpcID ~= "" and spec.suppressPauseSwitch ~= true then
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
        if type(self.session.syncRestingMood) == "function" then
            self.session:syncRestingMood()
        end

        local nodeID = speakerChanged and (spec.start or "landing") or self.session.currentNodeID
        if speakerChanged and nodeID then
            self.session.currentNodeID = nodeID
        end
        local node = nodeID and spec.nodes and spec.nodes[nodeID] or nil

        if speakerChanged then
            if type(self.session.resolveAbandon) == "function" then
                self.session:resolveAbandon("speaker_switch")
            end
            self.session.actorConversationService = nil
            self.session.queue = {}
            self.session.busy = false
            self.session.pendingChoices = nil
            self.session.pendingNext = nil
            self.session.pendingClose = nil
            self.session.pendingCloseReason = nil
            self.session.pendingChoiceHadResponse = nil
            self.session.pendingSuppressNextPrompt = nil
            self.session.pendingAfterResponse = nil
            self.session._afterResponseQueue = {}
            if type(self.session.clearChoices) == "function" then
                self.session:clearChoices("speaker_switch")
            end
            if self.historyPart and type(self.historyPart.setTyping) == "function" then
                self.historyPart:setTyping(nil)
            end
            local messages = self.session:loadHistory()
            if social and self.session.pausedActors[nextNpcID] == true and spec.suppressPauseSwitch ~= true then
                self.session.pausedActors[nextNpcID] = nil
                local resumeLine = social.ResolveResume(spec.context or {}, nextNpcID)
                if resumeLine and type(self.session.queueMessage) == "function" then
                    self.session:queueMessage("npc", resumeLine)
                end
            elseif (spec.forcePickupGreeting == true or (type(messages) == "table" and #messages == 0)) and node then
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

        local branchActive = (not speakerChanged)
            and type(self.session.isExclusiveBranchActive) == "function"
            and self.session:isExclusiveBranchActive() == true
        local activeBranch = branchActive
            and type(self.session.getActiveBranch) == "function"
            and self.session:getActiveBranch() or nil
        if node and not (branchActive and (activeBranch == nil or activeBranch.preserveOnRefresh ~= false)) then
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
    if self.session and self.session.currentNode
        and not (type(self.session.isExclusiveBranchActive) == "function"
            and self.session:isExclusiveBranchActive() == true)
    then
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
