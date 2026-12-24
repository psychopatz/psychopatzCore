-- Self-registering canonical loadout pool, override, and exclusion registry
-- shared across PsychopatzCore, ProjectHoomans, DynamicTrading, and addons.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero math.random).

local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local PCUtil = require "PsychopatzCore/Collections/PC_Util"

local Pools = {}

Pools.SCHEMA_VERSION = 1
Pools.MAX_POOLS = 256
Pools.MAX_OVERRIDES = 256
Pools.MAX_ENTRIES_PER_POOL = 256

-- Corpse-identity items are strictly owned by body/corpse lifecycle systems
-- and must never roll out of random loadout pools.
local RESERVED_IDENTITY_ITEMS = {
    ["Base.IDcard"] = true,
    ["Base.Necklace_DogTag"] = true,
}

Pools.pools = Pools.pools or {}
Pools.overrides = Pools.overrides or {}
Pools.blacklistedItems = Pools.blacklistedItems or {}
Pools.blacklistedMods = Pools.blacklistedMods or {}
Pools.errors = Pools.errors or {}
Pools.revision = tonumber(Pools.revision) or 0

local function sortTextAsc(a, b)
    return tostring(a) < tostring(b)
end

local function sortOverrideAsc(a, b)
    local pa = tonumber(a.priority) or 50
    local pb = tonumber(b.priority) or 50
    if pa ~= pb then return pa < pb end
    return tostring(a.id) < tostring(b.id)
end

local function validID(value)
    return type(value) == "string"
        and #value > 0
        and #value <= 128
        and string.match(value, "^[%w_%-%.:]+$") ~= nil
end

local function validFullType(value)
    if type(value) ~= "string" then return false end
    return string.match(value, "^[%w_%-]+%.[%w_%-%.:]+$") ~= nil
end

local function recordError(id, reason)
    Pools.errors[#Pools.errors + 1] = {
        id = id ~= nil and tostring(id) or nil,
        reason = tostring(reason or "invalid"),
    }
    return false, tostring(reason or "invalid")
end

local function copyGrant(source)
    if type(source) == "string" then
        source = { type = source }
    end
    if type(source) ~= "table" then return nil end
    local ft = Util.text(source.fullType, Util.text(source.type, nil))
    if not ft or RESERVED_IDENTITY_ITEMS[ft] then return nil end
    return {
        key = Util.text(source.key, nil),
        fullType = ft,
        type = ft,
        stack = math.max(1, math.floor(tonumber(source.stack or source.quantity) or 1)),
        uses = tonumber(source.uses),
        fillRatio = tonumber(source.fillRatio),
        cond = source.cond ~= nil and Util.clone(source.cond) or nil,
        ammoCount = source.ammoCount,
        preferredContainer = Util.text(source.preferredContainer, nil),
        wornSlot = Util.text(source.wornSlot, nil),
        attachedSlot = Util.text(source.attachedSlot, nil),
        equippedSlot = Util.text(source.equippedSlot, Util.text(source.equipSlot, nil)),
        onlyIfSlotEmpty = source.onlyIfSlotEmpty == true,
    }
end

local function normalizeOutfitItems(rawItems)
    if type(rawItems) ~= "table" then return nil end
    local out = {}
    for i = 1, #rawItems do
        local g = copyGrant(rawItems[i])
        if g then
            out[#out + 1] = g
        end
    end
    return #out > 0 and out or nil
end

local function normalizeEntry(source)
    if type(source) == "string" then
        source = { type = source }
    end
    if type(source) ~= "table" then return nil, "entry_invalid" end

    local outfitItems = normalizeOutfitItems(source.items)
    local ft = Util.text(source.fullType, Util.text(source.type, nil))
    if not ft and not outfitItems then
        return nil, "entry_type_or_items_required"
    end
    if ft and RESERVED_IDENTITY_ITEMS[ft] then
        return nil, "reserved_identity_item"
    end

    local grants = {}
    local rawGrants = source.grants or source.supplies
    if type(rawGrants) == "table" then
        for i = 1, #rawGrants do
            local g = copyGrant(rawGrants[i])
            if g then grants[#grants + 1] = g end
        end
    end

    local weight = math.max(1, math.floor(tonumber(source.weight) or 1))
    return {
        id = Util.text(source.id, nil),
        fullType = ft,
        type = ft,
        items = outfitItems,
        weight = weight,
        stack = math.max(1, math.floor(tonumber(source.stack or source.quantity) or 1)),
        uses = tonumber(source.uses),
        fillRatio = tonumber(source.fillRatio),
        cond = source.cond ~= nil and Util.clone(source.cond) or nil,
        ammoCount = source.ammoCount,
        preferredContainer = Util.text(source.preferredContainer, nil),
        wornSlot = Util.text(source.wornSlot, nil),
        attachedSlot = Util.text(source.attachedSlot, nil),
        equippedSlot = Util.text(source.equippedSlot, Util.text(source.equipSlot, nil)),
        grants = grants,
        worldAgeBuckets = type(source.worldAgeBuckets) == "table"
            and Util.clone(source.worldAgeBuckets) or nil,
        tags = type(source.tags) == "table" and Util.clone(source.tags) or nil,
    }
end

local function normalizeMarketSense(raw)
    if type(raw) ~= "table" then return nil end
    if not Util.isSerializable(raw) then return nil end
    return Util.clone(raw)
end

local function countMap(tbl)
    local n = 0
    for _ in pairs(tbl) do n = n + 1 end
    return n
end

function Pools.RegisterPool(poolID, spec)
    if not validID(poolID) then
        return recordError(poolID, "pool_id_invalid")
    end
    if type(spec) ~= "table" then
        return recordError(poolID, "pool_spec_required")
    end
    if not Pools.pools[poolID] and countMap(Pools.pools) >= Pools.MAX_POOLS then
        return recordError(poolID, "pool_capacity_reached")
    end

    local rawEntries = type(spec.entries) == "table" and spec.entries or spec
    local entries = {}
    for i = 1, math.min(#rawEntries, Pools.MAX_ENTRIES_PER_POOL) do
        local entry, reason = normalizeEntry(rawEntries[i])
        if not entry then
            return recordError(poolID, reason)
        end
        entries[#entries + 1] = entry
    end

    local existing = Pools.pools[poolID]
    Pools.pools[poolID] = {
        id = poolID,
        kind = Util.text(spec.kind, existing and existing.kind or "generic"),
        entries = entries,
        marketSense = normalizeMarketSense(spec.marketSense)
            or (existing and existing.marketSense) or nil,
        sourceMod = Util.text(spec.sourceMod, "PsychopatzCore"),
    }
    Pools.revision = Pools.revision + 1
    return true, "registered"
end

function Pools.ExtendPool(poolID, addition)
    if not validID(poolID) then
        return recordError(poolID, "pool_id_invalid")
    end
    if type(addition) ~= "table" then
        return recordError(poolID, "pool_extension_required")
    end

    local pool = Pools.pools[poolID]
    if not pool then
        if countMap(Pools.pools) >= Pools.MAX_POOLS then
            return recordError(poolID, "pool_capacity_reached")
        end
        pool = {
            id = poolID,
            kind = Util.text(addition.kind, "generic"),
            entries = {},
            marketSense = normalizeMarketSense(addition.marketSense),
            sourceMod = Util.text(addition.sourceMod, "extension"),
        }
        Pools.pools[poolID] = pool
    else
        if addition.kind ~= nil and (pool.kind == nil or pool.kind == "generic") then
            pool.kind = Util.text(addition.kind, pool.kind)
        end
        if type(addition.marketSense) == "table" and pool.marketSense == nil then
            pool.marketSense = normalizeMarketSense(addition.marketSense)
        end
    end

    local rawEntries = type(addition.entries) == "table" and addition.entries or addition
    local added = 0
    for i = 1, #rawEntries do
        if #pool.entries >= Pools.MAX_ENTRIES_PER_POOL then break end
        local entry, reason = normalizeEntry(rawEntries[i])
        if not entry then
            return recordError(poolID, reason)
        end
        pool.entries[#pool.entries + 1] = entry
        added = added + 1
    end
    Pools.revision = Pools.revision + 1
    return true, added
end

function Pools.GetPool(poolID)
    if not validID(poolID) then return nil end
    local pool = Pools.pools[poolID]
    return pool and Util.clone(pool) or nil
end

function Pools.PeekPool(poolID)
    if not validID(poolID) then return nil end
    return Pools.pools[poolID]
end

function Pools.ListPools()
    local ids = {}
    for id in pairs(Pools.pools) do ids[#ids + 1] = id end
    PCUtil.sort(ids, sortTextAsc)
    return ids
end

local function normalizeScope(raw)
    if type(raw) ~= "table" then return {} end
    local out = {}
    for _, key in ipairs({
        "factionType", "factionRole", "archetypeID",
        "tag", "trait", "worldAgeBucket", "season",
    }) do
        if raw[key] ~= nil then
            if type(raw[key]) == "table" then
                local list = {}
                for i = 1, #raw[key] do
                    local v = Util.text(raw[key][i], nil)
                    if v then list[#list + 1] = string.lower(v) end
                end
                if #list > 0 then out[key] = list end
            else
                local v = Util.text(raw[key], nil)
                if v then out[key] = string.lower(v) end
            end
        end
    end
    return out
end

function Pools.RegisterOverride(overrideID, spec)
    if not validID(overrideID) then
        return recordError(overrideID, "override_id_invalid")
    end
    if type(spec) ~= "table" then
        return recordError(overrideID, "override_spec_required")
    end
    if type(spec.kit) ~= "table" and type(spec.weather) ~= "table" then
        return recordError(overrideID, "override_kit_or_weather_required")
    end
    if not Pools.overrides[overrideID] and countMap(Pools.overrides) >= Pools.MAX_OVERRIDES then
        return recordError(overrideID, "override_capacity_reached")
    end
    if not Util.isSerializable(spec) then
        return recordError(overrideID, "override_not_serializable")
    end

    Pools.overrides[overrideID] = {
        id = overrideID,
        priority = math.floor(tonumber(spec.priority) or 50),
        scope = normalizeScope(spec.scope),
        kit = type(spec.kit) == "table" and Util.clone(spec.kit) or nil,
        weather = type(spec.weather) == "table" and Util.clone(spec.weather) or nil,
        replaceKit = spec.replaceKit == true,
        sourceMod = Util.text(spec.sourceMod, "override"),
    }
    Pools.revision = Pools.revision + 1
    return true, "registered"
end

function Pools.UnregisterOverride(overrideID)
    if not validID(overrideID) or not Pools.overrides[overrideID] then
        return false, "override_not_found"
    end
    Pools.overrides[overrideID] = nil
    Pools.revision = Pools.revision + 1
    return true
end

local function matchesField(expected, actual)
    if expected == nil then return true end
    if actual == nil then return false end
    if type(expected) == "table" then
        local a = string.lower(tostring(actual))
        for i = 1, #expected do
            if expected[i] == a then return true end
        end
        return false
    end
    return string.lower(tostring(actual)) == expected
end

local function matchesSet(expected, setMap)
    if expected == nil then return true end
    if type(setMap) ~= "table" then return false end
    if type(expected) == "table" then
        for i = 1, #expected do
            if setMap[expected[i]] == true then return true end
        end
        return false
    end
    return setMap[expected] == true
end

function Pools.GetMatchingOverrides(ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local matched = {}
    for _, ov in pairs(Pools.overrides) do
        local sc = ov.scope or {}
        if matchesField(sc.factionType, ctx.factionType)
            and matchesField(sc.factionRole, ctx.factionRole)
            and matchesField(sc.archetypeID, ctx.archetypeID)
            and matchesField(sc.worldAgeBucket, ctx.worldAgeBucket)
            and matchesField(sc.season, ctx.season)
            and matchesSet(sc.tag, ctx.tagSet)
            and matchesSet(sc.trait, ctx.traitSet)
        then
            matched[#matched + 1] = ov
        end
    end
    PCUtil.sort(matched, sortOverrideAsc)
    return matched
end

function Pools.ListOverrides()
    local list = {}
    for _, ov in pairs(Pools.overrides) do
        list[#list + 1] = Util.clone(ov)
    end
    PCUtil.sort(list, sortOverrideAsc)
    return list
end

function Pools.BlacklistItem(fullType)
    local ft = Util.text(fullType, nil)
    if not ft then return false, "full_type_required" end
    Pools.blacklistedItems[ft] = true
    Pools.revision = Pools.revision + 1
    return true
end

function Pools.UnblacklistItem(fullType)
    local ft = Util.text(fullType, nil)
    if not ft then return false end
    Pools.blacklistedItems[ft] = nil
    Pools.revision = Pools.revision + 1
    return true
end

function Pools.IsItemBlacklisted(fullType)
    if type(fullType) ~= "string" then return false end
    return Pools.blacklistedItems[fullType] == true or RESERVED_IDENTITY_ITEMS[fullType] == true
end

function Pools.BlacklistMod(modID)
    local id = Util.text(modID, nil)
    if not id then return false, "mod_id_required" end
    Pools.blacklistedMods[string.lower(id)] = true
    Pools.revision = Pools.revision + 1
    return true
end

function Pools.UnblacklistMod(modID)
    local id = Util.text(modID, nil)
    if not id then return false end
    Pools.blacklistedMods[string.lower(id)] = nil
    Pools.revision = Pools.revision + 1
    return true
end

function Pools.IsModBlacklisted(modID)
    if type(modID) ~= "string" or modID == "" then return false end
    return Pools.blacklistedMods[string.lower(modID)] == true
end

function Pools.IsReservedIdentityItem(fullType)
    return RESERVED_IDENTITY_ITEMS[tostring(fullType or "")] == true
end

function Pools.GetRevision()
    return Pools.revision
end

function Pools.ListErrors()
    return Util.clone(Pools.errors)
end

function Pools.ValidateAll()
    local issues = {}
    local poolIDs = Pools.ListPools()
    for i = 1, #poolIDs do
        local id = poolIDs[i]
        local pool = Pools.pools[id]
        if #pool.entries == 0 and pool.marketSense == nil then
            issues[#issues + 1] = "pool_empty:" .. id
        end
        for j = 1, #pool.entries do
            local entry = pool.entries[j]
            if entry.fullType and not validFullType(entry.fullType) then
                issues[#issues + 1] = "invalid_full_type:" .. id .. ":" .. tostring(entry.fullType)
            end
            if entry.fullType and RESERVED_IDENTITY_ITEMS[entry.fullType] then
                issues[#issues + 1] = "reserved_identity_item:" .. id .. ":" .. tostring(entry.fullType)
            end
            for g = 1, #(entry.grants or {}) do
                local gr = entry.grants[g]
                if not validFullType(gr.fullType) then
                    issues[#issues + 1] = "invalid_grant_type:" .. id .. ":" .. tostring(gr.fullType)
                end
            end
            for k = 1, #(entry.items or {}) do
                local it = entry.items[k]
                if not validFullType(it.fullType) then
                    issues[#issues + 1] = "invalid_outfit_item:" .. id .. ":" .. tostring(it.fullType)
                end
            end
        end
    end
    for i = 1, #Pools.errors do
        issues[#issues + 1] = "registration_error:" .. tostring(Pools.errors[i].id)
            .. ":" .. tostring(Pools.errors[i].reason)
    end
    return #issues == 0, issues
end

function Pools.ResetForTests()
    Pools.pools = {}
    Pools.overrides = {}
    Pools.blacklistedItems = {}
    Pools.blacklistedMods = {}
    Pools.errors = {}
    Pools.revision = Pools.revision + 1
end

return Pools
