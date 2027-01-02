-- Gated subtle voice reflexes, unified Performance.Idle micro-idles, arrival
-- guard reactions, and bounded AmbientCircleRunner banter for SquadStage.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next()).

local Stage = PsychopatzConversationSquadStage
local Internal = Stage.Internal
local nowMillis = Internal.nowMillis
local WorldClock = require "PsychopatzCore/Runtime/PC_WorldClock"
local PerformanceIdle = require "PsychopatzCore/Performance/PsychopatzPerformanceIdle"
local AmbientCircle = require "PsychopatzCore/ConvoEngine/AmbientCircleRunner"

Stage.BANTER_INTERVAL_MIN_MS = 15000
Stage.BANTER_INTERVAL_MAX_MS = 24000
Stage.BANTER_TURN_GAP_MS = 3400
Stage.VOICE_STAGE_COOLDOWN_MS = 14000
Stage.VOICE_ACTOR_COOLDOWN_MS = 24000

local VOICE_PLAYBACK_CACHE = nil
local function getVoicePlayback()
    if VOICE_PLAYBACK_CACHE ~= nil then return VOICE_PLAYBACK_CACHE or nil end
    local ok, mod = pcall(require, "PsychopatzCore/Voice/PsychopatzVoicePlayback")
    VOICE_PLAYBACK_CACHE = (ok and type(mod) == "table") and mod or false
    return VOICE_PLAYBACK_CACHE or nil
end

local MOOD_FAMILY_MAP = {
    friendly = "positive",
    cautious = "vulnerable",
    hostile = "aversive",
    neutral = "baseline",
}

local function isBanterPaused(stageSelf)
    if stageSelf._animationsPaused == true or stageSelf._alertActive == true then return true end
    local owner = stageSelf.owner
    if not owner or owner.closing == true or owner.paused == true or owner.suspended == true then return true end
    if owner.session and owner.session.busy == true then return true end
    local inputPart = owner.parts and owner.parts.msgInput or nil
    if inputPart and inputPart.entry and type(inputPart.entry.getText) == "function" then
        local txt = tostring(inputPart.entry:getText() or "")
        if string.match(txt, "%S") then return true end
    end
    local dtClient = DTCommon and DTCommon.Client or nil
    if dtClient and type(dtClient.IsTradeWindowOpen) == "function" and dtClient.IsTradeWindowOpen() == true then
        return true
    end
    return false
end

local function isVoiceSafe(stageSelf, slot, now)
    if stageSelf._animationsPaused == true then return false end
    local owner = stageSelf.owner
    if owner and (owner.closing == true or owner.paused == true or owner.suspended == true) then return false end
    if owner and owner.session and owner.session.busy == true then return false end
    if now < (tonumber(stageSelf._lastAmbientVoiceAt) or 0) + Stage.VOICE_STAGE_COOLDOWN_MS then return false end
    if slot and now < (tonumber(slot._lastVoiceAt) or 0) + Stage.VOICE_ACTOR_COOLDOWN_MS then return false end
    local vp = getVoicePlayback()
    if vp and type(vp.IsSurfacePlaying) == "function" then
        if vp.IsSurfacePlaying("conversation") or vp.IsSurfacePlaying("tts") then return false end
    end
    return vp ~= nil and type(vp.PlayPortrait) == "function"
end

function Stage:tryPlayAmbientVoice(slot, eventID, now)
    if not slot or type(eventID) ~= "string" or eventID == "" then return false end
    now = tonumber(now) or nowMillis()
    if not isVoiceSafe(self, slot, now) then return false end
    local vp = getVoicePlayback()
    local surfaceID = "squad_ambient_reflex:" .. tostring(slot.actorID or "slot")
    local member = slot.member or {}
    local ok = pcall(vp.PlayPortrait, eventID, {
        surfaceID = surfaceID,
        actorID = slot.actorID,
        isFemale = (member.portraitSpec and member.portraitSpec.isFemale == true) or member.isFemale == true,
        volume = 0.45,
        cooldownMs = Stage.VOICE_ACTOR_COOLDOWN_MS,
    })
    if ok then
        self._lastAmbientVoiceAt = now
        slot._lastVoiceAt = now
    end
    return ok == true
end

function Stage:triggerArrivalReactions(now)
    if self._alertActive == true then return end
    for i = 1, #(self.slots or {}) do
        local slot = self.slots[i]
        if slot and not slot.isFront and slot.postureState == "standing_idle" and slot.panel then
            local mood = slot.mood or "neutral"
            if mood == "friendly" then
                slot.panel:playAnimation("greeting.wavehi", 1700)
                if i == 2 then self:tryPlayAmbientVoice(slot, "social.greet", now) end
            elseif mood == "cautious" then
                slot.panel:playAnimation("reaction.yes", 1400)
            elseif mood == "hostile" and slot.panel.setWeaponStance then
                slot.panel:setWeaponStance("aim")
            end
        end
    end
end

function Stage:stepUnifiedIdleBehaviors(now)
    now = tonumber(now) or nowMillis()
    if self._lastIdleStepAt and (now - self._lastIdleStepAt) < 400 then return end
    self._lastIdleStepAt = now
    if self._alertActive == true then return end
    local env = self._env or {}
    local clockSnap = WorldClock.Snapshot()
    local isNight = clockSnap and clockSnap.available == true and clockSnap.isNight == true or false
    for i = 1, #(self.slots or {}) do
        local slot = self.slots[i]
        local p = slot and slot.panel or nil
        if p and not slot.walkingUntil and not slot.standUpUntil and not slot.sitDownUntil
            and slot.activePropHint == nil
        then
            if not slot.nextIdleAt then
                slot.nextIdleAt = now + 2600 + (i * 1900)
            elseif now >= slot.nextIdleAt then
                slot.idleTick = (tonumber(slot.idleTick) or 0) + 1
                slot.nextIdleAt = now + 5400 + ((i + slot.idleTick) % 4) * 1500
                local seated = (slot.postureState == "seated")
                local picked = PerformanceIdle.PickNext(slot.actorID, {
                    surface = "portrait",
                    posture = seated and "seated_ground" or "standing",
                    activity = slot.lifecycle and slot.lifecycle.activity or nil,
                    moodFamily = MOOD_FAMILY_MAP[slot.mood or "neutral"] or "baseline",
                    indoors = env.indoors == true,
                    isRaining = env.raining == true,
                    isCold = env.cold == true,
                    isNight = isNight,
                    requirePortrait = true,
                    seed = tostring(now) .. ":" .. tostring(slot.idleTick),
                })
                if picked and picked.id then
                    p:playAnimation(picked.id, tonumber(picked.durationMs) or 2400)
                    if type(picked.voiceEvent) == "string" and picked.voiceEvent ~= "" then
                        self:tryPlayAmbientVoice(slot, picked.voiceEvent, now)
                    end
                end
            end
        end
    end
end

function Stage:yieldAmbientBanter()
    if self._ambientCircle and self._ambientCircle.session and self._ambientCircle.session.Close then
        pcall(self._ambientCircle.session.Close, self._ambientCircle.session, "player_yield")
    end
    self._ambientCircle = nil
    self._nextBanterTurnAt = nil
end

function Stage:stepAmbientBanter(now)
    now = tonumber(now) or nowMillis()
    if #(self.slots or {}) < 2 or isBanterPaused(self) then
        return false
    end
    if self._ambientCircle then
        if self._ambientCircle.closed == true then
            self._ambientCircle = nil
            self._nextBanterAt = now + Stage.BANTER_INTERVAL_MIN_MS
            return false
        end
        if now < (tonumber(self._nextBanterTurnAt) or 0) then return false end
        local turn = AmbientCircle.StepTurn(self._ambientCircle, now)
        self._nextBanterTurnAt = now + Stage.BANTER_TURN_GAP_MS
        if not turn or self._ambientCircle.closed == true then
            self._ambientCircle = nil
            self._nextBanterAt = now + Stage.BANTER_INTERVAL_MAX_MS
        end
        return turn ~= nil
    end

    if not self._nextBanterAt then
        self._nextBanterAt = now + Stage.BANTER_INTERVAL_MIN_MS
        return false
    end
    if now < self._nextBanterAt then return false end

    local parts = {}
    for i = 1, #self.slots do
        local s = self.slots[i]
        if s and s.member then
            parts[#parts + 1] = {
                id = s.actorID,
                actorID = s.actorID,
                name = s.displayName,
                role = s.member.internalRole or s.role,
                quirk = s.member.quirk,
                personality = s.member.personality,
                actor = s.member,
            }
            if #parts >= 3 then break end
        end
    end
    if #parts < 2 then return false end
    local stageSelf = self
    local circle = AmbientCircle.OpenCircle({
        participants = parts,
        nowSec = math.floor(now * 0.001),
        maxTurns = 3,
        context = {
            surface = "squad_stage",
            travelState = self.travelState or "parked",
            departureStage = self.departureStage or "settled",
            raining = self._env and self._env.raining == true or false,
            cold = self._env and self._env.cold == true or false,
            quirkA = parts[1].quirk,
        },
        deliverySink = function(line)
            if not line or type(line.text) ~= "string" or line.text == "" then return end
            stageSelf:pushAmbientLine(line.speakerID, line.speakerName, line.text)
            for si = 1, #(stageSelf.slots or {}) do
                local sl = stageSelf.slots[si]
                if sl and sl.actorID == tostring(line.speakerID or "") then
                    sl.lastAmbientTopic = {
                        topic = line.topic,
                        storyID = line.storyID,
                        at = nowMillis(),
                    }
                    break
                end
            end
        end,
    })
    if not circle then
        self._nextBanterAt = now + Stage.BANTER_INTERVAL_MIN_MS
        return false
    end
    self._ambientCircle = circle
    AmbientCircle.StepTurn(circle, now)
    self._nextBanterTurnAt = now + Stage.BANTER_TURN_GAP_MS
    return true
end

return Stage
