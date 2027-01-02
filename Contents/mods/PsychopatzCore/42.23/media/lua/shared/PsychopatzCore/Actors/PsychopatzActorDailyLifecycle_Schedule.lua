-- Schedule windows, O(1) pseudo-needs, quirk extraction, and caution-weighted
-- watch assignment for PsychopatzCore.Actors.DailyLifecycle (<= 240 LOC).
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next()).

local Clock = require "PsychopatzCore/Runtime/PC_WorldClock"
local Stat = require "PsychopatzCore/Actors/PsychopatzDeterministicStat"
local Personality = require "PsychopatzCore/Actors/PsychopatzActorPersonality"
local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local M = {}

local GUARD_ROLES = {
    guard = true,
    caravan_guard = true,
    sentry = true,
    soldier = true,
    security = true,
    watch = true,
    patrol = true,
}

local function normLower(v)
    if type(v) ~= "string" then return "" end
    local s = string.lower(v)
    s = string.gsub(s, "^%s+", "")
    return (string.gsub(s, "%s+$", ""))
end

local function extractSeed(actorOrSeed)
    if type(actorOrSeed) == "table" then
        local ident = type(actorOrSeed.identity) == "table" and actorOrSeed.identity or nil
        return tostring(
            actorOrSeed.identitySeed
            or (ident and (ident.identitySeed or ident.seed))
            or actorOrSeed.actorID
            or actorOrSeed.actorId
            or actorOrSeed.id
            or actorOrSeed.name
            or "actor"
        )
    end
    local s = tostring(actorOrSeed or "")
    return s ~= "" and s or "actor"
end

local function extractActorID(actor)
    if type(actor) ~= "table" then return tostring(actor or "") end
    return tostring(actor.actorID or actor.actorId or actor.id or extractSeed(actor))
end

local function extractRole(actor, ctx)
    local raw = (type(ctx) == "table" and (ctx.internalRole or ctx.role))
        or (type(actor) == "table" and (actor.internalRole or actor.role or actor.roleID))
        or ""
    return normLower(tostring(raw))
end

local function ingestQuirkToken(out, raw)
    local low = normLower(tostring(raw or ""))
    if low == "" or low == "none" then return end
    if low == "smoker" then out.smoker = true
    elseif low == "bookworm" or low == "reader" then out.bookworm = true
    elseif low == "coffee_lover" or low == "coffee" then out.coffee_lover = true
    elseif low == "teetotaler" then out.teetotaler = true end
end

local function ingestTraitList(out, list)
    if type(list) ~= "table" then return end
    for k, v in pairs(list) do
        if type(k) == "number" then
            ingestQuirkToken(out, type(v) == "table" and v.id or v)
        elseif v == true then
            ingestQuirkToken(out, k)
        elseif type(v) == "table" and v.id then
            ingestQuirkToken(out, v.id)
        end
    end
end

local function isGuardCandidate(member, totalMembers)
    if type(member) ~= "table" then return false end
    local r = normLower(tostring(member.internalRole or member.role or ""))
    if GUARD_ROLES[r] == true then return true end
    if r == "merchant" or r == "trader" or member.isLeader == true then return false end
    return totalMembers >= 2 and r == ""
end

local function compareWatchScoreDesc(a, b)
    if math.abs(a.score - b.score) > 1e-6 then return a.score > b.score end
    return a.id < b.id
end

function M.Attach(Daily)
    Daily._normLower = normLower
    Daily._extractSeed = extractSeed

    function Daily.SeededRange(actorOrSeed, salt, low, high)
        local lo = tonumber(low) or 0
        local hi = tonumber(high) or lo
        if hi <= lo then return lo end
        local u = Stat.HashUnit(extractSeed(actorOrSeed) .. ":" .. tostring(salt or ""))
        return lo + math.floor(u * (hi - lo + 1))
    end

    function Daily.GetScheduleWindow(actorOrSeed, worldAgeHours, timeOfDayOverride, opts)
        opts = type(opts) == "table" and opts or {}
        local snap = (worldAgeHours == nil or timeOfDayOverride == nil) and Clock.Snapshot() or nil
        local hours = tonumber(worldAgeHours)
        if hours == nil then hours = snap and snap.worldAgeHours or 0 end
        local tod = tonumber(timeOfDayOverride)
        if tod == nil then
            tod = (snap and snap.available == true) and snap.timeOfDay or (hours % 24)
        end
        local day = math.floor(hours / 24)
        local lastKey = opts.lastAttemptKey
        local winHours = tonumber(opts.windowHours) or Daily.SCHEDULE_WINDOW_HOURS
        local rangeFn = type(opts.rangeFn) == "function" and opts.rangeFn or nil
        local function pickRange(salt, low, high)
            if rangeFn then
                local v = tonumber(rangeFn(actorOrSeed, salt, low, high))
                if v ~= nil then return v end
            end
            return Daily.SeededRange(actorOrSeed, salt, low, high)
        end

        if opts.allowSleep ~= false and Clock.IsNightCampHour(tod) then
            local remaining = Clock.NightRemainingHours(tod)
            if remaining > (tonumber(opts.nightMinRemainingHours) or Daily.NIGHT_MIN_REMAINING_HOURS) then
                local cycleKey, nightEnd = Clock.NightCycleKey(hours, tod)
                local sleepKey = "sleep:" .. tostring(cycleKey)
                if lastKey ~= sleepKey then
                    local wakeMins = math.abs(tonumber(opts.sleepWakeOffsetMinutes) or Daily.SLEEP_WAKE_OFFSET_MINUTES)
                    local wakeOff = pickRange(
                        "roam_ambient:sleep_wake:" .. tostring(cycleKey),
                        -wakeMins,
                        wakeMins
                    ) / 60
                    return {
                        action = "sleep", slotId = "night", key = sleepKey,
                        wakeAt = nightEnd + wakeOff, timeOfDay = tod,
                    }
                end
            end
        end

        local eatSlots = type(opts.eatSlots) == "table" and opts.eatSlots or Daily.EAT_SLOTS
        for i = 1, #eatSlots do
            local slot = eatSlots[i]
            local mins = math.abs(tonumber(slot.offsetMinutes) or 0)
            local off = pickRange("roam_ambient:eat:" .. slot.id, -mins, mins) / 60
            local scheduledAt = day * 24 + slot.hour + off
            local key = tostring(day) .. ":eat:" .. slot.id
            if hours >= scheduledAt and hours < (scheduledAt + winHours) and lastKey ~= key then
                return {
                    action = "eat", slotId = slot.id, key = key,
                    scheduledAt = scheduledAt, windowUntil = scheduledAt + winHours,
                }
            end
        end

        local drinkSlots = type(opts.drinkSlots) == "table" and opts.drinkSlots or Daily.DRINK_SLOTS
        for i = 1, #drinkSlots do
            local slot = drinkSlots[i]
            local mins = math.abs(tonumber(slot.offsetMinutes) or 0)
            local off = pickRange("roam_ambient:drink:" .. slot.id, -mins, mins) / 60
            local scheduledAt = day * 24 + slot.hour + off
            local key = tostring(day) .. ":drink:" .. slot.id
            if hours >= scheduledAt and hours < (scheduledAt + winHours) and lastKey ~= key then
                return {
                    action = "drink", slotId = slot.id, key = key,
                    scheduledAt = scheduledAt, windowUntil = scheduledAt + winHours,
                }
            end
        end

        return nil
    end

    local function deterministicPseudoNeed(seed, needType, nowH)
        local u = Stat.HashUnit(seed .. ":" .. tostring(needType))
        if needType == "fatigue" then
            local hourOfDay = (nowH + u * 4) % 24
            if hourOfDay >= 21 or hourOfDay < 5 then
                return math.min(Daily.NON_COLONIST_MAX_NEED, 0.55 + u * 0.30)
            end
            return 0.15 + (hourOfDay / 24) * 0.45
        end
        local phase = (nowH + u * Daily.OFF_SCREEN_FORAGE_CYCLE_H) % Daily.OFF_SCREEN_FORAGE_CYCLE_H
        local burn = (needType == "thirst") and Stat.THIRST_BURN_HOURS or Stat.HUNGER_BURN_HOURS
        local val = (phase / burn) * 1.15
        if val > Daily.NON_COLONIST_MAX_NEED then val = Daily.NON_COLONIST_MAX_NEED end
        if val < 0 then val = 0 end
        return val
    end

    function Daily.GetPseudoNeed(actorOrSeed, needType, worldAgeHours, persistedHorizons)
        local nowH = tonumber(worldAgeHours)
        if nowH == nil then nowH = Clock.GetWorldAgeHours() end
        local seed = extractSeed(actorOrSeed)
        local nt = normLower(tostring(needType or ""))
        local pn = type(persistedHorizons) == "table" and persistedHorizons
            or (type(actorOrSeed) == "table" and type(actorOrSeed.pseudoNeeds) == "table" and actorOrSeed.pseudoNeeds)
            or nil
        if nt == "hunger" then
            if pn and tonumber(pn.fedH) ~= nil and (nowH - tonumber(pn.fedH)) <= Daily.OFF_SCREEN_FORAGE_CYCLE_H then
                return Stat.HorizonNeed(tonumber(pn.fedH), nowH, Stat.HUNGER_BURN_HOURS, Daily.NON_COLONIST_MAX_NEED)
            end
            return deterministicPseudoNeed(seed, "hunger", nowH)
        elseif nt == "thirst" then
            if pn and tonumber(pn.drankH) ~= nil and (nowH - tonumber(pn.drankH)) <= Daily.OFF_SCREEN_FORAGE_CYCLE_H then
                return Stat.HorizonNeed(tonumber(pn.drankH), nowH, Stat.THIRST_BURN_HOURS, Daily.NON_COLONIST_MAX_NEED)
            end
            return deterministicPseudoNeed(seed, "thirst", nowH)
        elseif nt == "fatigue" then
            return deterministicPseudoNeed(seed, "fatigue", nowH)
        end
        return 0
    end

    function Daily.GetPseudoNeeds(actorOrSeed, worldAgeHours, persistedHorizons)
        local nowH = tonumber(worldAgeHours)
        if nowH == nil then nowH = Clock.GetWorldAgeHours() end
        return {
            hunger = Daily.GetPseudoNeed(actorOrSeed, "hunger", nowH, persistedHorizons),
            thirst = Daily.GetPseudoNeed(actorOrSeed, "thirst", nowH, persistedHorizons),
            fatigue = Daily.GetPseudoNeed(actorOrSeed, "fatigue", nowH, persistedHorizons),
        }
    end

    function Daily.ExtractQuirks(actor, ctx)
        local out = {}
        if type(ctx) == "table" then
            ingestQuirkToken(out, ctx.quirk)
            ingestTraitList(out, ctx.quirks)
            ingestTraitList(out, ctx.traits)
        end
        if type(actor) == "table" then
            ingestQuirkToken(out, actor.quirk)
            if type(actor.ca) == "table" then ingestQuirkToken(out, actor.ca.quirk) end
            ingestTraitList(out, actor.quirks)
            ingestTraitList(out, actor.traits)
            if type(actor.persona) == "table" then ingestTraitList(out, actor.persona.traits) end
        end
        return out
    end

    function Daily.ResolveWatchAssignment(actor, ctx)
        ctx = type(ctx) == "table" and ctx or {}
        local actorID = extractActorID(actor)
        local role = extractRole(actor, ctx)
        local members = type(ctx.groupMembers) == "table" and ctx.groupMembers or nil
        local hourBucket = math.floor(tonumber(ctx.worldAgeHours) or Clock.GetWorldAgeHours())

        if not members or #members <= 1 then
            return GUARD_ROLES[role] == true, GUARD_ROLES[role] == true
        end

        local guards = {}
        for i = 1, #members do
            local m = members[i]
            if isGuardCandidate(m, #members) then
                local mid = extractActorID(m)
                local prof = Personality.Resolve(m)
                local axes = prof and prof.axes or {}
                local caution = 100 - (tonumber(axes.bravery) or 50)
                local loyalty = tonumber(axes.loyalty) or 50
                local jitter = Stat.HashUnit(mid .. ":watch:" .. tostring(hourBucket)) * 28
                guards[#guards + 1] = {
                    id = mid,
                    score = (caution * 0.60) + (loyalty * 0.25) + jitter,
                }
            end
        end

        if #guards == 0 then return GUARD_ROLES[role] == true, GUARD_ROLES[role] == true end
        local isActorGuard = false
        for i = 1, #guards do
            if guards[i].id == actorID then isActorGuard = true; break end
        end
        if not isActorGuard then return false, false end
        if #members <= 2 or #guards == 1 then return true, true end

        PC_Util.sort(guards, compareWatchScoreDesc)
        local watchCount = math.max(1, math.floor(#guards / 3))
        for i = 1, math.min(watchCount, #guards) do
            if guards[i].id == actorID then return true, true end
        end
        return false, true
    end
end

return M
