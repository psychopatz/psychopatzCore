local Retention = require "PsychopatzCore/Actors/PsychopatzSocialRetention"
local Projections = require "PsychopatzCore/Actors/PsychopatzSocialProjections"

local Social = {}
local Internal = {}

Social.SCHEMA_VERSION = 3
Social.MAX_ACTOR_MEMORIES = Retention.MAX_ACTOR_MEMORIES
Social.MAX_MEMORIES = Retention.MAX_ACTOR_MEMORIES
Social.MAX_SHORT_MEMORIES = Retention.MAX_SHORT_MEMORIES
Social.MAX_LONG_MEMORIES = Retention.MAX_LONG_MEMORIES
Social.MAX_ANCHOR_MEMORIES = Retention.MAX_ANCHOR_MEMORIES
Social.MAX_RECENT_EVENTS = 128
Social.MAX_COOLDOWNS = 32
Social.MAX_SATURATION = 32
Social.MAX_EXTENSIONS_PER_SCOPE = 16
Social.MAX_MEMORY_INDEX_CACHE = 32
Social.MAX_ROLE_REFS = 4
Social.MIN_APPROVAL = -100
Social.MAX_APPROVAL = 100
Social.MIN_RESPECT = -100
Social.MAX_RESPECT = 100
Social.MIN_FAMILIARITY = 0
Social.MAX_FAMILIARITY = 100

Social.RETENTION_SCENE = Retention.SCENE
Social.RETENTION_SHORT = Retention.SHORT
Social.RETENTION_LONG = Retention.LONG
Social.RETENTION_ANCHOR = Retention.ANCHOR

Social.REF_STRONG = Retention.REF_STRONG
Social.REF_WEAK = Retention.REF_WEAK
Social.REF_LABEL_ONLY = Retention.REF_LABEL_ONLY

local VALID_STATES = {
    unknown = true,
    neutral = true,
    friend = true,
    rival = true,
    enemy = true,
}

local function bounded(value, low, high)
    value = tonumber(value) or 0
    if value ~= value or value == math.huge or value == -math.huge then
        value = 0
    end
    return math.max(low, math.min(high, value))
end

local function targetKey(value)
    value = type(value) == "string" and value or ""
    if value == "" or string.match(value, "^%s+$") or string.find(value, "%c") then
        return nil
    end
    local prefix, rest = string.match(value, "^([%w_]+):(.+)$")
    if not rest or rest == "" then return nil end
    if prefix ~= "npc" and prefix ~= "actor" and prefix ~= "player"
        and prefix ~= "steam"
    then return nil end
    return value
end

local function hasRecentEvent(state, eventID)
    for index = 1, #(state.recentEventIDs or {}) do
        if state.recentEventIDs[index] == eventID then return true end
    end
    return false
end

local function resolveTargetKey(target)
    local normalized = targetKey(target)
    if not normalized and PsychopatzCore and PsychopatzCore.Actors
        and PsychopatzCore.Actors.PlayerIdentity
    then
        normalized = targetKey(PsychopatzCore.Actors.PlayerIdentity.GetTargetKey(target))
    end
    return normalized
end

local function lookupRelationshipRef(state, target)
    local normalized = resolveTargetKey(target)
    if not normalized then return nil, nil end
    if state and state.aliases and state.aliases[normalized] then
        normalized = state.aliases[normalized]
    end
    local rel = state and state.relationships and state.relationships[normalized]
    return rel, normalized
end

function Social.ParseTargetKey(value)
    local normalized = targetKey(value)
    if not normalized then return nil end
    local prefix, rest = string.match(normalized, "^([%w_]+):(.+)$")
    if prefix == "player" then
        local account, charUUID = string.match(rest, "^([^:]+):([^:]+)$")
        if account and charUUID then
            return {
                key = normalized,
                kind = "player",
                id = rest,
                accountIdentity = account,
                characterUUID = charUUID,
            }
        end
    end
    return {
        key = normalized,
        kind = prefix,
        id = rest,
    }
end

function Social.NormalizeTargetKey(value)
    return targetKey(value)
end

Internal.VALID_STATES = VALID_STATES
Internal.bounded = bounded
Internal.targetKey = targetKey
Internal.hasRecentEvent = hasRecentEvent
Internal.resolveTargetKey = resolveTargetKey
Internal.lookupRelationshipRef = lookupRelationshipRef

do local _m = require "PsychopatzCore/Actors/PsychopatzSocial_Normalize"; _m(Social, Internal) end
do local _m = require "PsychopatzCore/Actors/PsychopatzSocial_Query"; _m(Social, Internal) end
do local _m = require "PsychopatzCore/Actors/PsychopatzSocial_Mutate"; _m(Social, Internal) end
do local _m = require "PsychopatzCore/Actors/PsychopatzSocial_Events"; _m(Social, Internal) end

Social.CalculateMemoryStrength = Retention.CalculateMemoryStrength
Social.PruneMemories = Retention.PruneMemories
Social.ConsolidateOrInsertMemory = Retention.ConsolidateOrInsertMemory
Social.ApplyPersonalityModulation = Retention.ApplyPersonalityModulation
Social.NextMemorySequence = Retention.NextMemorySequence
Social.NormalizeRefStrength = Retention.NormalizeRefStrength
Social.ResolveState = Projections.ResolveState
Social.ResolveAttitude = Projections.ResolveAttitude

function Social.QueryCandidateProjection(state, target, options)
    return Projections.QueryCandidateProjection(
        state,
        target,
        options,
        lookupRelationshipRef,
        Social.GetMemoriesForTarget
    )
end

function Social.ToPayload(state)
    local normalized, reason = Social.NewState(state)
    if not normalized then return nil, reason end
    local valid
    valid, reason = Social.Validate(normalized)
    if not valid then return nil, reason end
    return normalized
end

function Social.FromPayload(payload)
    return Social.NewState(payload)
end

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Social = Social
return Social
