-- Shared Event Budget Scheduler & Deterministic Storyteller (PsychopatzCore).
-- Enforces global/per-scope active caps, symmetric mutual exclusion, cooldowns,
-- player-base immunity, PsychopatzCore.WorldEventFrequency pacing, and bounded
-- hourly round-robin storyteller rolls (<= 2 scopes/hour). Kahlua2-safe Lua 5.1.

local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local ScopedWorldEvents = require "PsychopatzCore/WorldEvents/PsychopatzScopedWorldEvents"
local Archetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"
local Evaluator = require "PsychopatzCore/WorldEvents/PsychopatzEventConditionEvaluator"
local WorldBinding = require "PsychopatzCore/WorldEvents/PsychopatzEventWorldBinding"
local SettlementOps = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldSettlementOps"

PsychopatzCore = PsychopatzCore or {}
local Scheduler = rawget(PsychopatzCore, "EventBudgetScheduler") or {}
PsychopatzCore.EventBudgetScheduler = Scheduler

Scheduler.VERSION = 1
Scheduler.BUCKET_HOURS = 24
Scheduler.DEFAULT_SCOPES_PER_HOUR = 2

Scheduler.FREQUENCY_PROFILES = {
    [1] = { id = "off",      label = "Off",      enabled = false, cooldownMult = 2.0,  quietChancePct = 100, maxPerSettlement = 0, maxPerRegion = 0, maxGlobal = 0  },
    [2] = { id = "quiet",    label = "Quiet",    enabled = true,  cooldownMult = 1.6,  quietChancePct = 45,  maxPerSettlement = 1, maxPerRegion = 2, maxGlobal = 12 },
    [3] = { id = "standard", label = "Standard", enabled = true,  cooldownMult = 1.0,  quietChancePct = 25,  maxPerSettlement = 2, maxPerRegion = 3, maxGlobal = 20 },
    [4] = { id = "dynamic",  label = "Dynamic",  enabled = true,  cooldownMult = 0.7,  quietChancePct = 15,  maxPerSettlement = 2, maxPerRegion = 4, maxGlobal = 26 },
    [5] = { id = "chaotic",  label = "Chaotic",  enabled = true,  cooldownMult = 0.45, quietChancePct = 5,   maxPerSettlement = 3, maxPerRegion = 5, maxGlobal = 32 },
}

local _cursor = 0
local _lastBucketByScope = {}
local _cooldownByKey = {}

function Scheduler.RecordEnded(eventType, scope, scopeID, endedAt)
    if not eventType or not scope then return end
    local key = tostring(eventType) .. ":" .. tostring(scope) .. ":" .. tostring(scopeID or "global")
    local prev = tonumber(_cooldownByKey[key])
    local at = tonumber(endedAt) or 0
    if not prev or at > prev then _cooldownByKey[key] = at end
end

local function callReg(reg, method, ...)
    local fn = reg and reg[method]
    if type(fn) ~= "function" then return nil end
    if reg == ScopedWorldEvents then return fn(...) end
    return fn(reg, ...)
end

local function mixSeed(seed)
    local h = (Util.hash(tostring(seed or "event_roll")) % 2147483646) + 1
    h = (h * 48271) % 2147483647
    h = (h * 48271) % 2147483647
    return h
end

function Scheduler.GetFrequencyLevel()
    local sv = rawget(_G, "SandboxVars")
    local raw = type(sv) == "table" and type(sv.PsychopatzCore) == "table"
        and tonumber(sv.PsychopatzCore.WorldEventFrequency) or nil
    if not raw or raw ~= raw then return 3 end
    return math.max(1, math.min(5, math.floor(raw)))
end

function Scheduler.GetFrequencyProfile(levelOverride)
    local lvl = levelOverride ~= nil
        and math.max(1, math.min(5, math.floor(tonumber(levelOverride) or 3)))
        or Scheduler.GetFrequencyLevel()
    return Scheduler.FREQUENCY_PROFILES[lvl] or Scheduler.FREQUENCY_PROFILES[3]
end

local function scopeAllowed(def, scope)
    if scope == "global" and def.allowGlobal ~= true then return false end
    for i = 1, #(def.allowedScopes or {}) do
        if def.allowedScopes[i] == scope then return true end
    end
    return false
end

local function isMutuallyExclusive(def, activeEvents)
    local activeTypes = {}
    for i = 1, #activeEvents do
        local et = tostring(activeEvents[i].eventType or "")
        if et ~= "" then activeTypes[et] = true end
    end
    if activeTypes[def.id] then return true end
    for i = 1, #(def.mutuallyExclusiveWith or {}) do
        if activeTypes[tostring(def.mutuallyExclusiveWith[i])] then return true end
    end
    for activeType in pairs(activeTypes) do
        local other = Archetypes.Get(activeType)
        if other and type(other.mutuallyExclusiveWith) == "table" then
            for i = 1, #other.mutuallyExclusiveWith do
                if tostring(other.mutuallyExclusiveWith[i]) == def.id then return true end
            end
        end
    end
    return false
end

local function isOnCooldown(def, scope, scopeID, nowHours, cooldownMult, history)
    local cd = math.max(0, (tonumber(def.cooldownHours) or 0) * (tonumber(cooldownMult) or 1.0))
    if cd <= 0 then return false end
    local sid = tostring(scopeID or "global")
    for i = 1, #(history or {}) do
        local item = history[i]
        if item.eventType == def.id and item.scope == scope
            and tostring(item.scopeID or "global") == sid
        then
            local ended = tonumber(item.archivedAt or item.endsAt or item.startsAt) or 0
            if (nowHours - ended) < cd then return true end
        end
    end
    return false
end

function Scheduler.CanStart(archetypeOrID, target, nowHours, options)
    options = type(options) == "table" and options or {}
    local def = type(archetypeOrID) == "table" and archetypeOrID or Archetypes.Get(archetypeOrID)
    if not def then return false, "archetype_not_found" end
    target = type(target) == "table" and target or {}
    local scope = tostring(target.scope or "settlement")
    local scopeID = tostring(target.scopeID or "")
    if scope ~= "global" and scopeID == "" then return false, "scope_id_required" end
    if not scopeAllowed(def, scope) then return false, "scope_not_allowed" end

    local profile = Scheduler.GetFrequencyProfile(options.frequencyLevel)
    if not profile.enabled and options.force ~= true and def.bypassQuiet ~= true then
        return false, "events_disabled"
    end

    if target.entity and SettlementOps.IsPlayerOwned(target.entity) and def.allowPlayerBase ~= true then
        return false, "player_base_exempt"
    end

    local reg = options.registry or ScopedWorldEvents
    local allActive = options._allActive or callReg(reg, "QueryActive", {}, nowHours) or {}
    local maxGlobal = options.force == true and ScopedWorldEvents.MAX_ACTIVE_EVENTS
        or math.max(profile.maxGlobal, def.bypassQuiet and 6 or 0)
    if #allActive >= maxGlobal then return false, "global_cap_reached" end

    local activeForScope = options._scopeActive
    if not activeForScope then
        local scopeQuery = { scope = scope, scopeID = scope == "global" and nil or scopeID, includeGlobal = false }
        activeForScope = callReg(reg, "QueryActive", scopeQuery, nowHours) or {}
    end
    local scopeCap = (scope == "settlement") and profile.maxPerSettlement or profile.maxPerRegion
    if options.force ~= true and #activeForScope >= math.max(scopeCap, def.bypassQuiet and 1 or 0) then
        return false, "scope_cap_reached"
    end

    if isMutuallyExclusive(def, activeForScope) then
        return false, "mutually_exclusive_or_active"
    end

    if options.ignoreCooldown ~= true then
        local cd = math.max(0, (tonumber(def.cooldownHours) or 0) * (tonumber(profile.cooldownMult) or 1.0))
        if cd > 0 then
            if reg == ScopedWorldEvents and options._history == nil then
                local cKey = tostring(def.id) .. ":" .. tostring(scope) .. ":" .. tostring(scopeID or "global")
                local lastEnd = tonumber(_cooldownByKey[cKey])
                if lastEnd and ((tonumber(nowHours) or 0) - lastEnd) < cd then
                    return false, "on_cooldown"
                end
            else
                local history = options._history or callReg(reg, "GetHistory", 64) or {}
                if isOnCooldown(def, scope, scopeID, tonumber(nowHours) or 0, profile.cooldownMult, history) then
                    return false, "on_cooldown"
                end
            end
        end
    end

    if type(def.worldBinding) == "table" and def.worldBinding.required == true and options.force ~= true then
        local cand, bindErr = WorldBinding.FindCandidate(def.worldBinding, target, options)
        if not cand then return false, "world_binding_unavailable:" .. tostring(bindErr or "none") end
    end

    return true, "eligible"
end

function Scheduler.ExplainEligibility(archetypeOrID, target, nowHours, evalCtx, options)
    local def = type(archetypeOrID) == "table" and archetypeOrID or Archetypes.Get(archetypeOrID)
    if not def then return { eligible = false, reason = "archetype_not_found", trace = {} } end
    local ok, reason = Scheduler.CanStart(def, target, nowHours, options)
    local trace = { { ok = ok, label = "scheduler:" .. tostring(reason) } }
    local condOk = true
    for ti = 1, #(def.triggers or {}) do
        local tr = def.triggers[ti]
        if tr.kind == "storyteller" and tr.conditions then
            condOk = Evaluator.Explain(tr.conditions, evalCtx, trace)
            break
        end
    end
    return { eligible = ok and condOk, reason = ok and (condOk and "eligible" or "conditions_unmet") or reason, trace = trace }
end

function Scheduler.PickStorytellerEvent(worldSeed, scope, scopeID, nowHours, evalCtx, options)
    options = type(options) == "table" and options or {}
    local profile = Scheduler.GetFrequencyProfile(options.frequencyLevel)
    if not profile.enabled then return nil, "events_disabled" end

    local bucket = math.floor(math.max(0, tonumber(nowHours) or 0) / Scheduler.BUCKET_HOURS)
    local seedBase = tostring(worldSeed or "knox") .. ":" .. tostring(scope) .. ":"
        .. tostring(scopeID) .. ":" .. tostring(bucket)
    if options.ignoreQuiet ~= true then
        if (mixSeed(seedBase .. ":quiet") % 100) < profile.quietChancePct then
            return nil, "quiet_bucket"
        end
    end

    local reg = options.registry or ScopedWorldEvents
    local allActive = options._allActive or callReg(reg, "QueryActive", {}, nowHours) or {}
    if options.force ~= true and #allActive >= profile.maxGlobal then
        return nil, "global_cap_reached"
    end
    local scopeQuery = { scope = scope, scopeID = scope == "global" and nil or scopeID, includeGlobal = false }
    local activeForScope = callReg(reg, "QueryActive", scopeQuery, nowHours) or {}
    local scopeCap = (scope == "settlement") and profile.maxPerSettlement or profile.maxPerRegion
    if options.force ~= true and #activeForScope >= scopeCap then
        return nil, "scope_cap_reached"
    end
    local history = (options.ignoreCooldown == true or reg == ScopedWorldEvents) and nil
        or (options._history or callReg(reg, "GetHistory", 64) or {})
    local checkOpts = {
        registry = reg,
        frequencyLevel = options.frequencyLevel,
        force = options.force,
        ignoreCooldown = options.ignoreCooldown,
        _allActive = allActive,
        _scopeActive = activeForScope,
        _history = history,
    }

    local poolIDs = Archetypes.ListStorytellerCandidates()
    local eligible, totalWeight = {}, 0
    local target = { scope = scope, scopeID = scopeID, entity = evalCtx and evalCtx.entity or nil }
    for i = 1, #poolIDs do
        local def = Archetypes.Get(poolIDs[i])
        if def and (tonumber(def.weight) or 0) > 0 then
            local ok = Scheduler.CanStart(def, target, nowHours, checkOpts)
            if ok then
                local condOk = true
                for ti = 1, #(def.triggers or {}) do
                    local tr = def.triggers[ti]
                    if tr.kind == "storyteller" and tr.conditions then
                        condOk = Evaluator.Evaluate(tr.conditions, evalCtx)
                        break
                    end
                end
                if condOk then
                    local w = math.max(1, math.floor(tonumber(def.weight) or 1))
                    eligible[#eligible + 1] = { def = def, weight = w }
                    totalWeight = totalWeight + w
                end
            end
        end
    end

    if #eligible == 0 or totalWeight <= 0 then return nil, "no_eligible_event" end
    local ticket = mixSeed(seedBase .. ":pick") % totalWeight
    for i = 1, #eligible do
        ticket = ticket - eligible[i].weight
        if ticket < 0 then return eligible[i].def, "selected" end
    end
    return eligible[1].def, "selected"
end

function Scheduler.TickStoryteller(scopesList, nowHours, options)
    options = type(options) == "table" and options or {}
    if type(scopesList) ~= "table" or #scopesList == 0 then return 0, {} end
    local budget = math.max(1, math.floor(tonumber(options.budget) or Scheduler.DEFAULT_SCOPES_PER_HOUR))
    local bucket = math.floor(math.max(0, tonumber(nowHours) or 0) / Scheduler.BUCKET_HOURS)
    local started = {}
    local visited = 0
    local lifecycle = PsychopatzCore and PsychopatzCore.EventLifecycle or nil

    local reg = options.registry or ScopedWorldEvents
    local sharedHistory = (options.ignoreCooldown == true or reg == ScopedWorldEvents) and nil
        or (callReg(reg, "GetHistory", 64) or {})
    local pickOpts = {
        registry = reg,
        frequencyLevel = options.frequencyLevel,
        ignoreCooldown = options.ignoreCooldown,
        ignoreQuiet = options.ignoreQuiet,
        force = options.force,
        _history = sharedHistory,
    }

    while visited < #scopesList and visited < budget do
        _cursor = (_cursor % #scopesList) + 1
        visited = visited + 1
        local entry = scopesList[_cursor]
        if type(entry) == "table" and entry.scope and entry.scopeID then
            local scopeKey = tostring(entry.scope) .. ":" .. tostring(entry.scopeID)
            if _lastBucketByScope[scopeKey] ~= bucket then
                _lastBucketByScope[scopeKey] = bucket
                local picked = Scheduler.PickStorytellerEvent(
                    options.worldSeed, entry.scope, entry.scopeID, nowHours, entry.evalCtx, pickOpts
                )
                if picked and lifecycle and type(lifecycle.Start) == "function" then
                    local ev = lifecycle.Start(picked.id, entry, {
                        nowHours = nowHours,
                        originKind = "storyteller",
                        registry = reg,
                        frequencyLevel = options.frequencyLevel,
                        _history = sharedHistory,
                    })
                    if ev then started[#started + 1] = ev end
                end
            end
        end
    end
    return #started, started
end

function Scheduler.ResetCache()
    _cursor = 0
    _lastBucketByScope = {}
    _cooldownByKey = {}
end

return Scheduler
