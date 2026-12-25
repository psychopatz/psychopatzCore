-- Core normalized vanilla world-event observation pipeline.
-- Routes normalized observations into PsychopatzCore.ScopedWorldEvents and
-- PsychopatzCore.WorldKnowledge using single location resolution, strict global
-- scope enforcement, ephemeral filtering, and bounded dedupe/fingerprints.
-- Kahlua2-safe Lua 5.1: zero pcall, zero next(), zero per-tick polling.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local ScopedWorldEvents = require "PsychopatzCore/WorldEvents/PsychopatzScopedWorldEvents"
local WorldKnowledge = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"
local Fact = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldFact"
local Location = require "PsychopatzCore/WorldEvents/PsychopatzWorldEventLocation"
    or (PsychopatzCore and PsychopatzCore.WorldEventLocation)

local function compareKeyStrAsc(a, b)
    return tostring(a) < tostring(b)
end

PsychopatzCore = PsychopatzCore or {}
local Observer = PsychopatzCore.VanillaEventObserver or {}
PsychopatzCore.VanillaEventObserver = Observer

Observer.SCHEMA = "PsychopatzCore.VanillaEventObserver"
Observer.SCHEMA_VERSION = 1
Observer.MAX_COOLDOWN_KEYS = 128
Observer.MAX_DISCOVERY_FINGERPRINTS = 256
Observer.MAX_EPHEMERAL_LISTENERS = 16
Observer.MAX_EPISODE_SAMPLES = 5

Observer.RETENTION = { ephemeral = true, historical = true, derived_current = true }
Observer.PHASES = {
    start = true, update = true, ["end"] = true,
    discovery = true, transition = true, instant = true,
}
-- Automatic global vanilla events are restricted exclusively to utility state transitions.
Observer.AUTOMATIC_GLOBAL_SEMANTIC_TYPES = {
    ["utility.electricity_cutoff"] = true,
    ["utility.electricity_restored"] = true,
    ["utility.water_cutoff"] = true,
    ["utility.water_restored"] = true,
}

Observer.Internal = Observer.Internal or {}
local I = Observer.Internal
I.Util = Util
I.Fact = Fact
I.Location = Location
I.ScopedWorldEvents = ScopedWorldEvents
I.WorldKnowledge = WorldKnowledge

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

function I.safeID(value, limit)
    if type(value) ~= "string" and type(value) ~= "number" then return nil end
    local text = tostring(value)
    if text == "" or #text > (limit or 128) or string.match(text, "[%c]") then return nil end
    if not string.match(text, "^[%w_%-%.:]+$") then return nil end
    return text
end

function I.safeText(value, limit)
    if type(value) ~= "string" and type(value) ~= "number" then return nil end
    local text = tostring(value)
    if text == "" or #text > (limit or 160) or string.match(text, "[%c]") then return nil end
    return text
end

function I.flatPayload(raw)
    if type(raw) ~= "table" then return nil end
    local out, count, keys = {}, 0, {}
    for key in pairs(raw) do
        if type(key) == "string" or type(key) == "number" then
            keys[#keys + 1] = key
        end
    end
    PC_Util.sort(keys, compareKeyStrAsc)
    for i = 1, #keys do
        local key = keys[i]
        local val = raw[key]
        local kind = type(val)
        if kind == "string" then
            val = I.safeText(val, 160)
        elseif kind == "number" then
            val = I.finite(val, nil)
        elseif kind ~= "boolean" then
            val = nil
        end
        if val ~= nil then
            count = count + 1
            if count > Fact.MAX_PAYLOAD_KEYS then break end
            out[key] = val
        end
    end
    return out
end

function I.recordBoundedLRU(map, order, key, value, maxEntries)
    if map[key] ~= nil then
        for i = 1, #order do
            if order[i] == key then
                table.remove(order, i)
                break
            end
        end
    end
    map[key] = value
    order[#order + 1] = key
    while #order > maxEntries do
        local evicted = table.remove(order, 1)
        if evicted ~= nil then map[evicted] = nil end
    end
end

local InstanceMethods = {}
InstanceMethods.__index = InstanceMethods
I.InstanceMethods = InstanceMethods

function InstanceMethods:OnEphemeral(listener, opts)
    if type(listener) ~= "function" then return nil, "listener_required" end
    opts = type(opts) == "table" and opts or {}
    local id = I.safeID(opts.id, 96)
    for i = 1, #self._ephemeralListeners do
        local existing = self._ephemeralListeners[i]
        if (id and existing.id == id) or existing.fn == listener then
            return existing.token
        end
    end
    if #self._ephemeralListeners >= Observer.MAX_EPHEMERAL_LISTENERS then
        return nil, "ephemeral_listener_capacity_exceeded"
    end
    self._nextListenerToken = self._nextListenerToken + 1
    local token = self._nextListenerToken
    self._ephemeralListeners[#self._ephemeralListeners + 1] = {
        token = token, id = id, fn = listener,
    }
    return token
end

function InstanceMethods:UnsubscribeEphemeral(tokenOrFn)
    local removed = 0
    for i = #self._ephemeralListeners, 1, -1 do
        local entry = self._ephemeralListeners[i]
        if entry.token == tokenOrFn or entry.fn == tokenOrFn then
            table.remove(self._ephemeralListeners, i)
            removed = removed + 1
        end
    end
    return removed
end

function InstanceMethods:HasDiscoveryFingerprint(fingerprint)
    local fp = I.safeID(fingerprint, 128)
    return fp ~= nil and self._discoveries[fp] == true
end

function InstanceMethods:MarkDiscoveryFingerprint(fingerprint)
    local fp = I.safeID(fingerprint, 128)
    if not fp then return false end
    I.recordBoundedLRU(self._discoveries, self._discoveryOrder, fp, true, self.maxDiscoveries)
    return true
end

function InstanceMethods:GetUtilityState(key)
    return self._utilityWatermarks[tostring(key or "")]
end

function InstanceMethods:SetUtilityState(key, stateTable)
    local k = I.safeID(key, 64)
    if not k or type(stateTable) ~= "table" then return false end
    self._utilityWatermarks[k] = Util.clone(stateTable)
    return true
end

function InstanceMethods:GetHelicopterState()
    return self._helicopterState and Util.clone(self._helicopterState) or {
        active = false, episodeSeq = 0,
    }
end

function InstanceMethods:SetHelicopterState(stateTable)
    if type(stateTable) ~= "table" then return false end
    self._helicopterState = Util.clone(stateTable)
    return true
end

function InstanceMethods:GetStats()
    return {
        observed = self._metrics.observed,
        registered = self._metrics.registered,
        ephemeral = self._metrics.ephemeral,
        deduped = self._metrics.deduped,
        rejected = self._metrics.rejected,
        discoveryCount = #self._discoveryOrder,
        cooldownCount = #self._cooldownOrder,
    }
end

function InstanceMethods:ToPayload()
    local discoveries = {}
    for i = 1, #self._discoveryOrder do
        discoveries[i] = self._discoveryOrder[i]
    end
    local cooldowns = {}
    for i = 1, #self._cooldownOrder do
        local k = self._cooldownOrder[i]
        if self._cooldowns[k] ~= nil then
            cooldowns[#cooldowns + 1] = { key = k, untilAt = self._cooldowns[k] }
        end
    end
    return {
        schema = Observer.SCHEMA,
        schemaVersion = Observer.SCHEMA_VERSION,
        utilityWatermarks = Util.clone(self._utilityWatermarks),
        helicopterState = Util.clone(self._helicopterState),
        discoveries = discoveries,
        cooldowns = cooldowns,
    }
end

function InstanceMethods:LoadPayload(payload, nowHours)
    if type(payload) ~= "table"
        or payload.schema ~= Observer.SCHEMA
        or tonumber(payload.schemaVersion) ~= Observer.SCHEMA_VERSION
    then
        return false, "vanilla_event_observer_schema_mismatch"
    end
    self._utilityWatermarks = type(payload.utilityWatermarks) == "table"
        and Util.clone(payload.utilityWatermarks) or {}
    self._helicopterState = type(payload.helicopterState) == "table"
        and Util.clone(payload.helicopterState) or { active = false, episodeSeq = 0 }

    self._discoveries = {}
    self._discoveryOrder = {}
    local discoveries = type(payload.discoveries) == "table" and payload.discoveries or {}
    local startIdx = math.max(1, #discoveries - self.maxDiscoveries + 1)
    for i = startIdx, #discoveries do
        self:MarkDiscoveryFingerprint(discoveries[i])
    end

    self._cooldowns = {}
    self._cooldownOrder = {}
    local now = I.finite(nowHours, nil)
    local cooldowns = type(payload.cooldowns) == "table" and payload.cooldowns or {}
    for i = 1, #cooldowns do
        local row = cooldowns[i]
        local k = type(row) == "table" and I.safeID(row.key, 128) or nil
        local untilAt = type(row) == "table" and I.finite(row.untilAt, nil) or nil
        if k and untilAt and (now == nil or untilAt > now) then
            I.recordBoundedLRU(self._cooldowns, self._cooldownOrder, k, untilAt, self.maxCooldowns)
        end
    end
    return true
end

do local _m = require "PsychopatzCore/WorldEvents/PsychopatzVanillaEventObserver_Observe"; _m.attach(Observer) end

function Observer.New(options)
    options = type(options) == "table" and options or {}
    local instance = {
        maxCooldowns = math.max(16, math.floor(tonumber(options.maxCooldowns) or Observer.MAX_COOLDOWN_KEYS)),
        maxDiscoveries = math.max(16, math.floor(tonumber(options.maxDiscoveries) or Observer.MAX_DISCOVERY_FINGERPRINTS)),
        _cooldowns = {}, _cooldownOrder = {},
        _discoveries = {}, _discoveryOrder = {},
        _utilityWatermarks = {},
        _helicopterState = { active = false, episodeSeq = 0 },
        _ephemeralListeners = {}, _nextListenerToken = 0,
        _metrics = { observed = 0, registered = 0, ephemeral = 0, deduped = 0, rejected = 0 },
    }
    return setmetatable(instance, InstanceMethods)
end

Observer._default = Observer.New()

function Observer.Reset(options) Observer._default = Observer.New(options); return Observer._default end
function Observer.Observe(input, opts) return Observer._default:Observe(input, opts) end
function Observer.OnEphemeral(listener, opts) return Observer._default:OnEphemeral(listener, opts) end
function Observer.UnsubscribeEphemeral(tokenOrFn) return Observer._default:UnsubscribeEphemeral(tokenOrFn) end
function Observer.HasDiscoveryFingerprint(fingerprint) return Observer._default:HasDiscoveryFingerprint(fingerprint) end
function Observer.MarkDiscoveryFingerprint(fingerprint) return Observer._default:MarkDiscoveryFingerprint(fingerprint) end
function Observer.GetUtilityState(key) return Observer._default:GetUtilityState(key) end
function Observer.SetUtilityState(key, stateTable) return Observer._default:SetUtilityState(key, stateTable) end
function Observer.GetHelicopterState() return Observer._default:GetHelicopterState() end
function Observer.SetHelicopterState(stateTable) return Observer._default:SetHelicopterState(stateTable) end
function Observer.GetStats() return Observer._default:GetStats() end
function Observer.ToPayload() return Observer._default:ToPayload() end
function Observer.LoadPayload(payload, nowHours) return Observer._default:LoadPayload(payload, nowHours) end

return Observer
