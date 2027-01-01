-- Client-only unified NPC & Portrait voice playback engine.
-- Supports 4 sinks:
--   * PlayLocal(body, ...)       -- live 3D body, no WorldSoundManager event
--   * PlayWorld(body, ...)       -- live 3D body + WorldSoundManager event
--   * PlayWorldAt(pos, ...)      -- positional emitter (death/despawned NPCs)
--   * PlayPortrait(actor, ...)   -- UI/portrait/radio playback with FMOD voice params
--
-- Includes O(1) distance-squared culling, per-actor priority interruption,
-- global concurrent non-critical cap, bounded actor tracking, radio signal-quality
-- SFX (RadioButton / RadioZap), companion SFX (EmoteClapping), Build 42 failed-alias
-- resilience, and Deaf trait handling.
-- Kahlua2-safe Lua 5.1.

require "PsychopatzCore/Voice/PsychopatzVoiceProfile"
require "PsychopatzCore/Voice/PsychopatzVoiceCatalog"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Voice = rawget(PsychopatzCore, "Voice") or {}

local Voice = PsychopatzCore.Voice
local Profile = Voice.Profile
local Catalog = Voice.Catalog
local Playback = Voice.Playback or {}
Voice.Playback = Playback

Playback.VERSION = 2
Playback.MODE_LOCAL = Catalog.MODE_LOCAL
Playback.MODE_WORLD = Catalog.MODE_WORLD
Playback.MODE_UI = Catalog.MODE_UI
Playback.DEFAULT_WORLD_RADIUS = 18
Playback.DEFAULT_WORLD_VOLUME = 18
Playback.DEFAULT_STRESS_HUMANS = false
Playback.DEFAULT_VOICE_DURATION_MS = 1600
Playback.MAX_CONCURRENT_NON_CRITICAL = 3
Playback.MAX_TRACKED_ACTORS = 256
Playback.AMBIENT_RANGE_SQ = 35 * 35
Playback.LOUD_RANGE_SQ = 60 * 60
Playback.RADIO_SQUELCH_SOUND = "RadioButton"
Playback.RADIO_POOR_SIGNAL_SOUND = "RadioZap"
Playback.RADIO_POOR_SIGNAL_THRESHOLD = 0.4

local ACTIVE_BY_BODY = setmetatable({}, { __mode = "k" })
local ACTIVE_BY_ACTOR = {}
local ACTIVE_BY_ACTOR_COUNT = 0
local ACTIVE_BY_SURFACE = {}
local CONCURRENT_SLOTS = {}
local FAILED_ALIASES = {}
local PLAYED_HOOKS = {}
local PLAYED_HOOK_ORDER = {}
local UTTERANCE_SEQ = 0

local METRICS = {
    playedBody = 0,
    playedPortrait = 0,
    playedWorldAt = 0,
    suppressedPriority = 0,
    suppressedCap = 0,
    culledDistance = 0,
    failedAliasFallback = 0,
}

local function isServerRuntime()
    local role = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
    if not role then
        local ok, mod = pcall(require, "PsychopatzCore/Runtime/PC_RuntimeRole")
        if ok and type(mod) == "table" then role = mod end
    end
    return role and type(role.HasLocalClient) == "function"
        and not role.HasLocalClient() or false
end

local function nowMs(explicit)
    if explicit ~= nil then return tonumber(explicit) or 0 end
    if getTimeInMillis then return tonumber(getTimeInMillis()) or 0 end
    if getTimestampMs then return tonumber(getTimestampMs()) or 0 end
    return 0
end

local function localPlayer()
    if getSpecificPlayer then
        local p = getSpecificPlayer(0)
        if p then return p end
    end
    if getPlayer then
        local ok, p = pcall(getPlayer)
        if ok then return p end
    end
    return nil
end

local function audioSetting(methodName, defaultVal)
    local audio = PsychopatzCore and PsychopatzCore.Audio or nil
    if audio and type(audio[methodName]) == "function" then
        local ok, val = pcall(audio[methodName])
        if ok and val ~= nil then return val == true end
    end
    return defaultVal
end

local function listenerIsDeaf()
    if not audioSetting("ShouldRespectDeafTrait", true) then return false end
    local p = localPlayer()
    if not p or type(p.HasTrait) ~= "function" then return false end
    local ok, deaf = pcall(p.HasTrait, p, "Deaf")
    return ok and deaf == true
end

-- O(1) squared-distance check; avoids FMOD emitter allocation for off-screen NPCs.
local function withinAudibleRange(target, priority, options)
    if type(options) == "table" and options.skipDistanceCull == true then return true end
    local p = localPlayer()
    if not p or type(p.getX) ~= "function" or type(p.getY) ~= "function" then return true end
    local tx, ty = nil, nil
    if type(target) == "table" then
        if type(target.getX) == "function" and type(target.getY) == "function" then
            local okX, x = pcall(target.getX, target)
            local okY, y = pcall(target.getY, target)
            if okX and okY then tx, ty = tonumber(x), tonumber(y) end
        elseif target.x ~= nil and target.y ~= nil then
            tx, ty = tonumber(target.x), tonumber(target.y)
        end
    end
    if not tx or not ty then return true end
    local okPX, px = pcall(p.getX, p)
    local okPY, py = pcall(p.getY, p)
    if not okPX or not okPY or not px or not py then return true end
    local dx = tx - px
    local dy = ty - py
    local maxSq = (priority and priority >= Catalog.PRIORITY_COMBAT)
        and Playback.LOUD_RANGE_SQ
        or Playback.AMBIENT_RANGE_SQ
    if (dx * dx + dy * dy) > maxSq then
        METRICS.culledDistance = METRICS.culledDistance + 1
        return false
    end
    return true
end

local function stopEmitterHandle(emitter, handle)
    if not emitter or not handle or handle == 0 then return false end
    if emitter.stopSoundLocal then
        pcall(emitter.stopSoundLocal, emitter, handle)
        return true
    end
    if emitter.stopSound then
        pcall(emitter.stopSound, emitter, handle)
        return true
    end
    return false
end

local function stopEntry(entry)
    if type(entry) ~= "table" then return false end
    local stopped = false
    if entry.body and entry.body.getEmitter then
        local ok, emitter = pcall(entry.body.getEmitter, entry.body)
        if ok and emitter then
            stopped = stopEmitterHandle(emitter, entry.handle)
        end
    elseif entry.emitter then
        stopped = stopEmitterHandle(entry.emitter, entry.handle)
    end
    return stopped
end

local function pruneConcurrent(now)
    for i = #CONCURRENT_SLOTS, 1, -1 do
        local slot = CONCURRENT_SLOTS[i]
        if not slot or now >= (tonumber(slot.expiresAt) or 0) then
            table.remove(CONCURRENT_SLOTS, i)
        end
    end
end

local function pruneActorTable(now)
    if ACTIVE_BY_ACTOR_COUNT < Playback.MAX_TRACKED_ACTORS then return end
    local remaining = 0
    for id, entry in pairs(ACTIVE_BY_ACTOR) do
        if not entry or now >= (tonumber(entry.expiresAt) or 0) then
            ACTIVE_BY_ACTOR[id] = nil
        else
            remaining = remaining + 1
        end
    end
    ACTIVE_BY_ACTOR_COUNT = remaining
end

local function removeConcurrentForActor(actorID)
    if not actorID or actorID == "" then return end
    for i = #CONCURRENT_SLOTS, 1, -1 do
        if CONCURRENT_SLOTS[i] and CONCURRENT_SLOTS[i].actorID == actorID then
            table.remove(CONCURRENT_SLOTS, i)
        end
    end
end

local function canAcceptPriority(actorID, body, priority, now)
    local existing = (actorID and actorID ~= "" and ACTIVE_BY_ACTOR[actorID])
        or (body and ACTIVE_BY_BODY[body])
        or nil
    if existing and now < (tonumber(existing.expiresAt) or 0) then
        local curPrio = tonumber(existing.priority) or Catalog.PRIORITY_AMBIENT
        if priority < curPrio then
            METRICS.suppressedPriority = METRICS.suppressedPriority + 1
            return false, "lower_priority_active"
        end
    end
    if priority < Catalog.PRIORITY_CRITICAL then
        pruneConcurrent(now)
        local activeOthers = 0
        for i = 1, #CONCURRENT_SLOTS do
            if CONCURRENT_SLOTS[i].actorID ~= actorID then
                activeOthers = activeOthers + 1
            end
        end
        if activeOthers >= Playback.MAX_CONCURRENT_NON_CRITICAL then
            METRICS.suppressedCap = METRICS.suppressedCap + 1
            return false, "concurrent_voice_cap"
        end
    end
    return true, "ok"
end

local function safeFallbackAlias(profile, priority)
    local prefix = (type(profile) == "table" and profile.prefix) or "VoiceMale"
    if priority and priority >= Catalog.PRIORITY_CRITICAL then
        return prefix .. "PainMoodle"
    end
    return prefix .. "ShoutHey"
end

local function resolveSafeAlias(soundOrEvent, profile, options, priority)
    local alias, policy = Catalog.ResolveSoundName(soundOrEvent, profile, options)
    if alias and FAILED_ALIASES[alias] then
        local fb = safeFallbackAlias(profile, priority or (policy and policy.priority))
        if fb ~= alias then
            METRICS.failedAliasFallback = METRICS.failedAliasFallback + 1
            return fb, policy
        end
    end
    return alias, policy
end

local function playCompanionSFX(body, soundName, isPortrait)
    if type(soundName) ~= "string" or soundName == "" then return false end
    if body and not isPortrait and type(body.playSoundLocal) == "function" then
        pcall(body.playSoundLocal, body, soundName)
        return true
    end
    local sm = getSoundManager and getSoundManager() or nil
    if sm and sm.playUISound then
        pcall(sm.playUISound, sm, soundName)
        return true
    end
    return false
end

local function applyVoiceParameters(emitter, handle, profile, pitchJitter)
    if not emitter or not emitter.setParameterValueByName or not profile then
        return false
    end
    local pitch = tonumber(profile.pitch) or 0
    local jitter = math.floor(tonumber(pitchJitter) or 0)
    if jitter > 0 then
        UTTERANCE_SEQ = UTTERANCE_SEQ + 1
        local delta = Profile.HashRange(
            tostring(profile.seed or 1) .. ":" .. tostring(UTTERANCE_SEQ),
            "pitch:jitter",
            -jitter,
            jitter
        )
        pitch = math.max(
            Profile.PLAYER_MIN_PITCH,
            math.min(Profile.PLAYER_MAX_PITCH, pitch + delta)
        )
    end
    pcall(emitter.setParameterValueByName, emitter, handle, "CharacterVoiceType", profile.voiceType)
    pcall(emitter.setParameterValueByName, emitter, handle, "CharacterVoicePitch", pitch)
    return true
end

local function recordActive(entry, now)
    if entry.body then ACTIVE_BY_BODY[entry.body] = entry end
    if entry.actorID and entry.actorID ~= "" then
        pruneActorTable(now)
        if not ACTIVE_BY_ACTOR[entry.actorID] then
            ACTIVE_BY_ACTOR_COUNT = ACTIVE_BY_ACTOR_COUNT + 1
        end
        ACTIVE_BY_ACTOR[entry.actorID] = entry
        removeConcurrentForActor(entry.actorID)
    end
    if entry.surfaceID and entry.surfaceID ~= "" then
        ACTIVE_BY_SURFACE[entry.surfaceID] = entry
    end
    if (entry.priority or 0) < Catalog.PRIORITY_CRITICAL then
        CONCURRENT_SLOTS[#CONCURRENT_SLOTS + 1] = {
            actorID = entry.actorID,
            expiresAt = entry.expiresAt,
        }
    end
end

local function notifyPlayedHooks(info)
    for i = 1, #PLAYED_HOOK_ORDER do
        local fn = PLAYED_HOOKS[PLAYED_HOOK_ORDER[i]]
        if type(fn) == "function" then
            pcall(fn, info)
        end
    end
end

function Playback.RegisterPlayedHook(id, fn)
    local key = tostring(id or "")
    if key == "" or type(fn) ~= "function" then return false end
    if not PLAYED_HOOKS[key] then
        PLAYED_HOOK_ORDER[#PLAYED_HOOK_ORDER + 1] = key
    end
    PLAYED_HOOKS[key] = fn
    return true
end

function Playback.UnregisterPlayedHook(id)
    local key = tostring(id or "")
    if not PLAYED_HOOKS[key] then return false end
    PLAYED_HOOKS[key] = nil
    for i = #PLAYED_HOOK_ORDER, 1, -1 do
        if PLAYED_HOOK_ORDER[i] == key then
            table.remove(PLAYED_HOOK_ORDER, i)
            break
        end
    end
    return true
end

local function emitWorldSound(body, pos, options, policy)
    local radius = math.max(0, math.floor(
        tonumber(options.radius or (policy and policy.radius)) or Playback.DEFAULT_WORLD_RADIUS
    ))
    local volume = math.max(0, math.floor(
        tonumber(options.volume or (policy and policy.volume)) or Playback.DEFAULT_WORLD_VOLUME
    ))
    local stressHumans = options.stressHumans
    if stressHumans == nil and policy then stressHumans = policy.stressHumans end
    if stressHumans == nil then stressHumans = Playback.DEFAULT_STRESS_HUMANS
    else stressHumans = stressHumans == true end

    if body and body.addWorldSoundUnlessInvisible then
        pcall(body.addWorldSoundUnlessInvisible, body, radius, volume, stressHumans)
        return true
    end
    if pos and WorldSoundManager and WorldSoundManager.instance
        and WorldSoundManager.instance.addSound
    then
        pcall(
            WorldSoundManager.instance.addSound,
            WorldSoundManager.instance,
            nil,
            pos.x,
            pos.y,
            pos.z,
            radius,
            volume,
            stressHumans
        )
        return true
    end
    return false
end

local function playOnBody(body, soundOrEvent, mode, options)
    if isServerRuntime() or not body then return 0, nil, "no_body" end
    if not audioSetting("IsNPCVoicesEnabled", true) then return 0, nil, "npc_voices_disabled" end
    if listenerIsDeaf() then return 0, nil, "listener_deaf" end
    options = type(options) == "table" and options or {}

    local snapshot = options.snapshot or options.actor
    local profile = options.profile or Profile.GetForActor(snapshot, body, options)
    if not profile then return 0, nil, "no_profile" end

    local alias, policy = resolveSafeAlias(soundOrEvent, profile, options, options.priority)
    if not alias or alias == "" or not body.playSoundLocal then
        return 0, profile, "unresolvable_sound"
    end

    local priority = tonumber(options.priority or (policy and policy.priority))
        or Catalog.PRIORITY_AMBIENT
    if not withinAudibleRange(body, priority, options) then
        return 0, profile, "culled_distance"
    end

    local now = nowMs(options.now)
    local actorID = tostring(options.actorID or profile.actorID or "")
    local allowed, gateReason = canAcceptPriority(actorID, body, priority, now)
    if not allowed then return 0, profile, gateReason end

    Playback.Stop(body)
    if actorID ~= "" then Playback.StopActor(actorID) end

    local ok, handle = pcall(body.playSoundLocal, body, alias)
    if not ok or not handle or handle == 0 then
        FAILED_ALIASES[alias] = true
        local fb = safeFallbackAlias(profile, priority)
        if fb ~= alias then
            METRICS.failedAliasFallback = METRICS.failedAliasFallback + 1
            ok, handle = pcall(body.playSoundLocal, body, fb)
            alias = fb
        end
    end
    if not ok or not handle or handle == 0 then
        return 0, profile, "play_failed"
    end

    local okE, emitter = pcall(body.getEmitter, body)
    if okE and emitter then
        applyVoiceParameters(emitter, handle, profile, options.pitchJitter or (policy and policy.pitchJitter))
    end

    local companion = options.companionSound or (policy and policy.companionSound)
    if companion then playCompanionSFX(body, companion, false) end

    local durationMs = tonumber(options.durationMs) or Playback.DEFAULT_VOICE_DURATION_MS
    recordActive({
        body = body,
        actorID = actorID,
        handle = handle,
        alias = alias,
        mode = mode,
        priority = priority,
        expiresAt = now + durationMs,
    }, now)
    METRICS.playedBody = METRICS.playedBody + 1

    notifyPlayedHooks({
        sink = "body",
        body = body,
        actorID = actorID,
        voiceEvent = type(soundOrEvent) == "string" and soundOrEvent or nil,
        soundOrEvent = soundOrEvent,
        alias = alias,
        mode = mode,
        durationMs = durationMs,
        now = now,
    })

    if mode == Playback.MODE_WORLD then
        emitWorldSound(body, nil, options, policy)
    end
    return handle, profile, "ok"
end

local function playPositional(posOrSnapshot, soundOrEvent, mode, options)
    if isServerRuntime() or type(posOrSnapshot) ~= "table" then return 0, nil, "invalid_pos" end
    if not audioSetting("IsNPCVoicesEnabled", true) then return 0, nil, "npc_voices_disabled" end
    if listenerIsDeaf() then return 0, nil, "listener_deaf" end
    options = type(options) == "table" and options or {}

    local profile = options.profile or Profile.GetForActor(posOrSnapshot, nil, options)
    if not profile then return 0, nil, "no_profile" end

    local alias, policy = resolveSafeAlias(soundOrEvent, profile, options, options.priority)
    if not alias or alias == "" then return 0, profile, "unresolvable_sound" end

    local priority = tonumber(options.priority or (policy and policy.priority))
        or Catalog.PRIORITY_AMBIENT
    if not withinAudibleRange(posOrSnapshot, priority, options) then
        return 0, profile, "culled_distance"
    end

    local x = math.floor(tonumber(posOrSnapshot.x) or 0)
    local y = math.floor(tonumber(posOrSnapshot.y) or 0)
    local z = math.floor(tonumber(posOrSnapshot.z) or 0)
    local world = getWorld and getWorld() or nil
    if not world or not world.getFreeEmitter then return 0, profile, "no_world_emitter" end

    local ok, emitter = pcall(world.getFreeEmitter, world, x + 0.5, y + 0.5, z)
    if not ok or not emitter then return 0, profile, "no_emitter" end

    local handle = 0
    if emitter.playSound then
        ok, handle = pcall(emitter.playSound, emitter, alias)
    elseif emitter.playSoundImpl then
        local cell = world.getCell and world:getCell() or nil
        local square = cell and cell.getGridSquare and cell:getGridSquare(x, y, z) or nil
        if not square then return 0, profile, "no_square" end
        ok, handle = pcall(emitter.playSoundImpl, emitter, alias, square)
    end
    if not ok or not handle or handle == 0 then
        return 0, profile, "play_failed"
    end

    applyVoiceParameters(emitter, handle, profile, options.pitchJitter or (policy and policy.pitchJitter))
    METRICS.playedWorldAt = METRICS.playedWorldAt + 1
    if mode == Playback.MODE_WORLD then
        emitWorldSound(nil, { x = x, y = y, z = z }, options, policy)
    end
    return handle, profile, "ok"
end

-- Portrait / UI / Radio playback for actors without a live 3D body (e.g., DTAbstract).
-- Uses a local-player-anchored FMOD emitter so CharacterVoiceType & CharacterVoicePitch apply.
function Playback.PlayPortrait(actorOrProfile, soundOrEvent, options)
    if isServerRuntime() then return 0, nil, "server_runtime" end
    if not audioSetting("IsPortraitVoicesEnabled", true) then
        return 0, nil, "portrait_voices_disabled"
    end
    if listenerIsDeaf() then return 0, nil, "listener_deaf" end
    options = type(options) == "table" and options or {}

    local profile = options.profile
    if not profile then
        if type(actorOrProfile) == "table" and actorOrProfile.prefix and actorOrProfile.voiceType ~= nil then
            profile = actorOrProfile
        else
            profile = Profile.GetForActor(actorOrProfile, nil, options)
        end
    end
    if not profile then return 0, nil, "no_profile" end

    local alias, policy = resolveSafeAlias(soundOrEvent, profile, options, options.priority)
    if not alias or alias == "" then return 0, profile, "unresolvable_sound" end

    local now = nowMs(options.now)
    local surfaceID = tostring(options.surfaceID or options.conversationID or "portrait_default")
    local actorID = tostring(options.actorID or profile.actorID or surfaceID)
    local priority = tonumber(options.priority or (policy and policy.priority))
        or Catalog.PRIORITY_CONVERSATION

    local allowed, gateReason = canAcceptPriority(actorID, nil, priority, now)
    if not allowed then return 0, profile, gateReason end

    Playback.StopSurface(surfaceID)

    -- Radio squelch / poor-signal static burst for remote radio/walkie conversations.
    local isRadio = (options.channelMedium == "radio" or options.isRadio == true)
    if isRadio
        and audioSetting("IsRadioSquelchEnabled", true)
        and options.skipRadioSquelch ~= true
    then
        local sigQ = tonumber(options.signalQuality)
        local squelch = options.radioSquelchSound
            or ((sigQ ~= nil and sigQ < Playback.RADIO_POOR_SIGNAL_THRESHOLD)
                and Playback.RADIO_POOR_SIGNAL_SOUND
                or Playback.RADIO_SQUELCH_SOUND)
        playCompanionSFX(nil, squelch, true)
    end

    local companion = options.companionSound or (policy and policy.companionSound)
    if companion then playCompanionSFX(nil, companion, true) end

    local handle = 0
    local usedEmitter = nil
    local p = localPlayer()
    local world = getWorld and getWorld() or nil
    if world and world.getFreeEmitter and p and p.getX and p.getY and p.getZ then
        local px, py, pz = p:getX(), p:getY(), p:getZ()
        local okE, emitter = pcall(world.getFreeEmitter, world, px, py, pz)
        if okE and emitter and emitter.playSound then
            local okP, h = pcall(emitter.playSound, emitter, alias)
            if okP and h and h ~= 0 then
                handle = h
                usedEmitter = emitter
                applyVoiceParameters(
                    emitter,
                    handle,
                    profile,
                    options.pitchJitter or (policy and policy.pitchJitter)
                )
            end
        end
    end

    if handle == 0 then
        local sm = getSoundManager and getSoundManager() or nil
        if sm and sm.playUISound then
            local okU, h = pcall(sm.playUISound, sm, alias)
            if okU and h and h ~= 0 then handle = h end
        end
    end

    if handle == 0 then return 0, profile, "play_failed" end

    local durationMs = tonumber(options.durationMs) or Playback.DEFAULT_VOICE_DURATION_MS
    recordActive({
        actorID = actorID,
        surfaceID = surfaceID,
        emitter = usedEmitter,
        handle = handle,
        alias = alias,
        mode = Playback.MODE_UI,
        isRadio = isRadio,
        priority = priority,
        expiresAt = now + durationMs,
    }, now)
    METRICS.playedPortrait = METRICS.playedPortrait + 1
    notifyPlayedHooks({
        sink = "portrait",
        actorID = actorID,
        surfaceID = surfaceID,
        voiceEvent = type(soundOrEvent) == "string" and soundOrEvent or nil,
        soundOrEvent = soundOrEvent,
        alias = alias,
        mode = Playback.MODE_UI,
        durationMs = durationMs,
        now = now,
    })
    return handle, profile, "ok"
end

function Playback.PlayLocal(body, soundOrEvent, options)
    return playOnBody(body, soundOrEvent, Playback.MODE_LOCAL, options)
end

function Playback.PlayPreview(body, soundOrEvent, profile)
    return Playback.PlayLocal(body, soundOrEvent, {
        profile = profile,
        priority = Catalog.PRIORITY_CONVERSATION,
        skipDistanceCull = true,
    })
end

function Playback.PlayWorld(body, soundOrEvent, options)
    return playOnBody(body, soundOrEvent, Playback.MODE_WORLD, options)
end

function Playback.PlayWorldAt(posOrSnapshot, soundOrEvent, options)
    return playPositional(posOrSnapshot, soundOrEvent, Playback.MODE_WORLD, options)
end

function Playback.Play(body, soundOrEvent, mode, options)
    if mode == Playback.MODE_WORLD then
        return Playback.PlayWorld(body, soundOrEvent, options)
    end
    if mode == Playback.MODE_UI then
        return Playback.PlayPortrait(options and (options.actor or options.snapshot), soundOrEvent, options)
    end
    return Playback.PlayLocal(body, soundOrEvent, options)
end

function Playback.Stop(body)
    local entry = body and ACTIVE_BY_BODY[body] or nil
    if not entry then return false end
    ACTIVE_BY_BODY[body] = nil
    if entry.actorID and ACTIVE_BY_ACTOR[entry.actorID] == entry then
        ACTIVE_BY_ACTOR[entry.actorID] = nil
        ACTIVE_BY_ACTOR_COUNT = math.max(0, ACTIVE_BY_ACTOR_COUNT - 1)
        removeConcurrentForActor(entry.actorID)
    end
    return stopEntry(entry)
end

function Playback.StopActor(actorID)
    actorID = tostring(actorID or "")
    if actorID == "" then return false end
    local entry = ACTIVE_BY_ACTOR[actorID]
    if not entry then return false end
    ACTIVE_BY_ACTOR[actorID] = nil
    ACTIVE_BY_ACTOR_COUNT = math.max(0, ACTIVE_BY_ACTOR_COUNT - 1)
    removeConcurrentForActor(actorID)
    if entry.body and ACTIVE_BY_BODY[entry.body] == entry then
        ACTIVE_BY_BODY[entry.body] = nil
    end
    if entry.surfaceID and ACTIVE_BY_SURFACE[entry.surfaceID] == entry then
        ACTIVE_BY_SURFACE[entry.surfaceID] = nil
    end
    return stopEntry(entry)
end

function Playback.StopSurface(surfaceID)
    surfaceID = tostring(surfaceID or "")
    if surfaceID == "" then return false end
    local entry = ACTIVE_BY_SURFACE[surfaceID]
    if not entry then return false end
    ACTIVE_BY_SURFACE[surfaceID] = nil
    if entry.actorID and ACTIVE_BY_ACTOR[entry.actorID] == entry then
        ACTIVE_BY_ACTOR[entry.actorID] = nil
        ACTIVE_BY_ACTOR_COUNT = math.max(0, ACTIVE_BY_ACTOR_COUNT - 1)
        removeConcurrentForActor(entry.actorID)
    end
    return stopEntry(entry)
end

-- Terminal death interruption: cancels any active voice + in-flight TTS, plays RadioZap if
-- the dying actor was on an active radio surface, then emits cause-specific death vocal.
function Playback.InterruptForDeath(actorOrSnapshot, body, cause, options)
    options = type(options) == "table" and options or {}
    local actorID = tostring(
        options.actorID
        or (type(actorOrSnapshot) == "table" and (actorOrSnapshot.actorID or actorOrSnapshot.id))
        or ""
    )
    local wasRadio = options.wasOnRadio == true
    if actorID ~= "" and ACTIVE_BY_ACTOR[actorID] and ACTIVE_BY_ACTOR[actorID].isRadio == true then
        wasRadio = true
    end
    if body then Playback.Stop(body) end
    if actorID ~= "" then
        Playback.StopActor(actorID)
        local gw = PsychopatzCore and PsychopatzCore.VoiceGateway or nil
        if gw and type(gw.Cancel) == "function" then
            pcall(gw.Cancel, actorID)
        end
    end
    if wasRadio and audioSetting("IsRadioSquelchEnabled", true) then
        playCompanionSFX(nil, Playback.RADIO_POOR_SIGNAL_SOUND, true)
    end
    local eventID = Catalog.ResolveDeathEvent(cause)
    options.priority = Catalog.PRIORITY_CRITICAL
    options.snapshot = options.snapshot or actorOrSnapshot
    if body then
        return Playback.PlayWorld(body, eventID, options)
    end
    return Playback.PlayWorldAt(actorOrSnapshot, eventID, options)
end

function Playback.GetMetrics()
    return {
        playedBody = METRICS.playedBody,
        playedPortrait = METRICS.playedPortrait,
        playedWorldAt = METRICS.playedWorldAt,
        suppressedPriority = METRICS.suppressedPriority,
        suppressedCap = METRICS.suppressedCap,
        culledDistance = METRICS.culledDistance,
        failedAliasFallback = METRICS.failedAliasFallback,
        trackedActors = ACTIVE_BY_ACTOR_COUNT,
    }
end

function Playback.Reset()
    for _, entry in pairs(ACTIVE_BY_BODY) do stopEntry(entry) end
    for _, entry in pairs(ACTIVE_BY_ACTOR) do stopEntry(entry) end
    for _, entry in pairs(ACTIVE_BY_SURFACE) do stopEntry(entry) end
    ACTIVE_BY_BODY = setmetatable({}, { __mode = "k" })
    ACTIVE_BY_ACTOR = {}
    ACTIVE_BY_ACTOR_COUNT = 0
    ACTIVE_BY_SURFACE = {}
    CONCURRENT_SLOTS = {}
    FAILED_ALIASES = {}
    METRICS.playedBody = 0
    METRICS.playedPortrait = 0
    METRICS.playedWorldAt = 0
    METRICS.suppressedPriority = 0
    METRICS.suppressedCap = 0
    METRICS.culledDistance = 0
    METRICS.failedAliasFallback = 0
end

if Events and Events.OnResetLua then
    Events.OnResetLua.Add(Playback.Reset)
end

return Playback
