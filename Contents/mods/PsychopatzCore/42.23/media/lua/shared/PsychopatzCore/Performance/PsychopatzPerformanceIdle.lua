-- Unified context-aware idle animation selector for PsychopatzCore.
-- Shared by ProjectHoomans live standing NPCs (`PNC_AnimationScenes_Idle`) and
-- PsychopatzCore abstract `SquadStage` slots (`SquadStage_Lifecycle`).
-- Uses O(1) PC_RingCache per-actor anti-repeat LRU (cleared via ConvoRuntimeReset).
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next(), zero hot closures).

local RingCache = require "PsychopatzCore/Collections/PC_RingCache"
local Animations = require "PsychopatzCore/Performance/PsychopatzPerformanceAnimations"
require "PsychopatzCore/Definitions/Animations/CoreGestures"
require "PsychopatzCore/Definitions/Animations/CoreIdles"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Performance = rawget(PsychopatzCore, "Performance") or {}

local Performance = PsychopatzCore.Performance
local Idle = Performance.Idle or {}
Performance.Idle = Idle

Idle.VERSION = 1
Idle.MAX_ACTORS = 128
Idle.HISTORY_PER_ACTOR = 3

Idle._historyByActor = Idle._historyByActor or RingCache.NewMap(Idle.MAX_ACTORS)
Idle._pickSeq = tonumber(Idle._pickSeq) or 0

local function normLower(v)
    if type(v) ~= "string" then return "" end
    local s = string.lower(v)
    s = string.gsub(s, "^%s+", "")
    return (string.gsub(s, "%s+$", ""))
end

local function hashStr(str)
    local h = 5381
    for i = 1, #str do
        h = ((h * 33) + string.byte(str, i)) % 2147483647
    end
    return h
end

local function hasTag(entry, tag)
    local tags = entry and entry.tags or nil
    if type(tags) ~= "table" then return false end
    for i = 1, #tags do
        if tags[i] == tag then return true end
    end
    return false
end

local function actorHistoryList(actorKey, create)
    if actorKey == "" then return nil end
    local list = Idle._historyByActor:Get(actorKey)
    if not list and create == true then
        list = RingCache.NewList(Idle.HISTORY_PER_ACTOR)
        Idle._historyByActor:Put(actorKey, list)
    end
    return list
end

local function historyContains(list, animID)
    if not list then return false end
    local n = list:Len()
    for i = 1, n do
        if list:At(i) == animID then return true end
    end
    return false
end

local function matchesSurface(entry, ctx)
    local surface = normLower(tostring(ctx.surface or ""))
    local needPortrait = ctx.requirePortrait == true or surface == "portrait"
    local needLive = ctx.requireLive == true or surface == "live"
    if needPortrait then
        if type(entry.portrait) ~= "table" or type(entry.portrait.state) ~= "string" or entry.portrait.state == "" then
            return false
        end
    end
    if needLive then
        local live = entry.live
        if type(live) ~= "table" then return false end
        local hasBump = type(live.bump) == "string" and live.bump ~= ""
        local hasScene = type(live.sceneId) == "string" and live.sceneId ~= ""
        if not hasBump and not hasScene then return false end
    end
    return true
end

local function scoreCandidate(entry, ctx, hist)
    local w = math.max(0.1, tonumber(entry.weight) or 1.0)
    local posture = normLower(tostring(ctx.posture or "standing"))
    local activity = normLower(tostring(ctx.activity or ""))
    local moodFamily = normLower(tostring(ctx.moodFamily or "baseline"))
    local isCold = ctx.isCold == true and ctx.indoors ~= true
    local isRaining = ctx.isRaining == true and ctx.indoors ~= true
    local isNight = ctx.isNight == true

    if activity == "watch_standing" then
        if not hasTag(entry, "watch_ok") then return 0 end
    end

    if posture == "seated_ground" or posture == "seated_chair" or posture == "seated" then
        if not hasTag(entry, "seated") then return 0 end
        if activity == "warming_hands" and hasTag(entry, "warm_hands") then
            w = w * 2.6
        end
    else
        if hasTag(entry, "seated") then return 0 end
    end

    if isCold then
        if hasTag(entry, "cold") or hasTag(entry, "warm_hands") then w = w * 2.4 end
    elseif entry.id == "idle.shiver" or entry.id == "idle.sit_shiver" then
        return 0
    end

    if isRaining then
        if hasTag(entry, "rain_ok") then w = w * 1.9 else w = w * 0.65 end
    end

    if isNight and hasTag(entry, "tired") then
        w = w * 1.6
    end

    if moodFamily ~= "" and hasTag(entry, moodFamily) then
        w = w * 1.35
    end

    if hist then
        local last = hist:Last()
        if last == entry.id then
            w = w * 0.05
        elseif historyContains(hist, entry.id) then
            w = w * 0.25
        end
    end

    return w
end

function Idle.Reset()
    Idle._historyByActor:Clear()
    Idle._pickSeq = 0
    return true
end

function Idle.CountTrackedActors()
    return Idle._historyByActor:Count()
end

-- Selects a weighted, non-repeating idle animation entry for `actorID` given context:
-- `{ surface = "portrait"|"live", posture, activity, moodFamily, indoors, isRaining,
--    isCold, isNight, requirePortrait, requireLive, seed }`.
function Idle.PickNext(actorID, ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local actorKey = tostring(actorID or "")
    local posture = normLower(tostring(ctx.posture or "standing"))
    local poolID = (posture == "seated_ground" or posture == "seated_chair" or posture == "seated")
        and "idle.seated" or "idle.standing"

    local pool = Animations.GetPool(poolID)
    if type(pool) ~= "table" or #pool == 0 then return nil end

    local hist = actorHistoryList(actorKey, false)
    local candidates = {}
    local weights = {}
    local total = 0

    for i = 1, #pool do
        local entry = pool[i]
        if matchesSurface(entry, ctx) then
            local score = scoreCandidate(entry, ctx, hist)
            if score > 0 then
                candidates[#candidates + 1] = entry
                weights[#weights + 1] = score
                total = total + score
            end
        end
    end

    if #candidates == 0 then return nil end

    local chosen = candidates[1]
    if #candidates > 1 then
        local roll
        if ctx.seed ~= nil then
            roll = (hashStr(tostring(ctx.seed) .. "|" .. actorKey .. "|" .. poolID) % 10000) / 10000.0 * total
        elseif type(ZombRand) == "function" then
            roll = (ZombRand(10000) / 10000.0) * total
        else
            Idle._pickSeq = Idle._pickSeq + 1
            roll = ((Idle._pickSeq * 2654435761) % 10000) / 10000.0 * total
        end
        local acc = 0
        for i = 1, #candidates do
            acc = acc + weights[i]
            if roll <= acc then
                chosen = candidates[i]
                break
            end
        end
    end

    if chosen and actorKey ~= "" then
        local h = actorHistoryList(actorKey, true)
        if h then h:Push(chosen.id) end
    end
    return chosen
end

return Idle
