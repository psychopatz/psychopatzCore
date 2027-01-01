-- Choice projection, node transitions, selection handling, and queue pumping for Conversation Session.
-- Loaded by PsychopatzConversationSession.lua; attaches Session flow methods.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Conversation = PsychopatzCore.Conversation
local Session = Conversation.Session or {}
Conversation.Session = Session
local I = Session.Internal or {}
Session.Internal = I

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
    self.presentedChoices = choices
    self.view.choicesPart:setChoices(choices)
    I.choiceDiagnostic(self, "conversation.choices_presented", {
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
    choices = I.evaluate(choices, self.context, self.currentNode, self)
    if type(choices) ~= "table" then
        choices = {}
    end
    local output = {}
    for index = 1, #choices do
        local choice = choices[index]
        local visible = I.evaluate(choice.visible, self.context, choice, self) ~= false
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
                kind = choice.kind,
                text = I.evaluate(choiceText, self.context, choice, self),
                utterance = choice.utterance,
                spokenText = choice.spokenText,
                playerPerformance = choice.playerPerformance,
                speechAct = choice.speechAct,
                aliases = choice.aliases,
                intent = choice.intent,
                stance = choice.stance,
                polarity = choice.polarity,
                repeatPolicy = choice.repeatPolicy or choice.choiceRepeat,
                band = choice.band,
                surface = choice.surface,
                response = choice.response,
                next = choice.next,
                jumpBranch = choice.jumpBranch,
                jumpMode = choice.jumpMode,
                suppressNextPrompt = choice.suppressNextPrompt == true,
                isBackout = choice.isBackout == true,
                close = choice.close,
                closeReason = choice.closeReason,
                action = choice.action or choice.onSelect,
                afterResponse = choice.afterResponse,
                variant = choice.variant,
                onHighlightChanged = choice.onHighlightChanged,
                log = choice.log ~= false,
                enabled = I.evaluate(choice.enabled, self.context, choice, self) ~= false,
                tooltip = choice.tooltip,
                source = choice,
            }
        end
    end
    local activeBranch = self:getActiveBranch()
    if activeBranch then
        local allowBack = activeBranch.allowBack ~= false and activeBranch.mandatory ~= true
        if allowBack then
            local hasBackout = false
            for i = 1, #output do
                if output[i].isBackout == true then
                    hasBackout = true
                    break
                end
            end
            if not hasBackout then
                local backText = I.evaluate(
                    activeBranch.backLabel or "Back to topics",
                    self.context,
                    activeBranch,
                    self
                )
                local backLog = activeBranch.backLog == true
                local branchRef = activeBranch
                output[#output + 1] = {
                    id = branchRef.backID or "branch_backout",
                    kind = backLog and "action" or "ui_utility",
                    text = backText,
                    utterance = backLog and backText or nil,
                    isBackout = true,
                    log = backLog,
                    suppressNextPrompt = true,
                    enabled = true,
                    action = function(ctx, src, sess)
                        if type(branchRef.backAction) == "function" then
                            pcall(branchRef.backAction, ctx, src, sess)
                        end
                        self:popBranch({ reason = "backout" })
                    end,
                    source = branchRef,
                }
            end
        end
    end
    local authoredCount = #output
    local curNode = tostring(self.currentNodeID or "")
    local rootStart = tostring(self.spec and self.spec.start or "landing")
    local rootIds = I.ROOT_NODE_IDS or {}
    if not activeBranch and curNode ~= "" and curNode ~= rootStart and not rootIds[curNode]
        and authoredCount > 0 and self.spec and self.spec.nodes
        and (self.spec.nodes[rootStart] ~= nil or self.spec.nodes.landing ~= nil)
    then
        local hasActionable = false
        for i = 1, authoredCount do
            if output[i].isBackout ~= true then
                hasActionable = true
                break
            end
        end
        if not hasActionable and not self._autoExitingSubmenu then
            self._autoExitingSubmenu = true
            local targetRoot = self.spec.nodes.landing and "landing" or rootStart
            self:enterNode(targetRoot, true)
            self._autoExitingSubmenu = false
            return true
        end
    end
    local exclusiveBranch = self:isExclusiveBranchActive()
    local allowOverlay = (not exclusiveBranch)
        or (activeBranch ~= nil and activeBranch.allowSemanticOverlay == true)
    local presenter = allowOverlay and self.view and self.view.spec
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
            I.choiceDiagnostic(self, "conversation.choice_presentation_error", {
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
    if I.isRootNodeID(self, nodeID) then
        if type(self.surfaceStack) == "table" and #self.surfaceStack > 0 then
            while #self.surfaceStack > 0 do
                local frame = table.remove(self.surfaceStack, #self.surfaceStack)
                frame._resolved = true
                I.fireBranchExit(self, frame, "enter_root")
            end
        end
        if self._landerDirty == true then
            self._landerDirty = false
            if self.spec and type(self.spec.onRefreshLander) == "function" then
                pcall(self.spec.onRefreshLander, self.view, self)
            end
        end
    end
    local node = self:getNode(nodeID)
    self.currentNodeID = nodeID
    self.currentNode = node
    self:clearChoices("enter_node")
    if not node then
        self.view:close("missing_node:" .. tostring(nodeID))
        return
    end
    local perfPipe = I.PerformancePipeline
    if not suppressPrompt then
        local npc = I.evaluate(node.npc or node.message, self.context, self)
        if npc then
            local npcPayload = npc
            local npcMeta = { portraitAnimation = node.portraitAnimation }
            if type(npc) == "table" and (npc.performance ~= nil or npc.portraitAnimation ~= nil or npc.branch ~= nil or npc.feeling ~= nil or npc.provenance ~= nil) then
                npcPayload = npc.text ~= nil and { text = npc.text, fallback = npc.fallback or npc.text } or npc
                if perfPipe and type(perfPipe.BuildMessageMeta) == "function" then
                    npcMeta = perfPipe.BuildMessageMeta(npc, self.context, npcMeta)
                else
                    npcMeta.performance = npc.performance
                    npcMeta.portraitAnimation = npc.portraitAnimation or npcMeta.portraitAnimation
                end
            end
            self:queueMessage("npc", npcPayload, npcMeta)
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
    local activeBranch = self:getActiveBranch()
    if activeBranch and choice.isBackout ~= true then
        activeBranch._resolved = true
    end
    if choice.isBackout ~= true then
        local repPol = choice.repeatPolicy
            or (type(choice.source) == "table"
                and (choice.source.repeatPolicy or choice.source.choiceRepeat))
        if type(repPol) == "table" then
            local rh = I.getRepeatHistory()
            if rh and type(rh.Commit) == "function" then
                local subj = repPol.subjectID or ("choice:" .. tostring(choice.id or "unknown"))
                pcall(rh.Commit, subj, repPol, self.context, tostring(choice.id or "selected"))
                self._landerDirty = true
            end
        end
    end
    self:clearChoices("select_choice")
    local perfPipe = I.PerformancePipeline
    if choice.log ~= false then
        local playerMeta = nil
        local pPerf = choice.playerPerformance or (type(choice.source) == "table" and choice.source.playerPerformance)
        local pAct = choice.speechAct or choice.intent or (type(choice.source) == "table" and (choice.source.speechAct or choice.source.intent))
        if pPerf ~= nil or pAct ~= nil then
            if perfPipe and type(perfPipe.BuildMessageMeta) == "function" then
                playerMeta = perfPipe.BuildMessageMeta({
                    performance = pPerf,
                    speechAct = pAct,
                }, self.context)
            else
                playerMeta = { performance = pPerf, provenance = { speechAct = pAct } }
            end
        end
        self:append(
            "player",
            I.evaluate(
                choice.utterance or choice.spokenText or choice.text,
                self.context,
                choice.source,
                self
            ),
            playerMeta
        )
    end
    I.evaluate(choice.action, self.context, choice.source, self)
    local response = I.evaluate(choice.response, self.context, choice.source, self)
    if response then
        if type(response) == "table" and (
            response.performance ~= nil
            or response.portraitAnimation ~= nil
            or response.branch ~= nil
            or response.feeling ~= nil
            or response.feelingIntensity ~= nil
            or response.feelingFamily ~= nil
            or response.provenance ~= nil
        ) then
            local respPayload = response.text ~= nil
                and { text = response.text, fallback = response.fallback or response.text }
                or response
            local respMeta = (perfPipe and type(perfPipe.BuildMessageMeta) == "function")
                and perfPipe.BuildMessageMeta(response, self.context)
                or {
                    performance = response.performance,
                    portraitAnimation = response.portraitAnimation,
                    feeling = response.feeling,
                    feelingIntensity = response.feelingIntensity,
                    feelingFamily = response.feelingFamily,
                    provenance = response.provenance or { branch = response.branch },
                }
            self:queueMessage("npc", respPayload, respMeta)
        else
            self:queueMessage("npc", response)
        end
    end
    if choice.isBackout ~= true and choice.close ~= true and choice.log ~= false then
        local turnIR = type(choice.ir) == "table" and choice.ir or {
            intent = choice.intent or (type(choice.source) == "table" and choice.source.intent) or nil,
            action = choice.action or (type(choice.source) == "table" and choice.source.action) or nil,
            subject = choice.subject or (type(choice.source) == "table" and choice.source.subject) or nil,
        }
        self:tickAtmosphere(false, turnIR)
    end
    local jumpBranch = I.evaluate(choice.jumpBranch, self.context, choice.source, self)
    if type(jumpBranch) == "table" then
        if choice.jumpMode == "push" then
            self:pushBranch(jumpBranch)
        else
            self:replaceBranch(jumpBranch)
        end
        if #self.queue == 0 then self:finishPending() end
        return true
    end
    self.pendingChoiceHadResponse = response ~= nil
    self.pendingSuppressNextPrompt = choice.suppressNextPrompt == true
    self.pendingAfterResponse = choice.afterResponse or (choice.source and choice.source.afterResponse)
    if self.pendingNext == nil then
        self.pendingNext = I.evaluate(choice.next, self.context, choice.source, self)
    end
    if self.pendingClose ~= true then
        self.pendingClose = I.evaluate(choice.close, self.context, choice.source, self) == true
    end
    if self.pendingCloseReason == nil then
        self.pendingCloseReason = I.evaluate(
            choice.closeReason,
            self.context,
            choice.source,
            self
        )
    end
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
        local rh = I.getRepeatHistory()
        if rh and type(rh.RecordVisit) == "function" and self.npcID then
            rh.RecordVisit(self.characterUUID, self.npcID, self.context and self.context.worldAgeHours)
        end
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
                I.refreshExtensionInputControls(self)
                return
            end
        end
        if hasQueuedAfter then
            for i = 1, #queuedAfter do
                local fn = queuedAfter[i]
                if type(fn) == "function" then
                    local okQ, transitioned = pcall(fn, self)
                    if okQ and transitioned == true then
                        I.refreshExtensionInputControls(self)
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
    I.refreshExtensionInputControls(self)
end

function Session:update()
    local queued = self.queue[1]
    local currentTime = I.now()
    local historyPart = self.view and self.view.historyPart or nil
    if historyPart and type(historyPart.hasActiveReveal) == "function"
        and historyPart:hasActiveReveal(currentTime)
    then
        return
    end
    if queued and currentTime >= queued.readyAt then
        local released = queued
        table.remove(self.queue, 1)
        self:append(released.speaker, released.payload, released.metadata)
        queued = self.queue[1]
        self.view.historyPart:setTyping(queued and queued.speaker or nil)
        if I.traceEnabled() and I.DebugTrace then
            I.DebugTrace.Record({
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
