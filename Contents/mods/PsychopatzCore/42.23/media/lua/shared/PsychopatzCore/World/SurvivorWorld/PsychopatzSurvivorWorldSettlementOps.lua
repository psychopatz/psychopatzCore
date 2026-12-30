-- Grounded, deterministic 6-resource settlement raid & AI-settlement trader
-- barter math shared by PsychopatzCore, ProjectHoomans, and DynamicTrading.
--
-- Design:
--   * No fake hidden HP: combat power scales with ammo & weapons reserves plus
--     fortification cover; medical reserves stabilize raid casualties.
--   * 4 graduated raid outcomes (DECISIVE_RAID, CONTESTED_SKIRMISH, REPELLED, TRIBUTE) + 24h cooldown.
--   * Never auto-wipes player-owned bases off-camera (PLAYER_BASE_PERIMETER_WARNING).
--   * O(1) AI-settlement <-> Trader barter across all 6 canonical resource buckets.

local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"

local Ops = {}

Ops.RAID_COOLDOWN_HOURS = 24.0
Ops.BASE_COVER_MULTIPLIER = 1.20
Ops.MAX_COVER_MULTIPLIER = 1.50
Ops.DECISIVE_RATIO = 1.35
Ops.CONTESTED_RATIO = 0.85
Ops.TRADER_ABSTRACT_STOCK_CAP = 120
Ops.MEDICAL_PER_STABILIZED_CASUALTY = 4.0

Ops.RESOURCE_KEYS = {
    "food", "water", "medical", "ammo", "materials", "weapons",
}

local function finite(value, fallback)
    value = tonumber(value)
    if value == nil or value ~= value
        or value == math.huge or value == -math.huge
    then
        return tonumber(fallback) or 0
    end
    return value
end

local function clamp(v, lo, hi)
    return math.max(lo, math.min(hi, finite(v, lo)))
end

local function seededUnit(seedText)
    return (Util.hash(tostring(seedText or "ops")) % 10000) / 10000.0
end

local function emptyBuckets()
    return {
        food = 0, water = 0, medical = 0, ammo = 0, materials = 0, weapons = 0,
    }
end

local function memberCount(entity, fallback)
    if type(entity) ~= "table" then return math.max(1, fallback or 1) end
    if type(entity.memberActorIDs) == "table" and #entity.memberActorIDs > 0 then
        return #entity.memberActorIDs
    end
    if type(entity.memberIds) == "table" and #entity.memberIds > 0 then
        return #entity.memberIds
    end
    return math.max(1, math.floor(finite(entity.population or fallback, 3)))
end

local function bucketCap(bucket, members)
    if bucket == "food" or bucket == "water" then
        return 25 + members * 15
    end
    return 20 + members * 10
end

function Ops.ComputeFortificationMultiplier(community)
    if type(community) ~= "table" then return Ops.BASE_COVER_MULTIPLIER end
    local bonus = 0
    local fort = clamp(community.fortificationLevel or 0, 0, 1)
    bonus = bonus + fort * 0.20
    local pop = memberCount(community, 0)
    if pop >= 6 then
        bonus = bonus + 0.10
    elseif pop >= 4 then
        bonus = bonus + 0.05
    end
    return clamp(Ops.BASE_COVER_MULTIPLIER + bonus, Ops.BASE_COVER_MULTIPLIER, Ops.MAX_COVER_MULTIPLIER)
end

function Ops.IsPlayerOwned(community)
    if type(community) ~= "table" then return false end
    return community.owner == "player"
        or community.isPlayerBase == true
        or community.playerOwned == true
        or community.claimantKey ~= nil
end

local function transferPercent(srcRes, dstRes, frac, dstMembers)
    srcRes = type(srcRes) == "table" and srcRes or {}
    dstRes = type(dstRes) == "table" and dstRes or nil
    local stolen = emptyBuckets()
    local m = math.max(1, dstMembers or 3)
    for i = 1, #Ops.RESOURCE_KEYS do
        local key = Ops.RESOURCE_KEYS[i]
        local avail = math.max(0, finite(srcRes[key], 0))
        local take = math.min(avail, math.floor(avail * frac + 0.5))
        srcRes[key] = math.max(0, avail - take)
        if dstRes and take > 0 then
            local cap = bucketCap(key, m)
            dstRes[key] = math.min(cap, math.max(0, finite(dstRes[key], 0)) + take)
        end
        stolen[key] = take
    end
    return stolen
end

-- Resolves an off-camera hostile raid against a settlement using real combat
-- power, ammo/weapons readiness, medical casualty stabilization, and 6-bucket plunder.
function Ops.ResolveRaid(spec)
    if type(spec) ~= "table" or type(spec.community) ~= "table" then
        return nil, "invalid_raid_spec"
    end
    local community = spec.community
    local attacker = type(spec.attacker) == "table" and spec.attacker or {}
    local now = finite(spec.nowHours, 0)

    if community.status == "COLLAPSED" or community.status == "destroyed" then
        return nil, "community_already_collapsed"
    end

    -- Never auto-wipe a player-owned base off-camera; keep player agency intact.
    if Ops.IsPlayerOwned(community) then
        return {
            outcome = "PLAYER_BASE_PERIMETER_WARNING",
            autoResolved = false,
            ratio = 1.0,
            stolen = emptyBuckets(),
            attackerCasualties = 0,
            defenderCasualties = 0,
            stabilizedCasualties = 0,
        }, "player_base_protected"
    end

    local lastRaidAt = tonumber(community.lastRaidedAt)
    if lastRaidAt ~= nil and (now - lastRaidAt) < Ops.RAID_COOLDOWN_HOURS then
        return nil, "raid_cooldown_active"
    end

    community.resources = type(community.resources) == "table" and community.resources or {}
    local defMembers = memberCount(community, 4)
    local attMembers = memberCount(attacker, 3)

    -- Scale defender combat effectiveness by ammo & weapons reserves.
    local ammoTarget = math.max(8, defMembers * 5)
    local weaponsTarget = math.max(6, defMembers * 3)
    local ammoAvail = math.max(0, finite(community.resources.ammo, ammoTarget))
    local weaponsAvail = math.max(0, finite(community.resources.weapons, weaponsTarget))
    local ammoRatio = clamp(ammoAvail / ammoTarget, 0, 1)
    local weaponsRatio = clamp(weaponsAvail / weaponsTarget, 0, 1)
    local ammoFactor = 0.60 + 0.40 * ammoRatio
    local weaponsFactor = 0.75 + 0.25 * weaponsRatio

    local attPower = math.max(1.0, finite(spec.attackerPower, 10))
    local coverMult = Ops.ComputeFortificationMultiplier(community)
    local rawDefPower = math.max(1.0, finite(spec.defenderPower, 10))
    local defPower = rawDefPower * coverMult * ammoFactor * weaponsFactor

    local roll = 0.90 + seededUnit(
        tostring(attacker.id or "att") .. ":" .. tostring(community.id or "comm") .. ":" .. tostring(math.floor(now))
    ) * 0.20
    local ratio = (attPower * roll) / math.max(1.0, defPower)

    local food = finite(community.resources.food, 0)
    local starving = food <= 8 or finite(community.starvationHours, 0) >= 12

    local outcome, stolenFrac, attCas, rawDefCas, shouldFlee
    if starving and ratio >= 1.05 and ratio < Ops.DECISIVE_RATIO then
        outcome = "TRIBUTE"
        stolenFrac = 0.15
        attCas = 0
        rawDefCas = 0
        shouldFlee = false
    elseif ratio >= Ops.DECISIVE_RATIO then
        outcome = "DECISIVE_RAID"
        stolenFrac = 0.30
        attCas = ratio < 1.80 and 1 or 0
        rawDefCas = ratio >= 1.90 and 2 or 1
        shouldFlee = false
    elseif ratio >= Ops.CONTESTED_RATIO then
        outcome = "CONTESTED_SKIRMISH"
        stolenFrac = 0.10
        attCas = 1
        rawDefCas = 1
        shouldFlee = true
    else
        outcome = "REPELLED"
        stolenFrac = 0
        attCas = ratio < 0.55 and 2 or 1
        rawDefCas = 0
        shouldFlee = true
    end

    -- Spend combat ammo & weapons wear on actual engagements (not bloodless tribute).
    local ammoSpent = 0
    if outcome ~= "TRIBUTE" and community.resources.ammo ~= nil then
        local desiredAmmo = math.max(1, math.floor(defMembers * 1.25 + 0.5))
        ammoSpent = math.min(math.max(0, finite(community.resources.ammo, 0)), desiredAmmo)
        community.resources.ammo = math.max(0, finite(community.resources.ammo, 0) - ammoSpent)
        if community.resources.weapons ~= nil then
            community.resources.weapons = math.max(0, finite(community.resources.weapons, 0) - 0.5)
        end
    end

    -- Spend medical (4 units per casualty) to stabilize wounded defenders.
    local defCas = rawDefCas
    local stabilized = 0
    local medicalSpent = 0
    if rawDefCas > 0 and community.resources.medical ~= nil then
        local medAvail = math.max(0, finite(community.resources.medical, 0))
        while defCas > 0 and medAvail >= Ops.MEDICAL_PER_STABILIZED_CASUALTY do
            medAvail = medAvail - Ops.MEDICAL_PER_STABILIZED_CASUALTY
            medicalSpent = medicalSpent + Ops.MEDICAL_PER_STABILIZED_CASUALTY
            stabilized = stabilized + 1
            defCas = defCas - 1
        end
        community.resources.medical = medAvail
    end

    local stolen = stolenFrac > 0
        and transferPercent(community.resources, attacker.resources, stolenFrac, attMembers)
        or emptyBuckets()

    community.lastRaidedAt = now
    community.lastRaidOutcome = outcome

    return {
        outcome = outcome,
        autoResolved = true,
        ratio = ratio,
        coverMultiplier = coverMult,
        ammoFactor = ammoFactor,
        weaponsFactor = weaponsFactor,
        ammoSpent = ammoSpent,
        medicalSpent = medicalSpent,
        attackerPower = attPower,
        defenderPower = defPower,
        stolen = stolen,
        attackerCasualties = attCas,
        defenderCasualties = defCas,
        stabilizedCasualties = stabilized,
        attackerShouldFlee = shouldFlee,
    }, "raid_resolved"
end

function Ops.AddTraderAbstractStock(traderGroup, units, source, nowHours)
    if type(traderGroup) ~= "table" then return 0, false end
    local stock = type(traderGroup.abstractStock) == "table" and traderGroup.abstractStock or {}
    traderGroup.abstractStock = stock
    local cap = math.max(1, finite(traderGroup.abstractStockCap, Ops.TRADER_ABSTRACT_STOCK_CAP))
    local cur = math.max(0, finite(stock.stockUnits, 0))
    local room = math.max(0, cap - cur)
    local add = math.min(room, math.max(0, finite(units, 0)))
    stock.stockUnits = cur + add
    stock.lastRestockedAt = finite(nowHours, stock.lastRestockedAt or 0)
    stock.lastRestockSource = tostring(source or "barter")
    stock.exemptFromPhysicalCap = true
    return add, stock.stockUnits >= cap
end

-- O(1) AI-settlement <-> Trader barter on arrival across all 6 canonical resources.
-- Delivers needed food, water, medical, ammo, materials, or weapons to settlements
-- in exchange for surplus buckets and trader abstract restock credit.
function Ops.ResolveTraderBarter(traderGroup, community, nowHours)
    if type(traderGroup) ~= "table" or type(community) ~= "table" then
        return nil, "invalid_barter_args"
    end
    if community.status == "COLLAPSED" or community.status == "destroyed"
        or Ops.IsPlayerOwned(community)
    then
        return nil, "community_ineligible"
    end
    local now = finite(nowHours, 0)
    local lastTrade = tonumber(community.lastAITradeAt)
    if lastTrade ~= nil and (now - lastTrade) < 6.0 then
        return nil, "trade_cooldown_active"
    end

    community.resources = type(community.resources) == "table" and community.resources or {}
    local res = community.resources
    local members = memberCount(community, 4)
    local targets = {
        food = math.max(35, members * 10),
        water = math.max(35, members * 10),
        medical = math.max(14, members * 4),
        ammo = math.max(18, members * 5),
        materials = math.max(18, members * 5),
        weapons = math.max(10, members * 3),
    }

    local delivered = emptyBuckets()
    local exchanged = emptyBuckets()
    local totalDelivered = 0
    local totalExchanged = 0
    local wasStarving = finite(res.food, 0) <= 5
        or finite(res.water, 0) <= 5
        or finite(community.starvationHours, 0) > 0

    for i = 1, #Ops.RESOURCE_KEYS do
        local key = Ops.RESOURCE_KEYS[i]
        local cur = math.max(0, finite(res[key], 0))
        local need = math.max(0, targets[key] - cur)
        local minThreshold = (key == "food" or key == "water") and 4 or 3
        if need >= minThreshold then
            local capDeliver = (key == "food") and 24 or ((key == "water") and 20 or 12)
            local give = math.min(capDeliver, math.floor(need * 0.75 + 0.5))
            if give > 0 then
                res[key] = cur + give
                delivered[key] = give
                totalDelivered = totalDelivered + give
            end
        end
    end

    if totalDelivered <= 0 then
        return {
            traded = false,
            delivered = delivered,
            exchanged = exchanged,
            foodDelivered = 0,
            waterDelivered = 0,
            totalDelivered = 0,
            totalExchanged = 0,
            savedFromStarvation = false,
        }, "no_shortage"
    end

    -- Collect surplus from non-shortage buckets as payment.
    local paymentBudget = math.max(1, math.floor(totalDelivered * 0.25 + 0.5))
    for i = 1, #Ops.RESOURCE_KEYS do
        if paymentBudget <= 0 then break end
        local key = Ops.RESOURCE_KEYS[i]
        if delivered[key] == 0 then
            local cur = math.max(0, finite(res[key], 0))
            local keepFloor = math.floor(targets[key] * 0.55)
            if cur > keepFloor then
                local take = math.min(paymentBudget, math.floor(cur - keepFloor))
                if take > 0 then
                    res[key] = math.max(0, cur - take)
                    exchanged[key] = take
                    totalExchanged = totalExchanged + take
                    paymentBudget = paymentBudget - take
                end
            end
        end
    end

    community.lastAITradeAt = now
    if finite(res.food, 0) >= 10 and finite(res.water, 0) >= 10 then
        community.starvationHours = 0
    end

    local restockAdded, stockFull = Ops.AddTraderAbstractStock(
        traderGroup,
        totalExchanged + 8,
        "settlement_barter",
        now
    )

    return {
        traded = true,
        delivered = delivered,
        exchanged = exchanged,
        foodDelivered = delivered.food,
        waterDelivered = delivered.water,
        totalDelivered = totalDelivered,
        totalExchanged = totalExchanged,
        traderStockAdded = restockAdded,
        traderStockFull = stockFull,
        savedFromStarvation = wasStarving and (community.starvationHours or 0) == 0,
    }, "barter_completed"
end

return Ops
