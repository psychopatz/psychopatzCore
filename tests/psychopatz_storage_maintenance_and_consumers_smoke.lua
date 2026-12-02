local T = require "tests/support/test"
T.addPackagePaths()

isClient = function() return false end
isServer = function() return false end
getTimeInMillis = function() return 100000 end
getGameTime = function()
    return { getWorldAgeHours = function() return 48 end }
end
local modDataRoots = {}
ModData = {
    getOrCreate = function(key)
        modDataRoots[key] = modDataRoots[key] or {}
        return modDataRoots[key]
    end,
    get = function(key) return modDataRoots[key] end,
}
Events = {
    OnInitGlobalModData = { Add = function() end },
    OnSave = { Add = function() end },
    OnServerStartSaving = { Add = function() end },
    OnMainMenuEnter = { Add = function() end },
    OnServerCommand = { Add = function() end },
    OnClientCommand = { Add = function() end },
    OnPlayerDeath = { Add = function() end },
}

local mem = T.installMemoryStorage()
local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
local WorldAnchor = require "PsychopatzCore/Storage/PsychopatzWorldAnchor"
local WorldCatalog = require "PsychopatzCore/Storage/PsychopatzWorldCatalog"
local ItemRegistry = require "PsychopatzCore/Inventory/PsychopatzItemTypeRegistry"
local PlayerIdentity = require "PsychopatzCore/Actors/PsychopatzPlayerIdentity"
local WorldKnowledge = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"
local Maintenance = require "PsychopatzCore/UI/PsychopatzStorageMaintenanceWindow"

-- 1. Mount an orphan world, write a shard, then switch to an active world.
local orphanUuid = WorldAnchor.generateUuid("orphan")
local activeUuid = WorldAnchor.generateUuid("active")
assert(StoreManager.mountWorld(orphanUuid, { saveName = "OldSave" }))
StoreManager.registerStore({
    storeId = "core.test_orphan",
    namespace = "core",
    scope = "world",
    baseName = "test_orphan",
    schemaVersion = 1,
})
assert(StoreManager.commitShard("core.test_orphan", nil, nil, function(w)
    w:beginSection(1, 0):writeU32(99)
end))
StoreManager.flushAll()

assert(StoreManager.mountWorld(activeUuid, { saveName = "ActiveSave" }))
WorldAnchor._activeUuid = activeUuid
StoreManager.flushAll()

local snap = assert(Maintenance.RequestList())
T.equal(snap.activeWorldUuid, activeUuid, "active world uuid reported")
T.equal(#Maintenance.rows, 2, "both worlds listed")

-- Refuses pruning active world
local okActive, errActive = Maintenance.RequestPrune(activeUuid)
T.falsy(okActive, "refuses pruning active world")
T.equal(errActive, "cannot_prune_active_world", "active prune rejection reason")

-- Prunes orphan world cleanly
local okOrphan, deletedCount = Maintenance.RequestPrune(orphanUuid)
T.truthy(okOrphan, "prunes inactive orphan world")
T.truthy(tonumber(deletedCount) and deletedCount >= 1, "deleted orphan files")
T.equal(#Maintenance.rows, 1, "only active world remains in index")

-- 2. ItemTypeRegistry delegates directly to WorldCatalog ITEMS domain
ItemRegistry.load(nil)
local id1 = assert(ItemRegistry.getId("Base.Axe", true))
local id2 = assert(WorldCatalog.getId(WorldCatalog.DOMAINS.ITEMS, "Base.Axe", false))
T.equal(id1, id2, "ItemTypeRegistry shares IDs with WorldCatalog.ITEMS")
T.equal(ItemRegistry.getFullType(id1), "Base.Axe", "ItemTypeRegistry resolves catalog ID")

-- 3. PlayerIdentity binary save/load round-trip
PlayerIdentity.Reset()
local issued = assert(PlayerIdentity.RegisterIssuedIdentity("char_smoke_001", "sp_slot_0"))
T.truthy(PlayerIdentity.SaveToStorage(), "PlayerIdentity saves to ModStorage")
PlayerIdentity.Reset()
T.falsy(PlayerIdentity.IsIssuedIdentity("char_smoke_001", "sp_slot_0"), "cleared before reload")
T.truthy(PlayerIdentity.LoadFromStorage(), "PlayerIdentity loads from ModStorage")
local validAfter, recAfter = PlayerIdentity.IsIssuedIdentity("char_smoke_001", "sp_slot_0")
T.truthy(validAfter and recAfter.uuid == issued.uuid, "PlayerIdentity survived binary reload")

-- 4. WorldKnowledge binary save/load round-trip
WorldKnowledge.Reset()
local fact = assert(WorldKnowledge.Publish({
    factID = "fact:smoke:storage",
    kind = "event",
    category = "danger",
    subject = "Muldraugh",
    provenance = "witnessed",
    createdAt = 40,
    expiresAt = 200,
}))
T.truthy(WorldKnowledge.Save({ now = 48 }), "WorldKnowledge saves to ModStorage")
WorldKnowledge.Reset()
T.falsy(WorldKnowledge.Ledger.Get(WorldKnowledge.LedgerState, fact.factID), "cleared before reload")
T.truthy(WorldKnowledge.Load({ now = 48 }), "WorldKnowledge loads from ModStorage")
T.truthy(WorldKnowledge.Ledger.Get(WorldKnowledge.LedgerState, fact.factID) ~= nil,
    "WorldKnowledge fact survived binary reload")

-- 5. Confirm zero legacy GlobalModData roots other than PsychopatzCore.WorldAnchor
for key in pairs(modDataRoots) do
    T.equal(key, WorldAnchor.MODDATA_KEY, "unexpected GlobalModData key: " .. tostring(key))
end

print("psychopatz_storage_maintenance_and_consumers_smoke: PASS")
