-- Shared RimWorld-style Wealth Points engine, hysteresis prosperity bands,
-- progressive organic crew growth/contraction math, and dirty-only pressure
-- transition signals for settlements, mobile groups, and caravans.
-- 100% RAM-derived caches (0 bytes persisted), Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local EntityWealth = {
    VERSION = 1,
    HYSTERESIS = 0.12,
    MAX_LISTENERS = 32,
    MAX_STATE_CACHE = 512,
    RESOURCE_WEIGHTS = {
        food = 4, water = 3, medical = 6, ammo = 5, materials = 4, weapons = 7,
    },
    BANDS = {
        { id = "destitute",   label = "Destitute",   minWP = 0,    maxWP = 599,       prosperity = 0.15 },
        { id = "modest",      label = "Modest",      minWP = 600,  maxWP = 1499,      prosperity = 0.35 },
        { id = "established", label = "Established", minWP = 1500, maxWP = 3199,      prosperity = 0.55 },
        { id = "prosperous",  label = "Prosperous",  minWP = 3200, maxWP = 5999,      prosperity = 0.80 },
        { id = "opulent",     label = "Opulent",     minWP = 6000, maxWP = math.huge, prosperity = 0.95 },
    },
}

local BAND_INDEX = {}
for i = 1, #EntityWealth.BANDS do BAND_INDEX[EntityWealth.BANDS[i].id] = i end

local _stateCache, _stateCount = {}, 0
local _listeners, _nextListenerToken = {}, 0

local function finite(v, fb)
    local n = tonumber(v)
    if n == nil or n ~= n or n == math.huge or n == -math.huge then return fb end
    return n
end

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

function EntityWealth.BandInfo(bandID)
    return EntityWealth.BANDS[BAND_INDEX[tostring(bandID or "")] or 1]
end

function EntityWealth.ProsperityForBand(bandID)
    return EntityWealth.BandInfo(bandID).prosperity
end

function EntityWealth.ComputeWP(entity, options)
    options = type(options) == "table" and options or {}
    local res = type(entity) == "table" and type(entity.resources) == "table" and entity.resources or {}
    local rw = EntityWealth.RESOURCE_WEIGHTS
    local resourceWP = (math.max(0, finite(res.food, 0)) * rw.food)
        + (math.max(0, finite(res.water, 0)) * rw.water)
        + (math.max(0, finite(res.medical, 0)) * rw.medical)
        + (math.max(0, finite(res.ammo, 0)) * rw.ammo)
        + (math.max(0, finite(res.materials, 0)) * rw.materials)
        + (math.max(0, finite(res.weapons, 0)) * rw.weapons)

    local bagSum = math.max(0, finite(options.wornBagCapacitySum, 0))
    local fort = clamp(finite(
        options.fortificationLevel ~= nil and options.fortificationLevel
            or (type(entity) == "table" and entity.fortificationLevel or 0), 0
    ), 0, 1)
    local assetWP = (bagSum * 2) + (options.coldStorage == true and 80 or 0) + (fort * 300)
    local externalWP = math.max(0, finite(options.externalWP, 0))
    local totalWP = math.floor(resourceWP + assetWP + externalWP + 0.5)
    return totalWP, {
        resourceWP = math.floor(resourceWP + 0.5),
        assetWP = math.floor(assetWP + 0.5),
        externalWP = math.floor(externalWP + 0.5),
        totalWP = totalWP,
    }
end

function EntityWealth.BandForWP(wp, previousBand)
    local val = math.max(0, finite(wp, 0))
    local bands = EntityWealth.BANDS
    local idx = previousBand and BAND_INDEX[tostring(previousBand)] or nil
    if not idx then
        for i = #bands, 1, -1 do
            if val >= bands[i].minWP then return bands[i].id, bands[i] end
        end
        return bands[1].id, bands[1]
    end
    local h = EntityWealth.HYSTERESIS
    while idx < #bands and val >= bands[idx + 1].minWP * (1 + h) do idx = idx + 1 end
    while idx > 1 and val < bands[idx].minWP * (1 - h) do idx = idx - 1 end
    return bands[idx].id, bands[idx]
end

-- Progressive organic scaling (zero hard cap walls):
-- 2 -> 1610, 3 -> 3019, 4 -> 4717, 5 -> 6661, 6 -> 8827 ...
function EntityWealth.RecruitThresholdWP(nextCrew)
    local n = math.max(1, math.floor(finite(nextCrew, 1)))
    return math.floor(550 * (n ^ 1.55))
end

function EntityWealth.FloorWP(currentCrew)
    local n = math.max(1, math.floor(finite(currentCrew, 1)))
    if n <= 1 then return 0 end
    return math.floor(EntityWealth.RecruitThresholdWP(n) * 0.55)
end

local function memberCountFor(entity, fallback)
    if type(entity) ~= "table" then return math.max(1, math.floor(finite(fallback, 1))) end
    if type(entity.memberActorIDs) == "table" and #entity.memberActorIDs > 0 then return #entity.memberActorIDs end
    if type(entity.memberIds) == "table" and #entity.memberIds > 0 then return #entity.memberIds end
    if type(entity.m) == "table" and #entity.m > 0 then return #entity.m end
    return math.max(1, math.floor(finite(entity.population or fallback, 1)))
end

function EntityWealth.EvaluateGrowthDecision(entity, livingCount, options)
    options = type(options) == "table" and options or {}
    local count = math.max(1, math.floor(finite(livingCount, memberCountFor(entity, 1))))
    local totalWP = options.totalWP ~= nil
        and math.max(0, finite(options.totalWP, 0))
        or EntityWealth.ComputeWP(entity, options)
    local effects = type(options.effects) == "table" and options.effects or {}
    local recruitMult = clamp(finite(effects.recruitmentMultiplier, 1.0), 0.25, 3.0)
    local effectiveRecruitWP = math.max(300, math.floor(EntityWealth.RecruitThresholdWP(count + 1) / recruitMult + 0.5))
    local floorWP = EntityWealth.FloorWP(count)

    local res = type(entity) == "table" and type(entity.resources) == "table" and entity.resources or {}
    local targetFood, targetWater = math.max(12, count * 10), math.max(12, count * 10)
    local foodRatio = options.foodRatio ~= nil and finite(options.foodRatio, 1)
        or (entity and entity.resources and clamp(finite(res.food, 0) / targetFood, 0, 1) or 1)
    local waterRatio = options.waterRatio ~= nil and finite(options.waterRatio, 1)
        or (entity and entity.resources and clamp(finite(res.water, 0) / targetWater, 0, 1) or 1)
    local starvationHours = finite(
        options.starvationHours ~= nil and options.starvationHours
            or (type(entity) == "table" and entity.starvationHours or 0), 0
    )
    local prevCycles = math.max(0, math.floor(finite(
        options.shortageCycles ~= nil and options.shortageCycles
            or (type(entity) == "table" and entity.shortageCycles or 0), 0
    )))
    local maxMembers = math.max(1, math.floor(finite(options.maxMembers, 24)))
    local band, bandInfo = EntityWealth.BandForWP(totalWP, options.previousBand)

    local distressed = (count > 1) and ((totalWP < floorWP) or (starvationHours >= 24))
    local nextCycles = distressed and (prevCycles + 1) or 0
    local action = "hold"
    if distressed then
        action = nextCycles >= 2 and "depart" or "warn"
    elseif count < maxMembers and totalWP >= effectiveRecruitWP
        and starvationHours <= 0 and foodRatio >= 0.35 and waterRatio >= 0.35
    then
        action = "recruit"
    end

    local savedCycles = action == "depart" and 0 or nextCycles
    if options.mutateEntity == true and type(entity) == "table" then
        entity.wealthPoints = math.floor(totalWP + 0.5)
        entity.shortageCycles = savedCycles
    end

    return {
        action = action, livingCount = count, totalWP = totalWP,
        recruitWP = effectiveRecruitWP, floorWP = floorWP, shortageCycles = savedCycles,
        band = band, bandLabel = bandInfo.label, prosperity = bandInfo.prosperity,
    }
end

local function computePressureTags(entity, count, totalWP, band, options)
    local tags = {}
    local res = type(entity) == "table" and type(entity.resources) == "table" and entity.resources or {}
    local targetFood, targetWater = math.max(12, count * 10), math.max(12, count * 10)
    local targetMed, targetAmmo = math.max(6, count * 4), math.max(8, count * 5)
    local food = finite(res.food, targetFood)
    local water = finite(res.water, targetWater)
    local med = finite(res.medical, targetMed)
    local ammo = finite(res.ammo, targetAmmo)
    local fort = clamp(finite(type(entity) == "table" and entity.fortificationLevel or 0, 0), 0, 1)
    local starve = finite(type(entity) == "table" and entity.starvationHours or 0, 0)

    if starve >= 6 or (food / targetFood) < 0.25 then tags[#tags + 1] = "starving" end
    if (water / targetWater) < 0.25 then tags[#tags + 1] = "dehydrated" end
    if (ammo / targetAmmo) < 0.20 then tags[#tags + 1] = "dry_ammo" end
    if (med / targetMed) < 0.25 then tags[#tags + 1] = "low_medical" end
    if options.isCommunity == true and fort < 0.20 then tags[#tags + 1] = "unfortified" end
    if totalWP >= 3200 then tags[#tags + 1] = "rich_target" end
    if (band == "prosperous" or band == "opulent") and starve <= 0
        and (food / targetFood) >= 0.65 and (water / targetWater) >= 0.65
    then
        tags[#tags + 1] = "booming"
    end
    if count > 1 and totalWP < EntityWealth.FloorWP(count) then tags[#tags + 1] = "overextended" end
    PC_Util.sort(tags, PC_Util.compareStringAsc)
    return tags
end

local function cloneArray(arr)
    local out = {}
    for i = 1, #(arr or {}) do out[i] = arr[i] end
    return out
end

local function dispatchPressureChanged(kind, id, prevTags, nextTags, snapshot)
    if #_listeners == 0 then return 0 end
    local copy = {}
    for i = 1, #_listeners do copy[i] = _listeners[i] end
    local sent = 0
    for i = 1, #copy do
        if type(copy[i].fn) == "function" then
            PC_Util.safeBoundary("EntityWealth.OnPressureChanged", copy[i].fn,
                kind, id, cloneArray(prevTags), cloneArray(nextTags), snapshot)
            sent = sent + 1
        end
    end
    return sent
end

function EntityWealth.EvaluateSnapshot(kind, entity, options)
    options = type(options) == "table" and options or {}
    kind = tostring(kind or "entity")
    local id = tostring(options.id or (type(entity) == "table" and entity.id) or "")
    local count = math.max(1, math.floor(finite(options.livingCount, memberCountFor(entity, 1))))
    local totalWP, breakdown = EntityWealth.ComputeWP(entity, options)
    local cacheKey = id ~= "" and (kind .. ":" .. id) or nil
    local prev = cacheKey and _stateCache[cacheKey] or nil
    local band, bandInfo = EntityWealth.BandForWP(totalWP, prev and prev.band or options.previousBand)
    local tags = computePressureTags(entity, count, totalWP, band, options)
    local tagSig = table.concat(tags, "|")

    local snapshot = {
        kind = kind, id = id, livingCount = count, totalWP = totalWP,
        breakdown = breakdown, band = band, bandLabel = bandInfo.label,
        prosperity = bandInfo.prosperity, pressureTags = tags, changed = false,
    }
    if cacheKey then
        local changed = (prev == nil) or (prev.band ~= band) or (prev.tagSig ~= tagSig)
        local prevTags = prev and prev.tags or {}
        if prev == nil and _stateCount >= EntityWealth.MAX_STATE_CACHE then
            _stateCache, _stateCount = {}, 0
        end
        if prev == nil then _stateCount = _stateCount + 1 end
        _stateCache[cacheKey] = { band = band, tagSig = tagSig, tags = tags, totalWP = totalWP }
        snapshot.changed = changed
        if changed and prev ~= nil and options.notify ~= false then
            dispatchPressureChanged(kind, id, prevTags, tags, snapshot)
        end
    end
    return snapshot
end

function EntityWealth.OnPressureChanged(listener, opts)
    if type(listener) ~= "function" then return nil, "listener_required" end
    if #_listeners >= EntityWealth.MAX_LISTENERS then return nil, "listener_capacity_exceeded" end
    opts = type(opts) == "table" and opts or {}
    for i = 1, #_listeners do
        if (opts.id and _listeners[i].id == opts.id)
            or (_listeners[i].fn == listener and _listeners[i].owner == opts.owner)
        then
            return _listeners[i].token
        end
    end
    _nextListenerToken = _nextListenerToken + 1
    _listeners[#_listeners + 1] = {
        token = _nextListenerToken, id = opts.id, owner = opts.owner, fn = listener,
    }
    return _nextListenerToken
end

function EntityWealth.Unsubscribe(tokenOrListener)
    local removed = 0
    for i = #_listeners, 1, -1 do
        if _listeners[i].token == tokenOrListener or _listeners[i].fn == tokenOrListener then
            table.remove(_listeners, i)
            removed = removed + 1
        end
    end
    return removed
end

function EntityWealth.ClearCache()
    _stateCache, _stateCount = {}, 0
end

return EntityWealth
