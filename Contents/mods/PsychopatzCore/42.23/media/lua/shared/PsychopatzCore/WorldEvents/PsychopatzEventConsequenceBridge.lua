-- Unified World Event Consequence Bridge & Plugin Contract (PsychopatzCore).
-- Dispatches lifecycle transitions to Core-native handlers (resourceShocks,
-- WorldKnowledge) and registered adopter consumers ("ph.director", "dt.market",
-- addons) with zero Core -> PH/DT coupling. Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
local ResourceUpkeep = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldResourceUpkeep"
local SettlementOps = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldSettlementOps"
local Archetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"

PsychopatzCore = PsychopatzCore or {}
local Bridge = rawget(PsychopatzCore, "EventConsequenceBridge") or {}
PsychopatzCore.EventConsequenceBridge = Bridge

Bridge.VERSION = 1
Bridge.MAX_CONSUMERS = 16

local _consumers = {}
local _ordered = {}
local _resetCallbacks = {}

local function sortOrdered()
    PC_Util.sort(_ordered, PC_Util.compareStringAsc)
end

function Bridge.RegisterConsumer(namespace, callbacks)
    local ns = tostring(namespace or "")
    if ns == "" or type(callbacks) ~= "table" then return false, "invalid_consumer" end
    if not _consumers[ns] then
        if #_ordered >= Bridge.MAX_CONSUMERS then return false, "consumer_capacity_exceeded" end
        _ordered[#_ordered + 1] = ns
        sortOrdered()
    end
    _consumers[ns] = {
        onStart = type(callbacks.onStart) == "function" and callbacks.onStart or nil,
        onStageChanged = type(callbacks.onStageChanged) == "function" and callbacks.onStageChanged or nil,
        onProgress = type(callbacks.onProgress) == "function" and callbacks.onProgress or nil,
        onResolve = type(callbacks.onResolve) == "function" and callbacks.onResolve or nil,
        onExpire = type(callbacks.onExpire) == "function" and callbacks.onExpire or nil,
    }
    return true, ns
end

function Bridge.UnregisterConsumer(namespace)
    local ns = tostring(namespace or "")
    if not _consumers[ns] then return false end
    _consumers[ns] = nil
    for i = #_ordered, 1, -1 do
        if _ordered[i] == ns then table.remove(_ordered, i); break end
    end
    return true
end

function Bridge.ListConsumers()
    local out = {}
    for i = 1, #_ordered do out[i] = _ordered[i] end
    return out
end

-- Applies declarative one-shot resourceShocks (positive or negative) through Core
-- ResourceUpkeep while strictly protecting player-owned settlements.
function Bridge.ApplyResourceShocks(entity, shocks, isCommunity)
    if type(entity) ~= "table" or type(shocks) ~= "table" then return false, 0 end
    if SettlementOps.IsPlayerOwned(entity) then return false, 0 end
    entity.resources = type(entity.resources) == "table" and entity.resources or {}
    local changed = 0
    for i = 1, #ResourceUpkeep.RESOURCE_KEYS do
        local key = ResourceUpkeep.RESOURCE_KEYS[i]
        local delta = tonumber(shocks[key])
        if delta and delta ~= 0 then
            local cur = tonumber(entity.resources[key]) or 0
            local cap = ResourceUpkeep.GetCap(key, entity.population or 4)
            local nextVal = math.max(0, math.min(cap, cur + delta))
            entity.resources[key] = nextVal
            changed = changed + 1
        end
    end
    return changed > 0, changed
end

function Bridge.PublishKnowledgeFact(event, def, details)
    local wk = PsychopatzCore and PsychopatzCore.WorldKnowledge or nil
    if not wk or type(wk.Ledger) ~= "table" or type(wk.Ledger.Record) ~= "function" then
        return false
    end
    local tokens = {
        scopeLabel = tostring((details and details.scopeLabel) or event.scopeID or "the area"),
        target = tostring((details and details.targetLabel) or event.scopeID or "the area"),
        actor = tostring((details and details.actorName) or "travelers"),
    }
    local pres = Archetypes.ResolvePresentation(def, tokens)
    pcall(wk.Ledger.Record, wk.LedgerState, {
        factID = "fact:we:" .. tostring(event.eventID),
        kind = "world.event." .. tostring(def and def.category or "general"),
        summary = pres.summary,
        scope = event.scope,
        scopeID = event.scopeID,
        occurredAt = tonumber(event.startsAt) or 0,
        salience = math.max(0.3, math.min(1.0, (tonumber(event.severity) or 0.5))),
        ttlHours = math.max(12, tonumber(def and def.durationHours) or 48),
    })
    return true
end

function Bridge.Dispatch(hookName, event, def, details)
    details = type(details) == "table" and details or {}
    local delivered = 0
    for i = 1, #_ordered do
        local ns = _ordered[i]
        local consumer = _consumers[ns]
        local fn = consumer and consumer[hookName] or nil
        if type(fn) == "function" then
            local ext = type(def) == "table" and type(def.extensions) == "table" and def.extensions[ns] or nil
            PC_Util.safeBoundary("EventConsequenceBridge." .. ns .. "." .. tostring(hookName),
                fn, event, def, ext, details)
            delivered = delivered + 1
        end
    end
    return delivered
end

function Bridge.RegisterResetCallback(id, fn)
    if type(id) == "string" and id ~= "" and type(fn) == "function" then
        _resetCallbacks[id] = fn
    end
end

function Bridge.ResetAllCaches()
    for _, fn in pairs(_resetCallbacks) do
        pcall(fn)
    end
end

if StoreManager and type(StoreManager.registerUnmountCallback) == "function" then
    StoreManager.registerUnmountCallback("core.world_event_primitives", Bridge.ResetAllCaches)
end

return Bridge
