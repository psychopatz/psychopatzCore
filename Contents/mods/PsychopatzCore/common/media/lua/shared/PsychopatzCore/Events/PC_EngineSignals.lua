-- Unified SP/MP Engine Signal Normalizer and canonical simulation clock.
-- Normalizes PZ Build 42 SP (AmbientStreamManager / OnWorldSound Alarm) and
-- Dedicated MP (AmbientSoundManager / OnAmbientSound "burglar2") events into
-- identical typed, deduplicated signals.
-- Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}

local Util = require "PsychopatzCore/Collections/PC_Util"

local EngineSignals = PsychopatzCore.EngineSignals or {}
PsychopatzCore.EngineSignals = EngineSignals

EngineSignals.TYPES = {
    HOUSE_ALARM = "HOUSE_ALARM",
    WORLD_SOUND = "WORLD_SOUND",
    AMBIENT_META = "AMBIENT_META",
    DEVICE_TEXT = "DEVICE_TEXT",
    WEATHER_THUNDER = "WEATHER_THUNDER",
}

EngineSignals._subscribers = EngineSignals._subscribers or {}
EngineSignals._hooksInstalled = EngineSignals._hooksInstalled == true
EngineSignals._hookedEvents = EngineSignals._hookedEvents or {}
EngineSignals._dedupeMap = EngineSignals._dedupeMap or {}
EngineSignals._dedupeRing = EngineSignals._dedupeRing or {}
EngineSignals._dedupeHead = EngineSignals._dedupeHead or 0
EngineSignals._dedupeCap = 64

local ALARM_SAME_ORIGIN_PULSE_MS = 1500
local _dispatchScratch = {}
local ensureEventHooksForSignal

local function getTimestampNowMs()
    if type(getTimestampMs) == "function" then
        local t = tonumber(getTimestampMs())
        if t and t == t and t > 0 then
            return t
        end
    end
    return 0
end

local function compareSubscriber(left, right)
    if left.priority ~= right.priority then
        return left.priority < right.priority
    end
    return left.id < right.id
end

local function isFinite(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

function EngineSignals.GetWorldAgeHours()
    if type(getGameTime) == "function" then
        local gt = getGameTime()
        if gt and Util.hasMethod(gt, "getWorldAgeHours") then
            local hrs = tonumber(gt:getWorldAgeHours())
            if isFinite(hrs) then
                return math.max(0, hrs)
            end
        end
    end
    return 0
end

local function isDuplicateAlarm(key, origin, nowMs)
    if not key then return false end
    local existing = EngineSignals._dedupeMap[key]
    if existing then
        if existing.origin ~= origin then
            return true
        end
        if nowMs > 0 and existing.atMs > 0 and (nowMs - existing.atMs) >= ALARM_SAME_ORIGIN_PULSE_MS then
            existing.atMs = nowMs
            return false
        end
        return true
    end
    local cap = EngineSignals._dedupeCap
    local head = (EngineSignals._dedupeHead % cap) + 1
    EngineSignals._dedupeHead = head
    local evicted = EngineSignals._dedupeRing[head]
    if evicted ~= nil then
        EngineSignals._dedupeMap[evicted] = nil
    end
    EngineSignals._dedupeRing[head] = key
    EngineSignals._dedupeMap[key] = {
        origin = origin,
        atMs = nowMs,
    }
    return false
end

local function alarmDedupeKey(x, y, worldHours)
    local qx = math.floor((tonumber(x) or 0) / 8)
    local qy = math.floor((tonumber(y) or 0) / 8)
    local qMinute = math.floor((tonumber(worldHours) or 0) * 60)
    return "HOUSE_ALARM:" .. tostring(qx) .. ":" .. tostring(qy) .. ":" .. tostring(qMinute)
end

local function classifyAmbientCategory(lowerName)
    if string.find(lowerName, "burglar", 1, true)
        or string.find(lowerName, "alarm", 1, true)
    then
        return "house_alarm"
    end
    if string.find(lowerName, "gun", 1, true)
        or string.find(lowerName, "shot", 1, true)
        or string.find(lowerName, "rifle", 1, true)
        or string.find(lowerName, "pistol", 1, true)
    then
        return "gunshot"
    end
    if string.find(lowerName, "scream", 1, true)
        or string.find(lowerName, "woman", 1, true)
        or string.find(lowerName, "man", 1, true)
    then
        return "scream"
    end
    if string.find(lowerName, "heli", 1, true)
        or string.find(lowerName, "chopper", 1, true)
    then
        return "helicopter"
    end
    if string.find(lowerName, "dog", 1, true)
        or string.find(lowerName, "wolf", 1, true)
    then
        return "animal"
    end
    if string.find(lowerName, "explos", 1, true) then
        return "explosion"
    end
    return "ambient"
end

local function isAlarmClassName(cls)
    if type(cls) ~= "string" or cls == "" then
        return false
    end
    local lower = string.lower(cls)
    return lower == "alarm"
        or string.sub(lower, -6) == ".alarm"
        or string.find(lower, "burglaralarm", 1, true) ~= nil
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
    if count > 1 then
        Util.sort(_dispatchScratch, compareSubscriber)
    end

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

function EngineSignals.HandleWorldSound(x, y, z, radius, volume, source)
    local nowHours = EngineSignals.GetWorldAgeHours()
    local cls = Util.className(source)
    if isAlarmClassName(cls) then
        local key = alarmDedupeKey(x, y, nowHours)
        if isDuplicateAlarm(key, "OnWorldSound", getTimestampNowMs()) then
            return 0, "deduped"
        end
        return EngineSignals.Emit("HOUSE_ALARM", {
            x = tonumber(x) or 0,
            y = tonumber(y) or 0,
            z = tonumber(z) or 0,
            radius = tonumber(radius) or 0,
            volume = tonumber(volume) or 0,
            soundName = "burglar2",
            category = "house_alarm",
            sourceClass = cls,
            source = source,
            origin = "OnWorldSound",
            worldAgeHours = nowHours,
        })
    end
    return EngineSignals.Emit("WORLD_SOUND", {
        x = tonumber(x) or 0,
        y = tonumber(y) or 0,
        z = tonumber(z) or 0,
        radius = tonumber(radius) or 0,
        volume = tonumber(volume) or 0,
        sourceClass = cls,
        source = source,
        origin = "OnWorldSound",
        worldAgeHours = nowHours,
    })
end

function EngineSignals.HandleAmbientSound(name, x, y)
    local nowHours = EngineSignals.GetWorldAgeHours()
    local soundName = tostring(name or "")
    local lower = string.lower(soundName)
    local category = classifyAmbientCategory(lower)
    if category == "house_alarm" then
        local key = alarmDedupeKey(x, y, nowHours)
        if isDuplicateAlarm(key, "OnAmbientSound", getTimestampNowMs()) then
            return 0, "deduped"
        end
        return EngineSignals.Emit("HOUSE_ALARM", {
            x = tonumber(x) or 0,
            y = tonumber(y) or 0,
            z = 0,
            radius = 0,
            volume = 0,
            soundName = soundName,
            category = "house_alarm",
            sourceClass = "AmbientSound",
            origin = "OnAmbientSound",
            worldAgeHours = nowHours,
        })
    end
    return EngineSignals.Emit("AMBIENT_META", {
        x = tonumber(x) or 0,
        y = tonumber(y) or 0,
        z = 0,
        soundName = soundName,
        category = category,
        origin = "OnAmbientSound",
        worldAgeHours = nowHours,
    })
end

function EngineSignals.HandleDeviceText(guid, codes, x, y, z, line, device)
    return EngineSignals.Emit("DEVICE_TEXT", {
        guid = guid,
        codes = codes,
        x = tonumber(x) or 0,
        y = tonumber(y) or 0,
        z = tonumber(z) or 0,
        line = tostring(line or ""),
        device = device,
        origin = "OnDeviceText",
        worldAgeHours = EngineSignals.GetWorldAgeHours(),
    })
end

function EngineSignals.HandleThunderEvent(x, y, doStrike, doLightning, doRumble)
    return EngineSignals.Emit("WEATHER_THUNDER", {
        x = tonumber(x) or 0,
        y = tonumber(y) or 0,
        z = 0,
        doStrike = doStrike == true,
        doLightning = doLightning == true,
        doRumble = doRumble == true,
        origin = "OnThunderEvent",
        worldAgeHours = EngineSignals.GetWorldAgeHours(),
    })
end

function EngineSignals.Subscribe(signalType, id, fn, priority)
    signalType = tostring(signalType or "")
    id = tostring(id or "")
    if signalType == "" or id == "" or type(fn) ~= "function" then
        return false
    end
    local bucket = EngineSignals._subscribers[signalType]
    if not bucket then
        bucket = {}
        EngineSignals._subscribers[signalType] = bucket
    end
    bucket[id] = {
        id = id,
        fn = fn,
        priority = tonumber(priority) or 100,
    }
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
    if opts and opts.clearSubscribers == true then
        Util.clearTable(EngineSignals._subscribers)
    end
    if opts and opts.resetHooks == true then
        EngineSignals._hooksInstalled = false
        Util.clearTable(EngineSignals._hookedEvents)
    end
    return true
end

local function addEventHook(eventName, fn)
    if EngineSignals._hookedEvents[eventName] then
        return true
    end
    local ev = Events and Events[eventName] or nil
    if ev and type(ev.Add) == "function" then
        ev.Add(fn)
        EngineSignals._hookedEvents[eventName] = true
        return true
    end
    return false
end

ensureEventHooksForSignal = function(signalType)
    if type(Events) ~= "table" then
        return false
    end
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
    elseif signalType == "*" then
        addEventHook("OnWorldSound", EngineSignals.HandleWorldSound)
        addEventHook("OnAmbientSound", EngineSignals.HandleAmbientSound)
        addEventHook("OnDeviceText", EngineSignals.HandleDeviceText)
        addEventHook("OnThunderEvent", EngineSignals.HandleThunderEvent)
    end
    EngineSignals._hooksInstalled = true
    return true
end

function EngineSignals.InstallHooks(opts)
    if type(Events) ~= "table" then
        return false
    end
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
