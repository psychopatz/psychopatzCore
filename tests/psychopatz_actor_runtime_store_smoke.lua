local T = require "tests/support/test"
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

local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
local Store = Actors.RuntimeStore
assert(Store and Store.Registry == Actors.DefaultRegistry,
    "default actor registry was not attached to production store")
assert(#initCallbacks >= 1 and #saveCallbacks >= 1,
    "production persistence hooks were not installed")

-- Simulate GlobalModData initialization before actor creation. Other Core
-- capabilities may also register initialization callbacks.
for _, callback in ipairs(initCallbacks) do callback() end

local actor, reason = Actors.DefaultRegistry:Create({
    actorId = "actor:runtime-store:test",
    identitySeed = "runtime-store",
    world = { position = { x = 100, y = 200, z = 0 } },
})
assert(actor, reason)

local acquired = assert(Actors.Provider.Acquire(actor, {
    provider = "DTAbstract",
    owner = "abstract:lifecycle",
    authority = "server",
    now = 1,
}))
assert(Actors.DefaultRegistry:Commit(
    actor.actorId, { providerLease = acquired.providerLease }, actor.revision))

local current = Actors.DefaultRegistry:Get(actor.actorId)
local journey = assert(Actors.World.StartJourney(current.world, actor.actorId, {
    journeyID = "journey:runtime-store:test",
    origin = { x = 100, y = 200, z = 0 },
    destination = { x = 300, y = 200, z = 0 },
    speed = 20,
    startAt = 1,
}, 1))
assert(Actors.DefaultRegistry:Commit(
    actor.actorId, { world = journey }, current.revision))

-- Real production OnSave callback writes the canonical registry to ModStorage.
for _, callback in ipairs(saveCallbacks) do callback() end
local shardFound = false
for path in pairs(mem.files) do
    if string.find(path, "/core/actors_tombstones", 1, true) then
        shardFound = true
        break
    end
end
assert(shardFound, "OnSave did not persist actor registry shards")

-- A fresh registry attaches through the production runtime store and loads the
-- existing GlobalModData payload automatically.
local fresh = Actors.NewRegistry()
Store.Registry = nil
Store.Loaded = false
local attached, attachReason = Store.Attach(fresh)
assert(attached, attachReason)

local restored = assert(fresh:Get("actor:runtime-store:test"),
    "fresh registry did not restore actor")
assert(restored.providerLease.provider == "DTAbstract"
    and restored.providerLease.state == "abstract",
    "provider lease did not survive production reload")
assert(restored.world.journey
    and restored.world.journey.journeyID == "journey:runtime-store:test",
    "journey did not survive production reload")
assert(Actors.World.ProjectPosition(restored.world, 6).x == 200,
    "restored journey projection is incorrect")

-- Bug 3c regression: saving after mutating 1 actor's hot field skips all unchanged cold/hot buckets
local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
for i = 1, 20 do
    assert(fresh:Create({
        actorId = "actor:dirty-skip:" .. tostring(i),
        identitySeed = "seed-" .. tostring(i),
        world = { position = { x = i * 10, y = 20, z = 0 } },
    }))
end
assert(Store.Save())
local beforeCommits = StoreManager.getDiagnostics().perStore[Store.STORE_ID].commits
local target = assert(fresh:Get("actor:dirty-skip:7"))
assert(fresh:Commit(target.actorId, { world = { position = { x = 999, y = 20, z = 0 } } }, target.revision))
assert(Store.Save())
local afterCommits = StoreManager.getDiagnostics().perStore[Store.STORE_ID].commits
assert(afterCommits - beforeCommits == 1,
    "expected exactly 1 hot bucket commit on single hot mutation, got " .. tostring(afterCommits - beforeCommits))

print("psychopatz_actor_runtime_store_smoke: PASS")
