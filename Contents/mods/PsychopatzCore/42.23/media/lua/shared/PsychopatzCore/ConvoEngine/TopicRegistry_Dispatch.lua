-- TopicRegistry_Dispatch: active story/node dispatch, SceneLock, and Dispatch.
-- Choice projection lives in TopicRegistry_Dispatch_Choices.lua (<= 285 LOC).
-- All optional requires memoized into file-local upvalues (negative-caching false).
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local ConvoEngine = PsychopatzCore.ConvoEngine
local DialogueFlow = ConvoEngine.DialogueFlow
local TopicRegistry = ConvoEngine.TopicRegistry
local Internal = TopicRegistry.Internal
local cleanString = Internal.CleanString
local normalizeAlias = Internal.NormalizeAlias
local resolveConvoPool = Internal.ResolveConvoPool
local evaluateTopicAccess = Internal.EvaluateTopicAccess
local runHandler = Internal.RunHandler
local lookupBinding = Internal.LookupBinding
local ChoicesSlice = require "PsychopatzCore/ConvoEngine/TopicRegistry_Dispatch_Choices"

local _repeatHistoryMod, _foundationMod, _sceneLockMod, _repeatTopicLoaded

local function getRepeatHistory()
    if _repeatHistoryMod ~= nil then return _repeatHistoryMod or nil end
    local conv = PsychopatzCore and PsychopatzCore.Conversation or nil
    local mod = (conv and type(conv.RepeatHistory) == "table") and conv.RepeatHistory or nil
    if not mod then
        local ok, loaded = pcall(require, "PsychopatzCore/Conversation/PsychopatzConversationRepeatHistory")
        mod = (ok and type(loaded) == "table") and loaded or false
    end
    _repeatHistoryMod = mod
    return mod or nil
end

local function getFoundation()
    if _foundationMod ~= nil then return _foundationMod or nil end
    local mod = (ConvoEngine.Foundation and type(ConvoEngine.Foundation.IsFacetKnown) == "function") and ConvoEngine.Foundation or nil
    if not mod then
        local ok, loaded = pcall(require, "PsychopatzCore/ConvoEngine/Foundation")
        mod = (ok and type(loaded) == "table") and loaded or false
    end
    _foundationMod = mod
    return mod or nil
end

local function getSceneLock()
    if _sceneLockMod ~= nil then return _sceneLockMod or nil end
    local mod = (ConvoEngine.SceneLock and type(ConvoEngine.SceneLock.Acquire) == "function") and ConvoEngine.SceneLock or nil
    if not mod then
        local ok, loaded = pcall(require, "PsychopatzCore/ConvoEngine/SceneLock")
        mod = (ok and type(loaded) == "table") and loaded or false
    end
    _sceneLockMod = mod
    return mod or nil
end

local function dispatchBlocked(record, ctx, ir, reason, owner)
    local fallbackRef = record.onBlocked
    if type(fallbackRef) == "function" then
        local ok, result = pcall(fallbackRef, ctx, ir, reason)
        if ok and result ~= nil then
            return type(result) == "string" and { text = result, branch = "BLOCKED_" .. tostring(record.id or record.key) } or result
        end
        return nil
    end
    if type(fallbackRef) == "string" and fallbackRef ~= "" then
        local target = TopicRegistry.Topics[fallbackRef] or lookupBinding(fallbackRef, owner)
        if target then return runHandler(target, ctx, ir, true) end
    end
    return nil
end

local function repeatSubjectID(record)
    if type(record.choiceRepeat) == "table" and record.choiceRepeat.subjectID then
        return tostring(record.choiceRepeat.subjectID)
    end
    return "topic:" .. tostring(record.id or record.topic or "unknown")
end

local function resolveRepeatTopicReply(record, ctx)
    if _repeatTopicLoaded == nil then
        _repeatTopicLoaded = (pcall(require, "PsychopatzCore/Dialogue/Social/repeat_topic") == true)
    end
    local rel = type(ctx) == "table" and type(ctx.relationship) == "table" and ctx.relationship or nil
    local app = rel and (tonumber(rel.approval) or 0) or 0
    local ff = (app <= -15 and "aversive") or (app >= 20 and "positive") or "neutral"
    local dCtx = {
        actorID = type(ctx) == "table" and (ctx.actorID or ctx.npcID) or nil,
        topic = tostring(record.topic or record.id or "default"),
        feelingFamily = ff,
        bondClass = rel and type(rel.bond) == "table" and rel.bond.class or nil,
        isEstranged = rel and type(rel.bond) == "table" and rel.bond.estranged == true or false,
    }
    return resolveConvoPool("core.social.repeat_topic", dCtx) or "Nothing new on that since you asked earlier."
end

local function manageSceneLock(record, ctx, result)
    if not record or (record.lane ~= "scene" and not record.sceneLock) then return end
    local lock = getSceneLock()
    if not lock then return end
    local lockOpts = type(record.sceneLock) == "table" and record.sceneLock or {}
    local actorID = ctx and (ctx.actorID or ctx.npcID)
    local sceneKey = tostring(lockOpts.sceneKey or (tostring(record.id) .. ":" .. tostring(actorID or "scene")))
    if type(result) == "table" and result.close == true then
        lock.Release(sceneKey)
    elseif actorID and tostring(actorID) ~= "" then
        local actors = type(ctx.sceneActorIDs) == "table" and ctx.sceneActorIDs or { tostring(actorID) }
        lock.Acquire(sceneKey, actors, {
            ownerFamily = tostring(lockOpts.ownerFamily or record.owner or "topic"),
            ownerTopic = tostring(record.topic or record.id),
            minPriority = tonumber(lockOpts.minPriority) or 90,
            ttlMs = tonumber(lockOpts.ttlMs) or 20000,
            now = tonumber(ctx.now) or 0,
        })
    end
end

local function matchNodeChoice(choice, normInput)
    if type(choice) ~= "table" or normInput == "" then return false end
    local candidates = {}
    if type(choice.utterance) == "string" then candidates[#candidates + 1] = choice.utterance end
    if type(choice.text) == "string" then candidates[#candidates + 1] = choice.text end
    if type(choice.aliases) == "table" then
        for i = 1, #choice.aliases do candidates[#candidates + 1] = choice.aliases[i] end
    end
    for i = 1, #candidates do
        local cand = normalizeAlias(candidates[i])
        if cand ~= "" and (normInput == cand or string.find(normInput, cand, 1, true) ~= nil) then
            return true
        end
    end
    return false
end

local function dispatchActiveNode(ctx, ir)
    if type(ctx) ~= "table" or not ctx.activeTopic or not ctx.activeNode then return nil end
    local record = TopicRegistry.Topics[tostring(ctx.activeTopic)]
    if not record or type(record.nodes) ~= "table" then return nil end
    local node = record.nodes[tostring(ctx.activeNode)]
    if not node or type(node.choices) ~= "table" then return nil end
    local normInput = normalizeAlias(tostring(ir and (ir.rawText or ir.normalizedText) or ""))
    if normInput == "" then return nil end

    local flow = ConvoEngine.DialogueFlow or DialogueFlow
    for i = 1, #node.choices do
        local ch = node.choices[i]
        if matchNodeChoice(ch, normInput) then
            if ch.gates and flow and type(flow.EvaluateGates) == "function" and not flow.EvaluateGates(ch.gates, ctx) then
                return dispatchBlocked({
                    id = tostring(record.id) .. ":" .. tostring(ch.id or i),
                    onBlocked = ch.onBlocked or record.onBlocked,
                }, ctx, ir, "choice_gate_blocked", record.owner)
            end
            local res = nil
            if type(ch.handler) == "function" then
                local ok, out = pcall(ch.handler, ctx, ir)
                if ok then res = type(out) == "string" and { text = out } or out end
            elseif type(ch.pool) == "string" and ch.pool ~= "" then
                local line = resolveConvoPool(ch.pool, ctx)
                if line then res = { text = line } end
            elseif type(ch.fallback) == "string" and ch.fallback ~= "" then
                res = { text = ch.fallback }
            end
            res = type(res) == "table" and res or {}
            res.topicID = record.id
            res.branch = res.branch or (tostring(record.id) .. ":" .. tostring(ch.id or i))
            if ch.next then
                res.nextNode = ch.next
                ctx.activeNode = ch.next
            else
                res.close = (ch.close == true) or (res.close == true)
                if res.close then ctx.activeTopic, ctx.activeNode = nil, nil end
            end
            manageSceneLock(record, ctx, res)
            return res
        end
    end
    return nil
end

local function dispatchActiveStory(ctx, ir)
    if type(ctx) ~= "table" or not ctx.activeStoryID or type(ctx.activeStoryChoices) ~= "table" then return nil end
    local Stories = ConvoEngine.DialogueStories
    if not Stories or type(Stories.ResolveChoice) ~= "function" then return nil end
    local normInput = normalizeAlias(tostring(ir and (ir.rawText or ir.normalizedText) or ""))
    if normInput == "" then return nil end
    for i = 1, #ctx.activeStoryChoices do
        local ch = ctx.activeStoryChoices[i]
        local candList = { ch.label, ch.id }
        if type(ch.say) == "string" then candList[#candList + 1] = ch.say
        elseif type(ch.say) == "table" then
            for si = 1, #ch.say do candList[#candList + 1] = ch.say[si] end
        end
        local matched = false
        for ci = 1, #candList do
            local cand = normalizeAlias(candList[ci])
            if cand ~= "" and (normInput == cand
                or string.find(normInput, cand, 1, true) ~= nil
                or (#normInput >= 4 and string.find(cand, normInput, 1, true) ~= nil))
            then matched = true; break end
        end
        if matched then
            local step = Stories.ResolveChoice(ctx.activeStoryID, ch, ctx)
            if not step then return nil end
            local actionExecuted, actionDetail = nil, nil
            if step.action and ctx.executeStoryActions ~= false and type(Stories.ExecuteAction) == "function" then
                actionExecuted, actionDetail = Stories.ExecuteAction(step.action, ctx.actorID or ctx.npcID,
                    ctx.targetKey or ctx.playerEntityKey or "player:local", ctx, {
                        storyID = step.storyID, choiceID = step.choiceID, now = ctx.now or ctx.worldAgeHours,
                    })
            end
            if step.done or type(step.choices) ~= "table" or #step.choices == 0 then
                ctx.activeStoryID, ctx.activeStoryChoices = nil, nil
            else
                ctx.activeStoryChoices = step.choices
            end
            return {
                text = step.reply, storyID = step.storyID, choiceID = step.choiceID,
                playerSay = step.playerSay, playerPerformance = step.playerPerformance,
                performance = step.performance, feeling = step.feeling,
                feelingFamily = step.feelingFamily, feelingIntensity = step.feelingIntensity,
                effects = step.effects, action = step.action,
                actionExecuted = actionExecuted, actionDetail = actionDetail,
                choices = step.choices, done = step.done == true,
                branch = tostring(step.storyID) .. ":" .. tostring(step.choiceID),
            }
        end
    end
    return nil
end

function TopicRegistry.Dispatch(ir, ctx, options)
    options = type(options) == "table" and options or {}
    local owner = cleanString(options.owner)

    local storyRes = dispatchActiveStory(ctx, ir)
    if storyRes ~= nil then return storyRes end
    local nodeRes = dispatchActiveNode(ctx, ir)
    if nodeRes ~= nil then return nodeRes end

    local socialInq = ConvoEngine.CoreSocialInquiry
    if socialInq and type(socialInq.TryDispatch) == "function" then
        local inqRes = socialInq.TryDispatch(ctx, ir)
        if inqRes ~= nil then return inqRes end
    end
    local hooks = ConvoEngine.ConvoHooks
    if hooks and type(hooks.TryDispatch) == "function" then
        local hookRes = hooks.TryDispatch(ctx, ir)
        if hookRes ~= nil then return hookRes end
    end

    local record = TopicRegistry.Resolve(ir, options)
    if not record then return nil end
    local allowed, reason = evaluateTopicAccess(record, ctx)
    if not allowed then return dispatchBlocked(record, ctx, ir, reason, owner) end

    local rh = record.choiceRepeat and getRepeatHistory() or nil
    local repeatSubj = rh and repeatSubjectID(record) or nil
    local repeatAllowed, repeatReason, repeatEntry = true, nil, nil
    if rh and repeatSubj then
        repeatAllowed, repeatReason, repeatEntry = rh.Check(repeatSubj, record.choiceRepeat, ctx)
        if type(ctx) == "table" then
            ctx.repeatCheck = {
                allowed = repeatAllowed == true, blocked = repeatAllowed ~= true,
                reason = repeatReason, useCount = repeatEntry and tonumber(repeatEntry.useCount) or 0,
                lastUsedWorldHour = repeatEntry and tonumber(repeatEntry.lastUsedWorldHour) or nil,
            }
        end
    end

    local res
    if rh and not repeatAllowed and record.choiceRepeat.autoRepeatReply == true then
        res = {
            text = resolveRepeatTopicReply(record, ctx),
            branch = record.branch or ("REPEAT_" .. tostring(record.id)),
            topicID = record.id, isRepeat = true, portraitAnimation = "shrug",
        }
    else
        res = runHandler(record, ctx, ir, false)
    end
    if rh and repeatSubj and res ~= nil then
        rh.Commit(repeatSubj, record.choiceRepeat, ctx, type(res) == "table" and res.branch or nil)
    end
    if type(res) == "table" then
        if record.entryNode and record.nodes and record.nodes[record.entryNode] then
            res.topicID = record.id
            res.nextNode = res.nextNode or record.entryNode
            if type(ctx) == "table" then ctx.activeTopic, ctx.activeNode = record.id, res.nextNode end
        end
        manageSceneLock(record, ctx, res)
    end
    return res
end

ChoicesSlice.attach(TopicRegistry, {
    evaluateTopicAccess = evaluateTopicAccess,
    getFoundation = getFoundation,
    getRepeatHistory = getRepeatHistory,
    repeatSubjectID = repeatSubjectID,
})
