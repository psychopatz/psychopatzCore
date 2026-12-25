-- Actor registration, creation, ensure, and transactional commit for PsychopatzActorRegistry.
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local Factory = require "PsychopatzCore/Actors/PsychopatzActorFactory"
local ActorInventory = require "PsychopatzCore/Actors/PsychopatzActorInventory"
local Social = require "PsychopatzCore/Actors/PsychopatzSocial"
local World = require "PsychopatzCore/Actors/PsychopatzActorWorld"
local Provider = require "PsychopatzCore/Actors/PsychopatzActorProvider"
local Persona = require "PsychopatzCore/Actors/PsychopatzActorPersona"
local Knowledge = require "PsychopatzCore/Actors/PsychopatzActorKnowledge"
local Identity = require "PsychopatzCore/Actors/PsychopatzActorIdentity"

return function(Registry, Internal)
    local markProjectionDirty = Internal.markProjectionDirty
    local notifyMutation = Internal.notifyMutation
    local rebuildIdentityIndex = Internal.rebuildIdentityIndex
    local identityMetadataChanged = Internal.identityMetadataChanged
    local resolvedSpec = Internal.resolvedSpec
    local spatialUpsert = Internal.spatialUpsert

    function Registry:Register(actor)
        local valid, reason = Factory.ValidateActor(actor)
        if not valid then return nil, reason end
        if actor.personalInventory then
            valid, reason = ActorInventory.ValidatePayload(actor.personalInventory)
            if not valid then return nil, reason end
        end
        local copy = Util.clone(actor)
        copy.social, reason = Social.NewState(copy.social)
        if not copy.social then return nil, reason end
        valid, reason = Social.Validate(copy.social)
        if not valid then return nil, reason end
        copy.world, reason = World.NewState(copy.world, copy.actorId)
        if not copy.world then return nil, reason end
        valid, reason = World.Validate(copy.world)
        if not valid then return nil, reason end
        copy.providerLease, reason = Provider.Normalize(copy.providerLease, copy.actorId)
        if not copy.providerLease then return nil, reason end
        valid, reason = Provider.Validate(copy.providerLease, copy.actorId)
        if not valid then return nil, reason end
        copy.persona, reason = Persona.NewState(copy.persona)
        if not copy.persona then return nil, reason end
        copy.knowledge, reason = Knowledge.NewState(copy.knowledge)
        if not copy.knowledge then return nil, reason end
        if self.records[actor.actorId] then return nil, "duplicate_actor_id" end
        if (self.tombstones and self.tombstones[actor.actorId])
            or (self.tombstoneAliases and self.tombstoneAliases[actor.actorId])
        then
            return nil, "actor_retired"
        end
        local desc = Identity.DescribeActor(copy)
        if desc and self.tombstones and self.tombstones[desc.canonicalActorID] then
            return nil, "actor_retired"
        end
        copy.lifecycleRevision = math.max(1, math.floor(tonumber(copy.lifecycleRevision) or 1))
        local prevRevision = self.revision
        self.records[actor.actorId] = copy
        local indexed, indexReason
        if self.identityResolver and type(self.identityResolver.Add) == "function" then
            indexed, indexReason = self.identityResolver:Add(actor.actorId, copy, desc)
        else
            indexed, indexReason = rebuildIdentityIndex(self)
        end
        if not indexed then
            self.records[actor.actorId] = nil
            if not (self.identityResolver and type(self.identityResolver.Add) == "function") then
                rebuildIdentityIndex(self)
            end
            return nil, indexReason
        end
        self.revision = self.revision + 1
        if self._spatialIndex and self._spatialIndex.builtRevision == prevRevision then
            spatialUpsert(self, copy)
            self._spatialIndex.builtRevision = self.revision
        end
        markProjectionDirty("actor_registered")
        notifyMutation(self, "create", actor.actorId)
        return Util.clone(self.records[actor.actorId])
    end

    function Registry:Create(spec)
        local normalizedSpec = resolvedSpec(spec)
        local actor, reason = Factory.Generate(normalizedSpec)
        if not actor then return nil, reason end
        local inventory
        inventory, reason = ActorInventory.CreateForActor(actor.actorId,
            actor.identity.identitySeed, {
                starterVersion = normalizedSpec.starterVersion,
                starterItems = normalizedSpec.starterItems,
            })
        if not inventory then return nil, reason end
        local payload
        payload, reason = ActorInventory.ToSmallestPayload(inventory)
        if not payload then return nil, reason end
        actor.personalInventory = payload
        actor.providerLease = Util.clone(normalizedSpec.providerLease)
        return self:Register(actor)
    end

    function Registry:Ensure(spec)
        if type(spec) ~= "table" then return nil, "spec_required" end
        local actorID = Util.text(spec.actorId or spec.actorID, nil)
        if not actorID then return nil, "actor_id_required" end
        if (self.tombstones and self.tombstones[actorID])
            or (self.tombstoneAliases and self.tombstoneAliases[actorID])
        then
            return nil, "actor_retired"
        end
        local existing = self.records[actorID]
        if existing then return Util.clone(existing), "existing_actor" end
        local createSpec = Util.clone(spec)
        createSpec.actorId = actorID
        return self:Create(createSpec)
    end

    function Registry:Commit(actorId, patch, expectedRevision, options)
        local current = self.records[actorId]
        if not current then return nil, "actor_not_found" end
        if expectedRevision ~= nil and tonumber(expectedRevision) ~= current.revision then
            return nil, "revision_conflict"
        end
        if type(patch) ~= "table" then return nil, "patch_required" end

        local nextActor = {}
        for key, value in pairs(current) do nextActor[key] = value end
        if patch.identity ~= nil then nextActor.identity = Util.clone(patch.identity) end
        if patch.appearance ~= nil then nextActor.appearance = Util.clone(patch.appearance) end
        if patch.persona ~= nil then nextActor.persona = Util.clone(patch.persona) end
        if patch.knowledge ~= nil then nextActor.knowledge = Util.clone(patch.knowledge) end
        if patch.extensions ~= nil then nextActor.extensions = Util.clone(patch.extensions) end
        if patch.social ~= nil then nextActor.social = Util.clone(patch.social) end
        if patch.world ~= nil then nextActor.world = Util.clone(patch.world) end
        if patch.providerLease ~= nil then nextActor.providerLease = Util.clone(patch.providerLease) end
        if patch.personalInventory ~= nil then
            local inventoryValid, inventoryReason = ActorInventory.ValidatePayload(patch.personalInventory)
            if not inventoryValid then return nil, inventoryReason end
            nextActor.personalInventory = Util.clone(patch.personalInventory)
        end
        nextActor.revision = current.revision + 1
        nextActor.lifecycleRevision = math.max(1, math.floor(tonumber(current.lifecycleRevision) or 1))
        local valid, reason
        if patch.social ~= nil or nextActor.social == nil then
            nextActor.social, reason = Social.NewState(nextActor.social)
            if not nextActor.social then return nil, reason end
            valid, reason = Social.Validate(nextActor.social)
            if not valid then return nil, reason end
        end
        if patch.world ~= nil or nextActor.world == nil then
            nextActor.world, reason = World.NewState(nextActor.world, actorId)
            if not nextActor.world then return nil, reason end
            valid, reason = World.Validate(nextActor.world)
            if not valid then return nil, reason end
        end
        if patch.providerLease ~= nil or nextActor.providerLease == nil then
            nextActor.providerLease, reason = Provider.Normalize(nextActor.providerLease, actorId)
            if not nextActor.providerLease then return nil, reason end
            valid, reason = Provider.Validate(nextActor.providerLease, actorId)
            if not valid then return nil, reason end
        end
        if patch.persona ~= nil or nextActor.persona == nil then
            nextActor.persona, reason = Persona.NewState(nextActor.persona)
            if not nextActor.persona then return nil, reason end
        end
        if patch.knowledge ~= nil or nextActor.knowledge == nil then
            nextActor.knowledge, reason = Knowledge.NewState(nextActor.knowledge)
            if not nextActor.knowledge then return nil, reason end
        end
        if type(Factory.ValidateActorPatch) == "function" then
            valid, reason = Factory.ValidateActorPatch(nextActor, patch)
        else
            valid, reason = Factory.ValidateActor(nextActor)
        end
        if not valid then return nil, reason end

        local prevRevision = self.revision
        self.records[actorId] = nextActor
        local needIdentityRebuild = identityMetadataChanged(current, nextActor, patch)
            or not self.identityResolver
            or type(self.identityResolver.records) ~= "table"
        if needIdentityRebuild then
            local indexed, indexReason = rebuildIdentityIndex(self)
            if not indexed then
                self.records[actorId] = current
                rebuildIdentityIndex(self)
                return nil, indexReason
            end
        else
            self.identityResolver.records[actorId] = nextActor
        end
        self.revision = self.revision + 1
        if self._spatialIndex and self._spatialIndex.builtRevision == prevRevision then
            spatialUpsert(self, nextActor)
            self._spatialIndex.builtRevision = self.revision
        end
        markProjectionDirty("actor_committed")
        notifyMutation(self, "commit", actorId, patch)
        if type(options) == "table" and options.returnClone == false then
            return { actorId = actorId, revision = nextActor.revision }
        end
        return Util.clone(nextActor)
    end
end
