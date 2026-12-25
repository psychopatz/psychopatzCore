-- Compact tombstone validation, construction, and alias index rebuilding.
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local Identity = require "PsychopatzCore/Actors/PsychopatzActorIdentity"

return function(Lifecycle, Internal)
    local safeText = Internal.safeText
    local finiteNumber = Internal.finiteNumber
    local inferKindFromRef = Internal.inferKindFromRef

    local ALLOWED_TOMBSTONE_FIELDS = {
        ref = true, kind = true, label = true, owner = true,
        retiredAt = true, reason = true, rev = true, graceUntil = true,
        minPurgeAt = true, role = true, aliases = true, flags = true,
    }

    function Internal.collectCompactAliases(actor, canonicalRef, explicitAliases)
        local output = {}
        local seen = {}
        local function addAlias(value)
            if #output >= Lifecycle.MAX_TOMBSTONE_ALIASES then return end
            local alias = safeText(value, Lifecycle.MAX_REF_LENGTH)
            if not alias or alias == canonicalRef or seen[alias] then return end
            seen[alias] = true
            output[#output + 1] = alias
        end

        if type(explicitAliases) == "table" then
            for _, value in ipairs(explicitAliases) do addAlias(value) end
        end
        if type(actor) == "table" then
            if actor.actorId and actor.actorId ~= canonicalRef then
                addAlias(actor.actorId)
            end
            local desc = Identity.DescribeActor(actor)
            if desc and type(desc.aliases) == "table" then
                for _, value in ipairs(desc.aliases) do addAlias(value) end
            end
        end
        return output
    end

    function Lifecycle.ValidateTombstone(ts)
        if type(ts) ~= "table" then return false, "tombstone_invalid" end

        for key, _ in pairs(ts) do
            if Lifecycle.FORBIDDEN_TOMBSTONE_FIELDS[key] then
                return false, "tombstone_field_forbidden"
            end
            if not ALLOWED_TOMBSTONE_FIELDS[key] then
                return false, "tombstone_unknown_field"
            end
        end

        local ref = safeText(ts.ref, Lifecycle.MAX_REF_LENGTH)
        if not ref or ref ~= ts.ref then return false, "tombstone_ref_invalid" end
        if not Lifecycle.VALID_KINDS[ts.kind] then return false, "tombstone_kind_invalid" end
        if not Lifecycle.VALID_RETIRE_REASONS[ts.reason] then return false, "tombstone_reason_invalid" end

        local retiredAt = finiteNumber(ts.retiredAt, nil)
        local graceUntil = finiteNumber(ts.graceUntil, nil)
        local rev = Util.integer(ts.rev, nil)
        if retiredAt == nil or retiredAt < 0 then return false, "tombstone_retired_at_invalid" end
        if graceUntil == nil or graceUntil < retiredAt then return false, "tombstone_grace_invalid" end
        if ts.minPurgeAt ~= nil then
            local minPurgeAt = finiteNumber(ts.minPurgeAt, nil)
            if minPurgeAt == nil or minPurgeAt < retiredAt then return false, "tombstone_min_purge_invalid" end
        end
        if rev == nil or rev < 1 or rev ~= tonumber(ts.rev) then return false, "tombstone_revision_invalid" end

        if ts.label ~= nil then
            if type(ts.label) ~= "string" or ts.label == ""
                or #ts.label > Lifecycle.MAX_LABEL_LENGTH or string.find(ts.label, "[%c]")
            then
                return false, "tombstone_label_invalid"
            end
        end
        if ts.owner ~= nil then
            if type(ts.owner) ~= "string" or ts.owner == ""
                or #ts.owner > Lifecycle.MAX_OWNER_LENGTH or string.find(ts.owner, "[%c]")
            then
                return false, "tombstone_owner_invalid"
            end
        end
        if ts.role ~= nil then
            if type(ts.role) ~= "string" or ts.role == ""
                or #ts.role > Lifecycle.MAX_ROLE_LENGTH or string.find(ts.role, "[%c]")
            then
                return false, "tombstone_role_invalid"
            end
        end
        if ts.flags ~= nil then
            local flags = Util.integer(ts.flags, nil)
            if flags == nil or flags < 0 or flags ~= tonumber(ts.flags) then
                return false, "tombstone_flags_invalid"
            end
        end
        if ts.aliases ~= nil then
            if type(ts.aliases) ~= "table" or #ts.aliases > Lifecycle.MAX_TOMBSTONE_ALIASES then
                return false, "tombstone_aliases_invalid"
            end
            local seen = {}
            for index = 1, #ts.aliases do
                local alias = ts.aliases[index]
                local safe = safeText(alias, Lifecycle.MAX_REF_LENGTH)
                if not safe or safe ~= alias or safe == ref or seen[safe] then
                    return false, "tombstone_aliases_invalid"
                end
                seen[safe] = true
            end
        end
        return true
    end

    function Lifecycle.BuildTombstone(spec)
        if type(spec) ~= "table" then return nil, "tombstone_spec_required" end
        for key, _ in pairs(spec) do
            if Lifecycle.FORBIDDEN_TOMBSTONE_FIELDS[key] then
                return nil, "tombstone_field_forbidden"
            end
        end

        local ref = safeText(spec.ref or spec.actorId or spec.actorID, Lifecycle.MAX_REF_LENGTH)
        if not ref then return nil, "tombstone_ref_invalid" end

        local kind = spec.kind or inferKindFromRef(ref)
        if not Lifecycle.VALID_KINDS[kind] then return nil, "tombstone_kind_invalid" end

        local reason = safeText(spec.reason, 32)
            or (kind == "player" and "player_death" or "death")
        if not Lifecycle.VALID_RETIRE_REASONS[reason] then return nil, "tombstone_reason_invalid" end

        local retiredAt = math.max(0, finiteNumber(spec.retiredAt, 0))
        local graceHours = math.max(0, finiteNumber(spec.graceHours, Lifecycle.DEFAULT_GRACE_HOURS))
        local graceUntil = finiteNumber(spec.graceUntil, nil)
        if graceUntil == nil then graceUntil = retiredAt + graceHours end
        graceUntil = math.max(retiredAt, graceUntil)

        local minPurgeAt = finiteNumber(spec.minPurgeAt, nil)
        if minPurgeAt ~= nil then
            minPurgeAt = math.max(retiredAt, minPurgeAt)
            if minPurgeAt == graceUntil then minPurgeAt = nil end
        end

        local rev = math.max(1, Util.integer(spec.rev or spec.lifecycleRevision, 1))
        local owner = safeText(spec.owner, Lifecycle.MAX_OWNER_LENGTH)
        if owner == "PsychopatzCore" then owner = nil end

        local ts = {
            ref = ref, kind = kind, retiredAt = retiredAt,
            reason = reason, rev = rev, graceUntil = graceUntil,
        }
        local label = safeText(spec.label or spec.displayName, Lifecycle.MAX_LABEL_LENGTH)
        if label then ts.label = label end
        if owner then ts.owner = owner end
        if minPurgeAt ~= nil then ts.minPurgeAt = minPurgeAt end
        local role = safeText(spec.role, Lifecycle.MAX_ROLE_LENGTH)
        if role then ts.role = role end

        if type(spec.aliases) == "table" and #spec.aliases > 0 then
            local aliases = {}
            local seen = {}
            for _, value in ipairs(spec.aliases) do
                if #aliases >= Lifecycle.MAX_TOMBSTONE_ALIASES then break end
                local alias = safeText(value, Lifecycle.MAX_REF_LENGTH)
                if alias and alias ~= ref and not seen[alias] then
                    seen[alias] = true
                    aliases[#aliases + 1] = alias
                end
            end
            if #aliases > 0 then ts.aliases = aliases end
        end

        local flags = Util.integer(spec.flags, 0)
        if kind == "player" and flags == 0 then flags = Lifecycle.FLAG_PLAYER_CHARACTER end
        if flags > 0 then ts.flags = flags end

        local valid, err = Lifecycle.ValidateTombstone(ts)
        if not valid then return nil, err end
        return ts
    end

    function Lifecycle.RebuildTombstoneIndex(tombstones)
        local aliases = {}
        local ambiguous = {}
        for canonicalRef, ts in pairs(tombstones or {}) do
            if type(ts) == "table" and type(ts.aliases) == "table" then
                for _, alias in ipairs(ts.aliases) do
                    if alias ~= canonicalRef then
                        local previous = aliases[alias]
                        if previous and previous ~= canonicalRef then
                            ambiguous[alias] = true
                            aliases[alias] = nil
                        elseif not ambiguous[alias] then
                            aliases[alias] = canonicalRef
                        end
                    end
                end
            end
        end
        return aliases, ambiguous
    end
end
