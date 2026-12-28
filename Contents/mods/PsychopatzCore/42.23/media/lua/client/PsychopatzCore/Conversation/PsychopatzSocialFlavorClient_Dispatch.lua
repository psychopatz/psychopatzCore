-- Publishing, floor arbitration, voice lifecycle sync, and LLM dispatch for SocialFlavorClient.

PsychopatzCore = PsychopatzCore or {}
local Client = PsychopatzCore.SocialFlavorClient
local Flavor = PsychopatzCore.SocialFlavor
local Message = PsychopatzCore.Conversation.Message
local EventBus = PsychopatzCore.Events
local S = Client._state
local I = Client.Internal
local now, log, boundedText, copyMap, effectiveScorePriority, score =
    I.now, I.log, I.boundedText, I.copyMap, I.effectiveScorePriority, I.score

local OVERHEAD_ANIM_COOLDOWN_MS = 6000
local OVERHEAD_ANIM_MAX_SPEAKERS = 128
S.overheadAnimCooldown = S.overheadAnimCooldown or {}
S.overheadAnimOrder = S.overheadAnimOrder or {}

local function canTriggerOverheadAnim(speakerID, current)
    local key = tostring(speakerID or "")
    if key == "" then return false end
    local last = S.overheadAnimCooldown[key]
    if last ~= nil and (current - last) < OVERHEAD_ANIM_COOLDOWN_MS then
        return false
    end
    return true
end

local function markOverheadAnim(speakerID, current)
    local key = tostring(speakerID or "")
    if key == "" then return end
    S.overheadAnimCooldown[key] = current
    local order = S.overheadAnimOrder
    for i = 1, #order do
        if order[i] == key then
            table.remove(order, i)
            break
        end
    end
    order[#order + 1] = key
    while #order > OVERHEAD_ANIM_MAX_SPEAKERS do
        local evict = table.remove(order, 1)
        if evict then S.overheadAnimCooldown[evict] = nil end
    end
end

function I.resetOverheadAnimCooldowns()
    S.overheadAnimCooldown = {}
    S.overheadAnimOrder = {}
end

if Events and Events.OnResetLua then
    Events.OnResetLua.Add(I.resetOverheadAnimCooldowns)
end
if Events and Events.OnMainMenuEnter then
    Events.OnMainMenuEnter.Add(I.resetOverheadAnimCooldowns)
end

local function isBridgeReady()
    local gw = PsychopatzCore and PsychopatzCore.VoiceGateway or nil
    if not gw or type(gw.IsBridgeReady) ~= "function" then return false end
    return gw.IsBridgeReady() == true
end

local function computeFloorHold(item, text, presentation)
    local textLen = #(tostring(text or ""))
    local estMs = math.min(
        Client.MAX_READABLE_HOLD_MS,
        math.max(Client.MIN_READABLE_HOLD_MS, 1600 + textLen * 26)
    )
    if item.respectShortHold and type(item.holdMs) == "number" then
        estMs = math.max(0, item.holdMs)
    elseif type(item.holdMs) == "number" and item.holdMs >= Client.MIN_READABLE_HOLD_MS then
        estMs = math.min(Client.TTS_MAX_TIMEOUT_MS, item.holdMs)
    end
    local usingTTS = presentation.tts ~= false and isBridgeReady()
    if usingTTS then
        return math.min(
            Client.TTS_MAX_TIMEOUT_MS,
            math.max(Client.TTS_MIN_TIMEOUT_MS, estMs + 2500)
        ), true
    end
    return estMs, false
end

function I.onVoiceLifecycle(event)
    if type(event) ~= "table" or not S.activeEventID then return end
    local kind = tostring(event.event or "")
    local msgID = tostring(event.utterance_id or event.utteranceID or event.message_id or event.messageID or "")
    local convID = tostring(event.conversation_id or event.conversationID or "")
    local expectedConvID = tostring(S.activeConversationID or Client.AMBIENT_TTS_CONVERSATION_ID)
    local sameUtterance = (msgID ~= "" and msgID == S.activeMessageID)
        or (convID ~= "" and convID == expectedConvID
            and tostring(event.speaker_id or "") == tostring(S.activeSpeakerID or ""))
    if not sameUtterance then return end
    if kind == "speechFinished" or kind == "speechFailed" then
        local current = now()
        S.activeUntil = math.min(S.activeUntil, current + Client.TTS_FINISH_GAP_MS)
        S.activeEventID = nil
        S.activeMessageID = nil
        S.activeSpeakerID = nil
        S.activeConversationID = nil
    end
end

function I.fallbackText(item)
    if item.text ~= "" then return item.text, false end
    local speaker = item.speakerKind or item.speaker or "npc"
    local result = Flavor.ResolveDetailed(item.flavorID, speaker, item.seed, item.context)
    return result and boundedText(result.text) or nil, false
end

function I.publish(item, text, isLLM, current)
    text = boundedText(text)
    if text == "" then return false, "empty_text" end
    local presentation = copyMap(item.presentationState)
    if item.ttsManaged then presentation.tts = false end
    if presentation.nameplate == nil then presentation.nameplate = true end
    if item.lane == Client.LANE_BEAT then
        presentation.conversationUI = false
    elseif presentation.conversationUI == nil then
        presentation.conversationUI = false
    end
    if presentation.interrupt == nil then
        presentation.interrupt = item.interrupt == true
            or item.urgent == true or item.priority >= Client.CRITICAL_PRIORITY
    end
    local source = copyMap(item.source)
    source.kind = source.kind or "social_flavor"
    source.family = item.family
    source.lane = item.lane
    source.eventID = item.eventID
    source.priority = item.priority
    source.weight = item.weight
    source.llm = isLLM == true
    if item.lane == Client.LANE_SCENE and item.sceneID ~= nil then
        source.sceneID = item.sceneID
        source.threadID = nil
    elseif item.lane == Client.LANE_BEAT and item.threadID ~= nil then
        source.threadID = item.threadID
        source.sceneID = nil
    end
    if item.urgent == true then source.urgent = true end
    local memoryEligible = item.memoryEligible == true and item.lane ~= Client.LANE_BEAT
    source.contextEligible = memoryEligible
    source.excludeFromLLM = not memoryEligible
    local msgID = "social-flavor:" .. item.eventID
    local convID = item.conversationID or Client.AMBIENT_TTS_CONVERSATION_ID
    local message = Message.New({
        messageID = msgID, conversationID = convID, sequence = item.mergedCount,
        speaker = item.speakerKind, speakerID = item.speakerID,
        speakerName = item.speakerName, speakerKind = item.speakerKind,
        playerUUID = item.playerUUID, npcUUID = item.speakerID,
        namespace = "PsychopatzCore.SocialFlavor", text = text,
        payload = { text = text, style = "social_flavor" },
        source = source, presentationState = presentation,
    })
    Message.Publish(message)
    if presentation.conversationUI ~= true
        and string.lower(tostring(item.speakerKind or "npc")) == "npc"
        and canTriggerOverheadAnim(item.speakerID, current)
    then
        local pipe = PsychopatzCore and PsychopatzCore.Performance
            and PsychopatzCore.Performance.Pipeline or nil
        if pipe and type(pipe.HandleConversationMessage) == "function" then
            local itemCtx = type(item.context) == "table" and item.context or {}
            local feeling = itemCtx.feeling or source.feeling or item.feeling
            local feelingIntensity = itemCtx.feelingIntensity or source.feelingIntensity or item.feelingIntensity
            pipe.HandleConversationMessage(message, {
                channelMedium = "in_person",
                surfaceID = "overhead_world",
                overheadOnly = true,
                feeling = feeling,
                feelingIntensity = feelingIntensity,
                now = current,
            })
            markOverheadAnim(item.speakerID, current)
        end
    end
    S.delivered[item.eventID] = true
    S.deliveredOrder[#S.deliveredOrder + 1] = item.eventID
    while #S.deliveredOrder > Client.MAX_DELIVERED do
        local oldest = table.remove(S.deliveredOrder, 1)
        S.delivered[oldest] = nil
    end
    S.byEventID[item.eventID] = nil
    if item.lane == Client.LANE_SCENE then
        S.recentSceneFamily[item.family] = current + item.familyCooldownMs
        S.recentSceneSpeaker[item.speakerID] = current + item.speakerCooldownMs
    else
        S.recentFamily[item.family] = current + item.familyCooldownMs
        S.recentSpeaker[item.speakerID] = current + item.speakerCooldownMs
        S.lastAmbientAt = current
        S.lastAmbientPriority = item.priority
    end
    local holdDuration = computeFloorHold(item, text, presentation)
    S.activeUntil = current + holdDuration
    S.activePriority = item.priority
    S.activeLane = item.lane
    S.activeFloorPriority = effectiveScorePriority(item)
    S.activeEventID = item.eventID
    S.activeMessageID = msgID
    S.activeSpeakerID = item.speakerID
    S.activeConversationID = convID
    if item.lane == Client.LANE_SCENE and item.sceneID ~= nil then
        S.laneSequence = S.laneSequence + 1
        local sceneTTL = item.sceneTTLMs or math.max(item.ttlMs or 9000, 12000)
        S.activeSceneID = item.sceneID
        S.activeScenes[item.sceneID] = {
            untilMs = current + math.max(0, sceneTTL),
            floor = item.sceneFloor or Client.SCENE_PRIORITY_FLOOR,
            lastAt = current, seq = S.laneSequence,
        }
        I.pruneLaneMap(S.activeScenes, current, Client.MAX_ACTIVE_SCENES)
    else
        S.activeSceneID = nil
    end
    if item.lane == Client.LANE_BEAT and item.threadID ~= nil then
        S.laneSequence = S.laneSequence + 1
        local threadTTL = item.threadTTLMs or math.max(item.ttlMs or 9000, 12000)
        S.activeThreadID = item.threadID
        S.activeThreads[item.threadID] = {
            untilMs = current + math.max(0, threadTTL),
            lastAt = current, seq = S.laneSequence,
        }
        I.pruneLaneMap(S.activeThreads, current, Client.MAX_ACTIVE_THREADS)
    else
        S.activeThreadID = nil
    end
    EventBus.emit(Client.EVENT_DELIVERED, { item = item, message = message, text = text, llm = isLLM == true })
    if S.telemetryObserver ~= nil then
        S.telemetryObserver("delivered", {
            eventID = item.eventID, family = item.family, speakerID = item.speakerID,
            lane = item.lane, priority = item.priority, text = text,
            sourceKind = source.kind, channel = source.channel, eventType = source.eventType,
        })
    end
    log("delivered", "event=" .. item.eventID .. " priority=" .. tostring(item.priority)
        .. " lane=" .. tostring(item.lane) .. " llm=" .. tostring(isLLM == true) .. " text=" .. text)
    return true, "delivered"
end

local function isUrgentOverScene(item, floor)
    local highAuthority = item.urgent == true or item.basePriority >= floor
        or item.priority >= Client.CRITICAL_PRIORITY
    local wantsPreempt = item.interrupt == true or item.urgent == true
        or item.priority >= Client.CRITICAL_PRIORITY
    return highAuthority and wantsPreempt
end

local function canPreemptActiveFloor(item, current)
    if current >= S.activeUntil then return true end
    if S.activeLane == Client.LANE_SCENE then
        if item.lane == Client.LANE_SCENE then
            return item.interrupt == true and (
                item.sceneID == S.activeSceneID
                or item.basePriority >= S.activeFloorPriority
                or item.priority >= Client.CRITICAL_PRIORITY
            )
        end
        return isUrgentOverScene(item, S.activeFloorPriority)
    end
    return item.interrupt == true or item.urgent == true
        or item.priority >= Client.CRITICAL_PRIORITY
        or (type(item.presentationState) == "table" and item.presentationState.interrupt == true)
end

function I.choose(current)
    local selected, selectedIndex
    for index, item in ipairs(S.queue) do
        if canPreemptActiveFloor(item, current) then
            if not selected or score(item) > score(selected) then
                selected = item
                selectedIndex = index
            end
        end
    end
    return selectedIndex, selected
end

function I.requestLLM(item, current)
    if not item.llmEligible or type(S.llmProvider) ~= "function" then return false end
    if item.llmRequested then return true end
    item.llmRequested = true
    item.llmDeadline = current + item.llmGraceMs
    local function complete(text, options)
        Client.ReceiveLLMResult(item.eventID, text, options)
    end
    local accepted = S.llmProvider(item, complete)
    if accepted ~= true then
        item.llmRequested = false
        item.llmDeadline = nil
        log("llm_unavailable", "event=" .. item.eventID)
        return false
    end
    log("llm_requested", "event=" .. item.eventID)
    return true
end
