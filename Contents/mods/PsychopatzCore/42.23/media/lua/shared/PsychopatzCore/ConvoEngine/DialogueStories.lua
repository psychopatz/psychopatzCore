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
    trade = true, follow = true, stay = true, wait = true,
    camp = true, guard_perimeter = true, walk_away = true,
}

Stories._stories = Stories._stories or {}
Stories._diagnostics = Stories._diagnostics or { errors = {}, warnings = {} }

local function diag(kind, msg)
    local list = (kind == "error") and Stories._diagnostics.errors or Stories._diagnostics.warnings
    if #list < 128 then list[#list + 1] = tostring(msg) end
    if print and kind == "error" then
        print("[PsychopatzCore][DialogueStories][ERROR] " .. tostring(msg))
    end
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
        local hasNext = type(r.choices) == "table" and #r.choices > 0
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
            for ni = 1, #r.choices do
                local ok, err = registerChoiceReplies(storyID, r.choices[ni], depth + 1, maxDepth, seenIDs, endingsMap)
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
        cooldownMs = tonumber(def.cooldownMs) or Stories.DEFAULT_COOLDOWN_MS,
        openingPoolID = openingPoolID,
        choices = def.choices,
        endings = endingsMap,
    }
    return true, storyID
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

local function choiceMatchesContext(choice, ctx)
    local w = type(choice) == "table" and choice.when or nil
    if type(w) ~= "table" then return true end
    ctx = type(ctx) == "table" and ctx or {}
    for k, expected in pairs(w) do
        local actual = ctx[k]
        if type(expected) == "boolean" then
            if actual == nil or actual ~= expected then return false end
        elseif type(expected) == "table" then
            local ok = false
            for i = 1, #expected do
                if tostring(actual or ""):lower() == tostring(expected[i]):lower() then
                    ok = true; break
                end
            end
            if not ok then return false end
        elseif actual == nil or tostring(actual):lower() ~= tostring(expected):lower() then
            return false
        end
    end
    return true
end

local function filterChoices(choices, ctx)
    if type(choices) ~= "table" or #choices == 0 then return nil end
    local out = nil
    for i = 1, #choices do
        if not choiceMatchesContext(choices[i], ctx) then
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
    local bond = string.lower(tostring(rel.bond or ""))
    local approval = tonumber(rel.approval) or 0
    local style = string.lower(tostring((actor and actor.socialStyle) or (ctx and ctx.socialStyle) or ""))
    local cStyle = string.lower(tostring((actor and actor.combatStyle) or (ctx and (ctx.combatStyle or ctx.combatReactionStyle)) or ""))
    local mood = string.lower(tostring((ctx and ctx.mood) or ""))

    for k, w in pairs(bias) do
        local weight = tonumber(w) or 0
        if k == "forthcoming" and isForth then score = score + weight
        elseif (k == "guarded" or k == "withdrawn") and isGuard then score = score + weight
        elseif k == "friend" and (bond == "friend" or approval >= 20) then score = score + weight
        elseif k == "rival" and (bond == "rival" or approval <= -15) then score = score + weight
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
    local appD = tonumber(effects.approval) or 0
    local truD = tonumber(effects.trust) or 0
    local resD = tonumber(effects.respect) or 0
    local famD = tonumber(effects.familiarity) or 0
    local morD = tonumber(effects.morale) or 0
    local ok, committed, reason = pcall(auth.MutateRelationship, actorID, tostring(targetKey), function(rel)
        rel.approval = clamp((tonumber(rel.approval) or 0) + appD, -100, 100)
        rel.trust = clamp((tonumber(rel.trust) or 0) + truD, -100, 100)
        rel.respect = clamp((tonumber(rel.respect) or 0) + resD, -100, 100)
        rel.familiarity = clamp((tonumber(rel.familiarity) or 0) + famD, 0, 100)
        rel.morale = clamp((tonumber(rel.morale) or 0) + morD, -100, 100)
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

function Stories.ResolveChoice(storyID, choiceNode, ctx)
    if type(choiceNode) ~= "table" or not choiceNode._replyPoolID then
        return nil, "invalid_choice"
    end
    ctx = type(ctx) == "table" and ctx or {}
    local line, vid = Dialogue.Select(choiceNode._replyPoolID, ctx, ctx.tokens)
    local meta = vid and choiceNode._replyMeta and choiceNode._replyMeta[vid] or nil
    local sayText = type(choiceNode.say) == "table" and choiceNode.say[1] or choiceNode.say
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
    Director.MarkSpoken(pairKey, storyID, now, story.cooldownMs)
    return {
        storyID = storyID,
        transcript = transcript,
        effects = finalEffects,
        action = finalAction,
        done = true,
    }
end

return Stories
