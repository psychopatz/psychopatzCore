-- Dialogue_Compose: chain composition, prepared matching, and Explain.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Dialogue = PsychopatzCore.ConvoEngine.Dialogue
local Internal = Dialogue.Internal
local clearArray = Internal.ClearArray
local trim = Internal.Trim
local hashString = Internal.HashString
local mixHash = Internal.MixHash
local populateSet = Internal.PopulateSet
local rebuildPoolIndex = Internal.RebuildPoolIndex
local checkWhen = Internal.CheckWhen
local normalizeContext = Internal.NormalizeContext
local selectFromPool = Internal.SelectFromPool

local SCRATCH_TRAITS = Internal.ScratchTraits
local SCRATCH_PLAYER_TRAITS = Internal.ScratchPlayerTraits
local SCRATCH_KNOWS = Internal.ScratchKnows
local SCRATCH_CLAUSES = Internal.ScratchClauses
local SCRATCH_USED_IDS = Internal.ScratchUsedIDs

local function shouldEmit(seed, salt, chance)
    if type(chance) ~= "number" then return true end
    if chance <= 0 then return false end
    if chance >= 100 then return true end
    return (mixHash(hashString(tostring(salt) .. ":" .. tostring(seed))) % 100) < chance
end

function Dialogue.Compose(chainID, rawCtx, depth)
    depth = tonumber(depth) or 0
    if depth > Dialogue.MAX_CHAIN_DEPTH then
        return { reply = "", chainID = chainID, disclosedFacts = {}, usedClauseIDs = {} }
    end
    local chain = Dialogue._chains[trim(chainID)]
    if not chain then
        return nil, "chain_not_found"
    end

    local ctx = (depth == 0) and normalizeContext(rawCtx) or rawCtx
    if type(chain.prepare) == "function" then
        ctx = chain.prepare(ctx) or ctx
    end
    if depth == 0 then
        populateSet(ctx.traits, SCRATCH_TRAITS)
        populateSet(ctx.playerTraits, SCRATCH_PLAYER_TRAITS)
        populateSet(ctx.knows, SCRATCH_KNOWS)
    end
    local tokens = (type(chain.buildTokens) == "function" and chain.buildTokens(ctx)) or ctx.tokens
    local maxClauses = math.min(Dialogue.MAX_CLAUSES, tonumber(chain.maxClauses) or Dialogue.MAX_CLAUSES)
    local baseSeed = tostring(ctx.seed or ctx.actorID or "npc") .. ":" .. tostring(chainID) .. ":t" .. tostring(ctx.turnIndex)

    local clauses = (depth == 0) and SCRATCH_CLAUSES or {}
    local usedIDs = (depth == 0) and SCRATCH_USED_IDS or {}
    if depth == 0 then
        clearArray(clauses)
        clearArray(usedIDs)
    end
    local disclosedFacts = {}
    local emittedStepIDs = {}
    local teammateRef = nil
    local regionDisclosed = false
    local envHookUsed = nil
    local winningPerformance = nil
    local winningFeeling = nil
    local winningFeelingIntensity = nil

    local function evalStep(step, saltPrefix)
        if #clauses >= maxClauses or type(step) ~= "table" then return false end
        if step.requires and not ctx[step.requires] then return false end
        if step.after and not emittedStepIDs[step.after] then return false end
        if step.unlessEmitted and disclosedFacts[step.unlessEmitted] then return false end
        if step.when then
            local ok = checkWhen({ when = step.when }, ctx, tokens, SCRATCH_TRAITS, SCRATCH_PLAYER_TRAITS, SCRATCH_KNOWS)
            if not ok then return false end
        end
        local chance = step.chance
        if type(chance) == "function" then chance = chance(ctx) end
        if chance ~= nil and not shouldEmit(baseSeed, saltPrefix, chance) then return false end

        if type(step.ref) == "string" and step.ref ~= "" then
            local sub = Dialogue.Compose(step.ref, ctx, depth + 1)
            if sub and type(sub.reply) == "string" and sub.reply ~= "" then
                clauses[#clauses + 1] = sub.reply
                for _, cid in ipairs(sub.usedClauseIDs or {}) do usedIDs[#usedIDs + 1] = cid end
                for fk, fv in pairs(sub.disclosedFacts or {}) do
                    if fv then disclosedFacts[fk] = true end
                end
                if sub.teammateRef then teammateRef = sub.teammateRef end
                if sub.regionDisclosed then regionDisclosed = true end
                if sub.envHookUsed then envHookUsed = sub.envHookUsed end
                if not winningPerformance and sub.performance then winningPerformance = sub.performance end
                if not winningFeeling and sub.feeling then winningFeeling = sub.feeling end
                if not winningFeelingIntensity and sub.feelingIntensity then winningFeelingIntensity = sub.feelingIntensity end
                if step.id then emittedStepIDs[step.id] = true end
                return true
            end
            return false
        end

        if type(step.oneOf) == "table" then
            local elig = {}
            for i = 1, #step.oneOf do
                local opt = step.oneOf[i]
                if type(opt) == "table"
                    and (not opt.requires or ctx[opt.requires])
                    and (not opt.unlessEmitted or not disclosedFacts[opt.unlessEmitted])
                    and (not opt.when or checkWhen({ when = opt.when }, ctx, tokens, SCRATCH_TRAITS, SCRATCH_PLAYER_TRAITS, SCRATCH_KNOWS))
                then
                    elig[#elig + 1] = opt
                end
            end
            if #elig == 0 then return false end
            local idx = (mixHash(hashString(baseSeed .. ":" .. saltPrefix)) % #elig) + 1
            local ok = evalStep(elig[idx], saltPrefix .. ":opt")
            if ok and step.id then emittedStepIDs[step.id] = true end
            return ok
        end

        if type(step.pool) == "string" and step.pool ~= "" then
            local text, vid, vObj = selectFromPool(
                step.pool, ctx, tokens, baseSeed .. ":" .. saltPrefix,
                SCRATCH_TRAITS, SCRATCH_PLAYER_TRAITS, SCRATCH_KNOWS
            )
            if text and text ~= "" then
                clauses[#clauses + 1] = text
                if vid then usedIDs[#usedIDs + 1] = vid end
                if vObj then
                    if not winningPerformance and vObj.performance then
                        winningPerformance = vObj.performance
                    end
                    if not winningFeeling then
                        winningFeeling = (vObj.performance and vObj.performance.feeling) or vObj.inferredFeeling
                    end
                    if not winningFeelingIntensity then
                        winningFeelingIntensity = (vObj.performance and vObj.performance.feelingIntensity) or vObj.inferredFeelingIntensity
                    end
                end
                if vObj and vObj.facts then
                    for fi = 1, #vObj.facts do disclosedFacts[vObj.facts[fi]] = true end
                end
                if step.facts then
                    for fi = 1, #step.facts do disclosedFacts[step.facts[fi]] = true end
                end
                if step.marksRegion then regionDisclosed = true end
                if step.marksEnvHook then envHookUsed = ctx.envTopic end
                if step.marksTeammate and type(ctx.teammate) == "table" then
                    teammateRef = {
                        actorID = ctx.teammate.actorID,
                        name = ctx.teammate.firstName or ctx.teammate.name,
                        roleID = ctx.teammate.roleID,
                        roleLabel = ctx.teammate.roleLabel,
                    }
                end
                if step.id then emittedStepIDs[step.id] = true end
                return true
            end
        end
        return false
    end

    local steps = chain.steps or {}
    for i = 1, #steps do
        evalStep(steps[i], "s" .. tostring(i))
        if #clauses >= maxClauses then break end
    end

    local reply = Dialogue.JoinClauses(clauses)
    local outIDs = {}
    for i = 1, #usedIDs do outIDs[i] = usedIDs[i] end

    return {
        reply = reply,
        chainID = chainID,
        stance = ctx.stance,
        disclosedFacts = disclosedFacts,
        usedClauseIDs = outIDs,
        teammateRef = teammateRef,
        regionDisclosed = regionDisclosed,
        envHookUsed = envHookUsed,
        effectiveFamiliarity = ctx.effectiveFamiliarity,
        performance = winningPerformance,
        feeling = winningFeeling or ctx.feeling,
        feelingIntensity = winningFeelingIntensity or ctx.feelingIntensity,
    }
end

function Dialogue.PrepareContext(rawCtx, tokens)
    local ctx = normalizeContext(rawCtx)
    local traitSet, playerTraitSet, knowsSet = {}, {}, {}
    populateSet(ctx.traits, traitSet)
    populateSet(ctx.playerTraits, playerTraitSet)
    populateSet(ctx.knows, knowsSet)
    return {
        ctx = ctx,
        tokens = tokens or ctx.tokens,
        traitSet = traitSet,
        playerTraitSet = playerTraitSet,
        knowsSet = knowsSet,
    }
end

function Dialogue.MatchesPrepared(when, prepared, tokensOverride)
    if type(when) ~= "table" then return true, nil end
    if type(prepared) ~= "table" or type(prepared.ctx) ~= "table" then
        return Dialogue.MatchesWhen(when, prepared, tokensOverride)
    end
    return checkWhen(
        { when = when },
        prepared.ctx,
        tokensOverride or prepared.tokens,
        prepared.traitSet,
        prepared.playerTraitSet,
        prepared.knowsSet
    )
end

function Dialogue.MatchesWhen(when, rawCtx, tokens)
    if type(when) ~= "table" then return true, nil end
    local ctx = normalizeContext(rawCtx)
    populateSet(ctx.traits, SCRATCH_TRAITS)
    populateSet(ctx.playerTraits, SCRATCH_PLAYER_TRAITS)
    populateSet(ctx.knows, SCRATCH_KNOWS)
    local useTokens = tokens or ctx.tokens
    return checkWhen({ when = when }, ctx, useTokens, SCRATCH_TRAITS, SCRATCH_PLAYER_TRAITS, SCRATCH_KNOWS)
end

function Dialogue.Explain(poolID, rawCtx, tokens)
    local pool = Dialogue._pools[trim(poolID)]
    if not pool then return { poolID = poolID, error = "pool_not_found" } end
    if pool.dirty then rebuildPoolIndex(pool) end
    local ctx = normalizeContext(rawCtx)
    local tSet, ptSet, kSet = {}, {}, {}
    populateSet(ctx.traits, tSet)
    populateSet(ctx.playerTraits, ptSet)
    populateSet(ctx.knows, kSet)
    local useTokens = tokens or ctx.tokens

    local matched, rejected = {}, {}
    for i = 1, #pool.sortedAll do
        local v = pool.sortedAll[i]
        local ok, reason = checkWhen(v, ctx, useTokens, tSet, ptSet, kSet)
        if ok then
            matched[#matched + 1] = {
                id = v.id,
                tier = v.tier,
                autoScore = v.autoScore,
                weight = v.weight,
                lineCount = #v.lines,
            }
        else
            rejected[#rejected + 1] = {
                id = v.id,
                tier = v.tier,
                autoScore = v.autoScore,
                reason = reason,
            }
        end
    end
    return {
        poolID = poolID,
        stance = ctx.stance,
        effectiveFamiliarity = ctx.effectiveFamiliarity,
        matched = matched,
        rejected = rejected,
    }
end
