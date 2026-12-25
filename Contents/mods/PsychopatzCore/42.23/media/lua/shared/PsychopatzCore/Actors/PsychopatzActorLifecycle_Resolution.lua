-- Lifecycle reference resolution, state lookup, identity projection, and index rebuild.
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local Identity = require "PsychopatzCore/Actors/PsychopatzActorIdentity"
local PlayerIdentity = require "PsychopatzCore/Actors/PsychopatzPlayerIdentity"

return function(Lifecycle, Internal)
    local safeText = Internal.safeText
    local inferKindFromActor = Internal.inferKindFromActor
    local inferKindFromRef = Internal.inferKindFromRef
    local stripSocialPrefix = Internal.stripSocialPrefix

    local function resolveCandidate(registry, candidate)
        if not candidate then return nil end
        if registry.records then
            local direct = registry.records[candidate]
            if direct then
                local desc = Identity.DescribeActor(direct)
                return {
                    status = Lifecycle.STATUS_LIVE,
                    kind = inferKindFromActor(direct),
                    canonicalRef = (desc and desc.canonicalActorID) or direct.actorId or candidate,
                    recordID = candidate,
                    actor = direct,
                }
            end
            if registry.identityResolver then
                local resolved, resolveErr = registry.identityResolver:Resolve(candidate)
                if resolved and resolved.recordID then
                    local actor = registry.records[resolved.recordID]
                    if actor then
                        return {
                            status = Lifecycle.STATUS_LIVE,
                            kind = inferKindFromActor(actor),
                            canonicalRef = resolved.canonicalActorID or actor.actorId,
                            recordID = resolved.recordID,
                            actor = actor,
                        }
                    end
                elseif resolveErr == "actor_reference_ambiguous" then
                    return nil, "actor_reference_ambiguous"
                end
            end
        end

        if registry.tombstones then
            local ts = registry.tombstones[candidate]
            if ts then
                return {
                    status = Lifecycle.STATUS_RETIRED,
                    kind = ts.kind or inferKindFromRef(ts.ref),
                    canonicalRef = ts.ref,
                    tombstone = ts,
                }
            end
            if registry.tombstoneAmbiguousAliases and registry.tombstoneAmbiguousAliases[candidate] then
                return nil, "actor_reference_ambiguous"
            end
            local aliased = registry.tombstoneAliases and registry.tombstoneAliases[candidate]
            if aliased and registry.tombstones[aliased] then
                local tsAlias = registry.tombstones[aliased]
                return {
                    status = Lifecycle.STATUS_RETIRED,
                    kind = tsAlias.kind or inferKindFromRef(tsAlias.ref),
                    canonicalRef = tsAlias.ref,
                    tombstone = tsAlias,
                }
            end
        end
        return nil
    end

    function Lifecycle.ResolveRef(registry, ref)
        local norm = Lifecycle.NormalizeRef(ref)
        if not norm then return nil, "actor_reference_required" end
        registry = type(registry) == "table" and registry or {}

        local direct, directErr = resolveCandidate(registry, norm)
        if direct then return direct end
        if directErr then return nil, directErr end

        local bare = stripSocialPrefix(norm)
        if bare then
            local bareResolved, bareErr = resolveCandidate(registry, bare)
            if bareResolved then return bareResolved end
            if bareErr then return nil, bareErr end
        end

        local parsedPlayer = Lifecycle.ParsePlayerRef(norm)
        if parsedPlayer then
            local issued = PlayerIdentity.ResolveIssuedIdentity(
                parsedPlayer.characterUUID, parsedPlayer.accountKey, { includeRetired = true }
            )
            if issued then
                if issued.lifecycleStatus == Lifecycle.STATUS_RETIRED then
                    return {
                        status = Lifecycle.STATUS_RETIRED,
                        kind = "player",
                        canonicalRef = norm,
                        playerRecord = issued,
                        tombstone = registry.tombstones and registry.tombstones[norm] or nil,
                    }
                end
                return {
                    status = Lifecycle.STATUS_LIVE,
                    kind = "player",
                    canonicalRef = norm,
                    playerRecord = issued,
                }
            end
        end

        return {
            status = Lifecycle.STATUS_FORGOTTEN,
            kind = inferKindFromRef(norm),
            canonicalRef = norm,
        }
    end

    function Lifecycle.GetLifecycleState(registry, ref)
        local resolved, err = Lifecycle.ResolveRef(registry, ref)
        if not resolved then return nil, 0, err end

        if resolved.status == Lifecycle.STATUS_LIVE then
            local rev = 1
            if resolved.actor then
                rev = math.max(1, Util.integer(resolved.actor.lifecycleRevision, 1))
            elseif resolved.playerRecord then
                rev = math.max(1, Util.integer(resolved.playerRecord.lifecycleRevision, 1))
            end
            return Lifecycle.STATUS_LIVE, rev, resolved
        end

        if resolved.status == Lifecycle.STATUS_RETIRED then
            local rev = 2
            if resolved.tombstone then
                rev = math.max(1, Util.integer(resolved.tombstone.rev, 2))
            elseif resolved.playerRecord then
                rev = math.max(1, Util.integer(resolved.playerRecord.lifecycleRevision, 2))
            end
            return Lifecycle.STATUS_RETIRED, rev, resolved
        end

        local regRev = math.max(0, Util.integer(type(registry) == "table" and registry.lifecycleRevision, 0))
        return Lifecycle.STATUS_FORGOTTEN, regRev, resolved
    end

    function Lifecycle.ProjectIdentity(registry, ref)
        local status, rev, resolved = Lifecycle.GetLifecycleState(registry, ref)
        if not status then return nil, resolved end

        local out = {
            schema = Lifecycle.PROJECTION_SCHEMA,
            schemaVersion = Lifecycle.PROJECTION_SCHEMA_VERSION,
            ref = resolved.canonicalRef,
            status = status,
            kind = resolved.kind,
            lifecycleRevision = rev,
            hasTombstone = resolved.tombstone ~= nil,
        }

        if status == Lifecycle.STATUS_LIVE then
            if resolved.actor then
                local identity = resolved.actor.identity
                out.displayName = safeText(identity and identity.displayName, Lifecycle.MAX_LABEL_LENGTH)
                out.owner = safeText(resolved.actor.ownerMod, Lifecycle.MAX_OWNER_LENGTH)
            elseif resolved.playerRecord then
                out.displayName = safeText(resolved.playerRecord.displayName, Lifecycle.MAX_LABEL_LENGTH)
                out.owner = "PsychopatzCore"
                out.role = "player"
            end
        elseif status == Lifecycle.STATUS_RETIRED then
            local ts = resolved.tombstone
            local prec = resolved.playerRecord
            out.displayName = safeText((ts and ts.label) or (prec and prec.displayName), Lifecycle.MAX_LABEL_LENGTH)
            out.role = ts and ts.role or (resolved.kind == "player" and "player" or nil)
            out.owner = (ts and (ts.owner or "PsychopatzCore")) or (prec and "PsychopatzCore")
            out.retiredAt = (ts and ts.retiredAt) or (prec and prec.retiredAt)
            out.reason = (ts and ts.reason) or (prec and prec.reason)
        end
        return out
    end

    function Internal.rebuildLiveAndTombstoneIndexes(registry)
        if registry.identityResolver then
            local ok, reason = registry.identityResolver:Rebuild(registry.records)
            if not ok then return false, reason end
        end
        local aliases, ambiguous = Lifecycle.RebuildTombstoneIndex(registry.tombstones)
        registry.tombstoneAliases = aliases
        registry.tombstoneAmbiguousAliases = ambiguous
        return true
    end
end
