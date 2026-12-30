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
local WorldBinding = require "PsychopatzCore/WorldEvents/PsychopatzEventWorldBinding"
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
local _nextTickAt = math.huge
local _boundActive = 0

local function noteDeadlines(endsAt, stageEndsAt, stage, maxStages)
    if endsAt and endsAt < _nextTickAt then _nextTickAt = endsAt end
    if stageEndsAt and (stage or 1) < (maxStages or 1) and stageEndsAt < _nextTickAt then
        _nextTickAt = stageEndsAt
    end
end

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

local function collectEligibleContributors(meta, rewards)
    local out = {}
    if type(rewards) ~= "table" then return out end
    local minRatio = tonumber(rewards.minContributionRatio) or 0.25
    local total = math.max(1, tonumber(meta.contributorTotal) or 0)
    for ak, val in pairs(type(meta.contributors) == "table" and meta.contributors or {}) do
        local ratio = (tonumber(val) or 0) / total
        if ratio >= minRatio then
            out[#out + 1] = { key = ak, amount = val, ratio = ratio }
        end
    end
    return out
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
    local schedTarget = { scope = scope, scopeID = scopeID, entity = entity, x = target.x, y = target.y }
    local okSched, schedReason = Scheduler.CanStart(def, schedTarget, nowHours, opts)
    if not okSched then return nil, schedReason end

    local bound = nil
    if type(def.worldBinding) == "table" then
        bound = WorldBinding.FindCandidate(def.worldBinding, schedTarget, opts)
    end

    _serial = _serial + 1
    local eventID = tostring(opts.eventID or ("we:" .. def.id .. ":" .. scopeID .. ":" .. tostring(_serial)))
    local effectiveRoot = rootID or eventID
    _rootSeen[effectiveRoot .. ":" .. def.id .. ":" .. scopeID] = true

    local stage = stageSpecFor(def, 1)
    local endsAt = nowHours + totalDurationHours(def)
    local stageEndsAt = nowHours + stage.durationHours
    local scopeLabel = tostring(target.scopeLabel or (entity and entity.name) or scopeID)
    local anchorX = tonumber((bound and bound.x) or target.x or (entity and entity.home and entity.home.x))
    local anchorY = tonumber((bound and bound.y) or target.y or (entity and entity.home and entity.home.y))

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
            archetypeID = def.id, category = def.category,
            stage = stage.index, maxStages = stage.maxStages,
            stageLabel = stage.label, stageEndsAt = stageEndsAt,
            originKind = tostring(opts.originKind or "macro_world"),
            rootEventID = effectiveRoot, chainDepth = chainDepth,
            scopeLabel = scopeLabel, x = anchorX, y = anchorY,
            boundEntityID = bound and bound.id or nil,
            boundEntityKind = bound and bound.kind or nil,
            boundFactionID = bound and bound.factionID or nil,
            boundMemberCount = bound and bound.livingMembers or nil,
            boundLabel = bound and bound.label or nil,
            progress = {}, contributors = {}, contributorTotal = 0,
        },
    }

    local reg = regFor(opts)
    local ev, err = callReg(reg, "Register", evSpec, { nowHours = nowHours })
    if not ev then return nil, err end

    local spID = WorldBinding.MirrorSpatialStart(ev, def, {
        x = anchorX, y = anchorY, z = target.z, scopeLabel = scopeLabel, entity = entity,
    }, nowHours, bound)
    if spID then
        evSpec.metadata.spatialEventID = spID
        ev = callReg(reg, "Register", evSpec, { nowHours = nowHours, notify = false }) or ev
    end

    if stage.resourceShocks and entity then
        Bridge.ApplyResourceShocks(entity, stage.resourceShocks, scope == "settlement")
    end
    Bridge.PublishKnowledgeFact(ev, def, { scopeLabel = scopeLabel })
    if reg == ScopedWorldEvents then
        noteDeadlines(endsAt, stageEndsAt, stage.index, stage.maxStages)
        if bound then _boundActive = _boundActive + 1 end
    end
    Bridge.Dispatch("onStart", ev, def, { entity = entity, bound = bound, scopeLabel = scopeLabel, nowHours = nowHours })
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

    local actorKey = type(actorInfo) == "table" and tostring(actorInfo.actorKey or actorInfo.username or actorInfo.kind or "") or ""
    if actorKey ~= "" then
        meta.contributors = type(meta.contributors) == "table" and meta.contributors or {}
        meta.contributors[actorKey] = (tonumber(meta.contributors[actorKey]) or 0) + amt
        meta.contributorTotal = (tonumber(meta.contributorTotal) or 0) + amt
    end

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
    if reg == ScopedWorldEvents then
        noteDeadlines(updated.endsAt, updated.metadata.stageEndsAt, nextStage.index, nextStage.maxStages)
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
    if reg == ScopedWorldEvents and type(Scheduler.RecordEnded) == "function" then
        Scheduler.RecordEnded(ev.eventType, ev.scope, ev.scopeID, nowHours)
        if meta.boundEntityID and _boundActive > 0 then _boundActive = _boundActive - 1 end
    end

    local entity = resolveEntity(ev.scope, ev.scopeID, opts)
    local resCfg = def and type(def.resolution) == "table" and def.resolution or nil
    if resCfg and outcome == "resolved_success" and type(resCfg.onResolve) == "table"
        and resCfg.onResolve.resourceShocks and entity
    then
        Bridge.ApplyResourceShocks(entity, resCfg.onResolve.resourceShocks, ev.scope == "settlement")
    end

    local rewards = resCfg and type(resCfg.rewards) == "table" and resCfg.rewards or nil
    local eligibleContributors = outcome == "resolved_success" and collectEligibleContributors(meta, rewards) or {}
    local dispatchAction = (outcome == "expired" or outcome == "resolved_failed")
        and resCfg and type(resCfg.onExpireUnresolved) == "table" and resCfg.onExpireUnresolved.dispatchAction or nil

    local hook = (outcome == "expired") and "onExpire" or "onResolve"
    Bridge.Dispatch(hook, ev, def, {
        outcome = outcome, entity = entity, actor = opts.actor, nowHours = nowHours,
        rewards = outcome == "resolved_success" and rewards or nil,
        contributors = eligibleContributors,
        dispatchAction = dispatchAction,
        boundEntityID = meta.boundEntityID,
        boundEntityKind = meta.boundEntityKind,
    })

    local followUp = nil
    if resCfg then
        local chainOpts = {
            nowHours = nowHours, rootEventID = meta.rootEventID or eventID,
            chainDepth = (tonumber(meta.chainDepth) or 0) + 1, registry = reg, force = true, world = opts.world,
        }
        if outcome == "resolved_success" and type(resCfg.onResolve) == "table" and resCfg.onResolve.followUpEventID then
            local targetSpec = WorldBinding.ResolveTargetScope(resCfg.onResolve.targetScope or "same", ev, opts)
                or { scope = ev.scope, scopeID = ev.scopeID, entity = entity, scopeLabel = meta.scopeLabel }
            chainOpts.originKind = "chain_followup"
            followUp = Lifecycle.Start(resCfg.onResolve.followUpEventID, targetSpec, chainOpts)
        elseif (outcome == "expired" or outcome == "resolved_failed")
            and type(resCfg.onExpireUnresolved) == "table" and resCfg.onExpireUnresolved.escalateToEventID
        then
            local targetSpec = WorldBinding.ResolveTargetScope(resCfg.onExpireUnresolved.targetScope or "same", ev, opts)
                or { scope = ev.scope, scopeID = ev.scopeID, entity = entity, scopeLabel = meta.scopeLabel }
            chainOpts.originKind = "chain_escalation"
            followUp = Lifecycle.Start(resCfg.onExpireUnresolved.escalateToEventID, targetSpec, chainOpts)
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
    if reg == ScopedWorldEvents and _boundActive == 0 and nowHours < _nextTickAt then
        return 0
    end
    local active = callReg(reg, "QueryActive", {}, nil) or {}
    local actions, nextDue = 0, math.huge
    for i = 1, #active do
        local ev = active[i]
        local meta = type(ev.metadata) == "table" and ev.metadata or nil
        if meta and meta.archetypeID then
            local boundOutcome = nil
            if meta.boundEntityID then
                boundOutcome = WorldBinding.EvaluateBoundStatus(ev, Archetypes.Get(meta.archetypeID), opts)
            end
            if boundOutcome then
                Lifecycle.Resolve(ev.eventID, boundOutcome, { nowHours = nowHours, registry = reg, world = opts.world })
                actions = actions + 1
            elseif ev.endsAt ~= nil and nowHours >= ev.endsAt then
                Lifecycle.Resolve(ev.eventID, "expired", { nowHours = nowHours, registry = reg, world = opts.world })
                actions = actions + 1
            elseif meta.stageEndsAt ~= nil and nowHours >= meta.stageEndsAt
                and (tonumber(meta.stage) or 1) < (tonumber(meta.maxStages) or 1)
            then
                local adv = Lifecycle.AdvanceStage(ev.eventID, nowHours, { registry = reg })
                if adv and adv.endsAt and adv.endsAt < nextDue then nextDue = adv.endsAt end
                actions = actions + 1
            else
                if ev.endsAt and ev.endsAt < nextDue then nextDue = ev.endsAt end
                if meta.stageEndsAt and (tonumber(meta.stage) or 1) < (tonumber(meta.maxStages) or 1)
                    and meta.stageEndsAt < nextDue
                then
                    nextDue = meta.stageEndsAt
                end
            end
        end
    end
    if reg == ScopedWorldEvents then _nextTickAt = nextDue end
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
    _nextTickAt = math.huge
    _boundActive = 0
    _stats = { started = 0, resolved = 0, expired = 0, escalated = 0, stageAdvanced = 0 }
end

Bridge.RegisterResetCallback("lifecycle", Lifecycle.ResetCache)
Bridge.RegisterResetCallback("scheduler", Scheduler.ResetCache)

return Lifecycle
