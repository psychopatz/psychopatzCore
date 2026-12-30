-- Client-only flavor arbitration and presentation publisher.
-- UI agnostic: publishes the canonical Core conversation message.

require "PsychopatzCore/Conversation/PsychopatzConversationMessage"
require "PsychopatzCore/Conversation/PsychopatzSocialFlavor"
require "PsychopatzCore/Events/PC_EventBus"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.SocialFlavorClient = PsychopatzCore.SocialFlavorClient or {}

local Client = PsychopatzCore.SocialFlavorClient
local EventBus = PsychopatzCore.Events
local OWNER_TOKEN = Client

Client.EVENT_DELIVERED = "PsychopatzCore.SocialFlavor.Delivered"
Client.AMBIENT_TTS_CONVERSATION_ID = "social-flavor:ambient_floor"
Client.VOICE_LIFECYCLE_EVENT = "PsychopatzCore.Voice.Lifecycle"
Client.MAX_QUEUE = 12
Client.MAX_QUEUE_PER_SPEAKER = 2
Client.MAX_TEXT_LENGTH = 420
Client.DEFAULT_TTL_MS = 20000
Client.DEFAULT_MERGE_WINDOW_MS = 10000
Client.DEFAULT_FAMILY_COOLDOWN_MS = 30000
Client.DEFAULT_SPEAKER_COOLDOWN_MS = 20000
Client.DEFAULT_AMBIENT_CADENCE_MS = 4500
Client.DEFAULT_LLM_GRACE_MS = 2500
Client.DEFAULT_HOLD_MS = 2400
Client.MIN_READABLE_HOLD_MS = 1800
Client.MAX_READABLE_HOLD_MS = 3800
Client.TTS_MIN_TIMEOUT_MS = 4500
Client.TTS_MAX_TIMEOUT_MS = 9000
Client.TTS_FINISH_GAP_MS = 350
Client.MAX_DELIVERED = 256
Client.CRITICAL_PRIORITY = 100
Client.LLM_PRIORITY = 90
Client.SCENE_PRIORITY_FLOOR = 80
Client.LANE_SCENE = "scene"
Client.LANE_BEAT = "beat"
Client.LANE_AMBIENT = "ambient"
Client.MAX_ACTIVE_SCENES = 16
Client.MAX_ACTIVE_THREADS = 24
Client.MAX_COOLDOWNS = 128

local S = {
    queue = {}, byEventID = {}, delivered = {}, deliveredOrder = {},
    recentFamily = {}, recentSpeaker = {}, recentSceneFamily = {}, recentSceneSpeaker = {},
    activeScenes = {}, activeThreads = {},
    sequence = 0, laneSequence = 0,
    activeUntil = 0, activePriority = 0, activeFloorPriority = 0,
    activeLane = nil, activeSceneID = nil, activeEventID = nil,
    activeMessageID = nil, activeSpeakerID = nil, activeConversationID = nil,
    lastAmbientAt = 0, lastAmbientPriority = 0, activeThreadID = nil,
    llmProvider = nil, llmCanceler = nil,
    debugEnabled = false, cadenceScale = 1.0, ambientEnabled = true,
    telemetryObserver = nil,
}
Client._state = S

local function now()
    return getTimeInMillis and tonumber(getTimeInMillis())
        or getTimestampMs and tonumber(getTimestampMs()) or 0
end

local function clean(value, fallback)
    value = tostring(value or "")
    value = string.gsub(value, "^%s+", "")
    value = string.gsub(value, "%s+$", "")
    return value ~= "" and value or fallback
end

local function log(event, details)
    if S.debugEnabled and print then
        print("[PsychopatzCore][SocialFlavor] " .. tostring(event) .. " " .. tostring(details or ""))
    end
end

local function boundedText(value)
    value = clean(value, "")
    if #value <= Client.MAX_TEXT_LENGTH then return value end
    return string.sub(value, 1, Client.MAX_TEXT_LENGTH - 1) .. "…"
end

local function numeric(value, fallback)
    value = tonumber(value)
    return value == nil and fallback or value
end

local function scaleAmbientCadence(raw)
    if raw > 0 and S.cadenceScale ~= 1.0 then
        return math.max(400, math.floor(raw * S.cadenceScale))
    end
    return raw
end

local function copyMap(source)
    local output = {}
    if type(source) ~= "table" then return output end
    for key, value in pairs(source) do
        if type(value) ~= "table" and type(value) ~= "function" and type(value) ~= "userdata" then
            output[key] = value
        end
    end
    return output
end

local function effectiveScorePriority(item)
    if item.lane == Client.LANE_SCENE then
        return math.max(item.priority, item.sceneFloor or Client.SCENE_PRIORITY_FLOOR)
    end
    if item.urgent then
        return math.max(item.priority, Client.SCENE_PRIORITY_FLOOR + 1)
    end
    if item.basePriority < Client.SCENE_PRIORITY_FLOOR and item.priority >= Client.SCENE_PRIORITY_FLOOR then
        return Client.SCENE_PRIORITY_FLOOR - 1
    end
    return item.priority
end

local function score(item)
    return effectiveScorePriority(item) * 1000000 + item.weight * 1000 - item.sequence
end

local function cancelLLM(item)
    if item and item.llmRequested and type(S.llmCanceler) == "function" then
        S.llmCanceler(item.eventID)
    end
end

Client.Internal = {
    now = now, clean = clean, log = log, boundedText = boundedText,
    numeric = numeric, scaleAmbientCadence = scaleAmbientCadence,
    copyMap = copyMap, effectiveScorePriority = effectiveScorePriority,
    score = score, cancelLLM = cancelLLM,
}

require "PsychopatzCore/Conversation/PsychopatzSocialFlavorClient_Queue"
require "PsychopatzCore/Conversation/PsychopatzSocialFlavorClient_Dispatch"

local I = Client.Internal

function Client.SetLLMProvider(provider, canceler)
    S.llmProvider = type(provider) == "function" and provider or nil
    S.llmCanceler = type(canceler) == "function" and canceler or nil
    return true
end

function Client.Enqueue(spec)
    local item, reason = I.normalize(spec)
    if not item then return false, reason end
    return I.enqueueInternal(item)
end

function Client.ReceiveLLMResult(eventID, text, options)
    eventID = clean(eventID, "")
    local item = S.byEventID[eventID]
    if not item or S.delivered[eventID] then
        log("llm_late_result", "event=" .. eventID)
        return false, "event_unavailable"
    end
    text = boundedText(text)
    if text == "" then return false, "empty_text" end
    item.llmText = text
    item.ttsManaged = type(options) == "table" and options.ttsManaged == true or false
    item.llmReady = true
    item.priority = math.max(item.priority, Client.LLM_PRIORITY)
    item.expiresAt = math.max(item.expiresAt, now() + 1000)
    log("llm_ready", "event=" .. eventID)
    return true, "ready"
end

function Client.Pump(current)
    current = tonumber(current) or now()
    I.purge(current)
    I.discardSuppressed(current)
    local index, item = I.choose(current)
    if not item then return false, "idle" end
    if item.llmEligible and not item.llmReady then
        I.requestLLM(item, current)
        if item.llmRequested and not item.llmReady and current < item.llmDeadline then
            return false, "llm_wait"
        end
        if item.llmRequested and not item.llmReady then cancelLLM(item) end
    end
    I.removeAt(index)
    local text = item.llmReady and item.llmText or I.fallbackText(item)
    local isLLM = item.llmReady and true or false
    if type(text) == "table" then text = text[1] end
    if not text or text == "" then
        log("discarded", "event=" .. item.eventID .. " reason=no_text")
        return false, "no_text"
    end
    return I.publish(item, text, isLLM, current)
end

function Client.GetQueueSnapshot()
    local output = {}
    for _, item in ipairs(S.queue) do
        output[#output + 1] = {
            eventID = item.eventID, family = item.family, lane = item.lane,
            sceneID = item.sceneID, threadID = item.threadID, speakerID = item.speakerID,
            priority = item.priority, urgent = item.urgent == true, weight = item.weight,
            mergedCount = item.mergedCount, llmRequested = item.llmRequested == true,
            llmReady = item.llmReady == true, ttsManaged = item.ttsManaged == true,
        }
    end
    return output
end

function Client.GetLaneSnapshot(current)
    current = tonumber(current) or now()
    I.pruneRuntimeState(current)
    local scenes, sceneCount = {}, 0
    for id, entry in pairs(S.activeScenes) do
        sceneCount = sceneCount + 1
        scenes[id] = { untilMs = entry.untilMs, floor = entry.floor }
    end
    local threads, threadCount = {}, 0
    for id, entry in pairs(S.activeThreads) do
        threadCount = threadCount + 1
        threads[id] = { untilMs = entry.untilMs }
    end
    return {
        activeLane = S.activeLane, activeSceneID = S.activeSceneID, activeThreadID = S.activeThreadID,
        activeUntil = S.activeUntil, activeFloorPriority = S.activeFloorPriority,
        activeSceneCount = sceneCount, activeThreadCount = threadCount,
        activeScenes = scenes, activeThreads = threads,
    }
end

function Client.SetDebug(enabled) S.debugEnabled = enabled == true; return S.debugEnabled end

function Client.SetCadenceScale(scale)
    local n = tonumber(scale) or 1.0
    if n < 0.35 then n = 0.35 end
    if n > 3.0 then n = 3.0 end
    S.cadenceScale = n
    return S.cadenceScale
end

function Client.GetCadenceScale() return S.cadenceScale end
function Client.SetAmbientEnabled(enabled) S.ambientEnabled = enabled ~= false; return S.ambientEnabled end
function Client.IsAmbientEnabled() return S.ambientEnabled == true end
function Client.SetTelemetryObserver(fn) S.telemetryObserver = type(fn) == "function" and fn or nil; return S.telemetryObserver ~= nil end

function Client.GetCadenceConfig()
    return {
        cadenceScale = S.cadenceScale, ambientEnabled = S.ambientEnabled == true,
        effectiveAmbientCadenceMs = math.max(400, math.floor(Client.DEFAULT_AMBIENT_CADENCE_MS * S.cadenceScale)),
        defaultAmbientCadenceMs = Client.DEFAULT_AMBIENT_CADENCE_MS,
    }
end

function Client.Reset()
    for _, item in ipairs(S.queue) do cancelLLM(item) end
    S.queue, S.byEventID, S.delivered, S.deliveredOrder = {}, {}, {}, {}
    S.recentFamily, S.recentSpeaker, S.recentSceneFamily, S.recentSceneSpeaker = {}, {}, {}, {}
    S.activeScenes, S.activeThreads = {}, {}
    S.sequence, S.laneSequence, S.activeUntil, S.activePriority, S.activeFloorPriority = 0, 0, 0, 0, 0
    S.activeLane, S.activeSceneID, S.activeEventID, S.activeMessageID = nil, nil, nil, nil
    S.activeSpeakerID, S.activeConversationID = nil, nil
    S.lastAmbientAt, S.lastAmbientPriority, S.activeThreadID = 0, 0, nil
    S.cadenceScale, S.ambientEnabled, S.telemetryObserver = 1.0, true, nil
    return true
end

EventBus.clearOwner(OWNER_TOKEN)
local gw = PsychopatzCore and PsychopatzCore.VoiceGateway or nil
local lifecycleEvent = (gw and gw.LIFECYCLE_EVENT_TYPE) or Client.VOICE_LIFECYCLE_EVENT
EventBus.subscribe(lifecycleEvent, I.onVoiceLifecycle, OWNER_TOKEN)

local function onTickPump()
    Client.Pump()
end

if not Client.TickRegistered then
    local _tickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
    if not _tickBus then
        local mod = require "PsychopatzCore/Events/PC_TickBus"
        _tickBus = (PsychopatzCore and PsychopatzCore.TickBus) or (type(mod) == "table" and mod.TickBus) or nil
    end
    if _tickBus and type(_tickBus.Subscribe) == "function" then
        _tickBus.Subscribe("pc.social_flavor_client", onTickPump, { priority = 85 })
        Client.TickRegistered = true
    end
end

return Client
