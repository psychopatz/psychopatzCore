-- Grounded, deterministic settlement raid & AI-settlement trader barter math.
-- Shared by PsychopatzCore, ProjectHoomans, and DynamicTrading (DTAbstract/DTHoomans).
--
-- Design:
--   * No fake hidden HP: uses real participant combat power + grounded indoor/fortification cover.
--   * 4 graduated raid outcomes (DECISIVE_RAID, CONTESTED_SKIRMISH, REPELLED, TRIBUTE) + 24h cooldown.
--   * Never auto-wipes player-owned bases off-camera (returns PLAYER_BASE_PERIMETER_WARNING).
--   * O(1) AI-settlement <-> Trader barter that can save starving settlements from collapse.

local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"

local Ops = {}

Ops.RAID_COOLDOWN_HOURS = 24.0
Ops.BASE_COVER_MULTIPLIER = 1.20
Ops.MAX_COVER_MULTIPLIER = 1.50
Ops.DECISIVE_RATIO = 1.35
Ops.CONTESTED_RATIO = 0.85
-- Separate abstracted trade-stock cap for Traders/Caravans so restocking via
-- settlement barter or house pit-stop looting never collides with physical
-- character carry-weight / inventory limits.
Ops.TRADER_ABSTRACT_STOCK_CAP = 120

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

function Ops.ComputeFortificationMultiplier(community)
    if type(community) ~= "table" then return Ops.BASE_COVER_MULTIPLIER end
    local bonus = 0
    local fort = clamp(community.fortificationLevel or 0, 0, 1)
    bonus = bonus + fort * 0.20
    local pop = math.max(0, math.floor(finite(community.population or (community.memberIds and #community.memberIds), 0)))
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

local function transferPercent(srcRes, dstRes, frac)
    srcRes = type(srcRes) == "table" and srcRes or {}
    dstRes = type(dstRes) == "table" and dstRes or nil
    local stolen = { food = 0, water = 0, supplies = 0 }
    for _, key in ipairs({ "food", "water", "supplies" }) do
        local avail = math.max(0, finite(srcRes[key], 0))
        local take = math.min(avail, math.floor(avail * frac + 0.5))
        srcRes[key] = math.max(0, avail - take)
        if dstRes then
            dstRes[key] = math.min(200, math.max(0, finite(dstRes[key], 0)) + take)
        end
        stolen[key] = take
    end
    return stolen
end

-- Resolves an off-camera hostile raid against a settlement using real combat power.
-- spec = {
--   attacker = groupTable,
--   community = communityTable,
--   attackerPower = number,
--   defenderPower = number,
--   nowHours = number,
-- }
function Ops.ResolveRaid(spec)
    if type(spec) ~= "table" or type(spec.community) ~= "table" then
        return nil, "invalid_raid_spec"
    end
    local community = spec.community
    local attacker = type(spec.attacker) == "table" and spec.attacker or {}
    local now = finite(spec.nowHours, 0)

    if community.status == "COLLAPSED" then
        return nil, "community_already_collapsed"
    end

    -- Never auto-wipe a player-owned base off-camera; keep player agency intact.
    if Ops.IsPlayerOwned(community) then
        return {
            outcome = "PLAYER_BASE_PERIMETER_WARNING",
            autoResolved = false,
            ratio = 1.0,
            stolen = { food = 0, water = 0, supplies = 0 },
            attackerCasualties = 0,
            defenderCasualties = 0,
        }, "player_base_protected"
    end

    local lastRaidAt = tonumber(community.lastRaidedAt)
    if lastRaidAt ~= nil and (now - lastRaidAt) < Ops.RAID_COOLDOWN_HOURS then
        return nil, "raid_cooldown_active"
    end

    local attPower = math.max(1.0, finite(spec.attackerPower, 10))
    local coverMult = Ops.ComputeFortificationMultiplier(community)
    local rawDefPower = math.max(1.0, finite(spec.defenderPower, 10))
    local defPower = rawDefPower * coverMult

    local roll = 0.90 + seededUnit(
        tostring(attacker.id or "att") .. ":" .. tostring(community.id or "comm") .. ":" .. tostring(math.floor(now))
    ) * 0.20
    local ratio = (attPower * roll) / math.max(1.0, defPower)

    community.resources = type(community.resources) == "table" and community.resources or {}
    local food = finite(community.resources.food, 0)
    local starving = food <= 8 or finite(community.starvationHours, 0) >= 12

    local outcome, stolenFrac, attCas, defCas, shouldFlee
    if starving and ratio >= 1.05 and ratio < Ops.DECISIVE_RATIO then
        outcome = "TRIBUTE"
        stolenFrac = 0.15
        attCas = 0
        defCas = 0
        shouldFlee = false
    elseif ratio >= Ops.DECISIVE_RATIO then
        outcome = "DECISIVE_RAID"
        stolenFrac = 0.30
        attCas = ratio < 1.80 and 1 or 0
        defCas = ratio >= 1.90 and 2 or 1
        shouldFlee = false
    elseif ratio >= Ops.CONTESTED_RATIO then
        outcome = "CONTESTED_SKIRMISH"
        stolenFrac = 0.10
        attCas = 1
        defCas = 1
        shouldFlee = true
    else
        outcome = "REPELLED"
        stolenFrac = 0
        attCas = ratio < 0.55 and 2 or 1
        defCas = 0
        shouldFlee = true
    end

    local stolen = stolenFrac > 0
        and transferPercent(community.resources, attacker.resources, stolenFrac)
        or { food = 0, water = 0, supplies = 0 }

    community.lastRaidedAt = now
    community.lastRaidOutcome = outcome

    return {
        outcome = outcome,
        autoResolved = true,
        ratio = ratio,
        coverMultiplier = coverMult,
        attackerPower = attPower,
        defenderPower = defPower,
        stolen = stolen,
        attackerCasualties = attCas,
        defenderCasualties = defCas,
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

-- O(1) AI-settlement <-> Trader barter on arrival.
-- Delivers food/water to needy settlements (preventing starvation collapse)
-- in exchange for surplus supplies/trade credit. Uses traderGroup.abstractStock
-- (strictly separate from physical carry-weight / inventory caps).
function Ops.ResolveTraderBarter(traderGroup, community, nowHours)
    if type(traderGroup) ~= "table" or type(community) ~= "table" then
        return nil, "invalid_barter_args"
    end
    if community.status == "COLLAPSED" or Ops.IsPlayerOwned(community) then
        return nil, "community_ineligible"
    end
    local now = finite(nowHours, 0)
    local lastTrade = tonumber(community.lastAITradeAt)
    if lastTrade ~= nil and (now - lastTrade) < 6.0 then
        return nil, "trade_cooldown_active"
    end

    community.resources = type(community.resources) == "table" and community.resources or {}
    local food = finite(community.resources.food, 0)
    local water = finite(community.resources.water, 0)
    local supplies = finite(community.resources.supplies, 0)

    local foodNeed = math.max(0, 35 - food)
    local waterNeed = math.max(0, 35 - water)
    if foodNeed < 4 and waterNeed < 4 then
        return {
            traded = false,
            foodDelivered = 0,
            waterDelivered = 0,
            suppliesExchanged = 0,
            savedFromStarvation = false,
        }, "no_shortage"
    end

    local wasStarving = food <= 5 or water <= 5 or finite(community.starvationHours, 0) > 0
    local foodDelivered = math.min(24, math.floor(foodNeed * 0.75 + 0.5))
    local waterDelivered = math.min(20, math.floor(waterNeed * 0.75 + 0.5))
    local suppliesExchanged = math.min(supplies, math.floor((foodDelivered + waterDelivered) * 0.25 + 0.5))

    community.resources.food = food + foodDelivered
    community.resources.water = water + waterDelivered
    community.resources.supplies = math.max(0, supplies - suppliesExchanged)
    community.lastAITradeAt = now

    if community.resources.food >= 10 and community.resources.water >= 10 then
        community.starvationHours = 0
    end

    local restockAdded, stockFull = Ops.AddTraderAbstractStock(
        traderGroup,
        suppliesExchanged + 8,
        "settlement_barter",
        now
    )

    return {
        traded = true,
        foodDelivered = foodDelivered,
        waterDelivered = waterDelivered,
        suppliesExchanged = suppliesExchanged,
        traderStockAdded = restockAdded,
        traderStockFull = stockFull,
        savedFromStarvation = wasStarving and (community.starvationHours or 0) == 0,
    }, "barter_completed"
end

return Ops
