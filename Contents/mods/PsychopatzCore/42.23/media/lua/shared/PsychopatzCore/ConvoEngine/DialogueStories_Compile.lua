-- DialogueStories_Compile: recursive story compilation, fragment cloning, Define, Audit.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local ConvoEngine = PsychopatzCore.ConvoEngine
local Dialogue = ConvoEngine.Dialogue
local Stories = ConvoEngine.DialogueStories
local Internal = Stories.Internal
local diag = Internal.Diag
local clampEffects = Internal.ClampEffects

local function normalizeStoryPerformance(rawPerf)
    if type(rawPerf) == "string" then
        local s = string.gsub(string.gsub(rawPerf, "^%s+", ""), "%s+$", "")
        if s == "" then return nil end
        return { anim = s }
    end
    if type(rawPerf) ~= "table" then return nil end
    local out = {}
    local any = false
    for k, v in pairs(rawPerf) do
        if v ~= nil then
            out[k] = v
            any = true
        end
    end
    return any and out or nil
end

local function cloneChoiceTemplate(src, prefix)
    local out = {}
    for k, v in pairs(src) do
        if k == "id" then
            out.id = prefix .. "_" .. tostring(v)
        elseif k == "replies" and type(v) == "table" then
            out.replies = {}
            for ri = 1, #v do
                local rCopy = {}
                for rk, rv in pairs(v[ri]) do
                    if rk == "id" then
                        rCopy.id = prefix .. "_" .. tostring(rv)
                    elseif rk == "choices" and type(rv) == "table" then
                        rCopy.choices = {}
                        for ci = 1, #rv do
                            rCopy.choices[ci] = cloneChoiceTemplate(rv[ci], prefix)
                        end
                    else
                        rCopy[rk] = rv
                    end
                end
                out.replies[ri] = rCopy
            end
        elseif k == "choices" and type(v) == "table" then
            out.choices = {}
            for ci = 1, #v do
                out.choices[ci] = cloneChoiceTemplate(v[ci], prefix)
            end
        else
            out[k] = v
        end
    end
    return out
end

local function resolveReplyChoices(r)
    if type(r.choices) == "table" and #r.choices > 0 then
        return r.choices, nil
    end
    if type(r.choicesRef) == "string" and r.choicesRef ~= "" then
        local frag = Stories._fragments[r.choicesRef]
        if type(frag) ~= "table" or #frag == 0 then
            return nil, "unknown_choices_ref:" .. tostring(r.choicesRef) .. " in " .. tostring(r.id)
        end
        local resolved = {}
        local prefix = tostring(r.id or "frag")
        for fi = 1, #frag do
            resolved[fi] = cloneChoiceTemplate(frag[fi], prefix)
        end
        r.choices = resolved
        return resolved, nil
    end
    return nil, nil
end

local function registerChoiceReplies(storyID, choice, depth, maxDepth, seenIDs, endingsMap)
    if type(choice) ~= "table" then return false, "choice_must_be_table" end
    local cid = tostring(choice.id or "")
    if cid == "" then return false, "choice_missing_id" end
    if seenIDs[cid] then return false, "duplicate_choice_id:" .. cid end
    seenIDs[cid] = true
    if depth > maxDepth then return false, "story_exceeds_max_depth:" .. cid end

    local replies = choice.replies
    if type(replies) ~= "table" or #replies == 0 then
        return false, "choice_missing_replies:" .. cid
    end
    local poolID = storyID .. ".reply." .. cid
    local poolVariants = {}
    local compiledReplies = {}
    for i = 1, #replies do
        local r = replies[i]
        if type(r) ~= "table" or type(r.id) ~= "string" or r.id == "" then
            return false, "reply_missing_id:" .. cid
        end
        if r.action ~= nil and not Stories.ALLOWED_ACTIONS[r.action] then
            return false, "unknown_story_action:" .. tostring(r.action)
        end
        local gotoTarget = (type(r["goto"]) == "string" and r["goto"] ~= "") and r["goto"] or nil
        if gotoTarget and (not endingsMap or not endingsMap[gotoTarget]) then
            return false, "invalid_goto_ending:" .. tostring(gotoTarget) .. " in " .. r.id
        end
        local resolvedChoices, refErr = resolveReplyChoices(r)
        if refErr then return false, refErr end
        local hasNext = type(resolvedChoices) == "table" and #resolvedChoices > 0
        if hasNext and gotoTarget then
            return false, "reply_cannot_have_both_choices_and_goto:" .. r.id
        end
        if not hasNext and not gotoTarget and r.done ~= true and r.action == nil then
            return false, "open_leaf_reply:" .. r.id .. " (must set done=true, action, or goto)"
        end
        if hasNext then
            if depth >= maxDepth then
                return false, "reply_choices_exceed_max_depth:" .. r.id
            end
            for ni = 1, #resolvedChoices do
                local ok, err = registerChoiceReplies(storyID, resolvedChoices[ni], depth + 1, maxDepth, seenIDs, endingsMap)
                if not ok then return false, err end
            end
        end
        local clamped = clampEffects(r.effects)
        local replyPerf = normalizeStoryPerformance(r.performance)
        poolVariants[#poolVariants + 1] = {
            id = r.id,
            tier = r.tier,
            when = r.when,
            weight = r.weight,
            lines = r.lines,
            facts = r.facts,
            performance = replyPerf,
        }
        compiledReplies[r.id] = {
            id = r.id,
            effects = clamped,
            action = r.action,
            gotoEnding = gotoTarget,
            performance = replyPerf,
            done = (r.done == true) or (gotoTarget ~= nil) or (not hasNext),
            choices = hasNext and r.choices or nil,
        }
    end
    Dialogue.RegisterPool(poolID, poolVariants, { owner = storyID })
    choice._replyPoolID = poolID
    choice._replyMeta = compiledReplies
    choice._playerPerformance = normalizeStoryPerformance(choice.playerPerformance)
    return true, nil
end

function Stories.Define(def)
    if type(def) ~= "table" or type(def.id) ~= "string" or def.id == "" then
        diag("error", "story missing id")
        return false, "story_missing_id"
    end
    local storyID = def.id
    local maxDepth = math.max(1, math.min(Stories.HARD_MAX_DEPTH, tonumber(def.maxDepth) or Stories.DEFAULT_MAX_DEPTH))
    if type(def.opening) ~= "table" or #def.opening == 0 then
        diag("error", "story " .. storyID .. ": missing opening")
        return false, "story_missing_opening"
    end
    if type(def.choices) ~= "table" or #def.choices == 0 then
        diag("error", "story " .. storyID .. ": missing choices")
        return false, "story_missing_choices"
    end

    local endingsMap = nil
    if type(def.endings) == "table" then
        endingsMap = {}
        for eid, endDef in pairs(def.endings) do
            if type(endDef) ~= "table" then
                diag("error", "story " .. storyID .. ": invalid ending '" .. tostring(eid) .. "'")
                return false, "invalid_ending:" .. tostring(eid)
            end
            if endDef.action ~= nil and not Stories.ALLOWED_ACTIONS[endDef.action] then
                diag("error", "story " .. storyID .. ": unknown ending action '" .. tostring(endDef.action) .. "'")
                return false, "unknown_ending_action:" .. tostring(endDef.action)
            end
            local ePoolID = storyID .. ".ending." .. tostring(eid)
            local endPerf = normalizeStoryPerformance(endDef.performance)
            local hasLines = type(endDef.lines) == "table" and #endDef.lines > 0
            if hasLines then
                Dialogue.RegisterPool(ePoolID, {
                    { id = tostring(eid) .. "_end", tier = "fallback", lines = endDef.lines, performance = endPerf },
                }, { owner = def.owner or storyID })
            end
            endingsMap[tostring(eid)] = {
                id = tostring(eid),
                poolID = hasLines and ePoolID or nil,
                effects = clampEffects(endDef.effects),
                action = endDef.action,
                performance = endPerf,
                done = true,
            }
        end
    end

    local seenChoiceIDs = {}
    for i = 1, #def.choices do
        local ok, err = registerChoiceReplies(storyID, def.choices[i], 1, maxDepth, seenChoiceIDs, endingsMap)
        if not ok then
            diag("error", "story " .. storyID .. ": " .. tostring(err))
            return false, err
        end
    end

    local openingPoolID = storyID .. ".opening"
    Dialogue.RegisterPool(openingPoolID, def.opening, { owner = def.owner or storyID })

    Stories._stories[storyID] = {
        id = storyID,
        owner = def.owner or "core",
        maxDepth = maxDepth,
        trigger = def.trigger,
        allowFewChoices = def.allowFewChoices == true,
        cooldownMs = tonumber(def.cooldownMs) or Stories.DEFAULT_COOLDOWN_MS,
        openingPoolID = openingPoolID,
        choices = def.choices,
        endings = endingsMap,
    }
    return true, storyID
end

function Stories.Audit(options)
    options = type(options) == "table" and options or {}
    local targetID = options.storyID
    local minChoices = tonumber(options.minChoices) or 3
    local issues = {}
    local function addIssue(severity, storyID, kind, detail)
        issues[#issues + 1] = {
            severity = severity,
            storyID = tostring(storyID or ""),
            kind = tostring(kind or ""),
            detail = tostring(detail or ""),
        }
    end
    local ids = targetID and { tostring(targetID) } or Stories.List()
    for _, id in ipairs(ids) do
        local s = Stories._stories[id]
        if type(s) == "table" and type(s.choices) == "table" then
            local function checkList(list, path)
                if s.allowFewChoices ~= true and #list < minChoices then
                    addIssue("warning", id, "fewer_than_min_choices",
                        path .. " has " .. tostring(#list) .. " choices (min=" .. tostring(minChoices) .. ")")
                end
                for i = 1, #list do
                    local c = list[i]
                    local cPath = path .. "." .. tostring(c.id or i)
                    if type(c.aiBias) ~= "table" then
                        addIssue("warning", id, "choice_missing_ai_bias", cPath)
                    end
                    local hasSay = (type(c.say) == "string" and c.say ~= "")
                        or (type(c.say) == "table" and #c.say > 0)
                    if not hasSay then
                        addIssue("warning", id, "choice_missing_say", cPath)
                    end
                    for _, r in ipairs(c.replies or {}) do
                        if type(r.choices) == "table" and #r.choices > 0 then
                            checkList(r.choices, cPath .. "->" .. tostring(r.id or "reply"))
                        end
                    end
                end
            end
            checkList(s.choices, "root")
        end
    end
    local errCount = 0
    for i = 1, #issues do
        if issues[i].severity == "error" then errCount = errCount + 1 end
    end
    return {
        ok = #issues == 0,
        storyCount = #ids,
        errorCount = errCount,
        warningCount = #issues - errCount,
        issues = issues,
    }
end
