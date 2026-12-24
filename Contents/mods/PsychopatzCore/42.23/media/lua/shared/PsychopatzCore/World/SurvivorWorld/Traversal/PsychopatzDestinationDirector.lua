-- Unified, pluggable World Destination & Mobility Director for PsychopatzCore.
--
-- Single reusable destination-scoring, mobility-profile, and arrival-dispatch
-- mechanism shared across ProjectHoomans, DynamicTrading, and future mods.
-- Eliminates split destination loops:
--   * RegisterLocationProvider(id, fn)   — settlements, POIs, player bases, landmarks
--   * RegisterScorer(id, spec)           — built-in + DT commercial + future mod goals
--   * RegisterMobilityProfile(type, def) — declarative weights, speed, pit-stops
--   * RegisterArrivalHandler(id, fn)     — domain arrival hooks (visits, barter, aftermath)
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero math.random).

local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local ScavengeLedger = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldScavengeLedger"
local CorridorGraph = require
    "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldCorridorGraph"
local RoutePlanner = require
    "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldRoutePlanner"
local Diplomacy = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldDiplomacy"
local TravelConditions = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldTravelConditions"

local Director = {}

Director.SCHEMA_VERSION = 1
Director.MAX_SCORERS = 32
Director.MAX_PROVIDERS = 16
Director.MAX_HANDLERS = 32
Director.DEFAULT_QUERY_RADIUS = 1800
Director.DEFAULT_BASE_SPEED = 45
Director.MAP_MIN_X = 3000
Director.MAP_MAX_X = 15000
Director.MAP_MIN_Y = 1000
Director.MAP_MAX_Y = 13500

Director.locationProviders = Director.locationProviders or {}
Director.scorers = Director.scorers or {}
Director.mobilityProfiles = Director.mobilityProfiles or {}
Director.arrivalHandlers = Director.arrivalHandlers or {}
Director.lastEvaluations = Director.lastEvaluations or {}
Director.revision = tonumber(Director.revision) or 0

local DEFAULT_MOBILITY_PROFILE = {
    resourceWeight = 1.0,
    distanceWeight = 0.08,
    dangerWeight = 1.1,
    unvisitedBonus = 22,
    tagWeights = {},
    settlementPreference = 0,
    canAmbushCorridors = false,
    includePitStops = true,
    maxPitStops = 2,
    visitDurationHours = 4,
    cooldownHours = 12,
    speedTilesPerHour = Director.DEFAULT_BASE_SPEED,
}

local function sortTextAsc(a, b)
    return tostring(a) < tostring(b)
end

local function sortScorerAsc(a, b)
    local pa = tonumber(a.priority) or 50
    local pb = tonumber(b.priority) or 50
    if pa ~= pb then return pa < pb end
    return tostring(a.id) < tostring(b.id)
end

local function sortEvalDesc(a, b)
    local sa = tonumber(a.score) or -999999
    local sb = tonumber(b.score) or -999999
    if sa ~= sb then return sa > sb end
    return tostring(a.locationID) < tostring(b.locationID)
end

local function clamp(value, lo, hi)
    local n = tonumber(value) or lo
    if n ~= n or n == math.huge or n == -math.huge then return lo end
    if n < lo then return lo end
    if n > hi then return hi end
    return n
end

local function countMap(tbl)
    local n = 0
    for _ in pairs(tbl) do n = n + 1 end
    return n
end

local function distanceBetween(a, b)
    local ax = tonumber(a and a.x) or 0
    local ay = tonumber(a and a.y) or 0
    local bx = tonumber(b and b.x) or 0
    local by = tonumber(b and b.y) or 0
    local dx = bx - ax
    local dy = by - ay
    return math.sqrt(dx * dx + dy * dy)
end

function Director.RegisterMobilityProfile(groupType, profile)
    local key = string.upper(tostring(groupType or ""))
    if key == "" or type(profile) ~= "table" then
        return false, "mobility_profile_invalid"
    end
    local merged = Util.clone(DEFAULT_MOBILITY_PROFILE)
    for k, v in pairs(profile) do
        merged[k] = Util.clone(v)
    end
    Director.mobilityProfiles[key] = merged
    Director.revision = Director.revision + 1
    return true
end

function Director.GetMobilityProfile(groupType)
    local key = string.upper(tostring(groupType or ""))
    local profile = Director.mobilityProfiles[key] or DEFAULT_MOBILITY_PROFILE
    return Util.clone(profile)
end

function Director.RegisterLocationProvider(providerID, fn)
    local id = Util.text(providerID, nil)
    if not id or type(fn) ~= "function" then
        return false, "location_provider_invalid"
    end
    if not Director.locationProviders[id]
        and countMap(Director.locationProviders) >= Director.MAX_PROVIDERS
    then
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
    local scope = type(spec.scope) == "table" and Util.clone(spec.scope) or {}
    Director.scorers[id] = {
        id = id,
        priority = math.floor(tonumber(spec.priority) or 50),
        scope = scope,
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
    if not id or type(fn) ~= "function" then
        return false, "arrival_handler_invalid"
    end
    if not Director.arrivalHandlers[id]
        and countMap(Director.arrivalHandlers) >= Director.MAX_HANDLERS
    then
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
            if string.lower(tostring(expected[i])) == actualLow then
                return true
            end
        end
        return false
    end
    return string.lower(tostring(expected)) == actualLow
end

local function scorerMatches(scorer, group, location, ctx)
    local sc = scorer.scope or {}
    if not matchesScopeField(sc.groupType, group and group.groupType) then
        return false
    end
    if not matchesScopeField(sc.factionType, (ctx and ctx.factionType) or (group and group.factionArchetypeID)) then
        return false
    end
    if not matchesScopeField(sc.locationType, location and location.type) then
        return false
    end
    return true
end

local function orderedScorers()
    local list = {}
    for _, sc in pairs(Director.scorers) do
        list[#list + 1] = sc
    end
    PCUtil.sort(list, sortScorerAsc)
    return list
end

-- Scores a single destination location for a group across all matching scorers.
function Director.ScoreDestination(group, location, distance, ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local profile = type(ctx.mobilityProfile) == "table"
        and ctx.mobilityProfile
        or Director.GetMobilityProfile(group and group.groupType)
    local dist = tonumber(distance) or distanceBetween(group and group.location, location)
    local evalCtx = {
        group = group,
        location = location,
        distance = dist,
        profile = profile,
        worldAgeHours = tonumber(ctx.worldAgeHours) or 0,
        factionType = ctx.factionType or (group and group.factionArchetypeID),
        faction = ctx.faction,
        record = ctx.record,
        resourceValueFn = ctx.resourceValueFn,
        cache = ctx.cache,
    }
    local components = {}
    local total = 0
    local scorers = orderedScorers()
    for i = 1, #scorers do
        local sc = scorers[i]
        if scorerMatches(sc, group, location, evalCtx) then
            local ok, delta, detail = pcall(sc.score, evalCtx)
            if ok and tonumber(delta) ~= nil then
                local val = tonumber(delta)
                if val == val and val ~= math.huge and val ~= -math.huge then
                    components[sc.id] = val
                    total = total + val
                    if detail ~= nil then
                        components[sc.id .. "_detail"] = detail
                    end
                end
            end
        end
    end
    components.final = total
    return total, components
end

local function collectCandidates(group, ctx)
    local seen = {}
    local out = {}
    local function addLoc(loc, dist)
        if type(loc) ~= "table" then return end
        local id = tostring(loc.id or loc.locationID or "")
        if id == "" or seen[id] then return end
        if group and group.location and tostring(group.location.id or "") == id then
            return
        end
        seen[id] = true
        out[#out + 1] = {
            location = loc,
            distance = tonumber(dist) or distanceBetween(group and group.location, loc),
        }
    end

    -- 1. Caller-supplied candidates (e.g. from Hoomans Locations.GetNearby)
    if type(ctx.candidates) == "table" then
        for i = 1, #ctx.candidates do
            local entry = ctx.candidates[i]
            if type(entry) == "table" then
                if type(entry.location) == "table" then
                    addLoc(entry.location, entry.distance)
                else
                    addLoc(entry, entry.distance)
                end
            end
        end
    end

    -- 2. Registered LocationProviders (Core settlements, Hoomans player bases, addon landmarks)
    local providerIDs = {}
    for id in pairs(Director.locationProviders) do providerIDs[#providerIDs + 1] = id end
    PCUtil.sort(providerIDs, sortTextAsc)
    for i = 1, #providerIDs do
        local fn = Director.locationProviders[providerIDs[i]]
        local ok, items = pcall(fn, group, ctx)
        if ok and type(items) == "table" then
            for j = 1, #items do
                local item = items[j]
                if type(item) == "table" then
                    if type(item.location) == "table" then
                        addLoc(item.location, item.distance)
                    else
                        addLoc(item, item.distance)
                    end
                end
            end
        end
    end

    return out
end

function Director.ChooseDestination(group, ctx)
    if type(group) ~= "table" or type(group.location) ~= "table" then
        return nil, "invalid_group"
    end
    ctx = type(ctx) == "table" and ctx or {}
    ctx.cache = ctx.cache or {}
    local profile = type(ctx.mobilityProfile) == "table"
        and ctx.mobilityProfile
        or Director.GetMobilityProfile(group.groupType)
    ctx.mobilityProfile = profile

    local candidates = collectCandidates(group, ctx)
    local evaluations = {}
    local best = nil
    local bestScore = nil

    for i = 1, #candidates do
        local cand = candidates[i]
        local loc = cand.location
        local score, components = Director.ScoreDestination(group, loc, cand.distance, ctx)
        local locID = tostring(loc.id or loc.locationID or "")
        evaluations[#evaluations + 1] = {
            locationID = locID,
            locationId = locID,
            distance = cand.distance,
            score = score,
            components = components,
        }
        if best == nil or score > bestScore
            or (score == bestScore and locID < tostring(best.id or best.locationID or ""))
        then
            best = loc
            bestScore = score
        end
    end

    PCUtil.sort(evaluations, sortEvalDesc)

    -- Fallback corridor ambush (looters/raiders) or procedural Scavenge POI.
    if (not best or (bestScore and bestScore < -120)) and ctx.allowFallbacks ~= false then
        local nowHours = tonumber(ctx.worldAgeHours) or 0
        if (profile.canAmbushCorridors == true
            or (Diplomacy and type(Diplomacy.IsLooterType) == "function"
                and Diplomacy.IsLooterType(group.groupType)))
            and CorridorGraph and type(CorridorGraph.FindHottestCorridorPoint) == "function"
        then
            local hot = CorridorGraph.FindHottestCorridorPoint(
                group.location.x, group.location.y, 1200, nowHours
            )
            if hot and (tonumber(hot.heat) or 0) >= 0.4 then
                best = {
                    id = "ambush_corridor:" .. tostring(math.floor(hot.x)) .. ":" .. tostring(math.floor(hot.y)),
                    type = "AMBUSH_POINT",
                    x = hot.x,
                    y = hot.y,
                    z = 0,
                    danger = 0,
                    tags = { ROAD = true, AMBUSH = true },
                    resourcePotential = { food = 30, water = 20, supplies = 30 },
                    synthesized = true,
                }
            end
        end
        if not best and RoutePlanner and type(RoutePlanner.SelectNextScavengePOI) == "function" then
            local poi = RoutePlanner.SelectNextScavengePOI(
                group.location.x,
                group.location.y,
                { worldAgeHours = nowHours }
            )
            if poi then
                best = {
                    id = "poi_loc:" .. tostring(poi.id),
                    type = "SCAVENGE_POI",
                    x = poi.x,
                    y = poi.y,
                    z = poi.z or 0,
                    danger = 0,
                    tags = { BUILDING = poi.kind == "poi", WILDERNESS = poi.kind == "wilderness" },
                    resourcePotential = { food = 25, water = 20, supplies = 18 },
                    synthesized = true,
                }
            end
        end
    end

    if ctx.recordDiagnostics == true and group.id then
        Director.lastEvaluations[tostring(group.id)] = {
            at = tonumber(ctx.worldAgeHours) or 0,
            chosenID = best and tostring(best.id or best.locationID or "") or nil,
            bestScore = bestScore,
            evaluations = evaluations,
        }
    end

    return best, best and "selected" or "no_candidate", evaluations
end

function Director.ChooseFarMigration(group, threatLocation, minDistance, seedText)
    if type(group) ~= "table" or type(group.location) ~= "table" then
        return nil, "invalid_group"
    end
    minDistance = math.max(120, tonumber(minDistance) or 320)
    local gx = tonumber(group.location.x) or 0
    local gy = tonumber(group.location.y) or 0
    local tx = tonumber(threatLocation and threatLocation.x) or gx
    local ty = tonumber(threatLocation and threatLocation.y) or gy
    local dx = gx - tx
    local dy = gy - ty
    local len = math.sqrt(dx * dx + dy * dy)
    local angle
    if len > 1 then
        angle = math.atan2(dy, dx)
    else
        angle = ((Util.hash(tostring(seedText or group.id) .. ":flee_angle") % 360) * math.pi) / 180
    end
    local jitter = (((Util.hash(tostring(seedText or group.id) .. ":flee_jitter") % 61) - 30) * math.pi) / 180
    local finalAngle = angle + jitter
    local dist = minDistance + (Util.hash(tostring(seedText or group.id) .. ":flee_dist") % 240)
    local nx = clamp(math.floor(gx + math.cos(finalAngle) * dist), Director.MAP_MIN_X, Director.MAP_MAX_X)
    local ny = clamp(math.floor(gy + math.sin(finalAngle) * dist), Director.MAP_MIN_Y, Director.MAP_MAX_Y)
    return {
        id = "far_migration:" .. tostring(nx) .. ":" .. tostring(ny),
        type = "WILDERNESS",
        x = nx,
        y = ny,
        z = 0,
        danger = 0,
        tags = { SAFE = true, WILDERNESS = true },
        resourcePotential = { food = 15, water = 15 },
        synthesized = true,
    }, "far_migration_synthesized"
end

function Director.CalculateTravelHours(group, target, options)
    options = type(options) == "table" and options or {}
    local dist = distanceBetween(group and group.location, target)
    local profile = Director.GetMobilityProfile(group and group.groupType)
    local fatigue = clamp(options.fatigue or 0, 0, 1)
    local fatigueMult = 1 - fatigue * 0.35
    local cond = TravelConditions and type(TravelConditions.Evaluate) == "function"
        and TravelConditions.Evaluate(options.envOverride) or nil
    local envMult = cond and tonumber(cond.speedMultiplier) or 1.0
    local baseSpeed = tonumber(options.baseSpeed) or tonumber(profile.speedTilesPerHour) or Director.DEFAULT_BASE_SPEED
    local speed = math.max(1, baseSpeed * fatigueMult * envMult)
    local minHours = tonumber(options.minHours) or 0.25
    local maxHours = tonumber(options.maxHours) or 72
    return clamp(dist / speed, minHours, maxHours), dist
end

function Director.NotifyArrived(group, location, nowHours, context)
    local ids = {}
    for id in pairs(Director.arrivalHandlers) do ids[#ids + 1] = id end
    PCUtil.sort(ids, sortTextAsc)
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

-- Register canonical Core built-in destination scorers (idempotent).
function Director.InstallBuiltinScorers()
    Director.RegisterScorer("core.resources", {
        priority = 10,
        score = function(ctx)
            if type(ctx.resourceValueFn) == "function" then
                local val, needs = ctx.resourceValueFn(ctx.group, ctx.location)
                return (tonumber(val) or 0) * (tonumber(ctx.profile.resourceWeight) or 1.0), needs
            end
            local pot = type(ctx.location.resourcePotential) == "table"
                and ctx.location.resourcePotential or {}
            local sum = (tonumber(pot.food) or 0) + (tonumber(pot.water) or 0)
                + (tonumber(pot.medical) or 0) + (tonumber(pot.supplies) or 0)
            return (sum * 0.4) * (tonumber(ctx.profile.resourceWeight) or 1.0)
        end,
    })

    Director.RegisterScorer("core.distance", {
        priority = 15,
        score = function(ctx)
            return -(tonumber(ctx.distance) or 0) / 10 * (tonumber(ctx.profile.distanceWeight) or 0.08)
        end,
    })

    Director.RegisterScorer("core.danger", {
        priority = 20,
        score = function(ctx)
            return -(tonumber(ctx.location.danger) or 0) * (tonumber(ctx.profile.dangerWeight) or 1.1)
        end,
    })

    Director.RegisterScorer("core.unvisited", {
        priority = 25,
        score = function(ctx)
            local visited = type(ctx.group.visited) == "table" and ctx.group.visited or nil
            if visited and visited[ctx.location.id] then return 0 end
            return tonumber(ctx.profile.unvisitedBonus) or 22
        end,
    })

    Director.RegisterScorer("core.tags", {
        priority = 30,
        score = function(ctx)
            local weights = type(ctx.profile.tagWeights) == "table" and ctx.profile.tagWeights or nil
            local tags = type(ctx.location.tags) == "table" and ctx.location.tags or nil
            if not weights or not tags then return 0 end
            local sum = 0
            for tag, enabled in pairs(tags) do
                if enabled == true and weights[tag] ~= nil then
                    sum = sum + (tonumber(weights[tag]) or 0)
                end
            end
            return sum
        end,
    })

    Director.RegisterScorer("core.scavenge_depletion", {
        priority = 35,
        score = function(ctx)
            local val = -(tonumber(ctx.location.scavengedLevel) or 0) * 0.65
            if ScavengeLedger and type(ScavengeLedger.GetDepletion) == "function"
                and ctx.location.type ~= "SETTLEMENT"
            then
                local dep = ScavengeLedger.GetDepletion(
                    ctx.location.x, ctx.location.y, ctx.worldAgeHours
                )
                if dep >= (ScavengeLedger.EXHAUSTED_THRESHOLD or 0.9) then
                    val = val - 180
                elseif dep > 0 then
                    val = val - (dep * 90)
                end
            end
            return val
        end,
    })

    Director.RegisterScorer("core.recent_threat", {
        priority = 40,
        score = function(ctx)
            local avoided = type(ctx.group.recentAvoidedLocations) == "table"
                and ctx.group.recentAvoidedLocations[ctx.location.id] or 0
            return (tonumber(avoided) or 0) > ctx.worldAgeHours and -250 or 0
        end,
    })

    Director.RegisterScorer("core.mission_and_home", {
        priority = 45,
        score = function(ctx)
            local g = ctx.group
            local loc = ctx.location
            local homeID = g.homeCommunityId or g.homeCommunityID
            local locCID = loc.communityId or loc.communityID
            if homeID and (tonumber(g.carriedSupplies) or 0) >= 24
                and (loc.type == "SETTLEMENT" or locCID == homeID)
            then
                return 120
            end
            if g.mission == "RETURN_HOME" and homeID and loc.type == "SETTLEMENT" then
                return 40
            end
            if g.mission == "REST" and type(loc.tags) == "table" and loc.tags.SAFE == true then
                return 30
            end
            if loc.type == "SETTLEMENT" and (tonumber(ctx.profile.settlementPreference) or 0) ~= 0 then
                return tonumber(ctx.profile.settlementPreference) or 0
            end
            return 0
        end,
    })

    Director.RegisterScorer("core.looter_raid", {
        priority = 50,
        scope = { locationType = "SETTLEMENT" },
        score = function(ctx)
            if Diplomacy and type(Diplomacy.IsLooterType) == "function"
                and Diplomacy.IsLooterType(ctx.group.groupType)
            then
                return 65
            end
            return 0
        end,
    })

    Director.RegisterScorer("core.trader_shortage_demand", {
        priority = 55,
        scope = { locationType = "SETTLEMENT" },
        score = function(ctx)
            local upType = string.upper(tostring(ctx.group.groupType or ""))
            if upType ~= "TRADER" and upType ~= "CARAVAN" then return 0 end
            if not (CorridorGraph and CorridorGraph.State and CorridorGraph.State.anchors) then
                return 0
            end
            local loc = ctx.location
            local cid = loc.communityId or loc.communityID
                or (type(loc.sourceSite) == "table" and loc.sourceSite.occupantCommunityID)
            local anchor = cid and CorridorGraph.State.anchors[tostring(cid)] or nil
            if not anchor then return 0 end
            if anchor.demandLevel == "critical" then return 140 end
            if anchor.demandLevel == "shortage" then return 85 end
            return 0
        end,
    })

    Director.RegisterScorer("core.desperation", {
        priority = 60,
        score = function(ctx)
            if Diplomacy and type(Diplomacy.ComputeDesperation) == "function" then
                local desp = Diplomacy.ComputeDesperation(ctx.group)
                if desp >= (Diplomacy.DESPERATION_HOSTILE_THRESHOLD or 0.75) then
                    local pot = type(ctx.location.resourcePotential) == "table"
                        and ctx.location.resourcePotential or {}
                    local sum = (tonumber(pot.food) or 0) + (tonumber(pot.water) or 0)
                    return sum * 0.25
                end
            end
            return 0
        end,
    })
end

function Director.ResetForTests()
    Director.locationProviders = {}
    Director.scorers = {}
    Director.mobilityProfiles = {}
    Director.arrivalHandlers = {}
    Director.lastEvaluations = {}
    Director.InstallBuiltinScorers()
    Director.revision = Director.revision + 1
end

Director.InstallBuiltinScorers()

return Director
