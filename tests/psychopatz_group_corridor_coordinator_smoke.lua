local T = require "tests/support/test"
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
