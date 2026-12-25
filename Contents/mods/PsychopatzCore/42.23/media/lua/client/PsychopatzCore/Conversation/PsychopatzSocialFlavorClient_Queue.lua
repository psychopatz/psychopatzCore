-- Queue admission, pruning, cooldown enforcement, and normalization for SocialFlavorClient.

PsychopatzCore = PsychopatzCore or {}
local Client = PsychopatzCore.SocialFlavorClient
local S = Client._state
local I = Client.Internal
local now, clean, log, boundedText, numeric, scaleAmbientCadence, copyMap, score, cancelLLM =
    I.now, I.clean, I.log, I.boundedText, I.numeric, I.scaleAmbientCadence, I.copyMap, I.score, I.cancelLLM

local function basePriorityFor(spec)
    local priority = numeric(spec.priority, nil)
    if priority == nil then priority = 35 end
    return math.max(0, math.min(Client.CRITICAL_PRIORITY, priority))
end

local function priorityFor(spec, basePriority)
    local priority = basePriority
    if spec.llmEligible then
        priority = math.max(priority or 0, numeric(spec.llmPriority, Client.LLM_PRIORITY))
    end
    return math.max(0, math.min(Client.CRITICAL_PRIORITY, priority))
end

local function pruneCooldownMap(map, current)
    local expired = {}
    local count = 0
    local oldestKey, oldestExpiry = nil, nil
    for key, expiry in pairs(map) do
        local exp = tonumber(expiry) or 0
        if current >= exp then
            expired[#expired + 1] = key
        else
            count = count + 1
            if not oldestExpiry or exp < oldestExpiry then
                oldestExpiry = exp
                oldestKey = key
            end
        end
    end
    for i = 1, #expired do map[expired[i]] = nil end
    if count > Client.MAX_COOLDOWNS and oldestKey ~= nil then map[oldestKey] = nil end
end

function I.pruneLaneMap(map, current, maxEntries)
    local expired = {}
    local count = 0
    for key, entry in pairs(map) do
        if type(entry) ~= "table" or current >= (tonumber(entry.untilMs) or 0) then
            expired[#expired + 1] = key
        else
            count = count + 1
        end
    end
    for i = 1, #expired do map[expired[i]] = nil end
    while count > maxEntries do
        local oldestKey, oldestSeq = nil, nil
        for key, entry in pairs(map) do
            local seq = tonumber(entry.seq) or 0
            if not oldestSeq or seq < oldestSeq then
                oldestSeq = seq
                oldestKey = key
            end
        end
        if oldestKey == nil then break end
        map[oldestKey] = nil
        count = count - 1
    end
end

function I.pruneRuntimeState(current)
    I.pruneLaneMap(S.activeScenes, current, Client.MAX_ACTIVE_SCENES)
    I.pruneLaneMap(S.activeThreads, current, Client.MAX_ACTIVE_THREADS)
    if S.activeSceneID and not S.activeScenes[S.activeSceneID] and current >= S.activeUntil then
        S.activeSceneID = nil
    end
    if S.activeThreadID and not S.activeThreads[S.activeThreadID] then
        S.activeThreadID = nil
    end
    if S.activeLane ~= nil and current >= S.activeUntil then
        S.activeLane = nil
        S.activeFloorPriority = 0
    end
    pruneCooldownMap(S.recentFamily, current)
    pruneCooldownMap(S.recentSpeaker, current)
    pruneCooldownMap(S.recentSceneFamily, current)
    pruneCooldownMap(S.recentSceneSpeaker, current)
end

function I.removeAt(index)
    local item = table.remove(S.queue, index)
    if item and item.eventID and S.byEventID[item.eventID] == item then
        S.byEventID[item.eventID] = nil
    end
    return item
end

function I.purge(current)
    I.pruneRuntimeState(current)
    local index = 1
    while index <= #S.queue do
        local item = S.queue[index]
        if item.expiresAt > 0 and current >= item.expiresAt then
            cancelLLM(item)
            I.removeAt(index)
            log("expired", "event=" .. tostring(item.eventID))
        else
            index = index + 1
        end
    end
end

local function lowestIndex()
    local index, lowest
    for position, item in ipairs(S.queue) do
        if not lowest or score(item) < score(lowest) then
            lowest = item
            index = position
        end
    end
    return index, lowest
end

local function findMerge(item)
    local key = item.mergeKey
    if not key then return nil end
    for _, queued in ipairs(S.queue) do
        if queued.mergeKey == key and queued.lane == item.lane
            and queued.sceneID == item.sceneID and queued.threadID == item.threadID
            and queued.createdAt + item.mergeWindowMs >= item.createdAt
        then
            return queued
        end
    end
    return nil
end

local function cooldownActive(map, key, current)
    return key and tonumber(map[key]) and current < tonumber(map[key])
end

local function sameActiveScene(item, current)
    if item.lane ~= Client.LANE_SCENE or item.sceneID == nil then return false end
    local entry = S.activeScenes[item.sceneID]
    return type(entry) == "table" and current < (tonumber(entry.untilMs) or 0)
end

local function sameActiveThread(item, current)
    if item.lane ~= Client.LANE_BEAT or item.threadID == nil then return false end
    local entry = S.activeThreads[item.threadID]
    return type(entry) == "table" and current < (tonumber(entry.untilMs) or 0)
end

local function ambientCadenceBlocks(item, current)
    return item.priority <= S.lastAmbientPriority
        and S.lastAmbientAt > 0
        and current < S.lastAmbientAt + item.ambientCadenceMs
end

local function resolveLaneAndIDs(spec, context)
    local rawLane = clean(spec.lane, nil)
    if rawLane then rawLane = string.lower(rawLane) end
    local ctx = type(spec.context) == "table" and spec.context or context
    local rawSceneID = clean(spec.sceneID or (ctx and ctx.sceneID) or nil, nil)
    local rawThreadID = clean(spec.threadID or (ctx and ctx.threadID) or nil, nil)
    if rawLane == Client.LANE_SCENE or (rawLane ~= Client.LANE_BEAT and rawSceneID ~= nil) then
        return Client.LANE_SCENE, rawSceneID or rawThreadID, nil
    end
    if rawLane == Client.LANE_BEAT or rawThreadID ~= nil then
        return Client.LANE_BEAT, nil, rawThreadID
    end
    return rawLane or Client.LANE_AMBIENT, nil, nil
end

function I.normalize(spec)
    if type(spec) ~= "table" then return nil, "invalid_spec" end
    local eventID = clean(spec.eventID or spec.id, nil)
    local speakerID = clean(spec.speakerID or spec.npcID, nil)
    if not eventID or not speakerID then return nil, "identity_required" end
    local current = now()
    S.sequence = S.sequence + 1
    local basePriority = basePriorityFor(spec)
    local priority = priorityFor(spec, basePriority)
    local cooldowns = type(spec.cooldowns) == "table" and spec.cooldowns or {}
    local context = copyMap(spec.context)
    local voiceBinding = spec.voiceBinding or spec.voice_binding
    if type(voiceBinding) == "table" then context.voiceBinding = copyMap(voiceBinding) end
    context.npcType = context.npcType or spec.npcType
    context.socialRole = context.socialRole or spec.socialRole
    context.relationshipState = context.relationshipState or spec.relationshipState
    context.relationshipTier = context.relationshipTier or spec.relationshipTier
    local lane, sceneID, threadID = resolveLaneAndIDs(spec, context)
    local presentationState = copyMap(spec.presentationState)
    local source = copyMap(spec.source)
    local urgent = spec.urgent == true
        or (type(spec.context) == "table" and spec.context.urgent == true)
        or source.urgent == true or presentationState.urgent == true
    local explicitFloor = numeric(spec.sceneFloor
        or (type(spec.context) == "table" and spec.context.sceneFloor), nil)
    local sceneFloor = lane == Client.LANE_SCENE
        and math.max(priority, math.min(Client.CRITICAL_PRIORITY,
            explicitFloor or Client.SCENE_PRIORITY_FLOOR))
        or nil
    local item = {
        eventID = eventID, flavorID = clean(spec.flavorID, nil),
        family = clean(spec.family, "ambient"), lane = lane,
        sceneID = sceneID, threadID = threadID,
        speakerID = speakerID, speakerName = clean(spec.speakerName, speakerID),
        speakerKind = clean(spec.speakerKind, "npc"),
        playerUUID = clean(spec.playerUUID, nil), context = context,
        text = boundedText(spec.text), seed = spec.seed or eventID,
        basePriority = basePriority, priority = priority,
        urgent = urgent, sceneFloor = sceneFloor, weight = numeric(spec.weight, 0),
        mergeKey = clean(spec.mergeKey, nil),
        mergeWindowMs = numeric(cooldowns.mergeWindowMs or spec.mergeWindowMs, Client.DEFAULT_MERGE_WINDOW_MS),
        familyCooldownMs = numeric(cooldowns.familyMs or spec.familyCooldownMs, Client.DEFAULT_FAMILY_COOLDOWN_MS),
        speakerCooldownMs = numeric(cooldowns.speakerMs or spec.speakerCooldownMs, Client.DEFAULT_SPEAKER_COOLDOWN_MS),
        ambientCadenceMs = scaleAmbientCadence(numeric(cooldowns.ambientMs or spec.ambientCadenceMs, Client.DEFAULT_AMBIENT_CADENCE_MS)),
        holdMs = spec.holdMs ~= nil and numeric(spec.holdMs, nil) or nil,
        respectShortHold = spec.respectShortHold == true,
        interrupt = spec.interrupt == true or presentationState.interrupt == true,
        conversationID = clean(spec.conversationID, nil),
        ttlMs = numeric(spec.ttlMs, Client.DEFAULT_TTL_MS),
        threadTTLMs = spec.threadTTLMs ~= nil and numeric(spec.threadTTLMs, nil)
            or (spec.threadTtlMs ~= nil and numeric(spec.threadTtlMs, nil) or nil),
        sceneTTLMs = spec.sceneTTLMs ~= nil and numeric(spec.sceneTTLMs, nil)
            or (spec.sceneTtlMs ~= nil and numeric(spec.sceneTtlMs, nil) or nil),
        llmEligible = spec.llmEligible == true,
        memoryEligible = spec.memoryEligible == true,
        llmGraceMs = numeric(spec.llmGraceMs, Client.DEFAULT_LLM_GRACE_MS),
        presentationState = presentationState, source = source,
        createdAt = current, expiresAt = current + numeric(spec.ttlMs, Client.DEFAULT_TTL_MS),
        sequence = S.sequence, mergedCount = 1,
    }
    if item.text == "" and not item.flavorID then return nil, "content_required" end
    return item
end

local function suppressionReason(item, current)
    if item.priority >= Client.CRITICAL_PRIORITY or item.urgent == true then return nil end
    local isServerSemantic = type(item.source) == "table" and item.source.kind == "semantic_speech"
    if isServerSemantic then
        if S.ambientEnabled == false and (tonumber(item.priority) or 0) < 60 and item.lane ~= Client.LANE_SCENE then
            return "ambient_silenced"
        end
        return nil
    end
    if item.lane == Client.LANE_SCENE then
        if sameActiveScene(item, current) then return nil end
        if cooldownActive(S.recentSceneFamily, item.family, current) then return "family_cooldown" end
        if cooldownActive(S.recentSceneSpeaker, item.speakerID, current) then return "speaker_cooldown" end
        return nil
    end
    if sameActiveThread(item, current) then return nil end
    if S.ambientEnabled == false and (tonumber(item.priority) or 0) < 60 then return "ambient_silenced" end
    if cooldownActive(S.recentFamily, item.family, current) then return "family_cooldown" end
    if cooldownActive(S.recentSpeaker, item.speakerID, current) then return "speaker_cooldown" end
    if ambientCadenceBlocks(item, current) then return "ambient_cadence" end
    return nil
end

local function shouldAdmit(item, current)
    if S.delivered[item.eventID] then return false, "duplicate_delivered" end
    if S.byEventID[item.eventID] then return false, "duplicate_queued" end
    local merged = findMerge(item)
    if merged then return true, "merge", merged end
    local suppressed = suppressionReason(item, current)
    if suppressed then return false, suppressed end
    return true, "accepted"
end

function I.discardSuppressed(current)
    local index = 1
    while index <= #S.queue do
        local item = S.queue[index]
        local dropReason = suppressionReason(item, current)
        if dropReason ~= nil then
            cancelLLM(item)
            I.removeAt(index)
            log("discarded", "event=" .. tostring(item.eventID) .. " reason=" .. tostring(dropReason))
            if S.telemetryObserver ~= nil then
                S.telemetryObserver("discard_suppressed", {
                    eventID = item.eventID, family = item.family, speakerID = item.speakerID,
                    lane = item.lane, priority = item.priority, reason = dropReason,
                })
            end
        else
            index = index + 1
        end
    end
end

local function enforceSpeakerQueueCap(item)
    if item.interrupt then return end
    local count, lowestSpeakerIdx, lowestSpeakerItem = 0, nil, nil
    for i = 1, #S.queue do
        local q = S.queue[i]
        if q.speakerID == item.speakerID and not q.interrupt then
            count = count + 1
            if q.lane == item.lane and q.family == item.family and score(q) <= score(item) then
                I.removeAt(i)
                return
            end
            if not (q.lane == Client.LANE_SCENE and item.lane ~= Client.LANE_SCENE and not item.urgent)
                and (not lowestSpeakerItem or score(q) < score(lowestSpeakerItem))
            then
                lowestSpeakerItem = q
                lowestSpeakerIdx = i
            end
        end
    end
    if count >= Client.MAX_QUEUE_PER_SPEAKER and lowestSpeakerIdx then
        I.removeAt(lowestSpeakerIdx)
    end
end

function I.enqueueInternal(item)
    local current = now()
    I.purge(current)
    local admitted, reason, merged = shouldAdmit(item, current)
    if not admitted then
        log("discarded", "event=" .. item.eventID .. " reason=" .. reason)
        if S.telemetryObserver ~= nil then
            S.telemetryObserver("enqueue_drop", {
                eventID = item.eventID, family = item.family, speakerID = item.speakerID,
                lane = item.lane, priority = item.priority, reason = reason,
            })
        end
        return false, reason
    end
    if reason == "merge" then
        merged.mergedCount = merged.mergedCount + 1
        merged.context = item.context
        merged.createdAt = item.createdAt
        merged.expiresAt = math.max(merged.expiresAt, item.expiresAt)
        merged.weight = math.max(merged.weight, item.weight)
        return true, "merged"
    end
    enforceSpeakerQueueCap(item)
    if #S.queue >= Client.MAX_QUEUE then
        local index, lowest = lowestIndex()
        if not lowest or score(lowest) >= score(item) then return false, "queue_full" end
        I.removeAt(index)
        log("evicted", "event=" .. tostring(lowest.eventID))
    end
    S.queue[#S.queue + 1] = item
    S.byEventID[item.eventID] = item
    log("queued", "event=" .. item.eventID .. " priority=" .. tostring(item.priority) .. " family=" .. item.family)
    return true, "accepted"
end
