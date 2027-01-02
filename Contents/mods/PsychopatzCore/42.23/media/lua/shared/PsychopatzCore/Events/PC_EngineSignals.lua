-- Unified SP/MP Engine Signal Normalizer and canonical simulation clock.
-- Normalizes PZ Build 42 SP (AmbientStreamManager / OnWorldSound Alarm) and
-- Dedicated MP (AmbientSoundManager / OnAmbientSound "burglar2") events into
-- identical typed, deduplicated signals. Sole Core OnDeviceText hook owner (E7A).
-- Audio/alarm handlers in PC_EngineSignals_Audio.lua; weather/electricity in
-- PC_EngineSignals_Weather.lua. Kahlua2-safe Lua 5.1; <= 220 LOC.

PsychopatzCore = PsychopatzCore or {}

local Util = require "PsychopatzCore/Collections/PC_Util"
local WorldClock = require "PsychopatzCore/Runtime/PC_WorldClock"
local AudioSlice = require "PsychopatzCore/Events/PC_EngineSignals_Audio"
local WeatherSlice = require "PsychopatzCore/Events/PC_EngineSignals_Weather"

local EngineSignals = rawget(PsychopatzCore, "EngineSignals") or {}
PsychopatzCore.EngineSignals = EngineSignals

EngineSignals.TYPES = {
    HOUSE_ALARM = "HOUSE_ALARM",
    WORLD_SOUND = "WORLD_SOUND",
    AMBIENT_META = "AMBIENT_META",
    DEVICE_TEXT = "DEVICE_TEXT",
    WEATHER_THUNDER = "WEATHER_THUNDER",
    WEATHER_PERIOD = "WEATHER_PERIOD",
    ELECTRICITY_CHANGED = "ELECTRICITY_CHANGED",
}

EngineSignals._subscribers = EngineSignals._subscribers or {}
EngineSignals._hooksInstalled = EngineSignals._hooksInstalled == true
EngineSignals._hookedEvents = EngineSignals._hookedEvents or {}
EngineSignals._dedupeMap = EngineSignals._dedupeMap or {}
EngineSignals._dedupeRing = EngineSignals._dedupeRing or {}
EngineSignals._dedupeHead = EngineSignals._dedupeHead or 0
EngineSignals._dedupeCap = 64

local _dispatchScratch = {}
local ensureEventHooksForSignal

local function compareSubscriber(left, right)
    if left.priority ~= right.priority then return left.priority < right.priority end
    return left.id < right.id
end

local function isFinite(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

function EngineSignals.GetWorldAgeHours()
    if WorldClock and type(WorldClock.GetWorldAgeHours) == "function" then
        local raw = WorldClock.GetWorldAgeHours()
        local hrs = tonumber(raw)
        if isFinite(hrs) then return math.max(0, hrs) end
    end
    return 0
end

function EngineSignals.Emit(signalType, signal)
    signalType = tostring(signalType or "")
    if signalType == "" or type(signal) ~= "table" then return 0 end
    signal.type = signalType
    if signal.worldAgeHours == nil then
        signal.worldAgeHours = EngineSignals.GetWorldAgeHours()
    end

    local count = 0
    local exactBucket = EngineSignals._subscribers[signalType]
    if exactBucket then
        for _, entry in pairs(exactBucket) do
            count = count + 1
            _dispatchScratch[count] = entry
        end
    end
    local wildBucket = EngineSignals._subscribers["*"]
    if wildBucket then
        for _, entry in pairs(wildBucket) do
            count = count + 1
            _dispatchScratch[count] = entry
        end
    end
    Util.clearArray(_dispatchScratch, count + 1)
    if count == 0 then return 0 end
    if count > 1 then Util.sort(_dispatchScratch, compareSubscriber) end

    local delivered = 0
    for i = 1, count do
        local entry = _dispatchScratch[i]
        _dispatchScratch[i] = nil
        if entry and type(entry.fn) == "function" then
            Util.safeBoundary("EngineSignals." .. signalType .. ":" .. entry.id, entry.fn, signal)
            delivered = delivered + 1
        end
    end
    return delivered
end

function EngineSignals.HandleDeviceText(guid, codes, x, y, z, line, device)
    return EngineSignals.Emit("DEVICE_TEXT", {
        guid = guid, codes = codes,
        x = tonumber(x) or 0, y = tonumber(y) or 0, z = tonumber(z) or 0,
        line = tostring(line or ""), device = device,
        origin = "OnDeviceText", worldAgeHours = EngineSignals.GetWorldAgeHours(),
    })
end

AudioSlice.attach(EngineSignals)
WeatherSlice.attach(EngineSignals)

function EngineSignals.Subscribe(signalType, id, fn, priority)
    signalType = tostring(signalType or "")
    id = tostring(id or "")
    if signalType == "" or id == "" or type(fn) ~= "function" then return false end
    local bucket = EngineSignals._subscribers[signalType]
    if not bucket then
        bucket = {}
        EngineSignals._subscribers[signalType] = bucket
    end
    bucket[id] = { id = id, fn = fn, priority = tonumber(priority) or 100 }
    if type(ensureEventHooksForSignal) == "function" then
        ensureEventHooksForSignal(signalType)
    end
    return true
end

function EngineSignals.Unsubscribe(signalType, id)
    local bucket = EngineSignals._subscribers[tostring(signalType or "")]
    if not bucket then return false end
    id = tostring(id or "")
    if not bucket[id] then return false end
    bucket[id] = nil
    return true
end

function EngineSignals.Reset(opts)
    opts = type(opts) == "table" and opts or nil
    Util.clearTable(EngineSignals._dedupeMap)
    Util.clearArray(EngineSignals._dedupeRing, 1)
    EngineSignals._dedupeHead = 0
    if opts and opts.clearSubscribers == true then Util.clearTable(EngineSignals._subscribers) end
    if opts and opts.resetHooks == true then
        EngineSignals._hooksInstalled = false
        Util.clearTable(EngineSignals._hookedEvents)
    end
    return true
end

local function addEventHook(eventName, fn)
    local ev = Events and Events[eventName] or nil
    if not ev or type(ev.Add) ~= "function" then return false end
    if EngineSignals._hookedEvents[eventName] == ev then return true end
    ev.Add(fn)
    EngineSignals._hookedEvents[eventName] = ev
    return true
end

ensureEventHooksForSignal = function(signalType)
    if type(Events) ~= "table" then return false end
    if signalType == "HOUSE_ALARM" then
        addEventHook("OnWorldSound", EngineSignals.HandleWorldSound)
        addEventHook("OnAmbientSound", EngineSignals.HandleAmbientSound)
    elseif signalType == "WORLD_SOUND" then
        addEventHook("OnWorldSound", EngineSignals.HandleWorldSound)
    elseif signalType == "AMBIENT_META" then
        addEventHook("OnAmbientSound", EngineSignals.HandleAmbientSound)
    elseif signalType == "DEVICE_TEXT" then
        addEventHook("OnDeviceText", EngineSignals.HandleDeviceText)
    elseif signalType == "WEATHER_THUNDER" then
        addEventHook("OnThunderEvent", EngineSignals.HandleThunderEvent)
    elseif signalType == "WEATHER_PERIOD" then
        addEventHook("OnWeatherPeriodStart", EngineSignals.HandleWeatherPeriodStart)
        addEventHook("OnWeatherPeriodStage", EngineSignals.HandleWeatherPeriodStage)
        addEventHook("OnWeatherPeriodComplete", EngineSignals.HandleWeatherPeriodComplete)
        addEventHook("OnWeatherPeriodStop", EngineSignals.HandleWeatherPeriodStop)
    elseif signalType == "ELECTRICITY_CHANGED" then
        addEventHook("OnElectricityChanged", EngineSignals.HandleElectricityChanged)
    elseif signalType == "*" then
        addEventHook("OnWorldSound", EngineSignals.HandleWorldSound)
        addEventHook("OnAmbientSound", EngineSignals.HandleAmbientSound)
        addEventHook("OnDeviceText", EngineSignals.HandleDeviceText)
        addEventHook("OnThunderEvent", EngineSignals.HandleThunderEvent)
        addEventHook("OnWeatherPeriodStart", EngineSignals.HandleWeatherPeriodStart)
        addEventHook("OnWeatherPeriodStage", EngineSignals.HandleWeatherPeriodStage)
        addEventHook("OnWeatherPeriodComplete", EngineSignals.HandleWeatherPeriodComplete)
        addEventHook("OnWeatherPeriodStop", EngineSignals.HandleWeatherPeriodStop)
        addEventHook("OnElectricityChanged", EngineSignals.HandleElectricityChanged)
    end
    addEventHook("OnMainMenuEnter", EngineSignals.Reset)
    addEventHook("OnResetLua", EngineSignals.Reset)
    EngineSignals._hooksInstalled = true
    return true
end

function EngineSignals.InstallHooks(opts)
    if type(Events) ~= "table" then return false end
    EngineSignals._hooksInstalled = true
    if type(opts) == "table" and opts.eager == true then
        ensureEventHooksForSignal("*")
        return true
    end
    for signalType in pairs(EngineSignals._subscribers) do
        ensureEventHooksForSignal(signalType)
    end
    return true
end

EngineSignals.InstallHooks()

return EngineSignals
