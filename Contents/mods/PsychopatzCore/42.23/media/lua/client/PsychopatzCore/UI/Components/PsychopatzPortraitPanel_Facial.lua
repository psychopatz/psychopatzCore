-- Panel-isolated 3-layer facial expression & lip-sync controller for PsychopatzPortraitPanel.
-- Runs strictly inside Window:prerender() when visible (zero global OnTick cost),
-- mutates ONLY a panel-local working visual (never shared cached SurvivorDesc or live
-- world IsoZombie loot/equipment), and rebinds UI3DModel only on state-signature changes.
-- 100% pure Lua / Kahlua2-safe (zero ZombieBuddy, zero Java patches).

local Catalog = require "PsychopatzCore/Performance/PsychopatzFacialCatalog"
local Cadence = require "PsychopatzCore/Performance/PsychopatzFacialCadence"
local Packs = require "PsychopatzCore/Performance/PsychopatzFacialPacks"
local Facial = require "PsychopatzCore/Performance/PsychopatzPerformanceFacial"

local Window = PsychopatzPortraitPanel

local FACIAL_STEP_MIN_MS = 50
local BLINK_SEED = 0

local function nowMs(explicit)
    if explicit ~= nil then return tonumber(explicit) or 0 end
    if getTimeInMillis then return tonumber(getTimeInMillis()) or 0 end
    if getTimestampMs then return tonumber(getTimestampMs()) or 0 end
    return 0
end

local function safeCall(target, methodName, ...)
    local method = target and target[methodName] or nil
    if type(method) ~= "function" then return false, nil end
    local ok, res = pcall(method, target, ...)
    return ok, res
end

local function nextBlinkDelayMs(fSpec)
    BLINK_SEED = BLINK_SEED + 1
    local lo = tonumber(fSpec and fSpec.blinkMinMs) or 2600
    local hi = tonumber(fSpec and fSpec.blinkMaxMs) or 5200
    if hi <= lo then return lo end
    local frac
    if type(ZombRand) == "function" then
        frac = ZombRand(1000) / 1000.0
    else
        frac = ((BLINK_SEED * 2654435761) % 1000) / 1000.0
    end
    return lo + math.floor((hi - lo) * frac)
end

local function copyWornItemsToDescriptor(srcDesc, dstDesc)
    local okS, srcWorn = safeCall(srcDesc, "getWornItems")
    local okD, dstWorn = safeCall(dstDesc, "getWornItems")
    if not okS or not srcWorn or not okD or not dstWorn then return false end
    safeCall(dstWorn, "clear")
    if type(srcWorn.size) ~= "function" or type(srcWorn.get) ~= "function" then return false end
    local count = tonumber(srcWorn:size()) or 0
    for i = 0, count - 1 do
        local entry = srcWorn:get(i)
        if entry then
            local okL, loc = safeCall(entry, "getLocation")
            local okI, item = safeCall(entry, "getItem")
            if okL and loc and okI and item and type(dstWorn.setItem) == "function" then
                pcall(dstWorn.setItem, dstWorn, loc, item)
            end
        end
    end
    return true
end

local function cloneToDetachedBody(panel, srcCharacter)
    if not IsoZombie or type(IsoZombie.new) ~= "function" or not srcCharacter then
        return nil
    end
    local body = panel._facialDetachedBody
    if not body then
        local okNew, created = pcall(IsoZombie.new, nil)
        if not okNew or not created then return nil end
        body = created
        panel._facialDetachedBody = body
    end
    local okF, isFemale = safeCall(srcCharacter, "isFemale")
    safeCall(body, "setFemale", okF and isFemale == true)
    local okSHV, srcHV = safeCall(srcCharacter, "getHumanVisual")
    local okDHV, dstHV = safeCall(body, "getHumanVisual")
    if okSHV and srcHV and okDHV and dstHV then
        safeCall(dstHV, "copyFrom", srcHV)
        Facial.StripAllFromHumanVisual(dstHV, nil)
    end
    local okDI, dstIVs = safeCall(body, "getItemVisuals")
    if okDI and dstIVs then
        safeCall(dstIVs, "clear")
        safeCall(srcCharacter, "getItemVisuals", dstIVs)
    end
    local okAtt, srcAtt = safeCall(srcCharacter, "getAttachedItems")
    if okAtt and srcAtt then
        safeCall(body, "setAttachedItems", srcAtt)
    end
    return body
end

local function cloneToWorkingDescriptor(panel, srcDesc)
    if not srcDesc or not SurvivorFactory or type(SurvivorFactory.CreateSurvivor) ~= "function" then
        return nil
    end
    local okF, isFemale = safeCall(srcDesc, "isFemale")
    local female = okF and isFemale == true
    local working = panel._facialWorkingDesc
    if not working then
        local okNew, created
        if SurvivorType and SurvivorType.Neutral then
            okNew, created = pcall(SurvivorFactory.CreateSurvivor, SurvivorType.Neutral, female)
        end
        if not okNew or not created then
            okNew, created = pcall(SurvivorFactory.CreateSurvivor)
        end
        if not okNew or not created then return nil end
        working = created
        panel._facialWorkingDesc = working
    end
    if working == srcDesc then return working end
    safeCall(working, "setFemale", female)
    local okSHV, srcHV = safeCall(srcDesc, "getHumanVisual")
    local okDHV, dstHV = safeCall(working, "getHumanVisual")
    if okSHV and srcHV and okDHV and dstHV then
        safeCall(dstHV, "copyFrom", srcHV)
        Facial.StripAllFromHumanVisual(dstHV, nil)
    end
    copyWornItemsToDescriptor(srcDesc, working)
    return working
end

local PREWARMED_TONES = {}

local function prewarmVisemeTextures(isFemale, toneIndex)
    if not Texture or type(Texture.getSharedTexture) ~= "function" then return end
    local gdir = isFemale == true and "F" or "M"
    local toneNum = Catalog.NormalizeToneIndex(toneIndex) + 1
    local key = gdir .. ":" .. tostring(toneNum)
    if PREWARMED_TONES[key] then return end
    PREWARMED_TONES[key] = true
    local list = Catalog.PREWARM_VISEMES or {}
    for i = 1, #list do
        pcall(Texture.getSharedTexture, "media/textures/Body/PC_Faces/" .. gdir .. "/Mouth/" .. list[i] .. "_" .. tostring(toneNum) .. ".png")
    end
end

local function ensureFacialState(panel)
    if panel._facialState then return panel._facialState end
    local fSpec = Catalog.GetFeeling("calm")
    local now = nowMs()
    local st = {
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
        manual = nil,
        autoBlink = true,
        nextBlinkAt = now + nextBlinkDelayMs(fSpec),
        blinkUntil = 0,
        lastStepAt = 0,
        disabledApplied = false,
        dirty = true,
        activeSlots = {},
        occlusion = {},
        kind = nil,
        targetObj = nil,
        isFemale = false,
        toneIndex = 0,
        lastAppliedFemale = nil,
        lastAppliedTone = -1,
        lastUpper = nil,
        lastBlink = nil,
        lastMouth = nil,
    }
    panel._facialState = st
    Facial.RegisterPortrait(panel)
    return st
end

local function resolveToneAndGender(targetObj, spec)
    local isFemale = type(spec) == "table" and spec.isFemale == true
    if targetObj then
        local okF, f = safeCall(targetObj, "isFemale")
        if okF and f ~= nil then isFemale = f == true end
    end
    local toneIdx = 0
    if targetObj then
        local okHV, hv = safeCall(targetObj, "getHumanVisual")
        if okHV and hv then
            local okTI, ti = safeCall(hv, "getSkinTextureIndex")
            if okTI and tonumber(ti) ~= nil then
                toneIdx = Catalog.NormalizeToneIndex(tonumber(ti))
            end
        end
    end
    if toneIdx == 0 and type(spec) == "table" and type(spec.appearance) == "table" then
        local tex = tostring(spec.appearance.skinTexture or "")
        local n = tonumber(string.match(tex, "Body0([1-5])"))
        if n then toneIdx = Catalog.NormalizeToneIndex(n - 1) end
    end
    return isFemale, toneIdx
end

local function isZombieSkinTarget(targetObj)
    if not targetObj then return false end
    local okHV, hv = safeCall(targetObj, "getHumanVisual")
    if not okHV or not hv then return false end
    local okZ, isZ = safeCall(hv, "isZombie")
    if okZ and isZ == true then
        local okT, tex = safeCall(hv, "getSkinTexture")
        if okT and type(tex) == "string" and string.find(string.lower(tex), "zed", 1, true) then
            return true
        end
    end
    local okS, isSk = safeCall(hv, "isSkeleton")
    return okS and isSk == true
end

function Window:bindFacialTarget(character, spec, sourceDescriptor)
    local st = ensureFacialState(self)
    st.speech = nil
    st.lastSpeechReflexTok = 0
    st.mouthOverride = nil
    st.reflex = nil
    st.activity = nil
    st.activityId = nil
    st.disabledApplied = false
    st.lastAppliedTone = -1
    st.dirty = true
    st.activeSlots = {}
    st.kind = nil
    st.targetObj = nil

    if self.targetMode == "equipment_preview" and self.equipmentPreviewBody then
        st.kind = "equipment_body"
        st.targetObj = self.equipmentPreviewBody
    elseif self.targetMode == "character" and character then
        local detached = cloneToDetachedBody(self, character)
        if detached then
            st.kind = "detached_body"
            st.targetObj = detached
        elseif type(character.getHumanVisual) == "function" then
            -- Headless test fallback when IsoZombie.new is unavailable
            st.kind = "direct_visual"
            st.targetObj = character
        end
    elseif self.targetMode == "descriptor" and sourceDescriptor then
        local working = cloneToWorkingDescriptor(self, sourceDescriptor)
        if working then
            st.kind = "working_desc"
            st.targetObj = working
        elseif type(sourceDescriptor.getHumanVisual) == "function" then
            st.kind = "direct_visual"
            st.targetObj = sourceDescriptor
        end
    end

    st.isFemale, st.toneIndex = resolveToneAndGender(st.targetObj or character or sourceDescriptor, spec)
    Packs.InspectOcclusion(character or sourceDescriptor or spec, st.occlusion)
    prewarmVisemeTextures(st.isFemale, st.toneIndex)
    return st.targetObj ~= nil
end

function Window:setFacialFeeling(feelingOrFamily, intensity)
    local st = ensureFacialState(self)
    local fSpec = Catalog.GetFeeling(feelingOrFamily)
    st.feeling = fSpec.id
    if intensity ~= nil and tostring(intensity) ~= "" then
        st.intensity = string.lower(tostring(intensity))
    end
    st.dirty = true
    return st.feeling
end

function Window:startFacialSpeech(text, opts)
    local st = ensureFacialState(self)
    opts = type(opts) == "table" and opts or {}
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
    st.speechStartedAt = nowMs(opts.now)
    st.lastSpeechReflexTok = 0
    st.mouthOverride = nil
    st.dirty = true
    return st.speech
end

function Window:setFacialActivity(activityID, opts)
    local st = ensureFacialState(self)
    if not activityID or activityID == "" then
        st.activity = nil
        st.activityId = nil
        st.dirty = true
        return true
    end
    local act = Packs.GetActivity(activityID)
    if not act then return false end
    opts = type(opts) == "table" and opts or {}
    st.activity = act
    st.activityId = act.id
    st.activityStartedAt = nowMs(opts.now)
    st.dirty = true
    return true
end

function Window:clearFacialActivity()
    local st = ensureFacialState(self)
    st.activity = nil
    st.activityId = nil
    st.dirty = true
    return true
end

function Window:setFacialMouthOverride(mouthVariant, isStage)
    local st = ensureFacialState(self)
    if isStage == true then
        local fSpec = Catalog.GetFeeling(st.feeling)
        st.mouthOverride = fSpec.restingMouth
    else
        st.mouthOverride = mouthVariant
    end
    st.dirty = true
    return st.mouthOverride
end

function Window:stopFacialSpeech()
    local st = ensureFacialState(self)
    st.speech = nil
    st.mouthOverride = nil
    st.dirty = true
    return true
end

function Window:triggerFacialReflex(reflexID, opts)
    local reflex = Packs.GetReflex(reflexID)
    if not reflex then return false end
    local st = ensureFacialState(self)
    opts = type(opts) == "table" and opts or {}
    st.reflex = reflex
    st.reflexStartedAt = nowMs(opts.now)
    st.dirty = true
    return true
end

function Window:setFacialManualOverride(opts)
    local st = ensureFacialState(self)
    if type(opts) ~= "table" then
        st.manual = nil
    else
        st.manual = {
            upper = opts.upper,
            blink = opts.blink,
            mouth = opts.mouth,
        }
    end
    st.dirty = true
    return true
end

function Window:clearFacialManualOverride()
    local st = ensureFacialState(self)
    st.manual = nil
    st.reflex = nil
    st.activity = nil
    st.activityId = nil
    st.dirty = true
    return true
end

function Window:getFacialDebugState()
    local st = self._facialState
    if not st then return nil end
    return {
        feeling = st.feeling,
        intensity = st.intensity,
        upper = st.lastUpper,
        blink = st.lastBlink,
        mouth = st.lastMouth,
        speaking = st.speech ~= nil or st.mouthOverride ~= nil,
        reflex = st.reflex and st.reflex.id or nil,
        activity = st.activityId,
        targetKind = st.kind,
        toneIndex = st.toneIndex,
        isFemale = st.isFemale,
    }
end

local function pushTargetToModel(panel, st)
    local model = panel.modelView
    if not model or not st.targetObj then return false end
    if st.kind == "working_desc" then
        if type(model.setSurvivorDesc) == "function" then
            pcall(model.setSurvivorDesc, model, st.targetObj)
            return true
        end
    elseif st.kind == "detached_body" or st.kind == "equipment_body" then
        if type(model.setCharacter) == "function" then
            pcall(model.setCharacter, model, st.targetObj)
            return true
        end
    end
    return false
end

function Window:forceFacialReconcile()
    local st = self._facialState
    if not st then return false end
    st.dirty = true
    return self:stepFacial(nowMs())
end

function Window:stepFacial(explicitNow)
    local st = self._facialState
    if not st or not st.targetObj then return false end
    if not Facial.IsPortraitFacesEnabled() then
        if not st.disabledApplied then
            local okHV, hv = safeCall(st.targetObj, "getHumanVisual")
            if okHV and hv then
                local stripped = Facial.StripAllFromHumanVisual(hv, st.activeSlots)
                if stripped then pushTargetToModel(self, st) end
            end
            st.disabledApplied = true
            st.dirty = false
            st.lastUpper = nil
            st.lastBlink = nil
            st.lastMouth = nil
            st.lastAppliedTone = -1
            return true
        end
        return false
    end
    st.disabledApplied = false
    local now = nowMs(explicitNow)
    local minStep = tonumber(self._facialStepIntervalMs) or FACIAL_STEP_MIN_MS
    if explicitNow == nil and not st.dirty and (now - (st.lastStepAt or 0)) < minStep then
        return false
    end
    st.lastStepAt = now

    if isZombieSkinTarget(st.targetObj) then return false end
    local okHV, hv = safeCall(st.targetObj, "getHumanVisual")
    if not okHV or not hv then return false end

    local fSpec = Catalog.GetFeeling(st.feeling)
    local upper = fSpec.upper
    local mouth = fSpec.restingMouth
    local blink = nil

    if st.manual then
        upper = st.manual.upper or upper
        blink = st.manual.blink
        mouth = st.manual.mouth or mouth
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
        if st.autoBlink ~= false and blink == nil then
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

    if not st.dirty
        and st.lastAppliedFemale == st.isFemale
        and st.lastAppliedTone == st.toneIndex
        and st.lastUpper == upper
        and st.lastBlink == blink
        and st.lastMouth == mouth
    then
        return false
    end

    local resolved = Packs.ResolveOverlays({
        isFemale = st.isFemale,
        toneIndex = st.toneIndex,
        upper = upper,
        blink = blink,
        mouth = mouth,
        occlusion = st.occlusion,
    })

    local changed = Facial.ApplyResolvedToHumanVisual(hv, st.activeSlots, resolved)
    st.lastAppliedFemale = st.isFemale
    st.lastAppliedTone = st.toneIndex
    st.lastUpper = upper
    st.lastBlink = blink
    st.lastMouth = mouth
    st.dirty = false
    if changed then
        pushTargetToModel(self, st)
        return true
    end
    return false
end

function Window:disposeFacial()
    Facial.UnregisterPortrait(self)
    self._facialState = nil
    self._facialDetachedBody = nil
    self._facialWorkingDesc = nil
end

return Window
