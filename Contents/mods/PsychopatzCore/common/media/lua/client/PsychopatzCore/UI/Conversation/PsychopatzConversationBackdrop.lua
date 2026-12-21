-- Rule-Based 4-Wall Flat Layered 2.5D Stage Renderer for PsychopatzCore.
-- Zero PNG backdrops, zero duplicated props, zero skewed corner walls, zero allocs:
--   Z=0 (0.00x): Smooth sky / ceiling gradient from Environment + lightInfo
--   Z=1 (0.12-0.22x): Layered skyline/forest ridges, optional water horizon band,
--                     or adjacent exterior building facade (outdoors); OR 4 flat
--                     un-sheared back-wall panels + darkened side walls (indoors)
--   Z=2 (0.26x): Split doors (baseboard-flush) & windows (mid-wall + inset sky)
--   Z=3 (0.25-1.00x): Wall-to-wall horizon-to-foreground 3D perspective floor
--   Z=4/5 (0.30-0.66x): Grounded low foliage + trees + unique wing props w/ shadows
--   Z=6: Horizon mist, contrast veil, vignette, spotlight, Atmosphere weather.

require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackgrounds"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationAtmosphere"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop_Sampler"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = PsychopatzCore.Conversation or {}

local Conversation = PsychopatzCore.Conversation
local Backdrop = Conversation.Backdrop or {}
Conversation.Backdrop = Backdrop

Backdrop.REFRESH_MS, Backdrop.RESAMPLE_DISTANCE_TILES = 2000, 3
Backdrop.PORTRAIT_HALF_U, Backdrop.PORTRAIT_HALF_V = 4, 4
Backdrop.STAGE_HALF_U, Backdrop.STAGE_HALF_V = 5, 5
Backdrop.PORTRAIT_MAX_COMMANDS, Backdrop.STAGE_MAX_COMMANDS = 180, 180

local floor, ceil, max, min, abs, sin, sqrt = math.floor, math.ceil, math.max, math.min, math.abs, math.sin, math.sqrt
local EMPTY_OPTS, DEFAULT_TINT = {}, { r = 0.85, g = 0.90, b = 0.95 }
local SKY_STRIPS, CEIL_STRIPS, NEAR_Z = 10, 5, 0.45
-- Straighter, taller eye-level camera matched to back-to-front ry=8..0, rx=-9..9 (pad s=1.20).
-- Places seamY lower near actor ankles so buildings, walls, doors & rooms read full-scale!
local EYE_H, CAM_BACK, FAR_Z = 1.02, 3.40, 12.40
local FQ_STRIDE = Conversation.BackdropSampler.FLOOR_QUAD_STRIDE
local cachedEnvService = nil

local RIDGE_URBAN = { 0.28, 0.42, 0.42, 0.22, 0.56, 0.56, 0.34, 0.20, 0.48, 0.48, 0.30, 0.38 }
local RIDGE_FOREST = {
    0.26, 0.36, 0.48, 0.40, 0.30, 0.44, 0.58, 0.50, 0.34, 0.46, 0.38, 0.28,
    0.42, 0.54, 0.44, 0.32, 0.52, 0.60, 0.46, 0.34, 0.40, 0.48, 0.36, 0.28,
}
-- Pre-allocated deterministic star field (zero allocs per frame).
local STAR_POOL = {
    { x = 0.06, y = 0.14, s = 2, r = 1.9, p = 0.2 }, { x = 0.12, y = 0.30, s = 1, r = 2.6, p = 1.1 },
    { x = 0.19, y = 0.10, s = 2, r = 1.5, p = 2.4 }, { x = 0.25, y = 0.26, s = 1, r = 3.1, p = 0.7 },
    { x = 0.31, y = 0.18, s = 1, r = 2.1, p = 1.8 }, { x = 0.37, y = 0.08, s = 2, r = 1.7, p = 3.3 },
    { x = 0.43, y = 0.28, s = 1, r = 2.9, p = 0.4 }, { x = 0.48, y = 0.15, s = 1, r = 2.3, p = 2.1 },
    { x = 0.54, y = 0.09, s = 2, r = 1.4, p = 1.5 }, { x = 0.60, y = 0.24, s = 1, r = 2.7, p = 3.0 },
    { x = 0.66, y = 0.13, s = 2, r = 1.8, p = 0.9 }, { x = 0.72, y = 0.32, s = 1, r = 2.2, p = 2.6 },
    { x = 0.78, y = 0.11, s = 1, r = 3.0, p = 1.3 }, { x = 0.84, y = 0.22, s = 2, r = 1.6, p = 2.9 },
    { x = 0.90, y = 0.16, s = 1, r = 2.4, p = 0.5 }, { x = 0.95, y = 0.28, s = 1, r = 2.0, p = 1.7 },
    { x = 0.15, y = 0.42, s = 1, r = 2.5, p = 3.5 }, { x = 0.41, y = 0.40, s = 1, r = 1.9, p = 2.2 },
    { x = 0.63, y = 0.38, s = 1, r = 2.8, p = 0.6 }, { x = 0.87, y = 0.42, s = 1, r = 2.1, p = 1.9 },
}
local CLOUD_POOL = {
    { x = 0.08, y = 0.18, w = 0.20, h = 0.08, spd = 0.010 },
    { x = 0.42, y = 0.11, w = 0.24, h = 0.09, spd = 0.007 },
    { x = 0.78, y = 0.24, w = 0.18, h = 0.07, spd = 0.013 },
    { x = 1.12, y = 0.15, w = 0.22, h = 0.08, spd = 0.009 },
}
local TREE_LEFT = {
    { xFrac = 0.07, scale = 0.92, parallax = 0.34, fog = 0.14 },
    { xFrac = 0.21, scale = 0.72, parallax = 0.24, fog = 0.30 },
    { xFrac = 0.34, scale = 0.56, parallax = 0.16, fog = 0.44 },
}
local TREE_RIGHT = {
    { xFrac = 0.93, scale = 0.94, parallax = 0.34, fog = 0.14 },
    { xFrac = 0.79, scale = 0.72, parallax = 0.24, fog = 0.30 },
    { xFrac = 0.66, scale = 0.56, parallax = 0.16, fog = 0.44 },
}
local PROP_LEFT = {
    { xFrac = 0.08, scale = 0.78, depthFrac = 0.62, parallax = 0.56, fog = 0.04 },
    { xFrac = 0.19, scale = 0.64, depthFrac = 0.38, parallax = 0.38, fog = 0.15 },
    { xFrac = 0.31, scale = 0.52, depthFrac = 0.16, parallax = 0.24, fog = 0.28 },
}
local PROP_RIGHT = {
    { xFrac = 0.92, scale = 0.78, depthFrac = 0.62, parallax = 0.56, fog = 0.04 },
    { xFrac = 0.81, scale = 0.64, depthFrac = 0.38, parallax = 0.38, fog = 0.15 },
    { xFrac = 0.69, scale = 0.52, depthFrac = 0.16, parallax = 0.24, fog = 0.28 },
}
local POLE_LEFT = { { xFrac = 0.14, scale = 0.96, depthFrac = 0.14, parallax = 0.44, fog = 0.12 } }
local POLE_RIGHT = { { xFrac = 0.86, scale = 0.96, depthFrac = 0.14, parallax = 0.44, fog = 0.12 } }
local DECOR_LEFT = { { xFrac = 0.15, depthFrac = 0.18, parallax = 0.46, fog = 0.10 }, { xFrac = 0.29, depthFrac = 0.11, parallax = 0.36, fog = 0.16 }, { xFrac = 0.41, depthFrac = 0.07, parallax = 0.26, fog = 0.22 } }
local DECOR_RIGHT = { { xFrac = 0.85, depthFrac = 0.18, parallax = 0.46, fog = 0.10 }, { xFrac = 0.71, depthFrac = 0.11, parallax = 0.36, fog = 0.16 }, { xFrac = 0.59, depthFrac = 0.07, parallax = 0.26, fog = 0.22 } }
local FOLIAGE_LEFT = {
    { xFrac = 0.08, depthFrac = 0.34, parallax = 0.48, fog = 0.10 },
    { xFrac = 0.21, depthFrac = 0.18, parallax = 0.36, fog = 0.18 },
    { xFrac = 0.33, depthFrac = 0.10, parallax = 0.26, fog = 0.26 },
    { xFrac = 0.43, depthFrac = 0.26, parallax = 0.32, fog = 0.20 },
}
local FOLIAGE_RIGHT = {
    { xFrac = 0.92, depthFrac = 0.36, parallax = 0.48, fog = 0.10 },
    { xFrac = 0.79, depthFrac = 0.19, parallax = 0.36, fog = 0.18 },
    { xFrac = 0.67, depthFrac = 0.10, parallax = 0.26, fog = 0.26 },
    { xFrac = 0.57, depthFrac = 0.28, parallax = 0.32, fog = 0.20 },
}
-- Pre-allocated low procedural grass/clover tuft scatter for natural outdoor lawns (zero allocs!).
local LAWN_TUFT_POOL = {
    { x = 0.05, d = 0.12, h = 7, p = 0.30 }, { x = 0.11, d = 0.44, h = 9, p = 0.46 },
    { x = 0.17, d = 0.26, h = 8, p = 0.38 }, { x = 0.24, d = 0.56, h = 10, p = 0.52 },
    { x = 0.32, d = 0.16, h = 7, p = 0.30 }, { x = 0.40, d = 0.34, h = 8, p = 0.40 },
    { x = 0.48, d = 0.14, h = 6, p = 0.26 }, { x = 0.55, d = 0.38, h = 8, p = 0.42 },
    { x = 0.63, d = 0.18, h = 7, p = 0.32 }, { x = 0.72, d = 0.52, h = 10, p = 0.50 },
    { x = 0.79, d = 0.24, h = 8, p = 0.38 }, { x = 0.87, d = 0.42, h = 9, p = 0.46 },
    { x = 0.94, d = 0.14, h = 7, p = 0.30 },
}
local WINDOW_SLOTS = { 0.39, 0.16 }
local DOOR_SLOTS = { 0.61, 0.84 }

local function clamp(v, lo, hi) local n = tonumber(v) or lo; return n < lo and lo or (n > hi and hi or n) end
local function lerp(a, b, t) return a + (b - a) * t end
local function nowMillis() return (getTimeInMillis and tonumber(getTimeInMillis())) or 0 end
local function environmentService()
    if cachedEnvService then return cachedEnvService end
    local env = PsychopatzCore and PsychopatzCore.Environment or nil
    if env and type(env.Get) == "function" then cachedEnvService = env end
    return cachedEnvService
end
local function backgroundsService() return Conversation and Conversation.Backgrounds or nil end
local function atmosphereService() return Conversation and Conversation.Atmosphere or nil end
local function samplerService() return Conversation and Conversation.BackdropSampler or nil end

function Backdrop.IsPerformanceMode()
    local s = Conversation and Conversation.Settings or nil
    if s and type(s.IsStaticBackdropMode) == "function" then return s.IsStaticBackdropMode() == true end
    return (s and type(s.Get) == "function" and s.Get("staticBackdropPerformanceMode", false) == true) or false
end

local function isCustomRegisteredBackdrop(id)
    if not id or id == "" or id == "auto" then return false end
    local bgs = backgroundsService()
    if not bgs or (type(bgs.IsTimeBand) == "function" and bgs.IsTimeBand(id)) then return false end
    local def = bgs.registry and bgs.registry[tostring(id)] or nil
    return type(def) == "table" and def.isTimeBand ~= true and def.texture ~= nil
end

local function shouldLockAnchor(state, spec, isLiveEntity)
    if state.lockAnchor == true then return true end
    if type(spec) == "table" then
        if spec.lockBackdropAnchor == true or spec.abstract == true
            or spec.isAbstract == true or spec.sceneMode == "squad"
            or type(spec.sceneAnchor) == "table"
        then return true end
    end
    return not isLiveEntity
end

local function updateSkyPalette(pal, env)
    local h = tonumber(env and env.timeOfDay) or 14.0
    local tR, tG, tB, mR, mG, mB, hR, hG, hB
    if h >= 5.0 and h < 7.0 then
        local t = (h - 5.0) / 2.0
        tR, tG, tB, mR, mG, mB, hR, hG, hB = lerp(0.10,0.24,t), lerp(0.14,0.36,t), lerp(0.28,0.56,t), lerp(0.26,0.58,t), lerp(0.24,0.48,t), lerp(0.36,0.54,t), lerp(0.56,0.88,t), lerp(0.34,0.62,t), lerp(0.28,0.44,t)
    elseif h >= 7.0 and h < 16.0 then
        tR, tG, tB, mR, mG, mB, hR, hG, hB = 0.19, 0.39, 0.66, 0.38, 0.58, 0.78, 0.66, 0.76, 0.82
    elseif h >= 16.0 and h < 19.0 then
        local t = (h - 16.0) / 3.0
        tR, tG, tB, mR, mG, mB, hR, hG, hB = lerp(0.22,0.16,t), lerp(0.38,0.18,t), lerp(0.58,0.34,t), lerp(0.54,0.58,t), lerp(0.42,0.34,t), lerp(0.42,0.32,t), lerp(0.84,0.80,t), lerp(0.56,0.38,t), lerp(0.34,0.24,t)
    elseif h >= 19.0 and h < 21.0 then
        local t = (h - 19.0) / 2.0
        tR, tG, tB, mR, mG, mB, hR, hG, hB = lerp(0.14,0.05,t), lerp(0.14,0.07,t), lerp(0.26,0.14,t), lerp(0.26,0.09,t), lerp(0.18,0.12,t), lerp(0.28,0.20,t), lerp(0.46,0.16,t), lerp(0.24,0.20,t), lerp(0.20,0.28,t)
    else
        tR, tG, tB, mR, mG, mB, hR, hG, hB = 0.05, 0.07, 0.14, 0.09, 0.12, 0.22, 0.16, 0.20, 0.32
    end
    local overcast = 0
    if type(env) == "table" then
        overcast = math.max(clamp(env.rainIntensity or 0, 0, 1) * 0.72, clamp(env.fogIntensity or 0, 0, 1) * 0.65, (env.isStorm or env.isThunderStorm or env.isTropicalStorm or env.isBlizzard) and 0.88 or 0)
        if overcast > 0.05 then
            local gT, gM, gH = env.isNight and 0.10 or 0.30, env.isNight and 0.14 or 0.42, env.isNight and 0.20 or 0.54
            tR, tG, tB = lerp(tR, gT, overcast), lerp(tG, gT + 0.02, overcast), lerp(tB, gT + 0.04, overcast)
            mR, mG, mB = lerp(mR, gM, overcast), lerp(mG, gM + 0.02, overcast), lerp(mB, gM + 0.04, overcast)
            hR, hG, hB = lerp(hR, gH, overcast), lerp(hG, gH + 0.02, overcast), lerp(hB, gH + 0.04, overcast)
        end
    end
    -- Store continuous celestial state right inside skyPalette (zero per-frame allocs!).
    local starVis = 0
    if h >= 18.8 and h < 20.5 then starVis = (h - 18.8) / 1.7
    elseif h >= 20.5 or h < 4.8 then starVis = 1.0
    elseif h >= 4.8 and h < 6.2 then starVis = 1.0 - (h - 4.8) / 1.4 end
    pal.hour = h
    pal.overcast = overcast
    pal.starAlpha = clamp(starVis * (1.0 - overcast * 0.88), 0, 1)
    pal.sunAlpha = (h >= 5.2 and h <= 19.6) and clamp((1.0 - overcast * 0.82), 0, 1) or 0
    pal.moonAlpha = (h >= 19.0 or h <= 5.8) and clamp((1.0 - overcast * 0.78), 0, 1) or 0
    pal.wind = (type(env) == "table" and tonumber(env.windIntensity)) or 0.15
    pal.topR, pal.topG, pal.topB = clamp(tR, 0.02, 1), clamp(tG, 0.02, 1), clamp(tB, 0.04, 1)
    pal.midR, pal.midG, pal.midB = clamp(mR, 0.03, 1), clamp(mG, 0.03, 1), clamp(mB, 0.05, 1)
    pal.horR, pal.horG, pal.horB = clamp(hR, 0.04, 1), clamp(hG, 0.04, 1), clamp(hB, 0.06, 1)
end

function Backdrop.NewState()
    local atm = atmosphereService()
    return {
        backgroundID = "auto", resolvedBackgroundID = "twilight",
        staticTexture = nil, staticTextureID = nil, staticTint = DEFAULT_TINT, effectiveTint = DEFAULT_TINT,
        env = nil, envLabel = nil, exposure = "outdoors", resolvedMode = "static", snapshot = nil,
        skyPalette = { topR = 0.05, topG = 0.07, topB = 0.14, midR = 0.09, midG = 0.12, midB = 0.22, horR = 0.16, horG = 0.20, horB = 0.32 },
        atmosphereOpts = { bottomOffset = 0 }, anchor = nil, lockAnchor = false, hasLockedSnapshot = false,
        halfU = Backdrop.PORTRAIT_HALF_U, halfV = Backdrop.PORTRAIT_HALF_V, maxCommands = Backdrop.PORTRAIT_MAX_COMMANDS,
        lastPerfMode = nil, lastRefreshAt = -1, dirty = true,
        cloudPhase = 0, cloudLastMs = 0,
        atmosphereState = (atm and type(atm.NewState) == "function") and atm.NewState() or nil,
    }
end

function Backdrop.Configure(state, options)
    if type(state) ~= "table" then return state end
    options = type(options) == "table" and options or EMPTY_OPTS
    if options.backgroundID ~= nil then state.backgroundID = options.backgroundID end
    if options.anchor ~= nil or options.character ~= nil then state.anchor = options.anchor or options.character; state.hasLockedSnapshot = false end
    if options.lockAnchor ~= nil then state.lockAnchor = (options.lockAnchor == true) end
    if options.halfU ~= nil or options.halfX ~= nil then state.halfU = options.halfU or options.halfX end
    if options.halfV ~= nil or options.halfY ~= nil then state.halfV = options.halfV or options.halfY end
    if options.maxCommands ~= nil then state.maxCommands = options.maxCommands end
    state.dirty = true
    return state
end

function Backdrop.Invalidate(state)
    if type(state) ~= "table" then return end
    state.dirty, state.hasLockedSnapshot, state.lastRefreshAt = true, false, -1
    if state.snapshot then state.snapshot.floorQuadCount, state.snapshot.hasAnyAsset = 0, false end
end

local function resolveStaticAssets(state)
    local bgs, id = backgroundsService(), state.backgroundID
    if not id or id == "" or id == "auto" then id = (bgs and type(bgs.ForWorldHour) == "function" and bgs.ForWorldHour()) or "twilight" end
    local key = tostring(id)
    if state.resolvedBackgroundID == key and state.staticTextureID == key and state.staticTexture then return end
    state.resolvedBackgroundID = key
    local def = bgs and type(bgs.Get) == "function" and bgs.Get(id) or nil
    if def and def.texture and getTexture then state.staticTexture, state.staticTextureID = getTexture(def.texture), key
    else state.staticTexture, state.staticTextureID = nil, nil end
    state.staticTint = (def and def.tint) or DEFAULT_TINT
end

function Backdrop.Refresh(state, spec, force)
    if type(state) ~= "table" then return nil end
    local now, perfMode = nowMillis(), Backdrop.IsPerformanceMode()
    local modeChanged = (state.lastPerfMode ~= nil and state.lastPerfMode ~= perfMode)
    if force ~= true and state.dirty ~= true and not modeChanged
        and state.lastRefreshAt >= 0 and now > 0 and (now - state.lastRefreshAt) < Backdrop.REFRESH_MS
    then return state end
    state.lastPerfMode, state.lastRefreshAt = perfMode, now
    resolveStaticAssets(state)
    local atm = atmosphereService()
    if atm and type(atm.Refresh) == "function" then
        if not state.atmosphereState and type(atm.NewState) == "function" then state.atmosphereState = atm.NewState() end
        local aState = state.atmosphereState
        if aState then
            atm.Refresh(aState, state.staticTint, spec, force == true or state.dirty == true)
            state.env, state.exposure = aState.env, aState.exposure or "outdoors"
            state.effectiveTint, state.envLabel = aState.effectiveTint or state.staticTint, aState.label
        end
    end
    if perfMode or state.exposure == "remote" or isCustomRegisteredBackdrop(state.backgroundID) then
        state.resolvedMode, state.dirty = "static", false; return state
    end
    if state.hasLockedSnapshot and state.snapshot and state.snapshot.hasAnyAsset and not state.dirty then
        updateSkyPalette(state.skyPalette, state.env); state.resolvedMode = "environment"; return state
    end
    local sampler = samplerService()
    local anchorSq, cell, isLiveEntity = sampler.ResolveAnchorSquare(state.anchor, spec, environmentService())
    if not anchorSq then state.resolvedMode, state.dirty = "static", false; return state end
    local lock = shouldLockAnchor(state, spec, isLiveEntity)
    local ax = (type(anchorSq.getX) == "function") and math.floor(tonumber(anchorSq:getX()) or 0) or 0
    local ay = (type(anchorSq.getY) == "function") and math.floor(tonumber(anchorSq:getY()) or 0) or 0
    local az = (type(anchorSq.getZ) == "function") and math.floor(tonumber(anchorSq:getZ()) or 0) or 0
    local snap = state.snapshot
    local needsSample = (snap == nil) or (not snap.hasAnyAsset) or (state.dirty == true)
        or (not lock and (az ~= snap.anchorZ or math.max(math.abs(ax - snap.anchorX), math.abs(ay - snap.anchorY)) >= Backdrop.RESAMPLE_DISTANCE_TILES))
    if needsSample then
        snap = sampler.SamplePatch(anchorSq, cell, state.halfU, state.halfV, state.maxCommands, snap, state.env and state.env.isNight == true)
        state.snapshot = snap
    end
    if lock and snap and snap.hasAnyAsset then state.hasLockedSnapshot = true end
    updateSkyPalette(state.skyPalette, state.env)
    state.resolvedMode, state.dirty = (snap and snap.hasAnyAsset) and "environment" or "static", false
    return state
end

local function drawGradient(panel, x, y, w, h, alpha, strips, r1,g1,b1, r2,g2,b2, r3,g3,b3)
    local stripH = math.ceil(h / strips)
    for i = 0, strips - 1 do
        local sy = y + math.floor(i * h / strips)
        local sh = (i == strips - 1) and (y + h - sy) or math.max(1, stripH)
        local t = (strips > 1) and (i / (strips - 1)) or 0
        if r3 ~= nil then
            if t < 0.5 then local f = t * 2; panel:drawRect(x, sy, w, sh, alpha, lerp(r1,r2,f), lerp(g1,g2,f), lerp(b1,b2,f))
            else local f = (t - 0.5) * 2; panel:drawRect(x, sy, w, sh, alpha, lerp(r2,r3,f), lerp(g2,g3,f), lerp(b2,b3,f)) end
        else panel:drawRect(x, sy, w, sh, alpha, lerp(r1,r2,t), lerp(g1,g2,t), lerp(b1,b2,t)) end
    end
end

local function drawSkyline(panel, x, w, horizonY, skyH, panX, alpha, profile, r, g, b, parallax, heightMul, organic)
    local count = #profile
    local segW = max(organic and 26 or 34, ceil(w / (organic and (count * 1.15) or (count * 0.85)))) + 2
    local reps = ceil(w / segW) + 1
    local baseX = x - segW + (floor(panX * parallax) % segW)
    for i = 0, reps do
        local sh = max(10, floor(skyH * profile[(i % count) + 1] * heightMul))
        panel:drawRect(baseX + i * segW, horizonY - sh, segW + 1, sh + 2, alpha, r, g, b)
    end
end

-- Un-shear a single-face PZ wall sprite strictly inside [panelX..panelX+panelW, panelY..panelY+panelH].
-- Uses real packed oh (>=192 -> 2x) and clamps Y cleanly so side/back panels always line up.
local function drawUnshearedPanel(panel, asset, panelX, panelY, panelW, panelH, lr, lg, lb, alpha)
    local drawQuad = panel.drawTextureAllPoint
    if type(drawQuad) ~= "function" then
        if panel.drawTextureScaled then panel:drawTextureScaled(asset.tex, panelX, panelY, panelW, panelH, alpha, lr, lg, lb) end
        return
    end
    local oh = (asset.oh and asset.oh > 0) and asset.oh or (asset.th or 256)
    local ts = (oh >= 192) and 2 or 1
    local hw, hh, wh = 32 * ts, 16 * ts, 96 * ts
    local ox, oy, tw, th = asset.ox or 0, asset.oy or 0, asset.tw or hw, asset.th or (wh + hh * 2)
    local wallTop = math.max(0, oh - (wh + hh * 2))
    local isN = (asset.isNorth ~= false)
    local s1 = isN and ((ox - hw) / hw) or (1 - ox / hw)
    local s2 = isN and ((ox + tw - hw) / hw) or (1 - (ox + tw) / hw)
    local y1 = panelY + clamp((oy - wallTop - hh * s1) / wh, -0.02, 1.02) * panelH
    local y2 = panelY + clamp((oy - wallTop - hh * s2) / wh, -0.02, 1.02) * panelH
    local y3 = panelY + clamp((oy + th - wallTop - hh * s2) / wh, -0.02, 1.02) * panelH
    local y4 = panelY + clamp((oy + th - wallTop - hh * s1) / wh, -0.02, 1.02) * panelH
    drawQuad(panel, asset.tex, panelX, y1, panelX + panelW, y2, panelX + panelW, y3, panelX, y4, lr, lg, lb, alpha)
end

-- Straight, crisp, zero-skew architectural door locked strictly to [dx..dx+dW, dy..wallBotY].
local function drawCleanDoor(panel, door, dx, dy, dW, dH, wallBotY, alpha, lr, lg, lb, sky, isHouseExterior)
    local style = door.kind or "wood"
    -- Outer casing trim & house stoop/overhang.
    panel:drawRect(dx - 3, dy - 3, dW + 6, dH + 3, alpha * 0.90, lr * 0.18, lg * 0.18, lb * 0.20)
    if isHouseExterior then
        panel:drawRect(dx - 6, dy - 6, dW + 12, 5, alpha * 0.94, lr * 0.16, lg * 0.17, lb * 0.20)
        panel:drawRect(dx - 8, wallBotY - 3, dW + 16, 6, alpha * 0.94, lr * 0.54, lg * 0.54, lb * 0.52)
    end
    if style == "garage" then
        panel:drawRect(dx, dy, dW, dH, alpha * 0.98, lr * 0.62, lg * 0.62, lb * 0.60)
        for ry = dy + 5, wallBotY - 4, 6 do
            panel:drawRect(dx + 2, ry, dW - 4, 1, alpha * 0.36, 0.08, 0.08, 0.10)
        end
    elseif style == "glass" then
        panel:drawRect(dx, dy, dW, dH, alpha * 0.96, lr * 0.34, lg * 0.36, lb * 0.38)
        local gx, gy, gw, gh = dx + 4, dy + 4, math.max(8, dW - 8), math.max(12, dH - 12)
        drawGradient(panel, gx, gy, gw, gh, alpha * 0.96, 4, sky.topR,sky.topG,sky.topB, sky.horR,sky.horG,sky.horB)
        panel:drawRect(gx + 1, gy + 1, math.max(4, math.floor(gw * 0.38)), math.max(6, math.floor(gh * 0.55)), alpha * 0.18, 0.92, 0.96, 1.0)
        panel:drawRect(dx, dy + math.floor(dH * 0.56), dW, 3, alpha * 0.85, lr * 0.26, lg * 0.26, lb * 0.28)
    elseif style == "metal" then
        panel:drawRect(dx, dy, dW, dH, alpha * 0.98, lr * 0.44, lg * 0.46, lb * 0.48)
        panel:drawRect(dx + 3, dy + 3, dW - 6, dH - 6, alpha * 0.28, 0.04, 0.05, 0.06)
        panel:drawRect(dx + 2, dy + math.floor(dH * 0.50), dW - 4, 2, alpha * 0.35, 0.06, 0.06, 0.08)
    else
        panel:drawRect(dx, dy, dW, dH, alpha * 0.98, lr * 0.48, lg * 0.36, lb * 0.24)
        local insetW = math.max(6, math.floor((dW - 10) * 0.44))
        panel:drawRect(dx + 4, dy + 6, insetW, math.floor(dH * 0.36), alpha * 0.26, 0.08, 0.05, 0.03)
        panel:drawRect(dx + dW - 4 - insetW, dy + 6, insetW, math.floor(dH * 0.36), alpha * 0.26, 0.08, 0.05, 0.03)
        panel:drawRect(dx + 4, dy + math.floor(dH * 0.50), insetW, math.floor(dH * 0.36), alpha * 0.26, 0.08, 0.05, 0.03)
        panel:drawRect(dx + dW - 4 - insetW, dy + math.floor(dH * 0.50), insetW, math.floor(dH * 0.36), alpha * 0.26, 0.08, 0.05, 0.03)
    end
    if style ~= "garage" then
        panel:drawRect(dx + dW - 7, dy + math.floor(dH * 0.52), 4, 4, alpha * 0.92, lr * 0.82, lg * 0.72, lb * 0.38)
    end
end

-- Draw split doors (baseboard-flush) and windows (100% locked frame + skybox, zero skew!).
local function drawOpeningsOnWall(panel, doors, windows, zoneX, zoneW, wallBotY, wallH, panX, alpha, lr, lg, lb, sky, isHouseExterior)
    local narrow = (zoneW < 340)
    if doors and #doors > 0 then
        local dLim = (narrow or isHouseExterior) and 1 or math.min(#doors, #DOOR_SLOTS)
        for i = 1, dLim do
            local door = doors[i]
            local style = door.kind or "wood"
            local dH = math.max(36, math.floor(wallH * ((style == "garage") and 0.78 or 0.80)))
            local wRatio = (style == "garage") and 1.18 or ((style == "glass") and 0.56 or 0.48)
            local dW = math.max(24, math.floor(dH * wRatio))
            local slotX = isHouseExterior and 0.50 or (narrow and 0.28 or DOOR_SLOTS[i])
            local dx = zoneX + math.floor(zoneW * slotX - dW * 0.5 + panX * 0.24)
            drawCleanDoor(panel, door, dx, wallBotY - dH, dW, dH, wallBotY, alpha, lr, lg, lb, sky, isHouseExterior)
        end
    end
    if windows and #windows > 0 then
        local wLim = narrow and 1 or math.min(#windows, #WINDOW_SLOTS)
        local sillY = wallBotY - math.floor(wallH * 0.28)
        for i = 1, wLim do
            local winH = math.max(26, math.floor(wallH * 0.46))
            local winW = math.max(28, math.floor(winH * 0.84))
            local slotX = isHouseExterior and ((i == 1) and (narrow and 0.76 or 0.22) or 0.78) or (narrow and 0.66 or WINDOW_SLOTS[i])
            local wx = zoneX + math.floor(zoneW * slotX - winW * 0.5 + panX * 0.26)
            local wy = sillY - winH
            -- Decorative exterior shutters flanking house windows.
            if isHouseExterior then
                local shW = math.max(5, math.floor(winW * 0.20))
                panel:drawRect(wx - shW - 2, wy, shW, winH, alpha * 0.92, lr * 0.16, lg * 0.24, lb * 0.22)
                panel:drawRect(wx + winW + 2, wy, shW, winH, alpha * 0.92, lr * 0.16, lg * 0.24, lb * 0.22)
            end
            -- Straight outer window casing strictly locked around the skybox (NEVER detached or skewed!).
            local fColR, fColG, fColB = lr * 0.34, lg * 0.28, lb * 0.22
            panel:drawRect(wx - 2, wy - 2, winW + 4, winH + 4, alpha * 0.96, fColR, fColG, fColB)
            local pad = 4
            local gx, gy, gw, gh = wx + pad, wy + pad, math.max(10, winW - pad * 2), math.max(10, winH - pad * 2)
            -- Live skybox gradient + night stars + distant horizon treeline + subtle diagonal glass sheen!
            drawGradient(panel, gx, gy, gw, gh, alpha * 0.98, 5, sky.topR,sky.topG,sky.topB, sky.midR,sky.midG,sky.midB, sky.horR,sky.horG,sky.horB)
            if (sky.starAlpha or 0) > 0.18 then
                local sa = sky.starAlpha * alpha
                panel:drawRect(gx + math.floor(gw * 0.22), gy + math.floor(gh * 0.20), 2, 2, sa * 0.85, 0.95, 0.97, 1.0)
                panel:drawRect(gx + math.floor(gw * 0.68), gy + math.floor(gh * 0.16), 2, 2, sa * 0.72, 0.95, 0.97, 1.0)
                panel:drawRect(gx + math.floor(gw * 0.44), gy + math.floor(gh * 0.34), 1, 1, sa * 0.68, 0.92, 0.96, 1.0)
            end
            panel:drawRect(gx, gy + math.floor(gh * 0.74), gw, math.max(4, math.ceil(gh * 0.26)), alpha * 0.78, sky.horR * 0.22, sky.horG * 0.28, sky.horB * 0.22)
            panel:drawRect(gx + 2, gy + 2, math.max(4, math.floor(gw * 0.34)), math.max(4, math.floor(gh * 0.56)), alpha * 0.20, 0.92, 0.96, 1.0)
            -- Crisp center cross mullions + protruding window sill!
            panel:drawRect(wx + math.floor(winW * 0.5) - 1, gy, 3, gh, alpha * 0.94, fColR * 1.15, fColG * 1.15, fColB * 1.15)
            panel:drawRect(gx, wy + math.floor(winH * 0.5) - 1, gw, 3, alpha * 0.94, fColR * 1.15, fColG * 1.15, fColB * 1.15)
            panel:drawRect(wx - 4, sillY - 1, winW + 8, 5, alpha * 0.92, lr * 0.56, lg * 0.54, lb * 0.52)
        end
    end
end

-- Clean waist-high indoor counter run flush against the back wall (leaves gap for doors!).
local function drawCounterRun(panel, snap, backX, backW, wallBotY, wallH, panX, alpha, lr, lg, lb)
    if not snap.hasCounter then return end
    local cH = math.max(24, math.floor(wallH * 0.36))
    local cy = wallBotY - cH
    local isComm = (snap.counterStyle == "commercial")
    local bR, bG, bB = isComm and (lr*0.56) or (lr*0.30), isComm and (lg*0.54) or (lg*0.21), isComm and (lb*0.50) or (lb*0.14)
    local tR, tG, tB = isComm and (lr*0.74) or (lr*0.48), isComm and (lg*0.76) or (lg*0.42), isComm and (lb*0.78) or (lb*0.36)
    local hasDoor = (snap.doors and #snap.doors > 0)
    local gapStart, gapEnd = backX + backW, backX + backW
    if hasDoor then
        local dH = math.max(36, math.floor(wallH * 0.80))
        local dW = math.max(24, math.floor(dH * 0.48))
        local dSlot = (backW < 340) and 0.28 or DOOR_SLOTS[1]
        local dx = backX + math.floor(backW * dSlot - dW * 0.5 + panX * 0.24)
        gapStart, gapEnd = dx - 4, dx + dW + 4
    end
    local step = math.max(24, math.floor(backW * 0.06))
    local lW = math.max(0, math.min(backX + backW, gapStart) - backX)
    if lW > 8 then
        panel:drawRect(backX, cy, lW, cH, alpha * 0.98, bR, bG, bB)
        panel:drawRect(backX, cy - 3, lW, 5, alpha * 0.98, tR, tG, tB)
        panel:drawRect(backX, cy + 2, lW, 2, alpha * 0.40, 0.02, 0.02, 0.02)
        panel:drawRect(backX, cy + math.floor(cH * 0.26), lW, 2, alpha * 0.34, 0.02, 0.02, 0.02)
        panel:drawRect(backX, wallBotY - 5, lW, 5, alpha * 0.72, 0.02, 0.02, 0.02)
        for px = backX + step, backX + lW - 4, step do
            panel:drawRect(px, cy + 4, 2, cH - 9, alpha * 0.32, 0.02, 0.02, 0.02)
        end
    end
    if hasDoor and gapEnd < backX + backW then
        local rX = math.max(backX, gapEnd)
        local rW = (backX + backW) - rX
        if rW > 8 then
            panel:drawRect(rX, cy, rW, cH, alpha * 0.98, bR, bG, bB)
            panel:drawRect(rX, cy - 3, rW, 5, alpha * 0.98, tR, tG, tB)
            panel:drawRect(rX, cy + 2, rW, 2, alpha * 0.40, 0.02, 0.02, 0.02)
            panel:drawRect(rX, cy + math.floor(cH * 0.26), rW, 2, alpha * 0.34, 0.02, 0.02, 0.02)
            panel:drawRect(rX, wallBotY - 5, rW, 5, alpha * 0.72, 0.02, 0.02, 0.02)
            for px = rX + step, rX + rW - 4, step do
                panel:drawRect(px, cy + 4, 2, cH - 9, alpha * 0.32, 0.02, 0.02, 0.02)
            end
        end
    end
end

-- Clean grounded 6-step indoor wooden staircase flush against the back wall & floor.
local function drawStaircase(panel, snap, backX, backW, wallBotY, wallH, panX, alpha, lr, lg, lb)
    if not snap.hasStairs then return end
    local steps = 6
    local stW = math.max(54, math.floor(backW * ((backW < 340) and 0.34 or 0.16)))
    local stH = math.max(46, math.floor(wallH * 0.78))
    local onLeft = (snap.stairsSide or -1) < 0
    local stX = onLeft and (backX + math.floor(panX * 0.18)) or (backX + backW - stW + math.floor(panX * 0.18))
    local stepW = math.max(6, math.floor(stW / steps))
    local stepH = math.max(6, math.floor(stH / steps))
    local tR, tG, tB = lr * 0.44, lg * 0.30, lb * 0.18
    local rR, rG, rB = lr * 0.28, lg * 0.19, lb * 0.11
    local sR, sG, sB = lr * 0.20, lg * 0.14, lb * 0.08
    for i = 0, steps - 1 do
        local colH = stepH * (i + 1)
        local cx = onLeft and (stX + (steps - 1 - i) * stepW) or (stX + i * stepW)
        local cy = wallBotY - colH
        -- Solid riser column grounded all the way to wallBotY (NEVER floats!).
        panel:drawRect(cx, cy, stepW + 1, colH, alpha * 0.98, rR, rG, rB)
        panel:drawRect(cx - 1, cy, stepW + 2, 4, alpha * 0.98, tR, tG, tB)
        panel:drawRect(cx, cy + 4, stepW, 2, alpha * 0.36, 0.02, 0.01, 0.01)
    end
    -- Newel post & subtle handrail along the bottom step.
    local postX = onLeft and (stX + stW - 4) or stX
    local postH = math.max(24, math.floor(stepH * 3.2))
    panel:drawRect(postX, wallBotY - postH, 5, postH, alpha * 0.98, sR, sG, sB)
    panel:drawRect(postX - 1, wallBotY - postH - 2, 7, 4, alpha * 0.98, tR, tG, tB)
    -- Dark grounded floor shadow strip right under staircase base.
    panel:drawRect(stX, wallBotY - 2, stW, 5, alpha * 0.56, 0.01, 0.01, 0.01)
end

-- Straight eye-level un-sheared wall paintings / mirrors / flags so indoor walls feel lived-in!
local WALL_ART_SLOTS = { 0.18, 0.82, 0.50 }
local function drawSingleWallArt(panel, a, fx, fy, boxW, boxH, lr, lg, lb, alpha)
    -- Subtle contact drop shadow against the wall.
    panel:drawRect(fx + 2, fy + 3, boxW + 2, boxH + 2, alpha * 0.28, 0.01, 0.01, 0.02)
    local drawQuad = panel.drawTextureAllPoint
    local tw, th = math.max(1, a.tw or 32), math.max(1, a.th or 64)
    local oh = (a.oh and a.oh > 0) and a.oh or 256
    local isIsoWallArt = (a.isIsoWallArt == true)
    if isIsoWallArt and type(drawQuad) == "function" then
        -- Exact 2:1 affine un-shear turning skewed PZ iso paintings/mirrors straight-on!
        local skewFrac = clamp((tw * 0.5) / th, 0, 0.42)
        local shiftY = boxH * skewFrac / math.max(0.2, 1.0 - skewFrac)
        local skewRight = ((a.ox or 0) + tw * 0.5) >= (oh * 0.225)
        local y1, y2, y3, y4
        if skewRight then
            y1, y2, y3, y4 = fy, fy - shiftY, fy + boxH, fy + boxH + shiftY
        else
            y1, y2, y3, y4 = fy - shiftY, fy, fy + boxH + shiftY, fy + boxH
        end
        drawQuad(panel, a.tex, fx, y1, fx + boxW, y2, fx + boxW, y3, fx, y4, lr, lg, lb, alpha * 0.98)
    else
        -- Modded straight painting/poster fallback inside a clean dark wood frame.
        panel:drawRect(fx - 2, fy - 2, boxW + 4, boxH + 4, alpha * 0.96, lr * 0.24, lg * 0.16, lb * 0.10)
        if panel.drawTextureScaled then
            panel:drawTextureScaled(a.tex, fx, fy, boxW, boxH, alpha * 0.98, lr, lg, lb)
        end
    end
end

local function drawWallArt(panel, snap, backX, backW, wallBotY, wallH, panX, alpha, lr, lg, lb)
    local art = snap.wallArt
    if not art or #art <= 0 then return end
    local narrow = (backW < 340)
    local hasWin = (snap.windows and #snap.windows > 0)
    local hasDoor = (snap.doors and #snap.doors > 0)
    local lim = narrow and 1 or math.min(#art, 3)
    -- Pre-count usable horizontal slots so we know cleanly whether to stack vertically.
    local slotCount, firstFreeX = 0, nil
    for s = 1, #WALL_ART_SLOTS do
        local frac = WALL_ART_SLOTS[s]
        local clash = false
        if snap.hasStairs and ((snap.stairsSide < 0 and frac < 0.26) or (snap.stairsSide >= 0 and frac > 0.74)) then clash = true end
        if hasDoor and math.abs(frac - DOOR_SLOTS[1]) < 0.12 then clash = true end
        if hasWin and math.abs(frac - WINDOW_SLOTS[1]) < 0.12 then clash = true end
        if (not clash) or narrow then
            slotCount = slotCount + 1
            if not firstFreeX then firstFreeX = frac end
        end
    end
    local willStack = (not narrow) and (lim > slotCount) and (wallH >= 110) and (firstFreeX ~= nil)
    local centerY = wallBotY - math.floor(wallH * 0.58)
    local used = 0
    for s = 1, #WALL_ART_SLOTS do
        if used >= lim then break end
        local frac = WALL_ART_SLOTS[s]
        local clash = false
        if snap.hasStairs and ((snap.stairsSide < 0 and frac < 0.26) or (snap.stairsSide >= 0 and frac > 0.74)) then clash = true end
        if hasDoor and math.abs(frac - DOOR_SLOTS[1]) < 0.12 then clash = true end
        if hasWin and math.abs(frac - WINDOW_SLOTS[1]) < 0.12 then clash = true end
        if (not clash) or narrow then
            used = used + 1
            local a = art[used]
            local tw, th = math.max(1, a.tw or 32), math.max(1, a.th or 64)
            local aspect = clamp((tw * 1.40) / math.max(1, th - tw * 0.5), 0.58, 1.45)
            local isStackTop = willStack and (used == 1)
            local boxH = math.max(22, math.floor(wallH * (isStackTop and 0.27 or 0.34)))
            local boxW = math.max(20, math.floor(boxH * aspect))
            local cy = isStackTop and (wallBotY - math.floor(wallH * 0.72)) or centerY
            local fx = backX + math.floor(backW * frac - boxW * 0.5 + panX * 0.24)
            local fy = cy - math.floor(boxH * 0.5)
            drawSingleWallArt(panel, a, fx, fy, boxW, boxH, lr, lg, lb, alpha)
            if isStackTop and used < lim then
                used = used + 1
                local b = art[used]
                local btw, bth = math.max(1, b.tw or 32), math.max(1, b.th or 64)
                local baspect = clamp((btw * 1.40) / math.max(1, bth - btw * 0.5), 0.58, 1.45)
                local bh = math.max(22, math.floor(wallH * 0.27))
                local bw = math.max(20, math.floor(bh * baspect))
                local bx = backX + math.floor(backW * frac - bw * 0.5 + panX * 0.24)
                local by = wallBotY - math.floor(wallH * 0.36) - math.floor(bh * 0.5)
                -- Guarantee clear vertical breathing room between the stacked pair (zero overlap!).
                if by < (fy + boxH + 8) then by = fy + boxH + 8 end
                if (by + bh) <= (wallBotY - 6) then
                    drawSingleWallArt(panel, b, bx, by, bw, bh, lr, lg, lb, alpha)
                end
            end
        end
    end
end

local function drawFourWallRoom(panel, snap, x, y, w, wallBotY, panX, alpha, lr, lg, lb, sky)
    local wallH = math.max(24, wallBotY - y)
    drawGradient(panel, x, y, w, wallH, alpha, CEIL_STRIPS, lr*0.16,lg*0.17,lb*0.19, lr*0.30,lg*0.30,lb*0.32)
    local sideW = math.floor(w * 0.08)
    local backX, backW = x + sideW, w - sideW * 2
    local stepW = math.floor(backW / 4)
    local panelW = stepW + 8
    local wallShift = math.floor(panX * 0.22)
    -- Solid wall backing eliminates vertical gaps & uneven seams between panels.
    panel:drawRect(backX - 2, y, backW + 4, wallH, alpha * 0.98, lr * 0.42, lg * 0.42, lb * 0.44)
    if #snap.walls > 0 then
        -- Use ONE consistent clean primary wall sprite across all 4 back panels (zero alternating stripes!).
        local primaryWall = snap.walls[1]
        for i = 0, 3 do
            drawUnshearedPanel(panel, primaryWall, backX + i * stepW + wallShift, y, panelW, wallH, lr, lg, lb, alpha * 0.98)
        end
        drawUnshearedPanel(panel, primaryWall, x, y, sideW + 4, wallH, lr * 0.82, lg * 0.82, lb * 0.84, alpha * 0.98)
        drawUnshearedPanel(panel, primaryWall, x + w - sideW - 4, y, sideW + 6, wallH, lr * 0.82, lg * 0.82, lb * 0.84, alpha * 0.98)
    else
        for i = 0, 3 do
            local px = backX + i * stepW + wallShift
            panel:drawRect(px, y, panelW, wallH, alpha * 0.94, lr * 0.34, lg * 0.35, lb * 0.37)
            panel:drawRect(px, y, 2, wallH, alpha * 0.35, 0.02, 0.02, 0.03)
        end
        panel:drawRect(x, y, sideW + 2, wallH, alpha * 0.96, lr * 0.24, lg * 0.25, lb * 0.27)
        panel:drawRect(x + w - sideW - 2, y, sideW + 2, wallH, alpha * 0.96, lr * 0.24, lg * 0.25, lb * 0.27)
    end
    -- Subtle interior wainscoting & chair rail breaks up bare walls (wood for homes, slate for utility).
    local wainH = math.max(18, math.floor(wallH * 0.30))
    local wainY = wallBotY - wainH
    if snap.role == "residential" or snap.role == "commercial" then
        panel:drawRect(x, wainY, w, wainH, alpha * 0.34, lr * 0.26, lg * 0.17, lb * 0.10)
        panel:drawRect(x, wainY - 2, w, 4, alpha * 0.62, lr * 0.34, lg * 0.22, lb * 0.13)
        panel:drawRect(x, wainY + 2, w, 2, alpha * 0.26, 0.02, 0.01, 0.01)
    else
        panel:drawRect(x, wainY, w, wainH, alpha * 0.20, lr * 0.14, lg * 0.15, lb * 0.17)
        panel:drawRect(x, wainY - 1, w, 3, alpha * 0.42, lr * 0.22, lg * 0.23, lb * 0.25)
    end
    -- Clean vertical corner trims separating side walls from the back wall.
    panel:drawRect(backX - 2, y, 3, wallH, alpha * 0.42, 0.02, 0.02, 0.03)
    panel:drawRect(backX + backW - 1, y, 3, wallH, alpha * 0.42, 0.02, 0.02, 0.03)
    drawOpeningsOnWall(panel, snap.doors, snap.windows, backX, backW, wallBotY, wallH, panX, alpha, lr, lg, lb, sky, false)
    drawWallArt(panel, snap, backX, backW, wallBotY, wallH, panX, alpha, lr, lg, lb)
    drawCounterRun(panel, snap, backX, backW, wallBotY, wallH, panX, alpha, lr, lg, lb)
    drawStaircase(panel, snap, backX, backW, wallBotY, wallH, panX, alpha, lr, lg, lb)
    -- Continuous straight crown molding & baseboard cap top/bottom wall seams flush.
    panel:drawRect(x, y, w, 5, alpha * 0.65, 0.02, 0.02, 0.03)
    panel:drawRect(x, wallBotY - 5, w, 6, alpha * 0.72, 0.02, 0.02, 0.03)
end

-- Flat recessed exterior building facade strictly inside [facY .. seamY] + taller pitched gable roof above.
local function drawExteriorFacade(panel, snap, x, y, w, seamY, skyH, panX, alpha, lr, lg, lb, sky)
    if #snap.exteriorWalls <= 0 then return end
    local facH = math.max(48, math.floor(skyH * 0.78))
    local facY = seamY - facH
    local facW = math.floor(w * ((w < 460) and 0.76 or 0.56))
    local facX = (snap.buildingSide < 0) and (x + math.floor(panX * 0.16)) or (x + w - facW + math.floor(panX * 0.16))
    local panelCount = (w < 460) and 2 or 3
    local stepW = math.floor(facW / panelCount)
    local panelW = stepW + 6
    -- Shift un-sheared wall panels down by 16% overhang so NO wall pixel ever pokes above facY!
    local wallOver = math.floor(facH * 0.16)
    local panelY = facY + wallOver
    local panelH = math.max(20, facH - wallOver)
    panel:drawRect(facX, facY, facW, facH, alpha * 0.98, lr * 0.44, lg * 0.44, lb * 0.46)
    for i = 0, panelCount - 1 do
        drawUnshearedPanel(panel, snap.exteriorWalls[(i % #snap.exteriorWalls) + 1], facX + i * stepW, panelY, panelW, panelH, lr * 0.92, lg * 0.92, lb * 0.94, alpha * 0.98)
    end
    -- Flat commercial parapet roof for garages/storage units; stepped pitched gable for houses!
    local roofH = math.max(12, math.floor(skyH * 0.18))
    local rR, rG, rB = lr * 0.18, lg * 0.20, lb * 0.22
    if snap.hasGarage then
        local paraH = math.max(8, math.floor(roofH * 0.56))
        panel:drawRect(facX - 6, math.max(y + 1, facY - paraH), facW + 12, paraH + 2, alpha * 0.98, rR, rG, rB)
        panel:drawRect(facX - 8, math.max(y + 1, facY - paraH - 2), facW + 16, 4, alpha * 0.98, lr * 0.48, lg * 0.50, lb * 0.54)
    else
        local tierH = math.max(4, math.floor(roofH / 3))
        panel:drawRect(facX - 8, math.max(y + 1, facY - tierH), facW + 16, tierH + 2, alpha * 0.98, rR, rG, rB)
        panel:drawRect(facX + math.floor(facW * 0.08), math.max(y + 1, facY - tierH * 2), math.floor(facW * 0.84), tierH + 2, alpha * 0.98, rR * 1.15, rG * 1.15, rB * 1.18)
        panel:drawRect(facX + math.floor(facW * 0.20), math.max(y + 1, facY - tierH * 3), math.floor(facW * 0.60), tierH + 2, alpha * 0.98, rR * 1.28, rG * 1.28, rB * 1.30)
    end
    panel:drawRect(facX - 8, facY, facW + 16, 2, alpha * 0.65, lr * 0.68, lg * 0.68, lb * 0.72)
    panel:drawRect(facX, seamY - 4, facW, 4, alpha * 0.55, 0.03, 0.03, 0.04)
    drawOpeningsOnWall(panel, snap.exteriorDoors, snap.exteriorWindows, facX, facW, seamY, facH, panX * 0.25, alpha, lr * 0.94, lg * 0.94, lb * 0.96, sky, true)
end

-- Draw a continuous trimmed green hedge border nestled along fence wings (stops cleanly at gate!).
local function drawHedgeWings(panel, x, w, leftW, gx2, rightW, seamY, skyH, isTall, isSnow, alpha, lr, lg, lb)
    local hH = math.max(18, math.floor(skyH * (isTall and 0.56 or 0.34)))
    local hy = seamY - hH + 5
    local tR, tG, tB = lr * 0.26, lg * 0.42, lb * 0.16
    local mR, mG, mB = lr * 0.19, lg * 0.33, lb * 0.12
    local bR, bG, bB = lr * 0.12, lg * 0.22, lb * 0.08
    if isSnow then tR, tG, tB = lr * 0.86, lg * 0.90, lb * 0.96 end
    local step = math.max(16, math.floor(w * 0.024))
    if leftW > 4 then
        panel:drawRect(x, seamY + 2, leftW, 5, alpha * 0.38, 0.01, 0.02, 0.01)
        panel:drawRect(x, hy, leftW, hH, alpha * 0.98, mR, mG, mB)
        panel:drawRect(x, hy, leftW, math.max(4, math.floor(hH * 0.26)), alpha * 0.98, tR, tG, tB)
        panel:drawRect(x, hy + math.floor(hH * 0.72), leftW, math.max(4, math.ceil(hH * 0.28)), alpha * 0.96, bR, bG, bB)
        for px = x + 3, x + leftW - 6, step do
            panel:drawRect(px, hy + 4, math.max(6, math.floor(step * 0.55)), math.max(4, math.floor(hH * 0.34)), alpha * 0.28, mR * 1.30, mG * 1.28, mB * 1.18)
        end
    end
    if rightW > 4 then
        panel:drawRect(gx2, seamY + 2, rightW, 5, alpha * 0.38, 0.01, 0.02, 0.01)
        panel:drawRect(gx2, hy, rightW, hH, alpha * 0.98, mR, mG, mB)
        panel:drawRect(gx2, hy, rightW, math.max(4, math.floor(hH * 0.26)), alpha * 0.98, tR, tG, tB)
        panel:drawRect(gx2, hy + math.floor(hH * 0.72), rightW, math.max(4, math.ceil(hH * 0.28)), alpha * 0.96, bR, bG, bB)
        for px = gx2 + 3, gx2 + rightW - 6, step do
            panel:drawRect(px, hy + 4, math.max(6, math.floor(step * 0.55)), math.max(4, math.floor(hH * 0.34)), alpha * 0.28, mR * 1.30, mG * 1.28, mB * 1.18)
        end
    end
end

-- Helper to draw one fence wing with full Build 42 fence family taxonomy & dynamic height.
local function drawFenceWing(panel, style, wx, ww, fy, fH, alpha, lr, lg, lb)
    if ww <= 4 then return end
    if style == "chainlink" then
        local wireR, wireG, wireB = lr * 0.54, lg * 0.56, lb * 0.60
        panel:drawRect(wx, fy, ww, fH, alpha * 0.14, wireR * 0.65, wireG * 0.65, wireB * 0.70)
        panel:drawRect(wx, fy, ww, 3, alpha * 0.94, wireR, wireG, wireB)
        panel:drawRect(wx, fy + fH - 3, ww, 2, alpha * 0.80, wireR * 0.85, wireG * 0.85, wireB * 0.85)
        if fH >= 64 then panel:drawRect(wx, fy + math.floor(fH * 0.50), ww, 2, alpha * 0.70, wireR, wireG, wireB) end
        -- Tight crisp wire mesh weave (adaptive step avoids moire shimmer & cuts ~35% overdraw rects!).
        local mStep = (ww >= 280) and 14 or 11
        for px = wx + 2, wx + ww - 2, mStep do panel:drawRect(px, fy + 2, 1, fH - 4, alpha * 0.48, wireR, wireG, wireB) end
        for py = fy + 6, fy + fH - 4, mStep do panel:drawRect(wx, py, ww, 1, alpha * 0.38, wireR, wireG, wireB) end
        local pStep = max(56, floor(ww * 0.20))
        for px = wx, wx + ww - 3, pStep do panel:drawRect(px, fy - 2, 4, fH + 4, alpha * 0.96, wireR * 0.52, wireG * 0.54, wireB * 0.58) end
    elseif style == "mesh_panel" or style == "mesh_barbed" then
        local mR, mG, mB = lr * 0.66, lg * 0.68, lb * 0.72
        panel:drawRect(wx, fy, ww, fH, alpha * 0.16, mR * 0.6, mG * 0.6, mB * 0.6)
        panel:drawRect(wx, fy, ww, 3, alpha * 0.96, mR, mG, mB)
        panel:drawRect(wx, fy + fH - 10, ww, 10, alpha * 0.92, lr * 0.46, lg * 0.46, lb * 0.46)
        local mStep = (ww >= 280) and 12 or 10
        for px = wx + 4, wx + ww - 2, mStep do panel:drawRect(px, fy + 2, 1, fH - 12, alpha * 0.58, mR, mG, mB) end
        for py = fy + 10, fy + fH - 12, 16 do panel:drawRect(wx, py, ww, 1, alpha * 0.42, mR, mG, mB) end
        local pStep = math.max(56, math.floor(ww * 0.22))
        for px = wx, wx + ww - 4, pStep do
            panel:drawRect(px, fy - 2, 4, fH + 2, alpha * 0.96, mR * 0.80, mG * 0.82, mB * 0.84)
            panel:drawRect(px - 6, fy + fH - 11, 16, 11, alpha * 0.96, lr * 0.52, lg * 0.52, lb * 0.50)
        end
        if style == "mesh_barbed" then
            for px = wx + 2, wx + ww - 10, 12 do
                panel:drawRect(px, fy - 7, 8, 2, alpha * 0.82, mR, mG, mB)
                panel:drawRect(px + 2, fy - 9, 4, 2, alpha * 0.72, mR, mG, mB)
            end
        end
    elseif style == "security" then
        local gR, gG, gB = lr * 0.22, lg * 0.36, lb * 0.24
        local curbH = math.max(8, math.floor(fH * 0.16))
        panel:drawRect(wx, fy + fH - curbH, ww, curbH, alpha * 0.98, lr * 0.52, lg * 0.52, lb * 0.50)
        panel:drawRect(wx, fy + 2, ww, 3, alpha * 0.94, gR, gG, gB)
        for px = wx, wx + ww - 3, 12 do panel:drawRect(px, fy, 3, fH - curbH, alpha * 0.90, lr * 0.34, lg * 0.38, lb * 0.36) end
        local pStep = math.max(54, math.floor(ww * 0.20))
        for px = wx, wx + ww - 5, pStep do panel:drawRect(px, fy - 10, 5, fH + 10 - curbH, alpha * 0.98, gR, gG, gB) end
        panel:drawRect(wx, fy - 8, ww, 1, alpha * 0.78, lr * 0.62, lg * 0.64, lb * 0.66)
        panel:drawRect(wx, fy - 4, ww, 1, alpha * 0.78, lr * 0.62, lg * 0.64, lb * 0.66)
    elseif style == "iron" or style == "barrier" then
        local isBar = (style == "barrier")
        local mR, mG, mB = isBar and (lr*0.54) or (lr*0.14), isBar and (lg*0.56) or (lg*0.15), isBar and (lb*0.60) or (lb*0.18)
        panel:drawRect(wx, fy + 2, ww, 3, alpha * 0.94, mR, mG, mB)
        panel:drawRect(wx, fy + fH - (isBar and 8 or 5), ww, 3, alpha * 0.92, mR, mG, mB)
        local pStep = isBar and 12 or 10
        for px = wx, wx + ww - 3, pStep do
            panel:drawRect(px, fy, 3, fH - (isBar and 6 or 0), alpha * 0.96, mR, mG, mB)
            if not isBar and fH >= 60 then panel:drawRect(px + 1, fy - 4, 1, 4, alpha * 0.92, mR, mG, mB) end
        end
    elseif style == "ranch" or style == "ranch_metal" then
        local isMet = (style == "ranch_metal")
        local wR = isMet and (lr * 0.28) or (lr * 0.44)
        local wG = isMet and (lg * 0.36) or (lg * 0.32)
        local wB = isMet and (lb * 0.26) or (lb * 0.20)
        panel:drawRect(wx, fy + math.floor(fH * 0.18), ww, 3, alpha * 0.92, wR, wG, wB)
        panel:drawRect(wx, fy + math.floor(fH * 0.50), ww, 3, alpha * 0.92, wR, wG, wB)
        panel:drawRect(wx, fy + math.floor(fH * 0.80), ww, 3, alpha * 0.88, wR, wG, wB)
        local step = math.max(46, math.floor(ww * 0.20))
        for px = wx, wx + ww - 5, step do panel:drawRect(px, fy - 2, 6, fH + 4, alpha * 0.96, wR * 0.85, wG * 0.85, wB * 0.85) end
    elseif style == "balustrade" then
        local sR, sG, sB = lr * 0.72, lg * 0.70, lb * 0.66
        panel:drawRect(wx, fy, ww, 5, alpha * 0.98, sR, sG, sB)
        panel:drawRect(wx, fy + fH - 6, ww, 6, alpha * 0.98, sR * 0.86, sG * 0.86, sB * 0.86)
        for px = wx + 6, wx + ww - 6, 16 do
            panel:drawRect(px, fy + 5, 5, fH - 11, alpha * 0.95, sR * 0.92, sG * 0.92, sB * 0.92)
            panel:drawRect(px - 1, fy + math.floor(fH * 0.45), 7, math.max(5, math.floor(fH * 0.22)), alpha * 0.94, sR * 0.88, sG * 0.88, sB * 0.88)
        end
    elseif style == "sandbag" then
        local bR, bG, bB = lr * 0.58, lg * 0.50, lb * 0.36
        panel:drawRect(wx, fy, ww, fH, alpha * 0.96, bR, bG, bB)
        for py = fy + 8, fy + fH - 4, 9 do panel:drawRect(wx, py, ww, 2, alpha * 0.34, 0.08, 0.06, 0.04) end
        for px = wx + 8, wx + ww - 4, 14 do panel:drawRect(px, fy, 1, fH, alpha * 0.45, lr * 0.22, lg * 0.22, lb * 0.22) end
    elseif style == "concrete" or style == "brick" then
        local bR = (style == "concrete") and (lr * 0.54) or (lr * 0.46)
        local bG = (style == "concrete") and (lg * 0.54) or (lg * 0.30)
        local bB = (style == "concrete") and (lb * 0.56) or (lb * 0.24)
        panel:drawRect(wx, fy, ww, fH, alpha * 0.98, bR, bG, bB)
        panel:drawRect(wx, fy - 3, ww, 4, alpha * 0.96, lr * 0.64, lg * 0.62, lb * 0.58)
        local step = math.max(18, math.floor(fH * 0.26))
        for py = fy + step, fy + fH - 4, step do panel:drawRect(wx, py, ww, 2, alpha * 0.26, 0.06, 0.06, 0.08) end
    else
        -- wood / white_wood / burnt_wood
        local isWhite = (style == "white_wood")
        local isBurnt = (style == "burnt_wood")
        local wR = isWhite and (lr * 0.86) or (isBurnt and (lr * 0.24) or (lr * 0.46))
        local wG = isWhite and (lg * 0.86) or (isBurnt and (lg * 0.22) or (lg * 0.34))
        local wB = isWhite and (lb * 0.82) or (isBurnt and (lb * 0.20) or (lb * 0.22))
        panel:drawRect(wx, fy + math.floor(fH * 0.22), ww, 4, alpha * 0.92, wR * 0.84, wG * 0.84, wB * 0.84)
        panel:drawRect(wx, fy + math.floor(fH * 0.68), ww, 4, alpha * 0.92, wR * 0.84, wG * 0.84, wB * 0.84)
        local pStep = isWhite and 12 or 14
        local boardW = isWhite and 7 or 9
        for px = wx, wx + ww - 4, pStep do
            local bH = isBurnt and (fH - ((px * 7) % math.max(8, math.floor(fH * 0.35)))) or fH
            panel:drawRect(px, fy + (fH - bH), math.min(boardW, wx + ww - px), bH, alpha * 0.96, wR, wG, wB)
        end
    end
end

-- Coherent horizontal yard fence & hedge run using REAL sprite type & dynamic height!
local function drawFenceRun(panel, snap, x, w, seamY, skyH, panX, alpha, lr, lg, lb)
    local hasFence = (snap.fences and #snap.fences > 0)
    local hasHedge = (snap.hasHedge == true)
    if not hasFence and not hasHedge and snap.role ~= "suburban" then return end
    local gateW = math.floor(w * ((w < 460) and 0.36 or 0.24))
    local gx1 = x + math.floor((w - gateW) * 0.5 + panX * 0.32)
    local gx2 = gx1 + gateW
    local leftW = math.max(0, gx1 - x)
    local rightW = math.max(0, x + w - gx2)
    -- Render hedge FIRST so see-through chainlink/iron/mesh fences sit crisply in front of the hedge (matches live PZ!).
    if hasHedge then
        drawHedgeWings(panel, x, w, leftW, gx2, rightW, seamY, skyH, snap.hedgeTall == true, snap.hedgeSnow == true, alpha, lr, lg, lb)
    end
    if hasFence or snap.role == "suburban" then
        local style = hasFence and (snap.fences[1].kind or "wood") or "wood"
        local hr = (hasFence and snap.fences[1].heightRatio) or 0.44
        local fH = math.max(18, math.floor(skyH * 0.76 * hr))
        local fy = seamY - fH + 4
        drawFenceWing(panel, style, x, leftW, fy, fH, alpha, lr, lg, lb)
        drawFenceWing(panel, style, gx2, rightW, fy, fH, alpha, lr, lg, lb)
        panel:drawRect(gx1 - 4, fy - 4, 6, fH + 6, alpha * 0.96, lr * 0.24, lg * 0.24, lb * 0.26)
        panel:drawRect(gx2 - 2, fy - 4, 6, fH + 6, alpha * 0.96, lr * 0.24, lg * 0.24, lb * 0.26)
    end
end

-- Sky-reflecting water horizon / shoreline band when outdoors near water.
local function drawWaterBand(panel, snap, x, w, seamY, playH, alpha, sky, lr, lg, lb)
    if not snap.hasWater then return end
    local waterH = math.max(24, math.floor(playH * 0.20))
    local wy = seamY - waterH
    local wx, ww = x, w
    if snap.waterSide < 0 then ww = math.floor(w * 0.64)
    elseif snap.waterSide > 0 then wx = x + math.floor(w * 0.36); ww = w - math.floor(w * 0.36) end
    -- Distinct cool blue/slate water tint reflecting sky horizon (readable even at sunset).
    local tR, tG, tB = lerp(sky.horR, 0.08, 0.62), lerp(sky.horG, 0.28, 0.46), lerp(sky.horB, 0.52, 0.66)
    local bR, bG, bB = lerp(sky.midR, 0.05, 0.68), lerp(sky.midG, 0.19, 0.58), lerp(sky.midB, 0.38, 0.72)
    drawGradient(panel, wx, wy, ww, waterH + 2, alpha * 0.98, 6, tR,tG,tB, bR,bG,bB)
    -- Distant waterline sheen & crisp specular sunset/daylight ripples (zero allocs).
    panel:drawRect(wx, wy, ww, 2, alpha * 0.55, lerp(sky.horR, 0.75, 0.40), lerp(sky.horG, 0.85, 0.40), lerp(sky.horB, 0.96, 0.40))
    panel:drawRect(wx + math.floor(ww * 0.08), wy + math.floor(waterH * 0.24), math.floor(ww * 0.22), 2, alpha * 0.46, sky.horR, sky.horG, sky.horB)
    panel:drawRect(wx + math.floor(ww * 0.42), wy + math.floor(waterH * 0.38), math.floor(ww * 0.28), 2, alpha * 0.40, sky.horR, sky.horG, sky.horB)
    panel:drawRect(wx + math.floor(ww * 0.68), wy + math.floor(waterH * 0.62), math.floor(ww * 0.22), 2, alpha * 0.36, sky.horR, sky.horG, sky.horB)
    panel:drawRect(wx + math.floor(ww * 0.18), wy + math.floor(waterH * 0.74), math.floor(ww * 0.24), 2, alpha * 0.34, sky.horR, sky.horG, sky.horB)
    -- Wet shoreline sand/bank lip where water meets ground.
    panel:drawRect(wx, seamY - 4, ww, 6, alpha * 0.88, lr * 0.48, lg * 0.42, lb * 0.30)
    panel:drawRect(wx, seamY - 6, ww, 2, alpha * 0.52, 0.76, 0.82, 0.88)
end

local function drawFloorCorridor(panel, snap, x, y, w, h, horizonY, seamY, fov, panX, alpha, lr,lg,lb, hR,hG,hB)
    panel:drawRect(x, seamY, w, y + h - seamY, alpha, lerp(hR * 0.48, lr * 0.38, 0.65), lerp(hG * 0.48, lg * 0.38, 0.65), lerp(hB * 0.50, lb * 0.40, 0.65))
    local drawQuad = panel.drawTextureAllPoint
    local count = snap.floorQuadCount
    if count <= 0 or type(drawQuad) ~= "function" then return end
    local cx = x + w * 0.5
    local xMax = x + w + 2
    local xMin = x - 2
    local yMin = seamY - 12
    local yMax = y + h + 2
    local camX, camY = 0.5 - clamp(panX / max(120, w * 0.35), -0.60, 0.60), -CAM_BACK
    local fogScale = snap.indoors and 0.04 or 0.07
    local fogCap = snap.indoors and 0.22 or 0.46
    local eyeFov = EYE_H * fov
    local fq = snap.floorQuads
    for i = 0, count - 1 do
        local b = i * FQ_STRIDE
        local z1, z2, z3, z4 = fq[b+3]-camY, fq[b+5]-camY, fq[b+7]-camY, fq[b+9]-camY
        if z1 >= NEAR_Z and z2 >= NEAR_Z and z3 >= NEAR_Z and z4 >= NEAR_Z then
            local iz1, iz3 = fov / z1, fov / z3
            local x1 = cx + (fq[b+2] - camX) * iz1
            local x3 = cx + (fq[b+6] - camX) * iz3
            -- Frustum-cull off-screen floor diamonds (~40-55% fewer GPU SpriteRenderer calls!).
            if x3 >= xMin and x1 <= xMax then
                local y2 = horizonY + eyeFov / z2
                local y4 = horizonY + eyeFov / z4
                if y4 >= yMin and y2 <= yMax then
                    local iz2, iz4 = fov / z2, fov / z4
                    local fog = ((z1 + z3) * 0.5 - 3.0) * fogScale
                    if fog < 0 then fog = 0 elseif fog > fogCap then fog = fogCap end
                    drawQuad(panel, fq[b+1],
                        x1, horizonY + eyeFov / z1,
                        cx + (fq[b+4] - camX) * iz2, y2,
                        x3, horizonY + eyeFov / z3,
                        cx + (fq[b+8] - camX) * iz4, y4,
                        lr + (hR - lr) * fog, lg + (hG - lg) * fog, lb + (hB - lb) * fog, alpha)
                end
            end
        end
    end
end

local function drawGroundShadow(panel, cx, footY, width, alpha)
    local sw = math.max(20, math.floor(width * 0.94))
    panel:drawRect(cx - math.floor(sw * 0.50), footY - 4, sw, 9, alpha * 0.30, 0.01, 0.01, 0.02)
    panel:drawRect(cx - math.floor(sw * 0.40), footY - 3, math.floor(sw * 0.80), 6, alpha * 0.50, 0.01, 0.01, 0.02)
    panel:drawRect(cx - math.floor(sw * 0.28), footY - 1, math.floor(sw * 0.56), 3, alpha * 0.74, 0.00, 0.00, 0.01)
end

-- Draw unique items on actual floor depth lines with REAL PZ wall-relative proportions
-- (prevents low flat mats/tables from blowing up into giant slabs; keeps cabinets tall!).
-- Subtle zero-alloc low grass/blade clusters grounding natural outdoor lawns (skipped on paved roads/indoors!).
local function drawLawnTufts(panel, snap, x, w, seamY, floorH, panX, alpha, lr, lg, lb, isSnow)
    local role = snap.role
    if role ~= "open_field" and role ~= "forest" and role ~= "suburban" and role ~= "shoreline" then return end
    local gR = isSnow and (lr * 0.78) or (lr * 0.18)
    local gG = isSnow and (lg * 0.82) or (lg * 0.30)
    local gB = isSnow and (lb * 0.88) or (lb * 0.11)
    local dR, dG, dB = gR * 0.74, gG * 0.78, gB * 0.72
    local step = (w < 420) and 2 or 1
    for i = 1, #LAWN_TUFT_POOL, step do
        local tf = LAWN_TUFT_POOL[i]
        local tx = x + floor(tf.x * w + panX * tf.p)
        local ty = seamY + floor(tf.d * floorH)
        local th = tf.h
        panel:drawRect(tx - 4, ty - floor(th * 0.75), 2, floor(th * 0.80), alpha * 0.68, dR, dG, dB)
        panel:drawRect(tx, ty - th, 2, th, alpha * 0.76, gR, gG, gB)
        panel:drawRect(tx + 4, ty - floor(th * 0.65), 2, floor(th * 0.70), alpha * 0.62, dR, dG, dB)
    end
end

local function drawGroundedItems(panel, items, leftSlots, rightSlots, x, w, seamY, floorH, refH, panX, alpha, lr,lg,lb, hR,hG,hB, narrow, withShadow, isFoliage)
    if not items or #items <= 0 or not panel.drawTextureScaled then return end
    local li, ri, maxSide = 0, 0, narrow and 1 or #leftSlots
    for i = 1, #items do
        local a = items[i]
        local useLeft = (a.sideSign < 0 and li < maxSide) or (ri >= maxSide)
        local slot = nil
        if useLeft and li < maxSide then li = li + 1; slot = leftSlots[li]
        elseif ri < maxSide then ri = ri + 1; slot = rightSlots[ri] end
        if slot then
            local oh = (a.oh and a.oh > 0) and a.oh or a.th
            local realTs = (oh >= 192) and 2 or 1
            local drawH
            if isFoliage then
                drawH = math.max(18, math.floor(refH * ((a.kind == "bush") and 0.28 or 0.18)))
            elseif withShadow then
                -- Real PZ wall height is 96*ts: scale props naturally relative to room/building height!
                local wallRatio = clamp((a.th or 64) / (96 * realTs), 0.24, 0.86)
                drawH = math.max(24, math.floor(refH * wallRatio * (slot.scale / 0.78)))
            else
                drawH = math.max(36, math.floor(refH * slot.scale))
            end
            local maxAspect = isFoliage and 1.90 or (withShadow and 1.55 or 1.65)
            local drawW = math.max(isFoliage and 22 or 20, math.floor(drawH * clamp(a.tw / a.th, 0.30, maxAspect)))
            local drawX = x + math.floor(w * slot.xFrac - drawW * 0.5 + panX * slot.parallax)
            local footY = seamY + (slot.depthFrac and math.floor(floorH * slot.depthFrac) or 4)
            local padFrac = clamp((oh - ((a.oy or 0) + a.th)) / oh, 0, 0.32)
            local sinkFrac = withShadow and 0.08 or 0
            local drawY = footY - drawH + math.floor(drawH * (padFrac + sinkFrac))
            local fog = slot.fog or 0
            if withShadow then drawGroundShadow(panel, drawX + math.floor(drawW * 0.5), footY - 1, drawW, alpha) end
            panel:drawTextureScaled(a.tex, drawX, drawY, drawW, drawH, alpha, lerp(lr,hR,fog), lerp(lg,hG,fog), lerp(lb,hB,fog))
        end
    end
end

-- Draw tall upright lampposts, street signs, flagpoles & metal posts (w/ warm night halo!).
local function drawPoles(panel, poles, x, w, seamY, floorH, skyH, panX, alpha, lr,lg,lb, hR,hG,hB, narrow, isNight)
    if not poles or #poles <= 0 or not panel.drawTextureScaled then return end
    local li, ri, maxSide = 0, 0, narrow and 1 or 1
    for i = 1, #poles do
        local a = poles[i]
        local useLeft = (a.sideSign < 0 and li < maxSide) or (ri >= maxSide)
        local slot = nil
        if useLeft and li < maxSide then li = li + 1; slot = POLE_LEFT[li]
        elseif ri < maxSide then ri = ri + 1; slot = POLE_RIGHT[ri] end
        if slot then
            local drawH = math.max(54, math.floor(skyH * slot.scale))
            local drawW = math.max(14, math.floor(drawH * clamp(a.tw / a.th, 0.16, 0.56)))
            local drawX = x + math.floor(w * slot.xFrac - drawW * 0.5 + panX * slot.parallax)
            local footY = seamY + math.floor(floorH * slot.depthFrac)
            local oh = (a.oh and a.oh > 0) and a.oh or a.th
            local padFrac = clamp((oh - ((a.oy or 0) + a.th)) / oh, 0, 0.30)
            local drawY = footY - drawH + math.floor(drawH * (padFrac + 0.04))
            drawGroundShadow(panel, drawX + math.floor(drawW * 0.5), footY - 1, math.max(18, drawW), alpha * 0.72)
            if isNight and a.kind == "lamp" then
                local gSz = math.floor(drawH * 0.44)
                panel:drawRect(drawX + math.floor(drawW * 0.5) - math.floor(gSz * 0.5), drawY, gSz, math.floor(gSz * 0.72), alpha * 0.14, 1.0, 0.84, 0.48)
                panel:drawRect(drawX + math.floor(drawW * 0.5) - math.floor(gSz * 0.25), drawY + 4, math.floor(gSz * 0.5), math.floor(gSz * 0.36), alpha * 0.22, 1.0, 0.90, 0.62)
            end
            panel:drawTextureScaled(a.tex, drawX, drawY, drawW, drawH, alpha, lerp(lr,hR,slot.fog), lerp(lg,hG,slot.fog), lerp(lb,hB,slot.fog))
        end
    end
end

-- Draw low grounded stones/boulders and concrete curb tubes (never floating giant logs!).
local function drawGroundDecor(panel, items, x, w, seamY, floorH, refH, panX, alpha, lr,lg,lb, hR,hG,hB, narrow)
    if not items or #items <= 0 or not panel.drawTextureScaled then return end
    local li, ri, maxSide = 0, 0, narrow and 1 or #DECOR_LEFT
    for i = 1, #items do
        local a = items[i]
        local useLeft = (a.sideSign < 0 and li < maxSide) or (ri >= maxSide)
        local slot = nil
        if useLeft and li < maxSide then li = li + 1; slot = DECOR_LEFT[li]
        elseif ri < maxSide then ri = ri + 1; slot = DECOR_RIGHT[ri] end
        if slot then
            local hFrac = (a.kind == "tube") and 0.14 or 0.24
            local drawH = math.max(12, math.floor(refH * hFrac))
            local drawW = math.max(18, math.floor(drawH * clamp(a.tw / a.th, 0.70, 2.20)))
            local drawX = x + math.floor(w * slot.xFrac - drawW * 0.5 + panX * slot.parallax)
            local footY = seamY + math.floor(floorH * slot.depthFrac)
            local oh = (a.oh and a.oh > 0) and a.oh or a.th
            local padFrac = clamp((oh - ((a.oy or 0) + a.th)) / oh, 0, 0.30)
            local drawY = footY - drawH + math.floor(drawH * (padFrac + 0.08))
            drawGroundShadow(panel, drawX + math.floor(drawW * 0.5), footY - 1, drawW, alpha * 0.65)
            panel:drawTextureScaled(a.tex, drawX, drawY, drawW, drawH, alpha, lerp(lr,hR,slot.fog), lerp(lg,hG,slot.fog), lerp(lb,hB,slot.fog))
        end
    end
end

-- Animated stars, parabolic sun/moon arc, and smoothly-looped wind-drifting clouds (zero allocs!).
local function drawCelestialSky(panel, state, sky, x, y, w, skyH, alpha, paused, nowMs)
    local tSec = paused and 0 or (nowMs * 0.001)
    local windMul = 1.0 + clamp(sky.wind or 0.15, 0, 1) * 1.8
    if not paused then
        local lastMs = state.cloudLastMs or 0
        local dt = (lastMs > 0) and clamp((nowMs - lastMs) * 0.001, 0, 0.25) or 0
        state.cloudLastMs = nowMs
        state.cloudPhase = ((state.cloudPhase or 0) + dt * windMul) % 10000
    end
    local h = sky.hour or 14.0
    -- 1. Twinkling stars during dusk, night & pre-dawn.
    local starA = sky.starAlpha or 0
    if starA > 0.03 then
        for i = 1, #STAR_POOL do
            local st = STAR_POOL[i]
            local tw = paused and 0.85 or (0.65 + 0.35 * math.sin(tSec * st.r + st.p))
            panel:drawRect(x + math.floor(st.x * w), y + math.floor(st.y * skyH), st.s, st.s, alpha * starA * tw * 0.90, 0.94, 0.96, 1.0)
        end
    end
    -- 2. Smooth Sun arc (05:12 -> 19:36).
    local sunA = sky.sunAlpha or 0
    if sunA > 0.03 then
        local u = clamp((h - 5.2) / 14.4, 0, 1)
        local arc = 4.0 * u * (1.0 - u)
        local sx = x + math.floor((0.10 + u * 0.80) * w)
        local sy = y + math.floor((0.76 - arc * 0.62) * skyH)
        local sz = math.max(12, math.floor(skyH * 0.16))
        local low = 1.0 - arc
        local sR, sG, sB = 1.0, lerp(0.96, 0.62, low), lerp(0.84, 0.32, low)
        panel:drawRect(sx - sz, sy - sz, sz * 2, sz * 2, alpha * sunA * 0.18, sR, sG * 0.9, sB * 0.7)
        local mid = math.floor(sz * 0.65)
        panel:drawRect(sx - mid, sy - mid, mid * 2, mid * 2, alpha * sunA * 0.42, sR, sG, sB)
        local core = math.floor(sz * 0.38)
        panel:drawRect(sx - core, sy - core, core * 2, core * 2, alpha * sunA * 0.94, 1.0, lerp(0.98, 0.82, low), lerp(0.90, 0.56, low))
    end
    -- 3. Smooth Moon arc (19:00 -> 05:48).
    local moonA = sky.moonAlpha or 0
    if moonA > 0.03 then
        local mh = (h >= 19.0) and (h - 19.0) or (h + 5.0)
        local u = clamp(mh / 10.8, 0, 1)
        local arc = 4.0 * u * (1.0 - u)
        local mx = x + math.floor((0.14 + u * 0.72) * w)
        local my = y + math.floor((0.70 - arc * 0.54) * skyH)
        local mz = math.max(10, math.floor(skyH * 0.12))
        panel:drawRect(mx - mz, my - mz, mz * 2, mz * 2, alpha * moonA * 0.16, 0.72, 0.82, 0.98)
        local core = math.floor(mz * 0.48)
        panel:drawRect(mx - core, my - core, core * 2, core * 2, alpha * moonA * 0.90, 0.88, 0.93, 1.0)
    end
    -- 4. Soft feathered multi-tier clouds wrapped cleanly off-screen via continuous dt phase!
    local ov = sky.overcast or 0
    local isNight = (h >= 19.5 or h < 5.5)
    local cR, cG, cB
    if isNight then
        cR, cG, cB = lerp(sky.midR, 0.42, 0.28), lerp(sky.midG, 0.48, 0.28), lerp(sky.midB, 0.60, 0.30)
    else
        cR, cG, cB = lerp(sky.horR, 0.96, 0.48 * (1 - ov)), lerp(sky.horG, 0.96, 0.48 * (1 - ov)), lerp(sky.horB, 0.98, 0.48 * (1 - ov))
        if ov > 0.35 then cR, cG, cB = cR * 0.68, cG * 0.70, cB * 0.76 end
    end
    local baseA = alpha * clamp((isNight and 0.10 or 0.14) + ov * (isNight and 0.16 or 0.26), 0.08, 0.40)
    local phase = state.cloudPhase or 0
    for i = 1, #CLOUD_POOL do
        local cl = CLOUD_POOL[i]
        -- Each cloud exits 100% past the right edge before re-entering off-screen to the left (zero popping!).
        local margin = cl.w + 0.06
        local span = 1.0 + margin * 2
        local cxFrac = ((cl.x + phase * cl.spd) % span) - margin
        local cw = math.max(24, math.floor(cl.w * w))
        local ch = math.max(5, math.floor(cl.h * skyH))
        local cx = x + math.floor(cxFrac * w)
        local cy = y + math.floor(cl.y * skyH)
        -- Soft 3-tier feathered cloud silhouette (no sharp floating boxes!).
        panel:drawRect(cx, cy, cw, ch, baseA * 0.42, cR, cG, cB)
        panel:drawRect(cx + math.floor(cw * 0.10), cy - math.max(2, math.floor(ch * 0.35)), math.floor(cw * 0.80), ch, baseA * 0.56, cR, cG, cB)
        panel:drawRect(cx + math.floor(cw * 0.24), cy - math.max(3, math.floor(ch * 0.70)), math.floor(cw * 0.48), math.max(4, math.floor(ch * 0.78)), baseA * 0.44, cR, cG, cB)
    end
end

local function drawDirectedScene(panel, state, x, y, w, h, alpha, panX, bottomOffset, paused, nowMs)
    local snap, sky = state.snapshot, state.skyPalette
    local lr, lg, lb = snap.lightR, snap.lightG, snap.lightB
    local playH = math.max(48, h - bottomOffset)
    local fov = math.max(w * 0.72, playH * 1.45)
    -- Lower seamY closer to actor ankles so walls, buildings, doors & rooms stand tall!
    local horizonY = y + math.floor(playH * (snap.indoors and 0.57 or 0.55))
    local seamY = horizonY + math.floor((EYE_H / FAR_Z) * fov)
    local skyH = math.max(24, seamY - y)
    local floorH = math.max(36, y + playH - seamY)
    local hR, hG, hB = snap.indoors and (lr*0.20) or sky.horR, snap.indoors and (lg*0.20) or sky.horG, snap.indoors and (lb*0.22) or sky.horB

    if snap.indoors then
        drawFourWallRoom(panel, snap, x, y, w, seamY, panX, alpha, lr, lg, lb, sky)
    else
        drawGradient(panel, x, y, w, seamY - y, alpha, SKY_STRIPS, sky.topR,sky.topG,sky.topB, sky.midR,sky.midG,sky.midB, sky.horR,sky.horG,sky.horB)
        drawCelestialSky(panel, state, sky, x, y, w, skyH, alpha, paused, nowMs)
        local isOrganic = (snap.role == "forest" or snap.role == "open_field" or snap.role == "shoreline")
        local prof = isOrganic and RIDGE_FOREST or RIDGE_URBAN
        drawSkyline(panel, x, w, seamY, skyH, panX, alpha * 0.72, prof, lerp(sky.horR,lr*0.18,0.42), lerp(sky.horG,lg*0.20,0.42), lerp(sky.horB,lb*0.24,0.42), 0.12, 0.72, isOrganic)
        drawSkyline(panel, x, w, seamY, skyH, panX, alpha * 0.90, RIDGE_FOREST, lerp(sky.horR,lr*0.12,0.68), lerp(sky.horG,lg*0.15,0.68), lerp(sky.horB,lb*0.14,0.68), 0.22, 0.42, true)
        drawWaterBand(panel, snap, x, w, seamY, playH, alpha, sky, lr, lg, lb)
        drawExteriorFacade(panel, snap, x, y, w, seamY, skyH, panX, alpha, lr, lg, lb, sky)
        drawFenceRun(panel, snap, x, w, seamY, skyH, panX, alpha, lr, lg, lb)
    end
    drawFloorCorridor(panel, snap, x, y, w, h, horizonY, seamY, fov, panX, alpha * 0.98, lr,lg,lb, hR,hG,hB)
    local narrow = (w < 420)
    if not snap.indoors then
        drawLawnTufts(panel, snap, x, w, seamY, floorH, panX, alpha * 0.90, lr, lg, lb, state.env and state.env.isSnowing == true)
        drawGroundedItems(panel, snap.trees, TREE_LEFT, TREE_RIGHT, x, w, seamY, floorH, skyH, panX, alpha * 0.92, lr,lg,lb, hR,hG,hB, narrow, false, false)
        drawPoles(panel, snap.poles, x, w, seamY, floorH, skyH, panX, alpha * 0.96, lr,lg,lb, hR,hG,hB, narrow, state.env and state.env.isNight == true)
        drawGroundedItems(panel, snap.foliage, FOLIAGE_LEFT, FOLIAGE_RIGHT, x, w, seamY, floorH, skyH, panX, alpha * 0.94, lr,lg,lb, hR,hG,hB, narrow, false, true)
        drawGroundDecor(panel, snap.groundDecor, x, w, seamY, floorH, skyH, panX, alpha * 0.94, lr,lg,lb, hR,hG,hB, narrow)
    end
    drawGroundedItems(panel, snap.props, PROP_LEFT, PROP_RIGHT, x, w, seamY, floorH, skyH, panX, alpha * 0.96, lr,lg,lb, hR,hG,hB, narrow, true, false)

    local mistH = math.max(12, math.floor(playH * 0.11))
    panel:drawRect(x, seamY - math.floor(mistH * 0.55), w, mistH, alpha * (snap.indoors and 0.08 or 0.16), hR, hG, hB)
    panel:drawRect(x, y, w, h, alpha * 0.11, 0.02, 0.03, 0.04)
    local vigH = math.max(14, math.floor(h * 0.14))
    panel:drawRect(x, y, w, vigH, alpha * 0.16, 0.01, 0.02, 0.03)
    panel:drawRect(x, y + h - vigH, w, vigH, alpha * 0.20, 0.01, 0.02, 0.03)
end

local function drawStaticStage(panel, state, x, y, w, h, alpha, overscan, panX)
    local tex, tint = state.staticTexture, state.effectiveTint or state.staticTint or DEFAULT_TINT
    if tex and panel.drawTextureScaled then
        panel:drawTextureScaled(tex, x - math.floor(overscan * 0.5) + panX, y, w + overscan, h, alpha, tint.r or 1, tint.g or 1, tint.b or 1)
    else panel:drawRect(x, y, w, h, alpha, state.skyPalette.midR * 0.6, state.skyPalette.midG * 0.6, state.skyPalette.midB * 0.65) end
end

function Backdrop.Draw(panel, state, x, y, w, h, alpha, opts)
    if not panel or type(state) ~= "table" or alpha <= 0.001 or w <= 0 or h <= 0 then return end
    opts = (type(opts) == "table") and opts or EMPTY_OPTS
    local drawAlpha = alpha * (tonumber(opts.entranceProgress) or 1)
    if drawAlpha <= 0.001 then return end
    local manageStencil = (opts.manageStencil ~= false)
    if manageStencil and panel.setStencilRect then panel:setStencilRect(x, y, w, h) end
    local overscan, panX, bottomOffset = tonumber(opts.overscan) or 0, tonumber(opts.panX) or 0, tonumber(opts.bottomOffset) or 0
    local nowMs = (opts.paused ~= true) and nowMillis() or 0
    if opts.paused ~= true then panX = panX + sin(nowMs * 0.00045) * 5 end
    if state.resolvedMode == "environment" and state.snapshot and state.snapshot.hasAnyAsset then
        drawDirectedScene(panel, state, x, y, w, h, drawAlpha * 0.96, panX, bottomOffset, opts.paused == true, nowMs)
    else drawStaticStage(panel, state, x, y, w, h, drawAlpha * (opts.staticAlphaScale or 0.94), overscan, panX) end
    local spot = opts.spotlight
    if type(spot) == "table" and spot.accent then
        local spotW, spotCx, a = math.floor(tonumber(spot.width) or (w * 0.28)), math.floor(tonumber(spot.cx) or (x + w * 0.5)), spot.accent
        panel:drawRect(spotCx - math.floor(spotW * 0.5), y, spotW, h, alpha * 0.04, a.r or 0.4, a.g or 0.8, a.b or 0.7)
    end
    local atm = atmosphereService()
    if atm and type(atm.StepAndDraw) == "function" and state.atmosphereState then
        state.atmosphereOpts.bottomOffset = bottomOffset
        atm.StepAndDraw(panel, state.atmosphereState, x, y, w, h, alpha, opts.paused == true, state.atmosphereOpts)
    end
    if manageStencil and panel.clearStencilRect then panel:clearStencilRect() end
end

return Backdrop
