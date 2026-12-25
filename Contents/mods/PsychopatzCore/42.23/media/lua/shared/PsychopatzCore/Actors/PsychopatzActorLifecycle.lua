-- Canonical portable actor lifecycle state, compact tombstones, and bounded
-- identity projections across Core NPC/trader actors and player characters.

local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local Identity = require "PsychopatzCore/Actors/PsychopatzActorIdentity"
local PlayerIdentity = require "PsychopatzCore/Actors/PsychopatzPlayerIdentity"
local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"

local Lifecycle = {}
local Internal = {}

Lifecycle.STATUS_LIVE = "LIVE"
Lifecycle.STATUS_RETIRED = "RETIRED"
Lifecycle.STATUS_FORGOTTEN = "FORGOTTEN"

Lifecycle.TOMBSTONE_SCHEMA = "PsychopatzCore.ActorTombstone"
Lifecycle.TOMBSTONE_SCHEMA_VERSION = 1
Lifecycle.PROJECTION_SCHEMA = "PsychopatzCore.ActorIdentityProjection"
Lifecycle.PROJECTION_SCHEMA_VERSION = 1

Lifecycle.DEFAULT_GRACE_HOURS = 168
Lifecycle.MAX_LABEL_LENGTH = 64
Lifecycle.MAX_OWNER_LENGTH = 48
Lifecycle.MAX_ROLE_LENGTH = 32
Lifecycle.MAX_TOMBSTONE_ALIASES = 4
Lifecycle.MAX_REF_LENGTH = 192
Lifecycle.FLAG_PLAYER_CHARACTER = 1

Lifecycle.VALID_KINDS = {
    npc = true,
    trader = true,
    player = true,
    actor = true,
}

Lifecycle.VALID_RETIRE_REASONS = {
    death = true,
    departed = true,
    player_death = true,
    retired = true,
    missing_permanent = true,
    other = true,
}

Lifecycle.VALID_HARD_DELETE_REASONS = {
    rollback = true,
    uncommitted_creation = true,
    superseded_migration = true,
    test_cleanup = true,
}

Lifecycle.FORBIDDEN_TOMBSTONE_FIELDS = {
    personalInventory = true,
    inventory = true,
    appearance = true,
    persona = true,
    knowledge = true,
    social = true,
    memories = true,
    relationships = true,
    world = true,
    providerLease = true,
    tasks = true,
    needs = true,
    body = true,
    transcript = true,
    stock = true,
    budget = true,
    quotes = true,
    extensions = true,
}

local function finiteNumber(value, fallback)
    local num = tonumber(value)
    if num == nil or num ~= num or num == math.huge or num == -math.huge then return fallback end
    return num
end

local function worldNow(spec)
    if type(spec) == "table" then
        local explicit = finiteNumber(spec.retiredAt or spec.now, nil)
        if explicit ~= nil then return math.max(0, explicit) end
    end
    if type(getGameTime) == "function" then
        local gameTime = getGameTime()
        if gameTime and type(gameTime.getWorldAgeHours) == "function" then
            local hours = finiteNumber(gameTime:getWorldAgeHours(), nil)
            if hours ~= nil then return math.max(0, hours) end
        end
    end
    return 0
end

function Lifecycle.RequireServerAuthority(spec)
    if RuntimeRole and type(RuntimeRole.AllowsServerCode) == "function"
        and not RuntimeRole.AllowsServerCode()
    then
        return false, "server_authority_required"
    end
    if type(spec) == "table" and spec.authority ~= nil
        and spec.authority ~= "server"
    then
        return false, "server_authority_required"
    end
    return true
end

local function safeText(value, limit)
    local text = Util.text(value, nil)
    if not text or string.find(text, "[%c]") then return nil end
    if limit and #text > limit then text = string.sub(text, 1, limit) end
    return text
end

function Lifecycle.NormalizeRef(ref)
    if type(ref) == "string" then
        return safeText(ref, Lifecycle.MAX_REF_LENGTH)
    end
    if type(ref) ~= "table" then return nil end

    local directTarget = safeText(ref.targetKey, Lifecycle.MAX_REF_LENGTH)
    if directTarget then return directTarget end

    local idRef = Identity.ReferenceValue(ref)
    if idRef then return safeText(idRef, Lifecycle.MAX_REF_LENGTH) end

    local uuid = PlayerIdentity.NormalizeUUID(ref.characterUUID or ref.uuid)
    if uuid and ref.accountKey then
        return safeText(
            "player:" .. tostring(ref.accountKey) .. ":" .. uuid,
            Lifecycle.MAX_REF_LENGTH
        )
    end

    local modData = nil
    if type(ref.getModData) == "function" then
        modData = ref:getModData()
    elseif type(ref.modData) == "table" then
        modData = ref.modData
    end
    if type(modData) == "table" then
        local storedUUID = PlayerIdentity.NormalizeUUID(
            modData[PlayerIdentity.MODDATA_CORE_UUID]
                or modData[PlayerIdentity.MODDATA_PNC_UUID]
        )
        if storedUUID then
            local accountKey = modData[PlayerIdentity.MODDATA_CORE_ACCOUNT]
                or PlayerIdentity.GetAccountKey(ref)
            return safeText(
                "player:" .. tostring(accountKey) .. ":" .. storedUUID,
                Lifecycle.MAX_REF_LENGTH
            )
        end
    end

    return nil
end

function Lifecycle.ParsePlayerRef(ref)
    local norm = Lifecycle.NormalizeRef(ref)
    if not norm then return nil end
    local parsed = PlayerIdentity.Parse(norm)
    if parsed and parsed.isCanonical == true and parsed.kind == "player" then
        return parsed
    end
    return nil
end

function Lifecycle.IsPlayerRef(ref)
    return Lifecycle.ParsePlayerRef(ref) ~= nil
end

local function inferKindFromActor(actor, explicitKind)
    if explicitKind and Lifecycle.VALID_KINDS[explicitKind] then
        return explicitKind
    end
    local lease = type(actor) == "table" and actor.providerLease or nil
    local provider = type(lease) == "table" and lease.provider or nil
    if provider == "DTAbstract" or provider == "DTLive" then
        return "trader"
    end
    local ownerMod = type(actor) == "table" and actor.ownerMod or nil
    if ownerMod == "DynamicTrading" or ownerMod == "DTCommon"
        or ownerMod == "DTAbstract" or ownerMod == "DTLive"
    then
        return "trader"
    end
    return "npc"
end

local function inferKindFromRef(norm, explicitKind)
    if explicitKind and Lifecycle.VALID_KINDS[explicitKind] then
        return explicitKind
    end
    if Lifecycle.IsPlayerRef(norm) then return "player" end
    if string.sub(norm, 1, 7) == "trader:" then return "trader" end
    if string.sub(norm, 1, 4) == "npc:" then return "npc" end
    return "actor"
end

local function stripSocialPrefix(norm)
    if string.sub(norm, 1, 4) == "npc:" then
        return string.sub(norm, 5)
    end
    if string.sub(norm, 1, 6) == "actor:" then
        return string.sub(norm, 7)
    end
    return nil
end

local function markProjectionDirty(reason)
    local core = PsychopatzCore
    local sync = core and core.ActorProjectionSync or nil
    if sync and type(sync.MarkDirty) == "function" then
        sync.MarkDirty(reason)
    end
end

Internal.safeText = safeText
Internal.finiteNumber = finiteNumber
Internal.inferKindFromActor = inferKindFromActor
Internal.inferKindFromRef = inferKindFromRef
Internal.stripSocialPrefix = stripSocialPrefix

do local _m = require "PsychopatzCore/Actors/PsychopatzActorLifecycle_Tombstone"; _m(Lifecycle, Internal) end
do local _m = require "PsychopatzCore/Actors/PsychopatzActorLifecycle_Resolution"; _m(Lifecycle, Internal) end

local collectCompactAliases = Internal.collectCompactAliases
local rebuildLiveAndTombstoneIndexes = Internal.rebuildLiveAndTombstoneIndexes

function Lifecycle.Retire(registry, ref, spec)
    local allowed, authErr = Lifecycle.RequireServerAuthority(spec)
    if not allowed then return nil, authErr end
    if type(registry) ~= "table" then return nil, "actor_registry_required" end
    spec = type(spec) == "table" and spec or {}

    local resolved, resolveErr = Lifecycle.ResolveRef(registry, ref)
    if not resolved then return nil, resolveErr end

    if resolved.status == Lifecycle.STATUS_RETIRED then
        if spec.allowAlreadyRetired == true and resolved.tombstone then
            return Util.clone(resolved.tombstone), "already_retired"
        end
        return nil, "already_retired"
    end

    local retiredAt = worldNow(spec)
    local graceHours = math.max(0,
        finiteNumber(spec.graceHours, Lifecycle.DEFAULT_GRACE_HOURS))

    -- Case A: live Core actor record
    if resolved.status == Lifecycle.STATUS_LIVE and resolved.recordID then
        local actor = registry.records[resolved.recordID]
        if not actor then return nil, "actor_not_found" end

        local currentLifecycleRev = math.max(1,
            Util.integer(actor.lifecycleRevision, 1))
        if spec.expectedLifecycleRevision ~= nil
            and Util.integer(spec.expectedLifecycleRevision, -1)
                ~= currentLifecycleRev
        then
            return nil, "lifecycle_revision_conflict"
        end

        local expectedActorRev = spec.expectedActorRevision or spec.expectedRevision
        if expectedActorRev ~= nil
            and Util.integer(expectedActorRev, -1)
                ~= Util.integer(actor.revision, -1)
        then
            return nil, "revision_conflict"
        end

        if spec.requireReleasedLease == true
            and type(actor.providerLease) == "table"
            and actor.providerLease.state == "materialized"
        then
            return nil, "body_lease_active"
        end

        local canonicalRef = resolved.canonicalRef
        if registry.tombstones[canonicalRef] then
            if spec.allowAlreadyRetired == true then
                return Util.clone(registry.tombstones[canonicalRef]),
                    "already_retired"
            end
            return nil, "already_retired"
        end

        local label = spec.label or spec.displayName
            or (actor.identity and actor.identity.displayName)
        local kind = inferKindFromActor(actor, spec.kind)
        local owner = spec.owner or actor.ownerMod
        local nextLifecycleRev = currentLifecycleRev + 1
        local aliases = collectCompactAliases(actor, canonicalRef, spec.aliases)

        local ts, tsErr = Lifecycle.BuildTombstone({
            ref = canonicalRef,
            kind = kind,
            label = label,
            owner = owner,
            retiredAt = retiredAt,
            reason = spec.reason or "death",
            rev = nextLifecycleRev,
            graceHours = graceHours,
            graceUntil = spec.graceUntil,
            minPurgeAt = spec.minPurgeAt,
            role = spec.role,
            aliases = aliases,
            flags = spec.flags,
        })
        if not ts then return nil, tsErr end

        registry.records[resolved.recordID] = nil
        registry.tombstones = registry.tombstones or {}
        registry.tombstones[canonicalRef] = ts

        local indexed, indexErr = rebuildLiveAndTombstoneIndexes(registry)
        if not indexed then
            registry.records[resolved.recordID] = actor
            registry.tombstones[canonicalRef] = nil
            rebuildLiveAndTombstoneIndexes(registry)
            return nil, indexErr
        end

        registry.revision = (tonumber(registry.revision) or 0) + 1
        registry.lifecycleRevision =
            (tonumber(registry.lifecycleRevision) or 0) + 1
        markProjectionDirty("actor_retired")
        return Util.clone(ts)
    end

    -- Case B: persistent player-character ref
    local parsedPlayer = Lifecycle.ParsePlayerRef(resolved.canonicalRef)
    if parsedPlayer then
        local issued, issueErr = PlayerIdentity.ResolveIssuedIdentity(
            parsedPlayer.characterUUID,
            parsedPlayer.accountKey,
            { includeRetired = true }
        )
        if not issued then
            if spec.adoptUnissued == true then
                local adopted, adoptErr = PlayerIdentity.RegisterIssuedIdentity(
                    parsedPlayer.characterUUID,
                    parsedPlayer.accountKey,
                    { source = spec.source or "lifecycle_adopted" }
                )
                if not adopted then return nil, adoptErr end
                issued = adopted
            else
                return nil, "player_identity_not_issued"
            end
        end

        local currentLifecycleRev = math.max(1,
            Util.integer(issued.lifecycleRevision, 1))
        if spec.expectedLifecycleRevision ~= nil
            and Util.integer(spec.expectedLifecycleRevision, -1)
                ~= currentLifecycleRev
        then
            return nil, "lifecycle_revision_conflict"
        end

        local nextLifecycleRev = currentLifecycleRev + 1
        local reason = safeText(spec.reason, 32) or "player_death"
        local label = safeText(
            spec.label or spec.displayName or issued.displayName,
            Lifecycle.MAX_LABEL_LENGTH
        )

        local ts, tsErr = Lifecycle.BuildTombstone({
            ref = resolved.canonicalRef,
            kind = "player",
            label = label,
            owner = spec.owner or "PsychopatzCore",
            retiredAt = retiredAt,
            reason = reason,
            rev = nextLifecycleRev,
            graceHours = graceHours,
            graceUntil = spec.graceUntil,
            minPurgeAt = spec.minPurgeAt,
            role = spec.role or "player",
            aliases = spec.aliases,
            flags = spec.flags or Lifecycle.FLAG_PLAYER_CHARACTER,
        })
        if not ts then return nil, tsErr end

        local retiredRecord, retireErr = PlayerIdentity.RetireIssuedIdentity(
            parsedPlayer.characterUUID,
            parsedPlayer.accountKey,
            {
                authority = "server",
                retiredAt = retiredAt,
                reason = reason,
                lifecycleRevision = nextLifecycleRev,
                displayName = label,
            }
        )
        if not retiredRecord then return nil, retireErr end

        registry.tombstones = registry.tombstones or {}
        registry.tombstones[resolved.canonicalRef] = ts
        local aliases, ambiguous =
            Lifecycle.RebuildTombstoneIndex(registry.tombstones)
        registry.tombstoneAliases = aliases
        registry.tombstoneAmbiguousAliases = ambiguous
        registry.revision = (tonumber(registry.revision) or 0) + 1
        registry.lifecycleRevision =
            (tonumber(registry.lifecycleRevision) or 0) + 1
        markProjectionDirty("player_retired")
        return Util.clone(ts)
    end

    return nil, "actor_not_found"
end

function Lifecycle.PurgeTombstone(registry, ref, spec)
    local allowed, authErr = Lifecycle.RequireServerAuthority(spec)
    if not allowed then return nil, authErr end
    if type(registry) ~= "table" then return nil, "actor_registry_required" end
    spec = type(spec) == "table" and spec or {}

    local resolved, resolveErr = Lifecycle.ResolveRef(registry, ref)
    if not resolved then return nil, resolveErr end
    if resolved.status ~= Lifecycle.STATUS_RETIRED or not resolved.tombstone then
        return nil, "tombstone_not_found"
    end

    local ts = resolved.tombstone
    if spec.expectedLifecycleRevision ~= nil
        and Util.integer(spec.expectedLifecycleRevision, -1)
            ~= Util.integer(ts.rev, -1)
    then
        return nil, "lifecycle_revision_conflict"
    end

    if ts.kind == "player" then
        local parsedPlayer = Lifecycle.ParsePlayerRef(ts.ref)
        if parsedPlayer then
            local issued = PlayerIdentity.ResolveIssuedIdentity(
                parsedPlayer.characterUUID,
                parsedPlayer.accountKey,
                { includeRetired = true }
            )
            if issued then
                local purged, purgeErr = PlayerIdentity.PurgeRetiredIdentity(
                    parsedPlayer.characterUUID,
                    parsedPlayer.accountKey,
                    { authority = "server" }
                )
                if not purged then return nil, purgeErr end
            end
        end
    end

    local snapshot = Util.clone(ts)
    registry.tombstones[ts.ref] = nil
    local aliases, ambiguous =
        Lifecycle.RebuildTombstoneIndex(registry.tombstones)
    registry.tombstoneAliases = aliases
    registry.tombstoneAmbiguousAliases = ambiguous
    registry.revision = (tonumber(registry.revision) or 0) + 1
    registry.lifecycleRevision =
        (tonumber(registry.lifecycleRevision) or 0) + 1
    markProjectionDirty("tombstone_purged")
    return true, snapshot
end

return Lifecycle
