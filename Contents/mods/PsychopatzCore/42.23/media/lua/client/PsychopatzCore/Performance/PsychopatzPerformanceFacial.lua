-- Client-side unified facial animation engine for PsychopatzCore.Performance.Facial.
-- Drives Live 3D World NPCs (via HumanVisual.bodyVisuals + postUpdateModelTextures),
-- optional Local Player (auto-yields if SpongieAnimatedFaces is active), and
-- coordinates VoicePlayback reflex hooks + VoiceGateway TTS locks + open Portraits.
-- 100% pure Lua / Kahlua2-safe (zero ZombieBuddy, zero Java patches, zero OnZombieUpdate).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Catalog = require "PsychopatzCore/Performance/PsychopatzFacialCatalog"
local Cadence = require "PsychopatzCore/Performance/PsychopatzFacialCadence"
local Packs = require "PsychopatzCore/Performance/PsychopatzFacialPacks"
local VoicePlayback = require "PsychopatzCore/Voice/PsychopatzVoicePlayback"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Performance = rawget(PsychopatzCore, "Performance") or {}
PsychopatzCore.Performance.Facial = rawget(PsychopatzCore.Performance, "Facial") or {}

local Facial = PsychopatzCore.Performance.Facial

Facial.VERSION = 1
Facial.TICK_ID = "pc.performance_facial"
Facial.TICK_INTERVAL_MS = 60
Facial.MAX_SPEAK_DIST_SQ = 10 * 10
Facial.MAX_BLINK_DIST_SQ = 7 * 7
Facial.MAX_IDLE_BLINK_NPCS = 4
Facial.MAX_WORLD_FACE_UPDATES_PER_FRAME = 2
Facial.MAX_SPEAK_ZOOM = 1.25
Facial.MAX_BLINK_ZOOM = 1.05

local STATE_BY_BODY = setmetatable({}, { __mode = "k" })
local ACTIVE_BODIES = {}
local BODY_PROVIDERS = {}
local BODY_PROVIDER_ORDER = {}
local MANAGED_BODY_GUARDS = {}
local MANAGED_BODY_GUARD_ORDER = {}
local ACTIVE_PORTRAITS = {}
local SCRATCH_BODIES = {}
local SCRATCH_OCCLUSION = {}

local tickInstalled = false
local voiceHookInstalled = false
local resetHookInstalled = false
local lastTickMs = 0
local blinkSeedSeq = 0
local cachedSpongieChecked = false
local cachedSpongieActive = false

local METRICS = {
    worldBlits = 0,
    worldDeferredCap = 0,
    reflexesTriggered = 0,
    speechesStarted = 0,
}

local function nowMs(explicit)
    if explicit ~= nil then return tonumber(explicit) or 0 end
    if getTimeInMillis then return tonumber(getTimeInMillis()) or 0 end
    if getTimestampMs then return tonumber(getTimestampMs()) or 0 end
    return 0
end

local function isServerOnly()
    local role = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
    if role and type(role.HasLocalClient) == "function" then
        return not role.HasLocalClient()
    end
    return type(isServer) == "function" and isServer() == true and not (type(isClient) == "function" and isClient() == true)
end

local function isSpongieActive()
    if cachedSpongieChecked then return cachedSpongieActive end
    cachedSpongieChecked = true
    local mods = getActivatedMods and getActivatedMods() or nil
    if mods and type(mods.contains) == "function" then
        cachedSpongieActive = mods:contains("SpongieAnimatedFaces") == true
            or mods:contains("SPNAnimatedFaces") == true
    end
    return cachedSpongieActive
end

local function getFacialSettings()
    local fs = PsychopatzCore and rawget(PsychopatzCore, "FacialSettings") or nil
    if type(fs) == "table" then return fs end
    local ok, mod = pcall(require, "PsychopatzCore/UI/PsychopatzFacialSettings")
    if ok and type(mod) == "table" then return mod end
    return PsychopatzCore and rawget(PsychopatzCore, "FacialSettings") or nil
end

function Facial.IsSpongieActive()
    return isSpongieActive()
end

function Facial.IsEnabled()
    local fs = getFacialSettings()
    if fs and type(fs.IsEnabled) == "function" then
        return fs.IsEnabled() == true
    end
    return true
end

function Facial.IsPortraitFacesEnabled()
    local fs = getFacialSettings()
    if fs and type(fs.IsPortraitFacesEnabled) == "function" then
        return fs.IsPortraitFacesEnabled() == true
    end
    return true
end

function Facial.IsWorldNPCFacesEnabled()
    local fs = getFacialSettings()
    if fs and type(fs.IsWorldNPCFacesEnabled) == "function" then
        return fs.IsWorldNPCFacesEnabled() == true
    end
    return true
end

function Facial.IsPlayerFaceEnabled()
    local fs = getFacialSettings()
    if fs and type(fs.IsPlayerFaceEnabled) == "function" then
        return fs.IsPlayerFaceEnabled() == true
    end
    return true
end

function Facial.IsWorldFacesEnabled()
    return Facial.IsWorldNPCFacesEnabled() or Facial.IsPlayerFaceEnabled()
end

function Facial.GetSettingsSummary()
    local fs = getFacialSettings()
    local summary = (fs and type(fs.GetSummary) == "function") and fs.GetSummary() or {
        enabled = true,
        portraitFaces = true,
        worldNpcFaces = true,
        playerFace = true,
    }
    summary.spongieYield = isSpongieActive()
    return summary
end

function Facial.RegisterManagedBodyGuard(id, predicateFn)
    local key = tostring(id or "")
    if key == "" or type(predicateFn) ~= "function" then return false end
    if not MANAGED_BODY_GUARDS[key] then
        MANAGED_BODY_GUARD_ORDER[#MANAGED_BODY_GUARD_ORDER + 1] = key
    end
    MANAGED_BODY_GUARDS[key] = predicateFn
    return true
end

function Facial.UnregisterManagedBodyGuard(id)
    local key = tostring(id or "")
    if not MANAGED_BODY_GUARDS[key] then return false end
    MANAGED_BODY_GUARDS[key] = nil
    for i = #MANAGED_BODY_GUARD_ORDER, 1, -1 do
        if MANAGED_BODY_GUARD_ORDER[i] == key then
            table.remove(MANAGED_BODY_GUARD_ORDER, i)
            break
        end
    end
    return true
end

function Facial.IsManagedWorldBody(body)
    if not body then return false end
    for i = 1, #MANAGED_BODY_GUARD_ORDER do
        local fn = MANAGED_BODY_GUARDS[MANAGED_BODY_GUARD_ORDER[i]]
        if type(fn) == "function" then
            local ok, matched = pcall(fn, body)
            if ok and matched == true then
                return true
            end
        end
    end
    return false
end

local function localPlayer()
    if type(getSpecificPlayer) == "function" then
        local p = getSpecificPlayer(0)
        if p then return p end
    end
    if type(getPlayer) == "function" then
        local ok, p = pcall(getPlayer)
        if ok and p then return p end
    end
    return nil
end

-- Fail-closed ownership & settings eligibility gate for ALL 3D world bodies.
-- Vanilla zombies, Bandits, Week One, and any unregistered third-party NPCs
-- return (false, "unmanaged_body") and are NEVER mutated.
function Facial.IsEligibleWorldBody(body)
    if not body then return false, "no_body" end
    if not Facial.IsEnabled() then return false, "master_disabled" end
    local p = localPlayer()
    local isLocal = (p ~= nil and body == p)
    if not isLocal and type(body.isLocalPlayer) == "function" then
        local okLP, resLP = pcall(body.isLocalPlayer, body)
        if okLP and resLP == true then isLocal = true end
    end
    if isLocal then
        if not Facial.IsPlayerFaceEnabled() then return false, "player_disabled" end
        if isSpongieActive() then return false, "spongie_active" end
        return true, "local_player"
    end
    if not Facial.IsWorldNPCFacesEnabled() then return false, "world_npc_disabled" end
    if not Facial.IsManagedWorldBody(body) then return false, "unmanaged_body" end
    return true, "managed_npc"
end

local function currentZoom()
    local core = type(getCore) == "function" and getCore() or nil
    if core and type(core.getZoom) == "function" then
        local ok, z = pcall(core.getZoom, core, 0)
        if ok and tonumber(z) then return tonumber(z) end
    end
    return 0.75
end

local function nextBlinkDelayMs(fSpec)
    blinkSeedSeq = blinkSeedSeq + 1
    local lo = tonumber(fSpec and fSpec.blinkMinMs) or 2600
    local hi = tonumber(fSpec and fSpec.blinkMaxMs) or 5200
    if hi <= lo then return lo end
    local frac
    if type(ZombRand) == "function" then
        frac = ZombRand(1000) / 1000.0
    else
        frac = ((blinkSeedSeq * 2654435761) % 1000) / 1000.0
    end
    return lo + math.floor((hi - lo) * frac)
end

local function isZombieSkinBody(body, humanVisual)
    if humanVisual and type(humanVisual.isZombie) == "function" then
        local okZ, isZ = pcall(humanVisual.isZombie, humanVisual)
        if okZ and isZ == true then
            -- ProjectHoomans human NPCs reuse IsoZombie with non-zombie human skin texture.
            local okTex, tex = pcall(humanVisual.getSkinTexture, humanVisual)
            if okTex and type(tex) == "string" and string.find(string.lower(tex), "zed", 1, true) then
                return true
            end
        end
    end
    if humanVisual and type(humanVisual.isSkeleton) == "function" then
        local okS, isSk = pcall(humanVisual.isSkeleton, humanVisual)
        if okS and isSk == true then return true end
    end
    return false
end

local function copyHeadBloodAndDirt(itemVisual, humanVisual)
    if not itemVisual or not humanVisual or not BloodBodyPartType or not BloodBodyPartType.Head then
        return
    end
    local head = BloodBodyPartType.Head
    if type(humanVisual.getBlood) == "function" and type(itemVisual.setBlood) == "function" then
        pcall(itemVisual.setBlood, itemVisual, head, humanVisual:getBlood(head))
    end
    if type(humanVisual.getDirt) == "function" and type(itemVisual.setDirt) == "function" then
        pcall(itemVisual.setDirt, itemVisual, head, humanVisual:getDirt(head))
    end
end

local function findOrAddBodyVisual(humanVisual, itemType)
    if not humanVisual or not itemType or itemType == "" then return nil end
    if type(humanVisual.getBodyVisuals) == "function" then
        local okL, list = pcall(humanVisual.getBodyVisuals, humanVisual)
        if okL and list and type(list.size) == "function" and type(list.get) == "function" then
            local count = tonumber(list:size()) or 0
            for i = 0, count - 1 do
                local iv = list:get(i)
                if iv and type(iv.getItemType) == "function" and iv:getItemType() == itemType then
                    return iv
                end
            end
        end
    end
    if type(humanVisual.addBodyVisualFromItemType) == "function" then
        local okA, added = pcall(humanVisual.addBodyVisualFromItemType, humanVisual, itemType)
        if okA and added then return added end
    end
    return nil
end

local function removeBodyVisualSafe(humanVisual, itemType)
    if not humanVisual or not itemType or itemType == "" then return false end
    if type(humanVisual.removeBodyVisualFromItemType) == "function" then
        local ok, removed = pcall(humanVisual.removeBodyVisualFromItemType, humanVisual, itemType)
        return ok and removed ~= nil
    end
    return false
end

local function applySingleLayerToHumanVisual(humanVisual, activeSlotMap, layerKey, spec)
    local prevType = activeSlotMap[layerKey]
    if not spec or not spec.itemType then
        if prevType then
            activeSlotMap[layerKey] = nil
            return removeBodyVisualSafe(humanVisual, prevType)
        end
        return false
    end
    local changed = false
    if prevType and prevType ~= spec.itemType then
        if removeBodyVisualSafe(humanVisual, prevType) then changed = true end
    end
    local iv = findOrAddBodyVisual(humanVisual, spec.itemType)
    if not iv then return changed end
    activeSlotMap[layerKey] = spec.itemType
    local texIdx = tonumber(spec.textureIndex) or 0
    if type(iv.getBaseTexture) ~= "function" or iv:getBaseTexture() ~= texIdx then
        if type(iv.setBaseTexture) == "function" then iv:setBaseTexture(texIdx) end
        if type(iv.setTextureChoice) == "function" then iv:setTextureChoice(texIdx) end
        changed = true
    end
    copyHeadBloodAndDirt(iv, humanVisual)
    return changed
end

-- Shared helper used by BOTH World bodies and Portrait descriptors (zero mesh rebuild).
function Facial.ApplyResolvedToHumanVisual(humanVisual, activeSlotMap, resolved)
    if not humanVisual or type(activeSlotMap) ~= "table" then return false end
    local changed = false
    if applySingleLayerToHumanVisual(humanVisual, activeSlotMap, "upper", resolved and resolved.upper or nil) then
        changed = true
    end
    if applySingleLayerToHumanVisual(humanVisual, activeSlotMap, "blink", resolved and resolved.blink or nil) then
        changed = true
    end
    if applySingleLayerToHumanVisual(humanVisual, activeSlotMap, "mouth", resolved and resolved.mouth or nil) then
        changed = true
    end
    return changed
end

function Facial.StripAllFromHumanVisual(humanVisual, activeSlotMap)
    if not humanVisual then return false end
    local changed = false
    if type(activeSlotMap) == "table" then
        for _, layerKey in ipairs({ "upper", "blink", "mouth" }) do
            local prevType = activeSlotMap[layerKey]
            if prevType then
                if removeBodyVisualSafe(humanVisual, prevType) then changed = true end
                activeSlotMap[layerKey] = nil
            end
        end
    end
    for _, gender in ipairs({ "male", "female" }) do
        local map = Catalog.ITEM_TYPES[gender]
        for _, layerKey in ipairs({ "upper", "blink", "mouth" }) do
            if removeBodyVisualSafe(humanVisual, map[layerKey]) then changed = true end
        end
    end
    return changed
end

local function refreshWorldBodyTextures(body)
    if not body then return false end
    if type(body.postUpdateModelTextures) == "function" then
        pcall(body.postUpdateModelTextures, body)
        METRICS.worldBlits = METRICS.worldBlits + 1
        return true
    end
    if type(body.resetModelNextFrame) == "function" then
        pcall(body.resetModelNextFrame, body)
        METRICS.worldBlits = METRICS.worldBlits + 1
        return true
    end
    return false
end

local function ensureBodyState(body, now)
    local st = STATE_BY_BODY[body]
    if st then return st end
    local fSpec = Catalog.GetFeeling("calm")
    st = {
        feeling = "calm",
        intensity = "moderate",
        speech = nil,
        speechStartedAt = 0,
        mouthOverride = nil,
        ttsActive = false,
        reflex = nil,
        reflexStartedAt = 0,
        nextBlinkAt = now + nextBlinkDelayMs(fSpec),
        blinkUntil = 0,
        lastSig = nil,
        activeSlots = {},
        dirty = false,
    }
    STATE_BY_BODY[body] = st
    local found = false
    for i = 1, #ACTIVE_BODIES do
        if ACTIVE_BODIES[i] == body then found = true; break end
    end
    if not found then ACTIVE_BODIES[#ACTIVE_BODIES + 1] = body end
    return st
end

function Facial.ClearBody(body)
    if not body then return false end
    local st = STATE_BY_BODY[body]
    local hv = type(body.getHumanVisual) == "function" and body:getHumanVisual() or nil
    local changed = false
    if hv then
        changed = Facial.StripAllFromHumanVisual(hv, st and st.activeSlots or nil)
    end
    STATE_BY_BODY[body] = nil
    for i = #ACTIVE_BODIES, 1, -1 do
        if ACTIVE_BODIES[i] == body then table.remove(ACTIVE_BODIES, i) end
    end
    if changed then refreshWorldBodyTextures(body) end
    return changed
end

function Facial.SetBodyFeeling(body, feeling, intensity)
    if isServerOnly() or not body then return false end
    local eligible = Facial.IsEligibleWorldBody(body)
    if not eligible then return false end
    local now = nowMs()
    local st = ensureBodyState(body, now)
    local fSpec = Catalog.GetFeeling(feeling)
    st.feeling = fSpec.id
    st.intensity = string.lower(tostring(intensity or st.intensity or "moderate"))
    st.dirty = true
    return true
end

function Facial.StartBodySpeech(body, text, opts)
    if isServerOnly() or not body then return false end
    local eligible = Facial.IsEligibleWorldBody(body)
    if not eligible then return false end
    opts = type(opts) == "table" and opts or {}
    local now = nowMs(opts.now)
    local st = ensureBodyState(body, now)
    if opts.feeling or opts.feelingFamily then
        local fSpec = Catalog.GetFeeling(opts.feeling or opts.feelingFamily)
        st.feeling = fSpec.id
    end
    if opts.intensity then
        st.intensity = string.lower(tostring(opts.intensity))
    end
    st.speech = Cadence.BuildSpeechSchedule(text, {
        feeling = st.feeling,
        intensity = st.intensity,
        wordsPerSec = opts.wordsPerSec,
    })
    st.speechStartedAt = now
    st.mouthOverride = nil
    st.dirty = true
    METRICS.speechesStarted = METRICS.speechesStarted + 1
    return true
end

function Facial.SetBodyMouthOverride(body, mouthVariant, isStage)
    if isServerOnly() or not body then return false end
    local eligible = Facial.IsEligibleWorldBody(body)
    if not eligible then return false end
    local st = ensureBodyState(body, nowMs())
    st.mouthOverride = mouthVariant
    if isStage == true then
        local fSpec = Catalog.GetFeeling(st.feeling)
        st.mouthOverride = fSpec.restingMouth
    end
    st.dirty = true
    return true
end

function Facial.StopBodySpeech(body)
    if not body then return false end
    local st = STATE_BY_BODY[body]
    if not st then return false end
    st.speech = nil
    st.mouthOverride = nil
    st.ttsActive = false
    st.dirty = true
    return true
end

function Facial.TriggerBodyReflex(body, reflexID, opts)
    if isServerOnly() or not body then return false end
    local eligible = Facial.IsEligibleWorldBody(body)
    if not eligible then return false end
    local reflex = Packs.GetReflex(reflexID)
    if not reflex then return false end
    opts = type(opts) == "table" and opts or {}
    local now = nowMs(opts.now)
    local st = ensureBodyState(body, now)
    st.reflex = reflex
    st.reflexStartedAt = now
    st.dirty = true
    METRICS.reflexesTriggered = METRICS.reflexesTriggered + 1
    return true
end

function Facial.ReconcileSettings()
    for i = #ACTIVE_BODIES, 1, -1 do
        local body = ACTIVE_BODIES[i]
        if not body then
            table.remove(ACTIVE_BODIES, i)
        else
            local eligible = Facial.IsEligibleWorldBody(body)
            if not eligible then
                Facial.ClearBody(body)
            else
                local st = STATE_BY_BODY[body]
                if st then st.dirty = true end
            end
        end
    end
    local p = localPlayer()
    if p and not Facial.IsEligibleWorldBody(p) then
        Facial.ClearBody(p)
    end
    for i = #ACTIVE_PORTRAITS, 1, -1 do
        local panel = ACTIVE_PORTRAITS[i]
        if not panel then
            table.remove(ACTIVE_PORTRAITS, i)
        elseif type(panel.forceFacialReconcile) == "function" then
            pcall(panel.forceFacialReconcile, panel)
        end
    end
    return true
end

function Facial.RegisterWorldBodyProvider(id, fn)
    local key = tostring(id or "")
    if key == "" or type(fn) ~= "function" then return false end
    if not BODY_PROVIDERS[key] then BODY_PROVIDER_ORDER[#BODY_PROVIDER_ORDER + 1] = key end
    BODY_PROVIDERS[key] = fn
    return true
end

function Facial.UnregisterWorldBodyProvider(id)
    local key = tostring(id or "")
    if not BODY_PROVIDERS[key] then return false end
    BODY_PROVIDERS[key] = nil
    for i = #BODY_PROVIDER_ORDER, 1, -1 do
        if BODY_PROVIDER_ORDER[i] == key then table.remove(BODY_PROVIDER_ORDER, i) end
    end
    return true
end

function Facial.RegisterPortrait(panel)
    if type(panel) ~= "table" then return false end
    for i = 1, #ACTIVE_PORTRAITS do
        if ACTIVE_PORTRAITS[i] == panel then return true end
    end
    ACTIVE_PORTRAITS[#ACTIVE_PORTRAITS + 1] = panel
    return true
end

function Facial.UnregisterPortrait(panel)
    for i = #ACTIVE_PORTRAITS, 1, -1 do
        if ACTIVE_PORTRAITS[i] == panel then table.remove(ACTIVE_PORTRAITS, i) end
    end
    return true
end

function Facial.TriggerReflexForActor(actorID, body, reflexID, opts)
    local fired = false
    if body then
        if Facial.TriggerBodyReflex(body, reflexID, opts) then fired = true end
    end
    local key = tostring(actorID or "")
    for i = 1, #ACTIVE_PORTRAITS do
        local p = ACTIVE_PORTRAITS[i]
        if p and type(p.triggerFacialReflex) == "function" then
            local pSpec = p.targetSpec
            local pId = tostring((type(pSpec) == "table" and (pSpec.actorID or pSpec.id)) or "")
            if (body and p.targetCharacter == body) or (key ~= "" and pId == key) then
                if p:triggerFacialReflex(reflexID, opts) then fired = true end
            end
        end
    end
    return fired
end

local function stepWorldBody(body, st, now, allowBlink, blitsRemaining)
    if type(body.isDead) == "function" and body:isDead() == true then
        Facial.ClearBody(body)
        return blitsRemaining
    end
    if not Facial.IsEligibleWorldBody(body) then
        Facial.ClearBody(body)
        return blitsRemaining
    end
    if blitsRemaining <= 0 then
        METRICS.worldDeferredCap = METRICS.worldDeferredCap + 1
        return blitsRemaining
    end
    if type(body.hasActiveModel) == "function" and body:hasActiveModel() ~= true then
        return blitsRemaining
    end
    local hv = type(body.getHumanVisual) == "function" and body:getHumanVisual() or nil
    if not hv or isZombieSkinBody(body, hv) then return blitsRemaining end

    local fSpec = Catalog.GetFeeling(st.feeling)
    local upper = fSpec.upper
    local mouth = fSpec.restingMouth
    local blink = nil

    if type(body.isAsleep) == "function" and body:isAsleep() == true then
        upper = "drowsy"
        blink = "blink"
        mouth = "neutral"
    elseif st.reflex then
        local rUp, rBlk, rMth, rDone = Cadence.SampleReflex(st.reflex, now - st.reflexStartedAt)
        if rDone then
            st.reflex = nil
        else
            upper = rUp or upper
            blink = rBlk
            mouth = rMth or mouth
        end
    else
        if st.mouthOverride then
            mouth = st.mouthOverride
        elseif st.speech then
            local mShape, _, _, _, sDone = Cadence.SampleSpeech(st.speech, now - st.speechStartedAt)
            if sDone then
                st.speech = nil
                mouth = fSpec.restingMouth
            else
                mouth = mShape
            end
        end
        if allowBlink then
            if st.blinkUntil > 0 and now < st.blinkUntil then
                blink = "blink"
            elseif st.blinkUntil > 0 and now >= st.blinkUntil then
                st.blinkUntil = 0
                st.nextBlinkAt = now + nextBlinkDelayMs(fSpec)
            elseif now >= (st.nextBlinkAt or 0) then
                blink = "blink"
                st.blinkUntil = now + (tonumber(fSpec.blinkDurMs) or 135)
            end
        end
    end

    local isFemale = type(body.isFemale) == "function" and body:isFemale() == true
    local toneIdx = type(hv.getSkinTextureIndex) == "function" and hv:getSkinTextureIndex() or 0
    local occ = Packs.InspectOcclusion(body, SCRATCH_OCCLUSION)
    local sig = tostring(isFemale) .. "|" .. tostring(toneIdx) .. "|"
        .. tostring(upper or "") .. "|" .. tostring(blink or "") .. "|" .. tostring(mouth or "")
        .. "|" .. tostring(occ.mouthOccluded) .. "|" .. tostring(occ.eyesOccluded)
        .. "|" .. tostring(occ.hasCustomFace)

    if st.lastSig == sig and not st.dirty then
        return blitsRemaining
    end

    local resolved = Packs.ResolveOverlays({
        isFemale = isFemale,
        toneIndex = toneIdx,
        upper = upper,
        blink = blink,
        mouth = mouth,
        occlusion = occ,
    })
    local changed = Facial.ApplyResolvedToHumanVisual(hv, st.activeSlots, resolved)
    st.lastSig = sig
    st.dirty = false
    if changed then
        refreshWorldBodyTextures(body)
        return blitsRemaining - 1
    end
    return blitsRemaining
end

local function distanceSqToPlayer(body, px, py)
    if not body or type(body.getX) ~= "function" or type(body.getY) ~= "function" then
        return 0
    end
    local dx = (tonumber(body:getX()) or 0) - px
    local dy = (tonumber(body:getY()) or 0) - py
    return dx * dx + dy * dy
end

function Facial.Tick(explicitNow)
    if isServerOnly() or not Facial.IsWorldFacesEnabled() then return 0 end
    local now = nowMs(explicitNow)
    if explicitNow == nil and (now - lastTickMs) < Facial.TICK_INTERVAL_MS then
        return 0
    end
    lastTickMs = now

    local p = localPlayer()
    local px = (p and type(p.getX) == "function") and (tonumber(p:getX()) or 0) or 0
    local py = (p and type(p.getY) == "function") and (tonumber(p:getY()) or 0) or 0
    local zoom = currentZoom()
    local canSpeakLOD = zoom <= Facial.MAX_SPEAK_ZOOM
    local canBlinkLOD = zoom <= Facial.MAX_BLINK_ZOOM

    local blitsLeft = Facial.MAX_WORLD_FACE_UPDATES_PER_FRAME

    -- 1. Step active speakers / reflex actors within 10 tiles (always clean dead bodies first)
    for i = #ACTIVE_BODIES, 1, -1 do
        local body = ACTIVE_BODIES[i]
        local st = body and STATE_BY_BODY[body] or nil
        if not body or not st then
            table.remove(ACTIVE_BODIES, i)
        elseif type(body.isDead) == "function" and body:isDead() == true then
            Facial.ClearBody(body)
        elseif canSpeakLOD and (st.speech ~= nil or st.reflex ~= nil or st.mouthOverride ~= nil or st.dirty) then
            local dSq = (body == p) and 0 or distanceSqToPlayer(body, px, py)
            if dSq <= Facial.MAX_SPEAK_DIST_SQ then
                blitsLeft = stepWorldBody(body, st, now, canBlinkLOD, blitsLeft)
            end
        end
    end

    -- 2. Staggered idle blink for up to MAX_IDLE_BLINK_NPCS closest eligible bodies within 7 tiles
    if canBlinkLOD and blitsLeft > 0 then
        local count = 0
        if Facial.IsWorldNPCFacesEnabled() then
            for pi = 1, #BODY_PROVIDER_ORDER do
                local fn = BODY_PROVIDERS[BODY_PROVIDER_ORDER[pi]]
                if type(fn) == "function" then
                    local okP, res = pcall(fn, SCRATCH_BODIES, count)
                    if okP and type(res) == "number" then count = res end
                end
            end
        end
        if p and Facial.IsPlayerFaceEnabled() and not isSpongieActive() then
            count = count + 1
            SCRATCH_BODIES[count] = p
        end
        local blinkedChecked = 0
        for i = 1, count do
            local body = SCRATCH_BODIES[i]
            SCRATCH_BODIES[i] = nil
            if body and blinkedChecked < Facial.MAX_IDLE_BLINK_NPCS and blitsLeft > 0
                and Facial.IsEligibleWorldBody(body)
            then
                local dSq = (body == p) and 0 or distanceSqToPlayer(body, px, py)
                if dSq <= Facial.MAX_BLINK_DIST_SQ then
                    blinkedChecked = blinkedChecked + 1
                    local st = ensureBodyState(body, now)
                    blitsLeft = stepWorldBody(body, st, now, true, blitsLeft)
                end
            end
        end
    end

    return Facial.MAX_WORLD_FACE_UPDATES_PER_FRAME - blitsLeft
end

function Facial.GetMetrics()
    return {
        worldBlits = METRICS.worldBlits,
        worldDeferredCap = METRICS.worldDeferredCap,
        reflexesTriggered = METRICS.reflexesTriggered,
        speechesStarted = METRICS.speechesStarted,
        activeBodies = #ACTIVE_BODIES,
        activePortraits = #ACTIVE_PORTRAITS,
    }
end

function Facial.Reset()
    for i = #ACTIVE_BODIES, 1, -1 do
        local body = ACTIVE_BODIES[i]
        if body then Facial.ClearBody(body) end
    end
    ACTIVE_BODIES = {}
    ACTIVE_PORTRAITS = {}
    lastTickMs = 0
    METRICS.worldBlits = 0
    METRICS.worldDeferredCap = 0
    METRICS.reflexesTriggered = 0
    METRICS.speechesStarted = 0
    return true
end

local function onVoicePlayed(info)
    if type(info) ~= "table" then return end
    local reflexID = Catalog.ResolveReflexForVoice(info.voiceEvent or info.soundOrEvent)
    if not reflexID then return end
    Facial.TriggerReflexForActor(info.actorID, info.body, reflexID, { now = info.now })
end

local function ensureHooks()
    if isServerOnly() then return end
    if not tickInstalled then
        local okT, tickBus = pcall(require, "PsychopatzCore/Events/PC_TickBus")
        tickBus = (PsychopatzCore and PsychopatzCore.TickBus) or (okT and type(tickBus) == "table" and tickBus.TickBus) or nil
        if tickBus and type(tickBus.Subscribe) == "function" then
            tickBus.Subscribe(Facial.TICK_ID, Facial.Tick, { priority = 120, safeBoundary = true })
            tickInstalled = true
        end
    end
    if not voiceHookInstalled then
        local pb = VoicePlayback or (PsychopatzCore and PsychopatzCore.Voice and PsychopatzCore.Voice.Playback) or nil
        if pb and type(pb.RegisterPlayedHook) == "function" then
            pb.RegisterPlayedHook("core.performance_facial", onVoicePlayed)
            voiceHookInstalled = true
        end
    end
    if not resetHookInstalled then
        local okR, rtReset = pcall(require, "PsychopatzCore/ConvoEngine/ConvoRuntimeReset")
        rtReset = (PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.RuntimeReset)
            or (okR and type(rtReset) == "table" and rtReset) or nil
        if rtReset and type(rtReset.Register) == "function" then
            rtReset.Register("core.performance_facial", Facial.Reset)
            resetHookInstalled = true
        end
    end
end

Facial.EnsureHooks = ensureHooks
ensureHooks()

return Facial
