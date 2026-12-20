-- Shared, radio-agnostic atmosphere renderer for Conversation surfaces
-- (PsychopatzConversationSquadStage & PsychopatzConversationPortrait).
--
-- Consumes PsychopatzCore.Environment (single cached global snapshot +
-- exposure resolver) and uses a pre-allocated fixed raindrop pool with zero
-- per-frame table allocations. Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = PsychopatzCore.Conversation or {}

local Conversation = PsychopatzCore.Conversation
local Atmosphere = Conversation.Atmosphere or {}
Conversation.Atmosphere = Atmosphere

Atmosphere.REFRESH_MS = 2000
Atmosphere.MAX_DROPS = 28
Atmosphere.MAX_DT_SECONDS = 0.05

local Environment
local function environmentService()
    if Environment then return Environment end
    local env = PsychopatzCore and PsychopatzCore.Environment or nil
    if env and type(env.Get) == "function" then
        Environment = env
        return Environment
    end
    local ok, loaded = pcall(
        require,
        "PsychopatzCore/World/PsychopatzEnvironment"
    )
    if ok and type(loaded) == "table" then
        Environment = loaded
    end
    return Environment
end

local function nowMillis()
    if getTimeInMillis then
        local ok, val = pcall(getTimeInMillis)
        if ok and tonumber(val) then return tonumber(val) end
    end
    return 0
end

-- Deterministic initial layout in normalized [0..1] coordinates so drops start
-- distributed evenly without needing math.random seeding.
local function createDropPool()
    local pool = {}
    for i = 1, Atmosphere.MAX_DROPS do
        local seed = (i * 0.61803398875) % 1
        local seed2 = (i * 0.38196601125) % 1
        pool[i] = {
            x = seed,
            y = seed2,
            speed = 0.95 + (i % 5) * 0.18,
            len = 8 + (i % 4) * 3,
            alpha = 0.18 + (i % 3) * 0.08,
        }
    end
    return pool
end

local function computeTint(baseTint, env, exposure)
    local r = tonumber(baseTint and baseTint.r) or 0.85
    local g = tonumber(baseTint and baseTint.g) or 0.90
    local b = tonumber(baseTint and baseTint.b) or 0.95
    if type(env) ~= "table" or exposure == "remote" then
        return { r = r, g = g, b = b }
    end
    local indoorScale = (exposure == "indoors") and 0.42 or 1.0
    local rain = tonumber(env.rainIntensity) or 0
    local fog = tonumber(env.fogIntensity) or 0
    if env.isStorm then
        r = r * (1 - 0.38 * indoorScale)
        g = g * (1 - 0.32 * indoorScale)
        b = b * (1 - 0.18 * indoorScale)
    elseif rain > 0.05 then
        local f = math.min(1, rain) * indoorScale
        r = r * (1 - 0.24 * f)
        g = g * (1 - 0.18 * f)
        b = b * (1 - 0.06 * f)
    end
    if exposure == "outdoors" and fog > 0.25 then
        local f = math.min(1, (fog - 0.25) / 0.75) * 0.30
        r = r + (0.78 - r) * f
        g = g + (0.82 - g) * f
        b = b + (0.86 - b) * f
    end
    if exposure == "indoors" and env.isNight then
        r = r * 0.90
        g = g * 0.88
        b = b * 0.92
    end
    return {
        r = math.max(0.2, math.min(1, r)),
        g = math.max(0.2, math.min(1, g)),
        b = math.max(0.2, math.min(1, b)),
    }
end

local function computeLabel(env, exposure)
    if exposure == "remote" or type(env) ~= "table" then return nil end
    if exposure == "indoors" then
        if env.isStorm then return "SHELTER" end
        return "INDOORS"
    end
    if env.isBlizzard then return "BLIZZARD" end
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
        activeDrops = 0,
        drops = createDropPool(),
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

    -- Radio / remote feeds stay pure (no local player tint or drops) unless
    -- the caller explicitly passes `spec.environment`.
    local hasExplicitEnv = type(spec) == "table" and type(spec.environment) == "table"
    local env = nil
    if exposure ~= "remote" or hasExplicitEnv then
        if envSvc and type(envSvc.Get) == "function" then
            env = hasExplicitEnv
                and envSvc.Get({ overrides = spec.environment })
                or envSvc.Get(false)
        end
    end

    state.exposure = exposure
    state.env = env
    state.effectiveTint = computeTint(baseTint, env, exposure)
    state.label = computeLabel(env, exposure)
    state.showFogVeil = (exposure == "outdoors" and env ~= nil and env.isFoggy == true)
    state.showNightGlow = (exposure ~= "remote" and env ~= nil and env.isNight == true)

    local rain = env and (tonumber(env.rainIntensity) or 0) or 0
    local shouldDrop = (exposure == "outdoors"
        and env ~= nil
        and env.isRaining == true
        and env.isSnowing ~= true
        and rain > 0.05)
    state.showDrops = shouldDrop
    if shouldDrop then
        local scaled = math.floor(6 + math.min(1, rain) * (Atmosphere.MAX_DROPS - 6))
        if env.isStorm then scaled = Atmosphere.MAX_DROPS end
        state.activeDrops = math.max(1, math.min(Atmosphere.MAX_DROPS, scaled))
    else
        state.activeDrops = 0
    end
    return state
end

local function stepDrops(state, dt)
    local count = state.activeDrops or 0
    local pool = state.drops
    for i = 1, count do
        local d = pool[i]
        d.y = d.y + d.speed * dt
        d.x = d.x - d.speed * 0.14 * dt
        if d.y > 1.04 then
            d.y = -0.06
            d.x = ((d.x + 0.37) % 1.0)
        elseif d.x < -0.02 then
            d.x = d.x + 1.04
        end
    end
end

-- Draws fog haze veil, ambient night campfire/lantern glow (or dim interior
-- night tone), and intensity-scaled raindrop streaks directly behind 3D avatars.
function Atmosphere.StepAndDraw(panel, state, x, y, w, h, alpha, paused, options)
    if not panel or type(state) ~= "table" or alpha <= 0.001 then return end
    if state.exposure == "remote" then return end
    local env = state.env
    if not env then return end
    options = type(options) == "table" and options or nil
    local bottomOffset = tonumber(options and options.bottomOffset) or 0

    if state.showFogVeil then
        local fog = tonumber(env.fogIntensity) or 0
        local fogAlpha = math.min(0.28, math.max(0, fog - 0.25) * 0.36) * alpha
        if fogAlpha > 0.001 then
            panel:drawRect(x, y, w, h, fogAlpha, 0.72, 0.78, 0.80)
        end
    end

    if state.showNightGlow then
        local t = nowMillis()
        if state.exposure == "indoors" then
            -- Warm, subtle interior lantern tone (no outdoor campfire bloom).
            panel:drawRect(x, y, w, h, alpha * 0.10, 0.90, 0.60, 0.26)
        else
            local pulse = 0.88 + math.sin(t / 170) * 0.08 + math.sin(t / 310) * 0.04
            local glowW = math.floor(w * 0.52)
            local glowX = x + math.floor((w - glowW) * 0.5)
            local glowH = math.max(32, math.floor(h * 0.32))
            panel:drawRect(
                glowX, y + h - glowH - bottomOffset,
                glowW, glowH,
                alpha * 0.14 * pulse, 0.95, 0.50, 0.14
            )
            local coreW = math.floor(glowW * 0.55)
            local coreX = x + math.floor((w - coreW) * 0.5)
            local coreH = math.max(18, math.floor(glowH * 0.55))
            panel:drawRect(
                coreX, y + h - coreH - bottomOffset - 2,
                coreW, coreH,
                alpha * 0.18 * pulse, 1.0, 0.66, 0.22
            )
        end
    end

    if state.showDrops and (state.activeDrops or 0) > 0 then
        local now = nowMillis()
        if not paused then
            local dt = 0.016
            if state.lastStepAt > 0 and now >= state.lastStepAt then
                dt = math.min(Atmosphere.MAX_DT_SECONDS, (now - state.lastStepAt) / 1000)
            end
            state.lastStepAt = now
            stepDrops(state, dt)
        end
        local pool = state.drops
        local count = state.activeDrops
        local stormBoost = env.isStorm and 1.35 or 1.0
        for i = 1, count do
            local d = pool[i]
            local dx = x + math.floor(d.x * w)
            local dy = y + math.floor(d.y * h)
            local len = math.min(d.len, math.max(1, (y + h) - dy))
            if dy >= y and dy < (y + h) and len > 0 then
                panel:drawRect(dx, dy, 1, len, math.min(0.55, d.alpha * alpha * stormBoost), 0.72, 0.84, 0.94)
            end
        end
    end
end

return Atmosphere
