-- Unified, actor-agnostic Departure Cadence & Schedule Registry for PsychopatzCore.
-- Action executors (ExtendStay, DismissPolite, ForceDepart) live in
-- PsychopatzActorDeparture_Actions.lua so every Core module stays <= 350 LOC.
-- Zero new OnTick loops, zero ModStorage schemas (RAM PC_RingCache cleared on unmount).
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next()).

local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local WorldClock = require "PsychopatzCore/Runtime/PC_WorldClock"
local RingCache = require "PsychopatzCore/Collections/PC_RingCache"
local Format = require "PsychopatzCore/Actors/PsychopatzActorDeparture_Format"
local Actions = require "PsychopatzCore/Actors/PsychopatzActorDeparture_Actions"
local RvProvider = require "PsychopatzCore/Actors/PsychopatzActorDeparture_RendezvousProvider"

PsychopatzCore = PsychopatzCore or {}
local Departure = PsychopatzCore.ActorDeparture or {}
PsychopatzCore.ActorDeparture = Departure
if type(rawget(PsychopatzCore, "Actors")) == "table" then
    PsychopatzCore.Actors.Departure = Departure
end

Departure.VERSION = 1
Departure.DEFAULT_RENDEZVOUS_WAIT_HOURS = 3.0
Departure.DEFAULT_ACTOR_STOP_HOURS = 4.0
Departure.DEFAULT_REENTRY_BLOCK_HOURS = 6.0
Departure.WEATHER_HOLD_HOURS = 1.0
Departure.DEFAULT_EXTEND_HOURS = 1.0

local PROVIDERS = PC_Registry.GetOrCreate("Core.ActorDepartureProviders", {
    keyField = "id", ownerField = "owner", priorityField = "priority",
    orderBy = "priority_desc", defaultPriority = 50,
})
local BARK_EMITTERS = PC_Registry.GetOrCreate("Core.ActorDepartureBarkEmitters", {
    keyField = "id", ownerField = "owner", priorityField = "priority",
    orderBy = "priority_desc", defaultPriority = 50,
})
Departure._providers = PROVIDERS
Departure._barkEmitters = BARK_EMITTERS
Departure._radioHooks = Departure._radioHooks or {}
Departure._eventListeners = Departure._eventListeners or {}

Departure._stageCache = Departure._stageCache or RingCache.NewMap(256)
Departure._extensionCache = Departure._extensionCache or RingCache.NewMap(256)
Departure._weatherHoldCache = Departure._weatherHoldCache or RingCache.NewMap(256)
Departure._reentryBlocks = Departure._reentryBlocks or RingCache.NewMap(256)

local STAGE_RANK = { settled = 1, winding_down = 2, packing_up = 3, rolling_out = 4 }
local clamp = PC_Util.clamp

local function finite(v, fallback)
    local n = tonumber(v)
    if n == nil or n ~= n or n == math.huge or n == -math.huge then return fallback or 0 end
    return n
end

local function worldAge(override)
    if override ~= nil then return math.max(0, finite(override, 0)) end
    if WorldClock and type(WorldClock.GetWorldAgeHours) == "function" then
        local raw = WorldClock.GetWorldAgeHours()
        return math.max(0, finite(raw, 0))
    end
    local sig = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if sig and type(sig.GetWorldAgeHours) == "function" then
        local raw = sig.GetWorldAgeHours()
        return math.max(0, finite(raw, 0))
    end
    return 0
end

local function cacheKey(schedule)
    return tostring(schedule.groupKey or schedule.actorID or "") .. "|" .. tostring(schedule.scheduleID or "default")
end

local function reentryKey(actorOrGroupKey, scopeKey)
    return tostring(actorOrGroupKey or "") .. "|" .. tostring(scopeKey or "global")
end

local function emitEvent(kind, schedule, detail)
    for _, fn in pairs(Departure._eventListeners) do
        if type(fn) == "function" then
            PC_Util.safeBoundary("ActorDeparture.Event:" .. tostring(kind), fn, kind, schedule, detail)
        end
    end
end

function Departure.GetRendezvousWaitHours()
    local sv = rawget(_G, "SandboxVars")
    local raw = type(sv) == "table" and type(sv.PsychopatzCore) == "table"
        and tonumber(sv.PsychopatzCore.RendezvousWaitHours) or nil
    if raw ~= nil and raw == raw then return clamp(raw, 0.5, 24.0) end
    return Departure.DEFAULT_RENDEZVOUS_WAIT_HOURS
end

function Departure.GetActorStopDurationHours()
    local sv = rawget(_G, "SandboxVars")
    local raw = type(sv) == "table" and type(sv.PsychopatzCore) == "table"
        and tonumber(sv.PsychopatzCore.ActorStopDurationHours) or nil
    if raw ~= nil and raw == raw then return clamp(raw, 1.0, 48.0) end
    return Departure.DEFAULT_ACTOR_STOP_HOURS
end

function Departure.GetScaledSettlementVisitHours()
    return clamp(Departure.GetActorStopDurationHours() * 2.5, 2.0, 48.0)
end

function Departure.RegisterProvider(id, spec)
    if type(id) ~= "string" or id == "" or type(spec) ~= "table" or type(spec.resolve) ~= "function" then
        return false, "invalid_departure_provider"
    end
    return PROVIDERS:Register(id, {
        id = id,
        owner = tostring(spec.owner or "PsychopatzCore"),
        priority = tonumber(spec.priority) or 50,
        resolve = spec.resolve,
        extend = type(spec.extend) == "function" and spec.extend or nil,
        depart = type(spec.depart) == "function" and spec.depart or nil,
    }, { owner = spec.owner or "PsychopatzCore", priority = tonumber(spec.priority) or 50 })
end

function Departure.UnregisterProvider(id)
    if type(id) ~= "string" or id == "" then return false end
    return PROVIDERS:Unregister(id)
end

function Departure.ListProviders()
    local out, list = {}, PROVIDERS:List()
    for i = 1, #list do out[#out + 1] = { id = list[i].id, owner = list[i].owner, priority = list[i].priority } end
    return out
end

function Departure.RegisterBarkEmitter(id, fn, priority, owner)
    if type(id) ~= "string" or id == "" or type(fn) ~= "function" then return false end
    return BARK_EMITTERS:Register(id, {
        id = id, owner = tostring(owner or "PsychopatzCore"), priority = tonumber(priority) or 50, emit = fn,
    }, { owner = owner or "PsychopatzCore", priority = tonumber(priority) or 50 })
end

function Departure.RegisterRadioWarningHook(id, fn)
    if type(id) ~= "string" or id == "" or type(fn) ~= "function" then return false end
    Departure._radioHooks[id] = fn
    return true
end

function Departure.SubscribeEvents(id, fn)
    if type(id) ~= "string" or id == "" or type(fn) ~= "function" then return false end
    Departure._eventListeners[id] = fn
    return true
end

function Departure.ComputeStage(remainingHours, totalHours)
    local rem = finite(remainingHours, 0)
    if rem <= 0 then return "rolling_out" end
    local tot = math.max(0.1, finite(totalHours, Departure.DEFAULT_ACTOR_STOP_HOURS))
    if tot <= 0.75 then
        local packWin = clamp(tot * 0.30, 0.12, 0.25)
        return (rem <= packWin) and "packing_up" or "settled"
    end
    local packWin = clamp(tot * 0.20, 0.15, 0.50)
    if rem <= packWin then return "packing_up" end
    if rem <= (tot * 0.50) then return "winding_down" end
    return "settled"
end

function Departure.SetReentryBlock(actorOrGroupKey, scopeKey, untilHours)
    Departure._reentryBlocks:Put(reentryKey(actorOrGroupKey, scopeKey), finite(untilHours, 0))
    return true
end

function Departure.IsReentryBlocked(actorOrGroupKey, scopeKey, nowHours)
    local nowH = worldAge(nowHours)
    local exp = Departure._reentryBlocks:Get(reentryKey(actorOrGroupKey, scopeKey))
    if exp == nil and scopeKey ~= nil then
        exp = Departure._reentryBlocks:Get(reentryKey(actorOrGroupKey, "global"))
    end
    if exp == nil then return false, 0 end
    if nowH >= finite(exp, 0) then
        Departure._reentryBlocks:Delete(reentryKey(actorOrGroupKey, scopeKey))
        return false, 0
    end
    return true, finite(exp, 0) - nowH
end

function Departure.EmitBark(stageOrEvent, schedule, ctx, nowHours)
    if type(schedule) ~= "table" then return false, nil end
    local line = Format.SelectLine(stageOrEvent, schedule, ctx, nowHours, nil,
        tostring(schedule.leaderActorID or schedule.actorID or "") .. ":" .. tostring(stageOrEvent))
    if type(line) ~= "string" or line == "" then return false, nil end
    local payload = {
        eventKind = tostring(stageOrEvent),
        actorID = schedule.leaderActorID or schedule.actorID,
        groupKey = schedule.groupKey or schedule.actorID,
        text = line,
        schedule = schedule,
    }
    local emitters = BARK_EMITTERS:List()
    local delivered = false
    for i = 1, #emitters do
        local ok, handled = PC_Util.safeBoundary("ActorDeparture.Bark:" .. emitters[i].id, emitters[i].emit, payload, ctx)
        if ok and handled == true then delivered = true; break end
    end
    if not delivered then
        local sf = PsychopatzCore and PsychopatzCore.SocialFlavorClient or nil
        if sf and type(sf.Enqueue) == "function" then
            pcall(sf.Enqueue, {
                eventID = "dep:" .. tostring(payload.actorID) .. ":" .. tostring(stageOrEvent),
                actorID = payload.actorID, text = line, topic = "actor_departure", priority = 55,
            })
            delivered = true
        end
    end
    emitEvent("bark", schedule, payload)
    return delivered, line
end

function Departure.ResolveSchedule(actorID, ctx, nowHours)
    actorID = tostring(actorID or "")
    if actorID == "" then return nil, nil end
    ctx = type(ctx) == "table" and ctx or {}
    local nowH = worldAge(nowHours)
    local list = PROVIDERS:List()
    for i = 1, #list do
        local prov = list[i]
        local ok, snap = PC_Util.safeBoundary("ActorDeparture.Resolve:" .. prov.id, prov.resolve, actorID, ctx, nowH)
        if ok and type(snap) == "table" then
            snap.actorID = tostring(snap.actorID or actorID)
            snap.providerID = prov.id
            snap.groupKey = tostring(snap.groupKey or snap.actorID)
            snap.leaderActorID = tostring(snap.leaderActorID or snap.actorID)
            snap.scheduleID = tostring(snap.scheduleID or (prov.id .. ":" .. snap.actorID))
            snap.status = tostring(snap.status or "parked")
            snap.kind = tostring(snap.kind or "settlement_stop")
            snap.turf = tostring(snap.turf or "public_settlement")
            snap.dialogueDomain = tostring(snap.dialogueDomain or "actor")
            if snap.departAtHours ~= nil then
                local depAt = finite(snap.departAtHours, nowH)
                snap.departAtHours = depAt
                snap.remainingHours = (snap.remainingHours ~= nil) and finite(snap.remainingHours, depAt - nowH) or (depAt - nowH)
                local started = snap.startedAtHours ~= nil and finite(snap.startedAtHours, depAt - Departure.DEFAULT_ACTOR_STOP_HOURS) or nil
                local total = snap.totalHours ~= nil and finite(snap.totalHours, 0) or (started and math.max(0.25, depAt - started) or Departure.DEFAULT_ACTOR_STOP_HOURS)
                snap.totalHours = math.max(0.25, total)
                snap.stage = Departure.ComputeStage(snap.remainingHours, snap.totalHours)
            else
                snap.remainingHours = nil
                snap.totalHours = snap.totalHours and finite(snap.totalHours, 0) or nil
                snap.stage = (snap.status == "resident") and "resident" or "settled"
            end
            local ck = cacheKey(snap)
            local extCount = math.max(tonumber(snap.extendedCount) or 0, tonumber(Departure._extensionCache:Get(ck)) or 0)
            snap.extendedCount = extCount
            snap.hasWeatherHold = Departure._weatherHoldCache:Get(ck) == true
            if snap.canExtend == nil then
                snap.canExtend = (snap.departAtHours ~= nil) and (snap.status ~= "resident") and (snap.status ~= "en_route")
            end
            if extCount >= 1 then snap.canExtend = false end
            if snap.canForceLeave == nil then snap.canForceLeave = (snap.status ~= "resident") end
            return snap, prov
        end
    end
    return nil, nil
end

function Departure.IsHoldActive(actorID, ctx, nowHours)
    local snap = Departure.ResolveSchedule(actorID, ctx, nowHours)
    if not snap then return false end
    return snap.isConversationHeld == true or snap.inActiveTrade == true
end

function Departure.EvaluateStageTransition(actorID, ctx, nowHours)
    ctx = type(ctx) == "table" and ctx or {}
    local nowH = worldAge(nowHours)
    local snap, prov = Departure.ResolveSchedule(actorID, ctx, nowH)
    if not snap or snap.departAtHours == nil or snap.status == "resident" or snap.status == "en_route" or snap.status == "unknown" then
        return nil, nil
    end
    local ck = cacheKey(snap)
    local prev = Departure._stageCache:Get(ck) or { stage = "settled", radioWarned = false }
    local stage = snap.stage

    if stage == "rolling_out" then
        if snap.isConversationHeld == true or snap.inActiveTrade == true then
            return "held_grace", snap
        end
        local hasHazard = Format.DetectSevereHazard(ctx)
        if hasHazard and snap.kind ~= "rendezvous" and not snap.hasWeatherHold and prov and prov.extend then
            local okE, newDep = PC_Util.safeBoundary("ActorDeparture.WeatherHold:" .. prov.id, prov.extend, actorID, Departure.WEATHER_HOLD_HOURS, ctx, nowH)
            if okE then
                Departure._weatherHoldCache:Put(ck, true)
                snap.departAtHours = tonumber(newDep) or (nowH + Departure.WEATHER_HOLD_HOURS)
                snap.remainingHours = snap.departAtHours - nowH
                snap.stage = Departure.ComputeStage(snap.remainingHours, snap.totalHours)
                Departure._stageCache:Put(ck, { stage = snap.stage, lastAt = nowH, radioWarned = prev.radioWarned == true })
                Departure.EmitBark("weather_hold", snap, ctx, nowH)
                emitEvent("weather_hold", snap, { newDepartAtHours = snap.departAtHours })
                return "weather_hold", snap
            end
        end
        if prev.stage ~= "rolling_out" then
            Departure._stageCache:Put(ck, { stage = "rolling_out", lastAt = nowH, radioWarned = prev.radioWarned == true })
            if not (snap.kind == "rendezvous" and snap.obligationsUnmet == true) then
                Departure.EmitBark("rolling_out", snap, ctx, nowH)
            end
            if prov and prov.depart then
                PC_Util.safeBoundary("ActorDeparture.ExpireDepart:" .. prov.id, prov.depart, actorID, "timer_expired", ctx, nowH)
            end
            emitEvent("stage_changed", snap, { from = prev.stage, to = "rolling_out", reason = "timer_expired" })
            return "rolling_out", snap
        end
        return "rolling_out", snap
    end

    if (STAGE_RANK[stage] or 1) > (STAGE_RANK[prev.stage] or 1) then
        local radioWarned = prev.radioWarned == true
        if stage == "packing_up" and not radioWarned and snap.kind == "rendezvous" and snap.obligationsUnmet == true then
            radioWarned = true
            for _, fn in pairs(Departure._radioHooks) do
                if type(fn) == "function" then
                    PC_Util.safeBoundary("ActorDeparture.RadioWarn", fn, snap, ctx, nowH)
                end
            end
        end
        Departure._stageCache:Put(ck, { stage = stage, lastAt = nowH, radioWarned = radioWarned })
        if stage == "winding_down" or stage == "packing_up" then
            Departure.EmitBark(stage, snap, ctx, nowH)
        end
        emitEvent("stage_changed", snap, { from = prev.stage, to = stage })
        return stage, snap
    end
    return nil, snap
end

Departure.TickActor = Departure.EvaluateStageTransition

function Departure.ResetRuntime()
    Departure._stageCache:Clear()
    Departure._extensionCache:Clear()
    Departure._weatherHoldCache:Clear()
    Departure._reentryBlocks:Clear()
    return true
end

Actions.Attach(Departure, {
    finite = finite, worldAge = worldAge, cacheKey = cacheKey, emitEvent = emitEvent,
})
RvProvider.Attach(Departure)
local okRv, rv = pcall(require, "PsychopatzCore/Actors/PsychopatzActorRendezvous")
if okRv and type(rv) == "table" and type(rv.RegisterHoldCheck) == "function" then
    rv.RegisterHoldCheck("core.actor_departure", function(aid, nowH) return Departure.IsHoldActive(aid, nil, nowH) end)
end

return Departure
