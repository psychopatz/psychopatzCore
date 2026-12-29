-- Weather, thunder, and electricity signal normalizer slice for PC_EngineSignals
-- (Boy-Scout <= 200 LOC). Kahlua2-safe Lua 5.1.

local Util = require "PsychopatzCore/Collections/PC_Util"

local Weather = {}

local function isFinite(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function readFlag(obj, methodName, fieldName)
    if obj == nil then return false end
    if Util.hasMethod(obj, methodName) then return obj[methodName](obj) == true end
    if type(obj) == "table" and fieldName ~= nil then return obj[fieldName] == true end
    return false
end

local function readNum(obj, methodName, fieldName)
    if obj == nil then return nil end
    if Util.hasMethod(obj, methodName) then
        local v = tonumber(obj[methodName](obj))
        if isFinite(v) then return v end
    end
    if type(obj) == "table" and fieldName ~= nil then
        local v = tonumber(obj[fieldName])
        if isFinite(v) then return v end
    end
    return nil
end

local WEATHER_PHASE_ORIGINS = {
    start = "OnWeatherPeriodStart",
    stage = "OnWeatherPeriodStage",
    complete = "OnWeatherPeriodComplete",
    stop = "OnWeatherPeriodStop",
}

local PRECIP_STAGE_IDS = { [1] = true, [2] = true, [5] = true, [6] = true }

local _envMod
local function sharedEnvironment()
    if _envMod ~= nil then return _envMod or nil end
    local env = PsychopatzCore and PsychopatzCore.Environment or nil
    if env and type(env.ClassifyWeatherPeriod) == "function" then
        _envMod = env
        return env
    end
    local ok, loaded = pcall(require, "PsychopatzCore/World/PsychopatzEnvironment")
    _envMod = (ok and type(loaded) == "table") and loaded or false
    return _envMod or nil
end

function Weather.attach(EngineSignals)
    function EngineSignals.HandleThunderEvent(x, y, doStrike, doLightning, doRumble)
        return EngineSignals.Emit("WEATHER_THUNDER", {
            x = tonumber(x) or 0, y = tonumber(y) or 0, z = 0,
            doStrike = doStrike == true, doLightning = doLightning == true, doRumble = doRumble == true,
            origin = "OnThunderEvent", worldAgeHours = EngineSignals.GetWorldAgeHours(),
        })
    end

    function EngineSignals.HandleWeatherPeriod(phase, weatherPeriod, stage)
        phase = tostring(phase or "stage")
        local envSvc = sharedEnvironment()
        if envSvc and type(envSvc.Invalidate) == "function" then envSvc.Invalidate() end
        if envSvc and type(envSvc.ClassifyWeatherPeriod) == "function" then
            local c = envSvc.ClassifyWeatherPeriod(phase, weatherPeriod, stage, nil)
            return EngineSignals.Emit("WEATHER_PERIOD", {
                phase = c.phase, stageID = c.stageID, weather = c.weather, intensity = c.intensity or 0,
                isRaining = c.isRaining, isSnowing = c.isSnowing, isStorm = c.isStorm,
                isBlizzard = c.isBlizzard, isFog = c.isFog, weatherPeriod = weatherPeriod,
                origin = WEATHER_PHASE_ORIGINS[phase] or "OnWeatherPeriodStage",
                worldAgeHours = EngineSignals.GetWorldAgeHours(),
            })
        end
        local cm = type(getClimateManager) == "function" and getClimateManager() or nil
        local stageID = readNum(stage, "getStageID", "stageID") or readNum(weatherPeriod, "getCurrentStageID", "stageID")
        local strength = readNum(weatherPeriod, "getCurrentStrength", "strength")
            or (type(weatherPeriod) == "table" and tonumber(weatherPeriod.intensity) or nil)
        local precipFinal = readNum(weatherPeriod, "getPrecipitationFinal", "precipitationFinal") or 0
        local rainIntensity = readNum(cm, "getRainIntensity", "rainIntensity") or 0
        local snowIntensity = readNum(cm, "getSnowIntensity", "snowIntensity") or 0
        local fogIntensity = readNum(cm, "getFogIntensity", "fogIntensity") or 0
        local temperature = readNum(cm, "getTemperature", "temperature")

        local isBlizzard = readFlag(weatherPeriod, "isBlizzard", "isBlizzard")
            or readFlag(weatherPeriod, "hasBlizzard", "hasBlizzard") or (stageID == 7)
        local isTropical = readFlag(weatherPeriod, "isTropicalStorm", "isTropicalStorm")
            or readFlag(weatherPeriod, "hasTropical", "hasTropical") or (stageID == 8)
        local isThunder = readFlag(weatherPeriod, "isThunderStorm", "isThunderStorm")
            or readFlag(weatherPeriod, "hasStorm", "hasStorm") or (stageID == 3)
        local isStorm = isBlizzard or isTropical or isThunder
            or (type(weatherPeriod) == "table" and weatherPeriod.isStorm == true)

        local hasPrecip = (stageID ~= nil and PRECIP_STAGE_IDS[stageID] == true)
            or readFlag(weatherPeriod, "hasHeavyRain", "hasHeavyRain") or (precipFinal > 0.05)
        local isFreezing = (snowIntensity > 0.05) or (temperature ~= nil and temperature <= 0)
        local isSnowing = isBlizzard or (snowIntensity > 0.05) or (hasPrecip and isFreezing)
            or (type(weatherPeriod) == "table" and weatherPeriod.isSnowing == true)
        local isRaining = (rainIntensity > 0.05) or (hasPrecip and not isFreezing)
            or ((isTropical or isThunder) and not isFreezing)
            or (type(weatherPeriod) == "table" and weatherPeriod.isRaining == true)
        local isFog = (type(weatherPeriod) == "table" and weatherPeriod.isFog == true) or (fogIntensity > 0.25)

        local intensity = strength
        if intensity == nil then
            intensity = math.max(precipFinal, rainIntensity, snowIntensity, fogIntensity)
        elseif precipFinal > intensity then
            intensity = precipFinal
        end
        local ending = (phase == "complete" or phase == "stop")
        local weather = "clear"
        if not ending then
            if isBlizzard then weather = "blizzard"
            elseif isTropical or isStorm then weather = "storm"
            elseif isSnowing then weather = "snow"
            elseif isRaining then weather = "rain"
            elseif isFog then weather = "fog" end
        else
            isBlizzard, isStorm, isRaining, isSnowing, isFog, intensity = false, false, false, false, false, 0
        end

        return EngineSignals.Emit("WEATHER_PERIOD", {
            phase = phase, stageID = stageID, weather = weather, intensity = intensity or 0,
            isRaining = isRaining, isSnowing = isSnowing, isStorm = isStorm,
            isBlizzard = isBlizzard, isFog = isFog, weatherPeriod = weatherPeriod,
            origin = WEATHER_PHASE_ORIGINS[phase] or "OnWeatherPeriodStage",
            worldAgeHours = EngineSignals.GetWorldAgeHours(),
        })
    end

    function EngineSignals.HandleWeatherPeriodStart(wp) return EngineSignals.HandleWeatherPeriod("start", wp, nil) end
    function EngineSignals.HandleWeatherPeriodStage(wp, st) return EngineSignals.HandleWeatherPeriod("stage", wp, st) end
    function EngineSignals.HandleWeatherPeriodComplete(wp) return EngineSignals.HandleWeatherPeriod("complete", wp, nil) end
    function EngineSignals.HandleWeatherPeriodStop(wp) return EngineSignals.HandleWeatherPeriod("stop", wp, nil) end

    function EngineSignals.HandleElectricityChanged(square)
        local hydroPowerOn = nil
        if type(getWorld) == "function" then
            local world = getWorld()
            if world ~= nil and Util.hasMethod(world, "isHydroPowerOn") then
                hydroPowerOn = world:isHydroPowerOn() == true
            end
        end
        if hydroPowerOn == nil and type(square) == "table" and square.hydroPowerOn ~= nil then
            hydroPowerOn = square.hydroPowerOn == true
        end
        return EngineSignals.Emit("ELECTRICITY_CHANGED", {
            hydroPowerOn = hydroPowerOn,
            squareX = readNum(square, "getX", "x"),
            squareY = readNum(square, "getY", "y"),
            squareZ = readNum(square, "getZ", "z"),
            origin = "OnElectricityChanged",
            worldAgeHours = EngineSignals.GetWorldAgeHours(),
        })
    end
end

return Weather
