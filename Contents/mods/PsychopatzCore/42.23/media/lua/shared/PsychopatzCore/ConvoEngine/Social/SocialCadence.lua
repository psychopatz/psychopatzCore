-- RAM-only rolling rapid-session cadence & spam-escalation primitive.
-- Tracks repeated social affection acts per (actorA, actorB, category) within
-- a rolling WorldAgeHours window (0 bytes persisted, bounded LRU ring).
-- Escalation stages: genuine -> amused -> weirded_out -> annoyed, modulated by
-- 7-axis personality, ConvoAtmosphere strain, and crisis/reunion resets.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next(), zero OnTick).

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Cadence = PsychopatzCore.ConvoEngine.SocialCadence or {}
PsychopatzCore.ConvoEngine.SocialCadence = Cadence

Cadence.VERSION = 1
Cadence.MAX_PAIRS = 256
Cadence.DEFAULT_WINDOW_HOURS = 2.0
Cadence.DEFAULT_BASE_TOLERANCE = 2
Cadence.REUNION_HOURS = 12.0

Cadence._buckets = Cadence._buckets or {}
Cadence._lruOrder = Cadence._lruOrder or {}

local function normLower(v)
    if type(v) ~= "string" then return "" end
    local s = string.lower(v)
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    return s
end

local function currentWorldAgeHours(explicitHours)
    local h = tonumber(explicitHours)
    if h ~= nil and h == h then return math.max(0, h) end
    local signals = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if signals and type(signals.GetWorldAgeHours) == "function" then
        return math.max(0, tonumber(signals.GetWorldAgeHours()) or 0)
    end
    local gt = getGameTime and getGameTime() or nil
    if gt and type(gt.getWorldAgeHours) == "function" then
        return math.max(0, tonumber(gt:getWorldAgeHours()) or 0)
    end
    return 0
end

function Cadence.PairKey(actorA, actorB)
    local a = tostring(actorA or "unknown_a")
    local b = tostring(actorB or "unknown_b")
    if a <= b then
        return a .. "::" .. b
    end
    return b .. "::" .. a
end

local function bucketKey(actorA, actorB, category)
    return Cadence.PairKey(actorA, actorB) .. ":" .. normLower(category or "affection")
end

local function touchLRU(key)
    local order = Cadence._lruOrder
    for i = 1, #order do
        if order[i] == key then
            table.remove(order, i)
            break
        end
    end
    order[#order + 1] = key
    while #order > Cadence.MAX_PAIRS do
        local evict = table.remove(order, 1)
        if evict then
            Cadence._buckets[evict] = nil
        end
    end
end

local function pruneBucket(bucket, nowHours, windowHours)
    if type(bucket) ~= "table" or type(bucket.times) ~= "table" then return 0 end
    local times = bucket.times
    local cutoff = nowHours - windowHours
    local writeIdx = 1
    for i = 1, #times do
        local t = times[i]
        if t >= cutoff and t <= nowHours + 0.001 then
            times[writeIdx] = t
            writeIdx = writeIdx + 1
        end
    end
    for i = writeIdx, #times do
        times[i] = nil
    end
    return writeIdx - 1
end

function Cadence.ComputeTolerance(ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local tol = tonumber(ctx.baseTolerance) or Cadence.DEFAULT_BASE_TOLERANCE

    local bondClass = normLower(ctx.bondClass or "")
    local bondKind = normLower(ctx.bondKind or "")
    local axes = type(ctx.personality) == "table" and ctx.personality
        or (type(ctx.axes) == "table" and ctx.axes or nil)
    if not axes and type(ctx.actor) == "table" then
        local persMod = PsychopatzCore and PsychopatzCore.ActorPersonality or nil
        if persMod and type(persMod.Resolve) == "function" then
            local prof = persMod.Resolve(ctx.actor, ctx)
            axes = prof and prof.axes or nil
        end
    end

    local soc = axes and tonumber(axes.sociability) or tonumber(ctx.sociability) or 50
    local cmp = axes and tonumber(axes.compassion) or tonumber(ctx.compassion) or 50

    if bondClass == "lover" or bondKind == "spouse" or soc >= 68 or cmp >= 68 then
        tol = tol + 1
    end

    local strained = ctx.raining == true
        or ctx.snowing == true
        or ctx.freezing == true
        or ctx.cold == true
        or ctx.injured == true
        or ctx.exhausted == true
        or ctx.panicked == true
        or normLower(ctx.romanceStyle or "") == "reserved"
        or soc <= 35

    if strained then
        tol = tol - 1
    end

    if tol < 1 then tol = 1 end
    if tol > 4 then tol = 4 end
    return tol
end

local function detectNaturalReset(ctx, actorA, actorB, nowHours)
    if type(ctx) ~= "table" then return nil end
    if ctx.postCombat == true or (tonumber(ctx.inCombatAgoSec) ~= nil and tonumber(ctx.inCombatAgoSec) <= 30) then
        return "post_combat"
    end
    if ctx.mutualMedicalAid == true then
        return "medical_aid"
    end
    if ctx.griefEvent == true or ctx.grieving == true then
        return "grief"
    end
    local reunionHours = tonumber(ctx.reunionHours)
    if reunionHours == nil and ctx.checkRepeatHistory == true then
        local rh = PsychopatzCore and PsychopatzCore.Conversation
            and PsychopatzCore.Conversation.RepeatHistory or nil
        if rh and type(rh.GetLastVisitGapHours) == "function" then
            local charKey = ctx.characterUUID or ctx.playerKey or actorA
            local npcKey = ctx.npcID or ctx.actorID or actorB
            reunionHours = tonumber(rh.GetLastVisitGapHours(charKey, npcKey, nowHours))
        end
    end
    if reunionHours ~= nil and reunionHours >= Cadence.REUNION_HOURS then
        return "reunion"
    end
    return nil
end

function Cadence.ResetForContext(actorA, actorB, reason, category)
    local prefix = Cadence.PairKey(actorA, actorB) .. ":"
    if type(category) == "string" and category ~= "" then
        local key = prefix .. normLower(category)
        if Cadence._buckets[key] then
            Cadence._buckets[key].times = {}
            Cadence._buckets[key].lastResetReason = tostring(reason or "context")
            return true
        end
        return false
    end
    local cleared = false
    for k, b in pairs(Cadence._buckets) do
        if string.sub(k, 1, #prefix) == prefix then
            b.times = {}
            b.lastResetReason = tostring(reason or "context")
            cleared = true
        end
    end
    return cleared
end

function Cadence.Evaluate(actorA, actorB, category, ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local nowHours = currentWorldAgeHours(ctx.worldAgeHours)
    local windowHours = tonumber(ctx.windowHours) or Cadence.DEFAULT_WINDOW_HOURS
    local key = bucketKey(actorA, actorB, category)
    local bucket = Cadence._buckets[key]

    local resetReason = detectNaturalReset(ctx, actorA, actorB, nowHours)
    if resetReason and bucket then
        bucket.times = {}
        bucket.lastResetReason = resetReason
    end

    local count = bucket and pruneBucket(bucket, nowHours, windowHours) or 0
    local tol = Cadence.ComputeTolerance(ctx)

    local stage = "genuine"
    local allowStatGain = true
    local allowMemoryWrite = true
    local allowPhysical = true
    local allowLongVariant = true
    local approvalDelta = 0
    local moraleDelta = 0
    local patienceCost = 0
    local feeling = nil
    local feelingIntensity = nil
    local poolID = nil

    if count == 0 then
        stage = "genuine"
    elseif tol >= 2 and count <= (tol - 1) then
        stage = "amused"
        allowStatGain = false
        allowMemoryWrite = false
        allowPhysical = true
        allowLongVariant = false
        patienceCost = 1
        feeling = "happy"
        feelingIntensity = "mild"
        poolID = "social.affection.spam_amused"
    elseif count <= tol then
        stage = "weirded_out"
        allowStatGain = false
        allowMemoryWrite = false
        allowPhysical = false
        allowLongVariant = false
        patienceCost = 2
        feeling = "suspicious"
        feelingIntensity = "mild"
        poolID = "social.affection.spam_weirded"
    else
        stage = "annoyed"
        allowStatGain = false
        allowMemoryWrite = false
        allowPhysical = false
        allowLongVariant = false
        approvalDelta = -2
        moraleDelta = -1
        patienceCost = 3
        feeling = "annoyed"
        feelingIntensity = "moderate"
        poolID = "social.affection.spam_annoyed"
    end

    return {
        stage = stage,
        count = count,
        effectiveTolerance = tol,
        windowHours = windowHours,
        allowStatGain = allowStatGain,
        allowMemoryWrite = allowMemoryWrite,
        allowPhysical = allowPhysical,
        allowLongVariant = allowLongVariant,
        approvalDelta = approvalDelta,
        moraleDelta = moraleDelta,
        patienceCost = patienceCost,
        feeling = feeling,
        feelingIntensity = feelingIntensity,
        poolID = poolID,
        resetReason = resetReason,
    }
end

function Cadence.Record(actorA, actorB, category, worldAgeHours, windowHours)
    local nowHours = currentWorldAgeHours(worldAgeHours)
    local win = tonumber(windowHours) or Cadence.DEFAULT_WINDOW_HOURS
    local key = bucketKey(actorA, actorB, category)
    local bucket = Cadence._buckets[key]
    if not bucket then
        bucket = { times = {} }
        Cadence._buckets[key] = bucket
    end
    local count = pruneBucket(bucket, nowHours, win)
    bucket.times[count + 1] = nowHours
    touchLRU(key)
    return count + 1
end

function Cadence.GetCount(actorA, actorB, category, worldAgeHours, windowHours)
    local nowHours = currentWorldAgeHours(worldAgeHours)
    local win = tonumber(windowHours) or Cadence.DEFAULT_WINDOW_HOURS
    local key = bucketKey(actorA, actorB, category)
    local bucket = Cadence._buckets[key]
    if not bucket then return 0 end
    return pruneBucket(bucket, nowHours, win)
end

function Cadence.Reset()
    Cadence._buckets = {}
    Cadence._lruOrder = {}
end

-- Unmount & Lua reload cleanup (0 bytes persisted, zero cross-save leak).
do
    local okSM, StoreManager = pcall(require, "PsychopatzCore/Storage/PsychopatzStoreManager")
    if okSM and type(StoreManager) == "table"
        and type(StoreManager.registerUnmountCallback) == "function"
        and not Cadence._unmountRegistered
    then
        Cadence._unmountRegistered = true
        StoreManager.registerUnmountCallback("core.social_cadence", function()
            Cadence.Reset()
        end)
    end
end

if Events and Events.OnResetLua and type(Events.OnResetLua.Add) == "function"
    and not Cadence._resetLuaRegistered
then
    Cadence._resetLuaRegistered = true
    Events.OnResetLua.Add(Cadence.Reset)
end

return Cadence
