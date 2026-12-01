local T = require "tests/support/test"
T.addPackagePaths()

local ROOT = T.layerRoot("common_shared")
package.path = ROOT .. "?.lua;" .. package.path

local ActorInventory =
    require "PsychopatzCore/Actors/PsychopatzActorInventory"
local GroupRoute =
    require "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzSurvivorWorldGroupRoute"

-- 1. Verify ActorInventory:List() sorts >550 items cleanly via iterative heapsort.
local ledger = assert(ActorInventory.CreateForActor(
    "inventory:large:sort", "large-sort-seed", { starterItems = {} }))
for i = 550, 1, -1 do
    local padded = string.format("item:%04d", i)
    assert(ledger:Add({
        fullType = "Base.Bandage",
        itemId = padded,
    }))
end

local listed = ledger:List()
assert(#listed == 550, "expected 550 items, got " .. tostring(#listed))
for i = 2, #listed do
    assert(listed[i - 1].itemId < listed[i].itemId,
        "list out of order at " .. tostring(i))
end
local smallestPayload, smallestMode = ActorInventory.ToSmallestPayload(ledger)
assert(smallestPayload ~= nil and smallestMode ~= nil,
    "ToSmallestPayload succeeded on 550 items")

-- 2. Verify GroupRoute.Normalize populates route.cumulative aligned with points.
local route = GroupRoute.Normalize({
    { x = 0, y = 0, z = 0 },
    { x = 30, y = 0, z = 0 },
    { x = 30, y = 40, z = 0 },
    { x = 60, y = 40, z = 0 },
}, { x = 0, y = 0, z = 0 }, { x = 60, y = 40, z = 0 })

assert(type(route.cumulative) == "table", "route.cumulative populated")
assert(#route.cumulative == #route.points,
    "cumulative length matches points length")
assert(route.cumulative[1] == 0, "cumulative[1] == 0")
assert(math.abs(route.cumulative[2] - 30) < 0.01, "cumulative[2] == 30")
assert(math.abs(route.cumulative[3] - 70) < 0.01, "cumulative[3] == 70")
assert(math.abs(route.cumulative[4] - route.totalDistance) < 0.01,
    "final cumulative matches totalDistance")

print("PASS: psychopatz_actor_inventory_large_sort_smoke")
