-- Closed-end interactive story engine backed by PsychopatzCore.ConvoEngine.Dialogue.
-- One story blueprint drives ALL three modes:
--   1. Player-initiated (UI choices / typed NLU)
--   2. NPC-initiated (approaches player / radio ping)
--   3. NPC <-> NPC autonomous (DialogueCircle scores typed `aiBias` weights)
--
-- Guarantees at load time:
--   - Strictly acyclic finite-depth tree (hard MAX_DEPTH = 4)
--   - Every leaf reply explicitly terminates (`done = true` or valid `action`)
--   - Bounded effects routed solely through ActorSocialAuthority
-- Kahlua2-safe Lua 5.1.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
local Director = require "PsychopatzCore/ConvoEngine/ConversationDirector"
local Disclosure = require "PsychopatzCore/Actors/PsychopatzDisclosureTraits"
local SocialBonds = require "PsychopatzCore/Actors/PsychopatzSocialBonds"
local Util = require "PsychopatzCore/Collections/PC_Util"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.DialogueStories = PsychopatzCore.ConvoEngine.DialogueStories or {}

local Stories = PsychopatzCore.ConvoEngine.DialogueStories

Stories.SCHEMA_VERSION = 1
Stories.DEFAULT_MAX_DEPTH = 3
Stories.HARD_MAX_DEPTH = 4
Stories.DEFAULT_COOLDOWN_MS = 120000

-- Whitelisted bounded social effects and actions.
Stories.EFFECT_BOUNDS = {
    approval = { stat = "approval", min = -10, max = 10 },
    trust = { stat = "trust", min = -10, max = 10 },
    respect = { stat = "respect", min = -10, max = 10 },
    familiarity = { stat = "familiarity", min = 0, max = 10 },
    morale = { stat = "morale", min = -10, max = 10 },
    tradeDiscount = { action = "TRADE_DISCOUNT", min = -15, max = 15 },
    tradeMarkup = { action = "TRADE_MARKUP", min = -15, max = 15 },
}

Stories.ALLOWED_ACTIONS = {
    trade = true,
    follow = true,
    stay = true,
    wait = true,
    camp = true,
    guard_perimeter = true,
    walk_away = true,
    share_gossip = true,
    bond_milestone_check = true,
    escalate_rivalry = true,
    mend_estrangement = true,
    summon_caravan = true,
    offer_supply = true,
    recruit_pitch = true,
}

Stories._stories = Stories._stories or {}
Stories._fragments = Stories._fragments or {}
Stories._actionHandlers = Stories._actionHandlers or {}
Stories._actionSpecs = Stories._actionSpecs or {}
Stories._diagnostics = Stories._diagnostics or { errors = {}, warnings = {} }

local function diag(kind, msg)
    local list = (kind == "error") and Stories._diagnostics.errors or Stories._diagnostics.warnings
    if #list < 128 then list[#list + 1] = tostring(msg) end
    if print and kind == "error" then
        print("[PsychopatzCore][DialogueStories][ERROR] " .. tostring(msg))
    end
end

---Registers (or updates) an allowed story closure action and optional handler.
---Mods and addons call this to declare domain actions without modifying Core.
function Stories.RegisterAction(actionID, spec)
    local key = tostring(actionID or "")
    if key == "" then return false, "action_id_required" end
    spec = type(spec) == "table" and spec or {}
    Stories.ALLOWED_ACTIONS[key] = true
    Stories._actionSpecs[key] = {
        id = key,
        owner = tostring(spec.owner or "core"),
        allowInAutonomous = spec.allowInAutonomous ~= false,
    }
    if type(spec.handler) == "function" then
        Stories._actionHandlers[key] = spec.handler
    end
    return true, key
end

---Registers (or updates) a bounded story effect type.
function Stories.RegisterEffect(effectID, spec)
    local key = tostring(effectID or "")
    if key == "" or type(spec) ~= "table" then return false, "invalid_effect_spec" end
    local minVal = tonumber(spec.min)
    local maxVal = tonumber(spec.max)
    if minVal == nil or maxVal == nil or minVal > maxVal then
        return false, "invalid_effect_bounds"
    end
    Stories.EFFECT_BOUNDS[key] = {
        stat = spec.stat,
        action = spec.action,
        min = minVal,
        max = maxVal,
        applyFn = type(spec.applyFn) == "function" and spec.applyFn or nil,
    }
    return true, key
end

---Registers a reusable closed-end sub-branch choice list that any story reply
---may attach via `choicesRef = "<fragmentID>"` (pre-compiled at Define time).
function Stories.DefineFragment(fragmentID, choices)
    local id = tostring(fragmentID or "")
    if id == "" or type(choices) ~= "table" or #choices == 0 then
        diag("error", "invalid fragment: " .. id)
        return false, "invalid_fragment"
    end
    Stories._fragments[id] = choices
    return true, id
end

function Stories.GetFragment(fragmentID)
    return Stories._fragments[tostring(fragmentID or "")]
end

function Stories.RegisterActionHandler(actionID, fn)
    local key = tostring(actionID or "")
    if key == "" then return false, "action_id_required" end
    if type(fn) ~= "function" then
        return false, "action_handler_must_be_function"
    end
    if not Stories.ALLOWED_ACTIONS[key] then
        Stories.RegisterAction(key, { handler = fn })
        return true, key
    end
    Stories._actionHandlers[key] = fn
    return true, key
end

function Stories.ExecuteAction(actionID, actorID, targetKey, ctx, opts)
    local key = tostring(actionID or "")
    if key == "" or not Stories.ALLOWED_ACTIONS[key] then
        return false, "unknown_story_action"
    end
    local handler = Stories._actionHandlers[key]
    if type(handler) ~= "function" then
        return false, "action_handler_not_registered"
    end
    local ok, res, detail = pcall(handler, actorID, targetKey, ctx, opts)
    if not ok then
        diag("error", "story action '" .. key .. "' failed: " .. tostring(res))
        return false, tostring(res)
    end
    return res ~= false, detail or res
end

local function clampEffects(raw)
    if type(raw) ~= "table" then return nil end
    local out = {}
    local any = false
    for k, v in pairs(raw) do
        local spec = Stories.EFFECT_BOUNDS[k]
        local n = tonumber(v)
        if spec and n ~= nil then
            if n < spec.min then n = spec.min end
            if n > spec.max then n = spec.max end
            out[k] = n
            any = true
        elseif not spec then
            diag("warning", "unknown story effect '" .. tostring(k) .. "' ignored")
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
        poolVariants[#poolVariants + 1] = {
            id = r.id,
            tier = r.tier,
            when = r.when,
            weight = r.weight,
            lines = r.lines,
            facts = r.facts,
        }
        compiledReplies[r.id] = {
            id = r.id,
            effects = clamped,
            action = r.action,
            gotoEnding = gotoTarget,
            done = (r.done == true) or (gotoTarget ~= nil) or (not hasNext),
            choices = hasNext and r.choices or nil,
        }
    end
    Dialogue.RegisterPool(poolID, poolVariants, { owner = storyID })
    choice._replyPoolID = poolID
    choice._replyMeta = compiledReplies
    return true, nil
end

function Stories.Define(def)
    if type(def) ~= "table" or type(def.id) ~= "string" or def.id == "" then
        diag("error", "story missing id")
        return false, "story_missing_id"
    end
    local storyID = def.id
    if type(def.nodes) == "table" and def.initial and def.nodes[def.initial] then
        Stories._stories[storyID] = def
        return true, def
    end
    local maxDepth = math.max(1, math.min(Stories.HARD_MAX_DEPTH, tonumber(def.maxDepth) or Stories.DEFAULT_MAX_DEPTH))
    if type(def.opening) ~= "table" or #def.opening == 0 then
        diag("error", "story " .. storyID .. ": missing opening")
        return false, "story_missing_opening"
    end
    if type(def.choices) ~= "table" or #def.choices == 0 then
        diag("error", "story " .. storyID .. ": missing choices")
        return false, "story_missing_choices"
    end

    -- Compile optional diamond terminal endings (`goto = "<endingID>"`).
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
            local hasLines = type(endDef.lines) == "table" and #endDef.lines > 0
            if hasLines then
                Dialogue.RegisterPool(ePoolID, {
                    { id = tostring(eid) .. "_end", tier = "fallback", lines = endDef.lines },
                }, { owner = def.owner or storyID })
            end
            endingsMap[tostring(eid)] = {
                id = tostring(eid),
                poolID = hasLines and ePoolID or nil,
                effects = clampEffects(endDef.effects),
                action = endDef.action,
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

---Audits all registered stories (or one specific storyID) against the closed-end
---3-choice branching standard: >= 3 choices at every branch (unless allowFewChoices),
---aiBias present, and natural spoken `say` text on every choice.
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

function Stories.Get(storyID)
    return Stories._stories[tostring(storyID or "")]
end

function Stories.List()
    local ids = {}
    for id in pairs(Stories._stories) do ids[#ids + 1] = id end
    Util.sort(ids, function(a, b) return a < b end)
    return ids
end

local function isHigh(val)
    if val == "high" then return true end
    local n = tonumber(val)
    return n ~= nil and n >= 0.65
end

local function choiceMatchesContext(choice, ctx, prepared)
    local w = type(choice) == "table" and choice.when or nil
    if type(w) ~= "table" then return true end
    if prepared and type(Dialogue.MatchesPrepared) == "function" then
        return Dialogue.MatchesPrepared(w, prepared) == true
    end
    ctx = type(ctx) == "table" and ctx or {}
    if type(Dialogue.MatchesWhen) == "function" then
        return Dialogue.MatchesWhen(w, ctx, ctx.tokens) == true
    end
    return true
end

local function filterChoices(choices, ctx, prepared)
    if type(choices) ~= "table" or #choices == 0 then return nil end
    local needsPrep = false
    for i = 1, #choices do
        if type(choices[i]) == "table" and type(choices[i].when) == "table" then
            needsPrep = true; break
        end
    end
    if needsPrep and not prepared and type(Dialogue.PrepareContext) == "function" then
        prepared = Dialogue.PrepareContext(ctx, type(ctx) == "table" and ctx.tokens or nil)
    end
    local out = nil
    for i = 1, #choices do
        if not choiceMatchesContext(choices[i], ctx, prepared) then
            if not out then
                out = {}
                for j = 1, i - 1 do out[#out + 1] = choices[j] end
            end
        elseif out then
            out[#out + 1] = choices[i]
        end
    end
    return out or choices
end

local function scoreChoiceForActor(choice, actor, ctx)
    local bias = type(choice.aiBias) == "table" and choice.aiBias or nil
    if not bias then return 1 end
    local score = 0
    local pers = (type(actor) == "table" and type(actor.personality) == "table") and actor.personality or {}
    local _, _, isForth, isGuard = Disclosure.EffectiveFamiliarity(0, actor and actor.traits or nil)
    local rel = type(ctx and ctx.relationship) == "table" and ctx.relationship or {}
    local approval = tonumber((ctx and ctx.approval) or rel.approval) or 0
    local respect = tonumber((ctx and ctx.respect) or rel.respect) or 0
    local rawBond = (ctx and ctx.bond) or rel.bond
    local bondDesc = (type(rawBond) == "table" and SocialBonds.Describe)
        and SocialBonds.Describe(rawBond, nil, { approval = approval, respect = respect })
        or nil
    local bondClass = (bondDesc and bondDesc.bondClass)
        or string.lower(tostring((ctx and ctx.bondClass) or (type(rawBond) == "string" and rawBond) or "none"))
    local relBond = (bondDesc and bondDesc.relBond)
        or string.lower(tostring((ctx and ctx.relBond) or (type(rawBond) == "string" and rawBond) or ""))
    local isEstranged = (bondDesc and bondDesc.isEstranged == true) or (ctx and ctx.isEstranged == true)
    local quadrant = string.lower(tostring((ctx and ctx.relationQuadrant) or ""))
    if quadrant == "" then
        if approval >= 10 and respect >= 10 then quadrant = "admire"
        elseif approval >= 10 and respect <= -10 then quadrant = "pity"
        elseif approval <= -10 and respect >= 10 then quadrant = "fear"
        elseif approval <= -10 and respect <= -10 then quadrant = "despise" end
    end
    local style = string.lower(tostring((actor and actor.socialStyle) or (ctx and ctx.socialStyle) or ""))
    local cStyle = string.lower(tostring((actor and actor.combatStyle) or (ctx and (ctx.combatStyle or ctx.combatReactionStyle)) or ""))
    local mood = string.lower(tostring((ctx and ctx.mood) or ""))

    for k, w in pairs(bias) do
        local weight = tonumber(w) or 0
        if k == "forthcoming" and isForth then score = score + weight
        elseif (k == "guarded" or k == "withdrawn") and isGuard then score = score + weight
        elseif k == "family" and (bondClass == "family" and not isEstranged) then score = score + weight
        elseif k == "estranged" and isEstranged then score = score + weight
        elseif k == "lover" and (bondClass == "lover" and relBond ~= "ex_lover") then score = score + weight
        elseif k == "nemesis" and (relBond == "nemesis" or bondClass == "enmity") then score = score + weight
        elseif k == "friend" and (bondClass == "friend" or relBond == "friend" or approval >= 20) then score = score + weight
        elseif k == "rival" and (relBond == "rival" or bondClass == "enmity" or approval <= -15) then score = score + weight
        elseif k == "admire" and quadrant == "admire" then score = score + weight
        elseif k == "fear" and quadrant == "fear" then score = score + weight
        elseif k == "despise" and quadrant == "despise" then score = score + weight
        elseif k == "stressed" and (mood == "stressed" or (ctx and ctx.injured == true)) then score = score + weight
        elseif k == "shaken" and (mood == "panicked" or cStyle == "shaken") then score = score + weight
        elseif k == "warm" and (style == "warm" or style == "friendly" or style == "protective") then score = score + weight
        elseif k == "hostile" and (style == "hostile" or cStyle == "hostile") then score = score + weight
        elseif k == "tactical" and (cStyle == "tactical" or (actor and actor.roleID == "guard")) then score = score + weight
        elseif k == "caution" and (pers.caution == "high" or isGuard or pers.bravery == "low" or (tonumber(pers.caution) or 0) >= 0.65) then score = score + weight
        elseif isHigh(pers[k]) then score = score + weight
        end
    end
    return score
end

function Stories.PickAutonomousChoice(choices, actor, ctx, seed)
    choices = filterChoices(choices, ctx)
    if type(choices) ~= "table" or #choices == 0 then return nil end
    local bestScore = nil
    local tied = {}
    for i = 1, #choices do
        local ch = choices[i]
        local sc = scoreChoiceForActor(ch, actor, ctx)
        if bestScore == nil or sc > bestScore then
            bestScore = sc
            tied = { ch }
        elseif sc == bestScore then
            tied[#tied + 1] = ch
        end
    end
    if #tied == 1 then return tied[1] end
    local h = 5381
    local s = tostring(seed or (actor and actor.id) or "ai")
    for i = 1, #s do h = (h * 33 + string.byte(s, i)) % 2147483647 end
    return tied[(h % #tied) + 1]
end

function Stories.ApplyEffects(actorID, targetKey, effects, opts)
    if not actorID or not targetKey or type(effects) ~= "table" then return false, "no_effects" end
    opts = type(opts) == "table" and opts or {}
    if opts.enforceCooldown == true and opts.storyID then
        local scopeKey = "story_eff:" .. tostring(actorID) .. ":" .. tostring(targetKey)
        local now = tonumber(opts.now) or 0
        if Director.IsSaturated(scopeKey, tostring(opts.storyID), now) then
            return false, "effect_cooldown"
        end
        Director.MarkSpoken(scopeKey, tostring(opts.storyID), now, tonumber(opts.cooldownMs) or Stories.DEFAULT_COOLDOWN_MS)
    end
    local sink = opts.effectSink
    if type(sink) == "function" then
        local ok, res = pcall(sink, actorID, targetKey, effects, opts)
        return ok, res
    end
    local auth = PsychopatzCore and PsychopatzCore.Actors and PsychopatzCore.Actors.SocialAuthority or nil
    if not auth then
        local okA, loaded = pcall(require, "PsychopatzCore/Actors/PsychopatzActorSocialAuthority")
        if okA and type(loaded) == "table" then auth = loaded end
    end
    if not auth or type(auth.MutateRelationship) ~= "function" then
        return false, "social_authority_unavailable"
    end
    local function clamp(v, lo, hi)
        if v < lo then return lo end
        if v > hi then return hi end
        return v
    end
    local truD = tonumber(effects.trust) or 0
    -- Fold `trust` into approval/respect on Core social edges so trust effects
    -- are never silently dropped on actors without a separate trust column.
    local appD = (tonumber(effects.approval) or 0) + (truD ~= 0 and math.floor(truD * 0.6 + (truD > 0 and 0.5 or -0.5)) or 0)
    local resD = (tonumber(effects.respect) or 0) + (truD ~= 0 and math.floor(truD * 0.4 + (truD > 0 and 0.5 or -0.5)) or 0)
    local famD = tonumber(effects.familiarity) or 0
    local ok, committed, reason = pcall(auth.MutateRelationship, actorID, tostring(targetKey), function(rel)
        rel.approval = clamp((tonumber(rel.approval) or 0) + appD, -100, 100)
        rel.respect = clamp((tonumber(rel.respect) or 0) + resD, -100, 100)
        rel.familiarity = clamp((tonumber(rel.familiarity) or 0) + famD, 0, 100)
        if rel.baselineApproval ~= nil then
            rel.baselineApproval = clamp((tonumber(rel.baselineApproval) or 0) + appD, -100, 100)
        end
        if rel.baselineRespect ~= nil then
            rel.baselineRespect = clamp((tonumber(rel.baselineRespect) or 0) + resD, -100, 100)
        end
        return rel
    end, opts.core)
    if not ok then return false, tostring(committed) end
    return committed ~= nil and committed ~= false, reason or committed
end

function Stories.Open(storyID, ctx)
    local story = Stories.Get(storyID)
    if not story then return nil, "story_not_found" end
    ctx = type(ctx) == "table" and ctx or {}
    local line, vid = Dialogue.Select(story.openingPoolID, ctx, ctx.tokens)
    return {
        storyID = story.id,
        opening = line or "",
        variantID = vid,
        choices = filterChoices(story.choices, ctx) or {},
        depth = 0,
        done = false,
    }
end

local function resolveChoiceSay(sayField, storyID, choiceID, ctx)
    local picked = nil
    if type(sayField) == "table" and #sayField > 0 then
        local h = 5381
        local s = tostring(ctx and (ctx.actorID or ctx.npcID) or "p")
            .. ":" .. tostring(storyID or "")
            .. ":" .. tostring(choiceID or "")
            .. ":" .. tostring(ctx and ctx.turnIndex or 0)
        for i = 1, #s do h = (h * 33 + string.byte(s, i)) % 2147483647 end
        picked = sayField[(h % #sayField) + 1]
    elseif type(sayField) == "string" then
        picked = sayField
    end
    if type(picked) == "string" and picked ~= "" and type(Dialogue.RenderTokens) == "function" then
        return Dialogue.RenderTokens(picked, ctx and ctx.tokens or nil)
    end
    return picked
end

function Stories.ResolveChoice(storyID, choiceNode, ctx)
    if type(choiceNode) ~= "table" or not choiceNode._replyPoolID then
        return nil, "invalid_choice"
    end
    ctx = type(ctx) == "table" and ctx or {}
    local line, vid = Dialogue.Select(choiceNode._replyPoolID, ctx, ctx.tokens)
    local meta = vid and choiceNode._replyMeta and choiceNode._replyMeta[vid] or nil
    local sayText = resolveChoiceSay(choiceNode.say, storyID, choiceNode.id, ctx)
    local endingID = meta and meta.gotoEnding or nil
    local story = endingID and Stories.Get(storyID) or nil
    local ending = story and story.endings and story.endings[endingID] or nil
    local effects = meta and meta.effects or nil
    local action = meta and meta.action or nil
    local reply = line or ""
    if ending then
        if ending.poolID then
            local endLine = Dialogue.Select(ending.poolID, ctx, ctx.tokens)
            if type(endLine) == "string" and endLine ~= "" then
                reply = (reply ~= "") and (reply .. " " .. endLine) or endLine
            end
        end
        if ending.effects then
            effects = effects and {} or ending.effects
            if meta and meta.effects then
                for k, v in pairs(meta.effects) do effects[k] = v end
                for k, v in pairs(ending.effects) do effects[k] = (effects[k] or 0) + v end
            end
        end
        if ending.action then action = ending.action end
    end
    local nextChoices = meta and filterChoices(meta.choices, ctx) or nil
    return {
        storyID = storyID,
        choiceID = choiceNode.id,
        playerSay = sayText,
        reply = reply,
        variantID = vid,
        endingID = endingID,
        effects = effects,
        action = action,
        choices = nextChoices,
        done = not meta or meta.done == true or (ending ~= nil) or (type(nextChoices) ~= "table" or #nextChoices == 0),
    }
end

-- Semantic IR frame matcher (unified replacement for FlowRegistry.FrameMatches).
function Stories.FrameMatches(frame, ir)
    if type(frame) ~= "table" or type(ir) ~= "table" then return false end
    local social = type(ir.socialContext) == "table" and ir.socialContext or {}
    local state = type(ir.slots) == "table" and ir.slots.state or {}
    if frame.intent ~= nil and ir.intent ~= frame.intent then return false end
    if frame.speechAct ~= nil and ir.speechAct ~= frame.speechAct then return false end
    if frame.action ~= nil and ir.action ~= frame.action then return false end
    if frame.subject ~= nil and ir.subject ~= frame.subject then return false end
    if frame.target ~= nil and social.target ~= frame.target then return false end
    if frame.reference ~= nil then
        local reference = (ir.references and ir.references.reference)
            or (ir.object and ir.object.reference)
            or (ir.target and ir.target.reference)
        if reference ~= frame.reference then return false end
    end
    if frame.identityClaim ~= nil and social.identityClaim ~= frame.identityClaim then return false end
    if frame.selfDirected ~= nil and social.selfDirected ~= frame.selfDirected then return false end
    if frame.stateType ~= nil and state.type ~= frame.stateType then return false end
    if frame.stateValue ~= nil and state.value ~= frame.stateValue then return false end
    if frame.pattern ~= nil
        and (type(ir.provenance) ~= "table" or ir.provenance.pattern ~= frame.pattern)
    then
        return false
    end
    return true
end

function Stories.MatchesAny(frames, ir)
    if type(frames) ~= "table" then return false, nil end
    for i = 1, #frames do
        if Stories.FrameMatches(frames[i], ir) then return true, frames[i] end
    end
    return false, nil
end

-- Runs one complete autonomous NPC <-> NPC exchange with pair cooldown protection.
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

---Opens a closed-end DialogueStory directly inside a live PsychopatzCore
---ConversationSession (shared by DynamicTrading and ProjectHoomans).
---Renders opening + 3-choice buttons, runs rotating `say`, applies bounded
---effects, executes registered closure actions, and returns to `returnNode`.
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

    local function buildSessionChoices(storyChoices)
        local uiChoices = {}
        for i = 1, #(storyChoices or {}) do
            local ch = storyChoices[i]
            local ui = type(ch.ui) == "table" and ch.ui or {}
            local sayPreview = resolveChoiceSay(ch.say, storyID, ch.id, ctx)
            uiChoices[#uiChoices + 1] = {
                id = "story:" .. tostring(storyID) .. ":" .. tostring(ch.id or i),
                text = ch.label or sayPreview or ch.id,
                utterance = sayPreview or ch.label,
                spokenText = sayPreview or ch.label,
                variant = ui.variant,
                requirement = ui.requirement,
                requirementContext = ui.requirementContext,
                log = true,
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
                        if type(session.queueMessage) == "function" then
                            session:queueMessage("npc", { text = step.reply, fallback = step.reply })
                        elseif type(session.append) == "function" then
                            session:append("npc", { text = step.reply, fallback = step.reply })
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
                        else
                            session.pendingNext = returnNode
                            session.pendingSuppressPrompt = true
                        end
                        if #(session.queue or {}) == 0 and type(session.finishPending) == "function" then
                            session:finishPending()
                        end
                    else
                        local nextUI = buildSessionChoices(step.choices)
                        if #(session.queue or {}) == 0 then
                            session:setChoices(nextUI)
                        else
                            session.pendingChoices = nextUI
                        end
                    end
                end,
            }
        end
        if opts.allowBackout == true then
            uiChoices[#uiChoices + 1] = {
                id = "story_backout",
                text = "Never mind - let's talk about something else.",
                isBackout = true,
                log = false,
                next = returnNode,
                suppressNextPrompt = true,
            }
        end
        return uiChoices
    end

    if type(opened.opening) == "string" and opened.opening ~= "" then
        if type(session.queueMessage) == "function" then
            session:queueMessage("npc", { text = opened.opening, fallback = opened.opening })
        elseif type(session.append) == "function" then
            session:append("npc", { text = opened.opening, fallback = opened.opening })
        end
    end
    local rootUI = buildSessionChoices(opened.choices)
    if #(session.queue or {}) == 0 then
        session:setChoices(rootUI)
    else
        session.pendingChoices = rootUI
    end
    return true, opened
end

return Stories
