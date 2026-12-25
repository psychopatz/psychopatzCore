-- Provider lease transitions and registry Save/Load persistence for PsychopatzActorRegistry.
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local Persistence = require "PsychopatzCore/Actors/PsychopatzActorPersistence"
local Provider = require "PsychopatzCore/Actors/PsychopatzActorProvider"
local Identity = require "PsychopatzCore/Actors/PsychopatzActorIdentity"
local Lifecycle = require "PsychopatzCore/Actors/PsychopatzActorLifecycle"

return function(Registry, Internal)
    local markProjectionDirty = Internal.markProjectionDirty
    local notifyMutation = Internal.notifyMutation
    local rebuildIdentityIndex = Internal.rebuildIdentityIndex
    local spatialReset = Internal.spatialReset

    local function commitProvider(registry, actorId, operation, spec)
        local current = registry.records[actorId]
        if not current then return nil, "actor_not_found" end
        if operation == "Materialize" and type(spec) == "table" and spec.bodyID ~= nil then
            local bodyID = tostring(spec.bodyID)
            for otherID, other in pairs(registry.records) do
                local lease = other and other.providerLease or nil
                if tostring(otherID) ~= tostring(actorId)
                    and lease and lease.state == "materialized"
                    and tostring(lease.bodyID or "") == bodyID
                then
                    return nil, "body_lease_claimed"
                end
            end
        end
        local updated, reason = Provider[operation](Util.clone(current), spec)
        if not updated then return nil, reason end
        return registry:Commit(actorId, {
            providerLease = updated.providerLease,
        }, current.revision)
    end

    function Registry:AcquireProvider(actorId, spec)
        return commitProvider(self, actorId, "Acquire", spec)
    end

    function Registry:MaterializeProvider(actorId, spec)
        return commitProvider(self, actorId, "Materialize", spec)
    end

    function Registry:DematerializeProvider(actorId, spec)
        return commitProvider(self, actorId, "Dematerialize", spec)
    end

    function Registry:ReleaseProvider(actorId, spec)
        return commitProvider(self, actorId, "Release", spec)
    end

    function Registry:SwitchProvider(actorId, spec)
        return commitProvider(self, actorId, "Switch", spec)
    end

    function Registry:Save()
        return Persistence.SerializeRegistry(self:List(), self.revision, {
            lifecycleRevision = self.lifecycleRevision,
            tombstones = self.tombstones,
            gcMeta = self.gcMeta,
        })
    end

    function Registry:Load(serialized)
        local actors, revision, lifecycleState = Persistence.DecodeRegistry(serialized)
        if not actors then return nil, revision end
        local replacement = {}
        for index = 1, #actors do
            local actor = actors[index]
            if replacement[actor.actorId] then return nil, "duplicate_actor_id" end
            actor.lifecycleRevision = math.max(1, math.floor(tonumber(actor.lifecycleRevision) or 1))
            replacement[actor.actorId] = actor
        end

        local nextTombstones = Util.clone(
            (type(lifecycleState) == "table" and lifecycleState.tombstones) or {}
        )
        for _, actor in pairs(replacement) do
            local desc = Identity.DescribeActor(actor)
            local canonicalID = desc and desc.canonicalActorID or actor.actorId
            if nextTombstones[actor.actorId] or nextTombstones[canonicalID] then
                return nil, "live_retired_actor_conflict"
            end
        end
        local nextAliases, nextAmbiguous = Lifecycle.RebuildTombstoneIndex(nextTombstones)

        local previousRecords = self.records
        local previousResolver = self.identityResolver
        local previousTombstones = self.tombstones
        local previousAliases = self.tombstoneAliases
        local previousAmbiguous = self.tombstoneAmbiguousAliases
        local previousLifecycleRev = self.lifecycleRevision
        local previousGCMeta = self.gcMeta

        self.records = replacement
        self.tombstones = nextTombstones
        self.tombstoneAliases = nextAliases
        self.tombstoneAmbiguousAliases = nextAmbiguous
        self.identityResolver = Identity.NewResolver()
        local indexed, indexReason = rebuildIdentityIndex(self)
        if not indexed then
            self.records = previousRecords
            self.tombstones = previousTombstones
            self.tombstoneAliases = previousAliases
            self.tombstoneAmbiguousAliases = previousAmbiguous
            self.identityResolver = previousResolver
            self.lifecycleRevision = previousLifecycleRev
            self.gcMeta = previousGCMeta
            return nil, indexReason
        end
        self.revision = revision
        self.lifecycleRevision = math.max(0,
            math.floor(tonumber(type(lifecycleState) == "table"
                and lifecycleState.lifecycleRevision) or 0))
        self.gcMeta = Util.clone(
            (type(lifecycleState) == "table" and lifecycleState.gcMeta)
                or { generation = 0, lastSweepAt = 0 }
        )
        spatialReset(self)
        markProjectionDirty("actors_loaded")
        notifyMutation(self, "load")
        return true
    end
end
