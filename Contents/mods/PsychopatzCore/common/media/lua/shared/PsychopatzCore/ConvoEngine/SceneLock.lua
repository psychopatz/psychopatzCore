-- ConvoEngine: hand-written
-- Reusable O(1) Scene Speech Lock shared across PsychopatzCore, ProjectHoomans,
-- DynamicTrading, and future mods (Kahlua2-safe Lua 5.1).
--
-- Prevents unrelated ambient, looting, work, or observation beats (`lane="beat"`)
-- from overwriting active specialized scenes (`lane="scene"`, e.g. looter hold-ups,
-- surrender mercy, helicopter reactions, trader haggles, checkpoints).

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local SceneLock = PsychopatzCore.ConvoEngine.SceneLock or {}
PsychopatzCore.ConvoEngine.SceneLock = SceneLock

SceneLock.VERSION = 1
SceneLock.ByKey = SceneLock.ByKey or {}
SceneLock.ByActor = SceneLock.ByActor or {}

local function cleanText(value)
    if value == nil then return nil end
    local s = tostring(value)
    if s == "" then return nil end
    return s
end

local function pruneExpired(actorId, now)
    local lock = SceneLock.ByActor[actorId]
    if type(lock) ~= "table" then return nil end
    local exp = tonumber(lock.expiresAtMs) or 0
    if exp > 0 and now >= exp then
        SceneLock.Release(lock.sceneKey)
        return nil
    end
    return lock
end

function SceneLock.Acquire(sceneKey, actorIds, opts)
    local key = cleanText(sceneKey)
    if not key or type(actorIds) ~= "table" then return false end
    opts = type(opts) == "table" and opts or {}
    local now = tonumber(opts.now) or 0
    local ttlMs = math.max(1000, tonumber(opts.ttlMs) or 15000)
    local expiresAtMs = tonumber(opts.expiresAtMs) or (now + ttlMs)

    if SceneLock.ByKey[key] then
        SceneLock.Release(key)
    end

    local lock = {
        sceneKey = key,
        ownerFamily = cleanText(opts.ownerFamily),
        ownerTopic = cleanText(opts.ownerTopic),
        minPriority = tonumber(opts.minPriority) or 95,
        acquiredAtMs = now,
        expiresAtMs = expiresAtMs,
        actorIds = {},
    }
    for i = 1, #actorIds do
        local id = cleanText(actorIds[i])
        if id then
            lock.actorIds[#lock.actorIds + 1] = id
            SceneLock.ByActor[id] = lock
        end
    end
    if #lock.actorIds == 0 then return false end
    SceneLock.ByKey[key] = lock
    return true
end

function SceneLock.Release(sceneKey)
    local key = cleanText(sceneKey)
    if not key then return false end
    local lock = SceneLock.ByKey[key]
    if type(lock) ~= "table" then return false end
    for i = 1, #(lock.actorIds or {}) do
        local id = lock.actorIds[i]
        if SceneLock.ByActor[id] == lock then
            SceneLock.ByActor[id] = nil
        end
    end
    SceneLock.ByKey[key] = nil
    return true
end

function SceneLock.Get(actorId, now)
    local id = cleanText(actorId)
    if not id then return nil end
    return pruneExpired(id, tonumber(now) or 0)
end

function SceneLock.AllowsDelivery(actorId, opts, now)
    local id = cleanText(actorId)
    if not id then return true, nil end
    local activeLock = pruneExpired(id, tonumber(now) or 0)
    if not activeLock then return true, nil end
    opts = type(opts) == "table" and opts or {}
    local fam = cleanText(opts.family)
    local ev = cleanText(opts.eventType)
    local topic = cleanText(opts.topic)
    local domain = cleanText(opts.domain)
    local pri = tonumber(opts.priority) or 0

    local sameOwner = (opts.sceneKey ~= nil and tostring(opts.sceneKey) == activeLock.sceneKey)
        or (activeLock.ownerFamily ~= nil and (fam == activeLock.ownerFamily or ev == activeLock.ownerFamily))
        or (activeLock.ownerTopic ~= nil and (topic == activeLock.ownerTopic or domain == activeLock.ownerTopic))
    local urgentOverride = pri >= (tonumber(activeLock.minPriority) or 95)
    if sameOwner or urgentOverride then
        return true, activeLock
    end
    return false, activeLock
end

function SceneLock.Reset()
    SceneLock.ByKey = {}
    SceneLock.ByActor = {}
end

return SceneLock
