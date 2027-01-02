-- Single Core-owned NPC Daily Lifecycle Authority (stateless O(1), 0 bytes persisted).
-- Schedule windows, pseudo-needs, quirks, and caution-weighted watch assignment live
-- in PsychopatzActorDailyLifecycle_Schedule.lua so every module stays <= 350 LOC.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next(), zero OnTick loops).

local Clock = require "PsychopatzCore/Runtime/PC_WorldClock"
local Stat = require "PsychopatzCore/Actors/PsychopatzDeterministicStat"
local Personality = require "PsychopatzCore/Actors/PsychopatzActorPersonality"
local ScheduleSlice = require "PsychopatzCore/Actors/PsychopatzActorDailyLifecycle_Schedule"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Actors = PsychopatzCore.Actors or {}

local Daily = PsychopatzCore.ActorDailyLifecycle or {}
PsychopatzCore.ActorDailyLifecycle = Daily
PsychopatzCore.Actors.DailyLifecycle = Daily

Daily.VERSION = 1
Daily.SCHEDULE_WINDOW_HOURS = 0.75
Daily.NIGHT_MIN_REMAINING_HOURS = 1
Daily.SLEEP_WAKE_OFFSET_MINUTES = 25
Daily.NON_COLONIST_MAX_NEED = 0.88
Daily.OFF_SCREEN_FORAGE_CYCLE_H = 18

Daily.EAT_SLOTS = {
    { id = "breakfast", hour = 8.0, offsetMinutes = 35 },
    { id = "lunch", hour = 13.0, offsetMinutes = 35 },
    { id = "dinner", hour = 18.5, offsetMinutes = 35 },
}

Daily.DRINK_SLOTS = {
    { id = "morning", hour = 10.0, offsetMinutes = 50 },
    { id = "afternoon", hour = 15.0, offsetMinutes = 50 },
    { id = "evening", hour = 20.5, offsetMinutes = 50 },
}

ScheduleSlice.Attach(Daily)
local normLower = Daily._normLower
local extractSeed = Daily._extractSeed

local function buildSnapshot(activity, posture, schedule, needs, preferWarmHands, canSit, onWatch, propHint, facialActivity, quirks, hourBucket)
    return {
        activity = activity,
        posture = posture,
        schedule = schedule,
        needs = needs,
        preferWarmHands = preferWarmHands == true,
        canSit = canSit == true,
        onWatch = onWatch == true,
        propHint = propHint,
        facialActivity = facialActivity,
        quirks = quirks,
        hourBucket = hourBucket,
    }
end

function Daily.Resolve(actor, ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local snap = Clock.Snapshot()
    local worldAgeHours = tonumber(ctx.worldAgeHours)
    if worldAgeHours == nil then worldAgeHours = snap.worldAgeHours end
    local timeOfDay = tonumber(ctx.timeOfDay)
    if timeOfDay == nil then
        timeOfDay = (snap.available == true) and snap.timeOfDay or (worldAgeHours % 24)
    end
    local hourBucket = math.floor(worldAgeHours)
    local seed = extractSeed(actor)
    local quirks = Daily.ExtractQuirks(actor, ctx)
    local prof = Personality.Resolve(actor, { mood = ctx.mood })
    local axes = prof and prof.axes or {}

    local needs = type(ctx.needs) == "table" and {
        hunger = tonumber(ctx.needs.hunger) or 0,
        thirst = tonumber(ctx.needs.thirst) or 0,
        fatigue = tonumber(ctx.needs.fatigue) or 0,
    } or Daily.GetPseudoNeeds(actor, worldAgeHours, ctx.persistedHorizons)

    local env = type(ctx.env) == "table" and ctx.env or {}
    local indoors = env.indoors == true or ctx.indoors == true
    local isRaining = (not indoors) and (
        env.raining == true or env.storming == true or env.blizzard == true
        or ctx.raining == true or (tonumber(env.rainIntensity) or 0) >= 0.15
    )
    local tempC = tonumber(env.temperatureC)
    local isCold = (not indoors) and (
        env.cold == true or env.freezing == true or env.snowing == true
        or ctx.cold == true or (tempC ~= nil and tempC <= 8)
    )
    local band = Clock.GetTimeBand(timeOfDay)
    local isNightOrDusk = (band == "dusk" or band == "night" or Clock.IsNightCampHour(timeOfDay))
    local preferWarmHands = (not indoors) and (isCold or isNightOrDusk) and (not isRaining)

    local travelState = normLower(tostring(ctx.travelState or "parked"))
    local departureStage = normLower(tostring(ctx.departureStage or ""))
    local alertActive = ctx.alertActive == true
    local onWatch, isGuard = Daily.ResolveWatchAssignment(actor, {
        worldAgeHours = worldAgeHours,
        groupMembers = ctx.groupMembers,
        role = ctx.internalRole or ctx.role,
    })

    if alertActive then
        return buildSnapshot("alert", "standing", nil, needs, false, false, isGuard, nil, nil, quirks, hourBucket)
    end

    if travelState == "en_route" or departureStage == "packing_up" or departureStage == "rolling_out" then
        local act = (departureStage == "packing_up" or departureStage == "rolling_out")
            and "packing_up" or "traveling"
        return buildSnapshot(act, "standing", nil, needs, false, false, isGuard, nil, nil, quirks, hourBucket)
    end

    local canSit = (not isRaining) and (not onWatch) and (ctx.allowSit ~= false)
    local schedule = Daily.GetScheduleWindow(seed, worldAgeHours, timeOfDay, {
        allowSleep = ctx.allowSleep == true,
        lastAttemptKey = ctx.lastAttemptKey,
    })

    if onWatch then
        if schedule and schedule.action == "drink" then
            return buildSnapshot("drinking", "standing", schedule, needs, preferWarmHands, false, true, "drink", "drink", quirks, hourBucket)
        end
        if quirks.smoker and not isRaining and Stat.HashUnit(seed .. ":watch_smoke:" .. tostring(hourBucket)) < 0.25 then
            return buildSnapshot("smoking", "standing", schedule, needs, preferWarmHands, false, true, "cigarette", "smoke", quirks, hourBucket)
        end
        return buildSnapshot("watch_standing", "standing", schedule, needs, preferWarmHands, false, true, nil, nil, quirks, hourBucket)
    end

    if schedule and schedule.action == "sleep" and ctx.allowSleep == true then
        return buildSnapshot("sitting_rest", "sleeping", schedule, needs, preferWarmHands, canSit, false, nil, nil, quirks, hourBucket)
    end
    if schedule and schedule.action == "eat" then
        return buildSnapshot("eating", canSit and "seated_ground" or "standing", schedule, needs, preferWarmHands, canSit, false, "food", "eat", quirks, hourBucket)
    end
    if schedule and schedule.action == "drink" then
        return buildSnapshot("drinking", canSit and "seated_ground" or "standing", schedule, needs, preferWarmHands, canSit, false, "drink", "drink", quirks, hourBucket)
    end

    -- Bounded utility scoring for parked downtime (seeded hourly for posture stability)
    local soc = tonumber(axes.sociability) or 50
    local u = Stat.HashUnit(seed .. ":downtime:" .. tostring(hourBucket))
    local smokeScore = (quirks.smoker and not isRaining) and (58 + u * 20) or 0
    local readScore = (quirks.bookworm and not isRaining and (indoors or not isNightOrDusk)) and (55 + u * 20) or 0
    local coffeeScore = (quirks.coffee_lover and band == "dawn") and (52 + u * 18) or 0
    local warmScore = (preferWarmHands and canSit) and (54 + (needs.fatigue * 14) + u * 16) or 0
    local sitScore = canSit and (40 + (needs.fatigue * 22) + ((100 - soc) * 0.08) + u * 22) or 0
    local standScore = 36 + (soc * 0.14) + (isRaining and 35 or 0) + ((1 - u) * 20)

    local bestAct, bestScore = "idle_standing", standScore
    if sitScore > bestScore then bestAct, bestScore = "sitting_rest", sitScore end
    if warmScore > bestScore then bestAct, bestScore = "warming_hands", warmScore end
    if coffeeScore > bestScore then bestAct, bestScore = "drinking", coffeeScore end
    if readScore > bestScore then bestAct, bestScore = "reading", readScore end
    if smokeScore > bestScore then bestAct, bestScore = "smoking", smokeScore end

    local posture, propHint, facialActivity = "standing", nil, nil
    if bestAct == "sitting_rest" or bestAct == "warming_hands" then
        posture = "seated_ground"
    elseif bestAct == "smoking" then
        propHint, facialActivity = "cigarette", "smoke"
    elseif bestAct == "reading" then
        propHint = "book"
    elseif bestAct == "drinking" then
        propHint, facialActivity = "drink", "drink"
    end

    return buildSnapshot(bestAct, posture, schedule, needs, preferWarmHands, canSit, false, propHint, facialActivity, quirks, hourBucket)
end

return Daily
