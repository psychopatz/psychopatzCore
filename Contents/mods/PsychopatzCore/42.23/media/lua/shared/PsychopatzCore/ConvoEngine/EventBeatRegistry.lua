-- PC_Registry-backed EventBeatRegistry for PsychopatzCore.
-- Lets ProjectHoomans, DynamicTrading, and future mods register declarative
-- reactive event beats consuming PC_EngineSignals without duplicating beat
-- registries inside any single adopter mod.
--
-- Zero OnTick polling, zero persisted bytes, Kahlua2-safe Lua 5.1.

local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"
local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local EventBeatRegistry = PsychopatzCore.ConvoEngine.EventBeatRegistry or {}
PsychopatzCore.ConvoEngine.EventBeatRegistry = EventBeatRegistry

EventBeatRegistry.VERSION = 1

local _reg = PC_Registry.GetOrCreate("event_beats", {
    orderBy = "id_asc",
    onDuplicate = "replace",
})

local function beatPriorityComparator(a, b)
    if a.priority ~= b.priority then return a.priority > b.priority end
    return a.id < b.id
end

local function matchesEventType(spec, eventName)
    local ev = tostring(eventName or "")
    if ev == "" then return false end
    local types = spec and spec.eventTypes or nil
    if type(types) ~= "table" or #types == 0 then return true end
    for i = 1, #types do
        if tostring(types[i]) == ev then return true end
    end
    return false
end

function EventBeatRegistry.RegisterBeat(id, spec)
    local key = tostring(id or "")
    if key == "" or type(spec) ~= "table" then
        return false, "invalid_beat"
    end
    local entry = {
        id = key,
        owner = type(spec.owner) == "string" and spec.owner or "PsychopatzCore",
        priority = tonumber(spec.priority) or 0,
        cooldownMs = tonumber(spec.cooldownMs) or 0,
        eventTypes = type(spec.eventTypes) == "table" and spec.eventTypes or nil,
        evaluate = type(spec.evaluate) == "function" and spec.evaluate or nil,
        meta = type(spec.meta) == "table" and spec.meta or nil,
    }
    _reg:Register(key, entry, { owner = entry.owner })
    return true, key
end

function EventBeatRegistry.Get(id)
    if type(id) ~= "string" or id == "" then return nil end
    return _reg:Get(id)
end

function EventBeatRegistry.List()
    local out = {}
    local all = _reg:List()
    for i = 1, #all do
        local rec = all[i]
        if type(rec) == "table" then
            out[#out + 1] = rec
        end
    end
    PC_Util.sort(out, beatPriorityComparator)
    return out
end

function EventBeatRegistry.MatchSignal(eventName, payload)
    local matched = {}
    local all = EventBeatRegistry.List()
    for i = 1, #all do
        local entry = all[i]
        if matchesEventType(entry, eventName) then
            local ok = true
            local evalResult = nil
            if type(entry.evaluate) == "function" then
                local callOk, res = PC_Util.safeBoundary(
                    "event_beat." .. entry.id,
                    entry.evaluate,
                    eventName,
                    payload
                )
                ok = callOk and res ~= nil and res ~= false
                evalResult = res
            end
            if ok then
                matched[#matched + 1] = {
                    id = entry.id,
                    priority = entry.priority,
                    cooldownMs = entry.cooldownMs,
                    owner = entry.owner,
                    result = evalResult,
                }
            end
        end
    end
    return matched
end

function EventBeatRegistry.Audit()
    local errors = {}
    local all = EventBeatRegistry.List()
    for i = 1, #all do
        local entry = all[i]
        if entry.id == "" then
            errors[#errors + 1] = "beat missing id"
        end
        if entry.evaluate ~= nil and type(entry.evaluate) ~= "function" then
            errors[#errors + 1] = "beat '" .. tostring(entry.id) .. "' evaluate is not a function"
        end
    end
    return { ok = #errors == 0, count = #all, errors = errors }
end

function EventBeatRegistry.ResetForTests()
    _reg:ResetForTests()
    return true
end

return EventBeatRegistry
