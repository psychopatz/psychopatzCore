-- Rule-Based 4-Wall Flat Layered 2.5D Stage Orchestrator for PsychopatzCore.
-- Delegates sprite classification to Backdrop_Taxonomy, sampling to Backdrop_Sampler,
-- indoor rooms to Backdrop_Architecture, and sky/fences/foliage to Backdrop_Exterior.
-- Zero PNG backdrops, zero duplicated props, zero per-frame allocations, Kahlua2-safe.

require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackgrounds"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationAtmosphere"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop_Sampler"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop_Architecture"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop_Exterior"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop_Props"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop_Schema"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Conversation = PsychopatzCore.Conversation
local Arch = Conversation.BackdropArchitecture
local Ext = Conversation.BackdropExterior
local Props = Conversation.BackdropProps
local Schema = Conversation.BackdropSchema
local Backdrop = Conversation.Backdrop or {}
Conversation.Backdrop = Backdrop

Backdrop.REFRESH_MS, Backdrop.RESAMPLE_DISTANCE_TILES = 2000, 3
Backdrop.PORTRAIT_HALF_U, Backdrop.PORTRAIT_HALF_V = 4, 4
Backdrop.STAGE_HALF_U, Backdrop.STAGE_HALF_V = 5, 5
Backdrop.PORTRAIT_MAX_COMMANDS, Backdrop.STAGE_MAX_COMMANDS = 180, 180

local floor, max, min, abs, sin = math.floor, math.max, math.min, math.abs, math.sin
local EMPTY_OPTS, DEFAULT_TINT = {}, { r = 0.85, g = 0.90, b = 0.95 }
local SKY_STRIPS, NEAR_Z = 10, 0.45
local EYE_H, CAM_BACK, FAR_Z = 1.02, 3.40, 13.80
local FQ_STRIDE = Conversation.BackdropSampler.FLOOR_QUAD_STRIDE
local cachedEnvService = nil

local TREE_LEFT = { { xFrac = 0.07, scale = 0.92, parallax = 0.34, fog = 0.14 }, { xFrac = 0.21, scale = 0.72, parallax = 0.24, fog = 0.30 }, { xFrac = 0.34, scale = 0.56, parallax = 0.16, fog = 0.44 } }
local TREE_RIGHT = { { xFrac = 0.93, scale = 0.94, parallax = 0.34, fog = 0.14 }, { xFrac = 0.79, scale = 0.72, parallax = 0.24, fog = 0.30 }, { xFrac = 0.66, scale = 0.56, parallax = 0.16, fog = 0.44 } }
-- Kept strictly in outer wings behind NPC depth plane (never collides with SquadStage slots 0.28 / 0.50 / 0.72!).
local PROP_LEFT = { { xFrac = 0.06, scale = 0.78, depthFrac = 0.08, parallax = 0.30, fog = 0.08 }, { xFrac = 0.16, scale = 0.68, depthFrac = 0.04, parallax = 0.24, fog = 0.14 }, { xFrac = 0.11, scale = 0.60, depthFrac = 0.16, parallax = 0.34, fog = 0.06 } }
local PROP_RIGHT = { { xFrac = 0.94, scale = 0.78, depthFrac = 0.08, parallax = 0.30, fog = 0.08 }, { xFrac = 0.84, scale = 0.68, depthFrac = 0.04, parallax = 0.24, fog = 0.14 }, { xFrac = 0.89, scale = 0.60, depthFrac = 0.16, parallax = 0.34, fog = 0.06 } }
local POLE_LEFT = { { xFrac = 0.14, scale = 0.96, depthFrac = 0.14, parallax = 0.44, fog = 0.12 } }
local POLE_RIGHT = { { xFrac = 0.86, scale = 0.96, depthFrac = 0.14, parallax = 0.44, fog = 0.12 } }
local DECOR_LEFT = { { xFrac = 0.15, depthFrac = 0.18, parallax = 0.46, fog = 0.10 }, { xFrac = 0.29, depthFrac = 0.11, parallax = 0.36, fog = 0.16 }, { xFrac = 0.41, depthFrac = 0.07, parallax = 0.26, fog = 0.22 }, { xFrac = 0.22, depthFrac = 0.30, parallax = 0.50, fog = 0.06 } }
local DECOR_RIGHT = { { xFrac = 0.85, depthFrac = 0.18, parallax = 0.46, fog = 0.10 }, { xFrac = 0.71, depthFrac = 0.11, parallax = 0.36, fog = 0.16 }, { xFrac = 0.59, depthFrac = 0.07, parallax = 0.26, fog = 0.22 }, { xFrac = 0.78, depthFrac = 0.30, parallax = 0.50, fog = 0.06 } }
local FOLIAGE_LEFT = { { xFrac = 0.08, depthFrac = 0.34, parallax = 0.48, fog = 0.10 }, { xFrac = 0.17, depthFrac = 0.14, parallax = 0.34, fog = 0.18 }, { xFrac = 0.26, depthFrac = 0.26, parallax = 0.40, fog = 0.14 }, { xFrac = 0.34, depthFrac = 0.10, parallax = 0.26, fog = 0.26 }, { xFrac = 0.42, depthFrac = 0.22, parallax = 0.32, fog = 0.20 }, { xFrac = 0.12, depthFrac = 0.52, parallax = 0.54, fog = 0.06 } }
local FOLIAGE_RIGHT = { { xFrac = 0.92, depthFrac = 0.36, parallax = 0.48, fog = 0.10 }, { xFrac = 0.83, depthFrac = 0.14, parallax = 0.34, fog = 0.18 }, { xFrac = 0.74, depthFrac = 0.26, parallax = 0.40, fog = 0.14 }, { xFrac = 0.66, depthFrac = 0.10, parallax = 0.26, fog = 0.26 }, { xFrac = 0.58, depthFrac = 0.22, parallax = 0.32, fog = 0.20 }, { xFrac = 0.88, depthFrac = 0.52, parallax = 0.54, fog = 0.06 } }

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
        overcast = max(clamp(env.rainIntensity or 0, 0, 1) * 0.72, clamp(env.fogIntensity or 0, 0, 1) * 0.65, (env.isStorm or env.isThunderStorm or env.isTropicalStorm or env.isBlizzard) and 0.88 or 0)
        if overcast > 0.05 then
            local gT, gM, gH = env.isNight and 0.10 or 0.30, env.isNight and 0.14 or 0.42, env.isNight and 0.20 or 0.54
            tR, tG, tB = lerp(tR, gT, overcast), lerp(tG, gT + 0.02, overcast), lerp(tB, gT + 0.04, overcast)
            mR, mG, mB = lerp(mR, gM, overcast), lerp(mG, gM + 0.02, overcast), lerp(mB, gM + 0.04, overcast)
            hR, hG, hB = lerp(hR, gH, overcast), lerp(hG, gH + 0.02, overcast), lerp(hB, gH + 0.04, overcast)
        end
    end
    local starVis = 0
    if h >= 18.8 and h < 20.5 then starVis = (h - 18.8) / 1.7
    elseif h >= 20.5 or h < 4.8 then starVis = 1.0
    elseif h >= 4.8 and h < 6.2 then starVis = 1.0 - (h - 4.8) / 1.4 end
    pal.hour, pal.overcast = h, overcast
    pal.starAlpha = clamp(starVis * (1.0 - overcast * 0.88), 0, 1)
    pal.sunAlpha = (h >= 5.2 and h <= 19.6) and clamp(1.0 - overcast * 0.82, 0, 1) or 0
    pal.moonAlpha = (h >= 19.0 or h <= 5.8) and clamp(1.0 - overcast * 0.78, 0, 1) or 0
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
        weatherOpts = { rain = 0, snow = 0, fog = 0 },
        atmosphereOpts = { bottomOffset = 0, areaScale = 1.0 }, anchor = nil, lockAnchor = false, hasLockedSnapshot = false,
        halfU = Backdrop.PORTRAIT_HALF_U, halfV = Backdrop.PORTRAIT_HALF_V, maxCommands = Backdrop.PORTRAIT_MAX_COMMANDS,
        lastPerfMode = nil, lastRefreshAt = -1, dirty = true,
        cloudPhase = 0, cloudLastMs = 0,
        layout = { w = -1, h = -1, bottomOffset = -1, indoors = nil, playH = 0, fov = 0, horizonY = 0, seamY = 0, skyH = 0, floorH = 0, mistH = 0, vigH = 0 },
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
            atm.Refresh(aState, state.staticTint, spec, force == true or modeChanged or state.dirty == true)
            state.env, state.envLabel, state.exposure = aState.env, aState.label, aState.exposure
            state.effectiveTint = aState.effectiveTint or state.staticTint
        end
    end
    if perfMode or isCustomRegisteredBackdrop(state.backgroundID) or state.exposure == "remote" then
        updateSkyPalette(state.skyPalette, state.env)
        state.resolvedMode, state.dirty = "static", false
        return state
    end
    local sampler, envSvc = samplerService(), environmentService()
    if not sampler or type(sampler.SamplePatch) ~= "function" then
        updateSkyPalette(state.skyPalette, state.env)
        state.resolvedMode, state.dirty = "static", false
        return state
    end
    local anchorSq, cell, isLiveEntity = sampler.ResolveAnchorSquare(state.anchor, spec, envSvc)
    local lock = shouldLockAnchor(state, spec, isLiveEntity)
    if lock and state.hasLockedSnapshot and state.snapshot and state.snapshot.hasAnyAsset then
        updateSkyPalette(state.skyPalette, state.env)
        state.resolvedMode, state.dirty = "environment", false
        return state
    end
    if not anchorSq then
        updateSkyPalette(state.skyPalette, state.env)
        state.resolvedMode, state.dirty = (state.snapshot and state.snapshot.hasAnyAsset) and "environment" or "static", false
        return state
    end
    local ax = (type(anchorSq.getX) == "function") and floor(tonumber(anchorSq:getX()) or 0) or 0
    local ay = (type(anchorSq.getY) == "function") and floor(tonumber(anchorSq:getY()) or 0) or 0
    local az = (type(anchorSq.getZ) == "function") and floor(tonumber(anchorSq:getZ()) or 0) or 0
    local snap = state.snapshot
    local needsSample = (snap == nil) or (not snap.hasAnyAsset) or (state.dirty == true)
        or (not lock and (az ~= snap.anchorZ or max(abs(ax - snap.anchorX), abs(ay - snap.anchorY)) >= Backdrop.RESAMPLE_DISTANCE_TILES))
    if needsSample then
        snap = sampler.SamplePatch(anchorSq, cell, state.halfU, state.halfV, state.maxCommands, snap, state.env and state.env.isNight == true)
        state.snapshot = snap
    end
    if lock and snap and snap.hasAnyAsset then state.hasLockedSnapshot = true end
    updateSkyPalette(state.skyPalette, state.env)
    state.resolvedMode, state.dirty = (snap and snap.hasAnyAsset) and "environment" or "static", false
    return state
end

-- Compact one-call snapshot diagnostic string for live troubleshooting of modded sprites.
function Backdrop.FormatSnapshotDebug(state)
    local sn = type(state) == "table" and state.snapshot or nil
    if not sn then return "[Backdrop] no snapshot" end
    local f1 = sn.fences and sn.fences[1] or nil
    local fStr = f1 and string.format("%s(hr=%.2f,gate=%s)", tostring(f1.kind), tonumber(f1.heightRatio) or 0, tostring(f1.isGate == true)) or "none"
    local season = (state.env and state.env.season) or "Summer"
    return string.format(
        "[Backdrop] role=%s season=%s indoors=%s xy=%d,%d,%d fl=%s w=%s/%s fence=%s hedge=%s art=%d stairs=%s counter=%s glow=%s tree=%d fol=%d prop=%d pole=%d decor=%d",
        tostring(sn.role), tostring(season), tostring(sn.indoors), sn.anchorX or 0, sn.anchorY or 0, sn.anchorZ or 0,
        tostring(sn.floorKeys and sn.floorKeys[1] or "none"),
        tostring(sn.wallKeys and sn.wallKeys[1] or "none"),
        tostring(sn.extWallKeys and sn.extWallKeys[1] or "none"),
        fStr, tostring(sn.hasHedge == true), sn.wallArt and #sn.wallArt or 0,
        tostring(sn.hasStairs == true), tostring(sn.hasCounter == true),
        tostring(sn.hasAmbientLight and sn.ambientLightKind or "none"),
        sn.trees and #sn.trees or 0, sn.foliage and #sn.foliage or 0,
        sn.props and #sn.props or 0, sn.poles and #sn.poles or 0, sn.groundDecor and #sn.groundDecor or 0
    )
end

local function drawFloorCorridor(panel, snap, x, y, w, h, horizonY, seamY, fov, panX, alpha, lr,lg,lb, hR,hG,hB)
    panel:drawRect(x, seamY, w, y + h - seamY, alpha, lerp(hR * 0.48, lr * 0.38, 0.65), lerp(hG * 0.48, lg * 0.38, 0.65), lerp(hB * 0.50, lb * 0.40, 0.65))
    local drawQuad, count = panel.drawTextureAllPoint, snap.floorQuadCount
    if count <= 0 or type(drawQuad) ~= "function" then return end
    local cx, xMin, xMax, yMin, yMax = x + w * 0.5, x - 2, x + w + 2, seamY - 12, y + h + 2
    local camX, camY = 0.5 - clamp(panX / max(120, w * 0.35), -0.60, 0.60), -CAM_BACK
    local fogScale, fogCap, eyeFov = snap.indoors and 0.04 or 0.07, snap.indoors and 0.22 or 0.46, EYE_H * fov
    local ox, oy = Arch.GetPanelScreenOffset(panel)
    local fq = snap.floorQuads
    for i = 0, count - 1 do
        local b = i * FQ_STRIDE
        local z1, z2, z3, z4 = fq[b+3]-camY, fq[b+5]-camY, fq[b+7]-camY, fq[b+9]-camY
        if z1 >= NEAR_Z and z2 >= NEAR_Z and z3 >= NEAR_Z and z4 >= NEAR_Z then
            local iz1, iz3 = fov / z1, fov / z3
            local x1, x3 = cx + (fq[b+2] - camX) * iz1, cx + (fq[b+6] - camX) * iz3
            if x3 >= xMin and x1 <= xMax then
                -- z2 < z4 so y2 is the front (lower on screen) corner and y4 is the back (higher) corner.
                local y2, y4 = horizonY + eyeFov / z2, horizonY + eyeFov / z4
                if y2 >= yMin and y4 <= yMax then
                    local iz2, iz4 = fov / z2, fov / z4
                    local fog = ((z1 + z3) * 0.5 - 3.0) * fogScale
                    if fog < 0 then fog = 0 elseif fog > fogCap then fog = fogCap end
                    drawQuad(panel, fq[b+1],
                        x1 + ox, horizonY + eyeFov / z1 + oy, cx + (fq[b+4] - camX) * iz2 + ox, y2 + oy,
                        x3 + ox, horizonY + eyeFov / z3 + oy, cx + (fq[b+8] - camX) * iz4 + ox, y4 + oy,
                        lr + (hR - lr) * fog, lg + (hG - lg) * fog, lb + (hB - lb) * fog, alpha)
                end
            end
        end
    end
end

-- Tapered 3-tier contact shadow hugging angled bases & feet cleanly (no sharp rectangular bar!).
local function drawGroundShadow(panel, cx, footY, width, alpha)
    local sw = max(18, floor(width * 0.86))
    panel:drawRect(cx - floor(sw * 0.44), footY - 3, floor(sw * 0.88), 5, alpha * 0.28, 0.01, 0.01, 0.02)
    panel:drawRect(cx - floor(sw * 0.34), footY - 2, floor(sw * 0.68), 4, alpha * 0.46, 0.01, 0.01, 0.02)
    panel:drawRect(cx - floor(sw * 0.22), footY - 1, floor(sw * 0.44), 2, alpha * 0.68, 0.00, 0.00, 0.01)
end

-- Shared floor-plane clamp so NO grounded object (prop, tree, pole, decor, foliage)
-- can ever float onto walls above seamY or clip behind the nameplate bar.
local function clampFootY(rawY, seamY, floorBotY, minInset)
    local lo = seamY + (minInset or 2)
    local hi = max(lo, floorBotY - 2)
    if rawY < lo then return lo end
    if rawY > hi then return hi end
    return rawY
end

-- Project a normalized depth z in [0..1] (0=horizon seam, 1=foreground) along the floor corridor curve.
function Backdrop.ProjectDepthY(lay, y, zNorm)
    local z = lerp(FAR_Z, CAM_BACK + 0.65, clamp(zNorm, 0, 1))
    return clampFootY(y + lay.hOff + floor((EYE_H / z) * lay.fov), y + lay.seamOff, y + lay.playH, 2)
end

-- Shared wing slot selector eliminating duplicated branch logic across props/trees/poles/decor.
local function pickSlot(a, li, ri, maxSide, leftSlots, rightSlots)
    if ((a.sideSign < 0 and li < maxSide) or (ri >= maxSide)) and li < maxSide then
        li = li + 1; return leftSlots[li], li, ri, true
    elseif ri < maxSide then
        ri = ri + 1; return rightSlots[ri], li, ri, false
    end
    return nil, li, ri, false
end

local function drawGroundedItems(panel, items, leftSlots, rightSlots, x, w, seamY, floorH, floorBotY, refH, panX, alpha, lr,lg,lb, hR,hG,hB, narrow, withShadow, isFoliage, skipHeroFgIdx)
    if not items or #items <= 0 or (not panel.drawTextureScaled and not panel.drawTextureAllPoint) then return end
    local li, ri, maxSide = 0, 0, narrow and 1 or #leftSlots
    local drawQuad = panel.drawTextureAllPoint
    local ox, oy = Arch.GetPanelScreenOffset(panel)
    for i = 1, #items do
        if i ~= skipHeroFgIdx then
            local a = items[i]
            local slot, isLeft
            slot, li, ri, isLeft = pickSlot(a, li, ri, maxSide, leftSlots, rightSlots)
            if slot then
                local oh = (a.oh and a.oh > 0) and a.oh or a.th
                local realTs = (oh >= 192) and 2 or 1
                local dFrac = slot.depthFrac or 0.06
                -- Gentle floor-depth perspective scale (matches NPC flank-vs-front camera & floor corridor).
                local depthScale = 0.90 + clamp(dFrac, 0, 1) * 0.16
                local drawH
                if isFoliage then drawH = max(18, floor(refH * ((a.kind == "bush") and 0.28 or 0.18) * depthScale))
                elseif withShadow then
                    local hRatio = a.heightRatio or clamp((a.th or 64) / (96 * realTs), 0.24, 0.86)
                    drawH = max(24, floor(refH * hRatio * (slot.scale / 0.78) * 0.94 * depthScale))
                else drawH = max(36, floor(refH * slot.scale)) end
                local drawW
                if withShadow and a.heroKind then
                    drawW = max(22, floor(drawH * Props.AspectFor(a.heroKind, a.spanTiles)))
                else
                    drawW = max(isFoliage and 22 or 20, floor(drawH * clamp(a.tw / a.th, 0.30, isFoliage and 1.90 or (withShadow and 1.55 or 1.65))))
                end
                local drawX = x + floor(w * slot.xFrac - drawW * 0.5 + panX * slot.parallax)
                local footY = clampFootY(seamY + floor(floorH * dFrac), seamY, floorBotY, withShadow and 4 or 2)
                local fog = slot.fog or 0
                local cr, cg, cb = lerp(lr,hR,fog), lerp(lg,hG,fog), lerp(lb,hB,fog)
                if withShadow and a.heroKind then
                    drawGroundShadow(panel, drawX + floor(drawW * 0.5), footY - 1, drawW, alpha)
                    local pr_ = min(1, cr * 1.12 * (a.matR or 1))
                    local pg_ = min(1, cg * 1.12 * (a.matG or 1))
                    local pb_ = min(1, cb * 1.12 * (a.matB or 1))
                    Props.Draw(panel, a.heroKind, drawX, footY - drawH, drawW, drawH, pr_, pg_, pb_, alpha)
                elseif withShadow and a.isPlanar and type(drawQuad) == "function" then
                    local padFrac = clamp((oh - ((a.oy or 0) + a.th)) / oh, 0, 0.28)
                    local drawY = footY - drawH + floor(drawH * (padFrac + 0.04))
                    drawGroundShadow(panel, drawX + floor(drawW * 0.5), footY - 1, drawW, alpha)
                    local skew = min(floor(drawH * 0.22), max(0, floor((a.tw - 2 * realTs) * 0.34)))
                    drawQuad(panel, a.tex, drawX + ox, drawY - skew + oy, drawX + drawW + ox, drawY + skew + oy, drawX + drawW + ox, drawY + drawH + skew + oy, drawX + ox, drawY + drawH - skew + oy, cr, cg, cb, alpha)
                else
                    local padFrac = clamp((oh - ((a.oy or 0) + a.th)) / oh, 0, 0.28)
                    local drawY = footY - drawH + floor(drawH * (padFrac + (withShadow and 0.06 or 0)))
                    if withShadow then drawGroundShadow(panel, drawX + floor(drawW * 0.5), footY - 1, drawW, alpha) end
                    local flipX = withShadow and isLeft and (type(drawQuad) == "function")
                    if flipX then
                        drawQuad(panel, a.tex, drawX + drawW + ox, drawY + oy, drawX + ox, drawY + oy, drawX + ox, drawY + drawH + oy, drawX + drawW + ox, drawY + drawH + oy, cr, cg, cb, alpha)
                    elseif panel.drawTextureScaled then
                        panel:drawTextureScaled(a.tex, drawX, drawY, drawW, drawH, alpha, cr, cg, cb)
                    end
                end
            end
        end
    end
end

-- Pick one low compact hero prop (crate, box, bin, barrel, generator) to draw in front of NPCs.
local function findForegroundPropIndex(snap)
    local items = snap and snap.props or nil
    if not items or #items < 2 then return nil end
    for i = #items, 1, -1 do
        local a = items[i]
        if a and a.heroKind and Props.IsForegroundEligible(a.heroKind, a.heightRatio) then
            return i
        end
    end
    return nil
end

local function ensureLayout(state, y, w, h, bottomOffset, indoors)
    local lay = state.layout
    if lay.w ~= w or lay.h ~= h or lay.bottomOffset ~= bottomOffset or lay.indoors ~= indoors then
        local playH = max(48, h - bottomOffset)
        local fov = max(w * 0.72, playH * 1.45)
        -- Generous ~25% floor strip so back-row NPCs & active hero both stand solidly BELOW seamY!
        local hOff = floor(playH * (indoors and 0.49 or 0.48))
        local seamOff = hOff + floor((EYE_H / FAR_Z) * fov)
        lay.w, lay.h, lay.bottomOffset, lay.indoors = w, h, bottomOffset, indoors
        lay.playH, lay.fov, lay.hOff, lay.seamOff = playH, fov, hOff, seamOff
        lay.skyH, lay.floorH = max(24, seamOff), max(36, playH - seamOff)
        lay.mistH, lay.vigH = max(12, floor(playH * 0.12)), max(14, floor(h * 0.14))
    end
    return lay
end

-- Render a subtle low foreground prop in the far outer corner IN FRONT of the NPC layer (zero occlusion!).
function Backdrop.DrawForeground(panel, state, x, y, w, h, alpha, opts)
    if not panel or type(state) ~= "table" or alpha <= 0.001 or w < 520 or h <= 0 then return end
    if state.resolvedMode ~= "environment" or not state.snapshot then return end
    local snap = state.snapshot
    local fgIdx = findForegroundPropIndex(snap)
    if not fgIdx then return end
    opts = (type(opts) == "table") and opts or EMPTY_OPTS
    local bottomOffset = tonumber(opts.bottomOffset) or 0
    local panX = tonumber(opts.panX) or 0
    local lay = ensureLayout(state, y, w, h, bottomOffset, snap.indoors == true)
    local a = snap.props[fgIdx]
    local footY = y + lay.playH - 2
    local hRatio = clamp(a.heightRatio or 0.42, 0.24, 0.50)
    local drawH = max(28, floor(lay.skyH * hRatio * 0.90))
    local drawW = max(24, floor(drawH * Props.AspectFor(a.heroKind, a.spanTiles)))
    local onLeft = (a.sideSign or 1) < 0
    local xFrac = onLeft and 0.055 or 0.945
    local drawX = x + floor(w * xFrac - drawW * 0.5 + panX * 0.72)
    drawGroundShadow(panel, drawX + floor(drawW * 0.5), footY - 1, drawW, alpha * 0.90)
    Props.Draw(panel, a.heroKind, drawX, footY - drawH, drawW, drawH,
        snap.lightR * 0.88 * (a.matR or 1), snap.lightG * 0.88 * (a.matG or 1), snap.lightB * 0.90 * (a.matB or 1), alpha * 0.96)
end

local function drawPoles(panel, poles, x, w, seamY, floorH, floorBotY, skyH, panX, alpha, lr,lg,lb, hR,hG,hB, isNight)
    if not poles or #poles <= 0 or not panel.drawTextureScaled then return end
    local li, ri = 0, 0
    for i = 1, #poles do
        local a = poles[i]
        local slot
        slot, li, ri = pickSlot(a, li, ri, 1, POLE_LEFT, POLE_RIGHT)
        if slot then
            local realTs = (a.oh and a.oh >= 192) and 2 or (a.ts or 2)
            local hRatio = clamp((a.th or 160) / (96 * realTs), 0.42, 1.04)
            local drawH = max(46, floor(skyH * slot.scale * hRatio))
            local drawW = max(14, floor(drawH * clamp(a.tw / a.th, 0.16, 0.56)))
            local drawX = x + floor(w * slot.xFrac - drawW * 0.5 + panX * slot.parallax)
            local footY = clampFootY(seamY + floor(floorH * slot.depthFrac), seamY, floorBotY, 4)
            local oh = (a.oh and a.oh > 0) and a.oh or a.th
            local drawY = footY - drawH + floor(drawH * (clamp((oh - ((a.oy or 0) + a.th)) / oh, 0, 0.28) + 0.04))
            drawGroundShadow(panel, drawX + floor(drawW * 0.5), footY - 1, max(18, drawW), alpha * 0.72)
            if isNight and a.kind == "lamp" then
                local gSz = floor(drawH * 0.44)
                panel:drawRect(drawX + floor(drawW * 0.5) - floor(gSz * 0.5), drawY, gSz, floor(gSz * 0.72), alpha * 0.14, 1.0, 0.84, 0.48)
                panel:drawRect(drawX + floor(drawW * 0.5) - floor(gSz * 0.25), drawY + 4, floor(gSz * 0.5), floor(gSz * 0.36), alpha * 0.22, 1.0, 0.90, 0.62)
            end
            panel:drawTextureScaled(a.tex, drawX, drawY, drawW, drawH, alpha, lerp(lr,hR,slot.fog), lerp(lg,hG,slot.fog), lerp(lb,hB,slot.fog))
        end
    end
end

local function drawGroundDecor(panel, items, x, w, seamY, floorH, floorBotY, refH, panX, alpha, lr,lg,lb, hR,hG,hB, narrow)
    if not items or #items <= 0 or not panel.drawTextureScaled then return end
    local li, ri, maxSide = 0, 0, narrow and 1 or #DECOR_LEFT
    for i = 1, #items do
        local a = items[i]
        local slot
        slot, li, ri = pickSlot(a, li, ri, maxSide, DECOR_LEFT, DECOR_RIGHT)
        if slot then
            local drawH = max(12, floor(refH * ((a.kind == "tube") and 0.14 or ((a.kind == "garbage") and 0.22 or 0.24))))
            local drawW = max(18, floor(drawH * clamp(a.tw / a.th, 0.70, (a.kind == "garbage") and 2.60 or 2.20)))
            local drawX = x + floor(w * slot.xFrac - drawW * 0.5 + panX * slot.parallax)
            local footY = clampFootY(seamY + floor(floorH * slot.depthFrac), seamY, floorBotY, 4)
            local oh = (a.oh and a.oh > 0) and a.oh or a.th
            local drawY = footY - drawH + floor(drawH * (clamp((oh - ((a.oy or 0) + a.th)) / oh, 0, 0.28) + 0.06))
            drawGroundShadow(panel, drawX + floor(drawW * 0.5), footY - 1, drawW, alpha * 0.65)
            panel:drawTextureScaled(a.tex, drawX, drawY, drawW, drawH, alpha, lerp(lr,hR,slot.fog), lerp(lg,hG,slot.fog), lerp(lb,hB,slot.fog))
        end
    end
end

-- Single source of truth for the baseboard/horizon seam line so NPC shadows never float on walls!
function Backdrop.GetFloorSeamY(state, y, w, h, bottomOffset)
    local indoors = (state and state.snapshot and state.snapshot.indoors == true) or false
    if state and state.layout then
        local lay = ensureLayout(state, y, w, h, bottomOffset, indoors)
        return y + lay.seamOff
    end
    local playH = max(48, h - (bottomOffset or 0))
    local fov = max(w * 0.72, playH * 1.45)
    return y + floor(playH * (indoors and 0.49 or 0.48)) + floor((EYE_H / FAR_Z) * fov)
end

local function drawDirectedScene(panel, state, x, y, w, h, alpha, panX, bottomOffset, paused, nowMs, useForeground, detailMode)
    local snap, sky, env = state.snapshot, state.skyPalette, state.env
    local lr, lg, lb = snap.lightR, snap.lightG, snap.lightB
    local lay = ensureLayout(state, y, w, h, bottomOffset, snap.indoors == true)
    local playH, fov, horizonY, seamY = lay.playH, lay.fov, y + lay.hOff, y + lay.seamOff
    local skyH, floorH = lay.skyH, lay.floorH
    local hR, hG, hB = snap.indoors and (lr*0.20) or sky.horR, snap.indoors and (lg*0.20) or sky.horG, snap.indoors and (lb*0.22) or sky.horB
    local isNight = (env and env.isNight == true) or false
    local seasonName = (env and env.season) or "Summer"
    local isSnow = (env and env.isSnowing == true) or false
    local isSnowCap = isSnow or (env and tonumber(env.temperatureC) ~= nil and tonumber(env.temperatureC) <= 0) or false
    local az = snap.anchorZ or 0
    local isElevated = (not snap.indoors) and (az >= 1)
    local isBasement = (az < 0)
    local wx = state.weatherOpts
    wx.rain = (env and tonumber(env.rainIntensity)) or 0
    wx.snow = (env and tonumber(env.snowIntensity)) or (isSnow and 0.65 or 0)
    wx.fog = (env and tonumber(env.fogIntensity)) or 0
    local wallUnitPx = Schema.WallUnitPx(playH, skyH)

    if snap.indoors then
        Arch.DrawFourWallRoom(panel, snap, x, y, w, seamY, panX, alpha, lr, lg, lb, sky, isNight, paused and 0 or (nowMs * 0.001), wx)
    else
        Arch.DrawGradient(panel, x, y, w, seamY - y, alpha, SKY_STRIPS, sky.topR,sky.topG,sky.topB, sky.midR,sky.midG,sky.midB, sky.horR,sky.horG,sky.horB)
        Ext.DrawCelestialSky(panel, state, sky, x, y, w, skyH, alpha, paused, nowMs)
        local isOrganic = (snap.role == "forest" or snap.role == "open_field" or snap.role == "shoreline")
        local rR, rG, rB = Ext.SeasonFoliageRGB(seasonName, lr, lg, lb, isSnowCap)
        Ext.DrawSkyline(panel, x, w, seamY, skyH, panX, alpha * 0.72, isOrganic and Ext.RIDGE_FOREST or Ext.RIDGE_URBAN, lerp(sky.horR,rR*0.72,0.46), lerp(sky.horG,rG*0.72,0.46), lerp(sky.horB,rB*0.80,0.46), 0.12, isElevated and 0.50 or 0.72, isOrganic)
        Ext.DrawSkyline(panel, x, w, seamY, skyH, panX, alpha * 0.90, Ext.RIDGE_FOREST, lerp(sky.horR,rR*0.58,0.68), lerp(sky.horG,rG*0.58,0.68), lerp(sky.horB,rB*0.62,0.68), 0.22, isElevated and 0.28 or 0.42, true)
        if isElevated then
            Ext.DrawElevatedParapet(panel, x, w, seamY, skyH, panX, alpha, lr, lg, lb, sky)
        else
            Ext.DrawWaterBand(panel, snap, x, w, seamY, playH, alpha, sky, lr, lg, lb)
            Ext.DrawFarTreeLine(panel, snap, x, w, seamY, skyH, panX, alpha, sky, lr, lg, lb, seasonName, isSnowCap)
            Ext.DrawExteriorFacade(panel, snap, x, y, w, seamY, skyH, panX, alpha, lr, lg, lb, sky, isSnowCap, isNight)
            Ext.DrawFenceRun(panel, snap, x, w, seamY, skyH, panX, alpha, lr, lg, lb, isSnowCap)
        end
    end
    drawFloorCorridor(panel, snap, x, y, w, h, horizonY, seamY, fov, panX, alpha * 0.98, lr,lg,lb, hR,hG,hB)
    -- Subtle wall-to-floor ambient occlusion contact strip gluing walls/fences/props to the ground.
    panel:drawRect(x, seamY, w, 5, alpha * 0.22, 0.01, 0.01, 0.02)
    panel:drawRect(x, seamY, w, 2, alpha * 0.30, 0.01, 0.01, 0.02)
    local narrow = (w < 420) or (detailMode == "compact")
    local floorBotY = y + playH
    if not snap.indoors and not isElevated then
        Ext.DrawLawnTufts(panel, snap, x, w, seamY, floorH, panX, alpha * 0.90, lr, lg, lb, seasonName, isSnow)
        drawGroundedItems(panel, snap.trees, TREE_LEFT, TREE_RIGHT, x, w, seamY, floorH, floorBotY, skyH, panX, alpha * 0.92, lr,lg,lb, hR,hG,hB, narrow, false, false)
        Ext.DrawOverheadWires(panel, snap.poles, x, w, seamY, skyH, panX, alpha, lr, lg, lb)
        drawPoles(panel, snap.poles, x, w, seamY, floorH, floorBotY, skyH, panX, alpha * 0.96, lr,lg,lb, hR,hG,hB, isNight and (snap.hasPower ~= false))
        Ext.DrawParkedVehicle(panel, snap, x, w, seamY, wallUnitPx, panX, alpha * 0.96, lr, lg, lb, isNight)
        drawGroundedItems(panel, snap.foliage, FOLIAGE_LEFT, FOLIAGE_RIGHT, x, w, seamY, floorH, floorBotY, skyH, panX, alpha * 0.94, lr,lg,lb, hR,hG,hB, narrow, false, true)
        drawGroundDecor(panel, snap.groundDecor, x, w, seamY, floorH, floorBotY, skyH, panX, alpha * 0.94, lr,lg,lb, hR,hG,hB, narrow)
    end
    local fgIdx = (useForeground and not narrow) and findForegroundPropIndex(snap) or nil
    drawGroundedItems(panel, snap.props, PROP_LEFT, PROP_RIGHT, x, w, seamY, floorH, floorBotY, wallUnitPx, panX, alpha * 0.96, lr,lg,lb, hR,hG,hB, narrow, true, false, fgIdx)

    panel:drawRect(x, seamY - floor(lay.mistH * 0.55), w, lay.mistH, alpha * ((snap.indoors or isBasement) and 0.08 or 0.21), hR, hG, hB)
    panel:drawRect(x, y, w, h, alpha * 0.11, 0.02, 0.03, 0.04)
    panel:drawRect(x, y, w, lay.vigH, alpha * 0.16, 0.01, 0.02, 0.03)
    panel:drawRect(x, y + h - lay.vigH, w, lay.vigH, alpha * 0.20, 0.01, 0.02, 0.03)
end

local function drawStaticStage(panel, state, x, y, w, h, alpha, overscan, panX)
    local tex, tint = state.staticTexture, state.effectiveTint or state.staticTint or DEFAULT_TINT
    if tex and panel.drawTextureScaled then
        panel:drawTextureScaled(tex, x - floor(overscan * 0.5) + panX, y, w + overscan, h, alpha, tint.r or 1, tint.g or 1, tint.b or 1)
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
        drawDirectedScene(panel, state, x, y, w, h, drawAlpha * 0.96, panX, bottomOffset, opts.paused == true, nowMs, opts.useForeground == true, opts.detailMode)
    else drawStaticStage(panel, state, x, y, w, h, drawAlpha * (opts.staticAlphaScale or 0.94), overscan, panX) end
    local spot = opts.spotlight
    if type(spot) == "table" and spot.accent then
        local spotW, spotCx, a = floor(tonumber(spot.width) or (w * 0.28)), floor(tonumber(spot.cx) or (x + w * 0.5)), spot.accent
        panel:drawRect(spotCx - floor(spotW * 0.5), y, spotW, h, alpha * 0.04, a.r or 0.4, a.g or 0.8, a.b or 0.7)
    end
    local atm = atmosphereService()
    if atm and type(atm.StepAndDraw) == "function" and state.atmosphereState then
        state.atmosphereOpts.bottomOffset = bottomOffset
        state.atmosphereOpts.areaScale = clamp((w * max(40, h - bottomOffset)) / 210000, 0.45, 1.0)
        atm.StepAndDraw(panel, state.atmosphereState, x, y, w, h, alpha, opts.paused == true, state.atmosphereOpts)
    end
    if manageStencil and panel.clearStencilRect then panel:clearStencilRect() end
end

return Backdrop
