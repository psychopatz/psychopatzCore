-- Identity index metadata merging and archetype plan resolution for PsychopatzActorRegistry.
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local Identity = require "PsychopatzCore/Actors/PsychopatzActorIdentity"

return function(_, Internal)
    local function valuesEqual(left, right)
        if left == right then return true end
        if type(left) ~= type(right) or type(left) ~= "table" then return false end
        for k, v in pairs(left) do
            if not valuesEqual(v, right[k]) then return false end
        end
        for k, _ in pairs(right) do
            if left[k] == nil then return false end
        end
        return true
    end

    function Internal.identityMetadataChanged(current, nextActor, patch)
        if patch.identity ~= nil or patch.source ~= nil then return true end
        if patch.extensions ~= nil then
            local oldExt = type(current.extensions) == "table"
                and current.extensions[Identity.EXTENSION] or nil
            local newExt = type(nextActor.extensions) == "table"
                and nextActor.extensions[Identity.EXTENSION] or nil
            if not valuesEqual(oldExt, newExt) then return true end
        end
        return false
    end

    function Internal.rebuildIdentityIndex(registry)
        if not registry.identityResolver then
            registry.identityResolver = Identity.NewResolver()
        end
        return registry.identityResolver:Rebuild(registry.records)
    end

    function Internal.mergeIdentityMetadata(base, patch)
        base = type(base) == "table" and base or {}
        patch = type(patch) == "table" and patch or {}
        local output = Util.clone(base)
        local aliases = {}
        local aliasSeen = {}
        local capabilities = {}
        local capabilityCount = 0

        local function addAlias(value)
            if #aliases >= Identity.MAX_ALIASES then return end
            if type(value) == "table" then
                if #value > 0 then
                    for _, child in ipairs(value) do
                        addAlias(child)
                        if #aliases >= Identity.MAX_ALIASES then return end
                    end
                else
                    for child, enabled in pairs(value) do
                        if enabled == true then addAlias(child) end
                        if #aliases >= Identity.MAX_ALIASES then return end
                    end
                end
                return
            end
            value = Util.text(value, nil)
            if value and not aliasSeen[value] then
                aliasSeen[value] = true
                aliases[#aliases + 1] = value
            end
        end

        local function addCapability(key, enabled)
            if capabilityCount >= Identity.MAX_CAPABILITIES or enabled ~= true then return end
            key = Util.text(key, nil)
            if key and not capabilities[key] then
                capabilities[key] = true
                capabilityCount = capabilityCount + 1
            end
        end

        addAlias(base.aliases)
        addAlias(patch.aliases)
        for key, enabled in pairs(base.capabilities or {}) do addCapability(key, enabled) end
        for key, enabled in pairs(patch.capabilities or {}) do addCapability(key, enabled) end

        if #aliases > 0 then output.aliases = aliases end
        if capabilityCount > 0 then output.capabilities = capabilities end
        for _, key in ipairs({
            "canonicalActorID", "canonicalActorId", "providerID", "provider",
            "presenceState", "presenceMode", "bodyID", "bodyId", "project",
        }) do
            if patch[key] ~= nil then output[key] = Util.clone(patch[key]) end
        end
        output.schema = Identity.SCHEMA
        output.schemaVersion = Identity.SCHEMA_VERSION
        return output
    end

    function Internal.resolvedSpec(spec)
        local actors = PsychopatzCore and PsychopatzCore.Actors or nil
        local archetypes = actors and actors.Archetypes or nil
        local archetypeID = type(spec) == "table"
            and (spec.coreArchetypeID or spec.archetypeID) or nil
        if not archetypes or type(archetypes.ResolvePlan) ~= "function" or not archetypeID then
            return spec
        end

        local swExt = type(spec.extensions) == "table"
            and spec.extensions["PsychopatzCore.SurvivorWorld"] or nil
        local factionType = spec.factionType
            or (type(swExt) == "table" and swExt.factionType)
            or spec.factionArchetypeID
        local factionRole = spec.factionRole or (type(swExt) == "table" and swExt.role)
        local factionKitModifiers = spec.factionKitModifiers
        if factionKitModifiers == nil and factionType then
            local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
            local fp = sw and sw.FactionProfiles or nil
            if fp and type(fp.Get) == "function" then
                local prof = fp.Get(factionType)
                if type(prof) == "table" and type(prof.kitModifiers) == "table" then
                    factionKitModifiers = prof.kitModifiers
                end
            end
        end

        local plan = archetypes:ResolvePlan(archetypeID, {
            actorId = spec.actorId, identitySeed = spec.identitySeed, identity = spec.identity,
            isFemale = spec.isFemale, appearance = spec.appearance,
            factionType = factionType, factionRole = factionRole, factionKitModifiers = factionKitModifiers,
            traits = spec.traits, worldAgeHours = spec.worldAgeHours, worldContext = spec.worldContext,
            season = spec.season, equipmentSpawnMode = spec.equipmentSpawnMode,
            kitOverrides = spec.kitOverrides, startingItems = spec.startingItems,
            isPlayerOwned = spec.isPlayerOwned, recruited = spec.recruited, colonyOwned = spec.colonyOwned,
            ownerUsername = spec.ownerUsername, ownerCharacterUUID = spec.ownerCharacterUUID,
            uniqueDefinitionId = spec.uniqueDefinitionId, generation = spec.generation,
            skipWorldAge = spec.skipWorldAge, groupUsed = spec.groupUsed,
        })
        if not plan then return spec end

        local output = Util.clone(spec)
        output.archetypeID = plan.archetypeID
        local identity = type(output.identity) == "table" and output.identity or Util.clone(plan.identity)
        identity.archetypeID = plan.archetypeID
        identity.identitySeed = identity.identitySeed or plan.identity.identitySeed
        if not identity.gender then identity.gender = plan.identity.gender end
        if type(identity.survivor) ~= "table" then
            identity.survivor = Util.clone(plan.identity.survivor or {})
        end
        output.identity = identity
        if output.appearance == nil then output.appearance = plan.appearance end
        if output.starterItems == nil then output.starterItems = plan.starterItems end
        if output.weaponMode == nil and plan.weaponMode ~= nil then output.weaponMode = plan.weaponMode end
        return output
    end
end
