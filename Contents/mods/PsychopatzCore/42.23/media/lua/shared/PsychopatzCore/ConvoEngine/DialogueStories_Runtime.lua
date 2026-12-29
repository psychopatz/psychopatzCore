-- DialogueStories_Runtime: choice resolution, relationship effects + PAD/Gist sync,
-- Open, ResolveChoice, and IR matching (<= 275 LOC; AI scoring in DialogueStories_AI.lua).
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local ConvoEngine = PsychopatzCore.ConvoEngine
local Dialogue = ConvoEngine.Dialogue
local Director = ConvoEngine.ConversationDirector
local Feeling = PsychopatzCore.Feeling or require "PsychopatzCore/Actors/PsychopatzFeeling"
local StoriesAI = require "PsychopatzCore/ConvoEngine/DialogueStories_AI"
local Stories = ConvoEngine.DialogueStories
local Internal = Stories.Internal

local _socialAuthMod, _sessionMemMod
local function getSocialAuth()
    if _socialAuthMod ~= nil then return _socialAuthMod or nil end
    local auth = PsychopatzCore and PsychopatzCore.Actors and PsychopatzCore.Actors.SocialAuthority
    if not auth then
        local ok, loaded = pcall(require, "PsychopatzCore/Actors/PsychopatzActorSocialAuthority")
        auth = (ok and type(loaded) == "table") and loaded or false
    end
    _socialAuthMod = auth
    return auth or nil
end

local function getSessionMemory()
    if _sessionMemMod ~= nil then return _sessionMemMod or nil end
    local sm = ConvoEngine.SessionMemory or ConvoEngine.ConvoSessionMemory
    if not sm then
        local ok, loaded = pcall(require, "PsychopatzCore/ConvoEngine/ConvoSessionMemory")
        sm = (ok and type(loaded) == "table") and loaded or false
    end
    _sessionMemMod = sm
    return sm or nil
end

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

function Stories.PickAutonomousChoice(choices, actor, ctx, seed)
    choices = StoriesAI.FilterChoices(Dialogue, choices, ctx)
    if type(choices) ~= "table" or #choices == 0 then return nil end
    local bestScore, tied = nil, {}
    for i = 1, #choices do
        local ch = choices[i]
        local sc = StoriesAI.ScoreChoiceForActor(ch, actor, ctx)
        if bestScore == nil or sc > bestScore then
            bestScore = sc
            tied = { ch }
        elseif sc == bestScore then
            tied[#tied + 1] = ch
        end
    end
    if #tied == 1 then return tied[1], bestScore end
    local h, s = 5381, tostring(seed or (actor and actor.id) or "ai")
    for i = 1, #s do h = (h * 33 + string.byte(s, i)) % 2147483647 end
    return tied[(h % #tied) + 1], bestScore
end

-- Pushes PAD + ConversationGist updates whenever DialogueStories mutates standing (E7A).
local function syncStoryPADAndGist(actorID, targetKey, appD, resD, opts)
    if appD == 0 and resD == 0 then return end
    local tKey = tostring(targetKey)
    local actorRef = (type(opts.actor) == "table") and opts.actor or actorID
    local nowH = tonumber(opts.worldAgeHours or opts.now)
    local combined = appD + (resD * 0.4)
    if Feeling and type(Feeling.PushImpulse) == "function" then
        local dV = clamp(combined * 2.2, -36, 36)
        local dA = (combined < 0) and clamp(math.abs(combined) * 1.6, 4, 28) or clamp(combined * 0.6, 0, 12)
        local dD = (combined < 0) and 6 or 2
        local hint = (combined >= 8) and "grateful" or ((combined <= -8) and "angry" or nil)
        Feeling.PushImpulse(actorRef, tKey, {
            actor = type(opts.actor) == "table" and opts.actor or nil,
            actorID = actorID,
            dV = dV, dA = dA, dD = dD, hintFeeling = hint,
            reason = "story:" .. tostring(opts.storyID or "effect"),
            worldAgeHours = nowH,
        })
    end
    local sm = getSessionMemory()
    if sm and type(sm.UpdateGist) == "function" then
        if combined >= 6 then
            sm.UpdateGist(actorID, tKey, {
                lastTone = "warm", playerStance = "cooperative",
                goodTurnTag = opts.goodTurnTag or "story_kindness",
                goodTurnRef = opts.goodTurnRef or "how you handled things earlier",
                tensionDrop = 15, worldAgeHours = nowH,
            })
        elseif combined <= -6 then
            sm.UpdateGist(actorID, tKey, {
                lastTone = "tense", playerStance = "antagonistic",
                tensionDelta = math.min(25, math.floor(math.abs(combined) * 1.8)),
                worldAgeHours = nowH,
            })
        end
    end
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
    local truD = tonumber(effects.trust) or 0
    local appD = (tonumber(effects.approval) or 0) + (truD ~= 0 and math.floor(truD * 0.6 + (truD > 0 and 0.5 or -0.5)) or 0)
    local resD = (tonumber(effects.respect) or 0) + (truD ~= 0 and math.floor(truD * 0.4 + (truD > 0 and 0.5 or -0.5)) or 0)
    local famD = tonumber(effects.familiarity) or 0

    local sink = opts.effectSink
    if type(sink) == "function" then
        local ok, res = pcall(sink, actorID, targetKey, effects, opts)
        if ok and res ~= false then syncStoryPADAndGist(actorID, targetKey, appD, resD, opts) end
        return ok, res
    end
    local auth = getSocialAuth()
    if not auth or type(auth.MutateRelationship) ~= "function" then
        return false, "social_authority_unavailable"
    end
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
    local success = committed ~= nil and committed ~= false
    if success then syncStoryPADAndGist(actorID, targetKey, appD, resD, opts) end
    return success, reason or committed
end

local function ensureFeelingInContext(ctx)
    if type(ctx) ~= "table" or ctx.feeling ~= nil then return ctx end
    if Feeling and type(Feeling.Resolve) == "function" then
        local actorRef = type(ctx.actor) == "table" and ctx.actor or { actorID = ctx.actorID or ctx.npcID or "story_actor" }
        Feeling.ApplyToDialogueContext(ctx, Feeling.Resolve(actorRef, ctx))
    end
    return ctx
end

local function mergePerformance(basePerf, overridePerf)
    if type(overridePerf) ~= "table" then return basePerf end
    if type(basePerf) ~= "table" then return overridePerf end
    local merged = {}
    for k, v in pairs(basePerf) do merged[k] = v end
    for k, v in pairs(overridePerf) do merged[k] = v end
    return merged
end

function Stories.Open(storyID, ctx)
    local story = Stories.Get(storyID)
    if not story then return nil, "story_not_found" end
    ctx = ensureFeelingInContext(type(ctx) == "table" and ctx or {})
    local line, vid, vObj = Dialogue.Select(story.openingPoolID, ctx, ctx.tokens)
    local perf = vObj and vObj.performance or nil
    local feeling = (perf and perf.feeling) or (vObj and vObj.inferredFeeling) or ctx.feeling
    local feelingIntensity = (perf and perf.feelingIntensity) or (vObj and vObj.inferredFeelingIntensity) or ctx.feelingIntensity
    local feelingFamily = ctx.feelingFamily
    if (not feelingFamily or feelingFamily == "") and feeling and Feeling and type(Feeling.FamilyOf) == "function" then
        feelingFamily = Feeling.FamilyOf(feeling)
    end
    return {
        storyID = story.id, opening = line or "", variantID = vid, performance = perf,
        feeling = feeling, feelingFamily = feelingFamily, feelingIntensity = feelingIntensity,
        choices = StoriesAI.FilterChoices(Dialogue, story.choices, ctx) or {},
        depth = 0, done = false,
    }
end

function Internal.ResolveChoiceSay(sayField, storyID, choiceID, ctx)
    local picked = nil
    if type(sayField) == "table" and #sayField > 0 then
        local h = 5381
        local s = tostring(ctx and (ctx.actorID or ctx.npcID) or "p")
            .. ":" .. tostring(storyID or "") .. ":" .. tostring(choiceID or "")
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
    if type(choiceNode) ~= "table" or not choiceNode._replyPoolID then return nil, "invalid_choice" end
    ctx = ensureFeelingInContext(type(ctx) == "table" and ctx or {})
    local line, vid, vObj = Dialogue.Select(choiceNode._replyPoolID, ctx, ctx.tokens)
    local meta = vid and choiceNode._replyMeta and choiceNode._replyMeta[vid] or nil
    local sayText = Internal.ResolveChoiceSay(choiceNode.say, storyID, choiceNode.id, ctx)
    local endingID = meta and meta.gotoEnding or nil
    local story = endingID and Stories.Get(storyID) or nil
    local ending = story and story.endings and story.endings[endingID] or nil
    local effects, action = meta and meta.effects or nil, meta and meta.action or nil
    local perf = (meta and meta.performance) or (vObj and vObj.performance) or nil
    local reply = line or ""
    if ending then
        if ending.poolID then
            local endLine = Dialogue.Select(ending.poolID, ctx, ctx.tokens)
            if type(endLine) == "string" and endLine ~= "" then
                reply = (reply ~= "") and (reply .. " " .. endLine) or endLine
            end
        end
        if ending.performance then perf = mergePerformance(perf, ending.performance) end
        if ending.effects then
            effects = effects and {} or ending.effects
            if meta and meta.effects then
                for k, v in pairs(meta.effects) do effects[k] = v end
                for k, v in pairs(ending.effects) do effects[k] = (effects[k] or 0) + v end
            end
        end
        if ending.action then action = ending.action end
    end
    local feeling = (perf and perf.feeling) or (vObj and vObj.inferredFeeling) or ctx.feeling
    local feelingIntensity = (perf and perf.feelingIntensity) or (vObj and vObj.inferredFeelingIntensity) or ctx.feelingIntensity
    local feelingFamily = ctx.feelingFamily
    if (not feelingFamily or feelingFamily == "") and feeling and Feeling and type(Feeling.FamilyOf) == "function" then
        feelingFamily = Feeling.FamilyOf(feeling)
    end
    local nextChoices = meta and StoriesAI.FilterChoices(Dialogue, meta.choices, ctx) or nil
    return {
        storyID = storyID, choiceID = choiceNode.id, playerSay = sayText,
        playerPerformance = choiceNode._playerPerformance or choiceNode.playerPerformance,
        reply = reply, variantID = vid, endingID = endingID, performance = perf,
        feeling = feeling, feelingFamily = feelingFamily, feelingIntensity = feelingIntensity,
        effects = effects, action = action, choices = nextChoices,
        done = not meta or meta.done == true or (ending ~= nil) or (type(nextChoices) ~= "table" or #nextChoices == 0),
    }
end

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
        local ref = (ir.references and ir.references.reference) or (ir.object and ir.object.reference) or (ir.target and ir.target.reference)
        if ref ~= frame.reference then return false end
    end
    if frame.identityClaim ~= nil and social.identityClaim ~= frame.identityClaim then return false end
    if frame.selfDirected ~= nil and social.selfDirected ~= frame.selfDirected then return false end
    if frame.stateType ~= nil and state.type ~= frame.stateType then return false end
    if frame.stateValue ~= nil and state.value ~= frame.stateValue then return false end
    if frame.pattern ~= nil and (type(ir.provenance) ~= "table" or ir.provenance.pattern ~= frame.pattern) then return false end
    return true
end

function Stories.MatchesAny(frames, ir)
    if type(frames) ~= "table" then return false, nil end
    for i = 1, #frames do
        if Stories.FrameMatches(frames[i], ir) then return true, frames[i] end
    end
    return false, nil
end
