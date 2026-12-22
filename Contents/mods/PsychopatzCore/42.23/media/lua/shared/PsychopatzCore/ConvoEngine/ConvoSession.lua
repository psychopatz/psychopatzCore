-- ConvoEngine: hand-written
-- Unified, actor-agnostic multi-actor conversation session runtime for PsychopatzCore.
-- Runs native closed-end DialogueStories blueprints directly (zero legacy flow
-- adapters or ConvoDSL shims) across ambient NPC <-> NPC circles, event-triggered
-- scenes (Helicopter, Discovery, Post-Combat), special encounters (Looter Toll,
-- Surrender Mercy, Injury Triage), and DynamicTrading trader stories.
--
-- Features:
--   - Native depth 2..3 branching, `choicesRef` fragments, diamond `goto` endings
--   - Bounded social effects (`DialogueStories.ApplyEffects` or domain `hooks.onEffects`)
--   - Live closure actions (`DialogueStories.ExecuteAction` or domain `hooks.onAction`)
--   - Seamless player chime-in, anaphora resolution, casual polarity, 1-deep suspend/resume
-- Kahlua2 / Lua 5.1 safe.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Dialogue = PsychopatzCore.ConvoEngine.Dialogue
    or require "PsychopatzCore/ConvoEngine/Dialogue"
local DialogueStories = PsychopatzCore.ConvoEngine.DialogueStories
    or require "PsychopatzCore/ConvoEngine/DialogueStories"
local SessionMemory = PsychopatzCore.ConvoEngine.ConvoSessionMemory
    or require "PsychopatzCore/ConvoEngine/ConvoSessionMemory"
local SessionNLP = PsychopatzCore.ConvoEngine.ConvoSessionNLP
    or require "PsychopatzCore/ConvoEngine/ConvoSessionNLP"

local ConvoSession = PsychopatzCore.ConvoEngine.ConvoSession or {}
PsychopatzCore.ConvoEngine.ConvoSession = ConvoSession

ConvoSession.VERSION = 2
ConvoSession.MAX_PARTICIPANTS = 6
ConvoSession.DEFAULT_AMBIENT_MAX_TURNS = 6
ConvoSession.RECENCY_PENALTY_LAST = 0.25
ConvoSession.RECENCY_PENALTY_PRIOR = 0.12
ConvoSession.STANCE_CONTRAST_BONUS = 0.10

local _seq = 0

local function copyShallow(tbl)
    if type(tbl) ~= "table" then return {} end
    local out = {}
    for k, v in pairs(tbl) do out[k] = v end
    return out
end

local function expandText(rawText, session, actorID, extraTokens)
    local text = tostring(rawText or "")
    if text == "" or not string.find(text, "{", 1, true) then
        return text
    end
    local tokens = copyShallow(session.tokens)
    if type(extraTokens) == "table" then
        for k, v in pairs(extraTokens) do tokens[k] = v end
    end
    if tokens["scene.location"] == nil then
        tokens["scene.location"] = session.working.lastLocation or "nearby"
    end
    if tokens["slot.gossip_time"] == nil then
        tokens["slot.gossip_time"] = "earlier"
    end
    if tokens["term.address"] == nil then
        tokens["term.address"] = "friend"
    end
    local lex = session.lexicon or nil
    if type(lex) == "table" and type(lex.Expand) == "function" then
        text = lex.Expand(text, session.context, tokens, {
            salt = tostring(session.id) .. ":" .. tostring(actorID or "") .. ":" .. tostring(session.turnCount),
        })
    end
    if type(session.tokenFormatter) == "table" and type(session.tokenFormatter.Format) == "function" then
        text = session.tokenFormatter.Format(text, tokens)
    elseif type(Dialogue.RenderTokens) == "function" then
        text = Dialogue.RenderTokens(text, tokens)
    else
        text = string.gsub(text, "{([%w_%.]+)}", function(key)
            local val = tokens[key]
            if val ~= nil and tostring(val) ~= "" then return tostring(val) end
            return ""
        end)
        text = string.gsub(text, "%s%s+", " ")
        text = string.gsub(text, "^%s+", "")
        text = string.gsub(text, "%s+$", "")
    end
    return text
end

local function offerStance(offer)
    if type(offer) ~= "table" then return "neutral" end
    if offer.tone == "warm" or offer.utility == "compassion" or offer.utility == "forgiveness" then
        return "warm"
    end
    if offer.tone == "guarded" or offer.utility == "assertive" then
        return "guarded"
    end
    local bias = type(offer.aiBias) == "table" and offer.aiBias or nil
    if bias then
        if (tonumber(bias.compassion) or 0) >= 2 or (tonumber(bias.forgiveness) or 0) >= 2
            or (tonumber(bias.warm) or 0) >= 2 or (tonumber(bias.family) or 0) >= 2
        then
            return "warm"
        end
        if (tonumber(bias.aggression) or 0) >= 2 or (tonumber(bias.hostile) or 0) >= 2
            or (tonumber(bias.rival) or 0) >= 2
        then
            return "guarded"
        end
    end
    return tostring(offer.tone or "neutral")
end

local function deriveChoiceFrame(choice, subject)
    if type(choice.frame) == "table" then return choice.frame end
    local cid = string.lower(tostring(choice.id or ""))
    local intent = "AGREE"
    if string.find(cid, "refus", 1, true) or string.find(cid, "push", 1, true)
        or string.find(cid, "dismiss", 1, true) or string.find(cid, "negative", 1, true)
        or string.find(cid, "double_down", 1, true) or string.find(cid, "escalate", 1, true)
        or string.find(cid, "accuse", 1, true) or string.find(cid, "block", 1, true)
        or string.find(cid, "strain", 1, true) or string.find(cid, "no_mercy", 1, true)
    then
        intent = "DISAGREE"
    elseif string.find(cid, "ask", 1, true) or string.find(cid, "press", 1, true)
        or string.find(cid, "check", 1, true)
    then
        intent = "QUESTION"
    elseif string.find(cid, "apolog", 1, true) or string.find(cid, "deescal", 1, true)
        or string.find(cid, "mend", 1, true)
    then
        intent = "APOLOGIZE"
    end
    return {
        intent = choice.intent or intent,
        subject = choice.subject or subject or "SOCIAL",
    }
end

local function pickChoiceSay(choice, session, actorID)
    local say = choice.say
    if type(say) == "table" and #say > 0 then
        local h = 5381
        local s = tostring(session.id) .. ":" .. tostring(actorID or "")
            .. ":" .. tostring(choice.id or "") .. ":" .. tostring(session.turnCount)
        for i = 1, #s do h = (h * 33 + string.byte(s, i)) % 2147483647 end
        return tostring(say[(h % #say) + 1])
    elseif type(say) == "string" and say ~= "" then
        return say
    end
    return tostring(choice.label or choice.id or "")
end

local function buildParticipantMap(list)
    local byID = {}
    local order = {}
    if type(list) ~= "table" then return byID, order end
    for i = 1, math.min(#list, ConvoSession.MAX_PARTICIPANTS) do
        local row = list[i]
        if type(row) == "table" and row.id ~= nil and tostring(row.id) ~= "" then
            local id = tostring(row.id)
            if not byID[id] then
                byID[id] = {
                    id = id,
                    kind = (row.isPlayer == true or row.kind == "player") and "player" or "npc",
                    isPlayer = (row.isPlayer == true or row.kind == "player"),
                    name = tostring(row.name or id),
                    actor = row.actor,
                    disposition = type(row.disposition) == "table" and row.disposition or {},
                    context = type(row.context) == "table" and row.context or {},
                    spokeCount = 0,
                }
                order[#order + 1] = id
            end
        end
    end
    return byID, order
end

function ConvoSession.Open(spec)
    spec = type(spec) == "table" and spec or {}
    local storyID = tostring(spec.storyID or "")
    if storyID == "" then return nil, "story_id_required" end

    local storiesMod = (PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.DialogueStories) or DialogueStories
    local story = storiesMod and type(storiesMod.Get) == "function" and storiesMod.Get(storyID) or nil
    if type(story) ~= "table" or type(story.choices) ~= "table" then
        return nil, "story_not_found:" .. storyID
    end

    local byID, order = buildParticipantMap(spec.participants)
    if #order < 1 then return nil, "participants_required" end

    _seq = _seq + 1
    local mode = (spec.mode == "encounter") and "encounter" or "ambient_circle"

    local working = SessionMemory.NewWorking({
        topic = spec.topic or storyID,
        subject = spec.subject,
        location = spec.location or (type(spec.tokens) == "table" and spec.tokens["scene.location"]),
        world = spec.world,
    })

    local session = {
        id = tostring(spec.id or ("convo_session:" .. tostring(_seq))),
        storyID = storyID,
        nodeID = "start",
        mode = mode,
        status = "active",
        participants = byID,
        participantOrder = order,
        initiatorID = tostring(spec.initiatorID or order[1]),
        waitForActorID = spec.waitForActorID and tostring(spec.waitForActorID) or nil,
        timeoutMs = tonumber(spec.timeoutMs) or nil,
        maxTurns = tonumber(spec.maxTurns)
            or (mode == "ambient_circle" and ConvoSession.DEFAULT_AMBIENT_MAX_TURNS or 16),
        turnCount = 0,
        topic = tostring(spec.topic or storyID),
        subject = spec.subject and tostring(spec.subject) or nil,
        context = copyShallow(spec.context),
        tokens = copyShallow(spec.tokens),
        working = working,
        hooks = type(spec.hooks) == "table" and spec.hooks or {},
        lexicon = spec.lexicon,
        tokenFormatter = spec.tokenFormatter,
        _story = story,
        _activeChoices = nil,
        _suspendedChoices = nil,
        nowHours = tonumber(spec.nowHours) or 0,
    }

    local Methods = {}

    local function buildStepContext(selfObj, actor, extraTokens)
        local ctx = copyShallow(selfObj.context)
        ctx.topic = selfObj.topic
        ctx.turnIndex = selfObj.turnCount
        if type(actor) == "table" then
            ctx.actorID = actor.id
            ctx.actor = actor.actor or ctx.actor
            if type(actor.context) == "table" then
                for k, v in pairs(actor.context) do ctx[k] = v end
            end
        end
        local tokens = copyShallow(selfObj.tokens)
        if tokens["scene.location"] == nil then
            tokens["scene.location"] = selfObj.working.lastLocation or "nearby"
        end
        if type(extraTokens) == "table" then
            for k, v in pairs(extraTokens) do tokens[k] = v end
        end
        ctx.tokens = tokens
        return ctx
    end

    function Methods:GetOffersForActor(actorID)
        if self.status ~= "active" then return {} end
        local rawChoices = self._activeChoices
        if type(rawChoices) ~= "table" or #rawChoices == 0 then return {} end

        local participant = actorID and self.participants[tostring(actorID)] or nil
        local actorCtx = buildStepContext(self, participant)
        local prepared = type(Dialogue.PrepareContext) == "function"
            and Dialogue.PrepareContext(actorCtx, actorCtx.tokens) or nil
        local filterFn = type(self.hooks.filterOffer) == "function" and self.hooks.filterOffer or nil

        local out = {}
        for i = 1, #rawChoices do
            local ch = rawChoices[i]
            if type(ch) == "table" then
                local allowed = true
                if type(ch.when) == "table" then
                    if prepared and type(Dialogue.MatchesPrepared) == "function" then
                        allowed = Dialogue.MatchesPrepared(ch.when, prepared) == true
                    elseif type(Dialogue.MatchesWhen) == "function" then
                        allowed = Dialogue.MatchesWhen(ch.when, actorCtx, actorCtx.tokens) == true
                    end
                end
                local offerID = self.storyID .. "." .. tostring(ch.id or i)
                local rawSay = pickChoiceSay(ch, self, actorID)
                local label = expandText(ch.label or rawSay or ch.id, self, actorID)
                local say = expandText(rawSay, self, actorID)
                local offer = {
                    id = offerID,
                    choiceID = ch.id,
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

    function Methods:SubmitChoice(actorID, choiceIDOrIR, opts)
        if self.status ~= "active" then return nil, "session_not_active" end
        opts = type(opts) == "table" and opts or {}
        actorID = tostring(actorID or "")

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

        -- Commit bounded social effects and closure actions natively.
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

    return setmetatable(session, { __index = Methods })
end

return ConvoSession
