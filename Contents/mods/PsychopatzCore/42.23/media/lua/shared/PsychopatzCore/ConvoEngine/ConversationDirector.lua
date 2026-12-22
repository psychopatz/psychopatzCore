-- ConvoEngine: hand-written
-- Shared conversation pacing, topic saturation, and StoryMoments director owned by PsychopatzCore.
-- Used by both ProjectHoomans and DynamicTrading to prevent chatter spam and anchor
-- grounded emergent conversations to real world/combat/trade events.
-- Kahlua2 / Lua 5.1 safe.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Director = PsychopatzCore.ConvoEngine.ConversationDirector or {}
PsychopatzCore.ConvoEngine.ConversationDirector = Director

Director.VERSION = 2
Director.MAX_STORY_MOMENTS = 24
Director.MAX_SATURATION_KEYS = 256
Director.DEFAULT_SATURATION_MS = 30000

Director._saturatedUntil = Director._saturatedUntil or {}
Director._saturatedOrder = Director._saturatedOrder or {}
Director._storyMoments = Director._storyMoments or {}
Director._storyMomentOrder = Director._storyMomentOrder or {}

local function boundedInsert(map, order, key, value, maxSize)
    if map[key] == nil then
        order[#order + 1] = key
        while #order > maxSize do
            local oldest = table.remove(order, 1)
            if oldest ~= nil then map[oldest] = nil end
        end
    end
    map[key] = value
end

function Director.RecordStoryMoment(scopeKey, moment, now)
    scopeKey = tostring(scopeKey or "world:nearby")
    if type(moment) ~= "table" or tostring(moment.topic or "") == "" then return false end
    now = tonumber(now) or 0
    local ttl = tonumber(moment.ttlMs) or 180000
    boundedInsert(Director._storyMoments, Director._storyMomentOrder, scopeKey, {
        kind = tostring(moment.kind or "WORLD_EVENT"),
        topic = tostring(moment.topic),
        label = moment.label and tostring(moment.label) or nil,
        actorID = moment.actorID and tostring(moment.actorID) or nil,
        salience = tonumber(moment.salience) or 50,
        recordedAt = now,
        expiresAt = now + ttl,
        meta = type(moment.meta) == "table" and moment.meta or nil,
    }, Director.MAX_STORY_MOMENTS)
    return true
end

function Director.GetRecentStoryMoment(scopeKey, now)
    scopeKey = tostring(scopeKey or "world:nearby")
    now = tonumber(now) or 0
    local m = Director._storyMoments[scopeKey]
    if not m then return nil end
    if now > 0 and m.expiresAt and now > m.expiresAt then
        Director._storyMoments[scopeKey] = nil
        return nil
    end
    return m
end

function Director.IsSaturated(scopeKey, topic, now)
    local key = tostring(scopeKey or "global") .. "|" .. tostring(topic or "")
    local untilAt = tonumber(Director._saturatedUntil[key]) or 0
    now = tonumber(now) or 0
    if now < untilAt then
        return true, untilAt - now
    end
    return false, 0
end

function Director.MarkSpoken(scopeKey, topic, now, windowMs)
    local key = tostring(scopeKey or "global") .. "|" .. tostring(topic or "")
    now = tonumber(now) or 0
    local win = math.max(1000, tonumber(windowMs) or Director.DEFAULT_SATURATION_MS)
    boundedInsert(Director._saturatedUntil, Director._saturatedOrder, key, now + win, Director.MAX_SATURATION_KEYS)
    return true
end

function Director.EvaluateCandidate(spec)
    spec = type(spec) == "table" and spec or {}
    local now = tonumber(spec.now) or 0
    local sat, remMs = Director.IsSaturated(spec.scopeKey, spec.topic, now)
    if sat then return false, "saturated", remMs end
    local salience = tonumber(spec.salience) or 50
    local urgency = tonumber(spec.urgency) or 40
    local threshold = tonumber(spec.silenceThreshold) or 45
    local score = (salience * 0.55) + (urgency * 0.45)
    if score < threshold then
        return false, "below_threshold", score
    end
    if spec.markOnAdmit ~= false then
        Director.MarkSpoken(spec.scopeKey, spec.topic, now, spec.saturationWindowMs)
    end
    return true, "admitted", score
end

function Director.ResetForTests()
    Director._saturatedUntil = {}
    Director._saturatedOrder = {}
    Director._storyMoments = {}
    Director._storyMomentOrder = {}
end

return Director
