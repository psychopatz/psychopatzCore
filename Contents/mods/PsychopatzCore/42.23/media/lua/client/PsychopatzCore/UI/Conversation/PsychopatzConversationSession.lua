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
        surfaceStack = {},
        presentedChoices = {},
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

local ROOT_NODE_IDS = {
    landing = true,
    start = true,
    greeting = true,
    root = true,
    menu = true,
}

local MAX_SURFACE_STACK_DEPTH = 8

local function isRootNodeID(session, nodeID)
    local id = tostring(nodeID or "")
    if id == "" then return true end
    if ROOT_NODE_IDS[id] then return true end
    local startID = tostring(session and session.spec and session.spec.start or "")
    return startID ~= "" and id == startID
end

local function resolveDefaultRootNode(session, preferred)
    local nodes = session and session.spec and session.spec.nodes or nil
    if type(preferred) == "string" and preferred ~= "" then
        if type(nodes) ~= "table" or nodes[preferred] ~= nil then
            return preferred
        end
    end
    if type(nodes) == "table" then
        if nodes.menu ~= nil then return "menu" end
        if nodes.landing ~= nil then return "landing" end
        local startID = session and session.spec and session.spec.start or nil
        if startID and nodes[startID] ~= nil then return startID end
    end
    return tostring(session and session.spec and session.spec.start or "menu")
end

local function normalizeTextForMatch(raw)
    if type(raw) ~= "string" then return "" end
    local s = string.lower(raw)
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    s = string.gsub(s, "[%!%?%.%,]+$", "")
    s = string.gsub(s, "%s+", " ")
    return s
end

local function resolveChoiceDisplayString(choice)
    if type(choice) ~= "table" then return "" end
    local val = choice.utterance or choice.spokenText or choice.text or choice.label
    if type(val) == "table" then
        if Text and type(Text.Resolve) == "function" then
            local ok, r = pcall(Text.Resolve, val)
            if ok and type(r) == "string" then return r end
        end
        return tostring(val.text or val.fallback or "")
    end
    return type(val) == "string" and val or ""
end

local function fireBranchExit(session, frame, reason)
    if type(frame) ~= "table" or frame._exited == true then return end
    frame._exited = true
    if type(frame.onExit) == "function" then
        pcall(frame.onExit, session.context, reason or "exit", session, frame)
    end
end

function Session:getActiveBranch()
    local stack = self.surfaceStack
    if type(stack) ~= "table" or #stack == 0 then return nil end
    return stack[#stack]
end

function Session:isExclusiveBranchActive()
    if self:getActiveBranch() ~= nil then return true end
    local cur = tostring(self.currentNodeID or "")
    if cur ~= "" and not isRootNodeID(self, cur) then
        return true
    end
    return false
end

function Session:getSurfaceSummary()
    local branch = self:getActiveBranch()
    local depth = type(self.surfaceStack) == "table" and #self.surfaceStack or 0
    local choiceCount = type(self.presentedChoices) == "table" and #self.presentedChoices or 0
    if branch then
        return {
            mode = "branch",
            depth = depth,
            branchID = branch.id,
            kind = branch.kind,
            owner = branch.owner,
            allowBack = branch.allowBack ~= false and branch.mandatory ~= true,
            mandatory = branch.mandatory == true,
            choiceCount = choiceCount,
        }
    end
    local cur = tostring(self.currentNodeID or "")
    local isNodeBranch = cur ~= "" and not isRootNodeID(self, cur)
    return {
        mode = isNodeBranch and "branch" or "root",
        depth = isNodeBranch and 1 or 0,
        branchID = isNodeBranch and cur or nil,
        kind = isNodeBranch and "node" or "root",
        owner = self.namespace,
        allowBack = true,
        mandatory = false,
        choiceCount = choiceCount,
    }
end

function Session:pushBranch(branchSpec)
    if type(branchSpec) ~= "table" then return false, "branch_spec_required" end
    self.surfaceStack = type(self.surfaceStack) == "table" and self.surfaceStack or {}
    if #self.surfaceStack >= MAX_SURFACE_STACK_DEPTH then
        local dropped = table.remove(self.surfaceStack, 1)
        fireBranchExit(self, dropped, "stack_overflow")
    end
    local mandatory = branchSpec.mandatory == true
    local allowBack
    if branchSpec.allowBack ~= nil then
        allowBack = branchSpec.allowBack == true
    else
        allowBack = not mandatory
    end
    local frame = {
        id = tostring(branchSpec.id or ("branch:" .. tostring(#self.surfaceStack + 1))),
        kind = tostring(branchSpec.kind or "branch"),
        owner = tostring(branchSpec.owner or self.namespace or "core"),
        choices = type(branchSpec.choices) == "table" and branchSpec.choices or {},
        returnNode = branchSpec.returnNode or resolveDefaultRootNode(self),
        allowBack = allowBack,
        mandatory = mandatory,
        defaultChoiceID = branchSpec.defaultChoiceID,
        onAbandon = type(branchSpec.onAbandon) == "function" and branchSpec.onAbandon or nil,
        backID = branchSpec.backID,
        backLabel = branchSpec.backLabel,
        backLog = branchSpec.backLog == true,
        backAction = type(branchSpec.backAction) == "function" and branchSpec.backAction or nil,
        onExit = type(branchSpec.onExit) == "function" and branchSpec.onExit or nil,
        allowSemanticOverlay = branchSpec.allowSemanticOverlay == true,
        preserveOnRefresh = branchSpec.preserveOnRefresh ~= false,
        _resolved = false,
        _exited = false,
    }
    self.surfaceStack[#self.surfaceStack + 1] = frame
    self.pendingClose = false
    self.pendingCloseReason = nil
    self.pendingNext = nil
    local npcMsg = branchSpec.npc or branchSpec.message
    if npcMsg ~= nil then
        local resolvedMsg = evaluate(npcMsg, self.context, self)
        if resolvedMsg then
            self:queueMessage("npc", resolvedMsg, {
                portraitAnimation = branchSpec.portraitAnimation,
            })
        end
    end
    if #(self.queue or {}) > 0 or self.busy == true then
        self.pendingChoices = frame.choices
    else
        self:setChoices(frame.choices)
    end
    choiceDiagnostic(self, "conversation.branch_pushed", self:getSurfaceSummary())
    return true, frame
end

function Session:replaceBranch(branchSpec)
    if type(branchSpec) ~= "table" then return false, "branch_spec_required" end
    local prev = self:getActiveBranch()
    if prev then
        prev._resolved = true
        table.remove(self.surfaceStack, #self.surfaceStack)
        fireBranchExit(self, prev, "replaced")
        if branchSpec.returnNode == nil then
            branchSpec.returnNode = prev.returnNode
        end
    end
    return self:pushBranch(branchSpec)
end

function Session:updateBranchChoices(choices, opts)
    local top = self:getActiveBranch()
    if not top then return false, "no_active_branch" end
    opts = type(opts) == "table" and opts or {}
    top.choices = type(choices) == "table" and choices or {}
    if opts.allowBack ~= nil then top.allowBack = opts.allowBack == true end
    if opts.mandatory ~= nil then top.mandatory = opts.mandatory == true end
    if opts.backLabel ~= nil then top.backLabel = opts.backLabel end
    if opts.defaultChoiceID ~= nil then top.defaultChoiceID = opts.defaultChoiceID end
    if type(opts.onAbandon) == "function" then top.onAbandon = opts.onAbandon end
    if #(self.queue or {}) > 0 or self.busy == true then
        self.pendingChoices = top.choices
    else
        self:setChoices(top.choices)
    end
    return true
end

function Session:popBranch(opts)
    opts = type(opts) == "table" and opts or {}
    local stack = self.surfaceStack
    if type(stack) ~= "table" or #stack == 0 then
        return false, "no_active_branch"
    end
    local popped = table.remove(stack, #stack)
    popped._resolved = true
    fireBranchExit(self, popped, opts.reason or "popped")
    if opts.skipTransition == true then return true, popped end
    local parent = self:getActiveBranch()
    if parent then
        if #(self.queue or {}) > 0 or self.busy == true then
            self.pendingChoices = parent.choices
        else
            self:setChoices(parent.choices)
        end
        return true, popped
    end
    local targetRoot = resolveDefaultRootNode(self, opts.returnNode or popped.returnNode)
    if #(self.queue or {}) > 0 or self.busy == true then
        self.pendingNext = targetRoot
        self.pendingSuppressNextPrompt = true
    else
        self:enterNode(targetRoot, true)
    end
    return true, popped
end

function Session:returnToRoot(opts)
    opts = type(opts) == "table" and opts or {}
    local stack = self.surfaceStack
    local lastReturnNode = opts.returnNode
    if type(stack) == "table" then
        while #stack > 0 do
            local frame = table.remove(stack, #stack)
            frame._resolved = true
            if lastReturnNode == nil and frame.returnNode then
                lastReturnNode = frame.returnNode
            end
            fireBranchExit(self, frame, opts.reason or "return_to_root")
        end
    end
    if opts.skipTransition == true then return true end
    local targetRoot = resolveDefaultRootNode(self, lastReturnNode)
    if #(self.queue or {}) > 0 or self.busy == true then
        self.pendingNext = targetRoot
        self.pendingSuppressNextPrompt = true
    else
        self:enterNode(targetRoot, true)
    end
    return true
end

function Session:resolveAbandon(reason)
    local stack = self.surfaceStack
    if type(stack) ~= "table" or #stack == 0 then return false end
    local firedAny = false
    while #stack > 0 do
        local frame = table.remove(stack, #stack)
        if frame.mandatory == true and frame._resolved ~= true then
            frame._resolved = true
            firedAny = true
            if type(frame.onAbandon) == "function" then
                pcall(frame.onAbandon, self.context, reason or "abandoned", self, frame)
            elseif frame.defaultChoiceID ~= nil then
                local want = tostring(frame.defaultChoiceID)
                for i = 1, #(frame.choices or {}) do
                    local ch = frame.choices[i]
                    if type(ch) == "table" and tostring(ch.id or "") == want then
                        local fn = ch.action or ch.onSelect
                        if type(fn) == "function" then
                            pcall(fn, self.context, ch, self, {
                                abandoned = true,
                                reason = reason or "abandoned",
                            })
                        end
                        break
                    end
                end
            end
        end
        fireBranchExit(self, frame, reason or "abandoned")
    end
    return firedAny
end

function Session:openConfirmBranch(opts)
    if type(opts) ~= "table" or type(opts.confirm) ~= "table" then
        return false, "confirm_choice_required"
    end
    local confirmChoice = {}
    for k, v in pairs(opts.confirm) do confirmChoice[k] = v end
    if confirmChoice.variant == nil then confirmChoice.variant = "danger" end
    return self:pushBranch({
        id = opts.id or "confirm_branch",
        kind = opts.kind or "confirmation",
        owner = opts.owner or self.namespace,
        npc = opts.npc or opts.message,
        portraitAnimation = opts.portraitAnimation,
        choices = { confirmChoice },
        returnNode = opts.returnNode or "menu",
        allowBack = opts.allowBack ~= false,
        mandatory = opts.mandatory == true,
        defaultChoiceID = opts.defaultChoiceID,
        onAbandon = opts.onAbandon,
        backID = opts.cancelID or "confirm_cancel",
        backLabel = opts.cancelLabel or "Back to topics",
        backLog = opts.cancelLog == true,
        backAction = opts.onCancel,
        onExit = opts.onExit,
        allowSemanticOverlay = false,
    })
end

function Session:matchPresentedInput(rawText, ir)
    local presented = self.presentedChoices
    if type(presented) ~= "table" or #presented == 0 then return nil, nil end
    local normInput = normalizeTextForMatch(rawText)
    if normInput == "" and type(ir) ~= "table" then return nil, nil end

    local activeBranch = self:getActiveBranch()
    local inBranch = self:isExclusiveBranchActive()
    local isMandatory = activeBranch ~= nil and activeBranch.mandatory == true

    -- 1. Direct normalized label / utterance / alias match against presented rows.
    --    Inside an exclusive branch (2-4 focused rows), short substrings (>=4)
    --    are safe. On the Root Lander, require exact match or a substantial
    --    phrase (>=8 chars) and never substring-match farewells so commands like
    --    "stay here" or "are you safe?" cannot accidentally close the window.
    if normInput ~= "" then
        local minSubLen = inBranch and 4 or 8
        for i = 1, #presented do
            local ch = presented[i]
            if type(ch) == "table" and ch.enabled ~= false then
                local src = type(ch.source) == "table" and ch.source or nil
                local isFarewell = (ch.isFarewell == true)
                    or (src and src.isFarewell == true)
                    or tostring(ch.id or "") == "goodbye"
                local candidates = {
                    resolveChoiceDisplayString(ch),
                }
                if type(ch.text) == "string" then candidates[#candidates + 1] = ch.text end
                if type(ch.utterance) == "string" then candidates[#candidates + 1] = ch.utterance end
                local aliases = (type(ch.aliases) == "table" and ch.aliases)
                    or (src and type(src.aliases) == "table" and src.aliases) or nil
                if aliases then
                    for j = 1, #aliases do candidates[#candidates + 1] = aliases[j] end
                end
                for j = 1, #candidates do
                    local normCand = normalizeTextForMatch(candidates[j])
                    if normCand ~= "" then
                        if normInput == normCand then
                            return ch, "presented_text"
                        elseif not (not inBranch and isFarewell) then
                            if (#normInput >= minSubLen and string.find(normCand, normInput, 1, true) ~= nil)
                                or (#normCand >= minSubLen and string.find(normInput, normCand, 1, true) ~= nil)
                            then
                                return ch, "presented_text"
                            end
                        end
                    end
                end
            end
        end
    end

    -- 2. ConvoSessionNLP offer match (intent/frame/casual polarity) for active branch
    if self:isExclusiveBranchActive() then
        local eng = PsychopatzCore and PsychopatzCore.ConvoEngine or nil
        local nlp = eng and eng.ConvoSessionNLP or nil
        if not nlp then
            local okN, modN = pcall(require, "PsychopatzCore/ConvoEngine/ConvoSessionNLP")
            if okN and type(modN) == "table" then nlp = modN end
        end
        if nlp and type(nlp.MatchOffer) == "function" then
            local offers = {}
            local byID = {}
            for i = 1, #presented do
                local ch = presented[i]
                if type(ch) == "table" and ch.enabled ~= false
                    and not (isMandatory and ch.isBackout == true)
                then
                    local disp = resolveChoiceDisplayString(ch)
                    local src = type(ch.source) == "table" and ch.source or nil
                    local oid = tostring(ch.id or i)
                    offers[#offers + 1] = {
                        id = oid,
                        label = disp,
                        labelFallback = disp,
                        utteranceFallback = disp,
                        intent = ch.intent or (src and src.intent),
                        stance = ch.stance or (src and src.stance)
                            or (ch.isBackout == true and "negative" or nil),
                        polarity = ch.polarity or (src and src.polarity)
                            or (ch.isBackout == true and "negative" or nil),
                    }
                    byID[oid] = ch
                end
            end
            local matchedOffer, reason = nlp.MatchOffer(offers, ir, rawText)
            if matchedOffer and byID[tostring(matchedOffer.id)] then
                return byID[tostring(matchedOffer.id)], reason or "branch_nlp"
            end
        end
    end
    return nil, nil
end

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

function Session:start()
    self:loadHistory()
    self:syncRestingMood()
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
    trimActiveMessages(self)
    if kind == "player" then
        if PerformancePipeline and type(PerformancePipeline.HandleConversationMessage) == "function" then
            PerformancePipeline.HandleConversationMessage(message, {
                view = self.view,
                session = self,
                surfaceID = self.conversationID,
            })
        end
    elseif kind == "npc" then
        self.lastNpcMessageAt = now()
    end
    if kind == "player" then
        if PerformancePipeline and type(PerformancePipeline.HandleConversationMessage) == "function" then
            PerformancePipeline.HandleConversationMessage(message, {
                view = self.view,
                session = self,
                surfaceID = self.conversationID,
            })
        end
    elseif kind == "npc" then
        local overridePortraitPart = (self.view.host and self.view.host.activePortraitPart)
            or self.view.activePortraitPart or nil
        if PerformancePipeline and type(PerformancePipeline.HandleConversationMessage) == "function" then
            PerformancePipeline.HandleConversationMessage(message, {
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
    self.presentedChoices = choices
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
                kind = choice.kind,
                text = evaluate(choiceText, self.context, choice, self),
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
                enabled = evaluate(choice.enabled, self.context, choice, self) ~= false,
                -- A disabled entry may explain itself on hover, for example
                -- "Requires Dynamic Trading mod".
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
                local backText = evaluate(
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
    -- Auto-exit empty submenus (e.g. after learning the last About You facet)
    -- so the player isn't trapped staring at a lone "Back to topics" button.
    local curNode = tostring(self.currentNodeID or "")
    local rootStart = tostring(self.spec and self.spec.start or "landing")
    if not activeBranch and curNode ~= "" and curNode ~= rootStart and not ROOT_NODE_IDS[curNode]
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
    -- Hard Zero-Bleed Gate: while an exclusive branch is active (Surface Stack
    -- depth >= 1 or non-root authored node), bypass the root choicePresentation
    -- overlay unless the branch explicitly opts in via allowSemanticOverlay.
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
    if isRootNodeID(self, nodeID) then
        if type(self.surfaceStack) == "table" and #self.surfaceStack > 0 then
            while #self.surfaceStack > 0 do
                local frame = table.remove(self.surfaceStack, #self.surfaceStack)
                frame._resolved = true
                fireBranchExit(self, frame, "enter_root")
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
    if not suppressPrompt then
        local npc = evaluate(node.npc or node.message, self.context, self)
        if npc then
            local npcPayload = npc
            local npcMeta = { portraitAnimation = node.portraitAnimation }
            if type(npc) == "table" and (npc.performance ~= nil or npc.portraitAnimation ~= nil or npc.branch ~= nil or npc.feeling ~= nil or npc.provenance ~= nil) then
                npcPayload = npc.text ~= nil and { text = npc.text, fallback = npc.fallback or npc.text } or npc
                if PerformancePipeline and type(PerformancePipeline.BuildMessageMeta) == "function" then
                    npcMeta = PerformancePipeline.BuildMessageMeta(npc, self.context, npcMeta)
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
            local rh = getRepeatHistory()
            if rh and type(rh.Commit) == "function" then
                local subj = repPol.subjectID or ("choice:" .. tostring(choice.id or "unknown"))
                pcall(rh.Commit, subj, repPol, self.context, tostring(choice.id or "selected"))
                self._landerDirty = true
            end
        end
    end
    self:clearChoices("select_choice")
    if choice.log ~= false then
        local playerMeta = nil
        local pPerf = choice.playerPerformance or (type(choice.source) == "table" and choice.source.playerPerformance)
        local pAct = choice.speechAct or choice.intent or (type(choice.source) == "table" and (choice.source.speechAct or choice.source.intent))
        if pPerf ~= nil or pAct ~= nil then
            if PerformancePipeline and type(PerformancePipeline.BuildMessageMeta) == "function" then
                playerMeta = PerformancePipeline.BuildMessageMeta({
                    performance = pPerf,
                    speechAct = pAct,
                }, self.context)
            else
                playerMeta = { performance = pPerf, provenance = { speechAct = pAct } }
            end
        end
        self:append(
            "player",
            evaluate(
                choice.utterance or choice.spokenText or choice.text,
                self.context,
                choice.source,
                self
            ),
            playerMeta
        )
    end
    evaluate(choice.action, self.context, choice.source, self)
    local response = evaluate(choice.response, self.context, choice.source, self)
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
            local respMeta = (PerformancePipeline and type(PerformancePipeline.BuildMessageMeta) == "function")
                and PerformancePipeline.BuildMessageMeta(response, self.context)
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
    local jumpBranch = evaluate(choice.jumpBranch, self.context, choice.source, self)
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
        self.pendingNext = evaluate(choice.next, self.context, choice.source, self)
    end
    if self.pendingClose ~= true then
        self.pendingClose = evaluate(choice.close, self.context, choice.source, self) == true
    end
    if self.pendingCloseReason == nil then
        self.pendingCloseReason = evaluate(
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
        local rh = getRepeatHistory()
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
