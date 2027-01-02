-- Unified cached source of truth for Project Zomboid world-age hours,
-- clock time-of-day, time bands, and night/curfew windows across PsychopatzCore
-- and all adopting mods (ProjectHoomans, DynamicTrading).
-- Avoids repeated Java GameTime JNI calls per tick; 0 bytes persisted.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next()).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.WorldClock = PsychopatzCore.WorldClock or {}

local Clock = PsychopatzCore.WorldClock

Clock.VERSION = 1
Clock.CACHE_TTL_MS = 250
Clock.WORK_SECONDS_PER_GAME_HOUR = 150
Clock.MAX_ABSTRACT_CATCHUP_HOURS = 24
Clock.CAMP_START_HOUR = 19
Clock.SLEEP_CURFEW_HOUR = 23
Clock.NIGHT_END_HOUR = 6
Clock.DAWN_START_HOUR = 5
Clock.DAY_START_HOUR = 8
Clock.DUSK_START_HOUR = 17
Clock.NIGHT_START_HOUR = 21

local cachedSnapshot = nil
local cachedAtMs = -1
local testWorldAgeHours = nil

local function isFinite(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function nowMs(override)
    if override ~= nil then
        local n = tonumber(override)
        return isFinite(n) and n or 0
    end
    if type(getTimeInMillis) == "function" then
        local n = tonumber(getTimeInMillis())
        if isFinite(n) then return n end
    end
    if type(getTimestampMs) == "function" then
        local n = tonumber(getTimestampMs())
        if isFinite(n) then return n end
    end
    return 0
end

local function normalizeHour(hour)
    local h = tonumber(hour)
    if not isFinite(h) then return 12 end
    h = h % 24
    if h < 0 then h = h + 24 end
    return h
end

local function computeBand(hour)
    hour = normalizeHour(hour)
    if hour >= Clock.DAWN_START_HOUR and hour < Clock.DAY_START_HOUR then
        return "dawn"
    end
    if hour >= Clock.DUSK_START_HOUR and hour < Clock.NIGHT_START_HOUR then
        return "dusk"
    end
    if hour < Clock.DAWN_START_HOUR or hour >= Clock.NIGHT_START_HOUR then
        return "night"
    end
    return "day"
end

local function isNightCamp(hour)
    hour = normalizeHour(hour)
    return hour >= Clock.CAMP_START_HOUR or hour < Clock.NIGHT_END_HOUR
end

local function isSleepCurfew(hour)
    hour = normalizeHour(hour)
    return hour >= Clock.SLEEP_CURFEW_HOUR or hour < Clock.NIGHT_END_HOUR
end

local function sampleFromEngine(now)
    local gt = type(getGameTime) == "function" and getGameTime() or nil
    local worldAgeHours = 0
    local tod = nil
    local available = false

    if gt then
        if PC_Util.hasMethod(gt, "getWorldAgeHours") then
            local val = tonumber(gt:getWorldAgeHours())
            if isFinite(val) then
                worldAgeHours = math.max(0, val)
                available = true
            end
        end
        if PC_Util.hasMethod(gt, "getTimeOfDay") then
            local val = tonumber(gt:getTimeOfDay())
            if isFinite(val) then
                tod = normalizeHour(val)
                available = true
            end
        end
        if tod == nil and PC_Util.hasMethod(gt, "getHour") then
            local h = tonumber(gt:getHour())
            local m = PC_Util.hasMethod(gt, "getMinutes") and tonumber(gt:getMinutes()) or 0
            if isFinite(h) then
                tod = normalizeHour(h + (isFinite(m) and m or 0) / 60)
                available = true
            end
        end
    end

    if tod == nil then
        tod = normalizeHour(worldAgeHours)
    end

    local wholeHour = math.floor(tod)
    local minute = math.max(0, math.min(59, math.floor((tod - wholeHour) * 60 + 0.5)))

    local snap = cachedSnapshot or {}
    snap.available = available
    snap.sampledAtMs = now
    snap.worldAgeHours = worldAgeHours
    snap.timeOfDay = tod
    snap.hour = wholeHour
    snap.minute = minute
    snap.band = computeBand(tod)
    snap.isNightCamp = isNightCamp(tod)
    snap.isSleepCurfew = isSleepCurfew(tod)
    snap.isNight = (tod >= Clock.NIGHT_START_HOUR or tod < Clock.DAWN_START_HOUR)

    cachedSnapshot = snap
    cachedAtMs = now
    return snap
end

function Clock.SetTestWorldAgeHours(hours)
    if hours == nil then
        testWorldAgeHours = nil
    else
        local n = tonumber(hours)
        testWorldAgeHours = isFinite(n) and n or nil
    end
    cachedSnapshot = nil
    cachedAtMs = -1
end

function Clock.Invalidate()
    cachedSnapshot = nil
    cachedAtMs = -1
end

function Clock.Reset()
    testWorldAgeHours = nil
    cachedSnapshot = nil
    cachedAtMs = -1
end

function Clock.Snapshot(now, force)
    if testWorldAgeHours ~= nil then
        local tod = normalizeHour(testWorldAgeHours)
        local wholeHour = math.floor(tod)
        local minute = math.max(0, math.min(59,
            math.floor((tod - wholeHour) * 60 + 0.5)))
        return {
            available = true,
            sampledAtMs = nowMs(now),
            worldAgeHours = testWorldAgeHours,
            timeOfDay = tod,
            hour = wholeHour,
            minute = minute,
            band = computeBand(tod),
            isNightCamp = isNightCamp(tod),
            isSleepCurfew = isSleepCurfew(tod),
            isNight = (tod >= Clock.NIGHT_START_HOUR or tod < Clock.DAWN_START_HOUR),
        }
    end
    local t = nowMs(now)
    if not force
        and cachedSnapshot ~= nil
        and t > 0
        and cachedAtMs > 0
        and t >= cachedAtMs
        and (t - cachedAtMs) < (tonumber(Clock.CACHE_TTL_MS) or 250)
    then
        return cachedSnapshot
    end
    return sampleFromEngine(t)
end

function Clock.GetWorldAgeHours(now, force)
    if testWorldAgeHours ~= nil then
        return testWorldAgeHours, true
    end
    local snap = Clock.Snapshot(now, force)
    return snap.worldAgeHours, snap.available == true
end

function Clock.ElapsedWorkSeconds(previousHours, currentHours, previousMs,
    currentMs, maxFallbackSeconds)
    if currentHours ~= nil then
        if previousHours == nil then
            return 0, currentHours, true
        end
        local maxHours = tonumber(Clock.MAX_ABSTRACT_CATCHUP_HOURS) or 24
        local deltaHours = math.max(0, math.min(maxHours,
            (tonumber(currentHours) or 0) - (tonumber(previousHours) or 0)))
        local rate = tonumber(Clock.WORK_SECONDS_PER_GAME_HOUR) or 150
        return deltaHours * rate, currentHours, true
    end
    local cap = tonumber(maxFallbackSeconds) or 10
    local prev = tonumber(previousMs) or tonumber(currentMs) or 0
    local curr = tonumber(currentMs) or prev
    return math.max(0, math.min(cap, (curr - prev) / 1000)), nil, false
end

function Clock.GetTimeOfDay(now, force)
    return Clock.Snapshot(now, force).timeOfDay
end

function Clock.GetTimeBand(hourOverride, now)
    if hourOverride ~= nil then
        return computeBand(hourOverride)
    end
    return Clock.Snapshot(now).band
end

function Clock.IsNightCampHour(hourOverride, now)
    if hourOverride ~= nil then
        return isNightCamp(hourOverride)
    end
    return Clock.Snapshot(now).isNightCamp
end

function Clock.IsSleepCurfewHour(hourOverride, now)
    if hourOverride ~= nil then
        return isSleepCurfew(hourOverride)
    end
    return Clock.Snapshot(now).isSleepCurfew
end

function Clock.NightRemainingHours(hourOverride, now)
    local tod = hourOverride ~= nil
        and normalizeHour(hourOverride)
        or Clock.GetTimeOfDay(now)
    if tod >= Clock.CAMP_START_HOUR then
        return (24 - tod) + Clock.NIGHT_END_HOUR
    end
    if tod < Clock.NIGHT_END_HOUR then
        return Clock.NIGHT_END_HOUR - tod
    end
    return 0
end

function Clock.NightCycleKey(worldAgeHours, timeOfDay, now)
    local snap = (worldAgeHours == nil or timeOfDay == nil) and Clock.Snapshot(now) or nil
    local hours = tonumber(worldAgeHours) or (snap and snap.worldAgeHours) or 0
    local tod = timeOfDay ~= nil and normalizeHour(timeOfDay) or (snap and snap.timeOfDay) or 0
    local remaining = Clock.NightRemainingHours(tod)
    local dawnWorldHour = hours + remaining
    local cycleKey = math.floor(dawnWorldHour / 24 + 0.5)
    return cycleKey, dawnWorldHour
end

if Events and not Clock._eventsHooked then
    Clock._eventsHooked = true
    if Events.OnMainMenuEnter and type(Events.OnMainMenuEnter.Add) == "function" then
        Events.OnMainMenuEnter.Add(Clock.Reset)
    end
    if Events.OnResetLua and type(Events.OnResetLua.Add) == "function" then
        Events.OnResetLua.Add(Clock.Reset)
    end
end

return Clock
