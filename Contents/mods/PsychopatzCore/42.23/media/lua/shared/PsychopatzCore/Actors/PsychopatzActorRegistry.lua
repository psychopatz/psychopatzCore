local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local function _sortAsc(a, b) return a < b end
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local Identity = require "PsychopatzCore/Actors/PsychopatzActorIdentity"
local Lifecycle = require "PsychopatzCore/Actors/PsychopatzActorLifecycle"

local Registry = {}
Registry.__index = Registry
local Internal = {}

local function markProjectionDirty(reason)
    local core = PsychopatzCore
    local sync = core and core.ActorProjectionSync or nil
    if sync and type(sync.MarkDirty) == "function" then
        sync.MarkDirty(reason)
    end
end

local function notifyMutation(registry, kind, actorId, patch)
    local listener = registry and registry._mutationListener or nil
    if type(listener) == "function" then
        listener(kind, actorId, patch)
    end
end

Internal.markProjectionDirty = markProjectionDirty
Internal.notifyMutation = notifyMutation

do local _m = require "PsychopatzCore/Actors/PsychopatzActorRegistry_Spatial"; _m(Registry, Internal) end
do local _m = require "PsychopatzCore/Actors/PsychopatzActorRegistry_Identity"; _m(Registry, Internal) end
do local _m = require "PsychopatzCore/Actors/PsychopatzActorRegistry_Write"; _m(Registry, Internal) end
do local _m = require "PsychopatzCore/Actors/PsychopatzActorRegistry_Persistence"; _m(Registry, Internal) end

local DEFAULT_SPATIAL_CELL_SIZE = Internal.DEFAULT_SPATIAL_CELL_SIZE
local spatialRemove = Internal.spatialRemove
local spatialReset = Internal.spatialReset
local rebuildIdentityIndex = Internal.rebuildIdentityIndex
local mergeIdentityMetadata = Internal.mergeIdentityMetadata

function Registry.new()
    local registry = setmetatable({
        records = {},
        tombstones = {},
        tombstoneAliases = {},
        tombstoneAmbiguousAliases = {},
        revision = 0,
        lifecycleRevision = 0,
        gcMeta = { generation = 0, lastSweepAt = 0 },
        _spatialIndex = {
            cellSize = DEFAULT_SPATIAL_CELL_SIZE,
            builtRevision = -1,
            cells = {},
            membership = {},
        },
    }, Registry)
    registry.identityResolver = Identity.NewResolver()
    return registry
end

function Registry:Count()
    local count = 0
    for _ in pairs(self.records) do count = count + 1 end
    return count
end

function Registry:TombstoneCount()
    local count = 0
    for _ in pairs(self.tombstones or {}) do count = count + 1 end
    return count
end

function Registry:Has(actorId)
    return self.records[actorId] ~= nil
end

function Registry:HasReference(reference)
    if not self.identityResolver then rebuildIdentityIndex(self) end
    return self.identityResolver:Has(reference)
end

function Registry:Resolve(reference)
    if not self.identityResolver then rebuildIdentityIndex(self) end
    local resolved, reason = self.identityResolver:Resolve(reference)
    if not resolved then return nil, reason end
    local actor = self.records[resolved.recordID]
    if not actor then return nil, "actor_not_found" end
    return Util.clone(actor), resolved
end

-- Legacy direct removal kept for rollback/superseded paths when spec is omitted;
-- new callers should prefer :Retire() for death/departure and :HardDelete()
-- for proven rollback/uncommitted/superseded cleanup.
function Registry:Remove(actorId, spec)
    if spec ~= nil then
        local allowed, authErr = Lifecycle.RequireServerAuthority(spec)
        if not allowed then return nil, authErr end
    end
    local removed = self.records[actorId]
    if not removed then return nil, "actor_not_found" end
    local prevRevision = self.revision
    self.records[actorId] = nil
    local indexed, indexReason = rebuildIdentityIndex(self)
    if not indexed then
        self.records[actorId] = removed
        rebuildIdentityIndex(self)
        return nil, indexReason
    end
    self.revision = self.revision + 1
    if self._spatialIndex and self._spatialIndex.builtRevision == prevRevision then
        spatialRemove(self, actorId)
        self._spatialIndex.builtRevision = self.revision
    end
    markProjectionDirty("actor_removed")
    notifyMutation(self, "remove", actorId)
    return true
end

function Registry:HardDelete(actorId, spec)
    local allowed, authErr = Lifecycle.RequireServerAuthority(spec)
    if not allowed then return nil, authErr end
    if type(spec) ~= "table"
        or not Lifecycle.VALID_HARD_DELETE_REASONS[spec.reason]
    then
        return nil, "hard_delete_reason_required"
    end
    local removed = self.records[actorId]
    if not removed then
        if self.tombstones and self.tombstones[actorId] then
            return nil, "actor_retired"
        end
        return nil, "actor_not_found"
    end
    local prevRevision = self.revision
    self.records[actorId] = nil
    local indexed, indexReason = rebuildIdentityIndex(self)
    if not indexed then
        self.records[actorId] = removed
        rebuildIdentityIndex(self)
        return nil, indexReason
    end
    self.revision = self.revision + 1
    if self._spatialIndex and self._spatialIndex.builtRevision == prevRevision then
        spatialRemove(self, actorId)
        self._spatialIndex.builtRevision = self.revision
    end
    markProjectionDirty("actor_hard_deleted")
    notifyMutation(self, "remove", actorId)
    return true
end

function Registry:Retire(ref, spec)
    local prevRevision = self.revision
    local resolvedBefore = Lifecycle.ResolveRef(self, ref)
    local retiredID = resolvedBefore
        and resolvedBefore.status == Lifecycle.STATUS_LIVE
        and resolvedBefore.recordID or nil
    local result, reason = Lifecycle.Retire(self, ref, spec)
    if not result then return nil, reason end
    if self._spatialIndex and self._spatialIndex.builtRevision == prevRevision then
        if retiredID and self.records[retiredID] == nil then
            spatialRemove(self, retiredID)
            self._spatialIndex.builtRevision = self.revision
        else
            spatialReset(self)
        end
    end
    notifyMutation(self, "retire", retiredID)
    return result, reason
end

function Registry:GetTombstone(ref)
    local resolved, err = Lifecycle.ResolveRef(self, ref)
    if not resolved then return nil, err end
    if resolved.status == Lifecycle.STATUS_RETIRED and resolved.tombstone then
        return Util.clone(resolved.tombstone)
    end
    return nil, "tombstone_not_found"
end

function Registry:ListTombstones()
    local ids = {}
    for ref in pairs(self.tombstones or {}) do ids[#ids + 1] = ref end
    PC_Util.sort(ids, _sortAsc)
    local result = {}
    for index = 1, #ids do
        result[index] = Util.clone(self.tombstones[ids[index]])
    end
    return result
end

function Registry:GetLifecycleState(ref)
    return Lifecycle.GetLifecycleState(self, ref)
end

function Registry:ProjectIdentity(ref)
    return Lifecycle.ProjectIdentity(self, ref)
end

function Registry:Get(actorId)
    local actor = self.records[actorId]
    if not actor then return nil, "actor_not_found" end
    return Util.clone(actor)
end

-- Return a read-only internal view without cloning the entire actor graph.
-- Callers must treat the returned table as immutable.
function Registry:Peek(actorId)
    local actor = self.records[actorId]
    if not actor then return nil, "actor_not_found" end
    return actor
end

function Registry:SetMutationListener(fn)
    self._mutationListener = type(fn) == "function" and fn or nil
end

function Registry:GetRecordsMap()
    return self.records
end

function Registry:ForEachRaw(fn)
    if type(fn) ~= "function" then return end
    for actorId, actor in pairs(self.records) do
        fn(actorId, actor)
    end
end

-- Attach provider-neutral identity metadata without replacing the actor or
-- changing its opaque canonical ID. Adopters use this seam to publish aliases,
-- capabilities, and presence hints after they claim an actor.
function Registry:AttachIdentity(actorId, spec)
    actorId = tostring(actorId or "")
    local current = self.records[actorId]
    if not current then return nil, "actor_not_found" end
    spec = type(spec) == "table" and spec or {}

    local extensions = Util.clone(current.extensions or {})
    extensions[Identity.EXTENSION] = mergeIdentityMetadata(
        extensions[Identity.EXTENSION], spec
    )
    return self:Commit(actorId, { extensions = extensions }, current.revision)
end

function Registry:AttachExtension(actorId, extensionID, value)
    actorId = tostring(actorId or "")
    extensionID = Util.text(extensionID, nil)
    local current = self.records[actorId]
    if not current then return nil, "actor_not_found" end
    if not extensionID then return nil, "extension_id_required" end

    local extensions = Util.clone(current.extensions or {})
    extensions[extensionID] = Util.clone(value)
    return self:Commit(actorId, { extensions = extensions }, current.revision)
end

function Registry:List()
    local ids = {}
    for actorId in pairs(self.records) do ids[#ids + 1] = actorId end
    PC_Util.sort(ids, _sortAsc)
    local result = {}
    for index = 1, #ids do result[index] = Util.clone(self.records[ids[index]]) end
    return result
end

function Registry:HasActiveActor(actorId)
    if actorId == nil then return false end
    return self.records[tostring(actorId)] ~= nil
end

function Registry:GetExtension(actorId, extensionID)
    if actorId == nil then return nil, "actor_id_required" end
    extensionID = Util.text(extensionID, nil)
    if not extensionID then return nil, "extension_id_required" end
    local actor = self.records[tostring(actorId)]
    if not actor then return nil, "actor_not_found" end
    local ext = type(actor.extensions) == "table"
        and actor.extensions[extensionID] or nil
    if ext == nil then return nil end
    return Util.clone(ext)
end

function Registry:ListWithExtension(extensionID)
    extensionID = Util.text(extensionID, nil)
    if not extensionID then return {} end
    local ids = {}
    for actorId, actor in pairs(self.records) do
        if type(actor.extensions) == "table"
            and actor.extensions[extensionID] ~= nil
        then
            ids[#ids + 1] = actorId
        end
    end
    PC_Util.sort(ids, _sortAsc)
    local result = {}
    for index = 1, #ids do
        result[index] = Util.clone(self.records[ids[index]])
    end
    return result
end

function Registry:ListMaterialized()
    local ids = {}
    for actorId, actor in pairs(self.records) do
        if type(actor.providerLease) == "table"
            and actor.providerLease.state == "materialized"
        then
            ids[#ids + 1] = actorId
        end
    end
    PC_Util.sort(ids, _sortAsc)
    local result = {}
    for index = 1, #ids do
        result[index] = Util.clone(self.records[ids[index]])
    end
    return result
end

return Registry
