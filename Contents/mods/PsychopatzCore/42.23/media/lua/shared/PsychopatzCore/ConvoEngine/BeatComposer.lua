-- Domain-agnostic compositional dialogue blueprint runner for PsychopatzCore,
-- ProjectHoomans, and DynamicTrading.
-- Delegates stance projection to PsychopatzCore.Feeling.ProjectCoherentState.
-- Kahlua2-safe Lua 5.1 (PC_Util.sort with static comparator).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Disclosure = require "PsychopatzCore/Actors/PsychopatzDisclosureTraits"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.BeatComposer = PsychopatzCore.ConvoEngine.BeatComposer or {}

local Composer = PsychopatzCore.ConvoEngine.BeatComposer

Composer.SCHEMA_VERSION = 1
Composer.MAX_CLAUSES = 3
Composer.ENV_HOOK_POOL = "actor.context.hook"

local attachHelpers = require "PsychopatzCore/ConvoEngine/BeatComposer_Helpers"
if type(attachHelpers) == "function" then attachHelpers(Composer) end

local BLUEPRINTS = {}

function Composer.ResolveStance(ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local Feeling = PsychopatzCore and PsychopatzCore.Feeling or nil
    if not Feeling then
        local okF, modF = pcall(require, "PsychopatzCore/Actors/PsychopatzFeeling")
        if okF and type(modF) == "table" then Feeling = modF end
    end
    if Feeling and type(Feeling.ProjectCoherentState) == "function" then
        return Feeling.ProjectCoherentState(
            ctx.pad, ctx.gist, ctx.relationship, ctx.bond, ctx.speakerActor or ctx.actor, ctx
        ).stance
    end
    local explicit = type(ctx.stance) == "string" and string.lower(ctx.stance) or nil
    if explicit == "positive" or explicit == "neutral" or explicit == "negative" then return explicit end
    local approval = tonumber(ctx.approval) or 0
    if approval <= -15 then return "negative" end
    if approval >= 20 then return "positive" end
    return "neutral"
end

local function canonicalActorRole(role)
    local r = string.lower(Composer.Trim(role))
    if r == "merchant" or r == "merchant_trader" then return "trader" end
    if r == "caravan_guard" then return "guard" end
    return r ~= "" and r or nil
end

function Composer.SelectClause(poolID, topic, stance, ctx, salt, fallbackText)
    ctx = type(ctx) == "table" and ctx or {}
    local ce = PsychopatzCore and PsychopatzCore.ConvoEngine or nil
    local dlg = ce and ce.Dialogue or nil
    if not dlg then
        local okD, loadedD = pcall(require, "PsychopatzCore/ConvoEngine/Dialogue")
        if okD and type(loadedD) == "table" then dlg = loadedD end
    end
    if dlg and type(dlg.HasPool) == "function" and dlg.HasPool(poolID) then
        local dlgCtx = {
            actorID = ctx.actorID,
            roleID = canonicalActorRole(ctx.roleID),
            stance = stance,
            channelMedium = ctx.channelMedium or "in_person",
            signalQuality = ctx.signalQuality,
            traits = ctx.traits,
            playerTraits = ctx.playerTraits,
            knows = ctx.knows,
            familiarity = ctx.familiarity,
            trust = ctx.trust,
            approval = ctx.approval,
            socialStyle = ctx.socialStyle,
            personalitySociability = ctx.personalitySociability,
            personalityLoyalty = ctx.personalityLoyalty,
            personalityAggression = ctx.personalityAggression,
            foggy = ctx.foggy, raining = ctx.raining, snowing = ctx.snowing, cold = ctx.cold,
            isNightOrDusk = ctx.isNightOrDusk, injured = ctx.injured, tired = ctx.tired,
            alreadyDisclosed = ctx.alreadyDisclosed, refused = ctx.refused,
            hasMate = ctx.hasMate, askCount = ctx.askCount, turnIndex = ctx.turnIndex,
            envTopic = (poolID == Composer.ENV_HOOK_POOL and topic) or nil,
        }
        local text, vid = dlg.Select(poolID, dlgCtx, ctx.tokens, salt)
        if type(text) == "string" and text ~= "" then return text, vid end
    end
    return fallbackText, nil
end

function Composer.Register(id, blueprint)
    id = Composer.Trim(id)
    if id == "" or type(blueprint) ~= "table" then return false end
    BLUEPRINTS[id] = blueprint
    return true
end

function Composer.Get(id)
    return BLUEPRINTS[Composer.Trim(id)]
end

function Composer.List()
    local ids = {}
    for id in pairs(BLUEPRINTS) do ids[#ids + 1] = id end
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.sort) == "function" then util.sort(ids, PC_Util.compareAsc)
    else PC_Util.sort(ids, PC_Util.compareAsc) end
    return ids
end

local function matchesWhen(when, ctx)
    if type(when) ~= "table" then return true end
    for key, expected in pairs(when) do
        local actual = ctx[key]
        if type(expected) == "table" then
            local matchedAny = false
            for i = 1, #expected do
                if actual == expected[i] then matchedAny = true; break end
            end
            if not matchedAny then return false end
        elseif actual ~= expected then
            return false
        end
    end
    return true
end

local function selectShape(blueprint, ctx)
    local shapes = blueprint.shapes
    if type(shapes) ~= "table" or #shapes == 0 then return "default" end
    for i = 1, #shapes do
        local s = shapes[i]
        if type(s) == "table" and matchesWhen(s.when, ctx) then return s.id or "default" end
    end
    return "default"
end

function Composer.NormalizeContext(rawCtx)
    local ctx = {}
    if type(rawCtx) == "table" then
        for k, v in pairs(rawCtx) do ctx[k] = v end
    end
    local eff, delta, hasForthcoming, hasGuarded =
        Disclosure.EffectiveFamiliarity(ctx.familiarity, ctx.traits)
    ctx.familiarity = tonumber(ctx.familiarity) or 0
    ctx.effectiveFamiliarity = eff
    ctx.disclosureDelta = delta
    ctx.isForthcoming = hasForthcoming
    ctx.isGuarded = hasGuarded
    ctx.stance = Composer.ResolveStance(ctx)
    ctx.channelMedium = ctx.channelMedium or "in_person"
    ctx.turnIndex = tonumber(ctx.turnIndex) or 0
    return ctx
end

function Composer.Compose(blueprintID, rawCtx, depth)
    depth = tonumber(depth) or 0
    if depth > 2 then
        return { reply = "", blueprintID = blueprintID, disclosedFacts = {}, usedClauseIDs = {} }
    end
    local blueprint = Composer.Get(blueprintID)
    if not blueprint then return nil, "blueprint_not_found" end
    local ctx = (depth == 0) and Composer.NormalizeContext(rawCtx) or rawCtx
    if type(blueprint.prepare) == "function" then ctx = blueprint.prepare(ctx) or ctx end

    local shape = selectShape(blueprint, ctx)
    local slots = (type(blueprint.slots) == "table" and (blueprint.slots[shape] or blueprint.slots.default)) or {}
    local tokens = (type(blueprint.buildTokens) == "function" and blueprint.buildTokens(ctx, shape)) or ctx.tokens or {}
    local defaultPool = (type(blueprint.resolvePool) == "function" and blueprint.resolvePool(ctx, shape)) or blueprint.pool
    local maxClauses = math.min(Composer.MAX_CLAUSES, tonumber(blueprint.maxClauses) or Composer.MAX_CLAUSES)
    local baseSeed = tostring(ctx.seed or ctx.actorID or "npc") .. ":" .. tostring(blueprintID) .. ":t" .. tostring(ctx.turnIndex)

    local clauses, usedClauseIDs, disclosedFacts = {}, {}, {}
    local envHookUsed, teammateRef, regionDisclosed = nil, nil, false

    local function appendClause(text, id, fact)
        local rendered = Composer.RenderTokens(text, tokens)
        if rendered == "" then return false end
        clauses[#clauses + 1] = rendered
        if id then usedClauseIDs[#usedClauseIDs + 1] = id end
        if fact then disclosedFacts[fact] = true end
        return true
    end

    local function evalSlot(slot, saltPrefix)
        if #clauses >= maxClauses or type(slot) ~= "table" then return false end
        if slot.requires and not ctx[slot.requires] then return false end
        if slot.when and not matchesWhen(slot.when, ctx) then return false end
        local chance = type(slot.chance) == "function" and slot.chance(ctx) or slot.chance
        if chance ~= nil and not Composer.ShouldEmit(baseSeed, saltPrefix, chance) then return false end

        if slot.ref == Composer.ENV_HOOK_POOL then
            local hookTopic = Composer.PickEnvHookTopic(ctx)
            if not hookTopic then return false end
            local text, id = Composer.SelectClause(Composer.ENV_HOOK_POOL, hookTopic, ctx.stance, ctx, baseSeed .. ":" .. saltPrefix, nil)
            if text and appendClause(text, id, nil) then envHookUsed = hookTopic; return true end
            return false
        elseif slot.ref then
            local subRes = Composer.Compose(slot.ref, ctx, depth + 1)
            if subRes and type(subRes.reply) == "string" and subRes.reply ~= "" then
                clauses[#clauses + 1] = subRes.reply
                for _, cid in ipairs(subRes.usedClauseIDs or {}) do usedClauseIDs[#usedClauseIDs + 1] = cid end
                for fk, fv in pairs(subRes.disclosedFacts or {}) do if fv then disclosedFacts[fk] = true end end
                if subRes.teammateRef then teammateRef = subRes.teammateRef end
                if subRes.regionDisclosed then regionDisclosed = true end
                return true
            end
            return false
        end

        if type(slot.oneOf) == "table" then
            local eligible = {}
            for i = 1, #slot.oneOf do
                local opt = slot.oneOf[i]
                if type(opt) == "table"
                    and (not opt.requires or ctx[opt.requires])
                    and (not opt.when or matchesWhen(opt.when, ctx))
                then
                    eligible[#eligible + 1] = opt
                end
            end
            if #eligible == 0 then return false end
            local startIdx = (Composer.MixHash(Composer.Hash(baseSeed .. ":" .. saltPrefix)) % #eligible) + 1
            return evalSlot(eligible[startIdx], saltPrefix .. ":opt")
        end

        local topic = slot.topic
        if type(slot.byAskCount) == "table" then
            local count = math.max(1, math.min(#slot.byAskCount, tonumber(ctx.askCount) or 1))
            topic = slot.byAskCount[count]
        end
        local targetPool = slot.pool or defaultPool
        if not targetPool or not topic then return false end
        local text, id = Composer.SelectClause(targetPool, topic, ctx.stance, ctx, baseSeed .. ":" .. saltPrefix, slot.fallback)
        if text then
            local ok = appendClause(text, id, slot.fact)
            if ok and slot.marksRegion then regionDisclosed = true end
            if ok and slot.marksTeammate and type(ctx.teammate) == "table" then
                teammateRef = {
                    actorID = ctx.teammate.actorID,
                    name = ctx.teammate.firstName or ctx.teammate.name,
                    roleID = ctx.teammate.roleID,
                    roleLabel = ctx.teammate.roleLabel,
                }
            end
            return ok
        end
        return false
    end

    for i = 1, #slots do
        evalSlot(slots[i], "s" .. tostring(i))
        if #clauses >= maxClauses then break end
    end

    local reply = Composer.JoinClauses(clauses)
    if reply == "" and blueprint.fallback then
        reply = Composer.EnsureSentence(Composer.RenderTokens(blueprint.fallback, tokens))
    end

    local result = {
        reply = reply, blueprintID = blueprintID, shape = shape,
        stance = ctx.stance, poolID = defaultPool,
        disclosedFacts = disclosedFacts, teammateRef = teammateRef,
        regionDisclosed = regionDisclosed, envHookUsed = envHookUsed,
        usedClauseIDs = usedClauseIDs, effectiveFamiliarity = ctx.effectiveFamiliarity,
    }
    if type(blueprint.finalize) == "function" then
        result = blueprint.finalize(result, ctx) or result
    end
    return result
end

return Composer
