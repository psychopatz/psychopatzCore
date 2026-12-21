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

local EMPTY_OPTS, DEFAULT_TINT = {}, { r = 0.85, g = 0.90, b = 0.95 }
local SKY_STRIPS, CEIL_STRIPS, NEAR_Z = 14, 6, 0.45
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
local TREE_LEFT = { { xFrac = 0.08, scale = 0.90, parallax = 0.34, fog = 0.16 }, { xFrac = 0.22, scale = 0.68, parallax = 0.22, fog = 0.34 } }
local TREE_RIGHT = { { xFrac = 0.92, scale = 0.92, parallax = 0.34, fog = 0.16 }, { xFrac = 0.78, scale = 0.68, parallax = 0.22, fog = 0.34 } }
local PROP_LEFT = { { xFrac = 0.09, scale = 0.78, depthFrac = 0.62, parallax = 0.56, fog = 0.04 }, { xFrac = 0.19, scale = 0.64, depthFrac = 0.36, parallax = 0.38, fog = 0.16 } }
local PROP_RIGHT = { { xFrac = 0.91, scale = 0.78, depthFrac = 0.62, parallax = 0.56, fog = 0.04 }, { xFrac = 0.81, scale = 0.64, depthFrac = 0.36, parallax = 0.38, fog = 0.16 } }
local FOLIAGE_LEFT = { { xFrac = 0.14, depthFrac = 0.20, parallax = 0.42, fog = 0.18 }, { xFrac = 0.34, depthFrac = 0.08, parallax = 0.28, fog = 0.30 } }
local FOLIAGE_RIGHT = { { xFrac = 0.86, depthFrac = 0.22, parallax = 0.42, fog = 0.18 }, { xFrac = 0.66, depthFrac = 0.08, parallax = 0.28, fog = 0.30 } }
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
    if type(env) == "table" then
        local overcast = math.max(clamp(env.rainIntensity or 0, 0, 1) * 0.72, clamp(env.fogIntensity or 0, 0, 1) * 0.65, env.isStorm and 0.85 or 0)
        if overcast > 0.05 then
            local gT, gM, gH = env.isNight and 0.10 or 0.30, env.isNight and 0.14 or 0.42, env.isNight and 0.20 or 0.54
            tR, tG, tB = lerp(tR, gT, overcast), lerp(tG, gT + 0.02, overcast), lerp(tB, gT + 0.04, overcast)
            mR, mG, mB = lerp(mR, gM, overcast), lerp(mG, gM + 0.02, overcast), lerp(mB, gM + 0.04, overcast)
            hR, hG, hB = lerp(hR, gH, overcast), lerp(hG, gH + 0.02, overcast), lerp(hB, gH + 0.04, overcast)
        end
    end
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
    local segW = math.max(organic and 18 or 24, math.ceil(w / (organic and (count * 1.6) or count))) + 2
    local reps = math.ceil(w / segW) + 2
    local baseX = x - segW + (math.floor(panX * parallax) % segW)
    for i = 0, reps do
        local sh = math.max(10, math.floor(skyH * profile[(i % count) + 1] * heightMul))
        panel:drawRect(baseX + i * segW, horizonY - sh, segW + 1, sh + 2, alpha, r, g, b)
    end
end

-- Un-shear a single-face PZ WallN/WallW/window/door sprite strictly inside [panelX..panelX+panelW].
-- Infers real tileScale from texture oh (>=192 -> 2x) so Core.getTileScale() mismatches
-- can NEVER blow up windows, doors, or walls across the screen!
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
    -- Clamp X strictly to [panelX .. panelX + panelW]; keep Y un-sheared flat horizontal!
    local yOff1 = isN and ((oy - wallTop - hh * ((ox - hw) / hw)) / wh) or ((oy - wallTop - hh * (1 - ox / hw)) / wh)
    local yOff2 = isN and ((oy - wallTop - hh * ((ox + tw - hw) / hw)) / wh) or ((oy - wallTop - hh * (1 - (ox + tw) / hw)) / wh)
    local yOff3 = isN and ((oy + th - wallTop - hh * ((ox + tw - hw) / hw)) / wh) or ((oy + th - wallTop - hh * (1 - (ox + tw) / hw)) / wh)
    local yOff4 = isN and ((oy + th - wallTop - hh * ((ox - hw) / hw)) / wh) or ((oy + th - wallTop - hh * (1 - ox / hw)) / wh)
    local y1 = panelY + clamp(yOff1, -0.18, 1.18) * panelH
    local y2 = panelY + clamp(yOff2, -0.18, 1.18) * panelH
    local y3 = panelY + clamp(yOff3, -0.18, 1.18) * panelH
    local y4 = panelY + clamp(yOff4, -0.18, 1.18) * panelH
    drawQuad(panel, asset.tex, panelX, y1, panelX + panelW, y2, panelX + panelW, y3, panelX, y4, lr, lg, lb, alpha)
end

-- Draw split doors (baseboard-flush) and windows (mid-wall + strictly inset sky cutout).
-- When isHouseExterior is true: centers 1 door w/ stoop & flanks windows symmetrically w/ shutters!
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
            local dy = wallBotY - dH
            -- Door casing/trim + porch overhang & concrete stoop for house exteriors.
            if isHouseExterior then
                panel:drawRect(dx - 3, dy - 3, dW + 6, dH + 3, alpha * 0.85, lr * 0.20, lg * 0.20, lb * 0.22)
                panel:drawRect(dx - 6, dy - 6, dW + 12, 5, alpha * 0.92, lr * 0.16, lg * 0.17, lb * 0.20)
                panel:drawRect(dx - 8, wallBotY - 3, dW + 16, 6, alpha * 0.92, lr * 0.52, lg * 0.52, lb * 0.50)
            end
            if style == "glass" then
                drawGradient(panel, dx + 3, dy + 3, math.max(8, dW - 6), math.max(10, dH - 8), alpha * 0.80, 3, sky.topR*0.6, sky.topG*0.6, sky.topB*0.6, sky.horR*0.7, sky.horG*0.7, sky.horB*0.7)
            end
            drawUnshearedPanel(panel, door, dx, dy, dW, dH, lr, lg, lb, alpha * 0.98)
            if style == "metal" then
                panel:drawRect(dx + 2, dy + math.floor(dH * 0.48), dW - 4, 2, alpha * 0.35, 0.06, 0.06, 0.08)
            end
        end
    end
    if windows and #windows > 0 then
        local wLim = narrow and 1 or math.min(#windows, #WINDOW_SLOTS)
        local sillY = wallBotY - math.floor(wallH * 0.28)
        for i = 1, wLim do
            local winH = math.max(26, math.floor(wallH * 0.46))
            local winW = math.max(24, math.floor(winH * 0.78))
            local slotX = isHouseExterior and ((i == 1) and (narrow and 0.76 or 0.22) or 0.78) or (narrow and 0.66 or WINDOW_SLOTS[i])
            local wx = zoneX + math.floor(zoneW * slotX - winW * 0.5 + panX * 0.26)
            local wy = sillY - winH
            -- Decorative exterior shutters flanking house windows.
            if isHouseExterior then
                local shW = math.max(5, math.floor(winW * 0.22))
                panel:drawRect(wx - shW - 1, wy, shW, winH, alpha * 0.90, lr * 0.16, lg * 0.24, lb * 0.22)
                panel:drawRect(wx + winW + 1, wy, shW, winH, alpha * 0.90, lr * 0.16, lg * 0.24, lb * 0.22)
            end
            -- Strictly inset glass opening (sky glows brightly even behind tinted PZ window sprites!).
            local padX, padY = math.max(3, math.floor(winW * 0.16)), math.max(3, math.floor(winH * 0.14))
            local gx, gy, gw, gh = wx + padX, wy + padY, math.max(8, winW - padX * 2), math.max(8, winH - padY * 2)
            drawGradient(panel, gx, gy, gw, gh, alpha * 0.98, 4, sky.topR,sky.topG,sky.topB, sky.horR,sky.horG,sky.horB)
            panel:drawRect(gx, gy + math.floor(gh * 0.72), gw, math.max(3, math.ceil(gh * 0.28)), alpha * 0.76, sky.horR * 0.22, sky.horG * 0.28, sky.horB * 0.24)
            drawUnshearedPanel(panel, windows[i], wx, wy, winW, winH, lr, lg, lb, alpha * 0.78)
            -- Soft daylight/moonlight pane sheen keeps window unmistakably lit against dark walls.
            panel:drawRect(gx + 1, gy + 1, math.max(4, math.floor(gw * 0.42)), math.max(4, math.floor(gh * 0.55)), alpha * 0.16, sky.horR, sky.horG, sky.horB)
            panel:drawRect(wx - 2, sillY - 2, winW + 4, 4, alpha * 0.76, lr * 0.14, lg * 0.14, lb * 0.16)
        end
    end
end

local function drawFourWallRoom(panel, snap, x, y, w, wallBotY, panX, alpha, lr, lg, lb, sky)
    local wallH = math.max(24, wallBotY - y)
    drawGradient(panel, x, y, w, wallH, alpha, CEIL_STRIPS, lr*0.16,lg*0.17,lb*0.19, lr*0.30,lg*0.30,lb*0.32)
    local sideW = math.floor(w * 0.08)
    local backX, backW = x + sideW, w - sideW * 2
    local stepW = math.floor(backW / 4)
    local panelW = stepW + 6
    local wallShift = math.floor(panX * 0.22)
    if #snap.walls > 0 then
        for i = 0, 3 do
            drawUnshearedPanel(panel, snap.walls[(i % #snap.walls) + 1], backX + i * stepW + wallShift, y, panelW, wallH, lr, lg, lb, alpha * 0.96)
        end
        drawUnshearedPanel(panel, snap.walls[1], x, y, sideW + 4, wallH, lr * 0.72, lg * 0.72, lb * 0.75, alpha * 0.96)
        drawUnshearedPanel(panel, snap.walls[1], x + w - sideW - 4, y, sideW + 6, wallH, lr * 0.72, lg * 0.72, lb * 0.75, alpha * 0.96)
    else
        for i = 0, 3 do
            local px = backX + i * stepW + wallShift
            panel:drawRect(px, y, panelW, wallH, alpha * 0.94, lr * 0.34, lg * 0.35, lb * 0.37)
            panel:drawRect(px, y, 2, wallH, alpha * 0.35, 0.02, 0.02, 0.03)
        end
        panel:drawRect(x, y, sideW + 2, wallH, alpha * 0.96, lr * 0.24, lg * 0.25, lb * 0.27)
        panel:drawRect(x + w - sideW - 2, y, sideW + 2, wallH, alpha * 0.96, lr * 0.24, lg * 0.25, lb * 0.27)
    end
    drawOpeningsOnWall(panel, snap.doors, snap.windows, backX, backW, wallBotY, wallH, panX, alpha, lr, lg, lb, sky, false)
    panel:drawRect(x, y, w, 4, alpha * 0.50, 0.02, 0.02, 0.03)
    panel:drawRect(x, wallBotY - 4, w, 5, alpha * 0.65, 0.02, 0.02, 0.03)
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
    -- Watertight stepped pitched gable roof strictly ABOVE facY (never overlaps wall face, zero tier gaps!).
    local roofH = math.max(12, math.floor(skyH * 0.18))
    local tierH = math.max(4, math.floor(roofH / 3))
    local rR, rG, rB = lr * 0.18, lg * 0.20, lb * 0.22
    panel:drawRect(facX - 8, math.max(y + 1, facY - tierH), facW + 16, tierH + 2, alpha * 0.98, rR, rG, rB)
    panel:drawRect(facX + math.floor(facW * 0.08), math.max(y + 1, facY - tierH * 2), math.floor(facW * 0.84), tierH + 2, alpha * 0.98, rR * 1.15, rG * 1.15, rB * 1.18)
    panel:drawRect(facX + math.floor(facW * 0.20), math.max(y + 1, facY - tierH * 3), math.floor(facW * 0.60), tierH + 2, alpha * 0.98, rR * 1.28, rG * 1.28, rB * 1.30)
    panel:drawRect(facX - 8, facY, facW + 16, 2, alpha * 0.65, lr * 0.68, lg * 0.68, lb * 0.72)
    panel:drawRect(facX, seamY - 4, facW, 4, alpha * 0.55, 0.03, 0.03, 0.04)
    drawOpeningsOnWall(panel, snap.exteriorDoors, snap.exteriorWindows, facX, facW, seamY, facH, panX * 0.25, alpha, lr * 0.94, lg * 0.94, lb * 0.96, sky, true)
end

-- Coherent horizontal yard fence run with center gate opening (styled by real fence type!).
local function drawFenceRun(panel, snap, x, w, seamY, skyH, panX, alpha, lr, lg, lb)
    local hasFence = (snap.fences and #snap.fences > 0)
    if not hasFence and snap.role ~= "suburban" then return end
    local style = hasFence and (snap.fences[1].kind or "wood") or "wood"
    local fH = math.max(22, math.floor(skyH * ((style == "chainlink") and 0.46 or 0.36)))
    local fy = seamY - fH + 4
    local gateW = math.floor(w * ((w < 460) and 0.36 or 0.24))
    local gx1 = x + math.floor((w - gateW) * 0.5 + panX * 0.32)
    local gx2 = gx1 + gateW
    -- Left & right fence wings (stops cleanly at gate posts!).
    local leftW = math.max(0, gx1 - x)
    local rightW = math.max(0, x + w - gx2)
    if style == "chainlink" then
        local wireR, wireG, wireB = lr * 0.46, lg * 0.48, lb * 0.52
        panel:drawRect(x, fy, leftW, fH, alpha * 0.18, wireR, wireG, wireB)
        panel:drawRect(gx2, fy, rightW, fH, alpha * 0.18, wireR, wireG, wireB)
        panel:drawRect(x, fy, leftW, 3, alpha * 0.85, wireR, wireG, wireB)
        panel:drawRect(gx2, fy, rightW, 3, alpha * 0.85, wireR, wireG, wireB)
        panel:drawRect(x, fy + math.floor(fH * 0.52), leftW, 2, alpha * 0.55, wireR, wireG, wireB)
        panel:drawRect(gx2, fy + math.floor(fH * 0.52), rightW, 2, alpha * 0.55, wireR, wireG, wireB)
        local step = math.max(48, math.floor(w * 0.08))
        for px = x, gx1, step do panel:drawRect(px, fy - 2, 4, fH + 4, alpha * 0.90, wireR * 0.72, wireG * 0.72, wireB * 0.76) end
        for px = gx2, x + w, step do panel:drawRect(px, fy - 2, 4, fH + 4, alpha * 0.90, wireR * 0.72, wireG * 0.72, wireB * 0.76) end
    elseif style == "brick" then
        local bR, bG, bB = lr * 0.44, lg * 0.30, lb * 0.26
        panel:drawRect(x, fy, leftW, fH, alpha * 0.94, bR, bG, bB)
        panel:drawRect(gx2, fy, rightW, fH, alpha * 0.94, bR, bG, bB)
        panel:drawRect(x, fy - 3, leftW, 4, alpha * 0.95, lr * 0.58, lg * 0.56, lb * 0.52)
        panel:drawRect(gx2, fy - 3, rightW, 4, alpha * 0.95, lr * 0.58, lg * 0.56, lb * 0.52)
    else
        local wR, wG, wB = lr * 0.46, lg * 0.34, lb * 0.22
        panel:drawRect(x, fy + math.floor(fH * 0.22), leftW, 4, alpha * 0.92, wR * 0.85, wG * 0.85, wB * 0.85)
        panel:drawRect(x, fy + math.floor(fH * 0.68), leftW, 4, alpha * 0.92, wR * 0.85, wG * 0.85, wB * 0.85)
        panel:drawRect(gx2, fy + math.floor(fH * 0.22), rightW, 4, alpha * 0.92, wR * 0.85, wG * 0.85, wB * 0.85)
        panel:drawRect(gx2, fy + math.floor(fH * 0.68), rightW, 4, alpha * 0.92, wR * 0.85, wG * 0.85, wB * 0.85)
        local pStep = math.max(14, math.floor(w * 0.022))
        for px = x, gx1 - 6, pStep do panel:drawRect(px, fy, math.max(5, pStep - 6), fH, alpha * 0.94, wR, wG, wB) end
        for px = gx2, x + w - 4, pStep do panel:drawRect(px, fy, math.max(5, pStep - 6), fH, alpha * 0.94, wR, wG, wB) end
    end
    -- Taller gate posts framing the walkway opening.
    panel:drawRect(gx1 - 4, fy - 5, 6, fH + 7, alpha * 0.96, lr * 0.24, lg * 0.24, lb * 0.26)
    panel:drawRect(gx2 - 2, fy - 5, 6, fH + 7, alpha * 0.96, lr * 0.24, lg * 0.24, lb * 0.26)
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
    if snap.floorQuadCount <= 0 or type(drawQuad) ~= "function" then return end
    local cx = x + w * 0.5
    local camX, camY = 0.5 - clamp(panX / math.max(120, w * 0.35), -0.60, 0.60), -CAM_BACK
    local fq = snap.floorQuads
    for i = 0, snap.floorQuadCount - 1 do
        local b = i * FQ_STRIDE
        local z1, z2, z3, z4 = fq[b+3]-camY, fq[b+5]-camY, fq[b+7]-camY, fq[b+9]-camY
        if z1 >= NEAR_Z and z2 >= NEAR_Z and z3 >= NEAR_Z and z4 >= NEAR_Z then
            local fog = clamp(((z1 + z3) * 0.5 - 3.0) * (snap.indoors and 0.04 or 0.07), 0, snap.indoors and 0.22 or 0.46)
            drawQuad(panel, fq[b+1],
                cx + ((fq[b+2]-camX)/z1)*fov, horizonY + (EYE_H/z1)*fov,
                cx + ((fq[b+4]-camX)/z2)*fov, horizonY + (EYE_H/z2)*fov,
                cx + ((fq[b+6]-camX)/z3)*fov, horizonY + (EYE_H/z3)*fov,
                cx + ((fq[b+8]-camX)/z4)*fov, horizonY + (EYE_H/z4)*fov,
                lerp(lr, hR, fog), lerp(lg, hG, fog), lerp(lb, hB, fog), alpha)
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
local function drawGroundedItems(panel, items, leftSlots, rightSlots, x, w, seamY, floorH, refH, panX, alpha, lr,lg,lb, hR,hG,hB, narrow, withShadow, isFoliage)
    if not items or #items <= 0 or not panel.drawTextureScaled then return end
    local li, ri, maxSide = 0, 0, narrow and 1 or 2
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

local function drawDirectedScene(panel, state, x, y, w, h, alpha, panX, bottomOffset)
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
        drawGroundedItems(panel, snap.trees, TREE_LEFT, TREE_RIGHT, x, w, seamY, floorH, skyH, panX, alpha * 0.92, lr,lg,lb, hR,hG,hB, narrow, false, false)
        drawGroundedItems(panel, snap.foliage, FOLIAGE_LEFT, FOLIAGE_RIGHT, x, w, seamY, floorH, skyH, panX, alpha * 0.94, lr,lg,lb, hR,hG,hB, narrow, false, true)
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
    if opts.paused ~= true then panX = panX + math.sin(nowMillis() * 0.00045) * 5 end
    if state.resolvedMode == "environment" and state.snapshot and state.snapshot.hasAnyAsset then
        drawDirectedScene(panel, state, x, y, w, h, drawAlpha * 0.96, panX, bottomOffset)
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
