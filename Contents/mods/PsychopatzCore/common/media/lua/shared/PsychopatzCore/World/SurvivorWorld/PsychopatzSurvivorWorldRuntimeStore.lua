-- Unified ModStorage binary persistence for PsychopatzCore.SurvivorWorld.
-- Splits snapshots into 3 binary shards (static, dynamic + scavengeLedger,
-- discovery) under worlds/<worldUuid>/core/ with zero ModData chunking.

local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
local Registry = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldRegistry"
local Persistence = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldPersistence"
local ScavengeLedger = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldScavengeLedger"
local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
local Backend = require "PsychopatzCore/Storage/PsychopatzStorageBackend"

local Store = {
    STORE_ID = "core.survivor_world",
    SCHEMA_VERSION = 1,
    Registry = nil,
    Active = false,
    Loaded = false,
    Dirty = false,
    HooksInstalled = false,
    LastResult = nil,
}

local function authority()
    return RuntimeRole.AllowsServerCode()
end

local function ensureRegistered()
    if not StoreManager.getStore(Store.STORE_ID) then
        StoreManager.registerStore({
            storeId = Store.STORE_ID,
            namespace = "core",
            scope = "world",
            baseName = "survivor_world",
            priority = 25,
            schemaVersion = Store.SCHEMA_VERSION,
        })
    end
end

local function ensureRegistry(spec)
    if Store.Registry then return Store.Registry end
    local registry, reason = Registry.new(spec or {})
    if not registry then return nil, reason end
    Store.Registry = registry
    return registry
end

function Store.GetRegistry() return Store.Registry end
function Store.Snapshot() return Store.Registry and Store.Registry:Snapshot() or nil end

function Store.MarkDirty(reason)
    if not Store.Registry then return false, "survivor_world_registry_unattached" end
    Store.Dirty = true
    Store.LastMutationReason = tostring(reason or "unspecified")
    return true
end

local function isFiniteNumber(v)
    v = tonumber(v)
    return v ~= nil and v == v and v ~= math.huge and v ~= -math.huge
end

function Store.SanitizeLoadedRegistry(registry)
    if type(registry) ~= "table" or type(registry.snapshot) ~= "table" then return 0 end
    local repaired = 0
    local groups = type(registry.snapshot.groups) == "table" and registry.snapshot.groups or {}
    local emptyGhostIDs = {}
    for groupID, group in pairs(groups) do
        if type(group) == "table" then
            if type(group.memberActorIDs) == "table" and #group.memberActorIDs == 0 then
                emptyGhostIDs[#emptyGhostIDs + 1] = groupID
            else
                if type(group.journey) == "table" then
                    local j = group.journey
                    if not isFiniteNumber(j.startAt) or not isFiniteNumber(j.eta)
                        or not isFiniteNumber(j.speed) or tonumber(j.speed) <= 0
                        or not isFiniteNumber(j.x) or not isFiniteNumber(j.y)
                    then
                        group.journey = nil
                        if group.state == "TRAVELING" then group.state = "IDLE" end
                        repaired = repaired + 1
                    end
                end
                if type(group.location) == "table" then
                    if not isFiniteNumber(group.location.x) then
                        group.location.x = 0; repaired = repaired + 1
                    end
                    if not isFiniteNumber(group.location.y) then
                        group.location.y = 0; repaired = repaired + 1
                    end
                end
            end
        end
    end
    for i = 1, #emptyGhostIDs do
        groups[emptyGhostIDs[i]] = nil
        repaired = repaired + 1
    end
    -- One-time migration: rename legacy "Survivor Group" factions deterministically
    -- using their archetype, seed, and existing name set, and sync their banner motif.
    local factions = type(registry.snapshot.factions) == "table" and registry.snapshot.factions or nil
    if factions then
        local FactionNames = require "PsychopatzCore/Actors/PsychopatzFactionNames"
        local Emblems = require "PsychopatzCore/Actors/PsychopatzFactionEmblems"
        local legacyIDs = {}
        local usedNames = {}
        local usedCommunityNames = {}
        local communities = type(registry.snapshot.communities) == "table" and registry.snapshot.communities or nil
        if communities then
            for _, community in pairs(communities) do
                if type(community) == "table" and type(community.name) == "string" then
                    usedCommunityNames[string.lower(community.name)] = true
                end
            end
        end
        for fid, faction in pairs(factions) do
            if type(faction) == "table" and faction.name then
                if FactionNames.IsLegacyFallbackName(faction.name) then
                    legacyIDs[#legacyIDs + 1] = fid
                else
                    usedNames[string.lower(tostring(faction.name))] = true
                end
            end
        end
        if #legacyIDs > 0 then
            local function sortAsc(a, b) return a < b end
            local util = PsychopatzCore and PsychopatzCore.Util or nil
            if util and type(util.sort) == "function" then
                util.sort(legacyIDs, sortAsc)
            else
                table.sort(legacyIDs, sortAsc)
            end
            for i = 1, #legacyIDs do
                local fid = legacyIDs[i]
                local faction = factions[fid]
                local arch = faction.archetypeID or "settler"
                local seed = faction.seed or fid
                local identity = FactionNames.BuildIdentity(arch, seed, {
                    usedNames = usedNames,
                    usedNamesNormalized = true,
                    usedCommunityNames = usedCommunityNames,
                    usedCommunityNamesNormalized = true,
                })
                faction.name = identity.name
                faction.shortName = identity.shortName
                faction.tag = identity.tag
                faction.leaderSurname = identity.leaderSurname
                faction.emblem = Emblems.Generate(arch, tostring(seed), identity.name)
                usedNames[string.lower(identity.name)] = true
                if communities then
                    for _, community in pairs(communities) do
                        if type(community) == "table"
                            and tostring(community.factionID or "") == tostring(fid)
                            and type(community.name) == "string"
                            and string.find(string.lower(community.name), "survivor group", 1, true)
                        then
                            community.name = identity.siteName
                            usedCommunityNames[string.lower(identity.siteName)] = true
                        end
                    end
                end
                repaired = repaired + 1
            end
        end
    end
    return repaired
end

function Store.Load()
    if not authority() then return false, "server_authority_required" end
    if not Store.Active then return false, "survivor_world_not_active" end
    if not Backend.isAvailable() then return false, "storage_unavailable" end
    local registry, reason = ensureRegistry()
    if not registry then return false, reason end
    ensureRegistered()
    local uuid, mErr = StoreManager.ensureWorldMounted()
    if not uuid then return false, mErr end

    local staticData, stStatic = StoreManager.loadShard(Store.STORE_ID, "static", nil, function(r)
        return r:readValue()
    end)
    if not staticData then
        if stStatic == "missing" then
            Store.Loaded = true
            if registry:Revision() <= 0 then Store.Dirty = false end
            Store.LastResult = { action = "load", accepted = true, reason = "empty" }
            return true, "empty"
        end
        Store.LastResult = { action = "load", accepted = false, reason = stStatic }
        return false, stStatic
    end

    local dynData = StoreManager.loadShard(Store.STORE_ID, "dynamic", nil, function(r)
        return { groups = r:readValue(), scavengeLedger = r:readValue() }
    end) or {}
    local discData = StoreManager.loadShard(Store.STORE_ID, "discovery", nil, function(r)
        return r:readValue()
    end)

    local world = {
        worldSeed = staticData.worldSeed,
        revision = staticData.revision,
        factions = staticData.factions,
        communities = staticData.communities,
        locations = staticData.locations,
        population = staticData.population,
        groups = dynData.groups,
        discovery = discData,
    }
    local ok, loadReason = registry:Load({
        schema = Persistence.SCHEMA,
        schemaVersion = Persistence.SCHEMA_VERSION,
        world = world,
    })
    Store.LastResult = { action = "load", accepted = ok == true, reason = loadReason }
    if ok then
        local repaired = Store.SanitizeLoadedRegistry(registry)
        if type(dynData.scavengeLedger) == "table" then
            ScavengeLedger.RestoreSnapshot(dynData.scavengeLedger)
        end
        Store.Loaded = true
        Store.Dirty = repaired > 0
    end
    return ok, loadReason
end

function Store.Save()
    if not authority() then return false, "server_authority_required" end
    if not Store.Active then return false, "survivor_world_not_active" end
    if not Backend.isAvailable() then return false, "storage_unavailable" end
    local registry, reason = ensureRegistry()
    if not registry then return false, reason end
    if not Store.Dirty and Store.Loaded then return false, "not_dirty" end
    ensureRegistered()
    local uuid, mErr = StoreManager.ensureWorldMounted()
    if not uuid then return false, mErr end

    local encoded, encErr = Persistence.Encode(registry:Snapshot())
    if not encoded or type(encoded.world) ~= "table" then
        Store.LastResult = { action = "save", accepted = false, reason = encErr }
        return false, encErr
    end
    local w = encoded.world
    local skipOpts = { skipIfUnchanged = true }
    local okS, errS = StoreManager.commitShard(Store.STORE_ID, "static", nil, function(sw)
        sw:beginSection(1, 0):writeValue({
            worldSeed = w.worldSeed,
            revision = w.revision,
            factions = w.factions,
            communities = w.communities,
            locations = w.locations,
            population = w.population,
        })
    end, skipOpts)
    if not okS then return false, errS end

    local ledger = ScavengeLedger.ExportSnapshot()
    local okD, errD = StoreManager.commitShard(Store.STORE_ID, "dynamic", nil, function(sw)
        local sec = sw:beginSection(1, 0)
        sec:writeValue(w.groups)
        sec:writeValue(ledger)
    end, skipOpts)
    if not okD then return false, errD end

    local okP, errP = StoreManager.commitShard(Store.STORE_ID, "discovery", nil, function(sw)
        sw:beginSection(1, 0):writeValue(w.discovery)
    end, skipOpts)
    if not okP then return false, errP end

    Store.Dirty = false
    Store.Loaded = true
    Store.LastResult = { action = "save", accepted = true }
    return true, "saved"
end

local function installHooks()
    if Store.HooksInstalled or not authority() then return end
    Store.HooksInstalled = true
    if Events and Events.OnInitGlobalModData and type(Events.OnInitGlobalModData.Add) == "function" then
        Events.OnInitGlobalModData.Add(function()
            if Store.Active and not Store.Loaded then Store.Load() end
        end)
    end
    StoreManager.registerSaveCallback(Store.STORE_ID, function()
        if authority() and Store.Active then Store.Save() end
    end)
end

function Store.Activate(spec)
    if not authority() then return nil, "server_authority_required" end
    local registry, reason = ensureRegistry(spec)
    if not registry then return nil, reason end
    Store.Active = true
    ensureRegistered()
    installHooks()
    if not Store.Loaded and Backend.isAvailable() and StoreManager.getMountedWorldUuid() then
        local ok, loadErr = Store.Load()
        if not ok and loadErr ~= "empty" then return nil, loadErr end
    end
    return registry
end

function Store.Replace(snapshot, reason)
    if not authority() then return nil, "server_authority_required" end
    local registry, failure = Registry.new({ snapshot = snapshot })
    if not registry then return nil, failure end
    Store.Registry = registry
    Store.Active = true
    Store.Loaded = true
    Store.Dirty = true
    Store.LastMutationReason = tostring(reason or "replaced")
    ensureRegistered()
    installHooks()
    return registry
end

function Store.ResetForTests()
    Store.Registry = nil
    Store.Active = false
    Store.Loaded = false
    Store.Dirty = false
    Store.LastResult = nil
    Store.LastMutationReason = nil
end

return Store
