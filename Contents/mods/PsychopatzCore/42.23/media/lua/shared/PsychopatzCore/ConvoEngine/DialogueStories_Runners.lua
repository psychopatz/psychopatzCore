-- DialogueStories_Runners: RunAutonomous NPC<->NPC runner and OpenInSession live UI runner.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local ConvoEngine = PsychopatzCore.ConvoEngine
local Director = ConvoEngine.ConversationDirector
local Stories = ConvoEngine.DialogueStories
local resolveChoiceSay = Stories.Internal.ResolveChoiceSay

local function buildStoryMessageMeta(res, ctx, storyID, extra)
    local pipe = PsychopatzCore and PsychopatzCore.Performance and PsychopatzCore.Performance.Pipeline or nil
    local mergedExtra = type(extra) == "table" and extra or {}
    mergedExtra.storyID = storyID
    if pipe and type(pipe.BuildMessageMeta) == "function" then
        return pipe.BuildMessageMeta(res, ctx, mergedExtra)
    end
    local meta = {
        performance = type(res) == "table" and res.performance or nil,
        feeling = (type(res) == "table" and res.feeling) or (type(ctx) == "table" and ctx.feeling) or nil,
        feelingIntensity = (type(res) == "table" and res.feelingIntensity) or (type(ctx) == "table" and ctx.feelingIntensity) or nil,
        feelingFamily = (type(res) == "table" and res.feelingFamily) or (type(ctx) == "table" and ctx.feelingFamily) or nil,
        provenance = { storyID = storyID },
    }
    for k, v in pairs(mergedExtra) do
        if meta[k] == nil then meta[k] = v end
    end
    return meta
end

function Stories.RunAutonomous(storyID, initiatorActor, responderActor, ctx, opts)
    opts = type(opts) == "table" and opts or {}
    local story = Stories.Get(storyID)
    if not story then return nil, "story_not_found" end
    if not initiatorActor or not responderActor then return nil, "actors_required" end
    local pairKey = "pair:" .. tostring(initiatorActor.id) .. ":" .. tostring(responderActor.id)
    local now = tonumber(opts.now) or 0
    if opts.ignoreCooldown ~= true and Director.IsSaturated(pairKey, storyID, now) then
        return nil, "pair_cooldown"
    end

    local openCtx = {}
    if type(ctx) == "table" then for k, v in pairs(ctx) do openCtx[k] = v end end
    openCtx.actorID = responderActor.id
    openCtx.roleID = responderActor.roleID
    openCtx.traits = responderActor.traits
    local opened = Stories.Open(storyID, openCtx)
    if not opened then return nil, "open_failed" end

    local transcript = {
        { speakerID = tostring(responderActor.id), kind = "opening", text = opened.opening },
    }
    local curChoices = opened.choices
    local finalEffects = {}
    local finalAction = nil
    local depth = 0
    while type(curChoices) == "table" and #curChoices > 0 and depth < story.maxDepth do
        depth = depth + 1
        local pick = Stories.PickAutonomousChoice(curChoices, initiatorActor, openCtx, storyID .. ":" .. tostring(depth) .. ":" .. tostring(now))
        if not pick then break end
        local step = Stories.ResolveChoice(storyID, pick, openCtx)
        if not step then break end
        transcript[#transcript + 1] = { speakerID = tostring(initiatorActor.id), kind = "choice", choiceID = step.choiceID, text = step.playerSay or pick.label }
        transcript[#transcript + 1] = { speakerID = tostring(responderActor.id), kind = "reply", variantID = step.variantID, text = step.reply }
        if step.effects then
            for ek, ev in pairs(step.effects) do
                finalEffects[ek] = (finalEffects[ek] or 0) + ev
            end
            if opts.applyEffects ~= false then
                Stories.ApplyEffects(responderActor.id, initiatorActor.id, step.effects, {
                    now = now, reason = "story:" .. storyID, effectSink = opts.effectSink,
                })
            end
        end
        if step.action then finalAction = step.action end
        if step.done then break end
        curChoices = step.choices
    end
    local actionExecuted, actionDetail = nil, nil
    if finalAction and opts.executeAction ~= false then
        local aSpec = Stories._actionSpecs[finalAction]
        if not aSpec or aSpec.allowInAutonomous ~= false then
            actionExecuted, actionDetail = Stories.ExecuteAction(
                finalAction, responderActor.id, initiatorActor.id, openCtx, {
                    now = now, storyID = storyID, autonomous = true,
                }
            )
        end
    end
    Director.MarkSpoken(pairKey, storyID, now, story.cooldownMs)
    return {
        storyID = storyID,
        transcript = transcript,
        effects = finalEffects,
        action = finalAction,
        actionExecuted = actionExecuted,
        actionDetail = actionDetail,
        done = true,
    }
end

function Stories.OpenInSession(session, storyID, rawCtx, opts)
    if type(session) ~= "table" then return false, "session_required" end
    opts = type(opts) == "table" and opts or {}
    local ctx = type(rawCtx) == "table" and rawCtx or {}
    local opened, openErr = Stories.Open(storyID, ctx)
    if not opened then return false, openErr or "story_open_failed" end

    local returnNode = tostring(opts.returnNode or "landing")
    local actorID = tostring(opts.actorID or ctx.actorID or session.npcID or "")
    local targetKey = tostring(opts.targetKey or ctx.targetKey or "player:local")
    local stepCounter = 0

    local function resolveDisplayText(ch, sayPreview)
        local kind = tostring(ch.kind or "spoken")
        if kind == "ui_utility" then
            return ch.label or sayPreview or ch.id
        end
        if type(ch.label) == "string" and ch.label:match("^%b[]%s+.+") then
            return ch.label
        end
        if type(sayPreview) == "string" and sayPreview ~= "" then
            return sayPreview
        end
        return ch.label or ch.id
    end

    local useSurfaceStack = type(session.pushBranch) == "function"

    local function buildSessionChoices(storyChoices)
        local uiChoices = {}
        for i = 1, #(storyChoices or {}) do
            local ch = storyChoices[i]
            local ui = type(ch.ui) == "table" and ch.ui or {}
            local sayPreview = resolveChoiceSay(ch.say, storyID, ch.id, ctx)
            local kind = tostring(ch.kind or "spoken")
            local displayText = resolveDisplayText(ch, sayPreview)
            uiChoices[#uiChoices + 1] = {
                id = "story:" .. tostring(storyID) .. ":" .. tostring(ch.id or i),
                kind = kind,
                text = displayText,
                utterance = sayPreview or ch.label,
                spokenText = sayPreview or ch.label,
                playerPerformance = ch._playerPerformance or ch.playerPerformance,
                variant = ui.variant,
                requirement = ui.requirement,
                requirementContext = ui.requirementContext,
                log = (kind ~= "ui_utility"),
                suppressNextPrompt = true,
                action = function()
                    stepCounter = stepCounter + 1
                    ctx.turnIndex = (tonumber(ctx.turnIndex) or 0) + 1
                    local step = Stories.ResolveChoice(storyID, ch, ctx)
                    if not step then
                        if type(session.enterNode) == "function" then
                            session:enterNode(returnNode, true)
                        end
                        return
                    end
                    if step.effects and opts.applyEffects ~= false then
                        Stories.ApplyEffects(actorID, targetKey, step.effects, {
                            storyID = storyID,
                            now = opts.now or ctx.now,
                            enforceCooldown = opts.enforceCooldown == true,
                            effectSink = opts.effectSink,
                            core = opts.core,
                        })
                    end
                    if type(step.reply) == "string" and step.reply ~= "" then
                        local replyMeta = buildStoryMessageMeta(step, ctx, storyID)
                        if type(session.queueMessage) == "function" then
                            session:queueMessage("npc", { text = step.reply, fallback = step.reply }, replyMeta)
                        elseif type(session.append) == "function" then
                            session:append("npc", { text = step.reply, fallback = step.reply }, replyMeta)
                        end
                    end
                    if step.done or type(step.choices) ~= "table" or #step.choices == 0 then
                        local actionExecuted, actionDetail = nil, nil
                        if step.action then
                            if type(opts.onAction) == "function" then
                                local handled = opts.onAction(step.action, step, ctx)
                                if handled == true then actionExecuted = true end
                            end
                            if actionExecuted ~= true and opts.executeAction ~= false then
                                actionExecuted, actionDetail = Stories.ExecuteAction(
                                    step.action, actorID, targetKey, ctx, {
                                        storyID = storyID,
                                        choiceID = step.choiceID,
                                        now = opts.now or ctx.now,
                                        session = session,
                                    }
                                )
                            end
                        end
                        if type(opts.onComplete) == "function" then
                            pcall(opts.onComplete, step, actionExecuted, actionDetail)
                        end
                        if step.action == "walk_away" then
                            session.pendingClose = true
                            session.pendingCloseReason = "story_walk_away"
                        elseif useSurfaceStack and type(session.popBranch) == "function" then
                            session:popBranch({ reason = "story_complete", returnNode = returnNode })
                        else
                            session.pendingNext = returnNode
                            session.pendingSuppressPrompt = true
                        end
                        if #(session.queue or {}) == 0 and type(session.finishPending) == "function" then
                            session:finishPending()
                        end
                    else
                        local nextUI = buildSessionChoices(step.choices)
                        if useSurfaceStack and type(session.updateBranchChoices) == "function" then
                            session:updateBranchChoices(nextUI)
                        elseif #(session.queue or {}) == 0 and type(session.setChoices) == "function" then
                            session:setChoices(nextUI)
                        else
                            session.pendingChoices = nextUI
                        end
                    end
                end,
            }
        end
        if opts.allowBackout == true and opts.mandatory ~= true and not useSurfaceStack then
            uiChoices[#uiChoices + 1] = {
                id = "story_backout",
                kind = "ui_utility",
                text = opts.backLabel or "Back to topics",
                isBackout = true,
                log = false,
                next = returnNode,
                suppressNextPrompt = true,
            }
        end
        return uiChoices
    end

    if type(opened.opening) == "string" and opened.opening ~= "" then
        local openMeta = buildStoryMessageMeta(opened, ctx, storyID)
        if type(session.queueMessage) == "function" then
            session:queueMessage("npc", { text = opened.opening, fallback = opened.opening }, openMeta)
        elseif type(session.append) == "function" then
            session:append("npc", { text = opened.opening, fallback = opened.opening }, openMeta)
        end
    end
    local rootUI = buildSessionChoices(opened.choices)
    if useSurfaceStack then
        session:pushBranch({
            id = "story:" .. tostring(storyID),
            kind = "story",
            owner = tostring(opts.owner or "DialogueStories"),
            choices = rootUI,
            returnNode = returnNode,
            allowBack = opts.allowBackout == true and opts.mandatory ~= true,
            mandatory = opts.mandatory == true,
            defaultChoiceID = opts.defaultChoiceID,
            onAbandon = opts.onAbandon,
            backLabel = opts.backLabel,
            onExit = opts.onExit,
            allowSemanticOverlay = false,
        })
    elseif #(session.queue or {}) == 0 and type(session.setChoices) == "function" then
        session:setChoices(rootUI)
    else
        session.pendingChoices = rootUI
    end
    return true, opened
end
