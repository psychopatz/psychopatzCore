-- Consolidated PsychopatzCore domain test suite: world_survivors/survivor_world_core (11 cases)
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("world_survivors.survivor_world_core", function()
    T.test("survivor_world_3tier_and_ledger", function()
        local root = debug.getinfo(1, "S").source:match("^@?(.*)/tests/") or "."
        package.path = root .. "/Contents/mods/PsychopatzCore/" .. T.runtime("PsychopatzCore") .. "/media/lua/shared/?.lua;" .. "/Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;"
            .. root .. "/Contents/mods/PsychopatzCore/" .. T.runtime() .. "/media/lua/shared/?.lua;"
            .. root .. "/Contents/mods/PsychopatzCore/" .. T.runtime() .. "/media/lua/client/?.lua;"
            .. package.path

        local CorridorGraph = require
            "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldCorridorGraph"
        local RoutePlanner = require
            "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldRoutePlanner"
        local ScavengeLedger = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldScavengeLedger"
        local Bootstrap = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldBootstrap"
        local TravelConditions = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldTravelConditions"
        local GroupJourney = require
            "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldGroupJourney"

        -- 1. ScavengeLedger: 7-day (168h) lazy regen, smart 64-entry eviction & snapshot round-trip.
        ScavengeLedger.Reset()
        local k1 = ScavengeLedger.PackClusterKey(1000, 1000)
        local d1 = ScavengeLedger.RecordScavengeByKey(k1, 0.90, 10.0)
        assert(d1 >= 0.89 and ScavengeLedger.IsExhaustedByKey(k1, 10.0), "cluster should be exhausted at t=10")

        -- Halfway through 7 days (84h later): 0.90 - 0.50 = 0.40 (no longer exhausted)
        local halfDep = ScavengeLedger.GetDepletionByKey(k1, 94.0)
        assert(halfDep > 0.35 and halfDep < 0.45, "expected ~0.40 depletion at +84h, got " .. tostring(halfDep))
        assert(not ScavengeLedger.IsExhaustedByKey(k1, 94.0), "should no longer be exhausted at +84h")

        -- Full 7 days (168h later): self-prunes to 0 on read
        local fullDep = ScavengeLedger.GetDepletionByKey(k1, 178.0)
        assert(fullDep == 0, "expected 0 depletion at +168h, got " .. tostring(fullDep))
        assert(ScavengeLedger.State.count == 0, "healed entry should self-delete on read")

        -- Smart eviction at MAX_ENTRIES = 64: lowest depletion gets evicted, freshly stripped survives.
        ScavengeLedger.Reset()
        local weakKey = ScavengeLedger.PackClusterKey(0, 0)
        ScavengeLedger.RecordScavengeByKey(weakKey, 0.15, 100.0)
        for i = 1, 63 do
            ScavengeLedger.RecordScavengeByKey(ScavengeLedger.PackClusterKey(i * 40, 0), 0.95, 100.0)
        end
        assert(ScavengeLedger.State.count == 64, "expected 64 entries before overflow")
        local freshKey = ScavengeLedger.PackClusterKey(999 * 40, 0)
        ScavengeLedger.RecordScavengeByKey(freshKey, 0.95, 100.0)
        assert(ScavengeLedger.State.count == 64, "count must remain capped at 64")
        assert(ScavengeLedger.GetDepletionByKey(weakKey, 100.0) == 0, "weakest entry should be evicted")
        assert(ScavengeLedger.GetDepletionByKey(freshKey, 100.0) >= 0.90, "freshly stripped entry must survive")

        local snap = ScavengeLedger.ExportSnapshot(100.0)
        ScavengeLedger.Reset()
        assert(ScavengeLedger.RestoreSnapshot(snap, 100.0), "snapshot restore should succeed")
        assert(ScavengeLedger.GetDepletionByKey(freshKey, 100.0) >= 0.90, "restored entry must match")

        -- 2. 3-Tier Map-Agnostic CorridorGraph (Urban Nav + Building POIs + Wilderness Fallback).
        local function makeZone(ztype, x, y, w, h)
            return {
                getType = function() return ztype end,
                getX = function() return x end,
                getY = function() return y end,
                getWidth = function() return w end,
                getHeight = function() return h end,
            }
        end

        local function makeBuilding(x, y, w, h)
            return {
                getX = function() return x end,
                getY = function() return y end,
                getW = function() return w end,
                getH = function() return h end,
            }
        end

        -- Sector (0,0) = urban town with Nav roads + 2 distinct house clusters.
        -- Sector (5,5) = pure wilderness (0 Nav, 0 buildings) -> Tier 3 wilderness clearings!
        local navZones = {
            makeZone("Nav", 60, 120, 180, 10),
            makeZone("Nav", 150, 40, 10, 180),
        }
        local buildings = {
            makeBuilding(90, 90, 12, 12),   -- House cluster A
            makeBuilding(210, 170, 14, 14), -- House cluster B
        }

        _G.getWorld = function()
            return {
                getMetaGrid = function()
                    return {
                        getZonesIntersecting = function(_, minX, minY, _, w, h)
                            local hits = {}
                            for i = 1, #navZones do
                                local z = navZones[i]
                                if z:getX() >= minX and z:getX() < minX + w
                                    and z:getY() >= minY and z:getY() < minY + h
                                then
                                    hits[#hits + 1] = z
                                end
                            end
                            return {
                                size = function() return #hits end,
                                get = function(_, idx) return hits[idx + 1] end,
                            }
                        end,
                        getCellData = function(_, cx, cy)
                            return {
                                getBuildingsIntersecting = function(_, minX, minY, w, h, outList)
                                    for i = 1, #buildings do
                                        local b = buildings[i]
                                        local bqx = math.floor(b:getX() / 256)
                                        local bqy = math.floor(b:getY() / 256)
                                        if bqx == cx and bqy == cy
                                            and b:getX() >= minX and b:getX() < minX + w
                                            and b:getY() >= minY and b:getY() < minY + h
                                        then
                                            if type(outList.add) == "function" then
                                                outList:add(b)
                                            else
                                                outList[#outList + 1] = b
                                            end
                                        end
                                    end
                                end,
                            }
                        end,
                    }
                end,
            }
        end

        CorridorGraph.Reset()
        RoutePlanner.ClearCache()
        ScavengeLedger.Reset()
        CorridorGraph.SetWorldSeed(777)

        local urbanSec = CorridorGraph.EnsureSector(0, 0)
        local hasNav, hasPOI = false, false
        for i = 1, #urbanSec.nodes do
            if urbanSec.nodes[i].kind == "nav" then hasNav = true end
            if urbanSec.nodes[i].kind == "poi" then hasPOI = true end
        end
        assert(hasNav and hasPOI, "urban sector should contain both Nav road and building POI nodes")

        local wildSec = CorridorGraph.EnsureSector(5, 5)
        local wildCount = 0
        for i = 1, #wildSec.nodes do
            if wildSec.nodes[i].kind == "wilderness" then wildCount = wildCount + 1 end
        end
        assert(wildCount >= 4, "pure wilderness sector should generate deterministic trail/clearing nodes")

        -- 3. House-to-house branching via SelectNextScavengePOI: exhausting House A branches to House B!
        local firstPOI = RoutePlanner.SelectNextScavengePOI(95, 95, {
            minDistance = 0,
            maxDistance = 300,
            sectorRadius = 0,
            worldAgeHours = 50.0,
        })
        assert(firstPOI and firstPOI.kind == "poi", "expected House A POI selected")
        ScavengeLedger.RecordScavengeByKey(firstPOI.poiKey, 0.95, 50.0)
        local secondPOI = RoutePlanner.SelectNextScavengePOI(95, 95, {
            minDistance = 0,
            maxDistance = 300,
            sectorRadius = 0,
            worldAgeHours = 50.0,
        })
        assert(secondPOI and secondPOI.id ~= firstPOI.id, "exhausted POI must be skipped so scavenger branches out")

        -- 4. Pit-stop waypoint tagging on planned corridor route.
        local pitRoute, pitReason = RoutePlanner.PlanRoute(
            { x = 65, y = 125, z = 0 },
            { x = 215, y = 175, z = 0 },
            { archetype = "SCAVENGER", includePitStops = true, maxPitStops = 2, worldAgeHours = 50.0 }
        )
        assert(pitReason == "corridor_planned", "expected corridor_planned, got " .. tostring(pitReason))
        assert(pitRoute.totalWaitHours >= 0, "route should normalize waitHours cleanly")

        -- 5. Tier-1 Player & AI Settlement 800-tile spatial hash check.
        CorridorGraph.RegisterSettlementNode("player_base_1", 1000, 1000, 0, { owner = "player" })
        assert(CorridorGraph.HasSettlementWithin(1300, 1000, 400), "300 tiles should be within 400-tile hard spacing")
        assert(not CorridorGraph.HasSettlementWithin(1500, 1000, 400), "500 tiles should be outside 400-tile hard spacing")

        -- 6. Bootstrap starter settlements respect 450-tile minimum spacing.
        local plan, err = Bootstrap.BuildPlan({
            worldSeed = 12345,
            anchor = { x = 10000, y = 10000, z = 0 },
        })
        assert(plan, err)
        assert(#plan.communities >= 5, "expected at least 5 starter communities, got " .. tostring(#plan.communities))
        for i = 1, #plan.communities do
            for j = i + 1, #plan.communities do
                local a = plan.communities[i].location and (plan.communities[i].location.position or plan.communities[i].location)
                local b = plan.communities[j].location and (plan.communities[j].location.position or plan.communities[j].location)
                local dx, dy = a.x - b.x, a.y - b.y
                local d = math.sqrt(dx * dx + dy * dy)
                assert(d >= 449, "starter settlements must be >= 450 tiles apart, got " .. tostring(d))
            end
        end

        -- 7. Archetype-aware night camping & shelterAnchor preservation during waiting.
        local traderNight = TravelConditions.EvaluateForArchetype("TRADER", { timeOfDay = 22.0, rainIntensity = 0 })
        assert(traderNight.shouldCampNight == true and traderNight.shouldSeekShelter == true,
            "traders must camp on clear nights")
        assert(math.abs(traderNight.recommendedWaitHours - 7.5) < 0.01,
            "expected 7.5h until dawn from 22:00, got " .. tostring(traderNight.recommendedWaitHours))

        local looterNight = TravelConditions.EvaluateForArchetype("LOOTER", { timeOfDay = 22.0, rainIntensity = 0 })
        assert(looterNight.shouldCampNight == false and looterNight.shouldSeekShelter == false,
            "looters must stay nocturnal on clear nights")

        local campJourney = assert(GroupJourney.New("g_camp_test", {
            origin = { x = 100, y = 100, z = 0 },
            destination = { x = 400, y = 100, z = 0 },
            speed = 50,
            directRoute = true,
        }, 10.0))
        GroupJourney.SetShelterWait(campJourney, 4.0, { x = 145, y = 135, z = 0, kind = "building" }, "night_camp")
        local midWait = assert(GroupJourney.Advance(campJourney, 12.0))
        assert(midWait.state == "waiting", "should remain waiting at +2h")
        assert(midWait.x == 145 and midWait.y == 135,
            "shelterAnchor position must be preserved while waiting, got " .. tostring(midWait.x) .. "," .. tostring(midWait.y))
        local afterDawn = assert(GroupJourney.Advance(midWait, 15.0))
        assert(afterDawn.state == "en_route" and afterDawn.shelterAnchor == nil,
            "shelterAnchor must clear when wait ends and journey resumes")

        -- 8. Actor-agnostic StepTowardCorridor: follows corridor waypoints & diverges off-trail.
        local sx, sy, _, stepCache, stepReason = RoutePlanner.StepTowardCorridor(
            nil,
            { x = 65, y = 125, z = 0 },
            { x = 215, y = 175, z = 0 },
            { archetype = "COLONIST", minCorridorDistance = 40 }
        )
        assert(stepReason == "corridor_waypoint" and stepCache ~= nil,
            "expected corridor_waypoint when far on road, got " .. tostring(stepReason))
        -- When close (< 40 tiles), seamlessly diverges straight to destination.
        local dx, dy, _, closeCache, closeReason = RoutePlanner.StepTowardCorridor(
            stepCache,
            { x = 195, y = 170, z = 0 },
            { x = 215, y = 175, z = 0 },
            { archetype = "COLONIST", minCorridorDistance = 40 }
        )
        assert(closeReason == "direct_close" and dx == 215 and dy == 175 and closeCache == nil,
            "expected direct_close divergence near target")

        print("PASS psychopatz_survivor_world_3tier_and_ledger_smoke")
    end)

    T.test("survivor_world_bootstrap_server", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.installMemoryStorage()

        local VERSIONED_SERVER =
            T.layerRoot("runtime_server")
        local VERSIONED_SHARED =
            T.layerRoot("runtime_shared")
        local COMMON_SHARED =
            T.layerRoot("common_shared")
        package.path = VERSIONED_SERVER .. "?.lua;"
            .. VERSIONED_SHARED .. "?.lua;"
            .. COMMON_SHARED .. "?.lua;"
            .. package.path

        isClient = function() return false end
        isServer = function() return false end

        local roots = {}
        ModData = {
            getOrCreate = function(key)
                roots[key] = roots[key] or {}
                return roots[key]
            end,
            get = function(key) return roots[key] end,
        }

        local callbacks = {}
        local function event(name)
            return {
                Add = function(callback) callbacks[name] = callback end,
            }
        end
        Events = {
            OnInitGlobalModData = event("init"),
            OnSave = event("save"),
            OnServerStarted = event("server_started"),
            OnCreatePlayer = event("create_player"),
        }

        local player = {
            getX = function() return 100 end,
            getY = function() return 200 end,
            getZ = function() return 0 end,
        }
        getSpecificPlayer = function() return player end
        getGameTime = function()
            return { getWorldAgeHours = function() return 4 end }
        end

        local Server = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldBootstrapServer"
        assert(Server.EnsureRuntime, "Core bootstrap server API missing")
        assert(callbacks.server_started, "OnServerStarted hook missing")
        assert(callbacks.create_player, "OnCreatePlayer hook missing")

        local registry, reason = Server.EnsureRuntime()
        assert(registry, reason)
        assert(reason == "bootstrapped" or reason == "existing", reason)
        local counts = registry:Counts()
        assert(counts.communities > 0, "Core bootstrap created no communities")
        assert(counts.groups > 0, "Core bootstrap created no groups")
        assert(Server.LastStatus and Server.LastStatus.active == true,
            "Core bootstrap status was not recorded")

        local sameRegistry = Server.EnsureRuntime()
        assert(sameRegistry == registry,
            "repeated Core bootstrap replaced the runtime registry")

        print("psychopatz_survivor_world_bootstrap_server_smoke: PASS")
    end)

    T.test("survivor_world_bootstrap", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local COMMON = T.layerRoot("common_shared")
        package.path = COMMON .. "?.lua;" .. package.path

        local Bootstrap = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldBootstrap"
        local Registry = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldRegistry"
        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"

        local function same(left, right)
            if type(left) ~= type(right) then return false end
            if type(left) ~= "table" then return left == right end
            for key, value in pairs(left) do
                if not same(value, right[key]) then return false end
            end
            for key in pairs(right) do
                if left[key] == nil then return false end
            end
            return true
        end

        local request = {
            seedString = "bootstrap-fixture",
            anchor = { x = 8000, y = 9000, z = 0 },
            communityCount = 3,
            groupCount = 3,
            source = "WORLD_POPULATION_BOOTSTRAP",
        }

        local abstractPlan = assert(Bootstrap.BuildPlan(request))
        local hoomansPlan = assert(Bootstrap.BuildPlan({
            seedString = request.seedString,
            anchor = request.anchor,
            communityCount = request.communityCount,
            groupCount = request.groupCount,
            source = request.source,
            adopter = "ProjectHoomans",
        }))
        assert(same(abstractPlan, hoomansPlan),
            "adopter presence must not change canonical bootstrap plan")

        assert(#abstractPlan.communities == 3, "community count")
        assert(#abstractPlan.groups == 3, "group count")
        assert(abstractPlan.communities[1].factionArchetypeID == "settler",
            "Core bootstrap uses its provider-neutral default archetype")
        assert(abstractPlan.groups[1].groupType ~= "CARAVAN",
            "Core bootstrap does not invent a Dynamic Trading caravan")

        local traderPlan = assert(Bootstrap.BuildPlan({
            seedString = request.seedString,
            anchor = request.anchor,
            communityCount = request.communityCount,
            groupCount = request.groupCount,
            source = request.source,
            primaryArchetypeID = "DT.trader",
            primaryGroupCount = 2,
            primaryGroupType = "CARAVAN",
            primaryMission = "TRADE",
        }))
        assert(traderPlan.communities[1].factionArchetypeID == "DT.trader",
            "an adopter may opt into its canonical trader profile")
        assert(traderPlan.groups[1].groupType == "CARAVAN"
            and traderPlan.groups[2].groupType == "CARAVAN",
            "an adopter controls its primary caravan groups")
        assert(traderPlan.groups[1].factionID
            == traderPlan.communities[1].factionID,
            "adopter caravan shares its requested primary faction")

        local world = assert(Registry.new({
            worldSeed = abstractPlan.worldSeed,
        }))
        local actorRegistry = Actors.NewRegistry()
        local result, reason = Bootstrap.Commit(
            world,
            abstractPlan,
            actorRegistry
        )
        assert(result, reason)
        local counts = world:Counts()
        assert(counts.communities == 3, "committed communities")
        assert(counts.groups == 3, "committed groups")
        assert(counts.locations >= 3, "committed locations")
        assert(counts.factions >= 3, "committed factions")

        local primary = abstractPlan.groups[1]
        local group = assert(world:GetGroup(primary.groupID))
        assert(group.homeCommunityID
            == abstractPlan.communities[1].communityID,
            "group home community")
        assert(#group.memberActorIDs == #primary.memberActorIDs,
            "group membership")

        for _, actorID in ipairs(primary.memberActorIDs) do
            local actor = assert(actorRegistry:Get(actorID),
                "bootstrap actor missing " .. actorID)
            assert(actor.personalInventory
                and actor.personalInventory.mode == "SEED_ONLY",
                "untouched abstract actor must remain SEED_ONLY")
            local affiliation = actor.extensions
                and actor.extensions[Bootstrap.AFFILIATION_EXTENSION]
            assert(affiliation and affiliation.groupID == primary.groupID,
                "actor group affiliation extension")
        end

        local population = world:GetPopulation()
        assert(population.bootstrapCompleted == true,
            "bootstrap completion flag")
        assert(population.starterCommunityID
            == abstractPlan.communities[1].communityID,
            "starter community")

        local replay = assert(Registry.new({
            worldSeed = abstractPlan.worldSeed,
        }))
        local replayActors = Actors.NewRegistry()
        assert(Bootstrap.Commit(replay, hoomansPlan, replayActors))
        assert(same(world:Snapshot(), replay:Snapshot()),
            "same plan must commit byte-equivalent canonical world")

        local incremental = assert(Registry.new({
            worldSeed = abstractPlan.worldSeed,
        }))
        local incrementalActors = Actors.NewRegistry()
        local incrementalCommunity = assert(Bootstrap.CommitCommunityPlan(
            incremental,
            assert(abstractPlan.communities[1]),
            incrementalActors
        ))
        assert(incrementalCommunity.id == abstractPlan.communities[1].communityID,
            "incremental community commit identity")
        assert(incremental:Counts().communities == 1,
            "incremental community commit count")
        assert(incrementalActors:Get(abstractPlan.communities[1].leaderActorID),
            "incremental community actor")

        print("psychopatz_survivor_world_bootstrap_smoke: PASS")
    end)

    T.test("survivor_world_corridor_route", function()
        local root = debug.getinfo(1, "S").source:match("^@?(.*)/tests/") or "."
        package.path = root .. "/Contents/mods/PsychopatzCore/" .. T.runtime("PsychopatzCore") .. "/media/lua/shared/?.lua;" .. "/Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;"
            .. root .. "/Contents/mods/PsychopatzCore/" .. T.runtime() .. "/media/lua/shared/?.lua;"
            .. root .. "/Contents/mods/PsychopatzCore/" .. T.runtime() .. "/media/lua/client/?.lua;"
            .. package.path

        local CorridorGraph = require
            "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldCorridorGraph"
        local RoutePlanner = require
            "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldRoutePlanner"
        local GroupJourney = require
            "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldGroupJourney"

        -- 1. Graceful fallback when MetaGrid is unavailable.
        CorridorGraph.Reset()
        local directRoute, directReason = RoutePlanner.PlanRoute(
            { x = 100, y = 100, z = 0 },
            { x = 250, y = 100, z = 0 }
        )
        assert(directReason == "direct_no_corridors", "expected direct_no_corridors, got " .. tostring(directReason))
        assert(#directRoute.points == 2, "direct fallback should have 2 points")

        -- 2. Mock IsoMetaGrid with L-shaped Nav road strips across sector (0,0).
        local function makeZone(ztype, x, y, w, h)
            return {
                getType = function() return ztype end,
                getX = function() return x end,
                getY = function() return y end,
                getWidth = function() return w end,
                getHeight = function() return h end,
            }
        end

        local navZones = {
            makeZone("Nav", 100, 100, 120, 10), -- horizontal street y=105, x=100..220
            makeZone("Nav", 210, 100, 10, 120), -- vertical street x=215, y=100..220
            makeZone("Vegitation", 140, 140, 50, 50), -- ignored non-Nav zone
        }

        _G.getWorld = function()
            return {
                getMetaGrid = function()
                    return {
                        getZonesIntersecting = function(_, minX, minY, _, w, h)
                            local hits = {}
                            for i = 1, #navZones do
                                local z = navZones[i]
                                local zx, zy = z:getX(), z:getY()
                                if zx >= minX - 20 and zx <= minX + w + 20
                                    and zy >= minY - 20 and zy <= minY + h + 20
                                then
                                    hits[#hits + 1] = z
                                end
                            end
                            return {
                                size = function() return #hits end,
                                get = function(_, idx) return hits[idx + 1] end,
                            }
                        end,
                    }
                end,
            }
        end

        CorridorGraph.Reset()
        CorridorGraph.SetWorldSeed(424242)
        local secA = CorridorGraph.EnsureSector(0, 0)
        assert(#secA.nodes >= 3, "expected Nav street nodes extracted from MetaGrid")
        assert(#secA.edges >= 2, "expected street corridor edges")

        -- Determinism check: resetting with same world seed produces identical node IDs.
        local idsA = {}
        for i = 1, #secA.nodes do idsA[i] = secA.nodes[i].id end
        CorridorGraph.ClearCache()
        local secB = CorridorGraph.EnsureSector(0, 0)
        assert(#secB.nodes == #idsA, "deterministic node count")
        for i = 1, #idsA do
            assert(secB.nodes[i].id == idsA[i], "deterministic node ordering at " .. tostring(i))
        end

        -- 3. Dynamic settlement registration links into street graph.
        local sNode = CorridorGraph.RegisterSettlementNode("settlement_alpha", 225, 225, 0)
        assert(sNode and sNode.kind == "settlement", "settlement node registered")

        -- 4. GroupJourney.New automatically plans a street-following polyline.
        local journey, jErr = GroupJourney.New("group_traders_1", {
            origin = { x = 95, y = 105, z = 0 },
            destination = { x = 225, y = 225, z = 0 },
            speed = 50,
            seed = 424242,
        }, 10.0)
        assert(journey, jErr)
        assert(#journey.route.points >= 4, "expected multi-waypoint street route, got " .. tostring(#journey.route.points))

        local hasStreetOrSettlement = false
        for i = 1, #journey.route.points do
            local tag = journey.route.points[i].tag
            if tag == "street_node" or tag == "settlement_node" then
                hasStreetOrSettlement = true
            end
        end
        assert(hasStreetOrSettlement, "route should include street/settlement waypoint tags")

        -- 5. Debug snapshot bounded and populated.
        local snap = CorridorGraph.GetDebugSnapshot()
        assert(snap.sectorCount == 1 and #snap.nodes >= 4 and #snap.edges >= 3, "debug snapshot populated")

        print("PASS psychopatz_survivor_world_corridor_route_smoke")
    end)

    T.test("survivor_world_emergent_materializer", function()
        local root = debug.getinfo(1, "S").source:match("^@?(.*)/tests/") or "."
        package.path = root .. "/Contents/mods/PsychopatzCore/" .. T.runtime("PsychopatzCore") .. "/media/lua/shared/?.lua;" .. "/Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;"
            .. root .. "/Contents/mods/PsychopatzCore/" .. T.runtime() .. "/media/lua/shared/?.lua;"
            .. package.path

        local SurvivorWorld = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        local WorldEvents = SurvivorWorld.Events
        local Materializer = SurvivorWorld.EventMaterializer
        local CorridorGraph = SurvivorWorld.CorridorGraph
        local Diplomacy = SurvivorWorld.Diplomacy
        local SettlementOps = SurvivorWorld.SettlementOps

        -- Mock PZ cell & player for materializer verification.
        local spawnedLog = {}
        _G.getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return { x = x, y = y, z = z }
                end,
            }
        end
        local player = { getX = function() return 1000 end, getY = function() return 1000 end }

        -- 1. Modular EventMaterializer: blueprints, tag matching, priority, custom radius & cleanup.
        WorldEvents.Reset()
        Materializer.Reset()
        Materializer.RegisterDefaultBlueprints()
        Materializer.ItemSpawner = function(_, itemType)
            spawnedLog[#spawnedLog + 1] = itemType
            return true
        end

        -- Built-in CAMP_REMAINS blueprint materializes automatically on player approach.
        WorldEvents.Publish({
            id = "camp_1",
            kind = "CAMP_REMAINS",
            x = 1010,
            y = 1010,
            z = 0,
            ttlHours = 12,
        }, 10.0)
        local matCount = Materializer.PumpNearPlayers({ player }, 55, 10.5, 4)
        assert(matCount == 1, "expected CAMP_REMAINS blueprint to materialize")
        assert(#spawnedLog >= 1, "expected blueprint to spawn camp clue items")

        -- Custom third-party mod registers tag-matched descriptor with priority & cleanup hook.
        local customMaterialized = false
        local customCleaned = false
        Materializer.Register("future_mod:roadblock", {
            ownerMod = "FutureWorldEventsMod",
            tag = "custom_roadblock",
            priority = 90,
            radius = 80,
            canMaterialize = function(ev) return ev.severity >= 2 end,
            materialize = function()
                customMaterialized = true
                return true, { spawned = "barricade" }
            end,
            cleanup = function()
                customCleaned = true
            end,
        })

        WorldEvents.Publish({
            id = "rb_1",
            kind = "MILITARY_CHECKPOINT",
            ownerMod = "FutureWorldEventsMod",
            x = 1065,
            y = 1000,
            z = 0,
            severity = 3,
            tags = { custom_roadblock = true },
            ttlHours = 6,
        }, 10.0)
        -- Default pump radius is 55, but handler's custom radius is 80 so 65 tiles triggers!
        local mat2 = Materializer.PumpNearPlayers({ player }, 55, 11.0, 4)
        assert(mat2 == 1 and customMaterialized == true, "custom tag-matched handler should materialize at 65 tiles")

        -- Expiring the event automatically dispatches the registered cleanup hook!
        WorldEvents.PruneExpired(20.0)
        assert(customCleaned == true, "cleanup hook must fire when materialized event expires")

        assert(Materializer.UnregisterByOwner("FutureWorldEventsMod") == 1, "UnregisterByOwner should remove mod handlers")

        -- 2. Core CorridorGraph lazy-decaying trafficHeat & settlement demand signals.
        CorridorGraph.Reset()
        CorridorGraph.RecordTrafficHeat(2000, 2000, 2.5, 10.0)
        assert(CorridorGraph.GetTrafficHeat(2000, 2000, 10.0) >= 2.4, "heat should be recorded")
        local hot = CorridorGraph.FindHottestCorridorPoint(2200, 2000, 600, 10.0)
        assert(hot and hot.heat >= 2.4, "Looter should find hottest active supply corridor")
        -- After 48h * 3 = 144h, heat decays to 0 cleanly.
        assert(CorridorGraph.GetTrafficHeat(2000, 2000, 200.0) == 0, "heat must lazily decay to 0")

        CorridorGraph.RegisterSettlementNode("s_needy", 3000, 3000, 0, { owner = "ai" })
        CorridorGraph.UpdateSettlementState("s_needy", { foodRatio = 0.15, waterRatio = 0.40, demandLevel = "shortage" })
        local needy = CorridorGraph.FindSettlementsByDemand(3100, 3000, 800, true)
        assert(#needy == 1 and needy[1].anchorId == "s_needy", "Caravans should find shortage settlements")

        -- 3. Core Diplomacy: relational & desperation-driven hostility (not hardcoded to LOOTER).
        local wellFedRefugee = { groupType = "REFUGEE", factionId = "f_ref", resources = { food = 40, water = 40 } }
        local starvingRefugee = { groupType = "REFUGEE", factionId = "f_ref2", resources = { food = 2, water = 2 }, needs = { morale = 0.15 } }
        local trader = { groupType = "TRADER", factionId = "f_trd", resources = { food = 50, water = 50 } }
        local looter = { groupType = "LOOTER", factionId = "f_loot" }
        local settlement = { type = "SETTLEMENT", factionId = "f_set" }

        local s1, h1 = Diplomacy.EvaluateEncounterStance(wellFedRefugee, trader, 0)
        assert(s1 == "NEUTRAL" and h1 == false, "well-fed neutral refugee should be peaceful")

        local s2, h2, r2 = Diplomacy.EvaluateEncounterStance(starvingRefugee, trader, 0)
        assert(s2 == "DESPERATE_HOSTILE" and h2 == true and r2 == "desperation_flip",
            "starving refugee should flip into desperate hostility")

        local s3, h3, r3 = Diplomacy.EvaluateEncounterStance(wellFedRefugee, trader, -50)
        assert(s3 == "HOSTILE" and h3 == true and r3 == "faction_hostility",
            "hostile-relation refugee must be hostile regardless of archetype label")

        local s4, h4, r4 = Diplomacy.EvaluateEncounterStance(looter, settlement, 0)
        assert(s4 == "RAID_HOSTILE" and h4 == true and r4 == "looter_predation",
            "looter encountering settlement must trigger RAID_HOSTILE")

        -- 4. Core SettlementOps: grounded raid outcomes, 24h cooldown, player-base protection & trader barter.
        local playerBase = { id = "pbase_1", owner = "player", resources = { food = 50, water = 50 } }
        local pRaid, pReason = SettlementOps.ResolveRaid({
            attacker = looter,
            community = playerBase,
            attackerPower = 999,
            defenderPower = 10,
            nowHours = 10,
        })
        assert(pRaid and pRaid.outcome == "PLAYER_BASE_PERIMETER_WARNING" and pRaid.autoResolved == false,
            "player base must never be auto-wiped off-camera: " .. tostring(pReason))
        assert(playerBase.resources.food == 50, "player base supplies must be untouched off-camera")

        -- Strong fortified AI settlement repels weak looter squad.
        local strongAI = {
            id = "ai_fort",
            population = 7,
            fortificationLevel = 1.0,
            resources = { food = 40, water = 40, medical = 16, ammo = 35, materials = 24, weapons = 21 },
        }
        local repelled = assert(SettlementOps.ResolveRaid({
            attacker = { id = "g_weak", resources = { food = 0, water = 0, medical = 0, ammo = 0, materials = 0, weapons = 0 } },
            community = strongAI,
            attackerPower = 20,
            defenderPower = 40,
            nowHours = 10,
        }))
        assert(repelled.outcome == "REPELLED" and repelled.attackerShouldFlee == true and repelled.stolen.food == 0,
            "fortified settlement must repel weak raiders")
        -- 24h cooldown blocks immediate repeat raid.
        local blocked, cdReason = SettlementOps.ResolveRaid({
            attacker = { id = "g_weak2" },
            community = strongAI,
            attackerPower = 100,
            defenderPower = 10,
            nowHours = 12,
        })
        assert(blocked == nil and cdReason == "raid_cooldown_active", "24h raid cooldown must block chain raids")

        -- Overwhelming looter force scores DECISIVE_RAID and steals ~30% supplies.
        local weakAI = {
            id = "ai_weak",
            population = 3,
            resources = { food = 40, water = 40, medical = 8, ammo = 10, materials = 20, weapons = 6 },
        }
        local decisive = assert(SettlementOps.ResolveRaid({
            attacker = { id = "g_strong", resources = { food = 0, water = 0, medical = 0, ammo = 0, materials = 0, weapons = 0 } },
            community = weakAI,
            attackerPower = 90,
            defenderPower = 20,
            nowHours = 50,
        }))
        assert(decisive.outcome == "DECISIVE_RAID" and decisive.stolen.food >= 10,
            "overwhelming raiders should steal supplies on DECISIVE_RAID")

        -- Trader barter saves a starving AI settlement from collapse!
        local starvingAI = {
            id = "ai_starving",
            population = 4,
            starvationHours = 30,
            resources = { food = 2, water = 3, medical = 20, ammo = 25, materials = 30, weapons = 15 },
        }
        local traderGrp = { id = "g_caravan", groupType = "TRADER", resources = { food = 20, water = 20, materials = 10 } }
        local barter = assert(SettlementOps.ResolveTraderBarter(traderGrp, starvingAI, 60))
        assert(barter.traded == true and barter.savedFromStarvation == true,
            "caravan barter must rescue starving settlement")
        assert(starvingAI.resources.food >= 20 and starvingAI.starvationHours == 0,
            "settlement food must recover and starvationHours reset after caravan delivery")

        print("PASS psychopatz_survivor_world_emergent_materializer_smoke")
    end)

    T.test("survivor_world_events_hazards", function()
        -- Verify PsychopatzCore SurvivorWorld Events (ModData snapshot/restore, query,
        -- subscribe, TTL) and Hazards (threat providers + A* corridor roadblock routing).

        package.path = "./Contents/mods/PsychopatzCore/" .. T.runtime("PsychopatzCore") .. "/media/lua/shared/?.lua;" .. "./Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;"
            .. "./Contents/mods/PsychopatzCore/" .. T.runtime() .. "/media/lua/shared/?.lua;"
            .. package.path

        local SurvivorWorld = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        local Events = SurvivorWorld.Events
        local Hazards = SurvivorWorld.Hazards
        local CorridorGraph = SurvivorWorld.CorridorGraph
        local RoutePlanner = SurvivorWorld.RoutePlanner

        Events.Reset()
        Hazards.Reset()
        CorridorGraph.Reset()

        -- 1. Events Publish / Subscribe / QueryNear / Snapshot-Restore / TTL.
        local seen = {}
        Events.Subscribe("AIRDROP", function(ev, lifecycle)
            seen[#seen + 1] = ev.id .. ":" .. lifecycle
        end)

        local ev1 = assert(Events.Publish({
            id = "evt_airdrop_1",
            kind = "AIRDROP",
            ownerMod = "FutureEventsMod",
            x = 1200,
            y = 1400,
            radius = 60,
            ttlHours = 24,
            summary = "Supply crate dropped near West Point",
        }, 10.0))
        assert(ev1.id == "evt_airdrop_1", "published event id")
        assert(#seen == 1 and seen[1] == "evt_airdrop_1:published", "subscriber notified")

        local near = Events.QueryNear(1230, 1410, 50)
        assert(#near == 1 and near[1].id == "evt_airdrop_1", "QueryNear found airdrop")

        -- Simulate server restart: export -> reset -> restore.
        local snap = Events.ExportSnapshot()
        Events.Reset()
        assert(#Events.List() == 0, "events cleared after reset")
        local restored = Events.RestoreSnapshot(snap, 20.0)
        assert(restored == 1, "active event restored after reload")
        assert(Events.Get("evt_airdrop_1") ~= nil, "restored event readable")

        -- Advance past TTL (10 + 24 = 34) and prune.
        local pruned = Events.PruneExpired(35.0)
        assert(pruned == 1 and #Events.List() == 0, "expired event pruned")

        -- 2. Hazards threat provider + corridor roadblock steering A* around blocked edge.
        Hazards.RegisterThreatProvider("roaming_horde_mod", function(x, y)
            if math.abs(x - 1000) <= 50 and math.abs(y - 1000) <= 50 then
                return { intensity = 95, kind = "horde" }
            end
            return 0
        end)
        local threat = Hazards.EvaluateThreatAt(1010, 1010, 10.0)
        assert(threat.totalThreat == 95 and threat.providerThreat == 95, "threat provider evaluated")

        -- Build a diamond corridor inside sector (0,0):
        -- A(40,150) -> TOP(140,220) -> B(240,150) and A(40,150) -> BOT(140,80) -> B(240,150).
        CorridorGraph.SetWorldSeed(777)
        CorridorGraph.RegisterSettlementNode("A", 40, 150, 0)
        CorridorGraph.RegisterSettlementNode("TOP", 140, 220, 0)
        CorridorGraph.RegisterSettlementNode("BOT", 140, 80, 0)
        CorridorGraph.RegisterSettlementNode("B", 240, 150, 0)

        -- Block the TOP and direct center corridors via a future Events Mod roadblock!
        Hazards.RegisterCorridorModifier("bridge_out_event", function(x, y)
            if y >= 145 then return "blocked" end
            return 1.0
        end)

        local route, reason = RoutePlanner.PlanRoute({ x = 40, y = 150 }, { x = 240, y = 150 })
        assert(route ~= nil and reason == "corridor_planned", "corridor route planned around roadblock (got " .. tostring(reason) .. ")")
        local hitsBefore = RoutePlanner._cacheHits or 0
        local routeCached, reasonCached = RoutePlanner.PlanRoute({ x = 40, y = 150 }, { x = 240, y = 150 })
        assert(routeCached ~= nil and reasonCached == "corridor_planned", "cached route still valid")
        assert((RoutePlanner._cacheHits or 0) == hitsBefore + 1, "repeat route hit O(1) memoization cache")
        local routedViaBottom = false
        for i = 1, #route.points do
            local p = route.points[i]
            assert(p.y <= 155, "route must avoid blocked TOP corridor (got y=" .. tostring(p.y) .. ")")
            if p.y < 100 then routedViaBottom = true end
        end
        assert(routedViaBottom, "A* routed through BOT alternate corridor")

        -- Temporary corridor penalty TTL pruning.
        Hazards.AddTemporaryCorridorPenalty("temp_horde_1", 140, 80, 30, 6.0, 12.0)
        local multBefore = Hazards.EvaluateCorridorCost(140, 80, 11.0)
        assert(multBefore >= 5.9, "temporary penalty active before expiry")
        Hazards.PruneTemporaryPenalties(13.0)
        local multAfter = Hazards.EvaluateCorridorCost(140, 80, 13.0)
        assert(multAfter == 1.0, "temporary penalty pruned after expiry")

        Events.Reset()
        Hazards.Reset()
        CorridorGraph.Reset()
        print("PASS: psychopatz_survivor_world_events_hazards_smoke")
    end)

    T.test("survivor_world_faction_profiles", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local Profiles = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldFactionProfiles"
        local SurvivorWorld = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        truthy(SurvivorWorld.FactionProfiles == Profiles,
            "SurvivorWorld exposes the Core profile registry")
        Profiles.ResetForTests()

        local registered, reason = Profiles.Register("test:mobile_profile", {
            label = "Test Mobile Profile",
            sourceMod = "TestFixture",
            allowedRoles = { leader = true, escort = true },
            defaultRole = "escort",
            policyDefaults = { aggression = 0.25 },
            capabilities = { mobile = true },
            extensions = {
                ["test.fixture"] = { materializer = "abstract-or-live" },
            },
        })
        truthy(registered, reason)

        local profile = Profiles.Get("test:mobile_profile")
        truthy(profile, "registered profile is queryable")
        equal(profile.defaultRole, "escort", "default role preserved")
        equal(profile.allowedRoles.leader, true, "role contract preserved")
        equal(profile.sourceMod, "TestFixture", "source preserved")
        equal(profile.extensions["test.fixture"].materializer,
            "abstract-or-live", "namespaced extension preserved")

        profile.allowedRoles.leader = false
        equal(Profiles.Get("test:mobile_profile").allowedRoles.leader,
            true, "queries return copies")

        local duplicate, duplicateReason = Profiles.Register("test:mobile_profile", {
            label = "Test Mobile Profile",
            sourceMod = "TestFixture",
            allowedRoles = { leader = true, escort = true },
            defaultRole = "escort",
            policyDefaults = { aggression = 0.25 },
            capabilities = { mobile = true },
            extensions = {
                ["test.fixture"] = { materializer = "abstract-or-live" },
            },
        })
        truthy(duplicate, duplicateReason)
        equal(duplicateReason, "already_registered",
            "identical registration is idempotent")

        local conflict, conflictReason = Profiles.Register("test:mobile_profile", {
            label = "Conflicting Profile",
            allowedRoles = { leader = true },
            defaultRole = "leader",
        })
        equal(conflict, false, "conflicting profile rejected")
        equal(conflictReason, "faction_profile_id_conflict",
            "conflict reason is explicit")

        local invalid, invalidReason = Profiles.Register("test:invalid_profile", {
            allowedRoles = { leader = true },
            defaultRole = "missing",
        })
        equal(invalid, false, "invalid default role rejected")
        equal(invalidReason, "faction_profile_default_role_invalid",
            "invalid role reason is explicit")

        equal(Profiles.Count(), 1, "profile count bounded")
        truthy(Profiles.Unregister("test:mobile_profile"),
            "profile can be removed by owner")
        equal(Profiles.Count(), 0, "profile removed")

        print("psychopatz_survivor_world_faction_profiles_smoke: PASS")
    end)

    T.test("survivor_world_faction_service", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
            return value
        end

        local World = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        local registry = World.NewRegistry({ worldSeed = 9117 })
        local Service = World.FactionService

        local created = truthy(Service.Upsert(registry, {
            id = "faction_service_fixture",
            name = "Service Fixture",
            archetypeID = "survivor.generic",
            memberActorIDs = { "actor_one" },
            leaderActorID = "actor_one",
        }))
        equal(created.leaderActorID, "actor_one", "initial leader committed")

        local added, addReason = Service.AddMember(
            registry, "faction_service_fixture", "actor_two")
        truthy(added, addReason)
        equal(#added.memberActorIDs, 2, "member command updates Core")

        local unchanged, unchangedReason = Service.AddMember(
            registry, "faction_service_fixture", "actor_two")
        truthy(unchanged, "duplicate member query returns canonical state")
        equal(unchangedReason, "unchanged", "duplicate member is idempotent")

        local leader, leaderReason = Service.SetLeader(
            registry, "faction_service_fixture", "actor_two")
        truthy(leader, leaderReason)
        equal(leader.leaderActorID, "actor_two", "leader command updates Core")

        local invalidLeader, invalidReason = Service.SetLeader(
            registry, "faction_service_fixture", "actor_missing")
        equal(invalidLeader, nil, "non-member cannot become leader")
        equal(invalidReason, "leader_not_member", "leader validation is explicit")

        local removed, removeReason = Service.RemoveMember(
            registry, "faction_service_fixture", "actor_two")
        truthy(removed, removeReason)
        equal(removed.leaderActorID, nil, "removing leader clears Core leader")
        equal(#removed.memberActorIDs, 1, "member removal updates Core")

        truthy(Service.Upsert(registry, {
            id = "faction_service_destination",
            name = "Service Destination",
            archetypeID = "survivor.generic",
            memberActorIDs = {},
        }))
        local transferSource, transferDestination, transferReason =
            Service.TransferMember(
                registry,
                "faction_service_fixture",
                "faction_service_destination",
                "actor_one"
            )
        truthy(transferSource, transferReason)
        truthy(transferDestination, transferReason)
        equal(transferReason, "transferred", "transfer command reports mutation")
        equal(#transferSource.memberActorIDs, 0,
            "transfer removes actor from source")
        equal(transferSource.leaderActorID, nil,
            "transfer clears source leader")
        equal(#transferDestination.memberActorIDs, 1,
            "transfer adds actor to destination")
        equal(transferDestination.memberActorIDs[1], "actor_one",
            "transfer preserves actor identity")

        local status, statusReason = Service.SetStatus(
            registry, "faction_service_fixture", "archived")
        truthy(status, statusReason)
        equal(status.status, "archived", "status command updates Core")
        equal(Service.Get(registry, "faction_service_fixture").status,
            "archived", "query reads canonical registry")

        print("psychopatz_survivor_world_faction_service_smoke: PASS")
    end)

    T.test("survivor_world_group_journey", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal")
                    .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function near(actual, expected, tolerance, label)
            if math.abs(actual - expected) > tolerance then
                error((label or "near")
                    .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"
        local ActorWorld = require "PsychopatzCore/Actors/PsychopatzActorWorld"
        local World = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"

        local registry = assert(World.NewRegistry({ worldSeed = 5150 }))
        assert(registry:AddFaction({
            factionID = "faction_journey",
            name = "Journey Fixture",
            archetypeID = "survivor",
        }))

        local members = {}
        for index = 1, 25 do
            members[index] = "actor_group_" .. string.format("%02d", index)
        end

        assert(registry:AddGroup({
            groupID = "agroup_journey",
            factionID = "faction_journey",
            groupType = "CARAVAN",
            memberActorIDs = members,
            leaderActorID = members[1],
            location = {
                id = "aloc_origin",
                kind = "SETTLEMENT",
                x = 0, y = 0, z = 0,
            },
        }))

        local started = assert(registry:StartGroupJourney(
            "agroup_journey",
            {
                destination = {
                    id = "aloc_destination",
                    kind = "SETTLEMENT",
                    x = 200, y = 0, z = 0,
                },
                route = {
                    { x = 0, y = 0, z = 0 },
                    { x = 100, y = 0, z = 0, waitHours = 2 },
                    { x = 200, y = 0, z = 0 },
                },
                speed = 10,
                startAt = 0,
            },
            0
        ))
        truthy(started.journey, "group owns journey")
        equal(started.journey.groupID, "agroup_journey", "journey group")
        equal(#started.journey.route.points, 3, "shared route points")
        equal(started.memberActorIDs[25], members[25], "members preserved")

        local sharedPosition, sharedSource =
            registry:ProjectGroupMemberPosition(
                "agroup_journey",
                members[2],
                nil,
                5
            )
        equal(sharedSource, "group", "normal member uses group route")
        near(sharedPosition.x, 50, 0.001, "shared projection X")
        near(sharedPosition.y, 0, 0.001, "shared projection Y")

        local waitingPosition = assert(
            registry:ProjectGroupPosition("agroup_journey", 11)
        )
        near(waitingPosition.x, 100, 0.001, "wait holds at waypoint")

        local afterWait = assert(
            registry:ProjectGroupPosition("agroup_journey", 13)
        )
        near(afterWait.x, 110, 0.001, "travel resumes after wait")

        local actorWorld = assert(ActorWorld.NewState({
            position = { x = 0, y = 0, z = 0 },
        }, members[3], 0))
        actorWorld = assert(ActorWorld.StartJourney(
            actorWorld,
            members[3],
            {
                origin = { x = 0, y = 0, z = 0 },
                destination = { x = 0, y = 100, z = 0 },
                speed = 10,
                startAt = 0,
            },
            0
        ))
        local overridePosition, overrideSource =
            registry:ProjectGroupMemberPosition(
                "agroup_journey",
                members[3],
                actorWorld,
                5
            )
        equal(overrideSource, "actor_override",
            "separated actor uses actor route")
        near(overridePosition.x, 0, 0.001, "override X")
        near(overridePosition.y, 50, 0.001, "override Y")

        local committed = assert(
            registry:AdvanceGroupJourney("agroup_journey", 13)
        )
        near(committed.location.x, 110, 0.001, "committed group X")
        equal(committed.state, "TRAVELING", "group traveling state")

        local saved = assert(registry:Save())
        local loaded = assert(World.NewRegistry({ worldSeed = 1 }))
        truthy(loaded:Load(saved), "shared journey save/reload")
        local loadedGroup = assert(loaded:GetGroup("agroup_journey"))
        equal(loadedGroup.journey.journeyID,
            committed.journey.journeyID, "journey ID reload")
        near(loadedGroup.location.x, 110, 0.001, "location reload")

        local rebased = assert(loaded:RebaseGroupJourney(
            "agroup_journey",
            { x = 111, y = 1, z = 0 },
            13
        ))
        near(rebased.journey.origin.x, 111, 0.001, "rebase origin X")
        near(rebased.journey.origin.y, 1, 0.001, "rebase origin Y")
        equal(rebased.journey.journeyID,
            committed.journey.journeyID, "rebase keeps journey identity")

        local arrived = assert(
            loaded:AdvanceGroupJourney("agroup_journey", 100)
        )
        equal(arrived.state, "ARRIVED", "arrival group state")
        equal(arrived.journey.state, "arrived", "arrival journey state")
        near(arrived.location.x, 200, 0.001, "arrival X")
        near(arrived.location.y, 0, 0.001, "arrival Y")
        equal(arrived.targetLocation, nil, "arrival retires target")

        local function footprint(memberCount)
            local ids = {}
            for index = 1, memberCount do
                ids[index] = "actor_size_" .. string.format("%02d", index)
            end
            local journey = assert(World.Traversal.GroupJourney.New(
                "agroup_size",
                {
                    origin = { x = 0, y = 0, z = 0 },
                    destination = { x = 300, y = 100, z = 0 },
                    route = {
                        { x = 0, y = 0, z = 0 },
                        { x = 100, y = 20, z = 0 },
                        { x = 200, y = 70, z = 0 },
                        { x = 300, y = 100, z = 0 },
                    },
                    speed = 12,
                },
                0
            ))
            local group = assert(World.Types.NormalizeGroup({
                id = "agroup_size",
                factionID = "faction_journey",
                groupType = "CARAVAN",
                memberActorIDs = ids,
                location = {
                    id = "aloc_size",
                    kind = "TEMPORARY",
                    x = 0, y = 0, z = 0,
                },
                journey = journey,
            }, 5150, "agroup_size"))
            return #Json.Encode(group), #Json.Encode(group.journey)
        end

        local sizes = {}
        local sharedJourneyBytes
        for _, count in ipairs({ 1, 5, 10, 25 }) do
            local bytes, journeyBytes = footprint(count)
            sizes[count] = bytes
            if sharedJourneyBytes == nil then
                sharedJourneyBytes = journeyBytes
            else
                equal(journeyBytes, sharedJourneyBytes,
                    "journey bytes independent of member count")
            end
        end
        truthy(sizes[25] - sizes[1] < 800,
            "25-member growth is member IDs, not route copies")

        local plannedJourney = assert(
            World.Traversal.GroupJourney.New(
                "agroup_planned",
                {
                    origin = { x = 0, y = 0, z = 0 },
                    destination = { x = 100, y = 0, z = 0 },
                    speed = 10,
                    startAt = 10,
                },
                0
            )
        )
        local beforeDeparture, plannedAtFive =
            World.Traversal.GroupJourney.ProjectPosition(
                plannedJourney,
                5
            )
        near(beforeDeparture.x, 0, 0.001,
            "planned journey does not move before departure")
        local afterDeparture = assert(
            World.Traversal.GroupJourney.ProjectPosition(
                plannedAtFive,
                12
            )
        )
        near(afterDeparture.x, 20, 0.001,
            "planned journey counts only post-departure time")

        local tooManyPoints = {}
        for index = 1, World.Types.MAX_GROUP_ROUTE_POINTS + 1 do
            tooManyPoints[index] = { x = index, y = 0, z = 0 }
        end
        local mutationRejected, mutationReason = registry:AddGroup({
            groupID = "agroup_mutation_oversized",
            factionID = "faction_journey",
            memberActorIDs = { members[1] },
            location = { x = 0, y = 0, z = 0 },
            journey = {
                route = { points = tooManyPoints },
            },
        })
        equal(mutationRejected, nil,
            "mutation rejects oversized route")
        equal(mutationReason, "survivor_world_group_route_capacity",
            "mutation oversized route reason")

        local oversized = registry:Snapshot()
        oversized.groups.agroup_oversized_route = {
            id = "agroup_oversized_route",
            factionID = "faction_journey",
            memberActorIDs = { members[1] },
            location = { x = 0, y = 0, z = 0 },
            journey = {
                route = { points = tooManyPoints },
            },
        }
        local bounded, boundReason =
            World.Types.ValidateInputBounds(oversized)
        equal(bounded, false, "oversized group route rejected")
        equal(boundReason, "survivor_world_group_route_capacity",
            "oversized group route reason")

        print(string.format(
            "psychopatz_survivor_world_group_journey_smoke: PASS bytes=1:%d 5:%d 10:%d 25:%d journey:%d",
            sizes[1], sizes[5], sizes[10], sizes[25],
            sharedJourneyBytes
        ))
    end)

    T.test("survivor_world_materializer_conditions", function()
        -- Verify PsychopatzCore SurvivorWorld EventMaterializer (one-shot idempotency
        -- for any mod's world events) and TravelConditions (day/night/rain/storm).

        package.path = "./Contents/mods/PsychopatzCore/" .. T.runtime("PsychopatzCore") .. "/media/lua/shared/?.lua;" .. "./Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;"
            .. "./Contents/mods/PsychopatzCore/" .. T.runtime() .. "/media/lua/shared/?.lua;"
            .. package.path

        local SurvivorWorld = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        local Events = SurvivorWorld.Events
        local Materializer = SurvivorWorld.EventMaterializer
        local Conditions = SurvivorWorld.TravelConditions

        Events.Reset()
        Materializer.Reset()

        -- 1. TravelConditions: clear noon vs night vs tropical storm.
        local cDay = Conditions.Evaluate({ timeOfDay = 12, rainIntensity = 0, fogIntensity = 0, isStorm = false })
        assert(cDay.speedMultiplier == 1.0 and cDay.shouldSeekShelter == false, "clear day speed == 1.0")

        local cNight = Conditions.Evaluate({ timeOfDay = 23, rainIntensity = 0, fogIntensity = 0, isStorm = false })
        assert(cNight.speedMultiplier < 0.85 and cNight.isNight == true, "night slows travel")

        local cStorm = Conditions.Evaluate({ timeOfDay = 23, rainIntensity = 0.9, fogIntensity = 0.5, isStorm = true })
        assert(cStorm.speedMultiplier <= 0.60 and cStorm.shouldSeekShelter == true, "storm slows travel & advises shelter")

        -- 2. EventMaterializer: one-shot materialization when player approaches loaded square.
        local prevGetCell = _G.getCell
        local fakeSquare = { kind = "loaded_square" }
        _G.getCell = function()
            return {
                getGridSquare = function(_, x, y)
                    if x == 1200 and y == 1400 then return fakeSquare end
                    return nil
                end,
            }
        end

        local handlerCalls = 0
        Materializer.RegisterHandler("FUTURE_AIRDROP", function(ev, sq)
            assert(ev.id == "evt_drop_1", "event passed to handler")
            assert(sq == fakeSquare, "loaded square passed to handler")
            handlerCalls = handlerCalls + 1
            return true, "spawned"
        end)

        Events.Publish({
            id = "evt_drop_1",
            kind = "FUTURE_AIRDROP",
            ownerMod = "EventsMod",
            x = 1200,
            y = 1400,
            ttlHours = 24,
        }, 10.0)

        local farPlayer = { getX = function() return 5000 end, getY = function() return 5000 end }
        local nearPlayer = { getX = function() return 1210 end, getY = function() return 1405 end }

        -- Far player does not trigger materialization.
        assert(Materializer.PumpNearPlayers({ farPlayer }, 55, 11.0, 2) == 0, "far player skipped")
        assert(handlerCalls == 0, "handler not called for far player")

        -- Near player triggers materialization exactly once.
        assert(Materializer.PumpNearPlayers({ nearPlayer }, 55, 11.0, 2) == 1, "near player materialized 1 event")
        assert(handlerCalls == 1, "handler called once")

        -- Second pump is a no-op (idempotent one-shot!).
        assert(Materializer.PumpNearPlayers({ nearPlayer }, 55, 12.0, 2) == 0, "second pump does not duplicate")
        assert(handlerCalls == 1, "handler still called only once")

        local updatedEv = Events.Get("evt_drop_1")
        assert(updatedEv and updatedEv.payload and updatedEv.payload.materialized == true, "event marked materialized")

        _G.getCell = prevGetCell
        Events.Reset()
        Materializer.Reset()
        print("PASS: psychopatz_survivor_world_materializer_conditions_smoke")
    end)

    T.test("survivor_world_runtime_store", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local COMMON = T.layerRoot("common_shared")
        package.path = COMMON .. "?.lua;" .. package.path

        isClient = function() return false end
        isServer = function() return false end

        local roots = {}
        ModData = {
            getOrCreate = function(key)
                roots[key] = roots[key] or {}
                return roots[key]
            end,
            get = function(key)
                return roots[key]
            end,
        }

        local initCallbacks = {}
        local saveCallbacks = {}
        Events = {
            OnInitGlobalModData = {
                Add = function(callback)
                    initCallbacks[#initCallbacks + 1] = callback
                end,
            },
            OnSave = {
                Add = function(callback)
                    saveCallbacks[#saveCallbacks + 1] = callback
                end,
            },
        }

        local mem = T.installMemoryStorage()

        local World = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        local Store = assert(World.RuntimeStore)

        assert(next(roots) == nil,
            "loading SurvivorWorld must not allocate GlobalModData")
        assert(#initCallbacks == 0 and #saveCallbacks == 0,
            "runtime hooks must be lazy until activation")

        local registry, reason = World.ActivateRuntime({ worldSeed = 4242 })
        assert(registry, reason)
        assert(next(roots) == nil,
            "activation before GlobalModData init must remain allocation-free")
        assert(#initCallbacks == 1 and #saveCallbacks == 1,
            "activation must install one persistence hook pair")

        assert(registry:AddFaction({
            factionID = "faction_runtime",
            name = "Runtime Faction",
            archetypeID = "survivor",
        }))
        assert(registry:AddCommunity({
            communityID = "community_runtime",
            factionID = "faction_runtime",
            name = "Runtime Camp",
            home = { x = 100, y = 200, z = 0 },
        }))
        assert(registry:AddGroup({
            groupID = "agroup_runtime",
            factionID = "faction_runtime",
            homeCommunityID = "community_runtime",
            memberActorIDs = { "actor_runtime" },
            location = {
                id = "aloc_runtime",
                kind = "SETTLEMENT",
                x = 100, y = 200, z = 0,
            },
        }))
        assert(Store.MarkDirty("runtime_fixture"))

        local function countCoreShards()
            local n = 0
            for path in pairs(mem.files) do
                if string.find(path, "/core/survivor_world_", 1, true) then
                    n = n + 1
                end
            end
            return n
        end

        for _, callback in ipairs(initCallbacks) do callback() end
        assert(countCoreShards() == 0,
            "initialization must not write before save")

        for _, callback in ipairs(saveCallbacks) do callback() end
        assert(countCoreShards() == 3,
            "OnSave must persist static, dynamic, and discovery binary shards")

        Store.ResetForTests()
        local fresh, freshReason = World.ActivateRuntime({ worldSeed = 1 })
        assert(fresh, freshReason)
        assert(fresh:WorldSeed() == 4242,
            "existing persisted world must win over activation seed")
        assert(fresh:GetFaction("faction_runtime"),
            "faction must restore from ModStorage")
        assert(fresh:GetCommunity("community_runtime"),
            "community must restore from ModStorage")
        assert(fresh:GetGroup("agroup_runtime"),
            "group must restore from ModStorage")

        local writesBeforeCleanSave = mem.writeCount
        local unchanged, unchangedReason = Store.Save()
        assert(unchanged == false and unchangedReason == "not_dirty",
            "clean runtime world must not rewrite ModStorage")
        assert(mem.writeCount == writesBeforeCleanSave,
            "clean save must leave storage untouched")

        local faction = assert(fresh:GetFaction("faction_runtime"))
        faction.name = "Unsaved faction promotion"
        assert(fresh:UpsertFaction(faction))
        assert(Store.MarkDirty("unsaved_promotion"))
        local activated = assert(World.ActivateRuntime())
        assert(activated == fresh, "repeated activation reuses the live registry")
        assert(activated:GetFaction(faction.id).name == faction.name,
            "activation must preserve unsaved canonical mutations")
        assert(mem.writeCount == writesBeforeCleanSave,
            "activation must not save synchronously")

        -- Large SurvivorWorld payloads (>64KB) must round-trip cleanly through
        -- ModStorage binary framing without legacy GlobalModData string chunking.
        for i = 1, 250 do
            assert(fresh:UpsertFaction({
                id = "faction_chunk_" .. tostring(i),
                name = "Chunked Faction " .. tostring(i) .. " " .. string.rep("x", 120),
            }))
        end
        assert(Store.MarkDirty("large_chunk_test"))
        local savedLarge, saveLargeReason = Store.Save()
        assert(savedLarge, saveLargeReason)
        Store.ResetForTests()
        local reloadedLarge, reloadLargeReason = World.ActivateRuntime({ worldSeed = 1 })
        assert(reloadedLarge, reloadLargeReason)
        assert(reloadedLarge:GetFaction("faction_chunk_250") ~= nil,
            "large SurvivorWorld must restore all persisted factions")
        assert(reloadedLarge:Counts().factions == 251,
            "large SurvivorWorld must restore exact O(1) faction count")

        -- Regression: OnInitGlobalModData must NOT overwrite an already-loaded/dirty
        -- live registry with an earlier provisional snapshot saved during startup
        -- (e.g. OnCreatePlayer provisional diplomacy faction -> Replace+Save ->
        -- StartingCompanions promoteProvisionalFaction + MarkDirty -> OnInitGlobalModData).
        local provisionalWorld = assert(World.NewRegistry({ worldSeed = 777 }))
        assert(provisionalWorld:UpsertFaction({
            id = "faction_player_start",
            name = "Player Diplomacy",
            archetypeID = "settler",
            tags = {
                provisionalPlayerFaction = true,
                hiddenFromFactionLists = true,
            },
        }))
        local liveReplaced = assert(Store.Replace(provisionalWorld:Snapshot(), "startup_import"))
        assert(Store.Save())
        assert(liveReplaced:UpsertFaction({
            id = "faction_player_start",
            name = "patz Company",
            archetypeID = "settler",
            tags = {
                automaticallyCreated = true,
                factionNamePending = true,
                promotedFromProvisional = true,
            },
        }))
        assert(Store.MarkDirty("promoted_provisional"))
        for _, handler in ipairs(initCallbacks) do
            handler()
        end
        local afterInit = assert(Store.GetRegistry():GetFaction("faction_player_start"))
        assert(afterInit.name == "patz Company",
            "OnInitGlobalModData must preserve promoted player faction name")
        assert(afterInit.tags.provisionalPlayerFaction == nil,
            "OnInitGlobalModData must not revert promoted faction back to provisional")
        assert(afterInit.tags.promotedFromProvisional == true,
            "OnInitGlobalModData must preserve promotedFromProvisional tag")

        print("psychopatz_survivor_world_runtime_store_smoke: PASS")
    end)
end)

return T.finish("world_survivors.survivor_world_core")
