-- World manifest, worlds/index.json tracking, WorldCatalog mount/flush,
-- and safe manual orphan-world pruning (never blind auto-delete).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local function _sortAsc(a, b) return a < b end
local Backend = require "PsychopatzCore/Storage/PsychopatzStorageBackend"
local LocalStore = require "PsychopatzCore/Storage/PsychopatzLocalStore"
local ShardIO = require "PsychopatzCore/Storage/PsychopatzShardIO"
local WorldCatalog = require "PsychopatzCore/Storage/PsychopatzWorldCatalog"
local WorldAnchor = require "PsychopatzCore/Storage/PsychopatzWorldAnchor"
local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
local Json = require "PsychopatzCore/Serialization/PsychopatzJson"

local WorldIndex = {
    MANIFEST_SCHEMA = 1,
    INDEX_SCHEMA = 1,
    WORLDS_INDEX_PATH = "worlds/index.json",
}

function WorldIndex.listWorlds()
    local text = Backend.readText(WorldIndex.WORLDS_INDEX_PATH)
    if text then
        local parsed = Json.Decode(text)
        if type(parsed) == "table" and type(parsed.worlds) == "table" then
            return parsed
        end
    end
    return { schemaVersion = WorldIndex.INDEX_SCHEMA, worlds = {} }
end

function WorldIndex.flushCatalogIfDirty(state)
    if not state.mountedUuid or not WorldCatalog.isDirty() then return true end
    if RuntimeRole.IsPureClient() then return true end
    local basePath = "worlds/" .. state.mountedUuid .. "/catalog"
    local ok, err = ShardIO.write(state, basePath, WorldCatalog.SCHEMA_VERSION, false, function(writer)
        local sec = writer:beginSection(1, 0)
        WorldCatalog.encodeToSection(sec)
    end)
    if ok then WorldCatalog.clearDirty() end
    return ok, err
end

function WorldIndex.loadWorldMeta(state, worldUuid)
    if RuntimeRole.IsPureClient() then return true end
    local catSnap = ShardIO.readShard(state, "worlds/" .. worldUuid .. "/catalog", WorldCatalog.SCHEMA_VERSION, function(reader)
        return WorldCatalog.decodeSectionData(reader)
    end, "core.catalog")
    if catSnap then
        WorldCatalog.applyDecoded(catSnap)
    end
    local manifest = ShardIO.readShard(state, "worlds/" .. worldUuid .. "/manifest", WorldIndex.MANIFEST_SCHEMA, function(reader)
        local _ = reader:readString()
        local _ = reader:readString()
        local _ = reader:readI64()
        local count = reader:readU16()
        local entries = {}
        for i = 1, count do
            local p = reader:readString()
            local g = reader:readI64()
            if p then entries[#entries + 1] = { p = p, g = g } end
        end
        return entries
    end, "core.manifest")
    if type(manifest) == "table" then
        for i = 1, #manifest do
            local entry = manifest[i]
            state.knownShards[entry.p] = true
            state.shardGen[entry.p] = entry.g
        end
    end
    return true
end

function WorldIndex.writeManifestAndIndex(state, nowMsFn, force)
    if not state.mountedUuid or RuntimeRole.IsPureClient() then return true, false end
    if force ~= true and state.lastManifestCommits ~= nil and state.lastManifestCommits == state.diag.commits then
        return true, false
    end
    local uuid = state.mountedUuid
    local shards = {}
    local prefix = "worlds/" .. uuid .. "/"
    for path, _ in pairs(state.knownShards) do
        if string.sub(path, 1, #prefix) == prefix then
            shards[#shards + 1] = path
        end
    end
    PC_Util.sort(shards, _sortAsc)
    local saveName = (state.mountedMeta and state.mountedMeta.saveName) or WorldAnchor.getSaveName()
    local ts = nowMsFn()
    ShardIO.write(state, "worlds/" .. uuid .. "/manifest", WorldIndex.MANIFEST_SCHEMA, false, function(writer)
        local sec = writer:beginSection(1, 0)
        sec:writeString(uuid)
        sec:writeString(saveName)
        sec:writeI64(ts)
        sec:writeU16(#shards)
        for i = 1, #shards do
            sec:writeString(shards[i])
            sec:writeI64(state.shardGen[shards[i]] or 0)
        end
    end)
    local index = WorldIndex.listWorlds()
    index.worlds[uuid] = {
        worldUuid = uuid,
        saveName = saveName,
        lastSavedMs = ts,
        shardCount = #shards,
        shards = shards,
    }
    Backend.writeText(WorldIndex.WORLDS_INDEX_PATH, Json.Encode(index), false)
    state.lastManifestCommits = state.diag.commits
    return true, true
end

function WorldIndex.pruneWorld(state, worldUuid)
    if RuntimeRole.IsPureClient() then
        state.diag.authorityRejects = state.diag.authorityRejects + 1
        return false, "client_prune_forbidden"
    end
    if worldUuid == state.mountedUuid then
        return false, "cannot_prune_active_world"
    end
    if not WorldAnchor.isValidUuid(worldUuid) then
        return false, "invalid_world_uuid"
    end
    local index = WorldIndex.listWorlds()
    local entry = index.worlds[worldUuid]
    local worldPrefix = "worlds/" .. worldUuid
    local deleted = 0

    if entry then
        for i = 1, #(entry.shards or {}) do
            local slotA, slotB = ShardIO.slotPaths(entry.shards[i])
            if Backend.delete(slotA) then deleted = deleted + 1 end
            if Backend.delete(slotB) then deleted = deleted + 1 end
        end
    end

    for _, fixed in ipairs({ "catalog", "manifest" }) do
        local slotA, slotB = ShardIO.slotPaths(worldPrefix .. "/" .. fixed)
        if Backend.delete(slotA) then deleted = deleted + 1 end
        if Backend.delete(slotB) then deleted = deleted + 1 end
    end

    -- Sweep any unindexed/orphan files left under worlds/<uuid>/ or worlds/<uuid>/<ns>/
    -- (ModStorage has no deleteDirectory; list() discovers unindexed crash leftovers).
    local sweepDirs = { worldPrefix }
    local namespaces = LocalStore.NAMESPACES or { "core", "trading", "hoomans" }
    for i = 1, #namespaces do
        sweepDirs[#sweepDirs + 1] = worldPrefix .. "/" .. namespaces[i]
    end
    for i = 1, #sweepDirs do
        local dir = sweepDirs[i]
        local listed = Backend.list(dir)
        for j = 1, #listed do
            if Backend.delete(dir .. "/" .. listed[j]) then
                deleted = deleted + 1
            end
        end
    end

    if not entry and deleted == 0 then
        return false, "world_not_found"
    end
    if entry then
        index.worlds[worldUuid] = nil
        Backend.writeText(WorldIndex.WORLDS_INDEX_PATH, Json.Encode(index), false)
    end
    return true, deleted
end

function WorldIndex.ensureMounted(state, mountFn)
    if state.mountedUuid then return state.mountedUuid end
    if RuntimeRole.IsPureClient() then
        local cliUuid = WorldAnchor.getActiveUuid()
        if cliUuid then
            mountFn(cliUuid, { saveName = "mp-client" })
            return cliUuid
        end
        return nil, "world_not_mounted"
    end
    local uuid, err = WorldAnchor.resolveOrCreate()
    if not uuid then return nil, err end
    mountFn(uuid, { saveName = WorldAnchor.getSaveName() })
    return uuid
end

return WorldIndex
