-- Audio & alarm signal normalizer slice for PC_EngineSignals (Boy-Scout <= 185 LOC).
-- Normalizes SP OnWorldSound and Dedicated MP OnAmbientSound alarm/ambient events
-- with bounded ring deduplication. Kahlua2-safe Lua 5.1.

local Util = require "PsychopatzCore/Collections/PC_Util"

local Audio = {}

local ALARM_SAME_ORIGIN_PULSE_MS = 1500

local function getTimestampNowMs()
    if type(getTimestampMs) == "function" then
        local t = tonumber(getTimestampMs())
        if t and t == t and t > 0 then return t end
    end
    return 0
end

local function isDuplicateAlarm(EngineSignals, key, origin, nowMs)
    if not key then return false end
    local existing = EngineSignals._dedupeMap[key]
    if existing then
        if existing.origin ~= origin then return true end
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
    if evicted ~= nil then EngineSignals._dedupeMap[evicted] = nil end
    EngineSignals._dedupeRing[head] = key
    EngineSignals._dedupeMap[key] = { origin = origin, atMs = nowMs }
    return false
end

local function alarmDedupeKey(x, y, worldHours)
    local qx = math.floor((tonumber(x) or 0) / 8)
    local qy = math.floor((tonumber(y) or 0) / 8)
    local qMinute = math.floor((tonumber(worldHours) or 0) * 60)
    return "HOUSE_ALARM:" .. tostring(qx) .. ":" .. tostring(qy) .. ":" .. tostring(qMinute)
end

local function classifyAmbientCategory(lowerName)
    if string.find(lowerName, "burglar", 1, true) or string.find(lowerName, "alarm", 1, true) then
        return "house_alarm"
    end
    if string.find(lowerName, "gun", 1, true) or string.find(lowerName, "shot", 1, true)
        or string.find(lowerName, "rifle", 1, true) or string.find(lowerName, "pistol", 1, true)
    then
        return "gunshot"
    end
    if string.find(lowerName, "scream", 1, true) or string.find(lowerName, "eaten", 1, true)
        or string.find(lowerName, "woman", 1, true) or string.find(lowerName, "man", 1, true)
    then
        return "scream"
    end
    if string.find(lowerName, "heli", 1, true) or string.find(lowerName, "chopper", 1, true) then
        return "helicopter"
    end
    if string.find(lowerName, "dog", 1, true) or string.find(lowerName, "wolf", 1, true) then
        return "animal"
    end
    if string.find(lowerName, "explos", 1, true) then return "explosion" end
    return "ambient"
end

local function isAlarmClassName(cls)
    if type(cls) ~= "string" or cls == "" then return false end
    local lower = string.lower(cls)
    return lower == "alarm"
        or string.sub(lower, -6) == ".alarm"
        or string.find(lower, "burglaralarm", 1, true) ~= nil
end

function Audio.attach(EngineSignals)
    function EngineSignals.HandleWorldSound(x, y, z, radius, volume, source)
        local nowHours = EngineSignals.GetWorldAgeHours()
        local cls = Util.className(source)
        if isAlarmClassName(cls) then
            local key = alarmDedupeKey(x, y, nowHours)
            if isDuplicateAlarm(EngineSignals, key, "OnWorldSound", getTimestampNowMs()) then
                return 0, "deduped"
            end
            return EngineSignals.Emit("HOUSE_ALARM", {
                x = tonumber(x) or 0, y = tonumber(y) or 0, z = tonumber(z) or 0,
                radius = tonumber(radius) or 0, volume = tonumber(volume) or 0,
                soundName = "burglar2", category = "house_alarm",
                sourceClass = cls, source = source,
                origin = "OnWorldSound", worldAgeHours = nowHours,
            })
        end
        return EngineSignals.Emit("WORLD_SOUND", {
            x = tonumber(x) or 0, y = tonumber(y) or 0, z = tonumber(z) or 0,
            radius = tonumber(radius) or 0, volume = tonumber(volume) or 0,
            sourceClass = cls, source = source,
            origin = "OnWorldSound", worldAgeHours = nowHours,
        })
    end

    function EngineSignals.HandleAmbientSound(name, x, y)
        local nowHours = EngineSignals.GetWorldAgeHours()
        local soundName = tostring(name or "")
        local category = classifyAmbientCategory(string.lower(soundName))
        if category == "house_alarm" then
            local key = alarmDedupeKey(x, y, nowHours)
            if isDuplicateAlarm(EngineSignals, key, "OnAmbientSound", getTimestampNowMs()) then
                return 0, "deduped"
            end
            return EngineSignals.Emit("HOUSE_ALARM", {
                x = tonumber(x) or 0, y = tonumber(y) or 0, z = 0,
                radius = 0, volume = 0, soundName = soundName,
                category = "house_alarm", sourceClass = "AmbientSound",
                origin = "OnAmbientSound", worldAgeHours = nowHours,
            })
        end
        return EngineSignals.Emit("AMBIENT_META", {
            x = tonumber(x) or 0, y = tonumber(y) or 0, z = 0,
            soundName = soundName, category = category,
            origin = "OnAmbientSound", worldAgeHours = nowHours,
        })
    end
end

return Audio
