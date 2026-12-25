-- Unified, pluggable World Destination & Mobility Director for PsychopatzCore.
-- Shared scoring, mobility-profile, and arrival-dispatch facade.

local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local ScavengeLedger = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldScavengeLedger"
local CorridorGraph = require "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldCorridorGraph"
local RoutePlanner = require "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldRoutePlanner"
local Diplomacy = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldDiplomacy"
local TravelConditions = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldTravelConditions"

local Director = {}

Director.SCHEMA_VERSION = 1
Director.MAX_SCORERS = 32
Director.MAX_PROVIDERS = 16
Director.MAX_HANDLERS = 32
Director.DEFAULT_QUERY_RADIUS = 1800
Director.DEFAULT_BASE_SPEED = 45
Director.MAP_MIN_X, Director.MAP_MAX_X = 3000, 15000
Director.MAP_MIN_Y, Director.MAP_MAX_Y = 1000, 13500

Director.locationProviders = Director.locationProviders or {}
Director.scorers = Director.scorers or {}
Director.mobilityProfiles = Director.mobilityProfiles or {}
Director.arrivalHandlers = Director.arrivalHandlers or {}
Director.lastEvaluations = Director.lastEvaluations or {}
Director.revision = tonumber(Director.revision) or 0

Director.Internal = Director.Internal or {}
local I = Director.Internal
I.ScavengeLedger = ScavengeLedger
I.CorridorGraph = CorridorGraph
I.Diplomacy = Diplomacy

local DEFAULT_MOBILITY_PROFILE = {
    resourceWeight = 1.0, distanceWeight = 0.08, dangerWeight = 1.1,
    unvisitedBonus = 22, tagWeights = {}, settlementPreference = 0,
    canAmbushCorridors = false, includePitStops = true, maxPitStops = 2,
    visitDurationHours = 4, cooldownHours = 12,
    speedTilesPerHour = Director.DEFAULT_BASE_SPEED,
}

local function sortScorerAsc(a, b)
    local pa, pb = tonumber(a.priority) or 50, tonumber(b.priority) or 50
    if pa ~= pb then return pa < pb end
    return tostring(a.id) < tostring(b.id)
end
local function sortEvalDesc(a, b)
    local sa, sb = tonumber(a.score) or -999999, tonumber(b.score) or -999999
    if sa ~= sb then return sa > sb end
    return tostring(a.locationID) < tostring(b.locationID)
end

local function clamp(value, lo, hi)
    local n = tonumber(value) or lo
    if n ~= n or n == math.huge or n == -math.huge then return lo end
    return math.max(lo, math.min(hi, n))
end

local function countMap(tbl)
    local n = 0
    for _ in pairs(tbl) do n = n + 1 end
    return n
end

local function distanceBetween(a, b)
    local dx = (tonumber(b and b.x) or 0) - (tonumber(a and a.x) or 0)
    local dy = (tonumber(b and b.y) or 0) - (tonumber(a and a.y) or 0)
    return math.sqrt(dx * dx + dy * dy)
end

function Director.RegisterMobilityProfile(groupType, profile)
    local key = string.upper(tostring(groupType or ""))
    if key == "" or type(profile) ~= "table" then return false, "mobility_profile_invalid" end
    local merged = Util.clone(DEFAULT_MOBILITY_PROFILE)
    for k, v in pairs(profile) do merged[k] = Util.clone(v) end
    Director.mobilityProfiles[key] = merged
    Director.revision = Director.revision + 1
    return true
end

function Director.GetMobilityProfile(groupType)
    local key = string.upper(tostring(groupType or ""))
    return Util.clone(Director.mobilityProfiles[key] or DEFAULT_MOBILITY_PROFILE)
end

function Director.RegisterLocationProvider(providerID, fn)
    local id = Util.text(providerID, nil)
    if not id or type(fn) ~= "function" then return false, "location_provider_invalid" end
    if not Director.locationProviders[id] and countMap(Director.locationProviders) >= Director.MAX_PROVIDERS then
        return false, "location_provider_capacity"
    end
    Director.locationProviders[id] = fn
    Director.revision = Director.revision + 1
    return true
end

function Director.UnregisterLocationProvider(providerID)
    local id = Util.text(providerID, nil)
    if not id or not Director.locationProviders[id] then return false end
    Director.locationProviders[id] = nil
    Director.revision = Director.revision + 1
    return true
end

function Director.RegisterScorer(scorerID, spec)
    local id = Util.text(scorerID, nil)
    if not id or type(spec) ~= "table" or type(spec.score) ~= "function" then
        return false, "destination_scorer_invalid"
    end
    if not Director.scorers[id] and countMap(Director.scorers) >= Director.MAX_SCORERS then
        return false, "destination_scorer_capacity"
    end
    Director.scorers[id] = {
        id = id, priority = math.floor(tonumber(spec.priority) or 50),
        scope = type(spec.scope) == "table" and Util.clone(spec.scope) or {},
        score = spec.score,
    }
    Director.revision = Director.revision + 1
    return true
end

function Director.UnregisterScorer(scorerID)
    local id = Util.text(scorerID, nil)
    if not id or not Director.scorers[id] then return false end
    Director.scorers[id] = nil
    Director.revision = Director.revision + 1
    return true
end

function Director.RegisterArrivalHandler(handlerID, fn)
    local id = Util.text(handlerID, nil)
    if not id or type(fn) ~= "function" then return false, "arrival_handler_invalid" end
    if not Director.arrivalHandlers[id] and countMap(Director.arrivalHandlers) >= Director.MAX_HANDLERS then
        return false, "arrival_handler_capacity"
    end
    Director.arrivalHandlers[id] = fn
    Director.revision = Director.revision + 1
    return true
end

function Director.UnregisterArrivalHandler(handlerID)
    local id = Util.text(handlerID, nil)
    if not id or not Director.arrivalHandlers[id] then return false end
    Director.arrivalHandlers[id] = nil
    Director.revision = Director.revision + 1
    return true
end

local function matchesScopeField(expected, actual)
    if expected == nil then return true end
    if actual == nil then return false end
    local actualLow = string.lower(tostring(actual))
    if type(expected) == "table" then
        for i = 1, #expected do
            if string.lower(tostring(expected[i])) == actualLow then return true end
        end
        return false
    end
    return string.lower(tostring(expected)) == actualLow
end

local function scorerMatches(scorer, group, location, ctx)
    local sc = scorer.scope or {}
    return matchesScopeField(sc.groupType, group and group.groupType)
        and matchesScopeField(sc.factionType, (ctx and ctx.factionType) or (group and group.factionArchetypeID))
        and matchesScopeField(sc.locationType, location and location.type)
end

local function orderedScorers()
    local list = {}
    for _, sc in pairs(Director.scorers) do list[#list + 1] = sc end
    PCUtil.sort(list, sortScorerAsc)
    return list
end

function Director.ScoreDestination(group, location, distance, ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local profile = type(ctx.mobilityProfile) == "table"
        and ctx.mobilityProfile or Director.GetMobilityProfile(group and group.groupType)
    local evalCtx = {
        group = group, location = location,
        distance = tonumber(distance) or distanceBetween(group and group.location, location),
        profile = profile, worldAgeHours = tonumber(ctx.worldAgeHours) or 0,
        factionType = ctx.factionType or (group and group.factionArchetypeID),
        faction = ctx.faction, record = ctx.record,
        resourceValueFn = ctx.resourceValueFn, cache = ctx.cache,
    }
    local components, total = {}, 0
    for _, sc in ipairs(orderedScorers()) do
        if scorerMatches(sc, group, location, evalCtx) then
            local ok, delta, detail = pcall(sc.score, evalCtx)
            if ok and tonumber(delta) ~= nil then
                local val = tonumber(delta)
                if val == val and val ~= math.huge and val ~= -math.huge then
                    components[sc.id] = val
                    total = total + val
                    if detail ~= nil then components[sc.id .. "_detail"] = detail end
                end
            end
        end
    end
    components.final = total
    return total, components
end

local function collectCandidates(group, ctx)
    local seen, out = {}, {}
    local function addLoc(loc, dist)
        if type(loc) ~= "table" then return end
        local id = tostring(loc.id or loc.locationID or "")
        if id == "" or seen[id] then return end
        if group and group.location and tostring(group.location.id or "") == id then return end
        seen[id] = true
        out[#out + 1] = { location = loc, distance = tonumber(dist) or distanceBetween(group and group.location, loc) }
    end
    if type(ctx.candidates) == "table" then
        for i = 1, #ctx.candidates do
            local entry = ctx.candidates[i]
            if type(entry) == "table" then
                addLoc(type(entry.location) == "table" and entry.location or entry, entry.distance)
            end
        end
    end
    local providerIDs = {}
    for id in pairs(Director.locationProviders) do providerIDs[#providerIDs + 1] = id end
    PCUtil.sort(providerIDs, PCUtil.compareStringAsc)
    for i = 1, #providerIDs do
        local ok, items = pcall(Director.locationProviders[providerIDs[i]], group, ctx)
        if ok and type(items) == "table" then
            for j = 1, #items do
                local item = items[j]
                if type(item) == "table" then
                    addLoc(type(item.location) == "table" and item.location or item, item.distance)
                end
            end
        end
    end
    return out
end

function Director.ChooseDestination(group, ctx)
    if type(group) ~= "table" or type(group.location) ~= "table" then return nil, "invalid_group" end
    ctx = type(ctx) == "table" and ctx or {}
    ctx.cache = ctx.cache or {}
    local profile = type(ctx.mobilityProfile) == "table"
        and ctx.mobilityProfile or Director.GetMobilityProfile(group.groupType)
    ctx.mobilityProfile = profile

    local candidates = collectCandidates(group, ctx)
    local evaluations, best, bestScore = {}, nil, nil
    for i = 1, #candidates do
        local cand = candidates[i]
        local loc = cand.location
        local score, components = Director.ScoreDestination(group, loc, cand.distance, ctx)
        local locID = tostring(loc.id or loc.locationID or "")
        evaluations[#evaluations + 1] = {
            locationID = locID, locationId = locID,
            distance = cand.distance, score = score, components = components,
        }
        if best == nil or score > bestScore
            or (score == bestScore and locID < tostring(best.id or best.locationID or ""))
        then best, bestScore = loc, score end
    end
    PCUtil.sort(evaluations, sortEvalDesc)

    if (not best or (bestScore and bestScore < -120)) and ctx.allowFallbacks ~= false then
        local nowHours = tonumber(ctx.worldAgeHours) or 0
        if (profile.canAmbushCorridors == true
            or (Diplomacy and type(Diplomacy.IsLooterType) == "function"
                and Diplomacy.IsLooterType(group.groupType)))
            and CorridorGraph and type(CorridorGraph.FindHottestCorridorPoint) == "function"
        then
            local hot = CorridorGraph.FindHottestCorridorPoint(group.location.x, group.location.y, 1200, nowHours)
            if hot and (tonumber(hot.heat) or 0) >= 0.4 then
                best = {
                    id = "ambush_corridor:" .. tostring(math.floor(hot.x)) .. ":" .. tostring(math.floor(hot.y)),
                    type = "AMBUSH_POINT", x = hot.x, y = hot.y, z = 0, danger = 0,
                    tags = { ROAD = true, AMBUSH = true },
                    resourcePotential = { food = 30, water = 20, supplies = 30 }, synthesized = true,
                }
            end
        end
        if not best and RoutePlanner and type(RoutePlanner.SelectNextScavengePOI) == "function" then
            local poi = RoutePlanner.SelectNextScavengePOI(group.location.x, group.location.y, { worldAgeHours = nowHours })
            if poi then
                best = {
                    id = "poi_loc:" .. tostring(poi.id), type = "SCAVENGE_POI",
                    x = poi.x, y = poi.y, z = poi.z or 0, danger = 0,
                    tags = { BUILDING = poi.kind == "poi", WILDERNESS = poi.kind == "wilderness" },
                    resourcePotential = { food = 25, water = 20, supplies = 18 }, synthesized = true,
                }
            end
        end
    end

    if ctx.recordDiagnostics == true and group.id then
        Director.lastEvaluations[tostring(group.id)] = {
            at = tonumber(ctx.worldAgeHours) or 0,
            chosenID = best and tostring(best.id or best.locationID or "") or nil,
            bestScore = bestScore, evaluations = evaluations,
        }
    end
    return best, best and "selected" or "no_candidate", evaluations
end

local function sortFarPoolDesc(a, b)
    if a.score ~= b.score then return a.score > b.score end
    return tostring(a.location and (a.location.id or a.location.locationID) or "")
        < tostring(b.location and (b.location.id or b.location.locationID) or "")
end

function Director.ChooseFallback(group, threatLocationID, ctx)
    if type(group) ~= "table" or type(group.location) ~= "table" then return nil, "invalid_group" end
    ctx = type(ctx) == "table" and ctx or {}
    local candidates = collectCandidates(group, ctx)
    local occupantsFn = type(ctx.occupantsFn) == "function" and ctx.occupantsFn or nil
    local best, bestScore
    for i = 1, #candidates do
        local cand = candidates[i]
        local loc = cand.location
        local locID = tostring(loc.id or loc.locationID or "")
        if locID ~= tostring(group.location.id or "") and locID ~= tostring(threatLocationID or "") then
            local occupied = occupantsFn and (tonumber(occupantsFn(loc, group.id)) or 0) or 0
            local tags = type(loc.tags) == "table" and loc.tags or nil
            local safe = ((tags and tags.SAFE) and 80 or 0)
                + ((tags and tags.FRIENDLY) and 45 or 0)
                - (tonumber(loc.danger) or 0) * 1.5
                - occupied * 35
                - (tonumber(cand.distance) or 0) * 0.025
            if not best or safe > bestScore
                or (safe == bestScore and locID < tostring(best.id or best.locationID or ""))
            then
                best, bestScore = loc, safe
            end
        end
    end
    return best, best and "fallback_selected" or "no_fallback"
end

function Director.ChooseFarMigration(group, threatLocation, minDistance, seedText, opts)
    if type(group) ~= "table" or type(group.location) ~= "table" then return nil, "invalid_group" end
    opts = type(opts) == "table" and opts or {}
    minDistance = math.max(120, tonumber(minDistance) or 320)
    local maxDistance = math.max(minDistance + 50, tonumber(opts.maxDistance) or (minDistance + 240))
    local gx, gy = tonumber(group.location.x) or 0, tonumber(group.location.y) or 0
    local tx = tonumber(threatLocation and threatLocation.x) or gx
    local ty = tonumber(threatLocation and threatLocation.y) or gy
    local nowHours = tonumber(opts.worldAgeHours) or 0

    if type(opts.candidates) == "table" and #opts.candidates > 0 then
        local occupantsFn = type(opts.occupantsFn) == "function" and opts.occupantsFn or nil
        local pool = {}
        for i = 1, #opts.candidates do
            local entry = opts.candidates[i]
            local loc = type(entry) == "table" and (type(entry.location) == "table" and entry.location or entry) or nil
            if loc then
                local locID = tostring(loc.id or loc.locationID or "")
                local dist = tonumber(entry.distance) or distanceBetween({ x = tx, y = ty }, loc)
                if locID ~= "" and locID ~= tostring(group.location.id or "") and dist >= minDistance then
                    local avoidedUntil = group.recentAvoidedLocations and group.recentAvoidedLocations[locID] or 0
                    if avoidedUntil <= nowHours then
                        local occupied = occupantsFn and (tonumber(occupantsFn(loc, group.id)) or 0) or 0
                        local tags = type(loc.tags) == "table" and loc.tags or nil
                        local score = dist * 0.08
                            - (tonumber(loc.danger) or 0) * 1.5
                            - occupied * 40
                            + ((tags and tags.SAFE) and 50 or 0)
                        pool[#pool + 1] = { location = loc, score = score, distance = dist }
                    end
                end
            end
        end
        if #pool > 0 then
            PCUtil.sort(pool, sortFarPoolDesc)
            local topCount = math.min(#pool, 5)
            local pick = (Util.hash(tostring(seedText or group.id) .. ":" .. tostring(math.floor(nowHours * 10))) % topCount) + 1
            return pool[pick].location, "far_location_selected"
        end
    end

    local dx, dy = gx - tx, gy - ty
    local seedBase = tostring(seedText or group.id)
    local angle = math.sqrt(dx * dx + dy * dy) > 1 and math.atan2(dy, dx)
        or (((Util.hash(seedBase .. ":flee_angle") % 360) * math.pi) / 180)
    local jitter = (((Util.hash(seedBase .. ":flee_jitter") % 61) - 30) * math.pi) / 180
    local span = math.max(50, math.floor(maxDistance - minDistance))
    local dist = minDistance + (Util.hash(seedBase .. ":flee_dist") % span)
    local originX = (opts.originFromThreat == true) and tx or gx
    local originY = (opts.originFromThreat == true) and ty or gy
    local nx = clamp(math.floor(originX + math.cos(angle + jitter) * dist), Director.MAP_MIN_X, Director.MAP_MAX_X)
    local ny = clamp(math.floor(originY + math.sin(angle + jitter) * dist), Director.MAP_MIN_Y, Director.MAP_MAX_Y)
    local prefix = tostring(opts.syntheticPrefix or "far_migration")
    local tags = type(opts.syntheticTags) == "table" and Util.clone(opts.syntheticTags)
        or { SAFE = true, WILDERNESS = true }
    return {
        id = prefix .. ":" .. tostring(nx) .. ":" .. tostring(ny),
        type = tostring(opts.syntheticType or "WILDERNESS"),
        x = nx, y = ny, z = 0, danger = 0,
        tags = tags,
        resourcePotential = { food = 15, water = 15 },
        synthesized = true,
    }, tostring(opts.syntheticReason or "far_migration_synthesized")
end

function Director.CalculateTravelHours(group, target, options)
    options = type(options) == "table" and options or {}
    local dist = distanceBetween(group and group.location, target)
    local profile = Director.GetMobilityProfile(group and group.groupType)
    local cond = TravelConditions and type(TravelConditions.Evaluate) == "function"
        and TravelConditions.Evaluate(options.envOverride) or nil
    local baseSpeed = tonumber(options.baseSpeed) or tonumber(profile.speedTilesPerHour) or Director.DEFAULT_BASE_SPEED
    local speed = math.max(1, baseSpeed * (1 - clamp(options.fatigue or 0, 0, 1) * 0.35)
        * (cond and tonumber(cond.speedMultiplier) or 1.0))
    return clamp(dist / speed, tonumber(options.minHours) or 0.25, tonumber(options.maxHours) or 72), dist
end

function Director.NotifyArrived(group, location, nowHours, context)
    local ids = {}
    for id in pairs(Director.arrivalHandlers) do ids[#ids + 1] = id end
    PCUtil.sort(ids, PCUtil.compareStringAsc)
    local invoked = 0
    for i = 1, #ids do
        local fn = Director.arrivalHandlers[ids[i]]
        if type(fn) == "function" then
            pcall(fn, group, location, nowHours, context or {})
            invoked = invoked + 1
        end
    end
    return invoked
end

function Director.GetLastEvaluation(groupID)
    local entry = Director.lastEvaluations[tostring(groupID or "")]
    return entry and Util.clone(entry) or nil
end

do local _m = require "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzDestinationDirector_Scorers"; _m.attach(Director) end

function Director.ResetForTests()
    Director.locationProviders, Director.scorers, Director.mobilityProfiles = {}, {}, {}
    Director.arrivalHandlers, Director.lastEvaluations = {}, {}
    Director.InstallBuiltinScorers()
    Director.revision = Director.revision + 1
end

Director.InstallBuiltinScorers()

return Director
