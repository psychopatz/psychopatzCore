local T = require "tests/support/test"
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
