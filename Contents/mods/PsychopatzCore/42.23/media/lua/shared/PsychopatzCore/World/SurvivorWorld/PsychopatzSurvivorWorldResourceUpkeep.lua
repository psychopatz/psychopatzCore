-- Core-owned single-authority abstracted 6-resource upkeep for SurvivorWorld
-- groups and communities.
--
-- Canonical 6 buckets: food, water, medical, ammo, materials, weapons.
-- Zero ad-hoc `supplies` key; zero double-drain across adopters because each
-- entity owns one `lastUpkeepAt` world-age clock. Player-owned bases are
-- strictly exempt from abstract drain and collapse.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, bounded round-robin ticking).

local SettlementOps = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldSettlementOps"

local Upkeep = {}

Upkeep.VERSION = 2
Upkeep.RESOURCE_KEYS = {
    "food", "water", "medical", "ammo", "materials", "weapons",
}

Upkeep.FOOD_PER_MEMBER_PER_DAY = 0.80
Upkeep.WATER_PER_MEMBER_PER_DAY = 0.60
Upkeep.MEDICAL_PER_MEMBER_PER_DAY = 0.10
Upkeep.AMMO_PER_ARMED_PER_DAY = 0.15
Upkeep.WEAPONS_PER_ARMED_PER_DAY = 0.05
Upkeep.MATERIALS_PER_MEMBER_PER_DAY = 0.25
Upkeep.FORTIFICATION_DECAY_PER_DAY = 0.04
Upkeep.FORTIFICATION_REPAIR_PER_DAY = 0.015

Upkeep.MIN_DELTA_HOURS = 1.0
Upkeep.MAX_DEMAND_BONUS = 0.35
Upkeep.SURPLUS_THRESHOLD_RATIO = 0.80
Upkeep.DEFAULT_MAX_COMMUNITIES_PER_TICK = 2
Upkeep.DEFAULT_MAX_GROUPS_PER_TICK = 3

Upkeep.BASE_GROUP = {
    food = 24.0,
    water = 24.0,
    medical = 8.0,
    ammo = 12.0,
    materials = 10.0,
    weapons = 6.0,
}

Upkeep.BASE_COMMUNITY = {
    food = 40.0,
    water = 40.0,
    medical = 16.0,
    ammo = 20.0,
    materials = 24.0,
    weapons = 12.0,
}

local _registryCursors = setmetatable({}, { __mode = "k" })

local function finite(value, fallback)
    value = tonumber(value)
    if value == nil or value ~= value
        or value == math.huge or value == -math.huge
    then
        return tonumber(fallback) or 0
    end
    return value
end

local function clamp(value, lo, hi)
    if value < lo then return lo end
    if value > hi then return hi end
    return value
end

local function memberCount(entity, isCommunity)
    if type(entity) ~= "table" then return 1 end
    if type(entity.memberActorIDs) == "table" and #entity.memberActorIDs > 0 then
        return #entity.memberActorIDs
    end
    if type(entity.memberIds) == "table" and #entity.memberIds > 0 then
        return #entity.memberIds
    end
    if type(entity.m) == "table" and #entity.m > 0 then
        return #entity.m
    end
    if type(entity.roster) == "table" and #entity.roster > 0 then
        return #entity.roster
    end
    local pop = finite(entity.population or entity.residentCount, isCommunity and 3 or 2)
    return math.max(1, math.floor(pop))
end

local function armedMemberCount(entity, count)
    local explicit = tonumber(type(entity) == "table" and entity.armedMemberCount or nil)
    if explicit and explicit >= 0 then
        return math.min(count, math.floor(explicit))
    end
    return math.max(1, math.floor(count * 0.60 + 0.5))
end

function Upkeep.GetCap(bucket, members)
    local m = math.max(1, math.floor(finite(members, 1)))
    if bucket == "food" or bucket == "water" then
        return 25 + m * 15
    end
    return 20 + m * 10
end

local function ensureResources(entity, isCommunity)
    if type(entity) ~= "table" then return nil end
    local res = type(entity.resources) == "table" and entity.resources or {}
    entity.resources = res
    local defaults = isCommunity and Upkeep.BASE_COMMUNITY or Upkeep.BASE_GROUP
    for i = 1, #Upkeep.RESOURCE_KEYS do
        local key = Upkeep.RESOURCE_KEYS[i]
        if res[key] == nil then
            res[key] = defaults[key]
        else
            res[key] = math.max(0, finite(res[key], 0))
        end
    end
    return res
end

local function queryWorldEffects(entity, nowHours, isCommunity)
    local scoped = PsychopatzCore and PsychopatzCore.ScopedWorldEvents or nil
    if not scoped or type(scoped.AggregateEffects) ~= "function" then
        return nil
    end
    local opts = {}
    if isCommunity and type(entity) == "table" and entity.id then
        opts.settlementID = entity.id
    elseif type(entity) == "table" and entity.homeCommunityID then
        opts.settlementID = entity.homeCommunityID
    end
    if type(entity) == "table" and entity.regionID then
        opts.regionID = entity.regionID
    end
    if type(entity) == "table" and entity.factionID then
        opts.factionID = entity.factionID
    end
    local agg = scoped.AggregateEffects(opts, nowHours)
    return type(agg) == "table" and agg.effects or nil
end

local function convertSurplusToWealth(entity, res, count, isCommunity)
    if not isCommunity or SettlementOps.IsPlayerOwned(entity) then
        for i = 1, #Upkeep.RESOURCE_KEYS do
            local key = Upkeep.RESOURCE_KEYS[i]
            local cap = Upkeep.GetCap(key, count)
            if res[key] > cap then res[key] = cap end
        end
        return 0
    end
    local gainedWP = 0
    for i = 1, #Upkeep.RESOURCE_KEYS do
        local key = Upkeep.RESOURCE_KEYS[i]
        local cap = Upkeep.GetCap(key, count)
        local soft = cap * Upkeep.SURPLUS_THRESHOLD_RATIO
        if res[key] > soft then
            local excess = res[key] - soft
            local converted = excess * 0.25
            res[key] = math.min(cap, res[key] - converted)
            gainedWP = gainedWP + converted * 3.0
        end
    end
    if gainedWP > 0 then
        local gainInt = math.floor(gainedWP + 0.5)
        entity.wealthPoints = math.max(0, math.floor(finite(entity.wealthPoints, 0))) + gainInt
        return gainInt
    end
    return 0
end

function Upkeep.TickEntity(entity, nowHours, isCommunity, options)
    if type(entity) ~= "table" then return false, "entity_invalid" end
    if entity.status == "COLLAPSED" or entity.status == "destroyed" then
        return false, "collapsed"
    end
    if SettlementOps.IsPlayerOwned(entity) then
        return false, "player_owned_exempt"
    end

    nowHours = math.max(0, finite(nowHours, 0))
    local res = ensureResources(entity, isCommunity)
    if entity.lastUpkeepAt == nil then
        entity.lastUpkeepAt = nowHours
        return false, "initialized"
    end
    local deltaHours = nowHours - finite(entity.lastUpkeepAt, nowHours)
    local minDelta = type(options) == "table" and tonumber(options.minDeltaHours) or Upkeep.MIN_DELTA_HOURS
    if deltaHours < minDelta then
        return false, "not_due"
    end
    entity.lastUpkeepAt = nowHours

    local count = memberCount(entity, isCommunity)
    local armed = armedMemberCount(entity, count)
    local days = deltaHours / 24.0
    local effects = (type(options) == "table" and options.effects)
        or queryWorldEffects(entity, nowHours, isCommunity)
        or {}

    local upkeepMult = clamp(finite(effects.upkeepDrainMultiplier, 1.0), 0.25, 3.0)
    local foodPress = clamp(finite(effects.foodAvailabilityPressure, 0), -1.0, 2.0)
    local waterPress = clamp(finite(effects.waterAvailabilityPressure, 0), -1.0, 2.0)
    local matPress = clamp(finite(effects.materialsDecayPressure, 0), -1.0, 2.0)

    local foodMult = upkeepMult * clamp(1.0 + foodPress * 0.25, 0.5, 2.0)
    local waterMult = upkeepMult * clamp(1.0 + waterPress * 0.25, 0.5, 2.0)
    local matMult = upkeepMult * clamp(1.0 + matPress * 0.35, 0.5, 2.5)

    res.food = math.max(0, res.food - count * Upkeep.FOOD_PER_MEMBER_PER_DAY * days * foodMult)
    res.water = math.max(0, res.water - count * Upkeep.WATER_PER_MEMBER_PER_DAY * days * waterMult)
    res.medical = math.max(0, res.medical - count * Upkeep.MEDICAL_PER_MEMBER_PER_DAY * days * upkeepMult)
    res.ammo = math.max(0, res.ammo - armed * Upkeep.AMMO_PER_ARMED_PER_DAY * days * upkeepMult)
    res.weapons = math.max(0, res.weapons - armed * Upkeep.WEAPONS_PER_ARMED_PER_DAY * days * upkeepMult)
    res.materials = math.max(0, res.materials - count * Upkeep.MATERIALS_PER_MEMBER_PER_DAY * days * matMult)

    local fort = clamp(finite(entity.fortificationLevel, 0), 0, 1)
    if isCommunity then
        if res.materials <= 0.01 then
            fort = math.max(0, fort - Upkeep.FORTIFICATION_DECAY_PER_DAY * days * matMult)
        elseif fort < 1.0 and res.materials >= Upkeep.GetCap("materials", count) * 0.45 then
            fort = math.min(1.0, fort + Upkeep.FORTIFICATION_REPAIR_PER_DAY * days)
        end
        entity.fortificationLevel = fort
    end

    if res.food <= 0.01 or res.water <= 0.01 then
        entity.starvationHours = finite(entity.starvationHours, 0) + deltaHours
    else
        entity.starvationHours = math.max(0, finite(entity.starvationHours, 0) - deltaHours)
    end

    local surplusWP = convertSurplusToWealth(entity, res, count, isCommunity)
    return true, {
        deltaHours = deltaHours,
        food = res.food,
        water = res.water,
        medical = res.medical,
        ammo = res.ammo,
        materials = res.materials,
        weapons = res.weapons,
        fortificationLevel = entity.fortificationLevel or 0,
        starvationHours = entity.starvationHours,
        surplusWealthGained = surplusWP,
    }
end

function Upkeep.TickGroup(group, nowHours, options)
    Upkeep.IsPlayerOwned = SettlementOps.IsPlayerOwned

return Upkeep.TickEntity(group, nowHours, false, options)
end

function Upkeep.TickCommunity(community, nowHours, options)
    Upkeep.IsPlayerOwned = SettlementOps.IsPlayerOwned

return Upkeep.TickEntity(community, nowHours, true, options)
end

function Upkeep.TickRegistry(registry, nowHours, options)
    if type(registry) ~= "table" then
        return { groups = 0, communities = 0, updated = 0 }
    end
    options = type(options) == "table" and options or {}
    local unbounded = options.unbounded == true
    local maxGroups = unbounded and 100000
        or math.max(1, math.floor(finite(options.maxGroups, Upkeep.DEFAULT_MAX_GROUPS_PER_TICK)))
    local maxCommunities = unbounded and 100000
        or math.max(1, math.floor(finite(options.maxCommunities, Upkeep.DEFAULT_MAX_COMMUNITIES_PER_TICK)))

    local cursors = _registryCursors[registry]
    if not cursors then
        cursors = { group = 0, community = 0 }
        _registryCursors[registry] = cursors
    end

    local groupsTicked = 0
    if type(registry.ListGroups) == "function" then
        local groups = registry:ListGroups() or {}
        local total = #groups
        local visited = 0
        while visited < total and groupsTicked < maxGroups do
            cursors.group = (cursors.group % total) + 1
            local group = groups[cursors.group]
            local changed = Upkeep.TickGroup(group, nowHours, options)
            if changed then
                groupsTicked = groupsTicked + 1
                if type(registry.UpsertGroup) == "function" then
                    pcall(registry.UpsertGroup, registry, group)
                end
            end
            visited = visited + 1
        end
    end

    local communitiesTicked = 0
    if type(registry.ListCommunities) == "function" then
        local communities = registry:ListCommunities() or {}
        local total = #communities
        local visited = 0
        while visited < total and communitiesTicked < maxCommunities do
            cursors.community = (cursors.community % total) + 1
            local community = communities[cursors.community]
            local changed = Upkeep.TickCommunity(community, nowHours, options)
            if changed then
                communitiesTicked = communitiesTicked + 1
                if type(registry.UpsertCommunity) == "function" then
                    pcall(registry.UpsertCommunity, registry, community)
                end
            end
            visited = visited + 1
        end
    end

    return {
        groups = groupsTicked,
        communities = communitiesTicked,
        updated = groupsTicked + communitiesTicked,
    }
end

-- Computes normalized scarcity pressure (0..1 ratios and commercial demand boosts)
-- across all 6 canonical resources.
function Upkeep.GetResourcePressure(entity, isCommunity)
    if type(entity) ~= "table" then
        return {
            foodRatio = 1, waterRatio = 1, medicalRatio = 1,
            ammoRatio = 1, materialsRatio = 1, weaponsRatio = 1,
            foodDemandBonus = 0, waterDemandBonus = 0,
            medicalDemandBonus = 0, ammoDemandBonus = 0,
            needsFood = false, needsWater = false,
            needsMedical = false, needsAmmo = false,
            starvationHours = 0,
        }
    end
    local res = ensureResources(entity, isCommunity)
    local count = memberCount(entity, isCommunity)
    local targets = {
        food = math.max(12, count * 10),
        water = math.max(12, count * 10),
        medical = math.max(8, count * 5),
        ammo = math.max(10, count * 6),
        materials = math.max(10, count * 6),
        weapons = math.max(6, count * 4),
    }

    local ratios = {}
    for i = 1, #Upkeep.RESOURCE_KEYS do
        local key = Upkeep.RESOURCE_KEYS[i]
        ratios[key] = clamp(finite(res[key], 0) / targets[key], 0, 1)
    end

    local function demandBonus(ratio)
        if ratio >= 0.50 then return 0 end
        return clamp((0.50 - ratio) / 0.50, 0, 1) * Upkeep.MAX_DEMAND_BONUS
    end

    local demandLevel = (ratios.food <= 0.10 or ratios.water <= 0.10) and "critical"
        or ((ratios.food < 0.30 or ratios.water < 0.30
            or ratios.medical < 0.25 or ratios.ammo < 0.25) and "shortage" or "normal")

    return {
        food = res.food,
        water = res.water,
        medical = res.medical,
        ammo = res.ammo,
        materials = res.materials,
        weapons = res.weapons,
        foodRatio = ratios.food,
        waterRatio = ratios.water,
        medicalRatio = ratios.medical,
        ammoRatio = ratios.ammo,
        materialsRatio = ratios.materials,
        weaponsRatio = ratios.weapons,
        foodDemandBonus = demandBonus(ratios.food),
        waterDemandBonus = demandBonus(ratios.water),
        medicalDemandBonus = demandBonus(ratios.medical),
        ammoDemandBonus = demandBonus(ratios.ammo),
        needsFood = ratios.food < 0.45,
        needsWater = ratios.water < 0.45,
        needsMedical = ratios.medical < 0.40,
        needsAmmo = ratios.ammo < 0.40,
        demandLevel = demandLevel,
        starvationHours = finite(entity.starvationHours, 0),
    }
end

local CATEGORY_TO_BUCKET = {
    food = "food",
    water = "water",
    drink = "water",
    beverage = "water",
    liquid = "water",
    medical = "medical",
    medicine = "medical",
    ammo = "ammo",
    ammunition = "ammo",
    weapons = "weapons",
    weapon = "weapons",
    materials = "materials",
    material = "materials",
    building = "materials",
    resource = "materials",
    tool = "materials",
    electronics = "materials",
    container = "materials",
    clothing = "materials",
    literature = "materials",
    misc = "materials",
}

function Upkeep.MapCategoryToBucket(categoryOrBucket)
    local key = string.lower(tostring(categoryOrBucket or ""))
    return CATEGORY_TO_BUCKET[key]
end

function Upkeep.Replenish(entity, categoryOrBucket, amount, isCommunity)
    if type(entity) ~= "table" then return false end
    amount = math.max(0, finite(amount, 0))
    if amount <= 0 then return false end
    local bucket = Upkeep.MapCategoryToBucket(categoryOrBucket)
    if not bucket then return false end
    local res = ensureResources(entity, isCommunity)
    local count = memberCount(entity, isCommunity)
    local cap = Upkeep.GetCap(bucket, count)
    local gainMult = (bucket == "food" or bucket == "water") and 3.0 or 2.0
    res[bucket] = math.min(cap, finite(res[bucket], 0) + amount * gainMult)
    if (bucket == "food" or bucket == "water") and res.food > 5 and res.water > 5 then
        entity.starvationHours = math.max(0, finite(entity.starvationHours, 0) - amount * 4)
    end
    convertSurplusToWealth(entity, res, count, isCommunity)
    return true, bucket
end

-- Deposits an exact 6-bucket yield map (e.g. from RosterPool.ComputeRunYield)
-- into an entity's canonical resources, clamping to soft caps.
function Upkeep.ApplyYield(entity, yieldMap, isCommunity)
    if type(entity) ~= "table" or type(yieldMap) ~= "table" then return false end
    local res = ensureResources(entity, isCommunity)
    local count = memberCount(entity, isCommunity)
    local deposited = {}
    local totalAdded = 0
    for i = 1, #Upkeep.RESOURCE_KEYS do
        local key = Upkeep.RESOURCE_KEYS[i]
        local amt = math.max(0, finite(yieldMap[key], 0))
        if amt > 0 then
            local cap = Upkeep.GetCap(key, count)
            local before = finite(res[key], 0)
            res[key] = math.min(cap, before + amt)
            local actual = math.max(0, res[key] - before)
            deposited[key] = actual
            totalAdded = totalAdded + actual
        else
            deposited[key] = 0
        end
    end
    if res.food >= 8 and res.water >= 8 then
        entity.starvationHours = math.max(0, finite(entity.starvationHours, 0) - 12)
    end
    local surplusWP = convertSurplusToWealth(entity, res, count, isCommunity)
    return totalAdded > 0, {
        deposited = deposited,
        totalAdded = totalAdded,
        surplusWealthGained = surplusWP,
    }
end

Upkeep.IsPlayerOwned = SettlementOps.IsPlayerOwned

return Upkeep
