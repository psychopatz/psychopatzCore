-- Bounded scope-indexed world-event registry and effect aggregator.
-- Kahlua2-safe Lua 5.1: zero pcall, zero next(), zero per-tick polling.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local RingCache = require "PsychopatzCore/Collections/PC_RingCache"
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local Fact = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldFact"
local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
local Backend = require "PsychopatzCore/Storage/PsychopatzStorageBackend"

PsychopatzCore = PsychopatzCore or {}
local ScopedWorldEvents = rawget(PsychopatzCore, "ScopedWorldEvents") or {}
PsychopatzCore.ScopedWorldEvents = ScopedWorldEvents

ScopedWorldEvents.SCHEMA = "PsychopatzCore.ScopedWorldEvents"
ScopedWorldEvents.SCHEMA_VERSION = 1
ScopedWorldEvents.MODDATA_KEY = "PsychopatzCore.ScopedWorldEvents"
ScopedWorldEvents.MAX_ACTIVE_EVENTS = 32
ScopedWorldEvents.MAX_HISTORY = 64
ScopedWorldEvents.MAX_AFFECTED_SETTLEMENTS = 32
ScopedWorldEvents.MAX_SEMANTIC_TAGS = 16
ScopedWorldEvents.MAX_EFFECT_KEYS = 24
ScopedWorldEvents.MAX_METADATA_KEYS = 16
ScopedWorldEvents.MAX_ID_LENGTH = 128
ScopedWorldEvents.MAX_SOURCE_LENGTH = 96
ScopedWorldEvents.MAX_LISTENERS = 32

ScopedWorldEvents.SCOPES = {
    global = true, region = true, faction = true, settlement = true, local_area = true,
}

ScopedWorldEvents.EFFECT_SPECS = {
    foodAvailabilityPressure = { mode = "additive", neutral = 0, min = -1, max = 2 },
    waterAvailabilityPressure = { mode = "additive", neutral = 0, min = -1, max = 2 },
    scavengingYieldMultiplier = { mode = "multiplier", neutral = 1, min = 0.1, max = 4 },
    upkeepDrainMultiplier = { mode = "multiplier", neutral = 1, min = 0.25, max = 3 },
    hostileActivityMultiplier = { mode = "multiplier", neutral = 1, min = 0.1, max = 4 },
    travelRisk = { mode = "additive", neutral = 0, min = -1, max = 2 },
    moralePressure = { mode = "additive", neutral = 0, min = -2, max = 2 },
    medicalDemand = { mode = "additive", neutral = 0, min = -1, max = 2 },
    ammoDemand = { mode = "additive", neutral = 0, min = -1, max = 2 },
    materialsDecayPressure = { mode = "additive", neutral = 0, min = -1, max = 2 },
    tradeScarcity = { mode = "additive", neutral = 0, min = -1, max = 2 },
    caravanRisk = { mode = "additive", neutral = 0, min = -1, max = 2 },
    recruitmentMultiplier = { mode = "multiplier", neutral = 1, min = 0.25, max = 3 },
    raidFrequencyMultiplier = { mode = "multiplier", neutral = 1, min = 0.25, max = 3 },
}

ScopedWorldEvents.Internal = ScopedWorldEvents.Internal or {}
local I = ScopedWorldEvents.Internal
I.PC_Util = PC_Util
I.Util = Util
I.Fact = Fact

function I.isEmpty(tbl)
    for _ in pairs(tbl) do return false end
    return true
end

function I.finite(value, fallback)
    local num = tonumber(value)
    if num == nil or num ~= num or num == math.huge or num == -math.huge then
        return fallback
    end
    return num
end

function I.clamp(value, low, high, fallback)
    local num = I.finite(value, fallback)
    if num == nil then return nil end
    return math.max(low, math.min(high, num))
end

function I.safeText(value, limit)
    if type(value) ~= "string" and type(value) ~= "number" then return nil end
    local text = tostring(value)
    if text == "" or #text > (limit or ScopedWorldEvents.MAX_ID_LENGTH)
        or string.match(text, "[%c]")
    then
        return nil
    end
    return text
end

function I.safeID(value, limit)
    local text = I.safeText(value, limit or ScopedWorldEvents.MAX_ID_LENGTH)
    if not text or not string.match(text, "^[%w_%-%.:]+$") then return nil end
    return text
end

function I.pushHistory(reg, ev, reason, nowHours)
    local entry = Util.clone(ev)
    entry.archiveReason = reason
    entry.archivedAt = nowHours
    reg._historyRing:Push(entry)
    reg._historyRing:ToArray(reg._history)
end

function I.bumpRevision(reg)
    reg._revision = (tonumber(reg._revision) or 0) + 1
    reg._effectCache = {}
    reg._effectCacheCount = 0
end

local function removeActive(reg, eventID, reason, nowHours, notify)
    local ev = reg._activeByID[eventID]
    if not ev then return nil end
    reg._activeByID[eventID] = nil
    I.unindexEvent(reg, ev)
    for i = 1, #reg._activeOrder do
        if reg._activeOrder[i] == eventID then
            table.remove(reg._activeOrder, i)
            break
        end
    end
    I.bumpRevision(reg)
    I.pushHistory(reg, ev, reason, nowHours)
    if notify ~= false then
        I.dispatchListeners(reg._listeners.expired, ev, {
            reason = reason, nowHours = nowHours, source = ev.source,
        })
    end
    return ev
end

local Registry = {}
Registry.__index = Registry
I.Registry = Registry

function Registry:Register(spec, opts)
    opts = type(opts) == "table" and opts or {}
    local ev, err = I.buildEvent(self, spec, opts)
    if not ev then return nil, err end

    local existing = self._activeByID[ev.eventID]
    if existing then
        I.unindexEvent(self, existing)
        self._activeByID[ev.eventID] = ev
        I.indexEvent(self, ev)
        I.bumpRevision(self)
        self._metrics.updated = self._metrics.updated + 1
        if opts.notify ~= false then
            I.dispatchListeners(self._listeners.registered, ev, { action = "updated", source = ev.source })
        end
        return Util.clone(ev), "updated"
    end

    local nowHours = I.finite(opts.nowHours or opts.now, nil)
    if #self._activeOrder >= self.maxActive and nowHours ~= nil then
        self:PruneExpired(nowHours, { notify = opts.notify })
    end
    while #self._activeOrder >= self.maxActive do
        local oldestID = self._activeOrder[1]
        if oldestID and removeActive(self, oldestID, "evicted", nowHours, opts.notify) then
            self._metrics.evicted = self._metrics.evicted + 1
        else
            break
        end
    end

    self._activeByID[ev.eventID] = ev
    self._activeOrder[#self._activeOrder + 1] = ev.eventID
    I.indexEvent(self, ev)
    I.bumpRevision(self)
    self._metrics.registered = self._metrics.registered + 1
    if opts.notify ~= false then
        I.dispatchListeners(self._listeners.registered, ev, { action = "registered", source = ev.source })
    end
    return Util.clone(ev), "registered"
end

function Registry:Remove(eventID, opts)
    opts = type(opts) == "table" and opts or {}
    local id = I.safeID(eventID)
    if not id or not self._activeByID[id] then return false, "event_not_found" end
    local removed = removeActive(self, id, opts.reason or "removed",
        I.finite(opts.nowHours or opts.now, nil), opts.notify)
    self._metrics.removed = self._metrics.removed + 1
    return true, Util.clone(removed)
end

function Registry:Get(eventID)
    local id = I.safeID(eventID)
    local ev = id and self._activeByID[id] or nil
    return ev and Util.clone(ev) or nil
end

function Registry:PruneExpired(nowHours, opts)
    local t = I.finite(nowHours, nil)
    if t == nil then return 0, {} end
    opts = type(opts) == "table" and opts or {}
    local expiredIDs = {}
    for i = 1, #self._activeOrder do
        local id = self._activeOrder[i]
        local ev = self._activeByID[id]
        if ev and ev.endsAt ~= nil and t >= ev.endsAt then
            expiredIDs[#expiredIDs + 1] = id
        end
    end
    local pruned = {}
    for i = 1, #expiredIDs do
        local ev = removeActive(self, expiredIDs[i], "expired", t, opts.notify)
        if ev then
            self._metrics.expired = self._metrics.expired + 1
            pruned[#pruned + 1] = Util.clone(ev)
        end
    end
    return #pruned, pruned
end

do local _m = require "PsychopatzCore/WorldEvents/PsychopatzScopedWorldEvents_Normalize"; _m.attach(ScopedWorldEvents) end
do local _m = require "PsychopatzCore/WorldEvents/PsychopatzScopedWorldEvents_Query"; _m.attach(ScopedWorldEvents) end

function ScopedWorldEvents.NewRegistry(options)
    options = type(options) == "table" and options or {}
    local maxHistory = math.max(1, math.min(ScopedWorldEvents.MAX_HISTORY,
        math.floor(tonumber(options.maxHistory) or ScopedWorldEvents.MAX_HISTORY)))
    local reg = {
        maxActive = math.max(1, math.min(ScopedWorldEvents.MAX_ACTIVE_EVENTS,
            math.floor(tonumber(options.maxActive) or ScopedWorldEvents.MAX_ACTIVE_EVENTS))),
        maxHistory = maxHistory,
        _settlementResolver = options.settlementResolver,
        _activeByID = {}, _activeOrder = {},
        _byScopeGlobal = {}, _byRegion = {}, _byFaction = {},
        _bySettlement = {}, _byLocalArea = {}, _byEffectTag = {},
        _revision = 0,
        _effectCache = {},
        _effectCacheCount = 0,
        _historyRing = RingCache.NewList(maxHistory),
        _history = {},
        _listeners = { registered = {}, expired = {}, state_loaded = {} },
        _nextListenerToken = 0,
        _metrics = { registered = 0, updated = 0, expired = 0, evicted = 0, removed = 0 },
    }
    return setmetatable(reg, Registry)
end

ScopedWorldEvents._default = ScopedWorldEvents._default or ScopedWorldEvents.NewRegistry()

function ScopedWorldEvents.Reset(options) ScopedWorldEvents._default = ScopedWorldEvents.NewRegistry(options); return ScopedWorldEvents._default end
function ScopedWorldEvents.Register(spec, opts) return ScopedWorldEvents._default:Register(spec, opts) end
function ScopedWorldEvents.Remove(eventID, opts) return ScopedWorldEvents._default:Remove(eventID, opts) end
function ScopedWorldEvents.Get(eventID) return ScopedWorldEvents._default:Get(eventID) end
function ScopedWorldEvents.QueryActive(opts, nowHours) return ScopedWorldEvents._default:QueryActive(opts, nowHours) end
function ScopedWorldEvents.AggregateEffects(opts, nowHours) return ScopedWorldEvents._default:AggregateEffects(opts, nowHours) end
function ScopedWorldEvents.GetRevision() return ScopedWorldEvents._default:GetRevision() end
function ScopedWorldEvents.ClearEffectCache() return ScopedWorldEvents._default:ClearEffectCache() end
function ScopedWorldEvents.PruneExpired(nowHours, opts) return ScopedWorldEvents._default:PruneExpired(nowHours, opts) end
function ScopedWorldEvents.GetHistory(limit) return ScopedWorldEvents._default:GetHistory(limit) end
function ScopedWorldEvents.GetStats() return ScopedWorldEvents._default:GetStats() end
function ScopedWorldEvents.OnEventRegistered(listener, opts) return ScopedWorldEvents._default:OnEventRegistered(listener, opts) end
function ScopedWorldEvents.OnEventExpired(listener, opts) return ScopedWorldEvents._default:OnEventExpired(listener, opts) end
function ScopedWorldEvents.OnStateLoaded(listener, opts) return ScopedWorldEvents._default:OnStateLoaded(listener, opts) end
function ScopedWorldEvents.Unsubscribe(tokenOrListener) return ScopedWorldEvents._default:Unsubscribe(tokenOrListener) end
function ScopedWorldEvents.ClearListeners(owner) return ScopedWorldEvents._default:ClearListeners(owner) end
function ScopedWorldEvents.ToPayload() return ScopedWorldEvents._default:ToPayload() end
function ScopedWorldEvents.LoadPayload(payload, opts) return ScopedWorldEvents._default:LoadPayload(payload, opts) end

local function currentWorldHours(opts)
    if type(opts) == "table" and I.finite(opts.nowHours or opts.now, nil) ~= nil then
        return I.finite(opts.nowHours or opts.now, nil)
    end
    if type(getGameTime) == "function" then
        local gt = getGameTime()
        if gt and type(gt.getWorldAgeHours) == "function" then
            return I.finite(gt:getWorldAgeHours(), nil)
        end
    end
    return nil
end

local function persistenceAllowed(opts)
    if type(opts) == "table" and opts.force == true then return true end
    local role = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
    if role and type(role.AllowsServerCode) == "function" then return role.AllowsServerCode() end
    return true
end

local function ensureScopedStoreRegistered()
    if not StoreManager.getStore("core.scoped_world_events") then
        StoreManager.registerStore({
            storeId = "core.scoped_world_events", namespace = "core",
            scope = "world", baseName = "scoped_world_events",
            priority = 35, schemaVersion = ScopedWorldEvents.SCHEMA_VERSION,
        })
    end
end

function ScopedWorldEvents.SaveToModData(opts)
    opts = type(opts) == "table" and opts or {}
    if not persistenceAllowed(opts) then return false, "server_authority_required" end
    if not Backend.isAvailable() then return false, "storage_unavailable" end
    ensureScopedStoreRegistered()
    local uuid, mErr = StoreManager.ensureWorldMounted()
    if not uuid then return false, mErr end
    local nowHours = currentWorldHours(opts)
    if nowHours ~= nil then ScopedWorldEvents.PruneExpired(nowHours, { notify = false }) end
    local payload = {
        schema = ScopedWorldEvents.SCHEMA,
        schemaVersion = ScopedWorldEvents.SCHEMA_VERSION,
        scopedPayload = ScopedWorldEvents.ToPayload(),
    }
    local observer = opts.observer or (PsychopatzCore and PsychopatzCore.VanillaEventObserver or nil)
    if type(observer) == "table" and type(observer.ToPayload) == "function" then
        payload.observerPayload = observer.ToPayload()
    end
    local ok, err = StoreManager.commitShard("core.scoped_world_events", nil, nil, function(w)
        local sec = w:beginSection(1, 0)
        sec:writeValue(payload.scopedPayload)
        sec:writeValue(payload.observerPayload)
    end, { skipIfUnchanged = true })
    if not ok then return false, err end
    return true, payload
end

function ScopedWorldEvents.LoadFromModData(opts)
    opts = type(opts) == "table" and opts or {}
    if not Backend.isAvailable() then return false, "storage_unavailable" end
    ensureScopedStoreRegistered()
    local uuid, mErr = StoreManager.ensureWorldMounted()
    if not uuid then return false, mErr end
    local store, status = StoreManager.loadShard("core.scoped_world_events", nil, nil, function(r)
        return { scopedPayload = r:readValue(), observerPayload = r:readValue() }
    end)
    if type(store) ~= "table" or type(store.scopedPayload) ~= "table" then
        return false, status == "missing" and "scoped_world_events_moddata_empty" or status
    end
    local nowHours = currentWorldHours(opts)
    local observer = opts.observer or (PsychopatzCore and PsychopatzCore.VanillaEventObserver or nil)
    if type(store.observerPayload) == "table" and type(observer) == "table"
        and type(observer.LoadPayload) == "function"
    then
        observer.LoadPayload(store.observerPayload, nowHours)
    end
    return ScopedWorldEvents.LoadPayload(store.scopedPayload, { nowHours = nowHours, notify = opts.notify })
end

ScopedWorldEvents.Save = ScopedWorldEvents.SaveToModData
ScopedWorldEvents.Load = ScopedWorldEvents.LoadFromModData

function ScopedWorldEvents.InstallPersistenceHooks()
    if ScopedWorldEvents._persistenceHooksInstalled then return true end
    if type(Events) ~= "table" then return false, "events_unavailable" end
    if not persistenceAllowed() then return false, "server_authority_required" end
    ScopedWorldEvents._persistenceHooksInstalled = true
    if type(Events.OnInitGlobalModData) == "table" and type(Events.OnInitGlobalModData.Add) == "function" then
        Events.OnInitGlobalModData.Add(function() ScopedWorldEvents.LoadFromModData() end)
    end
    StoreManager.registerSaveCallback("core.scoped_world_events", function()
        if persistenceAllowed() then ScopedWorldEvents.SaveToModData() end
    end)
    if type(StoreManager.registerUnmountCallback) == "function" then
        StoreManager.registerUnmountCallback("core.world_economy_caches", function()
            ScopedWorldEvents.ClearEffectCache()
            local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
            if sw and sw.RosterPool and type(sw.RosterPool.ClearCache) == "function" then
                sw.RosterPool.ClearCache()
            end
            if sw and sw.EntityWealth and type(sw.EntityWealth.ClearCache) == "function" then
                sw.EntityWealth.ClearCache()
            end
            local actors = PsychopatzCore and PsychopatzCore.Actors or nil
            if actors and actors.LoadoutMarketSenseBridge
                and type(actors.LoadoutMarketSenseBridge.InvalidateCache) == "function"
            then
                actors.LoadoutMarketSenseBridge.InvalidateCache()
            end
        end)
    end
    return true
end

ScopedWorldEvents.InstallPersistenceHooks()

return ScopedWorldEvents
