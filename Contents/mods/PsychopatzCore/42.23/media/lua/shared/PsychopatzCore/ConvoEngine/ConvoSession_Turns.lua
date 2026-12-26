-- ConvoSession_Turns: offer projection, open/autonomous turn selection, suspend/close.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local ConvoEngine = PsychopatzCore.ConvoEngine
local ConvoSession = ConvoEngine.ConvoSession
local Internal = ConvoSession.Internal
local Methods = Internal.Methods or {}
Internal.Methods = Methods

local Dialogue = ConvoEngine.Dialogue
local SessionMemory = ConvoEngine.ConvoSessionMemory
local expandText = Internal.ExpandText
local offerStance = Internal.OfferStance
local deriveChoiceFrame = Internal.DeriveChoiceFrame
local pickChoiceSay = Internal.PickChoiceSay
local buildStepContext = Internal.BuildStepContext

function Methods:GetOffersForActor(actorID)
    if self.status ~= "active" then return {} end
    local rawChoices = self._activeChoices
    if type(rawChoices) ~= "table" or #rawChoices == 0 then return {} end

    local participant = actorID and self.participants[tostring(actorID)] or nil
    local actorCtx = buildStepContext(self, participant)
    local dlg = ConvoEngine.Dialogue or Dialogue
    local prepared = dlg and type(dlg.PrepareContext) == "function"
        and dlg.PrepareContext(actorCtx, actorCtx.tokens) or nil
    local filterFn = type(self.hooks.filterOffer) == "function" and self.hooks.filterOffer or nil

    local out = {}
    for i = 1, #rawChoices do
        local ch = rawChoices[i]
        if type(ch) == "table" then
            local allowed = true
            if type(ch.when) == "table" then
                if prepared and type(dlg.MatchesPrepared) == "function" then
                    allowed = dlg.MatchesPrepared(ch.when, prepared) == true
                elseif dlg and type(dlg.MatchesWhen) == "function" then
                    allowed = dlg.MatchesWhen(ch.when, actorCtx, actorCtx.tokens) == true
                end
            end
            local offerID = self.storyID .. "." .. tostring(ch.id or i)
            local rawSay = pickChoiceSay(ch, self, actorID)
            local say = expandText(rawSay, self, actorID)
            local kind = tostring(ch.kind or "spoken")
            local rawLabel
            if kind == "ui_utility" then
                rawLabel = ch.label or rawSay or ch.id
            elseif type(ch.label) == "string" and ch.label:match("^%b[]%s+.+") then
                rawLabel = ch.label
            elseif type(rawSay) == "string" and rawSay ~= "" then
                rawLabel = rawSay
            else
                rawLabel = ch.label or ch.id
            end
            local label = expandText(rawLabel, self, actorID)
            local offer = {
                id = offerID,
                choiceID = ch.id,
                kind = kind,
                _choiceNode = ch,
                label = label,
                labelFallback = label,
                say = say,
                utteranceFallback = say,
                frame = deriveChoiceFrame(ch, self.subject),
                utility = ch.utility,
                aiBias = ch.aiBias,
                style = ch.style,
                tone = ch.tone,
                when = ch.when,
            }
            if allowed and filterFn then
                local ok, keep = pcall(filterFn, offer, self, participant)
                if ok and keep == false then allowed = false end
            end
            if allowed then
                out[#out + 1] = offer
            end
        end
    end
    return out
end

function Methods:OpenTurn()
    if self.status ~= "active" then return nil, "session_not_active" end
    local storiesMod = self._storiesMod or ConvoEngine.DialogueStories
    local speakerID = self.initiatorID
    local speaker = self.participants[speakerID]
    local openCtx = buildStepContext(self, speaker)
    local opened, err = storiesMod.Open(self.storyID, openCtx)
    if not opened or type(opened.opening) ~= "string" or opened.opening == "" then
        return nil, err or "opening_line_unavailable"
    end
    self.nodeID = "start"
    self._activeChoices = opened.choices or {}
    local rendered = expandText(opened.opening, self, speakerID)
    self.turnCount = self.turnCount + 1
    if speaker then speaker.spokeCount = speaker.spokeCount + 1 end
    SessionMemory.RecordTurn(self.working, {
        speakerID = speakerID,
        nodeID = self.nodeID,
        intent = "OPEN",
        stance = "neutral",
        topic = self.topic,
        subject = self.subject,
        location = self.working.lastLocation,
    })
    local offers = self:GetOffersForActor(self.waitForActorID)
    local terminal = (#offers == 0)
    local turn = {
        kind = "open",
        sessionID = self.id,
        storyID = self.storyID,
        nodeID = self.nodeID,
        speakerID = speakerID,
        variantID = opened.variantID,
        text = rendered,
        offers = offers,
        terminal = terminal,
    }
    if type(self.hooks.onTurn) == "function" then
        pcall(self.hooks.onTurn, self, turn)
    end
    if terminal then self:Close("story_terminal") end
    return turn
end

function Methods:SelectNextAutonomousTurn(seedSuffix)
    if self.status ~= "active" then return nil, "session_not_active" end
    if self.turnCount >= self.maxTurns then
        self:Close("max_turns_reached")
        return nil, "max_turns_reached"
    end
    if self.mode == "encounter" and self.waitForActorID then
        return nil, "waiting_for_actor"
    end
    local storiesMod = self._storiesMod or ConvoEngine.DialogueStories
    local lastSpeaker = self.working.lastSpeakerID
    local lastStance = lastSpeaker and self.working.stancesByActor[lastSpeaker] or nil
    local bestActorID, bestOffer, bestScore = nil, nil, -math.huge

    for i = 1, #self.participantOrder do
        local pid = self.participantOrder[i]
        local p = self.participants[pid]
        if p and not p.isPlayer and pid ~= lastSpeaker then
            local offers = self:GetOffersForActor(pid)
            if #offers > 0 then
                local actorCtx = buildStepContext(self, p)
                local rawActor = type(p.actor) == "table" and p.actor or nil
                local actorSpec = {
                    id = pid,
                    personality = p.disposition,
                    traits = (rawActor and rawActor.traits) or actorCtx.traits,
                    socialStyle = (rawActor and rawActor.socialStyle) or actorCtx.socialStyle,
                    combatStyle = (rawActor and rawActor.combatStyle) or actorCtx.combatStyle,
                    roleID = (rawActor and (rawActor.roleID or rawActor.role)) or actorCtx.roleID,
                }
                local seed = self.id .. ":" .. pid .. ":" .. tostring(self.turnCount) .. ":" .. tostring(seedSuffix or "")
                local picked, rawScore = storiesMod.PickAutonomousChoice(offers, actorSpec, actorCtx, seed)
                if type(picked) == "table" then
                    local score = tonumber(rawScore) or 0
                    if p.spokeCount > 0 then
                        score = score - (1.5 * math.min(p.spokeCount, 3))
                    end
                    local stance = offerStance(picked)
                    if lastStance and stance ~= lastStance and stance ~= "neutral" then
                        score = score + 0.75
                    end
                    if score > bestScore then
                        bestActorID, bestOffer, bestScore = pid, picked, score
                    end
                end
            end
        end
    end

    if not bestActorID or not bestOffer then
        self:Close("no_eligible_speaker")
        return nil, "no_eligible_speaker"
    end
    return self:SubmitChoice(bestActorID, bestOffer.id, {
        autonomous = true,
        score = bestScore,
    })
end

function Methods:ResumeSuspended()
    local frame = SessionMemory.PopSuspended(self.working)
    if not frame or not frame.storyID then return nil, "no_suspended_story" end
    self.storyID = frame.storyID
    self.nodeID = frame.nodeID or "start"
    self.topic = frame.topic or self.topic
    self.subject = frame.subject or self.subject
    if type(self._suspendedChoices) == "table" then
        self._activeChoices = self._suspendedChoices
        self._suspendedChoices = nil
    end
    self.status = "active"
    return {
        mode = "resumed",
        storyID = self.storyID,
        nodeID = self.nodeID,
        topic = self.topic,
        bridgeText = "Anyway, back to what we were saying about "
            .. string.gsub(tostring(self.topic or "that"), "_", " ") .. ".",
        offers = self:GetOffersForActor(self.waitForActorID),
    }
end

function Methods:Close(reason)
    if self.status == "closed" then return end
    self.status = "closed"
    self.closeReason = tostring(reason or "closed")
    for i = 1, #self.participantOrder do
        local pid = self.participantOrder[i]
        local p = self.participants[pid]
        if p and not p.isPlayer then
            SessionMemory.RecordEpisode(pid, {
                storyID = self.storyID,
                topic = self.topic,
                outcome = self.closeReason,
                stance = self.working.stancesByActor[pid] or "neutral",
                location = self.working.lastLocation,
                atHours = self.nowHours,
            })
        end
    end
    if type(self.hooks.onClose) == "function" then
        pcall(self.hooks.onClose, self, self.closeReason)
    end
end
