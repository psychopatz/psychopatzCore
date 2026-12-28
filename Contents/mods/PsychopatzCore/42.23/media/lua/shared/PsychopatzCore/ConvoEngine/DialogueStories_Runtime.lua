-- DialogueStories_Runtime: choice filtering, scoring, effects, Open, ResolveChoice, IR matching.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local ConvoEngine = PsychopatzCore.ConvoEngine
local Dialogue = ConvoEngine.Dialogue
local Director = ConvoEngine.ConversationDirector
local Disclosure = PsychopatzCore.Actors and PsychopatzCore.Actors.DisclosureTraits
    or require "PsychopatzCore/Actors/PsychopatzDisclosureTraits"
local SocialBonds = PsychopatzCore.Actors and PsychopatzCore.Actors.SocialBonds
    or require "PsychopatzCore/Actors/PsychopatzSocialBonds"
local Feeling = PsychopatzCore.Feeling or require "PsychopatzCore/Actors/PsychopatzFeeling"
local Stories = ConvoEngine.DialogueStories
local Internal = Stories.Internal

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
    local pers = (type(actor) == "table" and (type(actor.personality) == "table" and actor.personality
        or type(actor.disposition) == "table" and actor.disposition)) or {}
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
    local curFeeling = string.lower(tostring((ctx and ctx.feeling) or ""))
    local curFeelingFam = string.lower(tostring((ctx and ctx.feelingFamily) or ""))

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
        elseif k == "fear" and (quadrant == "fear" or curFeeling == "afraid") then score = score + weight
        elseif k == "despise" and (quadrant == "despise" or curFeeling == "disgust") then score = score + weight
        elseif curFeeling ~= "" and k == curFeeling then score = score + weight
        elseif curFeelingFam ~= "" and k == curFeelingFam then score = score + weight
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
    if #tied == 1 then return tied[1], bestScore end
    local h = 5381
    local s = tostring(seed or (actor and actor.id) or "ai")
    for i = 1, #s do h = (h * 33 + string.byte(s, i)) % 2147483647 end
    return tied[(h % #tied) + 1], bestScore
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

local function ensureFeelingInContext(ctx)
    if type(ctx) ~= "table" or ctx.feeling ~= nil then return ctx end
    if Feeling and type(Feeling.Resolve) == "function" then
        local actorRef = type(ctx.actor) == "table" and ctx.actor or { actorID = ctx.actorID or ctx.npcID or "story_actor" }
        local resolved = Feeling.Resolve(actorRef, ctx)
        Feeling.ApplyToDialogueContext(ctx, resolved)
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
        storyID = story.id,
        opening = line or "",
        variantID = vid,
        performance = perf,
        feeling = feeling,
        feelingFamily = feelingFamily,
        feelingIntensity = feelingIntensity,
        choices = filterChoices(story.choices, ctx) or {},
        depth = 0,
        done = false,
    }
end

function Internal.ResolveChoiceSay(sayField, storyID, choiceID, ctx)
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

local resolveChoiceSay = Internal.ResolveChoiceSay

function Stories.ResolveChoice(storyID, choiceNode, ctx)
    if type(choiceNode) ~= "table" or not choiceNode._replyPoolID then
        return nil, "invalid_choice"
    end
    ctx = ensureFeelingInContext(type(ctx) == "table" and ctx or {})
    local line, vid, vObj = Dialogue.Select(choiceNode._replyPoolID, ctx, ctx.tokens)
    local meta = vid and choiceNode._replyMeta and choiceNode._replyMeta[vid] or nil
    local sayText = resolveChoiceSay(choiceNode.say, storyID, choiceNode.id, ctx)
    local endingID = meta and meta.gotoEnding or nil
    local story = endingID and Stories.Get(storyID) or nil
    local ending = story and story.endings and story.endings[endingID] or nil
    local effects = meta and meta.effects or nil
    local action = meta and meta.action or nil
    local perf = (meta and meta.performance) or (vObj and vObj.performance) or nil
    local reply = line or ""
    if ending then
        if ending.poolID then
            local endLine = Dialogue.Select(ending.poolID, ctx, ctx.tokens)
            if type(endLine) == "string" and endLine ~= "" then
                reply = (reply ~= "") and (reply .. " " .. endLine) or endLine
            end
        end
        if ending.performance then
            perf = mergePerformance(perf, ending.performance)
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
    local feeling = (perf and perf.feeling) or (vObj and vObj.inferredFeeling) or ctx.feeling
    local feelingIntensity = (perf and perf.feelingIntensity) or (vObj and vObj.inferredFeelingIntensity) or ctx.feelingIntensity
    local feelingFamily = ctx.feelingFamily
    if (not feelingFamily or feelingFamily == "") and feeling and Feeling and type(Feeling.FamilyOf) == "function" then
        feelingFamily = Feeling.FamilyOf(feeling)
    end
    local nextChoices = meta and filterChoices(meta.choices, ctx) or nil
    return {
        storyID = storyID,
        choiceID = choiceNode.id,
        playerSay = sayText,
        playerPerformance = choiceNode._playerPerformance or choiceNode.playerPerformance,
        reply = reply,
        variantID = vid,
        endingID = endingID,
        performance = perf,
        feeling = feeling,
        feelingFamily = feelingFamily,
        feelingIntensity = feelingIntensity,
        effects = effects,
        action = action,
        choices = nextChoices,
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
