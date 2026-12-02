local T = require "tests/support/test"
T.addPackagePaths()

local COMMON =
    T.layerRoot("common_shared")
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

Events = {
    OnInitGlobalModData = { Add = function() end },
    OnSave = { Add = function() end },
}

local mem = T.installMemoryStorage()

local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
local Store = Actors.RuntimeStore

local reg = Actors.NewRegistry()
local longNote = string.rep("Utf8-\xc3\xa9-note-", 6000) -- >70KB string payload
for i = 1, 24 do
    local actor = assert(reg:Create({
        actorId = "actor:large:" .. tostring(i),
        identitySeed = "large-" .. tostring(i),
    }))
    if i == 1 then
        assert(reg:Commit(actor.actorId, {
            extensions = { largePayload = longNote },
        }, actor.revision))
    end
end

Store.Registry = reg
local saved, saveReason = Store.Save()
assert(saved == true, saveReason)

local shardCount = 0
for path in pairs(mem.files) do
    if string.find(path, "/core/actors_", 1, true) then
        shardCount = shardCount + 1
    end
end
assert(shardCount >= 4, "sharded actor store must write bucketed cold/hot binary shards")

local restored = Actors.NewRegistry()
Store.Registry = restored
local loaded, loadReason = Store.Load()
assert(loaded == true, loadReason)
assert(restored:Count() == 24, "sharded reload must restore all 24 actors")
assert(restored:Get("actor:large:1").extensions.largePayload == longNote,
    "binary codec must round-trip >65KB UTF-8 strings transparently")

print("psychopatz_actor_runtime_store_chunk_smoke: PASS")
