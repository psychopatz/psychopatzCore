-- Core-owned abstracted resource upkeep for SurvivorWorld groups & communities.
--
-- Single source of truth for hourly food/water consumption, starvation tracking,
-- scarcity pressure calculation, and replenishment. Safe to call from multiple
-- adopters (DynamicTrading, ProjectHoomans) without double-draining because
-- each entity tracks its own `lastUpkeepAt` world-age timestamp.

local Upkeep = {}

Upkeep.VERSION = 1
Upkeep.FOOD_PER_MEMBER_PER_DAY = 0.80
Upkeep.WATER_PER_MEMBER_PER_DAY = 0.60
Upkeep.MIN_DELTA_HOURS = 1.0
Upkeep.GROUP_BASE_FOOD = 30.0
Upkeep.GROUP_BASE_WATER = 30.0
Upkeep.GROUP_BASE_SUPPLIES = 20.0
Upkeep.COMMUNITY_BASE_FOOD = 40.0
Upkeep.COMMUNITY_BASE_WATER = 40.0
Upkeep.COMMUNITY_BASE_SUPPLIES = 25.0
Upkeep.MAX_DEMAND_BONUS = 0.35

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

local function ensureResources(entity, isCommunity)
    if type(entity) ~= "table" then return nil end
    entity.resources = type(entity.resources) == "table" and entity.resources or {}
    if entity.resources.food == nil then
        entity.resources.food = isCommunity and Upkeep.COMMUNITY_BASE_FOOD or Upkeep.GROUP_BASE_FOOD
    end
    if entity.resources.water == nil then
        entity.resources.water = isCommunity and Upkeep.COMMUNITY_BASE_WATER or Upkeep.GROUP_BASE_WATER
    end
    if entity.resources.supplies == nil then
        entity.resources.supplies = isCommunity and Upkeep.COMMUNITY_BASE_SUPPLIES or Upkeep.GROUP_BASE_SUPPLIES
    end
    return entity.resources
end

local function memberCount(entity, isCommunity)
    if type(entity) ~= "table" then return 1 end
    if type(entity.memberActorIDs) == "table" and #entity.memberActorIDs > 0 then
        return #entity.memberActorIDs
    end
    if type(entity.memberIds) == "table" and #entity.memberIds > 0 then
        return #entity.memberIds
    end
    if type(entity.roster) == "table" and #entity.roster > 0 then
        return #entity.roster
    end
    local pop = finite(entity.population or entity.residentCount, isCommunity and 3 or 2)
    return math.max(1, math.floor(pop))
end

function Upkeep.TickEntity(entity, nowHours, isCommunity)
    if type(entity) ~= "table" then return false, "entity_invalid" end
    if entity.status == "COLLAPSED" then return false, "collapsed" end
    nowHours = math.max(0, finite(nowHours, 0))
    local res = ensureResources(entity, isCommunity)
    if entity.lastUpkeepAt == nil then
        entity.lastUpkeepAt = nowHours
        return false, "initialized"
    end
    local deltaHours = nowHours - finite(entity.lastUpkeepAt, nowHours)
    if deltaHours < Upkeep.MIN_DELTA_HOURS then
        return false, "not_due"
    end
    entity.lastUpkeepAt = nowHours

    local count = memberCount(entity, isCommunity)
    local days = deltaHours / 24.0
    local foodDrain = count * Upkeep.FOOD_PER_MEMBER_PER_DAY * days
    local waterDrain = count * Upkeep.WATER_PER_MEMBER_PER_DAY * days

    res.food = math.max(0, finite(res.food, 0) - foodDrain)
    res.water = math.max(0, finite(res.water, 0) - waterDrain)

    if res.food <= 0.01 or res.water <= 0.01 then
        entity.starvationHours = finite(entity.starvationHours, 0) + deltaHours
    else
        entity.starvationHours = math.max(0, finite(entity.starvationHours, 0) - deltaHours)
    end
    return true, {
        deltaHours = deltaHours,
        food = res.food,
        water = res.water,
        supplies = res.supplies,
        starvationHours = entity.starvationHours,
    }
end

function Upkeep.TickGroup(group, nowHours)
    return Upkeep.TickEntity(group, nowHours, false)
end

function Upkeep.TickCommunity(community, nowHours)
    return Upkeep.TickEntity(community, nowHours, true)
end

function Upkeep.TickRegistry(registry, nowHours)
    if type(registry) ~= "table" then
        return { groups = 0, communities = 0, updated = 0 }
    end
    local groupsTicked = 0
    local communitiesTicked = 0
    if type(registry.ListGroups) == "function" then
        for _, group in ipairs(registry:ListGroups() or {}) do
            local changed = Upkeep.TickGroup(group, nowHours)
            if changed then
                groupsTicked = groupsTicked + 1
                if type(registry.UpsertGroup) == "function" then
                    pcall(registry.UpsertGroup, registry, group)
                end
            end
        end
    end
    if type(registry.ListCommunities) == "function" then
        for _, community in ipairs(registry:ListCommunities() or {}) do
            local changed = Upkeep.TickCommunity(community, nowHours)
            if changed then
                communitiesTicked = communitiesTicked + 1
                if type(registry.UpsertCommunity) == "function" then
                    pcall(registry.UpsertCommunity, registry, community)
                end
            end
        end
    end
    return {
        groups = groupsTicked,
        communities = communitiesTicked,
        updated = groupsTicked + communitiesTicked,
    }
end

-- Computes normalized scarcity pressure (0..1 ratios and 0..MAX_DEMAND_BONUS
-- commercial demand boost) so trading/dialogue systems react to real hunger.
function Upkeep.GetResourcePressure(entity, isCommunity)
    if type(entity) ~= "table" then
        return {
            foodRatio = 1,
            waterRatio = 1,
            suppliesRatio = 1,
            foodDemandBonus = 0,
            waterDemandBonus = 0,
            needsFood = false,
            needsWater = false,
        }
    end
    local res = ensureResources(entity, isCommunity)
    local count = memberCount(entity, isCommunity)
    local targetFood = math.max(12, count * 10)
    local targetWater = math.max(12, count * 10)
    local targetSupplies = math.max(10, count * 6)

    local foodRatio = clamp(finite(res.food, 0) / targetFood, 0, 1)
    local waterRatio = clamp(finite(res.water, 0) / targetWater, 0, 1)
    local suppliesRatio = clamp(finite(res.supplies, 0) / targetSupplies, 0, 1)

    local foodBonus = 0
    if foodRatio < 0.50 then
        foodBonus = clamp((0.50 - foodRatio) / 0.50, 0, 1) * Upkeep.MAX_DEMAND_BONUS
    end
    local waterBonus = 0
    if waterRatio < 0.50 then
        waterBonus = clamp((0.50 - waterRatio) / 0.50, 0, 1) * Upkeep.MAX_DEMAND_BONUS
    end

    return {
        food = finite(res.food, 0),
        water = finite(res.water, 0),
        supplies = finite(res.supplies, 0),
        foodRatio = foodRatio,
        waterRatio = waterRatio,
        suppliesRatio = suppliesRatio,
        foodDemandBonus = foodBonus,
        waterDemandBonus = waterBonus,
        needsFood = foodRatio < 0.45,
        needsWater = waterRatio < 0.45,
        starvationHours = finite(entity.starvationHours, 0),
    }
end

function Upkeep.Replenish(entity, category, amount, isCommunity)
    if type(entity) ~= "table" then return false end
    amount = math.max(0, finite(amount, 0))
    if amount <= 0 then return false end
    local res = ensureResources(entity, isCommunity)
    local cat = string.lower(tostring(category or ""))
    if cat == "food" then
        res.food = math.min(200, finite(res.food, 0) + amount * 3.0)
        if res.food > 5 then
            entity.starvationHours = math.max(0, finite(entity.starvationHours, 0) - amount * 4)
        end
        return true
    elseif cat == "water" or cat == "drink" or cat == "beverage" then
        res.water = math.min(200, finite(res.water, 0) + amount * 3.0)
        return true
    elseif cat == "medical" or cat == "resource" or cat == "tool" then
        res.supplies = math.min(200, finite(res.supplies, 0) + amount * 2.0)
        return true
    end
    return false
end

return Upkeep
