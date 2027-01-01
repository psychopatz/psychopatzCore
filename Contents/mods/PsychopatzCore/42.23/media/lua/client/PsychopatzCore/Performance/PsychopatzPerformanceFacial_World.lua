-- 3D World body facial runner, cached occlusion, consumable activities, and
-- local-player AnimVar + emitter observer for PsychopatzCore.Performance.Facial.
-- Zero hot-path string concat or table allocations; 100% pure Lua / Kahlua2-safe.

local Catalog = require "PsychopatzCore/Performance/PsychopatzFacialCatalog"
local Cadence = require "PsychopatzCore/Performance/PsychopatzFacialCadence"
local Packs = require "PsychopatzCore/Performance/PsychopatzFacialPacks"

local Facial = PsychopatzCore.Performance.Facial
local I = Facial.Internal

local nowMs = I.nowMs
local isServerOnly = I.isServerOnly
local isSpongieActive = I.isSpongieActive
local localPlayer = I.localPlayer
local nextBlinkDelayMs = I.nextBlinkDelayMs
local METRICS = I.METRICS
local BODY_PROVIDERS = I.BODY_PROVIDERS
local BODY_PROVIDER_ORDER = I.BODY_PROVIDER_ORDER
local ACTIVE_PORTRAITS = I.ACTIVE_PORTRAITS

local STATE_BY_BODY = setmetatable({}, { __mode = "k" })
local ACTIVE_BODIES = {}
local SCRATCH_BODIES = {}
local SCRATCH_RESOLVE_CTX = {
    isFemale = false,
    toneIndex = 0,
    upper = nil,
    blink = nil,
    mouth = nil,
    occlusion = nil,
}

local lastTickMs = 0
local lastPlayerObserveMs = 0
local lastPlayerActionActivity = nil
local lastPlayerSoundReflex = nil
local roundRobinOffset = 0

local function currentZoom()
    local core = type(getCore) == "function" and getCore() or nil
    if core and type(core.getZoom) == "function" then
        local ok, z = pcall(core.getZoom, core, 0)
        if ok and tonumber(z) then return tonumber(z) end
    end
    return 0.75
end

local function isZombieSkinBody(humanVisual)
    if humanVisual and type(humanVisual.isZombie) == "function" then
        local okZ, isZ = pcall(humanVisual.isZombie, humanVisual)
        if okZ and isZ == true then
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
        lastSpeechReflexTok = 0,
        mouthOverride = nil,
        reflex = nil,
        reflexStartedAt = 0,
        activity = nil,
        activityId = nil,
        activityStartedAt = 0,
        sceneActivityId = nil,
        nextBlinkAt = now + nextBlinkDelayMs(fSpec),
        blinkUntil = 0,
        activeSlots = {},
        occlusion = {},
        occlusionCheckedAt = -1,
        occlusionWornSize = -1,
        -- Scalar diff cache (zero string allocation on unchanged ticks)
        lastFemale = nil,
        lastTone = -1,
        lastUpper = nil,
        lastBlink = nil,
        lastMouth = nil,
        lastMouthOcc = nil,
        lastEyesOcc = nil,
        lastCustomFace = nil,
        dirty = true,
    }
    STATE_BY_BODY[body] = st
    for i = 1, #ACTIVE_BODIES do
        if ACTIVE_BODIES[i] == body then return st end
    end
    ACTIVE_BODIES[#ACTIVE_BODIES + 1] = body
    return st
end

local function getCachedOcclusion(body, st, now)
    local wornSize = -1
    if type(body.getWornItems) == "function" then
        local okW, wi = pcall(body.getWornItems, body)
        if okW and wi and type(wi.size) == "function" then
            wornSize = tonumber(wi:size()) or 0
        end
    end
    if st.occlusionCheckedAt >= 0
        and st.occlusionWornSize == wornSize
        and (now - st.occlusionCheckedAt) < Facial.OCCLUSION_TTL_MS
    then
        METRICS.occlusionCacheHits = METRICS.occlusionCacheHits + 1
        return st.occlusion
    end
    METRICS.occlusionCacheMisses = METRICS.occlusionCacheMisses + 1
    st.occlusionCheckedAt = now
    st.occlusionWornSize = wornSize
    return Packs.InspectOcclusion(body, st.occlusion)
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
    if isServerOnly() or not body or not Facial.IsEligibleWorldBody(body) then return false end
    local st = ensureBodyState(body, nowMs())
    st.feeling = Catalog.GetFeeling(feeling).id
    st.intensity = string.lower(tostring(intensity or st.intensity or "moderate"))
    st.dirty = true
    return true
end

function Facial.StartBodySpeech(body, text, opts)
    if isServerOnly() or not body or not Facial.IsEligibleWorldBody(body) then return false end
    opts = type(opts) == "table" and opts or {}
    local now = nowMs(opts.now)
    local st = ensureBodyState(body, now)
    if opts.feeling or opts.feelingFamily then
        st.feeling = Catalog.GetFeeling(opts.feeling or opts.feelingFamily).id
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
    st.lastSpeechReflexTok = 0
    st.mouthOverride = nil
    st.dirty = true
    METRICS.speechesStarted = METRICS.speechesStarted + 1
    return true
end

function Facial.SetBodyMouthOverride(body, mouthVariant, isStage)
    if isServerOnly() or not body or not Facial.IsEligibleWorldBody(body) then return false end
    local st = ensureBodyState(body, nowMs())
    st.mouthOverride = (isStage == true) and Catalog.GetFeeling(st.feeling).restingMouth or mouthVariant
    st.dirty = true
    return true
end

function Facial.StopBodySpeech(body)
    if not body then return false end
    local st = STATE_BY_BODY[body]
    if not st then return false end
    st.speech = nil
    st.mouthOverride = nil
    st.lastSpeechReflexTok = 0
    st.dirty = true
    return true
end

function Facial.TriggerBodyReflex(body, reflexID, opts)
    if isServerOnly() or not body or not Facial.IsEligibleWorldBody(body) then return false end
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

function Facial.SetBodyActivity(body, activityID, opts)
    if isServerOnly() or not body then return false end
    if not activityID or activityID == "" then
        return Facial.ClearBodyActivity(body)
    end
    if not Facial.IsEligibleWorldBody(body) then return false end
    local act = Packs.GetActivity(activityID)
    if not act then
        -- Allow sleep/reflexes registered as scene targets too
        if Packs.GetReflex(activityID) then
            return Facial.TriggerBodyReflex(body, activityID, opts)
        end
        return false
    end
    opts = type(opts) == "table" and opts or {}
    local now = nowMs(opts.now)
    local st = ensureBodyState(body, now)
    if st.activityId == act.id and st.activity == act then
        return true
    end
    st.activity = act
    st.activityId = act.id
    st.activityStartedAt = now
    st.dirty = true
    METRICS.activitiesStarted = METRICS.activitiesStarted + 1
    return true
end

function Facial.ClearBodyActivity(body)
    if not body then return false end
    local st = STATE_BY_BODY[body]
    if not st or (st.activity == nil and st.activityId == nil) then return false end
    st.activity = nil
    st.activityId = nil
    st.dirty = true
    return true
end

-- Generic data-driven scene -> activity bridge (used by ProjectHoomans & future mods).
function Facial.SyncBodySceneActivity(body, sceneId, opts)
    if isServerOnly() or not body then return false end
    local resolved = Packs.ResolveSceneActivity(sceneId)
    local st = STATE_BY_BODY[body]
    if not resolved then
        if st and st.sceneActivityId ~= nil then
            local prev = st.sceneActivityId
            st.sceneActivityId = nil
            if st.activityId == prev then Facial.ClearBodyActivity(body) end
            if st.reflex and st.reflex.id == prev and st.reflex.sustained == true then
                st.reflex = nil
                st.dirty = true
            end
        end
        return false
    end
    if not Facial.IsEligibleWorldBody(body) then return false end
    local applied = Facial.SetBodyActivity(body, resolved, opts)
    if applied then
        local activeSt = STATE_BY_BODY[body]
        if activeSt then activeSt.sceneActivityId = resolved end
    end
    return applied
end

function Facial.TriggerReflexForActor(actorID, body, reflexID, opts)
    local fired = false
    if body and Facial.TriggerBodyReflex(body, reflexID, opts) then fired = true end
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

function Facial.ReconcileSettings()
    for i = #ACTIVE_BODIES, 1, -1 do
        local body = ACTIVE_BODIES[i]
        if not body then
            table.remove(ACTIVE_BODIES, i)
        elseif not Facial.IsEligibleWorldBody(body) then
            Facial.ClearBody(body)
        else
            local st = STATE_BY_BODY[body]
            if st then st.dirty = true end
        end
    end
    local p = localPlayer()
    if p and not Facial.IsEligibleWorldBody(p) then
        Facial.ClearBody(p)
        lastPlayerActionActivity = nil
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

-- Observe Local Player's native PerformingAction / FoodType AnimVars & emitter reflexes
-- on a low-cost 180ms cadence (zero TimedAction monkey-patching, zero string concat).
local function observeLocalPlayer(p, now)
    if not p or not Facial.IsEligibleWorldBody(p) then return end
    if (now - lastPlayerObserveMs) < Facial.PLAYER_OBSERVE_INTERVAL_MS then return end
    lastPlayerObserveMs = now

    if type(p.getVariableString) == "function" then
        local okA, perfAct = pcall(p.getVariableString, p, "PerformingAction")
        local okF, foodType = pcall(p.getVariableString, p, "FoodType")
        local actId = Catalog.ResolvePlayerActionActivity(okA and perfAct or "", okF and foodType or "")
        if actId ~= lastPlayerActionActivity then
            lastPlayerActionActivity = actId
            if actId then
                Facial.SetBodyActivity(p, actId, { now = now })
            else
                Facial.ClearBodyActivity(p)
            end
        end
    end

    if type(p.getEmitter) == "function" then
        local okE, emitter = pcall(p.getEmitter, p)
        if okE and emitter and type(emitter.isPlaying) == "function" then
            local isEmpty = type(emitter.isEmpty) == "function" and emitter:isEmpty() == true
            if not isEmpty then
                local isFemale = type(p.isFemale) == "function" and p:isFemale() == true
                local list = isFemale and Catalog.PLAYER_VOICE_SOUNDS.female or Catalog.PLAYER_VOICE_SOUNDS.male
                local foundReflex = nil
                for i = 1, #list do
                    local okP, playing = pcall(emitter.isPlaying, emitter, list[i].sound)
                    if okP and playing == true then
                        foundReflex = list[i].reflex
                        break
                    end
                end
                if foundReflex and foundReflex ~= lastPlayerSoundReflex then
                    lastPlayerSoundReflex = foundReflex
                    Facial.TriggerBodyReflex(p, foundReflex, { now = now })
                elseif not foundReflex then
                    lastPlayerSoundReflex = nil
                end
            else
                lastPlayerSoundReflex = nil
            end
        end
    end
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
    if not hv or isZombieSkinBody(hv) then return blitsRemaining end

    local fSpec = Catalog.GetFeeling(st.feeling)
    local upper = fSpec.upper
    local mouth = fSpec.restingMouth
    local blink = nil

    if type(body.isAsleep) == "function" and body:isAsleep() == true then
        upper, blink, mouth = "drowsy", "blink", "neutral"
    elseif st.reflex then
        local rUp, rBlk, rMth, rDone = Cadence.SampleReflex(st.reflex, now - st.reflexStartedAt)
        if rDone then
            st.reflex = nil
        else
            upper, blink, mouth = rUp or upper, rBlk, rMth or mouth
        end
    else
        local speakingActive = false
        if st.mouthOverride then
            mouth = st.mouthOverride
            speakingActive = true
        elseif st.speech then
            local mShape, _, _, _, sDone, stageReflex, tokIdx = Cadence.SampleSpeech(st.speech, now - st.speechStartedAt)
            if stageReflex and tokIdx ~= st.lastSpeechReflexTok then
                st.lastSpeechReflexTok = tokIdx
                local rx = Packs.GetReflex(stageReflex)
                if rx then
                    st.reflex = rx
                    st.reflexStartedAt = now
                end
            end
            if sDone then
                st.speech = nil
                mouth = fSpec.restingMouth
            else
                mouth = mShape
                speakingActive = true
            end
        end

        if not speakingActive and st.activity then
            local aUp, aBlk, aMth, aDone = Cadence.SampleActivity(st.activity, now - st.activityStartedAt)
            if aDone then
                st.activity = nil
                st.activityId = nil
            else
                if aUp then upper = aUp end
                if aBlk then blink = aBlk end
                if aMth then mouth = aMth end
            end
        end

        if allowBlink and blink == nil then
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
    local toneIdx = type(hv.getSkinTextureIndex) == "function" and (tonumber(hv:getSkinTextureIndex()) or 0) or 0
    local occ = getCachedOcclusion(body, st, now)

    -- Zero-allocation scalar diff check (no string concatenation per tick!)
    if not st.dirty
        and st.lastFemale == isFemale
        and st.lastTone == toneIdx
        and st.lastUpper == upper
        and st.lastBlink == blink
        and st.lastMouth == mouth
        and st.lastMouthOcc == occ.mouthOccluded
        and st.lastEyesOcc == occ.eyesOccluded
        and st.lastCustomFace == occ.hasCustomFace
    then
        return blitsRemaining
    end

    SCRATCH_RESOLVE_CTX.isFemale = isFemale
    SCRATCH_RESOLVE_CTX.toneIndex = toneIdx
    SCRATCH_RESOLVE_CTX.upper = upper
    SCRATCH_RESOLVE_CTX.blink = blink
    SCRATCH_RESOLVE_CTX.mouth = mouth
    SCRATCH_RESOLVE_CTX.occlusion = occ

    local resolved = Packs.ResolveOverlays(SCRATCH_RESOLVE_CTX)
    local changed = Facial.ApplyResolvedToHumanVisual(hv, st.activeSlots, resolved)
    st.lastFemale = isFemale
    st.lastTone = toneIdx
    st.lastUpper = upper
    st.lastBlink = blink
    st.lastMouth = mouth
    st.lastMouthOcc = occ.mouthOccluded
    st.lastEyesOcc = occ.eyesOccluded
    st.lastCustomFace = occ.hasCustomFace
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
    observeLocalPlayer(p, now)

    local px = (p and type(p.getX) == "function") and (tonumber(p:getX()) or 0) or 0
    local py = (p and type(p.getY) == "function") and (tonumber(p:getY()) or 0) or 0
    local zoom = currentZoom()
    local canSpeakLOD = zoom <= Facial.MAX_SPEAK_ZOOM
    local canBlinkLOD = zoom <= Facial.MAX_BLINK_ZOOM
    local blitsLeft = Facial.MAX_WORLD_FACE_UPDATES_PER_FRAME

    -- Pass 1a: unconditionally clean dead/nil bodies first
    for i = #ACTIVE_BODIES, 1, -1 do
        local body = ACTIVE_BODIES[i]
        local st = body and STATE_BY_BODY[body] or nil
        if not body or not st then
            table.remove(ACTIVE_BODIES, i)
        elseif type(body.isDead) == "function" and body:isDead() == true then
            Facial.ClearBody(body)
        end
    end

    -- Pass 1b: fair round-robin stepping over active speakers/activities so 3+ speakers never starve
    local activeCount = #ACTIVE_BODIES
    if activeCount > 0 and canSpeakLOD then
        local startOffset = roundRobinOffset % activeCount
        local stepped = 0
        for k = 0, activeCount - 1 do
            local idx = ((startOffset + k) % activeCount) + 1
            local body = ACTIVE_BODIES[idx]
            local st = body and STATE_BY_BODY[body] or nil
            if body and st and (st.speech ~= nil or st.reflex ~= nil or st.activity ~= nil or st.mouthOverride ~= nil or st.dirty) then
                local dSq = (body == p) and 0 or distanceSqToPlayer(body, px, py)
                if dSq <= Facial.MAX_SPEAK_DIST_SQ then
                    local before = blitsLeft
                    blitsLeft = stepWorldBody(body, st, now, canBlinkLOD, blitsLeft)
                    if blitsLeft < before then
                        stepped = stepped + 1
                    end
                end
            end
        end
        roundRobinOffset = (startOffset + math.max(1, stepped)) % activeCount
    end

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
        activitiesStarted = METRICS.activitiesStarted,
        occlusionCacheHits = METRICS.occlusionCacheHits,
        occlusionCacheMisses = METRICS.occlusionCacheMisses,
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
    for i = #ACTIVE_PORTRAITS, 1, -1 do ACTIVE_PORTRAITS[i] = nil end
    lastTickMs = 0
    lastPlayerObserveMs = 0
    lastPlayerActionActivity = nil
    lastPlayerSoundReflex = nil
    roundRobinOffset = 0
    METRICS.worldBlits = 0
    METRICS.worldDeferredCap = 0
    METRICS.reflexesTriggered = 0
    METRICS.speechesStarted = 0
    METRICS.activitiesStarted = 0
    METRICS.occlusionCacheHits = 0
    METRICS.occlusionCacheMisses = 0
    return true
end

return Facial
