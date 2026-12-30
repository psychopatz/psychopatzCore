-- Unified World Event Lifecycle Engine (PsychopatzCore).
-- Manages Start, RecordProgress, multi-stage AdvanceStage, Resolve, escalation &
-- follow-up chains, resourceShocks, optional spatial mirroring to SurvivorWorld.Events
-- + MapEventTypes, and rootEventID loop guards over ScopedWorldEvents.
-- Kahlua2-safe Lua 5.1.

local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local EventBus = require "PsychopatzCore/Events/PC_EventBus"
local ScopedWorldEvents = require "PsychopatzCore/WorldEvents/PsychopatzScopedWorldEvents"
local Archetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"
local Scheduler = require "PsychopatzCore/WorldEvents/PsychopatzEventBudgetScheduler"
local Bridge = require "PsychopatzCore/WorldEvents/PsychopatzEventConsequenceBridge"
local SpatialEvents = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldEvents"

PsychopatzCore = PsychopatzCore or {}
local Lifecycle = rawget(PsychopatzCore, "EventLifecycle") or {}
PsychopatzCore.EventLifecycle = Lifecycle

Lifecycle.VERSION = 1
Lifecycle.SOURCE = "core-world-event"
Lifecycle.MAX_CHAIN_DEPTH = 2

local _serial = 0
local _rootSeen = {}
local _stats = { started = 0, resolved = 0, expired = 0, escalated = 0, stageAdvanced = 0 }

local function regFor(opts)
    return (type(opts) == "table" and opts.registry) or ScopedWorldEvents
end

local function callReg(reg, method, ...)
    local fn = reg and reg[method]
    if type(fn) ~= "function" then return nil end
    if reg == ScopedWorldEvents then return fn(...) end
    return fn(reg, ...)
end

local function resolveEntity(scope, scopeID, target)
    if type(target) == "table" and type(target.entity) == "table" then return target.entity end
    if scope ~= "settlement" or not scopeID then return nil end
    local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
    local world = sw and type(sw.GetRuntimeRegistry) == "function" and sw.GetRuntimeRegistry() or nil
    return (world and type(world.GetCommunity) == "function") and world:GetCommunity(scopeID) or nil
end

local function stageSpecFor(def, stageIndex)
    if type(def.stages) == "table" and #def.stages > 0 then
        local idx = math.max(1, math.min(#def.stages, math.floor(tonumber(stageIndex) or 1)))
        local st = def.stages[idx]
        return {
            index = idx, maxStages = #def.stages,
            label = tostring(st.label or ("Stage " .. tostring(idx))),
            durationHours = math.max(1, tonumber(st.durationHours) or def.durationHours or 24),
            effects = type(st.effects) == "table" and st.effects or def.effects or {},
            resourceShocks = type(st.resourceShocks) == "table" and st.resourceShocks or nil,
        }
    end
    return {
        index = 1, maxStages = 1, label = tostring(def.label or def.id),
        durationHours = math.max(1, tonumber(def.durationHours) or 48),
        effects = type(def.effects) == "table" and def.effects or {},
        resourceShocks = type(def.resourceShocks) == "table" and def.resourceShocks or nil,
    }
end

local function totalDurationHours(def)
    if type(def.stages) == "table" and #def.stages > 0 then
        local sum = 0
        for i = 1, #def.stages do sum = sum + math.max(1, tonumber(def.stages[i].durationHours) or 24) end
        return sum
    end
    return math.max(1, tonumber(def.durationHours) or 48)
end

local function mirrorSpatialStart(ev, def, target, nowHours)
    if type(def.spatial) ~= "table" then return nil end
    local x = tonumber(target.x or (target.entity and target.entity.home and target.entity.home.x))
    local y = tonumber(target.y or (target.entity and target.entity.home and target.entity.home.y))
    if x == nil or y == nil then return nil end
    local spID = "we_sp:" .. tostring(ev.eventID)
    local pres = Archetypes.ResolvePresentation(def, { scopeLabel = tostring(target.scopeLabel or ev.scopeID) })
    SpatialEvents.Publish({
        id = spID,
        kind = tostring(def.spatial.materializerKind or string.upper(def.id)),
        ownerMod = def.sourceMod or "PsychopatzCore",
        x = x, y = y, z = tonumber(target.z) or 0,
        radius = tonumber(def.spatial.radius) or 55,
        severity = def.severity or 0.5,
        ttlHours = math.max(1, (tonumber(ev.endsAt) or (nowHours + 24)) - nowHours),
        summary = pres.headline,
        tags = { world_event = true, [def.id] = true, map_event_type = def.spatial.mapEventType },
        payload = {
            scopedEventID = ev.eventID,
            archetypeID = def.id,
            mapEventType = def.spatial.mapEventType,
        },
    }, nowHours)
    return spID
end

function Lifecycle.Start(archetypeID, target, opts)
    opts = type(opts) == "table" and opts or {}
    local def = Archetypes.Get(archetypeID)
    if not def then return nil, "archetype_not_found" end
    target = type(target) == "table" and target or {}
    local nowHours = tonumber(opts.nowHours) or 0
    local scope = tostring(target.scope or def.allowedScopes[1] or "settlement")
    local scopeID = tostring(target.scopeID or (scope == "global" and "global" or ""))

    -- Strict chain depth & lineage loop guard (prevents micro<->macro echo loops)
    local chainDepth = math.max(0, math.floor(tonumber(opts.chainDepth) or 0))
    if chainDepth > Lifecycle.MAX_CHAIN_DEPTH then return nil, "chain_depth_exceeded" end
    local rootID = opts.rootEventID and tostring(opts.rootEventID) or nil
    if rootID and _rootSeen[rootID .. ":" .. def.id .. ":" .. scopeID] then
        return nil, "loop_guard_blocked"
    end

    local entity = resolveEntity(scope, scopeID, target)
    local schedTarget = { scope = scope, scopeID = scopeID, entity = entity }
    local okSched, schedReason = Scheduler.CanStart(def, schedTarget, nowHours, opts)
    if not okSched then return nil, schedReason end

    _serial = _serial + 1
    local eventID = tostring(opts.eventID or ("we:" .. def.id .. ":" .. scopeID .. ":" .. tostring(_serial)))
    local effectiveRoot = rootID or eventID
    _rootSeen[effectiveRoot .. ":" .. def.id .. ":" .. scopeID] = true

    local stage = stageSpecFor(def, 1)
    local endsAt = nowHours + totalDurationHours(def)
    local stageEndsAt = nowHours + stage.durationHours
    local scopeLabel = tostring(target.scopeLabel or (entity and entity.name) or scopeID)

    local evSpec = {
        eventID = eventID,
        eventType = def.id,
        source = opts.source or Lifecycle.SOURCE,
        scope = scope,
        scopeID = scopeID,
        startsAt = nowHours,
        endsAt = endsAt,
        severity = def.severity,
        semanticTags = def.semanticTags,
        effects = stage.effects,
        metadata = {
            archetypeID = def.id,
            category = def.category,
            stage = stage.index,
            maxStages = stage.maxStages,
            stageLabel = stage.label,
            stageEndsAt = stageEndsAt,
            originKind = tostring(opts.originKind or "macro_world"),
            rootEventID = effectiveRoot,
            chainDepth = chainDepth,
            scopeLabel = scopeLabel,
            x = tonumber(target.x or (entity and entity.home and entity.home.x)),
            y = tonumber(target.y or (entity and entity.home and entity.home.y)),
            progress = {},
        },
    }

    local reg = regFor(opts)
    local ev, err = callReg(reg, "Register", evSpec, { nowHours = nowHours })
    if not ev then return nil, err end

    local spID = mirrorSpatialStart(ev, def, {
        x = evSpec.metadata.x, y = evSpec.metadata.y, z = target.z,
        scopeLabel = scopeLabel, entity = entity,
    }, nowHours)
    if spID then
        evSpec.metadata.spatialEventID = spID
        ev = callReg(reg, "Register", evSpec, { nowHours = nowHours, notify = false }) or ev
    end

    if stage.resourceShocks and entity then
        Bridge.ApplyResourceShocks(entity, stage.resourceShocks, scope == "settlement")
    end
    Bridge.PublishKnowledgeFact(ev, def, { scopeLabel = scopeLabel })
    Bridge.Dispatch("onStart", ev, def, { entity = entity, scopeLabel = scopeLabel, nowHours = nowHours })
    EventBus.emit("world_event.started", ev, def)
    _stats.started = _stats.started + 1
    return ev, "started"
end

function Lifecycle.RecordProgress(eventID, metricKey, delta, actorInfo, opts)
    opts = type(opts) == "table" and opts or {}
    local reg = regFor(opts)
    local ev = callReg(reg, "Get", eventID)
    if not ev or type(ev.metadata) ~= "table" then return nil, "event_not_found" end
    local def = Archetypes.Get(ev.metadata.archetypeID or ev.eventType)
    if not def then return nil, "archetype_not_found" end
    local amt = math.max(0, tonumber(delta) or 0)
    if amt <= 0 then return ev, "zero_delta" end

    local meta = Util.clone(ev.metadata)
    meta.progress = type(meta.progress) == "table" and meta.progress or {}
    local mk = tostring(metricKey or "")
    local cur = (tonumber(meta.progress[mk]) or 0) + amt
    meta.progress[mk] = cur

    local goals = type(def.resolution) == "table" and type(def.resolution.progressGoals) == "table"
        and def.resolution.progressGoals or {}
    local goalMet = false
    for i = 1, #goals do
        local g = goals[i]
        if tostring(g.metric) == mk and cur >= (tonumber(g.target) or 1) then
            meta.progress[mk] = tonumber(g.target) or cur
            goalMet = true
            break
        end
    end

    local updated = Util.clone(ev)
    updated.metadata = meta
    updated = callReg(reg, "Register", updated, { nowHours = opts.nowHours, notify = false }) or updated
    Bridge.Dispatch("onProgress", updated, def, { metric = mk, value = meta.progress[mk], actor = actorInfo })
    EventBus.emit("world_event.progress", updated, mk, meta.progress[mk])

    if goalMet then
        return Lifecycle.Resolve(eventID, "resolved_success", {
            nowHours = opts.nowHours, actor = actorInfo, registry = reg, entity = opts.entity,
        })
    end
    return updated, "progressed"
end

function Lifecycle.AdvanceStage(eventID, nowHours, opts)
    opts = type(opts) == "table" and opts or {}
    local reg = regFor(opts)
    local ev = callReg(reg, "Get", eventID)
    if not ev or type(ev.metadata) ~= "table" then return nil, "event_not_found" end
    local def = Archetypes.Get(ev.metadata.archetypeID or ev.eventType)
    if not def then return nil, "archetype_not_found" end

    local curStage = math.floor(tonumber(ev.metadata.stage) or 1)
    local maxStages = math.floor(tonumber(ev.metadata.maxStages) or 1)
    if curStage >= maxStages then return nil, "already_max_stage" end

    local nextStage = stageSpecFor(def, curStage + 1)
    local updated = Util.clone(ev)
    updated.effects = nextStage.effects
    updated.metadata.stage = nextStage.index
    updated.metadata.stageLabel = nextStage.label
    updated.metadata.stageEndsAt = (tonumber(nowHours) or 0) + nextStage.durationHours
    updated = callReg(reg, "Register", updated, { nowHours = nowHours }) or updated

    local entity = resolveEntity(updated.scope, updated.scopeID, opts)
    if nextStage.resourceShocks and entity then
        Bridge.ApplyResourceShocks(entity, nextStage.resourceShocks, updated.scope == "settlement")
    end
    Bridge.Dispatch("onStageChanged", updated, def, { stage = nextStage.index, entity = entity, nowHours = nowHours })
    EventBus.emit("world_event.stage_changed", updated, nextStage.index)
    _stats.stageAdvanced = _stats.stageAdvanced + 1
    return updated, "stage_advanced"
end

function Lifecycle.Resolve(eventID, outcome, opts)
    opts = type(opts) == "table" and opts or {}
    local reg = regFor(opts)
    local ev = callReg(reg, "Get", eventID)
    if not ev then return nil, "event_not_found" end
    local meta = type(ev.metadata) == "table" and ev.metadata or {}
    local def = Archetypes.Get(meta.archetypeID or ev.eventType)
    local nowHours = tonumber(opts.nowHours) or 0
    outcome = tostring(outcome or "resolved_success")

    if meta.spatialEventID then SpatialEvents.Cancel(meta.spatialEventID, outcome) end
    callReg(reg, "Remove", eventID, { reason = outcome, nowHours = nowHours })

    local entity = resolveEntity(ev.scope, ev.scopeID, opts)
    local resCfg = def and type(def.resolution) == "table" and def.resolution or nil
    if resCfg and outcome == "resolved_success" and type(resCfg.onResolve) == "table"
        and resCfg.onResolve.resourceShocks and entity
    then
        Bridge.ApplyResourceShocks(entity, resCfg.onResolve.resourceShocks, ev.scope == "settlement")
    end

    local hook = (outcome == "expired") and "onExpire" or "onResolve"
    Bridge.Dispatch(hook, ev, def, { outcome = outcome, entity = entity, actor = opts.actor, nowHours = nowHours })

    local followUp = nil
    if resCfg then
        local chainTarget = { scope = ev.scope, scopeID = ev.scopeID, entity = entity, scopeLabel = meta.scopeLabel }
        local chainOpts = {
            nowHours = nowHours, rootEventID = meta.rootEventID or eventID,
            chainDepth = (tonumber(meta.chainDepth) or 0) + 1, registry = reg, force = true,
        }
        if outcome == "resolved_success" and type(resCfg.onResolve) == "table" and resCfg.onResolve.followUpEventID then
            chainOpts.originKind = "chain_followup"
            followUp = Lifecycle.Start(resCfg.onResolve.followUpEventID, chainTarget, chainOpts)
        elseif (outcome == "expired" or outcome == "resolved_failed")
            and type(resCfg.onExpireUnresolved) == "table" and resCfg.onExpireUnresolved.escalateToEventID
        then
            chainOpts.originKind = "chain_escalation"
            followUp = Lifecycle.Start(resCfg.onExpireUnresolved.escalateToEventID, chainTarget, chainOpts)
            if followUp then _stats.escalated = _stats.escalated + 1 end
        end
    end

    EventBus.emit("world_event.resolved", ev, outcome, followUp)
    if outcome == "expired" then _stats.expired = _stats.expired + 1 else _stats.resolved = _stats.resolved + 1 end
    return ev, outcome, followUp
end

function Lifecycle.TickLifecycle(nowHours, opts)
    opts = type(opts) == "table" and opts or {}
    local reg = regFor(opts)
    nowHours = tonumber(nowHours) or 0
    local active = callReg(reg, "QueryActive", {}, nil) or {}
    local actions = 0
    for i = 1, #active do
        local ev = active[i]
        local meta = type(ev.metadata) == "table" and ev.metadata or nil
        if meta and meta.archetypeID then
            if ev.endsAt ~= nil and nowHours >= ev.endsAt then
                Lifecycle.Resolve(ev.eventID, "expired", { nowHours = nowHours, registry = reg })
                actions = actions + 1
            elseif meta.stageEndsAt ~= nil and nowHours >= meta.stageEndsAt
                and (tonumber(meta.stage) or 1) < (tonumber(meta.maxStages) or 1)
            then
                Lifecycle.AdvanceStage(ev.eventID, nowHours, { registry = reg })
                actions = actions + 1
            end
        end
    end
    return actions
end

function Lifecycle.GetDiagnostics()
    return {
        started = _stats.started, resolved = _stats.resolved,
        expired = _stats.expired, escalated = _stats.escalated,
        stageAdvanced = _stats.stageAdvanced,
    }
end

function Lifecycle.ResetCache()
    _serial = 0
    _rootSeen = {}
    _stats = { started = 0, resolved = 0, expired = 0, escalated = 0, stageAdvanced = 0 }
end

Bridge.RegisterResetCallback("lifecycle", Lifecycle.ResetCache)
Bridge.RegisterResetCallback("scheduler", Scheduler.ResetCache)

return Lifecycle
