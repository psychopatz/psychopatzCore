-- ConvoSession_Choice: choice resolution, pivot/clarify handling, effects and action dispatch.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local ConvoEngine = PsychopatzCore.ConvoEngine
local ConvoSession = ConvoEngine.ConvoSession
local Internal = ConvoSession.Internal
local Methods = Internal.Methods or {}
Internal.Methods = Methods

local SessionMemory = ConvoEngine.ConvoSessionMemory
local SessionNLP = ConvoEngine.ConvoSessionNLP
local expandText = Internal.ExpandText
local offerStance = Internal.OfferStance
local buildStepContext = Internal.BuildStepContext

function Methods:SubmitChoice(actorID, choiceIDOrIR, opts)
    if self.status ~= "active" then return nil, "session_not_active" end
    opts = type(opts) == "table" and opts or {}
    actorID = tostring(actorID or "")
    local storiesMod = self._storiesMod or ConvoEngine.DialogueStories

    local offers = self:GetOffersForActor(actorID)
    if #offers == 0 then
        self:Close("no_offers")
        return nil, "no_offers"
    end

    local resolvedInput = choiceIDOrIR
    if type(choiceIDOrIR) == "table" then
        resolvedInput = SessionNLP.ResolveAnaphora(choiceIDOrIR, self.working)
    end

    local matched, matchKind = SessionNLP.MatchOffer(offers, resolvedInput, opts.rawText)
    if not matched then
        local pivotKind = SessionNLP.ClassifyPivot(resolvedInput)
        if pivotKind and opts.allowPivot ~= false then
            if pivotKind == "suspend" then
                self._suspendedChoices = self._activeChoices
                SessionMemory.Suspend(self.working, {
                    storyID = self.storyID,
                    nodeID = self.nodeID,
                    topic = self.topic,
                    subject = self.subject,
                })
            else
                self._suspendedChoices = nil
                SessionMemory.AbandonSuspended(self.working)
                self:Close("pivot_abandon")
            end
            if type(self.hooks.onPivot) == "function" then
                pcall(self.hooks.onPivot, self, actorID, resolvedInput, pivotKind)
            end
            return {
                mode = "pivot",
                pivotKind = pivotKind,
                sessionID = self.id,
                actorID = actorID,
                ir = resolvedInput,
                suspended = SessionMemory.PeekSuspended(self.working),
            }
        end
        return {
            mode = "clarify",
            sessionID = self.id,
            actorID = actorID,
            text = SessionNLP.BuildContextualClarification(self.topic, offers),
            offers = offers,
        }
    end

    local speaker = self.participants[actorID]
    local responderID = self.working.lastSpeakerID or self.initiatorID
    if responderID == actorID then
        for i = 1, #self.participantOrder do
            if self.participantOrder[i] ~= actorID then
                responderID = self.participantOrder[i]
                break
            end
        end
    end
    local responder = responderID and self.participants[responderID] or nil

    local choiceText = matched.say or matched.utteranceFallback or matched.label
    local stance = offerStance(matched)
    local intent = type(matched.frame) == "table" and matched.frame.intent or "CHAT"
    self.turnCount = self.turnCount + 1
    if speaker then speaker.spokeCount = speaker.spokeCount + 1 end
    SessionMemory.RecordTurn(self.working, {
        speakerID = actorID,
        targetID = responderID,
        nodeID = self.nodeID,
        intent = intent,
        stance = stance,
        topic = self.topic,
        subject = (type(matched.frame) == "table" and matched.frame.subject) or self.subject,
        location = self.working.lastLocation,
    })

    local reactCtx = buildStepContext(self, responder, {
        ["listener.name"] = speaker and speaker.name or "friend",
    })
    local resolved = storiesMod.ResolveChoice(self.storyID, matched._choiceNode, reactCtx)
    local replyText = resolved and type(resolved.reply) == "string" and resolved.reply ~= ""
        and expandText(resolved.reply, self, responderID, {
            ["listener.name"] = speaker and speaker.name or "friend",
        }) or nil

    self.nodeID = "reply_" .. tostring(matched.choiceID or matched.id)
    self._activeChoices = (resolved and type(resolved.choices) == "table" and #resolved.choices > 0)
        and resolved.choices or nil

    if replyText then
        self.turnCount = self.turnCount + 1
        if responder then responder.spokeCount = responder.spokeCount + 1 end
        SessionMemory.RecordTurn(self.working, {
            speakerID = responderID,
            targetID = actorID,
            nodeID = self.nodeID,
            intent = "REACT",
            stance = stance,
            topic = self.topic,
            subject = self.subject,
            location = self.working.lastLocation,
        })
    end

    local effects = resolved and resolved.effects or nil
    if effects and responderID and opts.applyEffects ~= false then
        if type(self.hooks.onEffects) == "function" then
            pcall(self.hooks.onEffects, self, responderID, actorID, effects, resolved, opts)
        else
            storiesMod.ApplyEffects(responderID, actorID, effects, {
                storyID = self.storyID,
                now = opts.now or self.nowHours,
            })
        end
    end

    local action = resolved and resolved.action or nil
    local actionExecuted, actionDetail = nil, nil
    if action and responderID and opts.executeAction ~= false then
        if type(self.hooks.onAction) == "function" then
            local okA, handled, det = pcall(self.hooks.onAction, self, action, responderID, actorID, resolved, opts)
            if okA and handled == true then
                actionExecuted, actionDetail = true, det
            end
        end
        if actionExecuted ~= true and type(storiesMod.ExecuteAction) == "function" then
            actionExecuted, actionDetail = storiesMod.ExecuteAction(action, responderID, actorID, reactCtx, {
                storyID = self.storyID,
                choiceID = matched.choiceID,
                now = opts.now or self.nowHours,
                autonomous = opts.autonomous == true,
            })
        end
    end

    local terminal = (not resolved) or (resolved.done == true) or (self._activeChoices == nil)
    local nextOffers = (not terminal and self.turnCount < self.maxTurns)
        and self:GetOffersForActor(self.waitForActorID) or {}
    if #nextOffers == 0 then terminal = true end

    local step = {
        mode = "emit",
        matchKind = matchKind,
        sessionID = self.id,
        storyID = self.storyID,
        nodeID = self.nodeID,
        actorID = actorID,
        responderID = responderID,
        offer = matched,
        choiceText = choiceText,
        replyText = replyText,
        variantID = resolved and resolved.variantID or nil,
        endingID = resolved and resolved.endingID or nil,
        effects = effects,
        action = action,
        actionExecuted = actionExecuted,
        actionDetail = actionDetail,
        offers = nextOffers,
        terminal = terminal,
        autonomous = opts.autonomous == true,
        score = opts.score,
    }

    if type(self.hooks.onChoice) == "function" then
        pcall(self.hooks.onChoice, self, actorID, matched, resolved, step)
    end
    if terminal then
        self:Close("story_terminal")
    end
    return step
end
