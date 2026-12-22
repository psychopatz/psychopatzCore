-- Consolidated PsychopatzCore domain test suite: world_survivors/world_knowledge_travel_core (13 cases)
-- @allow-fault-injection: internal Core unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("world_survivors.world_knowledge_travel_core", function()
    T.test("corridor_v3_and_merging_astar", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local CorridorGraph =
            require "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldCorridorGraph"
        local RoutePlanner =
            require "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldRoutePlanner"

        assert(CorridorGraph.SECTOR_SIZE == 256, "SECTOR_SIZE must align with Build 42 IsoMetaCell (256)")
        assert(CorridorGraph.SCHEMA_VERSION == 3, "CorridorGraph SCHEMA_VERSION == 3")

        local function makeZone(ztype, x, y, w, h)
            return {
                getType = function() return ztype end,
                getX = function() return x end,
                getY = function() return y end,
                getWidth = function() return w end,
                getHeight = function() return h end,
            }
        end

        local zones = {
            -- Wide highway crossing sector (0,0) east boundary -> should emit dual endpoint portals
            makeZone("Nav", 200, 100, 56, 30),
            -- North-south road bridge crossing Water at x=120
            makeZone("Nav", 115, 20, 12, 180),
            -- Water band across y=90..115, x=20..195
            makeZone("Water", 20, 90, 175, 25),
        }

        local buildings = {
            { getX = function() return 40 end, getY = function() return 40 end, getW = function() return 10 end, getH = function() return 10 end },
            { getX = function() return 160 end, getY = function() return 160 end, getW = function() return 12 end, getH = function() return 12 end },
        }

        local cellCalls = 0
        local mockIntensity = 0
        _G.getWorld = function()
            return {
                getMetaGrid = function()
                    return {
                        getCellData = function(_, sx, sy)
                            if sx == 0 and sy == 0 then
                                return {
                                    getBuildingsIntersecting = function(_, minX, minY, w, h, outList)
                                        cellCalls = cellCalls + 1
                                        assert(type(outList) == "table" or type(outList) == "userdata",
                                            "5th reusable list arg required")
                                        for i = 1, #buildings do
                                            outList[#outList + 1] = buildings[i]
                                        end
                                    end,
                                }
                            end
                            return nil
                        end,
                        getZonesIntersecting = function(_, minX, minY, _, w, h)
                            local hits = {}
                            for i = 1, #zones do
                                local z = zones[i]
                                local zx, zy = z:getX(), z:getY()
                                if zx < minX + w and zx + z:getWidth() > minX
                                    and zy < minY + h and zy + z:getHeight() > minY
                                then
                                    hits[#hits + 1] = z
                                end
                            end
                            return {
                                size = function() return #hits end,
                                get = function(_, idx) return hits[idx + 1] end,
                            }
                        end,
                        getChunkDataFromTile = function(_, _x, _y)
                            return {
                                getZombieIntensity = function(_, bRandom)
                                    assert(bRandom == false, "must query deterministic getZombieIntensity(false)")
                                    return mockIntensity
                                end,
                            }
                        end,
                    }
                end,
            }
        end

        CorridorGraph.Reset()
        RoutePlanner.ClearCache()
        CorridorGraph.SetWorldSeed(9001)

        local sec0 = CorridorGraph.EnsureSector(0, 0)
        assert(cellCalls == 1, "extractBuildingPOIs called IsoMetaCell:getBuildingsIntersecting")

        -- Verify POI extraction & Water exclusion
        local hasPOI = false
        local navCount = 0
        for i = 1, #sec0.nodes do
            local n = sec0.nodes[i]
            assert(n.kind ~= "water", "no water node admitted")
            if n.kind == "poi" then hasPOI = true end
            if n.kind == "nav" then navCount = navCount + 1 end
            if n.kind == "wilderness" then
                assert(not (n.x >= 20 and n.x <= 195 and n.y >= 90 and n.y <= 115),
                    "wilderness node must not land in Water zone")
            end
        end
        assert(hasPOI, "building POIs extracted via IsoMetaCell")
        assert(navCount >= 4, "wide road emitted dual endpoint portals + bridge nodes (got " .. tostring(navCount) .. ")")

        -- Verify non-road edge crossing Water is rejected while road-to-road bridge is kept
        for i = 1, #sec0.edges do
            local e = sec0.edges[i]
            if e.edgeKind ~= "road" then
                assert(not CorridorGraph.SegmentCrossesWater(e.fromX, e.fromY, e.toX, e.toY, sec0.waterZones),
                    "non-road edge must not cross Water zone")
            end
        end

        -- Verify getZombieIntensity(false) weighting
        mockIntensity = 128
        local hazMult = CorridorGraph.EvaluateZombieHazardMultiplier(100, 100)
        assert(math.abs(hazMult - 1.65) < 0.01, "expected 1.65 zombie intensity multiplier, got " .. tostring(hazMult))
        mockIntensity = 0

        -- Verify Dynamic Cost Stamp reroutes diamond corridor and expires by TTL
        CorridorGraph.Reset()
        RoutePlanner.ClearCache()
        _G.getWorld = nil
        CorridorGraph.RegisterSettlementNode("S_A", 20, 128, 0)
        CorridorGraph.RegisterSettlementNode("S_TOP", 128, 200, 0)
        CorridorGraph.RegisterSettlementNode("S_BOT", 128, 56, 0)
        CorridorGraph.RegisterSettlementNode("S_B", 236, 128, 0)

        local stamp = CorridorGraph.StampBlockedArea(128, 200, 40, 5000, true, 1000)
        assert(stamp ~= nil, "dynamic stamp added")
        local rDyn, reasonDyn = RoutePlanner.PlanRoute(
            { x = 20, y = 128, z = 0 },
            { x = 236, y = 128, z = 0 },
            { nowMs = 1500, bypassBudget = true }
        )
        assert(reasonDyn == "corridor_planned", "rerouted around dynamic stamp")
        local usedBot = false
        for i = 1, #rDyn.points do
            assert(rDyn.points[i].y <= 160, "avoided stamped TOP node")
            if rDyn.points[i].y < 80 then usedBot = true end
        end
        assert(usedBot, "routed via BOT node")

        -- Verify TTL expiry clears dynamic stamp
        local dynMultAfter, dynBlockedAfter = CorridorGraph.EvaluateDynamicCost(128, 200, 7000)
        assert(dynBlockedAfter == false and dynMultAfter == 1.0, "dynamic stamp expired cleanly after TTL")

        -- Verify Merging A* (PlanOrMergeRoute) reuses existing/cached corridor with 0 cold A*
        local hitsBefore = RoutePlanner._cacheHits or 0
        local mergedRoute, mergeReason = RoutePlanner.PlanOrMergeRoute(
            { x = 60, y = 100, z = 0 },
            { x = 236, y = 128, z = 0 },
            { existingRoute = rDyn, mergeRadius = 190 }
        )
        assert(mergeReason == "corridor_merged", "expected corridor_merged, got " .. tostring(mergeReason))
        assert((RoutePlanner._cacheHits or 0) == hitsBefore + 1, "PlanOrMergeRoute merged without cold A*")
        assert(#mergedRoute.points >= 3, "merged route includes ahead corridor waypoints")

        print("PASS: psychopatz_corridor_v3_and_merging_astar_smoke")
    end)

    T.test("event_journal", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local RingBuffer = require "PsychopatzCore/Collections/PC_RingBuffer"
        local ring = RingBuffer.new(3)
        ring:append("a")
        ring:append("b")
        equal(ring:count(), 2, "ring under capacity")
        ring:append("c")
        ring:append("d")
        equal(table.concat(ring:snapshot(), ","), "b,c,d", "ring overwrite order")
        equal(table.concat(ring:snapshot(true), ","), "d,c,b", "ring newest order")
        local restored = RingBuffer.new(2)
        restored:restore(ring:snapshot())
        equal(table.concat(restored:snapshot(), ","), "c,d", "ring restore")
        restored:clear()
        equal(restored:count(), 0, "ring clear")

        local Events = require "PsychopatzCore/Events/PC_EventBus"
        local calls = {}
        local function first(a, b) calls[#calls + 1] = a + b end
        local function second(a, b) calls[#calls + 1] = a * b end
        equal(Events.emit("smoke.none", 1), 0, "no listener emit")
        equal(Events.subscribe("smoke.event", first), true, "subscribe")
        Events.subscribe("smoke.event", second)
        equal(Events.emit("smoke.event", 2, 3), 2, "multiple delivery")
        equal(calls[1], 5, "event args")
        equal(calls[2], 6, "second listener")
        equal(Events.unsubscribe("smoke.event", first), true, "unsubscribe")
        equal(Events.getListenerCount("smoke.event"), 1, "compact listener list")
        Events.subscribe("smoke.safe", function() error("optional failure") end,
            "smoke.owner")
        Events.subscribe("smoke.safe", function() calls[#calls + 1] = "safe" end,
            "smoke.owner")
        equal(Events.emit("smoke.safe"), 1, "listener failure isolated")
        equal(Events.clearOwner("smoke.owner"), 2, "owner listeners cleared")
        equal(Events.hasSubscribers("smoke.safe"), false, "owner list compacted")

        local Journals = require "PsychopatzCore/Journal/PC_JournalService"
        Journals.registerType("smoke.ring", { storage = "boundedRing", capacity = 2 })
        Journals.registerType("smoke.other", { storage = "ring", capacity = 3 })
        equal(Journals.hasJournal("smoke.ring", "a"), false, "lazy registration")
        Journals.append("smoke.ring", "a", "smoke.one", 1)
        Journals.append("smoke.ring", "a", "smoke.two", 2)
        Journals.append("smoke.ring", "a", "smoke.three", 3)
        Journals.append("smoke.ring", "b", "smoke.subjectB", 4)
        Journals.append("smoke.other", "a", "smoke.otherType", 5)
        equal(#Journals.getRecent("smoke.ring", "a"), 2, "journal capacity")
        equal(Journals.getRecent("smoke.ring", "a")[1][1], "smoke.two",
            "journal oldest retained")
        equal(Journals.getRecent("smoke.ring", "b")[1][1], "smoke.subjectB",
            "subjects isolated")
        equal(Journals.getRecent("smoke.other", "a")[1][1], "smoke.otherType",
            "types isolated")
        local exported = Journals.export("smoke.ring", "a")
        Journals.remove("smoke.ring", "a")
        equal(Journals.hasJournal("smoke.ring", "a"), false, "journal remove")
        local ok, count = Journals.import("smoke.ring", "a", exported)
        equal(ok, true, "journal import")
        equal(count, 2, "journal round trip count")
        Journals.clear("smoke.ring", "a")
        equal(#Journals.getRecent("smoke.ring", "a"), 0, "journal clear")

        Journals.registerType("smoke.unique", { storage = "uniqueArchive" })
        equal(Journals.append("smoke.unique", "a", "discover", "station.one"), true,
            "unique append")
        equal(Journals.append("smoke.unique", "a", "discover", "station.one"), false,
            "unique duplicate")

        print("psychopatz_event_journal_smoke: ok")
    end)

    T.test("event_marker", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("runtime_client")
        package.path = ROOT .. "?.lua;" .. package.path

        local function assertEqual(actual, expected, label)
            if actual ~= expected then
                error((label or "assertEqual") .. ": expected=" .. tostring(expected) .. " actual=" .. tostring(actual))
            end
        end

        local Element = {}
        Element.__index = Element
        function Element:derive(name)
            local class = { Type = name }
            class.__index = class
            setmetatable(class, { __index = self })
            return class
        end
        function Element:new(x, y, width, height)
            return setmetatable({ x = x, y = y, width = width, height = height }, self)
        end
        function Element:initialise() end
        function Element:addToUIManager() self.added = true end
        function Element:removeFromUIManager() self.removed = true end
        function Element:setVisible(value) self.visible = value end
        function Element:getIsVisible() return self.visible end
        function Element:setX(value) self.x = value end
        function Element:setY(value) self.y = value end
        function Element:bringToTop() end
        ISUIElement = Element
        package.preload["ISUI/ISUIElement"] = function() return Element end

        local playerData = {}
        local player = {
            getX = function() return 10 end,
            getY = function() return 20 end,
            getModData = function() return playerData end,
        }
        getSpecificPlayer = function() return player end
        getCore = function()
            return { getScreenWidth = function() return 1000 end }
        end
        getTexture = function(path) return path end
        getGametimeTimestamp = function() return 100 end
        getTimeInMillis = function() return 100 end
        IsoUtils = { DistanceTo = function(x1, y1, x2, y2) return math.sqrt((x1 - x2)^2 + (y1 - y2)^2) end }
        ISMouseDrag = {}
        Events = { EveryTenMinutes = { Add = function(callback) Events.cleanup = callback end } }

        PsychopatzCore = {}
        local Handler = require "PsychopatzCore/EventMarkers/PsychopatzEventMarkerHandler"
        assertEqual(Handler, PsychopatzCore.EventMarkers, "core handler namespace")
        assertEqual(EventMarkerHandler, Handler, "legacy handler alias")
        assertEqual(EventMarker, PsychopatzCore.EventMarker, "legacy marker alias")
        local marker = Handler.set("test", "friend.png", 60, 30, 40, { r = 0, g = 1, b = 0 }, "Target")
        assert(marker ~= nil)
        assertEqual(marker.textureIcon, "media/ui/EventMarkers/friend.png", "shared icon path")
        assertEqual(marker.desc, "Target", "marker description")
        assertEqual(Handler.markers.test, marker, "marker registry")
        Handler.set("test", "raid.png", 30, 35, 45, nil, "Updated")
        assertEqual(marker.textureIcon, "media/ui/EventMarkers/raid.png", "marker update")
        assertEqual(Handler.remove("test"), true, "marker remove")
        assertEqual(marker.removed, true, "marker removed from UI")
        assertEqual(Handler.markers.test, nil, "marker registry cleared")

        print("psychopatz_event_marker_smoke: ok")
    end)

    T.test("group_corridor_coordinator", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local Travel = require "PsychopatzCore/Travel/PsychopatzTravel"
        local Coordinator = Travel.GroupCorridorCoordinator
        local GroupRoute =
            require "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldGroupRoute"

        assert(Coordinator ~= nil, "PsychopatzTravel exposes GroupCorridorCoordinator")
        Coordinator.Reset()

        local route = GroupRoute.Normalize({
            { x = 0, y = 0, z = 0 },
            { x = 200, y = 0, z = 0 },
        }, { x = 0, y = 0, z = 0 }, { x = 200, y = 0, z = 0 })

        local group = Coordinator.GetOrCreate("fac:raiders|8:0|walk|z0", route, {})
        Coordinator.RegisterMember(group, "m1", 10, 10, 0, "active", 1000)
        Coordinator.RegisterMember(group, "m2", 12, 10, 0, "active", 1000)
        Coordinator.RegisterMember(group, "m3", 14, 10, 0, "active", 1000)

        local snap1 = Coordinator.GetPlanSnapshot(group, "main")
        assert(snap1.leaderId == "m1", "initial leader is m1")
        assert(snap1.route == route, "shared immutable route attached")

        -- O(1) leader failover when m1 enters combat
        Coordinator.SetMemberState(group, "m1", "detached_combat", "combat", 1100)
        local snap2 = Coordinator.GetPlanSnapshot(group, "main")
        assert(snap2.leaderId == "m2", "O(1) failover promoted m2 when m1 detached")
        assert(snap2.planRevision > snap1.planRevision, "failover bumped planRevision")

        -- Return m1 and split m3 > 24 tiles away
        Coordinator.SetMemberState(group, "m1", "active", "clear", 1200)
        Coordinator.UpdateMemberPosition(group, "m3", 50, 10, 0)
        local changes = Coordinator.Recluster(group, 1300)
        assert(changes >= 1, "recluster split m3 > 24 tiles away")
        assert(group.members["m3"].subgroupId ~= group.members["m2"].subgroupId,
            "m3 moved to separate subgroup")

        -- Merge m3 back when within <= 16 tiles
        Coordinator.UpdateMemberPosition(group, "m3", 18, 10, 0)
        local mergeChanges = Coordinator.Recluster(group, 1400)
        assert(mergeChanges >= 1, "recluster merged m3 back within <= 16 tiles")
        assert(group.members["m3"].subgroupId == group.members["m2"].subgroupId,
            "m3 rejoined main subgroup")

        -- Stall split at >= 2 local stalls
        local split1 = Coordinator.ReportMemberStall(group, "m3", 1500)
        assert(not split1, "single stall does not split yet")
        local split2 = Coordinator.ReportMemberStall(group, "m3", 1600)
        assert(split2, "second consecutive stall splits straggler cleanly")
        assert(group.members["m3"].subgroupId ~= group.members["m2"].subgroupId,
            "straggler placed in singleton recovery subgroup")

        -- Windowed bottleneck reservation tokens + 2500ms lease expiry
        local tileKey = Coordinator.PackTileKey(100, 200, 0)
        local g1, pos1 = Coordinator.AcquireBottleneckToken(tileKey, "m1", 2000, 4)
        local g2, pos2, h2 = Coordinator.AcquireBottleneckToken(tileKey, "m2", 2000, 4)
        assert(g1 == true and pos1 == 1, "first member acquires doorway token")
        assert(g2 == false and pos2 == 2 and h2 == "m1", "second member queued behind m1")

        Coordinator.ReleaseBottleneckToken(tileKey, "m1")
        local g2After = Coordinator.AcquireBottleneckToken(tileKey, "m2", 2100, 4)
        assert(g2After == true, "m2 advances immediately after m1 releases")

        -- Lease expiry at +2500ms clears stale m2 holder
        local g3Expired = Coordinator.AcquireBottleneckToken(tileKey, "m3", 4700, 4)
        assert(g3Expired == true, "stale bottleneck lease expires cleanly after 2500ms")

        Coordinator.Reset()
        print("PASS: psychopatz_group_corridor_coordinator_smoke")
    end)

    T.test("scoped_world_events", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED_ROOT = T.layerRoot("common_shared")
        local VERSIONED_ROOT = T.layerRoot("runtime_shared")
        package.path = VERSIONED_ROOT .. "?.lua;" .. SHARED_ROOT .. "?.lua;" .. package.path

        local function eq(actual, expected, label)
            if actual ~= expected then
                error((label or "eq") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(val, label)
            if not val then error(label or "expected truthy") end
        end

        local function near(actual, expected, eps, label)
            if math.abs((actual or 0) - expected) > (eps or 1e-6) then
                error((label or "near") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        -- 1. Core shared init & capability wiring
        PsychopatzCore = {}
        local Core = require "PsychopatzCore/00_PsychopatzCore_Init"
        local ScopedEvents = Core.ScopedWorldEvents
        truthy(ScopedEvents ~= nil, "Core.ScopedWorldEvents should resolve via capability kernel")
        eq(ScopedEvents.MAX_ACTIVE_EVENTS, 32, "MAX_ACTIVE_EVENTS")
        eq(ScopedEvents.MAX_HISTORY, 64, "MAX_HISTORY")
        ScopedEvents.Reset()

        -- 2. SurvivorWorld community regionID normalization & backwards compatibility
        local World = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        local registry = assert(World.NewRegistry({ worldSeed = 42 }))
        assert(registry:UpsertFaction({
            id = "faction_traders",
            name = "Traders",
            archetypeID = "trader",
        }))
        local commSouth = assert(registry:UpsertCommunity({
            id = "comm_rosewood",
            factionID = "faction_traders",
            name = "Rosewood Haven",
            regionID = "region_south",
            home = { x = 8000, y = 11500, z = 0, radius = 30 },
        }))
        eq(commSouth.regionID, "region_south", "community regionID preserved")

        local commLegacy = assert(registry:UpsertCommunity({
            id = "comm_muldraugh",
            factionID = "faction_traders",
            name = "Muldraugh Outpost",
            home = { x = 10600, y = 10000, z = 0, radius = 30 },
        }))
        eq(commLegacy.regionID, nil, "legacy community without regionID remains nil")

        assert(registry:UpsertFaction({
            id = "faction_other",
            name = "Northerners",
            archetypeID = "survivor",
        }))
        local commNorth = assert(registry:UpsertCommunity({
            id = "comm_riverside",
            factionID = "faction_other",
            name = "Riverside Camp",
            regionID = "region_north",
            home = { x = 6000, y = 5200, z = 0, radius = 25 },
        }))
        local communities = { commSouth, commLegacy, commNorth }

        -- 3. Subscription hooks + source feedback-loop guard
        local dtRegisteredSeen = {}
        local allRegisteredSeen = {}
        local expiredSeen = {}

        ScopedEvents.OnEventRegistered(function(ev)
            dtRegisteredSeen[#dtRegisteredSeen + 1] = ev.eventID
        end, { id = "dt_listener", excludeSource = "DynamicTrading" })

        ScopedEvents.OnEventRegistered(function(ev)
            allRegisteredSeen[#allRegisteredSeen + 1] = ev.eventID
        end, { id = "all_listener" })

        ScopedEvents.OnEventExpired(function(ev, meta)
            expiredSeen[#expiredSeen + 1] = { id = ev.eventID, reason = meta.reason }
        end, { id = "expiry_listener" })

        -- 4. Register events across all 5 scopes
        local evGlobal = assert(ScopedEvents.Register({
            eventID = "ev_global_winter",
            eventType = "harsh_cold",
            semanticTags = { "weather", "food" },
            scope = "global",
            startsAt = 10,
            endsAt = 100,
            severity = 0.6,
            source = "WorldSim",
            provenance = "environmental",
            effects = {
                foodAvailabilityPressure = 0.25,
                scavengingYieldMultiplier = 0.8,
                moralePressure = 0.2,
            },
            metadata = { wave = 1 },
        }))
        eq(evGlobal.scope, "global", "global scope")

        local evRegion = assert(ScopedEvents.Register({
            eventID = "ev_region_drought",
            eventType = "supply_shortage",
            semanticTags = { "food", "trade_disruption" },
            scope = "region",
            scopeID = "region_south",
            startsAt = 15,
            endsAt = 50,
            severity = 0.8,
            source = "DynamicTrading",
            provenance = "public",
            effects = {
                foodAvailabilityPressure = 0.5,
                tradeScarcity = 0.6,
                caravanRisk = 0.3,
            },
        }, { communities = communities }))
        eq(#evRegion.affectedSettlements, 1, "region resolves affected settlements once")
        eq(evRegion.affectedSettlements[1], "comm_rosewood", "rosewood resolved for region_south")

        local evFaction = assert(ScopedEvents.Register({
            eventID = "ev_faction_raid",
            eventType = "bandit_harassment",
            semanticTags = { "hostile", "caravan" },
            scope = "faction",
            scopeID = "faction_traders",
            startsAt = 20,
            endsAt = 60,
            severity = 0.7,
            source = "ProjectHoomans",
            provenance = "faction",
            effects = {
                hostileActivityMultiplier = 1.5,
                travelRisk = 0.4,
                caravanRisk = 0.4,
            },
        }, { communities = communities }))
        eq(#evFaction.affectedSettlements, 2, "faction resolved 2 trader communities")

        local evSettlement = assert(ScopedEvents.Register({
            eventID = "ev_settlement_flu",
            eventType = "medical_outbreak",
            semanticTags = { "medical" },
            scope = "settlement",
            scopeID = "comm_riverside",
            startsAt = 20,
            endsAt = 40,
            severity = 0.9,
            source = "ProjectHoomans",
            provenance = "witnessed",
            effects = {
                medicalDemand = 0.9,
                moralePressure = 0.4,
            },
        }))
        eq(evSettlement.affectedSettlements[1], "comm_riverside", "settlement self-indexed")

        local evLocal = assert(ScopedEvents.Register({
            eventID = "ev_local_bridge",
            eventType = "bridge_collapse",
            semanticTags = { "travel" },
            scope = "local_area",
            scopeID = "area_rosewood_east",
            x = 8010,
            y = 11510,
            radius = 50,
            startsAt = 20,
            endsAt = 45,
            severity = 0.5,
            source = "WorldSim",
            provenance = "environmental",
            effects = {
                travelRisk = 0.35,
            },
        }, { communities = communities }))
        eq(evLocal.affectedSettlements[1], "comm_rosewood", "local_area resolved nearby settlement")

        -- Feedback loop guard check: dt_listener excluded DynamicTrading's ev_region_drought
        eq(#allRegisteredSeen, 5, "all_listener saw 5 registrations")
        eq(#dtRegisteredSeen, 4, "dt_listener skipped DynamicTrading event")

        -- 5. Scope-indexed queries (without scanning unrelated registries)
        local rosewoodEvents = ScopedEvents.QueryActive({ settlementID = "comm_rosewood" }, 25)
        -- Matches: evGlobal + evRegion + evFaction + evLocal = 4
        eq(#rosewoodEvents, 4, "comm_rosewood active events count")

        local riversideEvents = ScopedEvents.QueryActive({ settlementID = "comm_riverside" }, 25)
        -- Matches: evGlobal + evSettlement = 2 (no region_south, no faction_traders, no local_area)
        eq(#riversideEvents, 2, "comm_riverside active events count")

        local southOnly = ScopedEvents.QueryActive({ regionID = "region_south", includeGlobal = false }, 25)
        eq(#southOnly, 1, "region_south exact query")
        eq(southOnly[1].eventID, "ev_region_drought", "region_south event match")

        local factionOnly = ScopedEvents.QueryActive({ factionID = "faction_traders", includeGlobal = false }, 25)
        eq(#factionOnly, 1, "faction_traders exact query")
        eq(factionOnly[1].eventID, "ev_faction_raid", "faction_traders event match")

        local localOnly = ScopedEvents.QueryActive({ localAreaID = "area_rosewood_east", includeGlobal = false }, 25)
        eq(#localOnly, 1, "local_area exact query")
        eq(localOnly[1].eventID, "ev_local_bridge", "local_area event match")

        local globalOnly = ScopedEvents.QueryActive({ global = true }, 25)
        eq(#globalOnly, 1, "global-only query")
        eq(globalOnly[1].eventID, "ev_global_winter", "global event match")

        local taggedMedical = ScopedEvents.QueryActive({ effectTag = "medicalDemand" }, 25)
        eq(#taggedMedical, 1, "effectTag on effect key")
        eq(taggedMedical[1].eventID, "ev_settlement_flu", "medicalDemand tag match")

        local taggedTrade = ScopedEvents.QueryActive({ settlementID = "comm_rosewood", effectTag = "trade_disruption" }, 25)
        eq(#taggedTrade, 1, "settlement + semanticTag intersection")
        eq(taggedTrade[1].eventID, "ev_region_drought", "trade_disruption match")

        -- 6. AggregateEffects + PruneExpired
        local aggBefore = ScopedEvents.AggregateEffects({ settlementID = "comm_rosewood" }, 25)
        eq(aggBefore.eventCount, 4, "aggBefore eventCount")
        near(aggBefore.effects.foodAvailabilityPressure, 0.75, 1e-6, "foodAvailabilityPressure")
        near(aggBefore.effects.scavengingYieldMultiplier, 0.8, 1e-6, "scavengingYieldMultiplier")
        near(aggBefore.effects.hostileActivityMultiplier, 1.5, 1e-6, "hostileActivityMultiplier")
        near(aggBefore.effects.travelRisk, 0.75, 1e-6, "travelRisk")
        near(aggBefore.effects.tradeScarcity, 0.6, 1e-6, "tradeScarcity")
        near(aggBefore.effects.caravanRisk, 0.7, 1e-6, "caravanRisk")
        near(aggBefore.effects.moralePressure, 0.2, 1e-6, "moralePressure")
        near(aggBefore.effects.medicalDemand, 0.0, 1e-6, "medicalDemand neutral")

        -- Advance to hour 52: ev_settlement_flu (40), ev_local_bridge (45), ev_region_drought (50) expire!
        local prunedCount = ScopedEvents.PruneExpired(52)
        eq(prunedCount, 3, "prunedCount at hour 52")
        eq(#expiredSeen, 3, "OnEventExpired notified for 3 expired events")

        local aggAfter = ScopedEvents.AggregateEffects({ settlementID = "comm_rosewood" }, 52)
        -- Remaining for comm_rosewood: evGlobal + evFaction = 2
        eq(aggAfter.eventCount, 2, "aggAfter eventCount")
        near(aggAfter.effects.foodAvailabilityPressure, 0.25, 1e-6, "expired region food pressure gone")
        near(aggAfter.effects.tradeScarcity, 0.0, 1e-6, "expired tradeScarcity gone")
        near(aggAfter.effects.caravanRisk, 0.4, 1e-6, "only faction caravanRisk remains")
        near(aggAfter.effects.travelRisk, 0.4, 1e-6, "expired local bridge travelRisk gone")

        -- 7. Bounded active & history capacities (MAX_ACTIVE_EVENTS = 32, MAX_HISTORY = 64)
        local boundedReg = ScopedEvents.NewRegistry()
        for i = 1, 75 do
            assert(boundedReg:Register({
                eventID = "bulk_" .. tostring(i),
                eventType = "bulk_test",
                scope = "global",
                startsAt = i,
                endsAt = i + 200,
                source = "Stress",
            }))
        end
        local stats = boundedReg:GetStats()
        eq(stats.activeCount, 32, "active registry bounded at 32")
        eq(stats.historyCount, 43, "history contains evicted events")
        for i = 1, 30 do
            assert(boundedReg:Register({
                eventID = "bulk_hist_" .. tostring(i),
                eventType = "bulk_test",
                scope = "global",
                startsAt = 100 + i,
                source = "Stress",
            }))
        end
        eq(boundedReg:GetStats().activeCount, 32, "active remains 32")
        eq(boundedReg:GetStats().historyCount, 64, "history bounded at 64")

        -- 8. WorldKnowledge all 8 provenances & ResolveEpistemicStatus
        local WKG = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"
        local Fact = WKG.Fact
        local AK = WKG.ActorKnowledge
        WKG.Reset()

        local knownProvenances = { "experienced", "witnessed", "faction", "public", "environmental" }
        for _, prov in ipairs(knownProvenances) do
            local f = assert(Fact.New({
                kind = "test.known",
                eventID = prov,
                provenance = prov,
                occurredAt = 1,
            }), "known provenance " .. prov)
            eq(Fact.ResolveEpistemicStatus(f), "known", prov .. " -> known")
        end

        local uncertainProvenances = { "radio", "told", "inferred" }
        for _, prov in ipairs(uncertainProvenances) do
            local f = assert(Fact.New({
                kind = "test.uncertain",
                eventID = prov,
                provenance = prov,
                occurredAt = 1,
            }), "uncertain provenance " .. prov)
            eq(Fact.ResolveEpistemicStatus(f), "uncertain", prov .. " -> uncertain")
        end

        local unknownFact = assert(Fact.New({
            kind = "test.unknown",
            eventID = "none",
            occurredAt = 1,
        }))
        eq(Fact.ResolveEpistemicStatus(unknownFact), "unknown", "missing provenance -> unknown")
        eq(AK.ResolveEpistemicStatus(nil), "unknown", "nil fact -> unknown")

        -- Rumor does not silently become objective fact, and cannot downgrade a known ref
        local rumorFact = assert(WKG.Publish({
            producer = "test",
            kind = "market.rumor",
            eventID = "rumor1",
            occurredAt = 10,
            observedAt = 10,
            provenance = "told",
        }))
        eq(Fact.ResolveEpistemicStatus(rumorFact), "uncertain", "published told rumor is uncertain")

        assert(WKG.Acquire("actor_a", rumorFact.factID, {
            authorized = true,
            provenance = "told",
            confidence = 0.9,
            learnedAt = 11,
        }))
        local refA = AK.Get(WKG.KnowledgeState, "actor_a", rumorFact.factID)
        eq(AK.ResolveEpistemicStatus(rumorFact, refA), "uncertain", "actor_a told ref stays uncertain")

        -- Corroborating with witnessed upgrades to known
        assert(WKG.Acquire("actor_a", rumorFact.factID, {
            authorized = true,
            provenance = "witnessed",
            confidence = 0.7,
            learnedAt = 12,
        }))
        local refA2 = AK.Get(WKG.KnowledgeState, "actor_a", rumorFact.factID)
        eq(refA2.provenance, "witnessed", "corroboration upgraded provenance to witnessed")
        eq(AK.ResolveEpistemicStatus(rumorFact, refA2), "known", "corroborated fact becomes known")

        -- Subsequent high-confidence rumor cannot downgrade known ref back to told
        assert(WKG.Acquire("actor_a", rumorFact.factID, {
            authorized = true,
            provenance = "told",
            confidence = 0.99,
            learnedAt = 13,
        }))
        local refA3 = AK.Get(WKG.KnowledgeState, "actor_a", rumorFact.factID)
        eq(refA3.provenance, "witnessed", "told rumor did not downgrade witnessed fact")
        eq(AK.ResolveEpistemicStatus(rumorFact, refA3), "known", "status remains known")

        print("psychopatz_scoped_world_events_smoke: PASS")
    end)

    T.test("shocking_event_bus", function()
        -- uses shared kernel T
        T.addPackagePaths()

        -- Smoke test for bounded spatial PsychopatzShockingEventBus and catalog isolation.

        package.path = table.concat({
            (T.layerRoot("common_shared") .. "?.lua"),
            (T.layerRoot("runtime_shared") .. "?.lua"),
            package.path,
        }, ";")

        require "PsychopatzCore/Composition/PC_SharedComposition"
        local Catalog = require "PsychopatzCore/Kernel/PC_CapabilityCatalog"
        local Bus = PsychopatzCore.Require("core.shocking_events", "shocking_bus_smoke")
        if type(Bus) ~= "table" then
            Bus = PsychopatzCore.ShockingEventBus
        end

        local function assertEqual(actual, expected, msg)
            if actual ~= expected then
                error((msg or "mismatch") .. ": expected=" .. tostring(expected) .. " actual=" .. tostring(actual))
            end
        end

        Bus.Reset()

        -- 1. Emit + spatial QueryNear + z-delta + radius + sort order
        local deliveredCount = 0
        local ownerFn = function(ev)
            if ev and ev.eventType == "shock.gunfire" then
                deliveredCount = deliveredCount + 1
            end
        end
        Bus.Subscribe("shock.gunfire", ownerFn, "smoke_owner")
        -- Duplicate subscription for same listener + owner must remain idempotent
        Bus.Subscribe("shock.gunfire", ownerFn, "smoke_owner")

        local e1, s1 = Bus.Emit({
            eventType = "shock.gunfire",
            x = 100,
            y = 100,
            z = 0,
            radius = 24,
            severity = 80,
            dedupKey = "tile:100:100",
            at = 1000,
        })
        assert(e1 ~= nil and s1 == "emitted", "first emit must succeed")
        assertEqual(deliveredCount, 1, "idempotent subscriber must receive once")

        -- Dedup within window
        local eDedup, sDedup = Bus.Emit({
            eventType = "shock.gunfire",
            x = 100,
            y = 100,
            z = 0,
            radius = 24,
            severity = 90,
            dedupKey = "tile:100:100",
            at = 1500,
        })
        assertEqual(eDedup.id, e1.id, "dedup must return existing event")
        assertEqual(sDedup, "deduplicated", "dedup status expected")
        assertEqual(e1.severity, 90, "dedup should keep max severity")
        assertEqual(deliveredCount, 1, "dedup must not re-fire subscribers")

        -- Another event in same area with lower severity
        Bus.Emit({
            eventType = "shock.suspicious_sound",
            x = 105,
            y = 100,
            z = 0,
            radius = 20,
            severity = 40,
            at = 1600,
        })

        -- Far away event + wrong floor
        Bus.Emit({
            eventType = "shock.gunfire",
            x = 300,
            y = 300,
            z = 0,
            radius = 20,
            severity = 95,
            at = 1600,
        })
        Bus.Emit({
            eventType = "shock.gunfire",
            x = 102,
            y = 100,
            z = 2,
            radius = 20,
            severity = 99,
            at = 1600,
        })

        local near = Bus.QueryNear(104, 100, 0, 25, { at = 1700 })
        assertEqual(#near, 2, "expected 2 nearby same-floor shocking events")
        assertEqual(near[1].eventType, "shock.gunfire", "higher severity must sort first")
        assertEqual(near[2].eventType, "shock.suspicious_sound", "lower severity sorts second")

        -- 2. Capacity eviction (MAX_EVENTS = 128) leaves zero spatial cell leaks
        for i = 1, 160 do
            Bus.Emit({
                eventType = "shock.burst",
                x = 500 + (i % 10),
                y = 500,
                z = 0,
                radius = 12,
                severity = 30,
                at = 2000 + i,
            })
        end
        local stats = Bus.GetStats()
        assertEqual(stats.activeCount, 128, "activeCount must remain capped at MAX_EVENTS=128")
        assert(stats.evicted >= 30, "excess events must be evicted cleanly")
        local farBurst = Bus.QueryNear(100, 100, 0, 30, { at = 3000 })
        assertEqual(#farBurst, 0, "evicted early events must leave zero spatial bucket entries")

        -- 3. TTL Expiry + Prune
        local pruned = Bus.Prune(2000 + 20000)
        assertEqual(pruned, 128, "Prune must expire all stale events after TTL")
        assertEqual(Bus.GetStats().activeCount, 0, "all expired events pruned")

        -- 4. Catalog exclusion from DynamicTrading packs
        local function packContains(packId, capId)
            local pack = Catalog.packs[packId]
            assert(pack ~= nil, "missing pack " .. packId)
            for i = 1, #pack.capabilities do
                if pack.capabilities[i] == capId then return true end
            end
            return false
        end
        assertEqual(Catalog.descriptors["core.shocking_events"] ~= nil, true,
            "core.shocking_events descriptor must be registered")
        assertEqual(packContains("pack.trading_common", "core.shocking_events"), false,
            "core.shocking_events must be excluded from pack.trading_common")
        assertEqual(packContains("pack.trading_abstract", "core.shocking_events"), false,
            "core.shocking_events must be excluded from pack.trading_abstract")
        assertEqual(packContains("pack.trading_hoomans", "core.shocking_events"), false,
            "core.shocking_events must be excluded from pack.trading_hoomans")

        Bus.ClearOwner("smoke_owner")
        assertEqual(Bus._listeners["shock.gunfire"], nil, "ClearOwner must remove listener cleanly")

        print("psychopatz shocking event bus smoke: ok")
    end)

    T.test("survivor_world_bounds", function()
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

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local World = require
            "PsychopatzCore/SurvivorWorld/PsychopatzSurvivorWorld"
        local Registry = World.Registry
        local Types = World.Types
        local Persistence = World.Persistence

        equal(Registry.MAX_FACTIONS, 256, "faction bound")
        equal(Registry.MAX_COMMUNITIES, 512, "community bound")
        equal(Registry.MAX_LOCATIONS, 4096, "location bound")
        equal(Registry.MAX_GROUPS, 1024, "group bound")
        equal(Registry.MAX_SECTORS, 4096, "sector bound")
        equal(Registry.MAX_DISCOVERY_PLAYERS, 256,
            "discovery-player bound")
        equal(Types.MAX_GROUP_MEMBERS, 128, "group-member bound")
        equal(Types.MAX_DISCOVERY_ENTRIES, 4096,
            "discovery-entry bound")
        equal(Persistence.MAX_BYTES, 32 * 1024 * 1024,
            "world persistence byte bound")

        local registry = assert(World.NewRegistry({ worldSeed = 99117 }))
        for index = 1, Registry.MAX_FACTIONS do
            local faction, reason = registry:AddFaction({
                factionID = "faction_bound_" .. tostring(index),
                name = "Bound Faction " .. tostring(index),
                archetypeID = "survivor",
            })
            truthy(faction, reason)
        end

        local overflow, overflowReason = registry:AddFaction({
            factionID = "faction_bound_overflow",
            name = "Overflow",
            archetypeID = "survivor",
        })
        equal(overflow, nil, "faction capacity rejects overflow")
        equal(overflowReason, "survivor_world_capacity_exceeded",
            "faction overflow reason")

        local members = {}
        for index = Types.MAX_GROUP_MEMBERS + 20, 1, -1 do
            members[#members + 1] =
                "npc_member_" .. string.format("%03d", index)
        end
        local group = assert(Types.NormalizeGroup({
            groupID = "agroup_bound",
            factionID = "faction_bound_1",
            memberActorIDs = members,
            groupType = "TRADER",
            state = "IDLE",
            mission = "IDLE",
            location = {
                locationID = "aloc_bound",
                kind = "TEMPORARY",
                x = 1, y = 2, z = 0,
            },
        }, 99117, "agroup_bound"))
        equal(#group.memberActorIDs, Types.MAX_GROUP_MEMBERS,
            "direct normalized member list is bounded")
        equal(group.memberActorIDs[1], "npc_member_001",
            "bounded member list deterministic/sorted")

        local tooMany = {}
        for index = 1, Types.MAX_GROUP_MEMBERS + 1 do
            tooMany[index] = "npc_overflow_" .. tostring(index)
        end
        local rejected, rejectedReason = registry:AddGroup({
            groupID = "agroup_overflow",
            factionID = "faction_bound_1",
            memberActorIDs = tooMany,
            location = { x = 1, y = 2, z = 0 },
        })
        equal(rejected, nil, "registry rejects oversized member input")
        equal(rejectedReason, "survivor_world_group_member_capacity",
            "oversized member reason")

        local first = Types.DeterministicID(
            "group", 99117, "psector_1", 42)
        local second = Types.DeterministicID(
            "group", 99117, "psector_1", 42)
        equal(first, second, "deterministic group ID")
        truthy(#first <= Types.ID_MAX_LENGTH,
            "deterministic ID bounded")

        print("psychopatz_survivor_world_bounds_smoke: PASS")
    end)

    T.test("survivor_world_client_knowledge", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local CLIENT = T.layerRoot("runtime_client")
        local RUNTIME_SHARED =
            T.layerRoot("runtime_shared")
        local COMMON = T.layerRoot("common_shared")
        package.path = CLIENT .. "?.lua;" .. RUNTIME_SHARED .. "?.lua;"
            .. COMMON .. "?.lua;" .. package.path

        PsychopatzCore = {}
        local projection = {
            actorID = "actor:knowledge:one",
            groupID = "group:knowledge:one",
            displayName = "Roaming Trader",
            factionID = "faction:knowledge:one",
        }
        local listCalls = 0
        local discovery

        package.preload[
            "PsychopatzCore/Actors/PsychopatzActorProjectionClient"
        ] = function()
            return {
                Get = function() return projection end,
                List = function() listCalls = listCalls + 1 return { projection } end,
                Request = function() return true end,
            }
        end
        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldPresentation"
        ] = function()
            return {
                NewSelection = function() return {} end,
                SpreadOverlaps = function(entries) return entries end,
                SelectActor = function(selection, actorID)
                    selection.selectedActorID = actorID
                    return selection
                end,
                HighlightActor = function(selection, actorID)
                    selection.highlightedActorID = actorID
                    return selection
                end,
                TrackActor = function(selection, actorID)
                    selection.trackedActorID = actorID
                    return selection
                end,
                ResolveTracked = function() return projection end,
            }
        end

        local Client = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
        Client.FindDiscovery = function(kind, entityID)
            if kind == "group" and entityID == projection.groupID then
                return discovery
            end
            return nil
        end

        local undiscovered = assert(Client.GetActorKnowledge(projection.actorID))
        assert(undiscovered.state == "unknown" and not undiscovered.nameKnown,
            "missing discovery disclosed an unknown group member")
        discovery = { phase = 2 }
        local unknown = assert(Client.GetActorKnowledge(projection.actorID))
        assert(unknown.state == "unknown" and unknown.nameKnown == false,
            "uncontacted Core actor projection was exposed as known")
        assert(unknown.knownName == nil and unknown.factionID == nil,
            "uncontacted Core actor leaked identity/faction details")

        discovery.phase = 3
        local known = assert(Client.GetActorKnowledge(projection.actorID))
        assert(known.state == "known" and known.nameKnown == true,
            "contacted Core actor projection did not reveal identity")
        assert(known.knownName == projection.displayName
            and known.factionID == projection.factionID,
            "contacted Core actor lost canonical identity/faction data")

        Client.RegisterActorKnowledgeProvider("Unavailable", { get = function() return nil end })
        assert(Client.GetActorKnowledge(projection.actorID, { provider = "Unavailable" }) == nil,
            "unavailable knowledge adapter fell back to a raw name")
        local before = listCalls
        assert(Client.GetTracked() == nil, "untracked map resolved an actor")
        Client.Selection.trackedActorID = projection.actorID
        for frame = 1, 120 do
            assert(Client.GetTracked() == projection, "tracked actor lookup changed")
        end
        assert(listCalls == before, "tracking sorted the full population per frame")
        projection.sourceID = "OtherProvider"
        assert(Client.GetTracked() == nil, "tracking admitted a different projection source")
        local authorized = false
        PsychopatzCore.Debug = { CanUse = function() return authorized end }
        assert(Client.SetDebugPresentationEnabled(true) == false, "unauthorized debug enabled")
        authorized = true
        assert(Client.SetDebugPresentationEnabled(true))
        assert(Client.IsDebugPresentationEnabled(), "authorized shared debug did not enable")
        authorized = false
        assert(not Client.IsDebugPresentationEnabled(), "revoked permission retained debug")
        assert(Client.SetDebugPresentationEnabled(false), "debug could not disable after revoke")
        print("psychopatz_survivor_world_client_knowledge_smoke: PASS")
    end)

    T.test("survivor_world_discovery", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local COMMON = T.layerRoot("common_shared")
        package.path = COMMON .. "?.lua;" .. package.path

        local World = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"

        local plan = assert(World.Bootstrap.BuildPlan({
            seedString = "discovery-fixture",
            anchor = { x = 5000, y = 6000, z = 0 },
            communityCount = 3,
            groupCount = 3,
        }))
        local registry = assert(World.NewRegistry({
            worldSeed = plan.worldSeed,
        }))
        local actors = Actors.NewRegistry()
        assert(World.Bootstrap.Commit(registry, plan, actors))

        local Discovery = World.Discovery
        local key = "player:discovery-fixture"
        local communityID = plan.communities[1].communityID
        local groupID = plan.groups[1].groupID

        assert(Discovery.RegisterEntityProvider("fixture_signals", {
            list = function()
                return {
                    {
                        entityID = "signal:fixture",
                        kind = "signal",
                        name = "Fixture signal",
                        x = 5100,
                        y = 6100,
                        z = 0,
                    },
                }
            end,
        }))

        local entities = Discovery.ListWorldEntities(registry, 10)
        local kinds = { community = 0, group = 0, signal = 0 }
        for _, entity in ipairs(entities) do
            kinds[entity.kind] = (kinds[entity.kind] or 0) + 1
        end
        assert(kinds.community == 3, "community entities")
        assert(kinds.group == 3, "group entities")
        assert(kinds.signal == 1, "signal provider entity")

        local rumored, reason, changed = Discovery.SetPhase(
            registry,
            key,
            "settlement",
            communityID,
            Discovery.PHASE_RUMORED,
            "radio",
            10
        )
        assert(rumored and reason == "advanced" and changed == true,
            "settlement alias rumor")
        local repeated, repeatedReason, repeatedChanged =
            Discovery.SetPhase(
                registry,
                key,
                "community",
                communityID,
                Discovery.PHASE_RUMORED,
                "radio",
                11
            )
        assert(repeated and repeatedReason == "unchanged"
            and repeatedChanged ~= true,
            "discovery phases must be monotonic")

        local rumorSnapshot =
            Discovery.BuildSnapshot(registry, key, 11)
        local rumorEntity
        for _, entry in ipairs(rumorSnapshot.entities) do
            if entry.entityID == communityID then
                rumorEntity = entry
                break
            end
        end
        assert(rumorEntity, "rumored community snapshot")
        assert(rumorEntity.phaseName == "RUMORED", "rumor phase name")
        assert(rumorEntity.approximate == true, "rumor must be approximate")
        local liveCommunity = registry:GetCommunity(communityID)
        assert(
            rumorEntity.x ~= liveCommunity.home.x
                or rumorEntity.y ~= liveCommunity.home.y,
            "rumored coordinate should be deterministically offset"
        )

        local knownFaction, factionReason =
            Discovery.MarkFactionKnown(
                registry,
                key,
                "community",
                communityID,
                "conversation",
                12
            )
        assert(knownFaction and factionReason == "advanced",
            "faction reveal")
        assert(knownFaction.factionKnown == true,
            "faction knowledge")

        local arrived, arrivalReason = Discovery.MarkArrived(
            registry,
            key,
            "mobile_group",
            groupID,
            Discovery.PRESENCE_ABSENT,
            "traversal",
            13
        )
        assert(arrived and arrivalReason == "advanced",
            "group arrival")
        assert(arrived.phase == Discovery.PHASE_LOCATED,
            "arrival locates entity")
        assert(arrived.arrivalState == Discovery.ARRIVAL_SEARCHED,
            "arrival search state")
        assert(arrived.searchedAt == 13, "searched timestamp retained")

        local contacted, contactReason = Discovery.MarkContacted(
            registry,
            key,
            "group",
            groupID,
            "conversation",
            14
        )
        assert(contacted and contactReason == "advanced",
            "group contact")
        assert(contacted.phase == Discovery.PHASE_CONTACTED,
            "contacted phase")
        assert(contacted.arrivalState == Discovery.ARRIVAL_CONTACTED,
            "contacted arrival state")
        assert(contacted.presenceStatus == Discovery.PRESENCE_PRESENT,
            "contact confirms presence")
        assert(contacted.contactedAt == 14,
            "contacted timestamp retained")

        local signalCount = assert(Discovery.DiscoverAll(
            registry,
            key,
            "signals",
            Discovery.PHASE_LOCATED,
            "debug",
            15
        ))
        assert(signalCount == 1, "signal debug scope")

        local nearbyGroup = registry:GetGroup(groupID)
        local nearbyPos = registry:ProjectGroupPosition(groupID, 15)
        local nearCount = assert(Discovery.DiscoverNearby(
            registry,
            key,
            nearbyPos,
            {
                group = 1,
                community = 1,
                default = 0,
            },
            "proximity",
            15
        ))
        assert(nearCount >= 0, "nearby scan")

        local persisted = registry:GetDiscovery()
        local player = assert(persisted.players[key],
            "discovery must persist in SurvivorWorld snapshot")
        assert(player.entities.community[communityID],
            "community discovery persisted")
        assert(player.entities.group[groupID].contactedAt == 14,
            "contact timestamp persisted through normalization")
        assert(player.entities.signal["signal:fixture"],
            "signal discovery persisted")

        local resetSignal, resetSignalReason, resetSignalChanged =
            Discovery.ResetEntity(
                registry,
                key,
                "signal",
                "signal:fixture"
            )
        assert(resetSignal
            and resetSignalReason == "reset"
            and resetSignalChanged == true,
            "single-entity discovery reset")
        local afterSignalReset =
            registry:GetDiscovery().players[key]
        assert(afterSignalReset.entities.signal["signal:fixture"] == nil,
            "single-entity reset left signal discovery")
        assert(afterSignalReset.entities.group[groupID] ~= nil,
            "single-entity reset erased unrelated group discovery")

        local reset, resetReason, resetChanged =
            Discovery.ResetPlayer(registry, key)
        assert(reset and resetReason == "reset"
            and resetChanged == true, "discovery reset")
        local afterReset = registry:GetDiscovery().players[key]
        assert(afterReset, "reset keeps player discovery record")
        assert(next(afterReset.entities.community) == nil,
            "community discoveries reset")
        assert(next(afterReset.entities.group) == nil,
            "group discoveries reset")
        assert(next(afterReset.entities.signal) == nil,
            "signal discoveries reset")

        Discovery.UnregisterEntityProvider("fixture_signals")
        print("psychopatz_survivor_world_discovery_smoke: PASS")
    end)

    T.test("survivor_world_dynamic_group", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local COMMON = T.layerRoot("common_shared")
        package.path = COMMON .. "?.lua;" .. package.path

        local SurvivorWorld = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"

        local registry = SurvivorWorld.NewRegistry({
            worldSeed = 424242,
        })
        local actorRegistry = Actors.NewRegistry()

        local faction = assert(registry:UpsertFaction({
            id = "faction:dynamic:test",
            seed = 7,
            name = "Road Traders",
            archetypeID = "trader",
            status = "active",
        }))
        local community = assert(registry:UpsertCommunity({
            id = "community:dynamic:test",
            seed = 8,
            factionID = faction.id,
            name = "Road Camp",
            mode = "settled",
            status = "active",
            home = {
                x = 100,
                y = 200,
                z = 0,
                radius = 24,
            },
            memberActorIDs = {},
            population = 0,
        }))

        local plan, reason =
            SurvivorWorld.Generation.BuildGroupPlan({
                worldSeed = registry:WorldSeed(),
                sectorID = "psector_1_1",
                serial = 100001,
                source = "TEST_DYNAMIC_GROUP",
                locationID = "location_dynamic_test",
                location = { x = 333, y = 444, z = 0 },
                locationKind = "temporary",
                factionID = faction.id,
                factionName = faction.name,
                factionArchetypeID = faction.archetypeID,
                groupType = "CARAVAN",
                initialMission = "TRADE",
                memberCount = 3,
            })
        assert(plan, reason)
        plan.homeCommunityID = community.id

        local group
        group, reason = SurvivorWorld.Bootstrap.CommitGroupPlan(
            registry,
            plan,
            actorRegistry
        )
        assert(group, reason)
        assert(group.id == plan.groupID,
            "committed group identity changed")
        assert(group.homeCommunityID == community.id,
            "committed group lost canonical home community")
        assert(group.location.x == 333 and group.location.y == 444,
            "committed group lost requested canonical location")
        assert(#group.memberActorIDs == 3,
            "committed group member count changed")
        assert(actorRegistry:Count() == 3,
            "generated group did not create canonical actors")
        assert(actorRegistry:Get(group.leaderActorID),
            "generated leader actor missing")
        assert(registry:GetLocation("location_dynamic_test"),
            "generated group location was not committed")

        local leader = actorRegistry:Get(group.leaderActorID)
        local affiliation = leader.extensions
            and leader.extensions[
                SurvivorWorld.Bootstrap.AFFILIATION_EXTENSION
            ] or nil
        assert(affiliation and affiliation.groupID == group.id,
            "generated actor lost canonical group affiliation")
        assert(affiliation.communityID == nil,
            "mobile-group actor unexpectedly became a resident-community member")

        print("psychopatz_survivor_world_dynamic_group_smoke: PASS")
    end)

    T.test("survivor_world_generation", function()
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

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"
        local World = require
            "PsychopatzCore/SurvivorWorld/PsychopatzSurvivorWorld"
        local Generation = World.Generation

        local seedA = Generation.ResolveWorldSeed({
            seedString = "survivor-world-fixture",
        })
        local seedB = Generation.ResolveWorldSeed({
            seedString = "survivor-world-fixture",
        })
        equal(seedA, seedB, "world seed deterministic")
        truthy(seedA > 0, "world seed positive")

        -- Core ships unified Kentucky-themed baseline faction name pools; adopters
        -- may register additional or override pools via Profiles.RegisterNamePool.
        equal(Generation.GenerationSeed(
            123, "GROUP", "psector_1_2", 7, "fixture"),
            1945112353, "PNC-compatible generation seed")
        local settlerA = Generation.Profiles.FactionName("settler", 12345)
        local settlerB = Generation.Profiles.FactionName("settler", 12345)
        equal(settlerA, settlerB, "core settler faction-name determinism")
        truthy(settlerA ~= "Survivor Group",
            "core settler faction name is themed, not generic fallback")
        local looterA = Generation.Profiles.FactionName("looter", 12345)
        truthy(string.find(looterA, "The ", 1, true) == 1,
            "core looter faction name uses gang-style article")
        truthy(settlerA ~= looterA,
            "core archetypes produce distinct naming styles")
        local settlerDedup = Generation.Profiles.FactionName(
            "settler", 12345, { usedNames = { [settlerA] = true } })
        truthy(settlerDedup ~= settlerA,
            "collision avoidance picks a distinct faction name")
        equal(Generation.Profiles.RegisterNamePool("fixture_looter", {
            first = { "Broken" },
            second = { "Fangs" },
            site = { "Hold" },
            article = true,
        }), true, "adopter name pool registers")
        equal(Generation.Profiles.FactionName("fixture_looter", 12345),
            "The Broken Fangs", "registered faction-name determinism")
        equal(Generation.Profiles.CommunityName(
            "fixture_looter", "The Broken Fangs", 12345),
            "Broken Fangs Hold", "registered community-name determinism")
        equal(Generation.Profiles.CommunityName(
            "fixture_looter", "The Broken Hold", 12345),
            "Broken Hold", "duplicate trailing site word collapses cleanly")

        local Geo = require "PsychopatzCore/Actors/PsychopatzFactionGeography"
        equal(Geo.ResolvePlaceName({ x = 10720, y = 9780 }), "Muldraugh",
            "geography resolves Muldraugh")
        equal(Geo.ResolvePlaceName({ x = 11610, y = 6910 }), "West Point",
            "geography resolves West Point")
        equal(Geo.ResolvePlaceName({ x = 6310, y = 5310 }), "Riverside",
            "geography resolves Riverside")
        equal(Geo.ResolvePlaceName({ x = 50000, y = 50000 }), nil,
            "geography returns nil far outside Knox Country")

        local Emblems = require "PsychopatzCore/Actors/PsychopatzFactionEmblems"
        local wolfEmblem = Emblems.Generate("looter", "motif-seed-1", "The Red Wolves")
        equal(wolfEmblem.backgroundColorID, "red", "red wolves gets red banner")
        equal(wolfEmblem.layers[1].symbolID, "Pawprint", "red wolves gets pawprint symbol")
        local treeEmblem = Emblems.Generate("settler", "motif-seed-2", "Pine Hollow Watch")
        equal(treeEmblem.backgroundColorID, "green", "pine hollow gets green banner")
        equal(treeEmblem.layers[1].symbolID, "Tree", "pine hollow gets tree symbol")

        local FactionNames = require "PsychopatzCore/Actors/PsychopatzFactionNames"
        equal(FactionNames.BuildTag("Dixie Line Freight Co."), "DLF",
            "tag extracts clean initials")
        equal(FactionNames.BuildShortName("Dixie Line Freight Co."), "Dixie Line",
            "shortName trims corporate suffix")
        equal(FactionNames.IsLegacyFallbackName("Survivor Group"), true,
            "detects legacy fallback name")
        equal(FactionNames.IsLegacyFallbackName("Muldraugh Watch"), false,
            "does not flag themed faction name")

        local identity = FactionNames.BuildIdentity("settler", "id-seed-9", {
            location = { x = 10700, y = 9800 },
            locationKind = "farm",
        })
        truthy(type(identity.name) == "string" and identity.name ~= "Survivor Group",
            "identity produces themed name")
        truthy(type(identity.shortName) == "string" and #identity.shortName > 0,
            "identity produces shortName")
        truthy(type(identity.tag) == "string" and #identity.tag >= 2,
            "identity produces tag")
        truthy(type(identity.siteName) == "string" and #identity.siteName > 0,
            "identity produces siteName")

        local RuntimeStore = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldRuntimeStore"
        local mockReg = {
            snapshot = {
                factions = {
                    fc_legacy = {
                        id = "fc_legacy",
                        seed = 4242,
                        name = "Survivor Group",
                        archetypeID = "refugee",
                    },
                    fc_custom = {
                        id = "fc_custom",
                        seed = 9999,
                        name = "West Point Watch",
                        archetypeID = "settler",
                    },
                },
                communities = {
                    cm_legacy = {
                        id = "cm_legacy",
                        factionID = "fc_legacy",
                        name = "Survivor Group Camp",
                    },
                },
                groups = {},
            },
        }
        local repaired = RuntimeStore.SanitizeLoadedRegistry(mockReg)
        equal(repaired, 1, "legacy migration renames exactly one legacy faction")
        truthy(mockReg.snapshot.factions.fc_legacy.name ~= "Survivor Group",
            "legacy faction renamed")
        truthy(mockReg.snapshot.factions.fc_legacy.shortName ~= nil,
            "legacy migration populates shortName")
        truthy(mockReg.snapshot.factions.fc_legacy.tag ~= nil,
            "legacy migration populates tag")
        truthy(type(mockReg.snapshot.factions.fc_legacy.emblem) == "table",
            "legacy migration syncs emblem")
        equal(mockReg.snapshot.factions.fc_custom.name, "West Point Watch",
            "non-legacy faction untouched")
        truthy(not string.find(string.lower(mockReg.snapshot.communities.cm_legacy.name), "survivor group", 1, true),
            "legacy community renamed with faction")

        local sectorID, sx, sy = Generation.SectorID(2450, -150, 1000)
        equal(sectorID, "psector_2_-1", "sector id")
        equal(sx, 2, "sector x")
        equal(sy, -1, "sector y")
        local center = assert(Generation.SectorCenter(sectorID, 1000))
        equal(center.x, 2500, "sector center x")
        equal(center.y, -500, "sector center y")

        local communityRequest = {
            worldSeed = seedA,
            sectorID = sectorID,
            serial = 7,
            source = "fixture",
            locationID = "aloc_generation_community",
            location = { x = 2400, y = -100, z = 0 },
        }
        local communityA = assert(
            Generation.BuildCommunityPlan(communityRequest))
        local communityB = assert(
            Generation.BuildCommunityPlan(communityRequest))
        equal(Json.Encode(communityA), Json.Encode(communityB),
            "community plan deterministic")
        truthy(communityA.factionID:match("^fc_[a-z0-9]+_[a-z0-9]+$"),
            "community faction id prefix")
        truthy(communityA.communityID:match("^cm_[a-z0-9]+_[a-z0-9]+$"),
            "community id prefix")
        equal(#communityA.memberActorIDs,
            communityA.initialPopulation, "community actor plan count")
        equal(communityA.leaderActorID,
            communityA.memberActorIDs[1], "community leader actor")

        local groupRequest = {
            worldSeed = seedA,
            sectorID = sectorID,
            serial = 11,
            source = "fixture",
            locationID = "aloc_generation_group",
            location = { x = 2600, y = -300, z = 0 },
        }
        local groupA = assert(Generation.BuildGroupPlan(groupRequest))
        local groupB = assert(Generation.BuildGroupPlan(groupRequest))
        equal(Json.Encode(groupA), Json.Encode(groupB),
            "group plan deterministic")
        truthy(groupA.groupID:match("^gr_[a-z0-9]+_[a-z0-9]+$"),
            "group id prefix")
        equal(#groupA.memberActorIDs, groupA.memberCount,
            "group actor plan count")
        equal(groupA.leaderActorID, groupA.memberActorIDs[1],
            "group leader actor")
        for _, actorID in ipairs(groupA.memberActorIDs) do
            truthy(actorID:match("^n_[a-z0-9]+_[a-z0-9]+$"), "actor id prefix")
        end

        local existingMemberPlan = assert(Generation.BuildGroupPlan({
            worldSeed = seedA,
            sectorID = sectorID,
            serial = 12,
            source = "community_formation",
            factionID = communityA.factionID,
            factionArchetypeID = communityA.factionArchetypeID,
            groupType = "SCAVENGER",
            locationID = communityA.locationID,
            location = communityA.location,
            memberActorIDs = {
                "npc_existing_one",
                "npc_existing_two",
            },
        }))
        equal(existingMemberPlan.memberCount, 2,
            "existing-member group count")
        equal(existingMemberPlan.memberActorIDs[1],
            "npc_existing_one", "existing member one preserved")
        equal(existingMemberPlan.memberActorIDs[2],
            "npc_existing_two", "existing member two preserved")
        equal(existingMemberPlan.factionPlan, nil,
            "existing faction does not create duplicate faction plan")
        local invalidMemberPlan, invalidMemberReason =
            Generation.BuildGroupPlan({
                worldSeed = seedA,
                sectorID = sectorID,
                serial = 13,
                source = "community_formation",
                factionID = communityA.factionID,
                locationID = communityA.locationID,
                location = communityA.location,
                memberActorIDs = {
                    "npc_duplicate",
                    "npc_duplicate",
                },
            })
        equal(invalidMemberPlan, nil,
            "duplicate supplied members rejected")
        equal(invalidMemberReason,
            "group_plan_member_ids_invalid",
            "duplicate supplied-member reason")

        local canonicalBefore = Json.Encode(groupA)
        truthy(Generation.Policies.Register("fixture.policy", {
            BuildExtension = function(plan)
                return {
                    equipmentProfile = "physical-only",
                    observedGroupID = plan.groupID,
                }
            end,
        }), "register generation policy")
        local extensions = Generation.BuildPolicyExtensions(
            groupA,
            { provider = "Hoomans" })
        equal(extensions["fixture.policy"].equipmentProfile,
            "physical-only", "policy extension value")
        equal(extensions["fixture.policy"].observedGroupID,
            groupA.groupID, "policy receives canonical plan")
        equal(Json.Encode(groupA), canonicalBefore,
            "policy cannot mutate canonical plan")
        local groupAfterPolicy = assert(
            Generation.BuildGroupPlan(groupRequest))
        equal(Json.Encode(groupAfterPolicy), canonicalBefore,
            "registered adopter policy does not change canonical plan")
        truthy(Generation.Policies.Unregister("fixture.policy"),
            "unregister generation policy")

        for index = 1, Generation.MAX_POLICIES do
            truthy(Generation.Policies.Register(
                "capacity.policy." .. tostring(index),
                { BuildExtension = function() return { ok = true } end }
            ), "register bounded policy " .. tostring(index))
        end
        local policyOverflow, policyOverflowReason =
            Generation.Policies.Register("capacity.policy.overflow", {
                BuildExtension = function() return { ok = true } end,
            })
        equal(policyOverflow, false, "policy capacity rejects overflow")
        equal(policyOverflowReason, "generation_policy_capacity",
            "policy capacity reason")
        for index = 1, Generation.MAX_POLICIES do
            Generation.Policies.Unregister(
                "capacity.policy." .. tostring(index))
        end

        for _, forbidden in ipairs({
            "equipment", "facilities", "jobs", "combatProfile",
            "behaviorProfile", "body", "ai", "needs",
        }) do
            equal(groupA[forbidden], nil,
                "group plan excludes " .. forbidden)
            equal(communityA[forbidden], nil,
                "community plan excludes " .. forbidden)
        end

        equal(package.loaded["PNC/Core/Factions/PNC_FactionNameGenerator"], nil,
            "generation does not import PNC")
        equal(package.loaded["DTCommon/DTCommon_TraderWorld"], nil,
            "generation does not import DynamicTrading")

        print("psychopatz_survivor_world_generation_smoke: PASS")
    end)

    T.test("survivor_world_generation_sources", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local COMMON = T.layerRoot("common_shared")
        package.path = COMMON .. "?.lua;" .. package.path

        local SurvivorWorld = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Generation = SurvivorWorld.Generation
        local Sources = Generation.Sources

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal")
                    .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        Sources.ResetForTests()
        truthy(Sources.Register("fixture:trader", {
            generationKind = "group",
            maxCommitted = 1,
            cooldownHours = 4,
            defaults = {
                groupType = "CARAVAN",
                initialMission = "TRADE",
                sectorID = "psector_0_0",
                locationID = "location_fixture_trader",
                location = { x = 333, y = 444, z = 0 },
                memberCount = 2,
            },
        }), "register group source")

        local registry = SurvivorWorld.NewRegistry({
            worldSeed = 424242,
        })
        local actorRegistry = Actors.NewRegistry()

        local group, status, plan = Generation.GenerateGroup(
            registry,
            actorRegistry,
            "fixture:trader",
            {
                idempotencyKey = "caravan:first",
                createdAt = 10,
                factionArchetypeID = "trader",
                memberSpecs = {
                    { presetID = "fixture.leader", role = "leader" },
                    { presetID = "fixture.member", role = "guard" },
                },
            }
        )
        assert(group, status)
        equal(status, "committed", "first source request commits")
        equal(plan.source, "fixture:trader", "source is canonicalized")
        equal(plan.requestKey, "caravan:first", "request key persisted in plan")
        equal(#group.memberActorIDs, 2, "source default member count")
        equal(actorRegistry:Count(), 2, "canonical actors created once")

        local repeated, repeatedStatus = Generation.GenerateGroup(
            registry,
            actorRegistry,
            "fixture:trader",
            {
                idempotencyKey = "caravan:first",
                createdAt = 10,
                factionArchetypeID = "trader",
                memberSpecs = {
                    { presetID = "fixture.leader", role = "leader" },
                    { presetID = "fixture.member", role = "guard" },
                },
            }
        )
        truthy(repeated, "repeated source request returns canonical group")
        equal(repeated.id, group.id, "repeated request keeps group identity")
        equal(repeatedStatus, "already_committed",
            "repeated request is idempotent")
        equal(actorRegistry:Count(), 2,
            "repeated request does not create actors")

        local conflicting, conflictingReason = Generation.GenerateGroup(
            registry,
            actorRegistry,
            "fixture:trader",
            {
                idempotencyKey = "caravan:first",
                createdAt = 10,
                memberCount = 3,
            }
        )
        equal(conflicting, nil, "idempotency key cannot change payload")
        equal(conflictingReason, "generation_request_key_conflict",
            "idempotency conflict reason")

        truthy(Sources.Register("fixture:cooldown", {
            generationKind = "group",
            cooldownHours = 4,
            defaults = {
                sectorID = "psector_0_0",
                locationID = "location_fixture_cooldown",
                location = { x = 10, y = 20, z = 0 },
                memberCount = 1,
            },
        }), "register cooldown source")
        local cooldownGroup = assert(Generation.GenerateGroup(
            registry,
            actorRegistry,
            "fixture:cooldown",
            { idempotencyKey = "cooldown:first", createdAt = 30 }
        ))
        truthy(cooldownGroup, "cooldown source first request commits")
        local throttled, throttledReason = Generation.GenerateGroup(
            registry,
            actorRegistry,
            "fixture:cooldown",
            { idempotencyKey = "cooldown:second", createdAt = 32 }
        )
        equal(throttled, nil, "source cooldown rejects early request")
        equal(throttledReason, "generation_source_cooldown",
            "source cooldown reason")

        local capped, cappedReason = Generation.GenerateGroup(
            registry,
            actorRegistry,
            "fixture:trader",
            {
                idempotencyKey = "caravan:second",
                createdAt = 15,
            }
        )
        equal(capped, nil, "source cap rejects second group")
        equal(cappedReason, "generation_source_cap_reached",
            "source cap reason")

        truthy(Sources.Register("fixture:disabled", {
            generationKind = "group",
            enabled = false,
            defaults = {
                locationID = "location_fixture_disabled",
                location = { x = 1, y = 2, z = 0 },
            },
        }), "register disabled source")
        local disabled, disabledReason = Generation.GenerateGroup(
            registry,
            actorRegistry,
            "fixture:disabled",
            { idempotencyKey = "disabled:first" }
        )
        equal(disabled, nil, "disabled source does not generate")
        equal(disabledReason, "generation_source_disabled",
            "disabled source reason")

        truthy(Sources.Register("fixture:community", {
            generationKind = "community",
            defaults = {
                sectorID = "psector_0_0",
                locationID = "location_fixture_community",
                location = { x = 555, y = 666, z = 0 },
                factionArchetypeID = "settler",
                initialPopulation = 2,
            },
        }), "register community source")
        local community, communityStatus = Generation.GenerateCommunity(
            registry,
            actorRegistry,
            "fixture:community",
            { idempotencyKey = "community:first", createdAt = 20 }
        )
        assert(community, communityStatus)
        equal(communityStatus, "committed", "community source commits")
        equal(actorRegistry:Count(), 5,
            "community source creates canonical actors")

        truthy(Sources.SetEnabled("fixture:disabled", true),
            "source activation toggles centrally")
        truthy(Sources.SetEnabled("fixture:disabled", false),
            "source can be disabled again")
        truthy(Sources.Unregister("fixture:disabled"),
            "source unregisters without touching canonical data")
        truthy(registry:GetGroup(group.id),
            "unregister does not remove canonical group")
        truthy(registry:GetCommunity(community.id),
            "unregister does not remove canonical community")

        Sources.ResetForTests()
        print("psychopatz_survivor_world_generation_sources_smoke: PASS")
    end)

    T.test("survivor_world_map_distribution", function()
        -- uses shared kernel T
        T.addPackagePaths()

        -- Comprehensive test for unified PsychopatzCore SurvivorWorld map & packet
        -- distribution (SP + MP): many visible NPCs, moving NPCs, hidden/undiscovered
        -- visibility culling, unchanged-skip, sub-quantum jitter suppression, and
        -- targeted per-player delivery.

        local COMMON = T.layerRoot("common_shared")
        local SERVER = T.layerRoot("runtime_server")
        local CLIENT = T.layerRoot("runtime_client")
        package.path = table.concat({
            COMMON .. "?.lua",
            SERVER .. "?.lua",
            CLIENT .. "?.lua",
            package.path,
        }, ";")

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal")
                    .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local serverMode = true
        isClient = function() return false end
        isServer = function() return serverMode end

        local currentMs = 1000
        getTimestampMs = function() return currentMs end
        getGameTime = function()
            return { getWorldAgeHours = function() return 24 end }
        end

        local playerA = {
            getOnlineID = function() return 1 end,
            getUsername = function() return "alice" end,
            getX = function() return 1000 end,
            getY = function() return 1000 end,
        }
        local playerB = {
            getOnlineID = function() return 2 end,
            getUsername = function() return "bob" end,
            getX = function() return 9000 end,
            getY = function() return 9000 end,
        }
        local onlinePlayers = { playerA, playerB }
        getOnlinePlayers = function() return onlinePlayers end
        local activeLocalPlayer = playerA
        getSpecificPlayer = function() return activeLocalPlayer end
        getPlayer = function() return activeLocalPlayer end

        local roots = {}
        ModData = {
            get = function(key) return roots[key] end,
            getOrCreate = function(key)
                roots[key] = roots[key] or {}
                return roots[key]
            end,
        }

        local serverHandlers = {}
        local clientHandlers = {}
        Events = {
            OnClientCommand = {
                Add = function(fn) serverHandlers[#serverHandlers + 1] = fn end,
            },
            OnServerCommand = {
                Add = function(fn) clientHandlers[#clientHandlers + 1] = fn end,
            },
            OnGameStart = { Add = function() end },
            OnCreatePlayer = { Add = function() end },
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
        }

        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.COMMAND_MODULE = "PsychopatzCore"
        PsychopatzCore.Debug = { CanUse = function() return false end }
        package.preload["PsychopatzCore/00_PsychopatzCore_Init"] =
            function() return PsychopatzCore end

        local packetsByPlayer = { alice = 0, bob = 0 }
        local lastPayloadByPlayer = {}
        sendServerCommand = function(target, module, command, args)
            local name = target:getUsername()
            packetsByPlayer[name] = (packetsByPlayer[name] or 0) + 1
            lastPayloadByPlayer[name] = args
            if target == activeLocalPlayer then
                for _, fn in ipairs(clientHandlers) do
                    fn(module, command, args)
                end
            end
        end
        triggerEvent = function(eventName, module, command, args)
            if eventName == "OnServerCommand" then
                local name = activeLocalPlayer:getUsername()
                packetsByPlayer[name] = (packetsByPlayer[name] or 0) + 1
                lastPayloadByPlayer[name] = args
                for _, fn in ipairs(clientHandlers) do
                    fn(module, command, args)
                end
            end
        end
        sendClientCommand = function(player, module, command, args)
            for _, fn in ipairs(serverHandlers) do
                fn(module, command, player, args)
            end
        end

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        Actors.DefaultRegistry = Actors.NewRegistry()
        PsychopatzCore.Actors = Actors

        local World = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        World.RuntimeStore.ResetForTests()
        local registry = assert(World.ActivateRuntime({ worldSeed = 9001 }))
        assert(registry:UpsertFaction({
            id = "faction_visible_a",
            name = "Alice Survivors",
            archetypeID = "settler",
        }))
        assert(registry:UpsertFaction({
            id = "faction_visible_b",
            name = "Bob Survivors",
            archetypeID = "settler",
        }))
        assert(registry:UpsertFaction({
            id = "faction_hidden",
            name = "Hidden Nomads",
            archetypeID = "wanderer",
        }))

        local function addActor(id, factionID, x, y)
            local actor = assert(Actors.DefaultRegistry:Create({
                actorId = id,
                ownerMod = "ProjectHoomans",
                identity = { displayName = "NPC " .. id },
                providerLease = {
                    owner = "ProjectHoomans",
                    provider = "ProjectHoomans",
                    state = "materialized",
                    bodyID = "body:" .. id,
                },
                world = {
                    location = {
                        position = { x = x, y = y, z = 0 },
                    },
                },
                extensions = {
                    ["PsychopatzCore.SurvivorWorld"] = {
                        factionID = factionID,
                    },
                },
            }))
            return actor
        end

        -- 60 actors near Player A (1000, 1000)
        for i = 1, 60 do
            addActor("actor_a_" .. tostring(i), "faction_visible_a",
                1000 + (i % 10) * 4, 1000 + math.floor(i / 10) * 4)
        end
        -- 10 actors near Player B (9000, 9000)
        for i = 1, 10 do
            addActor("actor_b_" .. tostring(i), "faction_visible_b",
                9000 + i * 3, 9000 + i * 2)
        end
        -- 30 hidden distant actors at (5000, 5000) (out of range for both A and B)
        for i = 1, 30 do
            addActor("actor_hidden_" .. tostring(i), "faction_hidden",
                5000 + i * 2, 5000 + i * 2)
        end

        -- Register a proximity visibility filter (simulating SP/MP server visibility culling)
        local VISIBILITY_RADIUS = 150
        assert(World.Presentation.RegisterEntryFilter("test:proximity_visibility", {
            filter = function(entry, _, _, player)
                if not player then return true end
                local dx = entry.position.x - player:getX()
                local dy = entry.position.y - player:getY()
                return (dx * dx + dy * dy) <= (VISIBILITY_RADIUS * VISIBILITY_RADIUS)
            end,
        }))

        local Sync = require
            "PsychopatzCore/Actors/PsychopatzActorProjectionServer"
        local ProjServer = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldProjectionServer"
        local SwClient = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"

        Sync.ResetForTests()

        -- 1. MP initial broadcast: each player gets ONLY its visible actors
        local sentCount = ProjServer.Publish()
        equal(sentCount, 2, "MP initial broadcast should reach both players")
        equal(packetsByPlayer.alice, 1, "alice initial packet count")
        equal(packetsByPlayer.bob, 1, "bob initial packet count")
        equal(#lastPayloadByPlayer.alice.entries, 60,
            "alice must receive exactly 60 visible actors (not hidden or bob's)")
        equal(#lastPayloadByPlayer.bob.entries, 10,
            "bob must receive exactly 10 visible actors (not hidden or alice's)")
        equal(#SwClient.ListActors(true), 60,
            "alice client store populated with 60 visible actors")

        -- 2. Unchanged broadcast: 0 packets sent to both players
        local redundantSent = ProjServer.Publish()
        equal(redundantSent, 0, "unchanged broadcast must send 0 packets")
        equal(packetsByPlayer.alice, 1, "alice packet count unchanged")
        equal(packetsByPlayer.bob, 1, "bob packet count unchanged")

        -- 3. Periodic client poll with knownRevision when nothing changed: 0 server packets
        currentMs = 2500
        SwClient.RequestActorsIfDue(1000)
        equal(packetsByPlayer.alice, 1,
            "periodic client poll with matching revision & digest must send 0 packets")

        local livePositions = {}
        assert(World.Presentation.RegisterPositionProvider("test:live_positions", {
            priority = 500,
            resolve = function(actor)
                return livePositions[actor.actorId]
            end,
        }))

        -- 4. Sub-quantum jitter (0.1 tiles < 0.5 quantum): 0 packets sent
        local actorA1 = assert(Actors.DefaultRegistry:Get("actor_a_1"))
        local baseA1X = actorA1.world.location.position.x
        local baseA1Y = actorA1.world.location.position.y
        livePositions["actor_a_1"] = { x = baseA1X + 0.1, y = baseA1Y, z = 0 }
        equal(ProjServer.Publish(), 0, "sub-quantum jitter must send 0 packets")

        -- 5. Hidden NPC moves 50 tiles (still invisible to both A and B): 0 packets!
        livePositions["actor_hidden_1"] = { x = 5050, y = 5050, z = 0 }
        equal(ProjServer.Publish(), 0,
            "moving invisible NPC must send 0 packets to all clients")

        -- 6. Visible NPC near Alice moves 5 tiles: ONLY Alice receives a packet!
        livePositions["actor_a_1"] = { x = baseA1X + 5, y = baseA1Y, z = 0 }
        equal(ProjServer.Publish(), 1,
            "moving NPC near Alice must send packet ONLY to Alice")
        equal(packetsByPlayer.alice, 2, "alice received movement update")
        equal(packetsByPlayer.bob, 1, "bob received 0 packets for Alice's NPC")

        -- 7. Hidden NPC enters Bob's visibility radius: ONLY Bob receives a packet!
        livePositions["actor_hidden_1"] = { x = 9010, y = 9010, z = 0 }
        equal(ProjServer.Publish(), 1,
            "NPC entering Bob's visibility must send packet ONLY to Bob")
        equal(packetsByPlayer.alice, 2, "alice unaffected by Bob's new NPC")
        equal(packetsByPlayer.bob, 2, "bob received update with newly visible NPC")
        equal(#lastPayloadByPlayer.bob.entries, 11,
            "bob now sees 11 actors")

        -- 8. SP mode check (isServer() == false, local player via triggerEvent)
        serverMode = false
        activeLocalPlayer = playerA
        Sync.ResetForTests()
        packetsByPlayer.alice = 0
        equal(ProjServer.Publish(), 1, "SP initial publish sends 1 local snapshot")
        equal(packetsByPlayer.alice, 1, "SP local player received snapshot")
        equal(ProjServer.Publish(), 0, "SP unchanged publish sends 0 snapshots")
        livePositions["actor_a_1"] = { x = baseA1X + 5, y = baseA1Y + 4, z = 0 }
        equal(ProjServer.Publish(), 1, "SP moving visible NPC sends 1 update")

        -- Cleanup filter/provider so they don't leak if required in a shared runner
        World.Presentation.UnregisterPositionProvider("test:live_positions")
        World.Presentation.UnregisterEntryFilter("test:proximity_visibility")

        print("psychopatz_survivor_world_map_distribution_smoke: PASS")
    end)

    T.test("unified_archetypes_and_compact_ids", function()
        T.addPackagePaths()
        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Definitions/Archetypes")
        local Reg = Actors.Archetypes
        T.equal(Reg, Actors.Archetypes, "auto-loaded archetypes register into Actors.Archetypes singleton")
        T.truthy(Reg:Count() >= 13, "all 13 canonical base archetypes registered")
        for _, id in ipairs({
            "general", "medic", "mechanic", "provisioner", "builder", "scavenger",
            "arms", "quartermaster", "outfitter", "tech", "drifter",
            "guard.shotgun", "guard.sidearm",
        }) do
            T.truthy(Reg:Has(id), "missing canonical archetype: " .. id)
        end

        local okExt, extReason = Reg:Extend("medic", {
            extensions = { ["test.domain"] = { tier = "specialist", weight = 2 } },
            tags = { "test_tag" },
        })
        T.truthy(okExt and extReason == "extended", "Extend attaches namespaced extension")
        local okAgain, againReason = Reg:Extend("medic", {
            extensions = { ["test.domain"] = { tier = "specialist", weight = 2 } },
            tags = { "test_tag" },
        })
        T.truthy(okAgain and againReason == "already_extended", "Extend is idempotent")
        local matched = Reg:ListByExtension("test.domain")
        T.equal(#matched, 1, "ListByExtension returns only matching archetypes")
        T.equal(matched[1].id, "medic", "ListByExtension returns medic")

        local Gen = require "PsychopatzCore/World/SurvivorWorld/Generation/PsychopatzSurvivorWorldGenerationCore"
        T.equal(Gen.Slug("Redstone Trading Caravan"), "redst", "slug strips boilerplate")
        T.equal(Gen.Slug("The Survivor Group"), "gen", "slug falls back when only boilerplate")
        local idA = Gen.EntityID("trader", 12345, "sec_1", 1, "Redstone Trading Caravan")
        local idB = Gen.EntityID("trader", 12345, "sec_1", 2, "Redstone Trading Caravan")
        T.truthy(idA:match("^tr_redst_[a-z0-9][a-z0-9][a-z0-9][a-z0-9][a-z0-9]$"), "compact trader id format: " .. tostring(idA))
        T.truthy(idA ~= idB, "serial produces distinct collision-free ids")
    end)
end)

return T.finish("world_survivors.world_knowledge_travel_core")
