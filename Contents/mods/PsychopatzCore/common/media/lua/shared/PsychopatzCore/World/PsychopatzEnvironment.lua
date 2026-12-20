-- Unified world environment & exposure cache for PsychopatzCore.
--
-- Single source of truth for time-of-day, weather intensity, storm/snow/rain/fog
-- classification, and actor indoor/outdoor/remote exposure across all Core,
-- DynamicTrading, and ProjectHoomans systems.
--
-- Global snapshot is cached for DEFAULT_TTL_MS and invalidated immediately by
-- PC_EngineSignals WEATHER_PERIOD events so multiple subsystems never issue
-- redundant ClimateManager/GameTime Java calls. Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Environment = PsychopatzCore.Environment or {}

local Environment = PsychopatzCore.Environment

Environment.DEFAULT_TTL_MS = 2000
Environment.NIGHT_START_HOUR = 21.0
Environment.NIGHT_END_HOUR = 5.5
Environment.RAIN_THRESHOLD = 0.05
Environment.SNOW_THRESHOLD = 0.05
Environment.FOG_THRESHOLD = 0.25
Environment.WIND_THRESHOLD = 0.60
Environment.COLD_TEMP_C = 4.0
Environment.HOT_TEMP_C = 28.0

local PRECIP_STAGE_IDS = {
    [1] = true, -- STAGE_SHOWERS
    [2] = true, -- STAGE_HEAVY_PRECIP
    [5] = true, -- STAGE_MODERATE
    [6] = true, -- STAGE_DRIZZLE
}

local cachedSnapshot = nil
local cachedAtMs = -1

local function clamp(v, lo, hi)
    local n = tonumber(v) or lo
    if n < lo then return lo end
    if n > hi then return hi end
    return n
end

local function nowMillis()
    if getTimeInMillis then
        local ok, val = pcall(getTimeInMillis)
        if ok and tonumber(val) then return tonumber(val) end
    end
    return 0
end

local function safeMethod(obj, methodName, arg1, arg2)
    if obj == nil then return nil end
    local fn = obj[methodName]
    if type(fn) ~= "function" then return nil end
    local ok, val
    if arg2 ~= nil then
        ok, val = pcall(fn, obj, arg1, arg2)
    elseif arg1 ~= nil then
        ok, val = pcall(fn, obj, arg1)
    else
        ok, val = pcall(fn, obj)
    end
    if not ok then return nil end
    return val
end

local function readNum(obj, methodName, fieldName)
    local val = safeMethod(obj, methodName)
    if val ~= nil then
        local num = tonumber(val)
        if num ~= nil then return num end
    end
    if fieldName and type(obj) == "table" then
        return tonumber(obj[fieldName])
    end
    return nil
end

local function readFlag(obj, methodName, fieldName)
    local val = safeMethod(obj, methodName)
    if val == true then return true end
    if val == false then return false end
    if fieldName and type(obj) == "table" and obj[fieldName] ~= nil then
        return obj[fieldName] == true
    end
    return false
end

local function resolveTimeBand(hour)
    local h = tonumber(hour) or 12
    if h >= 5 and h < 7 then return "dawn" end
    if h >= 7 and h < 16 then return "sunrise" end
    if h >= 16 and h < 19 then return "sunset" end
    if h >= 19 and h < 21 then return "dusk" end
    return "twilight"
end

function Environment.ResolveTimeBand(hour)
    return resolveTimeBand(hour)
end

function Environment.Invalidate()
    cachedSnapshot = nil
    cachedAtMs = -1
end

-- Shared classifier used by both PC_EngineSignals (event payloads) and
-- Environment.Get (cached polling snapshot) so storm/rain/snow/fog never drift.
function Environment.ClassifyWeatherPeriod(phase, weatherPeriod, stage, cm)
    phase = tostring(phase or "stage")
    if cm == nil and type(getClimateManager) == "function" then
        local ok, value = pcall(getClimateManager)
        if ok then cm = value end
    end

    local stageID = readNum(stage, "getStageID", "stageID")
        or readNum(weatherPeriod, "getCurrentStageID", "stageID")
    local strength = readNum(weatherPeriod, "getCurrentStrength", "strength")
        or (type(weatherPeriod) == "table" and tonumber(weatherPeriod.intensity) or nil)
    local precipFinal = readNum(weatherPeriod, "getPrecipitationFinal", "precipitationFinal") or 0
    local rainIntensity = readNum(cm, "getRainIntensity", "rainIntensity") or 0
    local snowIntensity = readNum(cm, "getSnowIntensity", "snowIntensity") or 0
    local fogIntensity = readNum(cm, "getFogIntensity", "fogIntensity") or 0
    local windIntensity = readNum(cm, "getWindIntensity", "windIntensity") or 0
    local temperature = readNum(cm, "getTemperature", "temperature")

    local isBlizzard = readFlag(weatherPeriod, "isBlizzard", "isBlizzard")
        or readFlag(weatherPeriod, "hasBlizzard", "hasBlizzard")
        or (stageID == 7)
    local isTropical = readFlag(weatherPeriod, "isTropicalStorm", "isTropicalStorm")
        or readFlag(weatherPeriod, "hasTropical", "hasTropical")
        or (stageID == 8)
    local isThunder = readFlag(weatherPeriod, "isThunderStorm", "isThunderStorm")
        or readFlag(weatherPeriod, "hasStorm", "hasStorm")
        or (stageID == 3)
    local isStorm = isBlizzard or isTropical or isThunder
        or (type(weatherPeriod) == "table" and weatherPeriod.isStorm == true)

    local hasPrecipStage = stageID ~= nil and PRECIP_STAGE_IDS[stageID] == true
    local hasHeavyRain = readFlag(weatherPeriod, "hasHeavyRain", "hasHeavyRain")
    local hasPrecip = hasPrecipStage or hasHeavyRain or (precipFinal > Environment.RAIN_THRESHOLD)
    local isFreezing = (snowIntensity > Environment.SNOW_THRESHOLD)
        or (temperature ~= nil and temperature <= 0)

    local isSnowing = isBlizzard
        or (snowIntensity > Environment.SNOW_THRESHOLD)
        or readFlag(cm, "isSnowing", "isSnowing")
        or (hasPrecip and isFreezing)
        or (type(weatherPeriod) == "table" and weatherPeriod.isSnowing == true)
    local isRaining = (rainIntensity > Environment.RAIN_THRESHOLD)
        or (readFlag(cm, "isRaining", "isRaining") and not isFreezing)
        or (hasPrecip and not isFreezing)
        or ((isTropical or isThunder) and not isFreezing)
        or (type(weatherPeriod) == "table" and weatherPeriod.isRaining == true)
    local isFog = (type(weatherPeriod) == "table" and weatherPeriod.isFog == true)
        or (fogIntensity > Environment.FOG_THRESHOLD)

    local intensity = strength
    if intensity == nil then
        intensity = math.max(precipFinal, rainIntensity, snowIntensity, fogIntensity)
    elseif precipFinal > intensity then
        intensity = precipFinal
    end

    local ending = (phase == "complete" or phase == "stop")
    local weather = "clear"
    if not ending then
        if isBlizzard then
            weather = "blizzard"
        elseif isTropical or isStorm then
            weather = "storm"
        elseif isSnowing then
            weather = "snow"
        elseif isRaining then
            weather = "rain"
        elseif isFog then
            weather = "fog"
        end
    else
        isBlizzard = false
        isTropical = false
        isThunder = false
        isStorm = false
        isRaining = false
        isSnowing = false
        isFog = false
        intensity = 0
    end

    return {
        phase = phase,
        stageID = stageID,
        weather = weather,
        intensity = intensity or 0,
        rainIntensity = rainIntensity,
        snowIntensity = snowIntensity,
        precipIntensity = math.max(precipFinal, rainIntensity, snowIntensity),
        fogIntensity = fogIntensity,
        windIntensity = windIntensity,
        temperatureC = temperature,
        isRaining = isRaining,
        isSnowing = isSnowing,
        isStorm = isStorm,
        isBlizzard = isBlizzard,
        isThunderStorm = isThunder,
        isTropicalStorm = isTropical,
        isFog = isFog,
    }
end

local function computeWeatherTag(snap)
    if snap.isBlizzard then return "blizzard" end
    if snap.isStorm then return "storm" end
    if snap.isSnowing then return "snow" end
    if snap.isRaining then return "rain" end
    if snap.isFoggy then return "fog" end
    if (tonumber(snap.windIntensity) or 0) > Environment.WIND_THRESHOLD then return "wind" end
    if snap.temperatureC ~= nil then
        if snap.temperatureC <= Environment.COLD_TEMP_C then return "cold" end
        if snap.temperatureC >= Environment.HOT_TEMP_C then return "hot" end
    end
    return "clear"
end

local function buildSnapshot(overrides)
    overrides = type(overrides) == "table" and overrides or nil

    local gt = nil
    if getGameTime then
        local ok, value = pcall(getGameTime)
        if ok then gt = value end
    end
    local timeOfDay = overrides and tonumber(overrides.timeOfDay) or nil
    if timeOfDay == nil then timeOfDay = readNum(gt, "getTimeOfDay") end
    local hour = readNum(gt, "getHour")
    local minute = readNum(gt, "getMinutes")
    if timeOfDay == nil and hour ~= nil then
        timeOfDay = hour + (minute or 0) / 60
    end
    timeOfDay = tonumber(timeOfDay) or 12.0
    if hour == nil then hour = math.floor(timeOfDay) end
    if minute == nil then
        minute = math.floor((timeOfDay - math.floor(timeOfDay)) * 60 + 0.5)
    end
    local worldAgeHours = readNum(gt, "getWorldAgeHours") or 0

    local cm = nil
    if type(getClimateManager) == "function" then
        local ok, value = pcall(getClimateManager)
        if ok then cm = value end
    end
    local wp = nil
    if cm and type(cm.getWeatherPeriod) == "function" then
        local ok, value = pcall(cm.getWeatherPeriod, cm)
        if ok and value then
            local running = safeMethod(value, "isRunning")
            if running == nil or running == true then wp = value end
        end
    end

    local classified = Environment.ClassifyWeatherPeriod("stage", wp, nil, cm)
    local precipFallback = readNum(cm, "getPrecipitationIntensity") or 0
    local rainIntensity = overrides and tonumber(overrides.rainIntensity)
    if rainIntensity == nil then rainIntensity = classified.rainIntensity end
    if rainIntensity == 0 and precipFallback > 0 and not classified.isSnowing then
        rainIntensity = precipFallback
    end
    local snowIntensity = overrides and tonumber(overrides.snowIntensity)
    if snowIntensity == nil then snowIntensity = classified.snowIntensity end
    local fogIntensity = overrides and tonumber(overrides.fogIntensity)
    if fogIntensity == nil then fogIntensity = classified.fogIntensity end
    local windIntensity = overrides and tonumber(overrides.windIntensity)
    if windIntensity == nil then windIntensity = classified.windIntensity end
    local temperatureC = overrides and tonumber(overrides.temperatureC)
    if temperatureC == nil then temperatureC = classified.temperatureC end
    local season = safeMethod(cm, "getSeasonName")
    if season ~= nil then season = tostring(season) end

    local isBlizzard = classified.isBlizzard == true
    local isThunderStorm = classified.isThunderStorm == true
    local isTropicalStorm = classified.isTropicalStorm == true
    local isStorm = (overrides and overrides.isStorm ~= nil)
        and (overrides.isStorm == true)
        or (classified.isStorm == true)
    local isSnowing = (overrides and overrides.isSnowing ~= nil)
        and (overrides.isSnowing == true)
        or (classified.isSnowing == true)
        or (snowIntensity > Environment.SNOW_THRESHOLD)
    local isRaining = (overrides and overrides.isRaining ~= nil)
        and (overrides.isRaining == true)
        or (classified.isRaining == true)
        or (rainIntensity > Environment.RAIN_THRESHOLD)
    if isSnowing and not (overrides and overrides.isRaining == true) and rainIntensity <= Environment.RAIN_THRESHOLD then
        isRaining = false
    end
    local isFoggy = (fogIntensity > Environment.FOG_THRESHOLD)
    local precipIntensity = clamp(math.max(rainIntensity, snowIntensity, precipFallback), 0, 1)

    local snap = {
        timeOfDay = timeOfDay,
        hour = math.floor(hour) % 24,
        minute = math.max(0, math.min(59, math.floor(minute))),
        worldAgeHours = worldAgeHours,
        isNight = (timeOfDay >= Environment.NIGHT_START_HOUR
            or timeOfDay < Environment.NIGHT_END_HOUR),
        timeBand = resolveTimeBand(timeOfDay),
        rainIntensity = clamp(rainIntensity, 0, 1),
        snowIntensity = clamp(snowIntensity, 0, 1),
        precipIntensity = precipIntensity,
        fogIntensity = clamp(fogIntensity, 0, 1),
        windIntensity = clamp(windIntensity, 0, 1),
        temperatureC = temperatureC,
        isRaining = isRaining,
        isSnowing = isSnowing,
        isFoggy = isFoggy,
        isStorm = isStorm,
        isBlizzard = isBlizzard,
        isThunderStorm = isThunderStorm,
        isTropicalStorm = isTropicalStorm,
        season = season,
        source = cm and "climate_manager" or "unavailable",
    }
    snap.weatherTag = computeWeatherTag(snap)
    return snap
end

function Environment.Get(options)
    if type(options) == "table" and options.overrides ~= nil then
        return buildSnapshot(options.overrides)
    end
    local force = options == true or (type(options) == "table" and options.force == true)
    local ttl = (type(options) == "table" and tonumber(options.ttlMs)) or Environment.DEFAULT_TTL_MS
    local now = nowMillis()
    if not force and cachedSnapshot ~= nil and cachedAtMs >= 0 then
        if now == 0 or (now - cachedAtMs) < ttl then
            return cachedSnapshot
        end
    end
    cachedSnapshot = buildSnapshot(nil)
    cachedAtMs = now
    return cachedSnapshot
end

-- Resolves whether a scene or actor is "outdoors", "indoors", or "remote".
-- Radio-agnostic: relies only on generic spec fields (`sceneExposure`, `mode`,
-- `environment.isOutside`) and never checks mod-specific radio classes.
function Environment.GetExposure(actorOrPlayer, specOrOverrides)
    local spec = type(specOrOverrides) == "table" and specOrOverrides or nil
    if spec then
        local explicit = spec.sceneExposure
        if explicit == "outdoors" or explicit == "indoors" or explicit == "remote" then
            return explicit
        end
        if type(spec.environment) == "table" and spec.environment.isOutside ~= nil then
            return spec.environment.isOutside == true and "outdoors" or "indoors"
        end
        if tostring(spec.mode or "") == "radio" then
            return "remote"
        end
    end

    local actor = actorOrPlayer
        or (getSpecificPlayer and getSpecificPlayer(0))
        or (getPlayer and getPlayer() or nil)
    if actor then
        local sq = safeMethod(actor, "getCurrentSquare")
        if sq then
            local outside = safeMethod(sq, "isOutside")
            if outside == true then return "outdoors" end
            if outside == false then return "indoors" end
        end
        local actorOutside = safeMethod(actor, "isOutside")
        if actorOutside == true then return "outdoors" end
        if actorOutside == false then return "indoors" end
    end
    return "outdoors"
end

-- Opt-in per-character query for callers needing local fog/temperature
-- adjustments without polluting the shared global environment cache.
function Environment.GetForCharacter(chr, options)
    local base = Environment.Get(options)
    local out = {}
    for k, v in pairs(base) do out[k] = v end
    out.exposure = Environment.GetExposure(chr, options)
    if chr and type(getClimateManager) == "function" then
        local ok, cm = pcall(getClimateManager)
        if ok and cm then
            local fogForChar = safeMethod(cm, "getFogIntensityForCharacter", chr)
            if tonumber(fogForChar) ~= nil then
                out.fogIntensity = clamp(fogForChar, 0, 1)
                out.isFoggy = out.fogIntensity > Environment.FOG_THRESHOLD
            end
            local tempForChar = safeMethod(cm, "getAirTemperatureForCharacter", chr, false)
            if tonumber(tempForChar) ~= nil then
                out.temperatureC = tonumber(tempForChar)
            end
        end
    end
    return out
end

return Environment
