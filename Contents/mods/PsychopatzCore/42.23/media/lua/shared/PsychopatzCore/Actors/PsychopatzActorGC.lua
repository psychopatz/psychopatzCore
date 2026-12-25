-- Server-authoritative, provider-driven mark-and-sweep garbage collection for
-- retired actor tombstones and bounded social weak-reference compaction.
-- Uses no persistent reference counts and never runs full GC per Tick.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local function _sortAsc(a, b) return a < b end
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"

local GC = {}
local Internal = {}

GC.MAX_PROVIDERS = 64
GC.MAX_REFS_PER_PROVIDER = 4096
GC.DEFAULT_MAX_REFS_PER_PROVIDER = 2048
GC.DEFAULT_SLICE_BUDGET = 64
GC.TOMBSTONE_THRESHOLD = 64
GC.MAX_PURGE_EXPLANATIONS = 64
GC.MAX_RUN_FULL_STEPS = 1024

GC.Providers = GC.Providers or {}

local function safeID(value, limit)
    local text = Util.text(value, nil)
    if not text or #text > (limit or 96) or string.find(text, "[%c]") then
        return nil
    end
    return text
end

local function finiteNumber(value, fallback)
    local num = tonumber(value)
    if num == nil or num ~= num or num == math.huge or num == -math.huge then
        return fallback
    end
    return num
end

local function countMapKeys(map)
    local count = 0
    for _ in pairs(type(map) == "table" and map or {}) do
        count = count + 1
    end
    return count
end

local function sortedKeys(map)
    local keys = {}
    for key in pairs(type(map) == "table" and map or {}) do
        keys[#keys + 1] = tostring(key)
    end
    PC_Util.sort(keys, _sortAsc)
    return keys
end

local function stripSocialPrefix(value)
    if type(value) ~= "string" then return nil end
    if string.sub(value, 1, 4) == "npc:" then
        return string.sub(value, 5)
    end
    if string.sub(value, 1, 6) == "actor:" then
        return string.sub(value, 7)
    end
    return nil
end

local function buildMatchSet(ref, ts)
    local set = {}
    local function add(value)
        if type(value) == "string" and value ~= "" then
            set[value] = true
        end
    end
    add(ref)
    add("actor:" .. tostring(ref))
    add("npc:" .. tostring(ref))
    local bare = stripSocialPrefix(ref)
    if bare then
        add(bare)
        add("actor:" .. bare)
        add("npc:" .. bare)
    end
    if type(ts) == "table" and type(ts.aliases) == "table" then
        for index = 1, #ts.aliases do
            local alias = ts.aliases[index]
            add(alias)
            add("actor:" .. tostring(alias))
            add("npc:" .. tostring(alias))
            local aliasBare = stripSocialPrefix(alias)
            if aliasBare then add(aliasBare) end
        end
    end
    return set
end

local function validateProviderSpec(providerID, provider)
    local id = safeID(providerID, 96)
    if not id then return nil, "provider_id_invalid" end
    if type(provider) ~= "table" then return nil, "provider_table_required" end
    local owner = safeID(provider.owner, 64)
    if not owner then return nil, "provider_owner_required" end
    if type(provider.CollectStrongRefs) ~= "function" then
        return nil, "provider_collect_strong_required"
    end
    for _, optionalKey in ipairs({
        "CollectWeakRefs", "OnBeforePurge", "IsOwnedActive",
    }) do
        if provider[optionalKey] ~= nil
            and type(provider[optionalKey]) ~= "function"
        then
            return nil, "provider_callback_invalid"
        end
    end
    local maxRefs = GC.DEFAULT_MAX_REFS_PER_PROVIDER
    if provider.maxRefs ~= nil then
        local parsed = Util.integer(provider.maxRefs, nil)
        if parsed == nil or parsed ~= tonumber(provider.maxRefs)
            or parsed < 1 or parsed > GC.MAX_REFS_PER_PROVIDER
        then
            return nil, "provider_max_refs_invalid"
        end
        maxRefs = parsed
    end
    return {
        id = id,
        owner = owner,
        maxRefs = maxRefs,
        CollectStrongRefs = provider.CollectStrongRefs,
        CollectWeakRefs = provider.CollectWeakRefs,
        OnBeforePurge = provider.OnBeforePurge,
        IsOwnedActive = provider.IsOwnedActive,
    }
end

local function snapshotProviders(explicitProviders)
    local source = type(explicitProviders) == "table"
        and explicitProviders or GC.Providers
    local validated = {}
    local ids = {}
    for key, provider in pairs(source) do
        local pid = type(provider) == "table" and (provider.id or key) or key
        local norm, err = validateProviderSpec(pid, provider)
        if not norm then
            return nil, err, tostring(pid)
        end
        validated[norm.id] = norm
        ids[#ids + 1] = norm.id
    end
    PC_Util.sort(ids, _sortAsc)
    local ordered = {}
    for index = 1, #ids do
        ordered[index] = validated[ids[index]]
    end
    return ordered
end

local function ensureState(registry)
    registry._gcState = registry._gcState or {
        generation = math.max(0,
            Util.integer(registry.gcMeta and registry.gcMeta.generation, 0)),
        phase = "idle",
        providers = {},
        providerCursor = 1,
        markedStrong = {},
        markedWeak = {},
        failedProviders = {},
        tombstoneSnapshot = {},
        sweepCursor = 1,
        purgedRefs = {},
        retainedCount = 0,
        skippedGraceCount = 0,
        activeOwnershipBlocked = 0,
        purgeFailedRefs = {},
        purgeExplanations = {},
        purgeHistoryByRef = {},
        contextSnapshot = {},
    }
    return registry._gcState
end

function GC.RegisterReferenceProvider(providerID, provider)
    local normalized, err = validateProviderSpec(providerID, provider)
    if not normalized then return false, err end
    if not GC.Providers[normalized.id]
        and countMapKeys(GC.Providers) >= GC.MAX_PROVIDERS
    then
        return false, "provider_limit_exceeded"
    end
    GC.Providers[normalized.id] = normalized
    return true
end

function GC.UnregisterReferenceProvider(providerID)
    local id = safeID(providerID, 96)
    if not id or not GC.Providers[id] then
        return false, "provider_not_found"
    end
    GC.Providers[id] = nil
    return true
end

function GC.ListReferenceProviders()
    local ids = sortedKeys(GC.Providers)
    local out = {}
    for index = 1, #ids do
        local p = GC.Providers[ids[index]]
        out[index] = {
            id = p.id,
            owner = p.owner,
            maxRefs = p.maxRefs,
            hasWeakCollector = type(p.CollectWeakRefs) == "function",
            hasPurgeHook = type(p.OnBeforePurge) == "function",
            hasActiveOwnerCheck = type(p.IsOwnedActive) == "function",
        }
    end
    return out
end

Internal.safeID = safeID
Internal.finiteNumber = finiteNumber
Internal.countMapKeys = countMapKeys
Internal.sortedKeys = sortedKeys
Internal.stripSocialPrefix = stripSocialPrefix
Internal.buildMatchSet = buildMatchSet
Internal.validateProviderSpec = validateProviderSpec
Internal.snapshotProviders = snapshotProviders
Internal.ensureState = ensureState

do local _m = require "PsychopatzCore/Actors/PsychopatzActorGC_SocialProvider"; _m(GC, Internal) end
do local _m = require "PsychopatzCore/Actors/PsychopatzActorGC_WorldProviders"; _m(GC, Internal) end
do local _m = require "PsychopatzCore/Actors/PsychopatzActorGC_Sweep"; _m(GC, Internal) end
do local _m = require "PsychopatzCore/Actors/PsychopatzActorGC_Diagnostics"; _m(GC, Internal) end

function GC.RegisterBuiltinProviders()
    GC.RegisterReferenceProvider("PsychopatzCore.Social", {
        owner = "PsychopatzCore",
        maxRefs = GC.MAX_REFS_PER_PROVIDER,
        CollectStrongRefs = Internal.builtinSocialStrong,
        CollectWeakRefs = Internal.builtinSocialWeak,
        OnBeforePurge = Internal.builtinSocialOnBeforePurge,
    })
    GC.RegisterReferenceProvider("PsychopatzCore.SurvivorWorld", {
        owner = "PsychopatzCore",
        maxRefs = GC.MAX_REFS_PER_PROVIDER,
        CollectStrongRefs = Internal.builtinSWStrong,
        CollectWeakRefs = Internal.builtinSWWeak,
        OnBeforePurge = Internal.builtinSWOnBeforePurge,
    })
    GC.RegisterReferenceProvider("PsychopatzCore.WorldKnowledge", {
        owner = "PsychopatzCore",
        maxRefs = GC.MAX_REFS_PER_PROVIDER,
        CollectStrongRefs = Internal.builtinWKStrong,
        CollectWeakRefs = Internal.builtinWKWeak,
        OnBeforePurge = Internal.builtinWKOnBeforePurge,
    })
    return true
end

GC.RegisterBuiltinProviders()

return GC
