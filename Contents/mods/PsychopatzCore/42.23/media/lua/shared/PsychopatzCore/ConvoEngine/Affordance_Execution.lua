-- Affordance_Execution: candidate collection, reply selection, after-chaining, execution.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local ConvoEngine = PsychopatzCore.ConvoEngine
local Affordance = ConvoEngine.Affordance
local Internal = Affordance.Internal
local sortedKeys = Internal.SortedKeys
local cloneShallow = Internal.CloneShallow
local activeRegistry = Internal.ActiveRegistry
local hasConsumer = Internal.HasConsumer
local evalPredicate = Internal.EvalPredicate
local hasAnyGroup = Internal.HasAnyGroup
local findPlan = Internal.FindPlan
local actionContractModule = Internal.ActionContractModule

local _activeCandidateOrder = nil

local function compareByScoreDescThenFamilyID(a, b)
    if a.score ~= b.score then return (a.score or 0) > (b.score or 0) end
    local fa, fb = tostring(a.familyID), tostring(b.familyID)
    if fa ~= fb then return fa < fb end
    if _activeCandidateOrder then
        return (_activeCandidateOrder[a] or 0) < (_activeCandidateOrder[b] or 0)
    end
    return false
end

local function buildCandidate(plan, family, consumer, bindingEntry, options)
    local familyID = tostring(family.familyID or plan.id or "")
    local labelText, labelErr = Affordance.RenderRoleText(family, "button_label", bindingEntry.context, options)
    if not labelText then return nil, labelErr end
    local speechText, speechErr = Affordance.RenderRoleText(family, "spoken_action", bindingEntry.context, options)
    if not speechText then return nil, speechErr end

    local aff = family.affordance
    return {
        familyID = familyID,
        id = familyID,
        consumer = consumer,
        label = labelText,
        utterance = speechText,
        labelRole = "button_label",
        utteranceRole = "spoken_action",
        score = Affordance.Score(family, bindingEntry.context),
        priority = tonumber(aff.priority) or 0,
        groups = type(aff.groups) == "table" and aff.groups or {},
        slot = bindingEntry.slotBindings,
        context = bindingEntry.context,
        invoke = family.invoke,
        after = family.after,
        plan = plan,
        family = family,
    }
end

function Affordance.Collect(consumer, context, options)
    options = type(options) == "table" and options or {}
    consumer = tostring(consumer or "participant")
    local registry = activeRegistry(options)
    if type(registry) ~= "table" or type(registry.CONVO_PLANS) ~= "table" then
        return {}
    end
    if type(registry.EnsurePlansLoaded) == "function" then
        registry.EnsurePlansLoaded()
    end

    local wantedGroups = type(options.groups) == "table" and options.groups or nil
    local candidates = {}
    for _, planID in ipairs(sortedKeys(registry.CONVO_PLANS)) do
        local plan = registry.CONVO_PLANS[planID]
        local family = type(plan) == "table" and type(plan.exchangeFamily) == "table"
            and plan.exchangeFamily or nil
        if family and type(family.affordance) == "table"
            and hasConsumer(family.affordance.consumers, consumer)
            and hasAnyGroup(family.affordance.groups, wantedGroups)
        then
            local allowed = evalPredicate(family.affordance.when, context)
            if allowed then
                local slotEntries = Affordance.ExpandSlots(plan, context)
                for _, entry in ipairs(slotEntries) do
                    local row = buildCandidate(plan, family, consumer, entry, options)
                    if row then
                        candidates[#candidates + 1] = row
                    end
                end
            end
        end
    end

    local orderMap = {}
    for i = 1, #candidates do orderMap[candidates[i]] = i end
    _activeCandidateOrder = orderMap
    PC_Util.sort(candidates, compareByScoreDescThenFamilyID)
    _activeCandidateOrder = nil

    local limit = tonumber(options.limit) or Affordance.MAX_RECOMMEND
    if #candidates > limit then
        local trimmed = {}
        for i = 1, limit do trimmed[i] = candidates[i] end
        return trimmed
    end
    return candidates
end

function Affordance.SelectReply(familyOrID, context, options)
    options = type(options) == "table" and options or {}
    local _plan, family = findPlan(familyOrID, options)
    if type(family) ~= "table" or type(family.replies) ~= "table" then
        return nil, "replies_missing"
    end

    local chosenOutcome = nil
    local explicitOutcome = options.outcome and tostring(options.outcome) or nil
    if not options.forceExactOutcome then
        for _, outcomeName in ipairs(sortedKeys(family.replies)) do
            local branch = family.replies[outcomeName]
            if type(branch) == "table" and branch.when ~= nil then
                if evalPredicate(branch.when, context) then
                    chosenOutcome = outcomeName
                    break
                end
            end
        end
    end
    if not chosenOutcome and explicitOutcome and type(family.replies[explicitOutcome]) == "table" then
        chosenOutcome = explicitOutcome
    elseif not chosenOutcome then
        local defaultOutcome = nil
        for _, outcomeName in ipairs(sortedKeys(family.replies)) do
            local branch = family.replies[outcomeName]
            if type(branch) == "table" then
                if branch.when ~= nil then
                    if evalPredicate(branch.when, context) then
                        chosenOutcome = outcomeName
                        break
                    end
                elseif defaultOutcome == nil then
                    defaultOutcome = outcomeName
                end
            end
        end
        chosenOutcome = chosenOutcome or defaultOutcome
    end
    if not chosenOutcome then return nil, "no_matching_reply" end

    local branch = family.replies[chosenOutcome]
    local renderOpts = cloneShallow(options)
    renderOpts.outcome = chosenOutcome
    local text, err = Affordance.RenderRoleText(family, "response", context, renderOpts)
    return {
        familyID = family.familyID,
        outcome = chosenOutcome,
        act = branch.act,
        text = text,
        textRole = "response",
        error = err,
        after = branch.after or family.after,
        branch = branch,
    }
end

function Affordance.ResolveAfter(familyOrID, outcomeName, context, options)
    options = type(options) == "table" and options or {}
    local _plan, family = findPlan(familyOrID, options)
    if type(family) ~= "table" then return { mode = "none" } end

    local replies = type(family.replies) == "table" and family.replies or nil
    local branch = replies and outcomeName and replies[tostring(outcomeName)] or nil
    local after = (type(branch) == "table" and type(branch.after) == "table" and branch.after)
        or (type(family.after) == "table" and family.after)
        or nil
    if type(after) ~= "table" then return { mode = "none" } end

    if after["end"] == true then
        return { mode = "end" }
    end
    if after.resume == true then
        return { mode = "resume" }
    end

    local visited = cloneShallow(type(options.visited) == "table" and options.visited or nil)
    if family.familyID then visited[tostring(family.familyID)] = true end
    local hopCount = tonumber(options.hopCount) or 0
    local maxHops = tonumber(options.maxHops) or Affordance.MAX_AFTER_HOPS

    if type(after["goto"]) == "table" then
        local gt = after["goto"]
        local targetID = tostring(gt.target or "")
        if hopCount >= maxHops then
            return { mode = "blocked", reason = "after_hop_limit", target = targetID }
        end
        if targetID ~= "" and visited[targetID] then
            return { mode = "blocked", reason = "after_cycle_detected", target = targetID }
        end
        if gt.when == nil or evalPredicate(gt.when, context) then
            visited[targetID] = true
            return {
                mode = "goto",
                target = targetID,
                hopCount = hopCount + 1,
                visited = visited,
            }
        end
    end

    if after.recommend ~= nil then
        local consumer = tostring(options.consumer or "player")
        local recommended = {}
        local registry = activeRegistry(options)
        if type(after.recommend[1]) == "string" then
            for _, targetID in ipairs(after.recommend) do
                if not visited[targetID] and registry and type(registry.ConvoPlan) == "function" then
                    local tPlan = registry.ConvoPlan(targetID)
                    local tFamily = type(tPlan) == "table" and tPlan.exchangeFamily or nil
                    if tFamily and type(tFamily.affordance) == "table"
                        and hasConsumer(tFamily.affordance.consumers, consumer)
                        and evalPredicate(tFamily.affordance.when, context)
                    then
                        local slots = Affordance.ExpandSlots(tPlan, context)
                        for _, entry in ipairs(slots) do
                            local row = buildCandidate(tPlan, tFamily, consumer, entry, options)
                            if row then recommended[#recommended + 1] = row end
                            if #recommended >= Affordance.MAX_RECOMMEND then break end
                        end
                    end
                end
                if #recommended >= Affordance.MAX_RECOMMEND then break end
            end
        elseif type(after.recommend) == "table" and type(after.recommend.groups) == "table" then
            local recOpts = cloneShallow(options)
            recOpts.groups = after.recommend.groups
            recOpts.limit = math.min(
                tonumber(after.recommend.limit) or Affordance.MAX_RECOMMEND,
                Affordance.MAX_RECOMMEND
            )
            local recConsumer = tostring(after.recommend.consumer or consumer)
            for _, row in ipairs(Affordance.Collect(recConsumer, context, recOpts)) do
                if not visited[row.familyID] then
                    recommended[#recommended + 1] = row
                end
            end
        end
        return { mode = "recommend", recommendations = recommended }
    end

    if after.transition ~= nil then
        return { mode = "transition", transition = after.transition }
    end
    return { mode = "none" }
end

function Affordance.ApplyActionResult(familyOrID, actionResponse, context, options)
    options = type(options) == "table" and options or {}
    context = type(context) == "table" and context or {}
    local _plan, family = findPlan(familyOrID, options)
    if type(family) ~= "table" then
        return nil, "exchange_family_missing"
    end

    local resolved = actionResponse
    if type(options.requestID) == "string" and options.requestID ~= ""
        and options.completeAsync == true
    then
        resolved = actionContractModule().CompleteAsync(options.requestID, actionResponse, options)
        if not resolved or resolved.accepted ~= true then
            return {
                familyID = family.familyID,
                accepted = false,
                duplicate = resolved and resolved.duplicate == true,
                stale = resolved and resolved.stale == true,
                reason = resolved and resolved.reason or "async_result_rejected",
                result = resolved and resolved.result or nil,
                emittedReply = false,
            }
        end
    end

    if type(resolved) ~= "table" then
        return nil, "action_result_missing"
    end

    local replyCtx = cloneShallow(context)
    replyCtx.result = resolved.result or resolved
    local selectOpts = cloneShallow(options)
    selectOpts.outcome = resolved.outcome or (replyCtx.result and replyCtx.result.outcome)

    local reply, replyErr = Affordance.SelectReply(family, replyCtx, selectOpts)
    local afterResult = Affordance.ResolveAfter(
        family,
        reply and reply.outcome or selectOpts.outcome,
        replyCtx,
        options
    )
    return {
        familyID = family.familyID,
        accepted = resolved.accepted ~= false,
        requestID = resolved.requestID or (replyCtx.result and replyCtx.result.requestID),
        outcome = reply and reply.outcome or selectOpts.outcome,
        result = replyCtx.result,
        reply = reply,
        replyError = replyErr,
        after = afterResult,
        emittedReply = reply ~= nil,
        duplicate = false,
        stale = false,
    }
end

function Affordance.ExecuteExchange(familyOrID, context, options)
    options = type(options) == "table" and options or {}
    context = type(context) == "table" and context or {}
    if options.discoveryOnly == true then
        return {
            accepted = false,
            reason = "action_execution_forbidden_in_discovery",
            emittedReply = false,
        }
    end
    local _plan, family = findPlan(familyOrID, options)
    if type(family) ~= "table" then
        return nil, "exchange_family_missing"
    end

    local spokenText = nil
    if options.renderSpokenAction ~= false and type(family.initiatingSay) == "table" then
        spokenText = Affordance.RenderRoleText(family, "spoken_action", context, options)
    end

    if type(family.execute) ~= "table" then
        local reply, err = Affordance.SelectReply(family, context, options)
        return {
            familyID = family.familyID,
            accepted = true,
            spokenAction = spokenText,
            outcome = reply and reply.outcome or nil,
            reply = reply,
            replyError = err,
            after = Affordance.ResolveAfter(family, reply and reply.outcome, context, options),
            emittedReply = reply ~= nil,
        }
    end

    local execRes = actionContractModule().Execute(family.execute, context, options)
    if execRes.duplicate == true then
        return {
            familyID = family.familyID,
            accepted = execRes.accepted,
            duplicate = true,
            stale = true,
            reason = execRes.reason,
            requestID = execRes.requestID,
            outcome = execRes.outcome,
            result = execRes.result,
            spokenAction = spokenText,
            emittedReply = false,
        }
    end

    local applied = Affordance.ApplyActionResult(family, execRes, context, options)
    if type(applied) == "table" then
        applied.spokenAction = spokenText
    end
    return applied
end
