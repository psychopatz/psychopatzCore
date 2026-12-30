-- Exclusive surface/branch stack and presented-input matching for Conversation Session.
-- Loaded by PsychopatzConversationSession.lua; attaches Session branch methods.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Conversation = PsychopatzCore.Conversation
local Text = Conversation.Text
local Session = Conversation.Session or {}
Conversation.Session = Session
local I = Session.Internal or {}
Session.Internal = I

local ROOT_NODE_IDS = {
    landing = true,
    start = true,
    greeting = true,
    root = true,
    menu = true,
}

local MAX_SURFACE_STACK_DEPTH = 8

I.ROOT_NODE_IDS = ROOT_NODE_IDS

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

I.isRootNodeID = isRootNodeID
I.resolveDefaultRootNode = resolveDefaultRootNode
I.fireBranchExit = fireBranchExit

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
        local resolvedMsg = I.evaluate(npcMsg, self.context, self)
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
    I.choiceDiagnostic(self, "conversation.branch_pushed", self:getSurfaceSummary())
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

return Session
