-- Reactive Event Trigger Index (PsychopatzCore).
-- Zero-polling O(1) router connecting dirty-only Core signals (EntityWealth
-- pressure transitions, VanillaEventObserver, SettlementOps raid outcomes,
-- DT market_stress, and trade deliveries) directly to LifecycleEngine.
-- Kahlua2-safe Lua 5.1.

local ScopedWorldEvents = require "PsychopatzCore/WorldEvents/PsychopatzScopedWorldEvents"
local EntityWealth = require "PsychopatzCore/World/SurvivorWorld/PsychopatzEntityWealth"
local Archetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"
local Evaluator = require "PsychopatzCore/WorldEvents/PsychopatzEventConditionEvaluator"
local Lifecycle = require "PsychopatzCore/WorldEvents/PsychopatzEventLifecycleEngine"
local Bridge = require "PsychopatzCore/WorldEvents/PsychopatzEventConsequenceBridge"

PsychopatzCore = PsychopatzCore or {}
local TriggerIndex = rawget(PsychopatzCore, "EventTriggerIndex") or {}
PsychopatzCore.EventTriggerIndex = TriggerIndex

TriggerIndex.VERSION = 1
local _hooked = false
local _signalsProcessed = 0

local function toSet(arr)
    local out = {}
    for i = 1, #(arr or {}) do out[arr[i]] = true end
    return out
end

local function callReg(reg, method, ...)
    local fn = reg and reg[method]
    if type(fn) ~= "function" then return nil end
    if reg == ScopedWorldEvents then return fn(...) end
    return fn(reg, ...)
end

-- Routes a reactive signal ("pressure", "vanilla", "outcome", "market_stress")
-- to ONLY the archetypes pre-indexed on `kind:key` (O(1) lookup).
function TriggerIndex.EvaluateSignal(kind, key, ctx, opts)
    opts = type(opts) == "table" and opts or {}
    ctx = type(ctx) == "table" and ctx or {}
    _signalsProcessed = _signalsProcessed + 1

    local subIDs = Archetypes.GetTriggerSubscribers(kind, key)
    if #subIDs == 0 then return {} end

    local started = {}
    for i = 1, #subIDs do
        local def = Archetypes.Get(subIDs[i])
        if def then
            local matchedTrigger = nil
            for ti = 1, #(def.triggers or {}) do
                local tr = def.triggers[ti]
                if tr.kind == kind and tostring(tr.key) == tostring(key) then
                    if not tr.conditions or Evaluator.Evaluate(tr.conditions, ctx) then
                        matchedTrigger = tr
                        break
                    end
                end
            end
            if matchedTrigger then
                local scope = tostring(ctx.scope or matchedTrigger.scope or def.allowedScopes[1] or "settlement")
                local scopeID = tostring(ctx.scopeID or (scope == "global" and "global" or ""))
                local ev = Lifecycle.Start(def.id, {
                    scope = scope,
                    scopeID = scopeID,
                    entity = ctx.entity,
                    scopeLabel = ctx.scopeLabel,
                    x = ctx.x, y = ctx.y, z = ctx.z,
                }, {
                    nowHours = opts.nowHours or ctx.nowHours or 0,
                    originKind = tostring(opts.originKind or kind),
                    rootEventID = opts.rootEventID,
                    chainDepth = opts.chainDepth,
                    registry = opts.registry,
                    frequencyLevel = opts.frequencyLevel,
                })
                if ev then started[#started + 1] = ev end
            end
        end
    end
    return started
end

-- Auto-resolves active events whose `clearWhenPressureAbsent` tags have all cleared.
function TriggerIndex.CheckPressureCleared(scopeID, nextTagsSet, opts)
    opts = type(opts) == "table" and opts or {}
    local reg = opts.registry or ScopedWorldEvents
    local active = callReg(reg, "QueryActive", { scope = "settlement", scopeID = tostring(scopeID or ""), includeGlobal = false }, opts.nowHours) or {}
    local resolved = 0
    for i = 1, #active do
        local ev = active[i]
        local meta = type(ev.metadata) == "table" and ev.metadata or nil
        local def = meta and Archetypes.Get(meta.archetypeID or ev.eventType) or nil
        local clearTags = def and type(def.resolution) == "table" and def.resolution.clearWhenPressureAbsent or nil
        if type(clearTags) == "table" and #clearTags > 0 then
            local allAbsent = true
            for t = 1, #clearTags do
                if nextTagsSet[clearTags[t]] == true then allAbsent = false; break end
            end
            if allAbsent then
                Lifecycle.Resolve(ev.eventID, "resolved_success", {
                    nowHours = opts.nowHours, registry = reg, entity = opts.entity,
                })
                resolved = resolved + 1
            end
        end
    end
    return resolved
end

-- Unified delivery hook for DT trade and PH scavenger/caravan drops:
-- advances any active event on `scopeID` waiting on `deliver:<bucket>`.
function TriggerIndex.RecordDelivery(scopeID, bucket, units, actorInfo, opts)
    opts = type(opts) == "table" and opts or {}
    local amt = math.max(0, tonumber(units) or 0)
    if not scopeID or scopeID == "" or not bucket or amt <= 0 then return 0 end
    local reg = opts.registry or ScopedWorldEvents
    local metric = "deliver:" .. string.lower(tostring(bucket))
    local active = callReg(reg, "QueryActive", { settlementID = tostring(scopeID), includeGlobal = false }, opts.nowHours) or {}
    local updated = 0
    for i = 1, #active do
        local ev = active[i]
        local meta = type(ev.metadata) == "table" and ev.metadata or nil
        local def = meta and Archetypes.Get(meta.archetypeID or ev.eventType) or nil
        local goals = def and type(def.resolution) == "table" and def.resolution.progressGoals or nil
        if type(goals) == "table" then
            for g = 1, #goals do
                if tostring(goals[g].metric) == metric then
                    Lifecycle.RecordProgress(ev.eventID, metric, amt, actorInfo, opts)
                    updated = updated + 1
                    break
                end
            end
        end
    end
    return updated
end

function TriggerIndex.InstallHooks()
    if _hooked then return true end
    _hooked = true
    if EntityWealth and type(EntityWealth.OnPressureChanged) == "function" then
        EntityWealth.OnPressureChanged(function(kind, id, prevTags, nextTags, snapshot)
            if kind ~= "community" or not id or id == "" then return end
            local prevSet, nextSet = toSet(prevTags), toSet(nextTags)
            local nowH = 0
            local sig = PsychopatzCore and PsychopatzCore.EngineSignals or nil
            if sig and type(sig.GetWorldAgeHours) == "function" then
                nowH = tonumber(sig.GetWorldAgeHours()) or 0
            end
            local ctx = {
                scope = "settlement", scopeID = id, nowHours = nowH,
                pressureTags = nextSet,
                wealthBand = snapshot and snapshot.band or nil,
                wealthPoints = snapshot and snapshot.totalWP or nil,
            }
            for tag in pairs(nextSet) do
                if not prevSet[tag] then
                    TriggerIndex.EvaluateSignal("pressure", tag, ctx, { nowHours = nowH, originKind = "settlement_pressure" })
                end
            end
            TriggerIndex.CheckPressureCleared(id, nextSet, { nowHours = nowH })
        end, { id = "core.event_trigger_index.wealth_pressure" })
    end
    if ScopedWorldEvents and type(ScopedWorldEvents.OnEventRegistered) == "function" then
        ScopedWorldEvents.OnEventRegistered(function(ev)
            if type(ev) ~= "table" or ev.source == Lifecycle.SOURCE then return end
            if type(ev.metadata) == "table" and ev.metadata.archetypeID then return end
            local nowH = tonumber(ev.startsAt) or 0
            local ctx = {
                scope = ev.scope, scopeID = ev.scopeID, nowHours = nowH,
                season = type(ev.metadata) == "table" and ev.metadata.season or nil,
            }
            TriggerIndex.EvaluateSignal("vanilla", tostring(ev.eventType or ""), ctx, {
                nowHours = nowH, originKind = "vanilla_shock", rootEventID = ev.eventID,
            })
        end, "core.event_trigger_index.vanilla_events")
    end
    return true
end

function TriggerIndex.GetStats()
    return { signalsProcessed = _signalsProcessed, hooked = _hooked }
end

function TriggerIndex.ResetCache()
    _signalsProcessed = 0
end

Bridge.RegisterResetCallback("trigger_index", TriggerIndex.ResetCache)
TriggerIndex.InstallHooks()

return TriggerIndex
