-- Shared, performant, radio-agnostic animated weather overlay for Conversation
-- surfaces (PsychopatzConversationSquadStage & PsychopatzConversationPortrait).
-- Zero per-frame table allocations, zero hot-path pcalls, Kahlua2-safe Lua 5.1.
-- Supports ALL PsychopatzEnvironment weather states:
--   * Rain / Drizzle / Heavy rain (wind-slanted 2-segment streaks)
--   * Thunderstorm (max rain + jagged lightning bolt + soft flash pulse)
--   * Tropical storm (near-horizontal lashed rain + fast storm mist)
--   * Snow / Blizzard (swaying flakes + horizontal wind-whipped snow bands)
--   * Fog (layered drifting haze bands)
--   * High wind gusts (dry dust/air streak wisps)
--   * Cold frost edge tint (<= 4 C)

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Conversation = PsychopatzCore.Conversation
local Atmosphere = Conversation.Atmosphere or {}
Conversation.Atmosphere = Atmosphere

Atmosphere.REFRESH_MS = 2000
Atmosphere.MAX_DROPS = 32
Atmosphere.MAX_FLAKES = 28
Atmosphere.MAX_WISPS = 6
Atmosphere.MAX_FOG_BANDS = 3
Atmosphere.MAX_DT_SECONDS = 0.05

local Environment
local function environmentService()
    if Environment then return Environment end
    local env = PsychopatzCore and PsychopatzCore.Environment or nil
    if env and type(env.Get) == "function" then Environment = env; return Environment end
    local ok, loaded = pcall(require, "PsychopatzCore/World/PsychopatzEnvironment")
    if ok and type(loaded) == "table" then Environment = loaded end
    return Environment
end

local function nowMillis()
    return (getTimeInMillis and tonumber(getTimeInMillis())) or 0
end

local function createDropPool()
    local pool = {}
    for i = 1, Atmosphere.MAX_DROPS do
        pool[i] = {
            x = (i * 0.61803398875) % 1,
            y = (i * 0.38196601125) % 1,
            speed = 1.05 + (i % 5) * 0.20,
            len = 8 + (i % 4) * 3,
            alpha = 0.18 + (i % 3) * 0.08,
        }
    end
    return pool
end

local function createFlakePool()
    local pool = {}
    for i = 1, Atmosphere.MAX_FLAKES do
        pool[i] = {
            x = (i * 0.7548776662) % 1,
            y = (i * 0.5698402909) % 1,
            speed = 0.14 + (i % 4) * 0.04,
            size = (i % 3 == 0) and 3 or 2,
            phase = i * 0.85,
            alpha = 0.28 + (i % 3) * 0.12,
        }
    end
    return pool
end

local function createWindWisps()
    local pool = {}
    for i = 1, Atmosphere.MAX_WISPS do
        pool[i] = {
            x = (i * 0.29) % 1,
            y = 0.18 + (i * 0.13) % 0.68,
            len = 26 + (i % 3) * 18,
            speed = 0.58 + (i % 4) * 0.16,
            alpha = 0.12 + (i % 2) * 0.06,
        }
    end
    return pool
end

local function createFogBands()
    return {
        { x = -0.10, yFrac = 0.38, wFrac = 0.62, hFrac = 0.22, speed = 0.018, alpha = 0.12 },
        { x = 0.45, yFrac = 0.52, wFrac = 0.70, hFrac = 0.26, speed = 0.012, alpha = 0.14 },
        { x = 0.18, yFrac = 0.24, wFrac = 0.54, hFrac = 0.18, speed = 0.022, alpha = 0.09 },
    }
end

local floor, min, max, sin = math.floor, math.min, math.max, math.sin

local function computeTintInto(dst, baseTint, env, exposure)
    local r = tonumber(baseTint and baseTint.r) or 0.85
    local g = tonumber(baseTint and baseTint.g) or 0.90
    local b = tonumber(baseTint and baseTint.b) or 0.95
    if type(env) ~= "table" or exposure == "remote" then
        dst.r, dst.g, dst.b = r, g, b
        return dst
    end
    local indoorScale = (exposure == "indoors") and 0.42 or 1.0
    local rain = tonumber(env.rainIntensity) or 0
    local fog = tonumber(env.fogIntensity) or 0
    if env.isStorm then
        r, g, b = r * (1 - 0.38 * indoorScale), g * (1 - 0.32 * indoorScale), b * (1 - 0.18 * indoorScale)
    elseif rain > 0.05 then
        local f = min(1, rain) * indoorScale
        r, g, b = r * (1 - 0.24 * f), g * (1 - 0.18 * f), b * (1 - 0.06 * f)
    end
    if exposure == "outdoors" and fog > 0.25 then
        local f = min(1, (fog - 0.25) / 0.75) * 0.30
        r, g, b = r + (0.78 - r) * f, g + (0.82 - g) * f, b + (0.86 - b) * f
    end
    if exposure == "indoors" and env.isNight then
        r, g, b = r * 0.90, g * 0.88, b * 0.92
    end
    dst.r = max(0.2, min(1, r))
    dst.g = max(0.2, min(1, g))
    dst.b = max(0.2, min(1, b))
    return dst
end

local function computeLabel(env, exposure)
    if exposure == "remote" or type(env) ~= "table" then return nil end
    if exposure == "indoors" then return env.isStorm and "SHELTER" or "INDOORS" end
    if env.isBlizzard then return "BLIZZARD" end
    if env.isTropicalStorm then return "TROPICAL STORM" end
    if env.isThunderStorm then return "THUNDERSTORM" end
    if env.isStorm then return "STORM" end
    if env.isSnowing then return "SNOW" end
    if env.isRaining then return "RAIN" end
    if env.isFoggy then return "FOG" end
    if env.isNight then return "NIGHT" end
    return nil
end

function Atmosphere.NewState()
    return {
        env = nil,
        exposure = "remote",
        effectiveTint = { r = 0.85, g = 0.90, b = 0.95 },
        label = nil,
        showFogVeil = false,
        showNightGlow = false,
        showDrops = false,
        showSnow = false,
        showWind = false,
        showFrost = false,
        isBlizzard = false,
        isThunder = false,
        isTropical = false,
        activeDrops = 0,
        activeFlakes = 0,
        drops = createDropPool(),
        flakes = createFlakePool(),
        wisps = createWindWisps(),
        fogBands = createFogBands(),
        flashAlpha = 0,
        boltXFrac = 0.36,
        nextFlashAt = 0,
        simTime = 0,
        lastRefreshAt = -1,
        lastStepAt = 0,
    }
end

function Atmosphere.Refresh(state, baseTint, spec, force)
    if type(state) ~= "table" then return nil end
    local now = nowMillis()
    if force ~= true and state.lastRefreshAt >= 0
        and now > 0 and (now - state.lastRefreshAt) < Atmosphere.REFRESH_MS
    then
        return state
    end
    state.lastRefreshAt = now

    local envSvc = environmentService()
    local exposure = (envSvc and type(envSvc.GetExposure) == "function")
        and envSvc.GetExposure(nil, spec)
        or ((type(spec) == "table" and tostring(spec.mode or "") == "radio") and "remote" or "outdoors")

    local hasExplicitEnv = type(spec) == "table" and type(spec.environment) == "table"
    local env = nil
    if exposure ~= "remote" or hasExplicitEnv then
        if envSvc and type(envSvc.Get) == "function" then
            env = hasExplicitEnv and envSvc.Get({ overrides = spec.environment }) or envSvc.Get(false)
        end
    end

    state.exposure = exposure
    state.env = env
    state.effectiveTint = computeTintInto(state.effectiveTint, baseTint, env, exposure)
    state.label = computeLabel(env, exposure)

    local rain = env and (tonumber(env.rainIntensity) or 0) or 0
    local snow = env and (tonumber(env.snowIntensity) or 0) or 0
    local wind = env and (tonumber(env.windIntensity) or 0) or 0
    local tempC = env and tonumber(env.temperatureC) or nil
    local outdoors = (exposure == "outdoors" and env ~= nil)
    local isBlizzard = outdoors and (env.isBlizzard == true)
    local isThunder = outdoors and (env.isThunderStorm == true or (env.isStorm == true and not isBlizzard))
    local isTropical = outdoors and (env.isTropicalStorm == true)
    local isSnow = outdoors and (isBlizzard or env.isSnowing == true or snow > 0.08)
    local shouldDrop = outdoors and not isSnow and (env.isRaining == true or isThunder or isTropical or rain > 0.05)

    state.isBlizzard = isBlizzard
    state.isThunder = isThunder
    state.isTropical = isTropical

    state.showFogVeil = outdoors and (env.isFoggy == true or isBlizzard or isTropical)
    state.showNightGlow = (exposure ~= "remote" and env ~= nil and env.isNight == true)
    state.showSnow = isSnow
    state.showDrops = shouldDrop
    state.showWind = outdoors and (wind >= 0.45 or isBlizzard or isTropical or isThunder)
    state.showFrost = outdoors and (tempC ~= nil and tempC <= 4.0)

    if shouldDrop then
        local scaled = math.floor(8 + math.min(1, rain) * (Atmosphere.MAX_DROPS - 8))
        if isThunder or isTropical then scaled = Atmosphere.MAX_DROPS end
        state.activeDrops = math.max(1, math.min(Atmosphere.MAX_DROPS, scaled))
    else
        state.activeDrops = 0
    end
    if isSnow then
        local scaled = math.floor(8 + math.min(1, math.max(snow, 0.25)) * (Atmosphere.MAX_FLAKES - 8))
        if isBlizzard then scaled = Atmosphere.MAX_FLAKES end
        state.activeFlakes = math.max(1, math.min(Atmosphere.MAX_FLAKES, scaled))
    else
        state.activeFlakes = 0
    end
    return state
end

local function stepWeather(state, env, dt)
    state.simTime = (state.simTime or 0) + dt
    local isTrop = state.isTropical == true
    local isBlizz = state.isBlizzard == true
    local isThunder = state.isThunder == true
    local wind = min(1.8, max(0.08, (tonumber(env.windIntensity) or 0.18) + (isThunder and 0.45 or 0) + (isTrop and 0.75 or 0) + (isBlizz and 0.65 or 0)))

    if state.showFogVeil then
        local bands = state.fogBands
        local fogMul = (isBlizz or isTrop) and 2.6 or 1.0
        for i = 1, #bands do
            local fb = bands[i]
            fb.x = fb.x + (fb.speed * fogMul + wind * 0.015) * dt
            if fb.x > 1.15 then fb.x = -fb.wFrac - 0.12 end
        end
    end
    if state.showWind then
        local wisps = state.wisps
        for i = 1, #wisps do
            local wp = wisps[i]
            wp.x = wp.x - (wp.speed + wind * 0.42) * dt
            if wp.x < -0.15 then
                wp.x = 1.08
                wp.y = 0.14 + ((wp.y + 0.23) % 0.72)
            end
        end
    end
    if state.showDrops and (state.activeDrops or 0) > 0 then
        local pool = state.drops
        local spdMul = isTrop and 1.45 or (isThunder and 1.25 or 1.0)
        for i = 1, state.activeDrops do
            local d = pool[i]
            d.y = d.y + d.speed * spdMul * dt
            d.x = d.x - d.speed * (0.14 + wind * 0.22) * dt
            if d.y > 1.04 then
                d.y = -0.06
                d.x = (d.x + 0.37) % 1.0
            elseif d.x < -0.02 then
                d.x = d.x + 1.04
            end
        end
    end
    if state.showSnow and (state.activeFlakes or 0) > 0 then
        local pool = state.flakes
        local blizzMul = isBlizz and 2.35 or 1.0
        for i = 1, state.activeFlakes do
            local f = pool[i]
            f.y = f.y + f.speed * blizzMul * dt
            f.x = f.x + (math.sin(state.simTime * 1.4 + f.phase) * 0.04 - wind * 0.12 * blizzMul) * dt
            if f.y > 1.03 then
                f.y = -0.04
                f.x = (f.x + 0.43) % 1.0
            elseif f.x < -0.02 then
                f.x = f.x + 1.04
            elseif f.x > 1.02 then
                f.x = f.x - 1.04
            end
        end
    end
    -- Jagged lightning bolt & soft flash pulse during thunderstorms (zero strobe).
    if isThunder and state.exposure == "outdoors" then
        if state.flashAlpha > 0.002 then
            state.flashAlpha = math.max(0, state.flashAlpha - dt * 0.78)
        elseif state.simTime >= (state.nextFlashAt or 0) then
            state.flashAlpha = 0.20
            state.boltXFrac = 0.18 + ((math.floor(state.simTime * 13) % 7) * 0.10)
            state.nextFlashAt = state.simTime + 5.5 + (math.floor(state.simTime * 7) % 5)
        end
    else
        state.flashAlpha = 0
    end
end

function Atmosphere.StepAndDraw(panel, state, x, y, w, h, alpha, paused, options)
    if not panel or type(state) ~= "table" or alpha <= 0.001 then return end
    if state.exposure == "remote" then return end
    local env = state.env
    if not env then return end
    local now = nowMillis()
    if not paused and (state.showFogVeil or state.showDrops or state.showSnow or state.showWind or env.isStorm or env.isThunderStorm) then
        local dt = 0.016
        if state.lastStepAt > 0 and now >= state.lastStepAt then
            dt = math.min(Atmosphere.MAX_DT_SECONDS, (now - state.lastStepAt) / 1000)
        end
        state.lastStepAt = now
        stepWeather(state, env, dt)
    end
    local bottomOffset = (type(options) == "table" and tonumber(options.bottomOffset)) or 0
    local areaScale = (type(options) == "table" and tonumber(options.areaScale)) or 1.0
    if areaScale < 0.45 then areaScale = 0.45 elseif areaScale > 1.0 then areaScale = 1.0 end
    local drawH = max(16, h - bottomOffset)
    local yEnd, xEnd = y + drawH, x + w

    if state.showFogVeil then
        local fog = tonumber(env.fogIntensity) or 0
        local isBlizz = state.isBlizzard == true
        local fogAlpha = min(0.28, max(0, fog - 0.18) * 0.30 + (isBlizz and 0.14 or 0)) * alpha
        local fr, fg, fb_ = isBlizz and 0.84 or 0.72, isBlizz and 0.88 or 0.78, isBlizz and 0.94 or 0.80
        if fogAlpha > 0.001 then
            panel:drawRect(x, y, w, drawH, fogAlpha, fr, fg, fb_)
        end
        local bands = state.fogBands
        for i = 1, #bands do
            local fb = bands[i]
            local bx = x + floor(fb.x * w)
            local bw = floor(fb.wFrac * w)
            if bx < xEnd and (bx + bw) > x then
                panel:drawRect(bx, y + floor(fb.yFrac * drawH), bw, max(10, floor(fb.hFrac * drawH)), fb.alpha * alpha, fr, fg, fb_)
            end
        end
    end

    if state.showFrost then
        panel:drawRect(x, y, w, math.max(10, math.floor(drawH * 0.08)), alpha * 0.08, 0.78, 0.90, 1.0)
    end

    if state.showNightGlow and state.exposure == "indoors" then
        panel:drawRect(x, y, w, drawH, alpha * 0.08, 0.90, 0.60, 0.26)
    end

    -- Lightning flash + jagged multi-segment bolt in upper sky!
    if state.flashAlpha and state.flashAlpha > 0.003 then
        panel:drawRect(x, y, w, drawH, state.flashAlpha * alpha, 0.88, 0.93, 1.0)
        if state.flashAlpha > 0.09 then
            local bx = x + math.floor((state.boltXFrac or 0.36) * w)
            local segH = math.max(8, math.floor(drawH * 0.11))
            local ba = math.min(0.85, state.flashAlpha * 4.2 * alpha)
            panel:drawRect(bx, y, 2, segH, ba, 0.96, 0.98, 1.0)
            panel:drawRect(bx - 6, y + segH, 2, segH, ba * 0.92, 0.96, 0.98, 1.0)
            panel:drawRect(bx + 2, y + segH * 2, 2, segH, ba * 0.80, 0.92, 0.96, 1.0)
            panel:drawRect(bx - 4, y + segH * 3, 2, segH, ba * 0.62, 0.88, 0.94, 1.0)
        end
    end

    if state.showWind then
        local wisps = state.wisps
        for i = 1, #wisps do
            local wp = wisps[i]
            local wx = x + math.floor(wp.x * w)
            local wy = y + math.floor(wp.y * drawH)
            panel:drawRect(wx, wy, wp.len, 1, wp.alpha * alpha, 0.84, 0.88, 0.92)
        end
    end

    if state.showDrops and (state.activeDrops or 0) > 0 then
        local pool = state.drops
        local isTrop = state.isTropical == true
        local isThunder = state.isThunder == true
        local stormBoost = isTrop and 1.45 or (isThunder and 1.35 or 1.0)
        local slant = isTrop and -4 or (isThunder and -2 or -1)
        local nDrops = max(1, floor(state.activeDrops * areaScale + 0.5))
        for i = 1, nDrops do
            local d = pool[i]
            local dy = y + floor(d.y * drawH)
            if dy >= y and dy < yEnd then
                local len = min(d.len, yEnd - dy)
                if len > 0 then
                    local dx = x + floor(d.x * w)
                    local half = max(1, floor(len * 0.5))
                    local da = min(0.58, d.alpha * alpha * stormBoost)
                    panel:drawRect(dx, dy, 1, half, da, 0.72, 0.84, 0.96)
                    panel:drawRect(dx + slant, dy + half, 1, len - half, da * 0.82, 0.72, 0.84, 0.96)
                end
            end
        end
    end

    if state.showSnow and (state.activeFlakes or 0) > 0 then
        local pool = state.flakes
        local nFlakes = max(1, floor(state.activeFlakes * areaScale + 0.5))
        for i = 1, nFlakes do
            local f = pool[i]
            local fy = y + floor(f.y * drawH)
            if fy >= y and fy < yEnd then
                panel:drawRect(x + floor(f.x * w), fy, f.size, f.size, min(0.72, f.alpha * alpha), 0.92, 0.96, 1.0)
            end
        end
    end
end

return Atmosphere
