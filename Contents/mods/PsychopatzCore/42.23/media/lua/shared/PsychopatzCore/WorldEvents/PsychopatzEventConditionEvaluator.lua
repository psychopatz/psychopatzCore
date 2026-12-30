-- Stateless, extensible condition predicate DSL for Unified World Events.
-- Reused identically by triggers, stage transitions, and resolution checks.
-- Zero allocations on evaluation, Kahlua2-safe Lua 5.1.

local ResourceUpkeep = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldResourceUpkeep"
local SettlementOps = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldSettlementOps"
local WorldBinding = require "PsychopatzCore/WorldEvents/PsychopatzEventWorldBinding"

PsychopatzCore = PsychopatzCore or {}
local Evaluator = rawget(PsychopatzCore, "EventConditionEvaluator") or {}
PsychopatzCore.EventConditionEvaluator = Evaluator

Evaluator.VERSION = 1

local BAND_ORDER = {
    destitute = 1, modest = 2, established = 3, prosperous = 4, opulent = 5,
}

local _predicates = {}

local function compareOp(lhs, op, rhs)
    if lhs == nil or rhs == nil then return false end
    if op == "<" then return lhs < rhs end
    if op == "<=" then return lhs <= rhs end
    if op == ">" then return lhs > rhs end
    if op == ">=" then return lhs >= rhs end
    if op == "==" then return lhs == rhs end
    if op == "~=" then return lhs ~= rhs end
    return false
end

local function listContains(list, needle)
    if type(list) ~= "table" then return false end
    local target = string.lower(tostring(needle or ""))
    for i = 1, #list do
        if string.lower(tostring(list[i] or "")) == target then return true end
    end
    return false
end

_predicates.pressure_tag = function(c, ctx)
    local tags = type(ctx.pressureTags) == "table" and ctx.pressureTags or {}
    local tag = tostring(c.tag or "")
    local has = tags[tag] == true
    if not has and #tags > 0 then has = listContains(tags, tag) end
    local want = c.present ~= false
    return has == want
end

_predicates.resource_ratio = function(c, ctx)
    local bucket = tostring(c.bucket or c.resource or "")
    local ratios = type(ctx.resourceRatios) == "table" and ctx.resourceRatios or nil
    local val = ratios and tonumber(ratios[bucket]) or nil
    if val == nil and type(ctx.entity) == "table" and type(ctx.entity.resources) == "table" then
        local cur = tonumber(ctx.entity.resources[bucket])
        local cap = ResourceUpkeep.GetCap(bucket, ctx.entity.population or 4)
        if cur ~= nil and cap > 0 then val = cur / cap end
    end
    if val == nil then return false end
    return compareOp(val, tostring(c.op or "<"), tonumber(c.value))
end

_predicates.wealth_band = function(c, ctx)
    local band = string.lower(tostring(ctx.wealthBand or ""))
    local rank = BAND_ORDER[band]
    if not rank then return false end
    if type(c.anyOf) == "table" then return listContains(c.anyOf, band) end
    if type(c.inList) == "table" then return listContains(c.inList, band) end
    if c.min then
        local minR = BAND_ORDER[string.lower(tostring(c.min))] or 1
        if rank < minR then return false end
    end
    if c.max then
        local maxR = BAND_ORDER[string.lower(tostring(c.max))] or 5
        if rank > maxR then return false end
    end
    local eqVal = c.equals or c.eq
    if eqVal then
        local eqR = BAND_ORDER[string.lower(tostring(eqVal))]
        if rank ~= eqR then return false end
    end
    return true
end

_predicates.roster_has = function(c, ctx)
    local pool = type(ctx.rosterPool) == "table" and ctx.rosterPool or nil
    local byArch = pool and type(pool.byArchetype) == "table" and pool.byArchetype or nil
    local entry = byArch and byArch[string.lower(tostring(c.archetype or ""))] or nil
    local minRank = math.max(1, math.floor(tonumber(c.minRank) or 1))
    local has = entry ~= nil and (tonumber(entry.rank) or 1) >= minRank
    local want = c.present ~= false
    return has == want
end

_predicates.world_age = function(c, ctx)
    local hours = tonumber(ctx.worldAgeHours) or tonumber(ctx.nowHours)
    local days = tonumber(ctx.worldAgeDays)
    if days == nil and hours ~= nil then days = hours / 24.0 end
    if hours == nil and days ~= nil then hours = days * 24.0 end
    days, hours = days or 0, hours or 0
    if c.minDays ~= nil and days < tonumber(c.minDays) then return false end
    if c.maxDays ~= nil and days > tonumber(c.maxDays) then return false end
    if c.minHours ~= nil and hours < tonumber(c.minHours) then return false end
    if c.maxHours ~= nil and hours > tonumber(c.maxHours) then return false end
    return true
end

_predicates.season = function(c, ctx)
    local current = tostring(ctx.season or "")
    if current == "" then return false end
    local list = type(c.anyOf) == "table" and c.anyOf or (type(c.inList) == "table" and c.inList or nil)
    if list then return listContains(list, current) end
    local eqVal = c.equals or c.eq
    if eqVal then return string.lower(current) == string.lower(tostring(eqVal)) end
    return false
end

_predicates.utility = function(c, ctx)
    local util = type(ctx.utilities) == "table" and ctx.utilities or nil
    if not util then return false end
    local dom = tostring(c.domain or "")
    local state = (dom == "water") and util.waterOn or ((dom == "power") and util.powerOn or nil)
    if state == nil then return false end
    return state == (c.on == true)
end

_predicates.active_event = function(c, ctx)
    local active = type(ctx.activeEventTypes) == "table" and ctx.activeEventTypes or {}
    local has = active[tostring(c.eventType or "")] == true
    local want = c.present ~= false
    return has == want
end

_predicates.scope_kind = function(c, ctx)
    local s = tostring(ctx.scope or "")
    if type(c.anyOf) == "table" then return listContains(c.anyOf, s) end
    if c.equals then return s == tostring(c.equals) end
    return false
end

_predicates.is_player_base = function(c, ctx)
    local isPB = ctx.isPlayerBase
    if isPB == nil and type(ctx.entity) == "table" then
        isPB = SettlementOps.IsPlayerOwned(ctx.entity)
    end
    local want = (c.equals == nil) and true or (c.equals == true)
    return (isPB == true) == want
end

_predicates.nearby_hostile_group = function(c, ctx)
    local cand = WorldBinding.FindCandidate({
        kind = "hostile_group",
        maxDistance = tonumber(c.maxDistance) or 550,
        minLivingMembers = tonumber(c.minLivingMembers) or 2,
    }, { scope = ctx.scope, scopeID = ctx.scopeID, entity = ctx.entity, x = ctx.x, y = ctx.y }, {
        world = ctx.world, actorsRegistry = ctx.actorsRegistry,
    })
    local want = c.present ~= false
    return (cand ~= nil) == want
end

_predicates.nearby_caravan_group = function(c, ctx)
    local cand = WorldBinding.FindCandidate({
        kind = "caravan_group",
        maxDistance = tonumber(c.maxDistance) or 550,
        minLivingMembers = tonumber(c.minLivingMembers) or 1,
    }, { scope = ctx.scope, scopeID = ctx.scopeID, entity = ctx.entity, x = ctx.x, y = ctx.y }, {
        world = ctx.world, actorsRegistry = ctx.actorsRegistry,
    })
    local want = c.present ~= false
    return (cand ~= nil) == want
end

function Evaluator.HasPredicate(kind)
    return type(_predicates[tostring(kind or "")]) == "function"
end

function Evaluator.RegisterPredicate(kind, fn)
    if type(kind) ~= "string" or kind == "" or type(fn) ~= "function" then
        return false, "invalid_predicate"
    end
    _predicates[kind] = fn
    return true
end

function Evaluator.Explain(cond, ctx, trace)
    trace = type(trace) == "table" and trace or {}
    if cond == nil then return true, trace end
    if type(cond) ~= "table" then
        trace[#trace + 1] = { ok = false, label = "invalid_condition" }
        return false, trace
    end
    local kind = tostring(cond.kind or cond.type or "")
    local allList = type(cond.all) == "table" and cond.all or (kind == "all" and type(cond.rules) == "table" and cond.rules or nil)
    if allList then
        local allOk = true
        for i = 1, #allList do
            if not Evaluator.Explain(allList[i], ctx, trace) then allOk = false end
        end
        return allOk, trace
    end
    local anyList = type(cond.any) == "table" and cond.any or (kind == "any" and type(cond.rules) == "table" and cond.rules or nil)
    if anyList then
        local anyOk = (#anyList == 0)
        for i = 1, #anyList do
            if Evaluator.Explain(anyList[i], ctx, trace) then anyOk = true end
        end
        return anyOk, trace
    end
    local neg = type(cond["not"]) == "table" and cond["not"]
        or (type(cond.negate) == "table" and cond.negate)
        or (kind == "not" and type(cond.rule) == "table" and cond.rule) or nil
    if neg then
        local innerOk = Evaluator.Evaluate(neg, ctx)
        local ok = not innerOk
        trace[#trace + 1] = { ok = ok, label = "not(" .. tostring(neg.kind or neg.type or "rule") .. ")" }
        return ok, trace
    end
    local ok = Evaluator.Evaluate(cond, ctx)
    trace[#trace + 1] = { ok = ok, label = kind ~= "" and kind or "unknown" }
    return ok, trace
end

function Evaluator.Evaluate(cond, ctx)
    if cond == nil then return true end
    if type(cond) ~= "table" then return false end
    ctx = type(ctx) == "table" and ctx or {}

    local kind = tostring(cond.kind or cond.type or "")
    local allList = type(cond.all) == "table" and cond.all or (kind == "all" and type(cond.rules) == "table" and cond.rules or nil)
    if allList then
        for i = 1, #allList do
            if not Evaluator.Evaluate(allList[i], ctx) then return false end
        end
        return true
    end
    local anyList = type(cond.any) == "table" and cond.any or (kind == "any" and type(cond.rules) == "table" and cond.rules or nil)
    if anyList then
        for i = 1, #anyList do
            if Evaluator.Evaluate(anyList[i], ctx) then return true end
        end
        return #anyList == 0
    end
    local neg = type(cond["not"]) == "table" and cond["not"]
        or (type(cond.negate) == "table" and cond.negate)
        or (kind == "not" and type(cond.rule) == "table" and cond.rule) or nil
    if neg then return not Evaluator.Evaluate(neg, ctx) end

    local fn = _predicates[kind]
    if type(fn) ~= "function" then return false end
    return fn(cond, ctx) == true
end

return Evaluator
