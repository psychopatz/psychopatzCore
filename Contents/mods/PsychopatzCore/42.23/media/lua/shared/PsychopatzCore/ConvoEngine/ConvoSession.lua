-- ConvoEngine: hand-written
-- Unified, actor-agnostic multi-actor conversation session runtime for PsychopatzCore.
-- Serves ambient group circles (2..N NPCs + optional player chime-in), event-triggered
-- conversations (Helicopter, Discovery, Post-Combat), special encounters (Looter Toll,
-- Surrender Mercy, Injury Triage), and DynamicTrading trader stories through ONE engine.
-- Kahlua2 / Lua 5.1 safe.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local DialogueStories = PsychopatzCore.ConvoEngine.DialogueStories
    or require "PsychopatzCore/ConvoEngine/DialogueStories"
local OfferRealizer = PsychopatzCore.ConvoEngine.OfferRealizer
    or require "PsychopatzCore/ConvoEngine/OfferRealizer"
local SessionMemory = PsychopatzCore.ConvoEngine.ConvoSessionMemory
    or require "PsychopatzCore/ConvoEngine/ConvoSessionMemory"
local SessionNLP = PsychopatzCore.ConvoEngine.ConvoSessionNLP
    or require "PsychopatzCore/ConvoEngine/ConvoSessionNLP"

local ConvoSession = PsychopatzCore.ConvoEngine.ConvoSession or {}
PsychopatzCore.ConvoEngine.ConvoSession = ConvoSession

ConvoSession.VERSION = 1
ConvoSession.MAX_PARTICIPANTS = 6
ConvoSession.DEFAULT_AMBIENT_MAX_TURNS = 4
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
    local fmt = session.tokenFormatter
        or (PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.TextFilters)
        or nil
    if type(session.tokenFormatter) == "table" and type(session.tokenFormatter.Format) == "function" then
        text = session.tokenFormatter.Format(text, tokens)
    else
        -- Minimal safe brace substitution when no custom TokenFormatter is bound.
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

local function resolveCatalog(session)
    if type(session.catalog) == "table" then return session.catalog end
    if type(PsychopatzCore.ConvoEngine.ResponseCatalog) == "table" then
        return PsychopatzCore.ConvoEngine.ResponseCatalog
    end
    return nil
end

local function resolveDSL(session)
    if type(session.convoDSL) == "table" then return session.convoDSL end
    return nil
end

local function offerStance(offer)
    if type(offer) ~= "table" then return "neutral" end
    if offer.tone == "warm" or offer.utility == "compassion" or offer.utility == "forgiveness" then
        return "warm"
    end
    if offer.tone == "guarded" or offer.utility == "assertive" then
        return "guarded"
    end
    return tostring(offer.tone or "neutral")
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

local function adaptDialogueStoryToFlow(story)
    if type(story) ~= "table" then return nil end
    if type(story.nodes) == "table" and story.initial and story.nodes[story.initial] then
        return story
    end
    local nodes = {}
    local function compileNode(nodeID, openingPoolID, rawChoices)
        local choiceTargets = {}
        local offers = {}
        local accepts = {}
        rawChoices = type(rawChoices) == "table" and rawChoices or {}
        for i = 1, #rawChoices do
            local c = rawChoices[i]
            if type(c) == "table" and type(c.id) == "string" and c.id ~= "" then
                local cid = story.id .. "." .. c.id
                local replyNodeID = "reply_" .. c.id
                local labelText = tostring(c.label or c.id)
                local sayText = (type(c.say) == "table" and c.say[1]) or c.say or labelText
                local frame = (type(c.frame) == "table" and c.frame)
                    or { intent = c.intent or "AGREE", subject = c.subject or "SOCIAL" }
                offers[#offers + 1] = {
                    id = cid,
                    labelKey = c.labelKey or (cid .. ".label"),
                    labelFallback = labelText,
                    utteranceKey = c.utteranceKey or (cid .. ".say"),
                    utteranceFallback = tostring(sayText),
                    frame = frame,
                    utility = c.utility,
                    aiBias = c.aiBias,
                    tone = c.tone,
                    when = c.when,
                }
                accepts[#accepts + 1] = frame
                choiceTargets[cid] = replyNodeID
                local replyPool = c._replyPoolID or c.replyPool or (story.id .. ".reply." .. c.id)
                if type(c.choices) == "table" and #c.choices > 0 then
                    compileNode(replyNodeID, replyPool, c.choices)
                else
                    nodes[replyNodeID] = {
                        id = replyNodeID,
                        terminal = true,
                        responsePool = replyPool,
                        accepts = {},
                        branchOffers = {},
                    }
                end
            end
        end
        nodes[nodeID] = {
            id = nodeID,
            terminal = #offers == 0,
            responsePool = openingPoolID,
            branchOffers = offers,
            accepts = accepts,
            choiceTargets = choiceTargets,
            onMatch = (#offers > 0) and ("reply_" .. tostring(rawChoices[1].id)) or nil,
        }
    end
    compileNode("start", story._openingPoolID or (story.id .. ".opening"), story.choices)
    return {
        id = story.id,
        version = 1,
        initial = "start",
        nodes = nodes,
    }
end

function ConvoSession.Open(spec)
    spec = type(spec) == "table" and spec or {}
    local storyID = tostring(spec.storyID or "")
    if storyID == "" then return nil, "story_id_required" end

    local flow = nil
    local adaptedFlow = nil
    local storiesMod = (PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.DialogueStories) or DialogueStories
    if storiesMod and type(storiesMod.Get) == "function" then
        adaptedFlow = adaptDialogueStoryToFlow(storiesMod.Get(storyID))
        flow = adaptedFlow
    end
    if type(flow) ~= "table" then
        return nil, "story_not_found:" .. storyID
    end

    local byID, order = buildParticipantMap(spec.participants)
    if #order < 1 then return nil, "participants_required" end

    _seq = _seq + 1
    local mode = (spec.mode == "encounter") and "encounter" or "ambient_circle"
    local initialNodeID = tostring(spec.nodeID or flow.initial or "start")
    if not flow.nodes or not flow.nodes[initialNodeID] then
        return nil, "initial_node_missing:" .. initialNodeID
    end

    local working = SessionMemory.NewWorking({
        topic = spec.topic or storyID,
        subject = spec.subject,
        location = spec.location or (type(spec.tokens) == "table" and spec.tokens["scene.location"]),
        world = spec.world,
    })

    local session = {
        id = tostring(spec.id or ("convo_session:" .. tostring(_seq))),
        storyID = storyID,
        nodeID = initialNodeID,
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
        catalog = spec.catalog,
        convoDSL = spec.convoDSL,
        lexicon = spec.lexicon,
        tokenFormatter = spec.tokenFormatter,
        _adaptedFlow = adaptedFlow,
        nowHours = tonumber(spec.nowHours) or 0,
    }

    local Methods = {}

    function Methods:CurrentNode()
        if self._adaptedFlow and type(self._adaptedFlow.nodes) == "table" then
            return self._adaptedFlow.nodes[self.nodeID]
        end
        return nil
    end

    function Methods:GetOffersForActor(actorID)
        if self.status ~= "active" then return {} end
        local node = self:CurrentNode()
        if type(node) ~= "table" or type(node.branchOffers) ~= "table" then
            return {}
        end
        local participant = actorID and self.participants[tostring(actorID)] or nil
        local filterFn = type(self.hooks.filterOffer) == "function" and self.hooks.filterOffer or nil
        local out = {}
        for i = 1, #node.branchOffers do
            local raw = node.branchOffers[i]
            if type(raw) == "table" then
                local allowed = true
                if filterFn then
                    local ok, keep = pcall(filterFn, raw, self, participant)
                    if ok and keep == false then allowed = false end
                end
                if allowed then
                    local label = expandText(raw.labelFallback or raw.label or raw.id, self, actorID)
                    local say = expandText(raw.utteranceFallback or raw.say or label, self, actorID)
                    out[#out + 1] = {
                        id = raw.id,
                        label = label,
                        labelFallback = label,
                        say = say,
                        utteranceFallback = say,
                        frame = raw.frame,
                        utility = raw.utility,
                        aiBias = raw.aiBias,
                        style = raw.style,
                        tone = raw.tone,
                        when = raw.when,
                    }
                end
            end
        end
        return out
    end

    function Methods:OpenTurn()
        if self.status ~= "active" then return nil, "session_not_active" end
        local node = self:CurrentNode()
        if type(node) ~= "table" then return nil, "node_missing" end
        local speakerID = self.initiatorID
        local speaker = self.participants[speakerID]
        local cat = resolveCatalog(self)
        local rawText = nil
        if type(node.responsePool) == "string" and node.responsePool ~= ""
            and cat and type(cat.Select) == "function"
        then
            local selectCtx = copyShallow(self.context)
            selectCtx.topic = self.topic
            selectCtx.actor = speaker and speaker.actor or selectCtx.actor
            local variant = cat.Select(node.responsePool, selectCtx, self.id .. ":open")
            if type(variant) == "table" then
                rawText = variant.fallback
            elseif type(cat.Get) == "function" then
                local pool = cat.Get(node.responsePool)
                if type(pool) == "table" and type(pool.variants) == "table" and type(pool.variants[1]) == "table" then
                    rawText = pool.variants[1].fallback
                end
            end
        end
        if not rawText or rawText == "" then
            return nil, "opening_line_unavailable"
        end
        local rendered = expandText(rawText, self, speakerID)
        self.turnCount = self.turnCount + 1
        if speaker then speaker.spokeCount = speaker.spokeCount + 1 end
        SessionMemory.RecordTurn(self.working, {
            speakerID = speakerID,
            nodeID = node.id,
            intent = "OPEN",
            stance = "neutral",
            topic = self.topic,
            subject = self.subject,
            location = self.working.lastLocation,
        })
        local turn = {
            kind = "open",
            sessionID = self.id,
            storyID = self.storyID,
            nodeID = node.id,
            speakerID = speakerID,
            text = rendered,
            offers = self:GetOffersForActor(self.waitForActorID),
            terminal = node.terminal == true,
        }
        if type(self.hooks.onTurn) == "function" then
            pcall(self.hooks.onTurn, self, turn)
        end
        if turn.terminal then self:Close("story_terminal") end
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
                    local actorCtx = copyShallow(self.context)
                    for k, v in pairs(p.context) do actorCtx[k] = v end
                    local picked, rawScore = OfferRealizer.PickAutonomous(
                        offers,
                        p.disposition,
                        actorCtx,
                        { seed = self.id .. ":" .. pid .. ":" .. tostring(self.turnCount) .. ":" .. tostring(seedSuffix or "") }
                    )
                    if type(picked) == "table" then
                        local score = tonumber(rawScore) or 0.5
                        if p.spokeCount > 0 then
                            score = score - ConvoSession.RECENCY_PENALTY_PRIOR * math.min(p.spokeCount, 3)
                        end
                        local stance = offerStance(picked)
                        if lastStance and stance ~= lastStance and stance ~= "neutral" then
                            score = score + ConvoSession.STANCE_CONTRAST_BONUS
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
        local node = self:CurrentNode()
        if type(node) ~= "table" then return nil, "node_missing" end

        local offers = self:GetOffersForActor(actorID)
        local resolvedInput = choiceIDOrIR
        if type(choiceIDOrIR) == "table" then
            resolvedInput = SessionNLP.ResolveAnaphora(choiceIDOrIR, self.working)
        end

        local matched, matchKind = SessionNLP.MatchOffer(offers, resolvedInput, opts.rawText)
        if not matched then
            local pivotKind = SessionNLP.ClassifyPivot(resolvedInput)
            if pivotKind and opts.allowPivot ~= false then
                if pivotKind == "suspend" then
                    SessionMemory.Suspend(self.working, {
                        storyID = self.storyID,
                        nodeID = self.nodeID,
                        topic = self.topic,
                        subject = self.subject,
                    })
                else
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

        local choiceText = matched.say or matched.utteranceFallback or matched.label
        local stance = offerStance(matched)
        local intent = type(matched.frame) == "table" and matched.frame.intent or "CHAT"
        self.turnCount = self.turnCount + 1
        if speaker then speaker.spokeCount = speaker.spokeCount + 1 end
        SessionMemory.RecordTurn(self.working, {
            speakerID = actorID,
            targetID = responderID,
            nodeID = node.id,
            intent = intent,
            stance = stance,
            topic = self.topic,
            subject = (type(matched.frame) == "table" and matched.frame.subject) or self.subject,
            location = self.working.lastLocation,
        })

        local nextNodeID = type(node.choiceTargets) == "table" and node.choiceTargets[matched.id] or nil
        local reaction = nil
        local replyText = nil
        local terminal = false

        if nextNodeID and nextNodeID ~= "" then
            self.nodeID = nextNodeID
            local dsl = resolveDSL(self)
            local responder = responderID and self.participants[responderID] or nil
            local reactCtx = copyShallow(self.context)
            if responder and type(responder.context) == "table" then
                for k, v in pairs(responder.context) do reactCtx[k] = v end
            end
            if dsl and type(dsl.ResolveReaction) == "function" then
                reaction = dsl.ResolveReaction(self.storyID, nextNodeID, reactCtx, {
                    seed = self.id .. ":react:" .. tostring(self.turnCount),
                })
            end
            if type(reaction) == "table" and type(reaction.line) == "string" and reaction.line ~= "" then
                replyText = expandText(reaction.line, self, responderID, {
                    ["listener.name"] = speaker and speaker.name or "friend",
                })
                if reaction.nextNode and reaction.nextNode ~= "" then
                    self.nodeID = reaction.nextNode
                end
                terminal = reaction.terminal == true
                if dsl and type(dsl.ApplyReactionEffects) == "function" and responderID and opts.applyEffects ~= false then
                    pcall(dsl.ApplyReactionEffects, responderID, actorID, reaction, { now = opts.now })
                end
            else
                local nextNode = self:CurrentNode()
                if type(nextNode) == "table" and type(nextNode.responsePool) == "string" and nextNode.responsePool ~= "" then
                    local rawLine = nil
                    local dlg = PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue or nil
                    if dlg and type(dlg.HasPool) == "function" and dlg.HasPool(nextNode.responsePool) then
                        rawLine = dlg.Select(nextNode.responsePool, reactCtx, nil, self.id .. ":react:" .. tostring(self.turnCount))
                    end
                    if not rawLine or rawLine == "" then
                        local cat = resolveCatalog(self)
                        if cat and type(cat.Select) == "function" then
                            local v = cat.Select(nextNode.responsePool, reactCtx, self.id .. ":react:" .. tostring(self.turnCount))
                            if type(v) == "table" then rawLine = v.fallback or v.text end
                        end
                    end
                    if type(rawLine) == "string" and rawLine ~= "" then
                        replyText = expandText(rawLine, self, responderID, {
                            ["listener.name"] = speaker and speaker.name or "friend",
                        })
                    end
                end
                terminal = (type(nextNode) ~= "table") or (nextNode.terminal == true)
            end
        else
            terminal = true
        end

        if replyText then
            self.turnCount = self.turnCount + 1
            local responder = responderID and self.participants[responderID] or nil
            if responder then responder.spokeCount = responder.spokeCount + 1 end
            SessionMemory.RecordTurn(self.working, {
                speakerID = responderID,
                targetID = actorID,
                nodeID = self.nodeID,
                intent = "REACT",
                stance = "neutral",
                topic = self.topic,
                subject = self.subject,
                location = self.working.lastLocation,
            })
        end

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
            reaction = reaction,
            offers = nextOffers,
            terminal = terminal,
            autonomous = opts.autonomous == true,
            score = opts.score,
        }

        if type(self.hooks.onChoice) == "function" then
            pcall(self.hooks.onChoice, self, actorID, matched, reaction, step)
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
