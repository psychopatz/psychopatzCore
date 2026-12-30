-- Unified, self-registering World Population Registry for PsychopatzCore.
--
-- Single plug-and-play authority for world-generated survivor groups and
-- settlements across PsychopatzCore, ProjectHoomans, DynamicTrading, and
-- third-party mods. Drop one self-registering file in `common/media/lua/shared/`
-- calling `SurvivorWorld.PopulationRegistry.Register(...)` to add a new group
-- or community type with automatic sector spacing, world-age gating,
-- abstract-first spawning (zero Frame-0 freeze), and normalized share weights.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero math.random).

local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local Traits = require "PsychopatzCore/Actors/PsychopatzActorTraits"

local Registry = {}

Registry.SCHEMA_VERSION = 1
Registry.MAX_ENTRIES = 64
Registry.DEFAULT_MIN_PLAYER_DISTANCE = 250
Registry.MAX_NEW_GROUPS_PER_TICK = 1

Registry.entries = Registry.entries or {}
Registry.callbacks = Registry.callbacks or {}
Registry.resolvers = Registry.resolvers or {}
Registry.errors = Registry.errors or {}
Registry.revision = tonumber(Registry.revision) or 0

local function validID(value)
    return type(value) == "string"
        and #value > 0
        and #value <= 128
        and string.match(value, "^[%w_%-%.:]+$") ~= nil
end

local function recordError(id, reason)
    Registry.errors[#Registry.errors + 1] = {
        id = id ~= nil and tostring(id) or nil,
        reason = tostring(reason or "invalid"),
    }
    return false, tostring(reason or "invalid")
end

local function countMap(tbl)
    local n = 0
    for _ in pairs(tbl) do n = n + 1 end
    return n
end

local function normalizeCountRange(raw, defaultMin, defaultMax)
    if type(raw) == "number" then
        local v = math.max(1, math.min(24, math.floor(raw)))
        return { min = v, max = v }
    end
    if type(raw) == "table" then
        local lo = math.max(1, math.min(24, math.floor(tonumber(raw.min or raw.minimum) or defaultMin)))
        local hi = math.max(lo, math.min(24, math.floor(tonumber(raw.max or raw.maximum) or defaultMax)))
        return { min = lo, max = hi }
    end
    return { min = defaultMin, max = defaultMax }
end

local function normalizeMobilityProfile(raw)
    if type(raw) ~= "table" then return nil end
    if not Util.isSerializable(raw) then return nil end
    return Util.clone(raw)
end

function Registry.Register(entryID, spec)
    if not validID(entryID) then
        return recordError(entryID, "population_entry_id_invalid")
    end
    if type(spec) ~= "table" then
        return recordError(entryID, "population_entry_spec_required")
    end
    if not Registry.entries[entryID] and countMap(Registry.entries) >= Registry.MAX_ENTRIES then
        return recordError(entryID, "population_entry_capacity")
    end

    local kind = string.lower(tostring(spec.kind or "group"))
    if kind ~= "group" and kind ~= "community" then
        return recordError(entryID, "population_entry_kind_invalid")
    end

    local factionType = Util.text(spec.factionType or spec.factionArchetypeID, nil)
    if not factionType then
        return recordError(entryID, "population_entry_faction_type_required")
    end

    local groupType = Util.text(spec.groupType, string.upper(string.gsub(entryID, "[^%w_]", "_")))
    local weight = math.max(0, tonumber(spec.weight) or 0)
    local startPresence = string.lower(tostring(spec.startPresence or "abstract"))
    if startPresence ~= "abstract" and startPresence ~= "auto" and startPresence ~= "live" then
        startPresence = "abstract"
    end

    local resolvers = nil
    local rawMemberCount = spec.memberCount
    if type(rawMemberCount) == "function" then
        resolvers = resolvers or {}
        resolvers.memberCount = rawMemberCount
        rawMemberCount = nil
    end
    local rawMaxGlobal = spec.maxActiveGlobal
    if type(rawMaxGlobal) == "function" then
        resolvers = resolvers or {}
        resolvers.maxActiveGlobal = rawMaxGlobal
        rawMaxGlobal = 0
    end
    local rawMaxSector = spec.maxPerSector
    if type(rawMaxSector) == "function" then
        resolvers = resolvers or {}
        resolvers.maxPerSector = rawMaxSector
        rawMaxSector = 0
    end

    local entry = {
        schemaVersion = Registry.SCHEMA_VERSION,
        id = entryID,
        label = Util.text(spec.label, entryID),
        kind = kind,
        factionType = factionType,
        groupType = groupType,
        shareBucket = Util.text(spec.shareBucket, nil),
        shareMultiplier = tonumber(spec.shareMultiplier) or 1.0,
        requiresMod = Util.text(spec.requiresMod, nil),
        sourceMod = Util.text(spec.sourceMod, "PsychopatzCore"),
        enabled = spec.enabled ~= false,
        weight = weight,
        memberCount = normalizeCountRange(
            rawMemberCount,
            kind == "community" and 4 or 2,
            kind == "community" and 7 or 4
        ),
        minWorldAgeDays = math.max(0, tonumber(spec.minWorldAgeDays) or 0),
        maxWorldAgeDays = tonumber(spec.maxWorldAgeDays),
        minPlayerDistance = math.max(0, math.floor(
            tonumber(spec.minPlayerDistance) or Registry.DEFAULT_MIN_PLAYER_DISTANCE
        )),
        startPresence = startPresence,
        maxActiveGlobal = math.max(0, math.floor(tonumber(rawMaxGlobal) or 0)),
        maxPerSector = math.max(0, math.floor(tonumber(rawMaxSector) or 0)),
        allowPassiveScavenge = spec.allowPassiveScavenge ~= false,
        initialMission = Util.text(spec.initialMission, kind == "group" and "SCAVENGE" or nil),
        mobilityIntent = Util.text(spec.mobilityIntent, nil),
        mobilityProfile = normalizeMobilityProfile(spec.mobilityProfile),
        ageCurve = Util.text(spec.ageCurve, "established"), -- "refugee" | "established" | "flat"
        hostile = spec.hostile == true,
        tags = type(spec.tags) == "table" and Util.clone(spec.tags) or {},
    }

    if not Util.isSerializable(entry) then
        return recordError(entryID, "population_entry_not_serializable")
    end

    Registry.entries[entryID] = entry
    Registry.resolvers[entryID] = resolvers
    if type(spec.onCommitted) == "function" then
        Registry.callbacks[entryID] = spec.onCommitted
    else
        Registry.callbacks[entryID] = nil
    end

    -- Auto-sync mobilityProfile into DestinationDirector if loaded.
    if entry.mobilityProfile then
        local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
        local dir = sw and sw.DestinationDirector or nil
        if dir and type(dir.RegisterMobilityProfile) == "function" then
            dir.RegisterMobilityProfile(entry.groupType, entry.mobilityProfile)
        end
    end

    Registry.revision = Registry.revision + 1
    return true, "registered"
end

function Registry.Unregister(entryID)
    if not validID(entryID) or not Registry.entries[entryID] then
        return false, "population_entry_not_found"
    end
    Registry.entries[entryID] = nil
    Registry.callbacks[entryID] = nil
    Registry.resolvers[entryID] = nil
    Registry.revision = Registry.revision + 1
    return true
end

function Registry.IsActive(entry, worldAgeHours)
    if type(entry) ~= "table" or entry.enabled ~= true then return false end
    if entry.requiresMod and Traits and type(Traits.IsModActive) == "function" then
        if not Traits.IsModActive(entry.requiresMod) then return false end
    end
    if worldAgeHours ~= nil then
        local days = math.max(0, tonumber(worldAgeHours) or 0) / 24
        if days < (tonumber(entry.minWorldAgeDays) or 0) then
            return false
        end
        if entry.maxWorldAgeDays ~= nil and days > tonumber(entry.maxWorldAgeDays) then
            return false
        end
    end
    return true
end

local function resolveDynamicEntry(e)
    if type(e) ~= "table" then return nil end
    local copy = Util.clone(e)
    local res = Registry.resolvers[e.id]
    if type(res) == "table" then
        if type(res.maxActiveGlobal) == "function" then
            local ok, v = pcall(res.maxActiveGlobal)
            if ok and tonumber(v) ~= nil then
                copy.maxActiveGlobal = math.max(0, math.floor(tonumber(v)))
            end
        end
        if type(res.maxPerSector) == "function" then
            local ok, v = pcall(res.maxPerSector)
            if ok and tonumber(v) ~= nil then
                copy.maxPerSector = math.max(0, math.floor(tonumber(v)))
            end
        end
        if type(res.memberCount) == "function" then
            local ok, v = pcall(res.memberCount)
            if ok and v ~= nil then
                copy.memberCount = normalizeCountRange(
                    v,
                    copy.memberCount and copy.memberCount.min or 2,
                    copy.memberCount and copy.memberCount.max or 4
                )
            end
        end
    end
    return copy
end

function Registry.Get(entryID)
    if not validID(entryID) then return nil end
    local e = Registry.entries[entryID]
    return e and resolveDynamicEntry(e) or nil
end

function Registry.FindByGroupType(groupType)
    local want = string.upper(tostring(groupType or ""))
    if want == "" then return nil end
    local ids = {}
    for id in pairs(Registry.entries) do ids[#ids + 1] = id end
    PCUtil.sort(ids, PCUtil.compareStringAsc)
    for i = 1, #ids do
        local e = Registry.entries[ids[i]]
        if e and string.upper(tostring(e.groupType or "")) == want then
            return resolveDynamicEntry(e)
        end
    end
    return nil
end

function Registry.FindByFactionType(factionType, kind)
    local want = string.lower(tostring(factionType or ""))
    if want == "" then return nil end
    local ids = {}
    for id in pairs(Registry.entries) do ids[#ids + 1] = id end
    PCUtil.sort(ids, PCUtil.compareStringAsc)
    for i = 1, #ids do
        local e = Registry.entries[ids[i]]
        if e and string.lower(tostring(e.factionType or "")) == want
            and (kind == nil or e.kind == kind)
        then
            return resolveDynamicEntry(e)
        end
    end
    return nil
end

function Registry.AllowsPassiveScavenge(factionTypeOrGroupType)
    local key = tostring(factionTypeOrGroupType or "")
    if key == "" then return true end
    local byGroup = Registry.FindByGroupType(key)
    if byGroup then return byGroup.allowPassiveScavenge ~= false end
    local byFaction = Registry.FindByFactionType(key, "group")
        or Registry.FindByFactionType(key)
    if byFaction then return byFaction.allowPassiveScavenge ~= false end
    return true
end

function Registry.List(filter)
    filter = type(filter) == "table" and filter or nil
    local ids = {}
    for id in pairs(Registry.entries) do ids[#ids + 1] = id end
    PCUtil.sort(ids, PCUtil.compareStringAsc)
    local output = {}
    for i = 1, #ids do
        local e = Registry.entries[ids[i]]
        local ok = true
        if filter then
            if filter.kind and e.kind ~= filter.kind then ok = false end
            if ok and filter.activeOnly == true
                and not Registry.IsActive(e, filter.worldAgeHours)
            then
                ok = false
            end
        end
        if ok then
            output[#output + 1] = resolveDynamicEntry(e)
        end
    end
    return output
end

-- Computes normalized spawn weights across all active entries of `kind`.
-- Callers (like ProjectHoomans) may supply `context` with `shareOverrides`
-- (e.g. sandbox share multipliers by shareBucket), `sectorCounts` / `globalCounts`,
-- `ageWeights`, and `hostileMultiplier`.
function Registry.ComputeWeights(kind, context)
    context = type(context) == "table" and context or {}
    local entries = Registry.List({
        kind = kind or "group",
        activeOnly = true,
        worldAgeHours = context.worldAgeHours,
    })
    local shareOverrides = type(context.shareOverrides) == "table"
        and context.shareOverrides or nil
    local sectorCounts = type(context.sectorCounts) == "table"
        and context.sectorCounts or {}
    local globalCounts = type(context.globalCounts) == "table"
        and context.globalCounts or {}
    local ageWeights = type(context.ageWeights) == "table"
        and context.ageWeights or { refugee = 1.0, established = 1.0 }
    local hostileMult = tonumber(context.hostileMultiplier) or 1.0

    local weights = {}
    local entriesByKey = {}
    for i = 1, #entries do
        local e = entries[i]
        local key = kind == "community" and e.factionType or e.groupType
        local gCount = tonumber(globalCounts[key] or globalCounts[e.id]) or 0
        local sCount = tonumber(sectorCounts[key] or sectorCounts[e.id]) or 0
        local capped = (e.maxActiveGlobal > 0 and gCount >= e.maxActiveGlobal)
            or (e.maxPerSector > 0 and sCount >= e.maxPerSector)
        if not capped then
            local base = tonumber(e.weight) or 0
            if shareOverrides and e.shareBucket and shareOverrides[e.shareBucket] ~= nil then
                base = (tonumber(shareOverrides[e.shareBucket]) or 0) * (tonumber(e.shareMultiplier) or 1.0)
            end
            if base > 0 then
                local ageFactor = e.ageCurve == "refugee"
                    and (tonumber(ageWeights.refugee) or 1.0)
                    or (e.ageCurve == "flat" and 1.0 or (tonumber(ageWeights.established) or 1.0))
                local eventFactor = e.hostile and hostileMult or 1.0
                local w = math.max(0.01, base * ageFactor * eventFactor) / (1 + sCount * 1.75)
                weights[key] = (weights[key] or 0) + w
                entriesByKey[key] = entriesByKey[key] or e
            end
        end
    end
    return weights, entriesByKey
end

function Registry.ChooseEntry(kind, seed, context)
    local weights, byKey = Registry.ComputeWeights(kind, context)
    local keys = {}
    local total = 0
    for k, w in pairs(weights) do
        if w > 0 then
            keys[#keys + 1] = k
            total = total + w
        end
    end
    if #keys == 0 or total <= 0 then return nil, nil end
    PCUtil.sort(keys, PCUtil.compareStringAsc)
    local roll = ((Util.hash(tostring(seed or "pop") .. ":" .. tostring(kind)) % 1000000) / 1000000.0) * total
    local cursor = 0
    for i = 1, #keys do
        local k = keys[i]
        cursor = cursor + weights[k]
        if roll <= cursor then
            return byKey[k], k
        end
    end
    local fallback = keys[#keys]
    return byKey[fallback], fallback
end

function Registry.NotifyCommitted(entryID, canonicalEntity, plan, context)
    local cb = validID(entryID) and Registry.callbacks[entryID] or nil
    if type(cb) ~= "function" then return false, "no_callback" end
    local ok, res = pcall(cb, canonicalEntity, plan, context or {})
    if not ok then
        recordError(entryID, "on_committed_failed:" .. tostring(res))
        return false, tostring(res)
    end
    return true, res
end

function Registry.ValidateAll(factionProfiles)
    local issues = {}
    local list = Registry.List()
    for i = 1, #list do
        local e = list[i]
        if factionProfiles and type(factionProfiles.Exists) == "function"
            and Registry.IsActive(e)
            and not factionProfiles.Exists(e.factionType)
        then
            issues[#issues + 1] = "missing_faction_profile:" .. e.id .. "=" .. tostring(e.factionType)
        end
    end
    for i = 1, #Registry.errors do
        issues[#issues + 1] = "registration_error:" .. tostring(Registry.errors[i].id)
            .. ":" .. tostring(Registry.errors[i].reason)
    end
    return #issues == 0, issues
end

function Registry.GetDiagnostics(worldAgeHours)
    local all = Registry.List()
    local active = Registry.List({ activeOnly = true, worldAgeHours = worldAgeHours })
    local groupWeights = Registry.ComputeWeights("group", { worldAgeHours = worldAgeHours })
    return {
        revision = Registry.revision,
        totalEntries = #all,
        activeEntries = #active,
        groupWeights = groupWeights,
        errors = Util.clone(Registry.errors),
    }
end

function Registry.ResetForTests()
    Registry.entries = {}
    Registry.callbacks = {}
    Registry.resolvers = {}
    Registry.errors = {}
    Registry.revision = Registry.revision + 1
end

return Registry
