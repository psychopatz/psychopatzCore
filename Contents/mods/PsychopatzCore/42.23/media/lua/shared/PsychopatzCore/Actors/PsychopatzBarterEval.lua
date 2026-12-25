-- Shared, pure survivor barter & squad gear-upgrade evaluator for PsychopatzCore.
--
-- Single reusable mechanism shared by ProjectHoomans (universal survivor barter),
-- DynamicTrading (hygiene/condition checks & caravan squad gear adoption), and
-- future mods:
--   * Hygiene & condition gate (rejects rotten, tainted, poison, waste, broken)
--   * Protected essentials filter (worn gear, weapons, matching ammo, radio,
--     minimum bandages/water/food floor — everything else is tradable surplus)
--   * Live need & gear-upgrade appetite scoring (`UPGRADE`, `URGENT_NEED`,
--     `USEFUL`, `RELUCTANT`, `REFUSED`) with no-arbitrage ceiling (0.92x buy)
--   * Pure item-for-item + modest pocket-cash settlement validation
--   * Shared squad/caravan upgrade recipient scoring (`SelectBestSquadUpgradeRecipient`)
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero math.random).

local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local WeatherDressing = require "PsychopatzCore/Actors/PsychopatzWeatherDressing"
local MarketSenseBridge = require "PsychopatzCore/Actors/PsychopatzLoadoutMarketSenseBridge"

local Eval = {}

Eval.NO_ARBITRAGE_RATIO = 0.92
Eval.MIN_CONDITION_RATIO = 0.15
Eval.UPGRADE_MIN_DELTA_RATIO = 0.15
Eval.MIN_BANDAGE_RESERVE = 2
Eval.MIN_WATER_RESERVE = 1
Eval.MIN_FOOD_RESERVE = 1
Eval.DEFAULT_BASE_MARGIN_BUY = 1.12
Eval.DEFAULT_BASE_MARGIN_SELL = 0.50

local UNIVERSAL_JUNK_TAGS = {
    ["Trade.Unsellable"] = true,
    ["Hazard.Broken"] = true,
    LiquidBlood = true,
    LiquidHairDye = true,
    FoodPetFood = true,
    BrokenWeapon = true,
}

local NOVELTY_TAGS = {
    ["Trade.Novelty"] = true,
}

local STAPLE_TAGS = {
    ["Trade.Staple"] = true,
}

local MEDICAL_PATTERNS = {
    "bandage", "rippedsheets", "disinfectant", "alcohol", "suture", "pills", "medkit", "splint", "gauze",
}
local WATER_PATTERNS = { "waterbottle", "waterpopbottle", "canteen" }
local FOOD_PATTERNS = { "tinned", "canned", "crisps", "granola", "jerky", "beans", "soup", "tuna", "sardines", "peanuts", "chocolate", "apple", "cabbage", "carrot", "potato" }
local RADIO_PATTERNS = { "walkietalkie", "hamradio" }

local function safeNum(val, fallback)
    local n = tonumber(val)
    if n == nil or n ~= n or n == math.huge or n == -math.huge then
        return fallback or 0
    end
    return n
end

local function clamp(val, lo, hi)
    local n = safeNum(val, lo)
    if n < lo then return lo end
    if n > hi then return hi end
    return n
end

local function safeCall(obj, method)
    if obj == nil then return nil end
    local fn = obj[method]
    if type(fn) ~= "function" then return nil end
    local ok, val = pcall(fn, obj)
    if not ok then return nil end
    return val
end

local function matchesPatterns(fullType, patterns)
    local low = string.lower(tostring(fullType or ""))
    for i = 1, #patterns do
        if string.find(low, patterns[i], 1, true) ~= nil then return true end
    end
    return false
end

local function marketSenseDetails(fullType, inventoryItem)
    local ms = rawget(_G, "MarketSense")
    if type(ms) ~= "table" then return nil end
    if inventoryItem ~= nil and type(ms.GetPriceDetailsForInstance) == "function" then
        local ok, det = pcall(ms.GetPriceDetailsForInstance, fullType, inventoryItem, false)
        if ok and type(det) == "table" then return det end
    end
    if type(ms.GetPriceDetails) == "function" then
        local ok, det = pcall(ms.GetPriceDetails, fullType, false)
        if ok and type(det) == "table" then return det end
    end
    return nil
end

local function marketSenseTags(fullType)
    local ms = rawget(_G, "MarketSense")
    if type(ms) == "table" and type(ms.GetTags) == "function" then
        local ok, info = pcall(ms.GetTags, fullType)
        if ok and type(info) == "table" then return info end
    end
    return nil
end

local function hasTagInList(list, tagSet)
    if type(list) ~= "table" then return false end
    for i = 1, #list do
        if tagSet[tostring(list[i] or "")] == true then return true end
    end
    return false
end

-- Resolves intrinsic item price via MarketSense (or deterministic fallback in headless mode).
function Eval.ResolveIntrinsicPrice(fullType, inventoryItem, fallbackPrice)
    local ft = Util.text(fullType, nil)
    if not ft then return 0, "item_required" end
    if ft == "Base.Money" or ft == "Base.MoneyBundle" then
        return 0, "currency_not_tradeable"
    end
    local det = marketSenseDetails(ft, inventoryItem)
    if det and tonumber(det.price) and tonumber(det.price) >= 1 then
        return math.floor(tonumber(det.price) + 0.5), "marketsense", det
    end
    local ms = rawget(_G, "MarketSense")
    if type(ms) == "table" and type(ms.GetPrice) == "function" then
        local ok, p = pcall(ms.GetPrice, ft, inventoryItem)
        if ok and tonumber(p) and tonumber(p) >= 1 then
            return math.floor(tonumber(p) + 0.5), "marketsense"
        end
    end
    local fb = math.floor(safeNum(fallbackPrice, 0))
    if fb >= 1 then return fb, "fallback" end
    return 0, "price_unavailable"
end

-- Stage 1 shared hygiene & condition check (reusable across DT & Hoomans).
function Eval.CheckHygieneAndCondition(fullType, itemObj, options)
    options = type(options) == "table" and options or {}
    local ft = Util.text(fullType, nil)
    if not ft then return false, "item_required" end
    if ft == "Base.Money" or ft == "Base.MoneyBundle" then
        return false, "currency_not_tradeable"
    end
    if ft == "Base.IDcard" or ft == "Base.Necklace_DogTag" then
        return false, "personal_identity_item"
    end

    if itemObj ~= nil then
        if safeCall(itemObj, "isRotten") == true
            or (type(itemObj) == "table" and (itemObj.rotten == true or (type(itemObj.itemState) == "table" and itemObj.itemState.rotten == true)))
        then
            return false, "spoiled"
        end
        if safeCall(itemObj, "isPoison") == true
            or (type(itemObj) == "table" and (itemObj.poison == true or (type(itemObj.itemState) == "table" and itemObj.itemState.poison == true)))
        then
            return false, "poisonous"
        end
        local fc = safeCall(itemObj, "getFluidContainer")
        if fc and safeCall(fc, "isTainted") == true then
            return false, "tainted"
        end
        if type(itemObj) == "table" and (itemObj.tainted == true
            or (type(itemObj.itemState) == "table" and itemObj.itemState.tainted == true))
        then
            return false, "tainted"
        end
        local cond = safeCall(itemObj, "getCondition")
            or (type(itemObj) == "table" and (itemObj.cond or itemObj.condition))
        local condMax = safeCall(itemObj, "getConditionMax")
            or (type(itemObj) == "table" and itemObj.conditionMax)
        if tonumber(cond) ~= nil and tonumber(condMax) ~= nil and tonumber(condMax) > 0 then
            local ratio = tonumber(cond) / tonumber(condMax)
            local floor = tonumber(options.minConditionRatio) or Eval.MIN_CONDITION_RATIO
            if ratio < floor and options.allowSalvage ~= true then
                return false, "too_damaged"
            end
        end
    end

    local tagInfo = marketSenseTags(ft)
    if tagInfo then
        if hasTagInList(tagInfo.expandedTags, UNIVERSAL_JUNK_TAGS)
            or hasTagInList(tagInfo.tags, UNIVERSAL_JUNK_TAGS)
        then
            if options.allowSalvage ~= true then
                return false, "unusable_junk"
            end
        end
    end

    return true, "ok"
end

-- Computes an item's functional utility scores for upgrade comparison.
function Eval.ScoreBag(fullType, item)
    local ft = Util.text(fullType, type(item) == "table" and (item.fullType or item.type) or nil)
    if not ft then return 0 end
    local scriptItem = MarketSenseBridge.FindScriptItem(ft)
    local rawCap = type(item) == "table" and (item.maxWeight or item.capacity) or nil
    local cap = tonumber(rawCap)
    if cap == nil or cap <= 0 then
        cap = safeNum(safeCall(item, "getCapacity") or safeCall(item, "getMaxCapacity")
            or safeCall(scriptItem, "getCapacity"), 0)
    end
    if cap <= 0 then return 0 end
    local rawRed = type(item) == "table" and item.weightReduction or nil
    local red = tonumber(rawRed)
    if red == nil then
        red = safeNum(safeCall(item, "getWeightReduction")
            or safeCall(scriptItem, "getWeightReduction"), 0)
    end
    if red > 1 then red = red / 100.0 end
    red = clamp(red, 0, 0.99)
    return (cap * (1.0 + red)) + (red * 2.0)
end

function Eval.ScoreArmor(fullType, item)
    local ft = Util.text(fullType, type(item) == "table" and (item.fullType or item.type) or nil)
    if not ft then return 0 end
    if Eval.ScoreBag(ft, item) > 0 then return 0 end
    local scriptItem = MarketSenseBridge.FindScriptItem(ft)
    local bite = safeNum(type(item) == "table" and item.biteDefense
        or safeCall(item, "getBiteDefense") or safeCall(scriptItem, "getBiteDefense"), 0)
    local scratch = safeNum(type(item) == "table" and item.scratchDefense
        or safeCall(item, "getScratchDefense") or safeCall(scriptItem, "getScratchDefense"), 0)
    local bullet = safeNum(type(item) == "table" and item.bulletDefense
        or safeCall(item, "getBulletDefense") or safeCall(scriptItem, "getBulletDefense"), 0)
    if bite <= 0 and scratch <= 0 and bullet <= 0 then return 0 end
    local cond = safeNum(type(item) == "table" and (item.cond or item.condition)
        or safeCall(item, "getCondition"), 10)
    local condMax = math.max(1, safeNum(type(item) == "table" and item.conditionMax
        or safeCall(item, "getConditionMax") or safeCall(scriptItem, "getConditionMax"), 10))
    local condFactor = clamp(cond / condMax, 0.25, 1.0)
    return ((bite * 1.4) + (scratch * 1.0) + (bullet * 0.9)) * condFactor
end

function Eval.ScoreWeapon(fullType, item, skillLevel)
    local ft = Util.text(fullType, type(item) == "table" and (item.fullType or item.type) or nil)
    if not ft then return 0 end
    local scriptItem = MarketSenseBridge.FindScriptItem(ft)
    local isWeapon = (type(item) == "table" and (item.isWeapon == true or item.maxDamage ~= nil))
        or (safeCall(item, "IsWeapon") == true)
        or (scriptItem and tostring(safeCall(scriptItem, "getTypeString") or "") == "Weapon")
    if not isWeapon then return 0 end
    local minDmg = safeNum(type(item) == "table" and item.minDamage
        or safeCall(item, "getMinDamage") or safeCall(scriptItem, "getMinDamage"), 0)
    local maxDmg = safeNum(type(item) == "table" and item.maxDamage
        or safeCall(item, "getMaxDamage") or safeCall(scriptItem, "getMaxDamage"), 0)
    if maxDmg <= 0 then return 0 end
    local range = safeNum(type(item) == "table" and item.maxRange
        or safeCall(item, "getMaxRange") or safeCall(scriptItem, "getMaxRange"), 1.0)
    local crit = safeNum(type(item) == "table" and item.critChance
        or safeCall(item, "getCriticalChance") or safeCall(scriptItem, "getCriticalChance"), 0)
    local cond = safeNum(type(item) == "table" and (item.cond or item.condition)
        or safeCall(item, "getCondition"), 10)
    local condMax = math.max(1, safeNum(type(item) == "table" and item.conditionMax
        or safeCall(item, "getConditionMax") or safeCall(scriptItem, "getConditionMax"), 10))
    if cond <= 0 then return 0 end
    local condFactor = clamp(cond / condMax, 0.25, 1.0)
    local lvl = math.max(0, safeNum(skillLevel, 0))
    return (((minDmg + maxDmg) * 5.0) + (range * 1.5) + (crit * 0.1)) * condFactor * (1.0 + lvl * 0.12)
end

local function itemCategoryKind(fullType)
    local tagInfo = marketSenseTags(fullType)
    local cat = tagInfo and string.lower(tostring(tagInfo.category or "")) or ""
    if cat == "medical" or matchesPatterns(fullType, MEDICAL_PATTERNS) then return "medical" end
    if cat == "beverage" or matchesPatterns(fullType, WATER_PATTERNS) then return "water" end
    if cat == "food" or matchesPatterns(fullType, FOOD_PATTERNS) then return "food" end
    if matchesPatterns(fullType, RADIO_PATTERNS) then return "radio" end
    return cat ~= "" and cat or "misc"
end

-- Computes protected-essential item IDs for an actor's real inventory so
-- survivor barter ONLY exposes genuine surplus (including scavenged loot!).
local function compareItemsById(a, b)
    return tostring(a.id or a.itemId or "") < tostring(b.id or b.itemId or "")
end

function Eval.PartitionSurplus(itemsList, options)
    options = type(options) == "table" and options or {}
    local minBandages = math.max(0, math.floor(tonumber(options.minBandages) or Eval.MIN_BANDAGE_RESERVE))
    local minWater = math.max(0, math.floor(tonumber(options.minWater) or Eval.MIN_WATER_RESERVE))
    local minFood = math.max(0, math.floor(tonumber(options.minFood) or Eval.MIN_FOOD_RESERVE))
    local primaryAmmoType = Util.text(options.primaryAmmoType, nil)

    local protected = {}
    local surplus = {}
    local medKept, waterKept, foodKept = 0, 0, 0

    local ordered = {}
    for _, item in pairs(itemsList or {}) do
        if type(item) == "table" then
            ordered[#ordered + 1] = item
        end
    end
    PCUtil.sort(ordered, compareItemsById)

    for i = 1, #ordered do
        local item = ordered[i]
        local id = tostring(item.id or item.itemId or i)
        local ft = tostring(item.fullType or item.type or "")
        local qty = math.max(1, math.floor(tonumber(item.stack or item.quantity) or 1))
        local kind = itemCategoryKind(ft)

        local isProtected = item.wornSlot ~= nil
            or item.equipSlot ~= nil
            or item.equippedSlot ~= nil
            or item.attachedSlot ~= nil
            or item.fav == true
            or item.interactionLocked == true
            or item.templateKey == "tmpl:weapon:0"
            or item.templateKey == "tmpl:weapon:reserve"
            or ft == "Base.Money"
            or ft == "Base.MoneyBundle"
            or ft == "Base.IDcard"
            or ft == "Base.Necklace_DogTag"
            or kind == "radio"
            or (primaryAmmoType ~= nil and ft == primaryAmmoType)

        if isProtected then
            protected[id] = true
        else
            local reserveNeed = 0
            if kind == "medical" and medKept < minBandages then
                reserveNeed = math.min(qty, minBandages - medKept)
                medKept = medKept + reserveNeed
            elseif kind == "water" and waterKept < minWater then
                reserveNeed = math.min(qty, minWater - waterKept)
                waterKept = waterKept + reserveNeed
            elseif kind == "food" and foodKept < minFood then
                reserveNeed = math.min(qty, minFood - foodKept)
                foodKept = foodKept + reserveNeed
            end
            local tradableQty = qty - reserveNeed
            if tradableQty <= 0 then
                protected[id] = true
            else
                surplus[#surplus + 1] = {
                    itemId = id,
                    fullType = ft,
                    quantity = tradableQty,
                    totalQuantity = qty,
                    item = item,
                }
            end
        end
    end
    return surplus, protected
end

-- Evaluates how much an everyday survivor (or squad) wants a player-offered item.
-- Returns { accepted, tier, buybackMargin, unitPrice, tagText, reason, isUpgrade, isUrgentNeed }.
function Eval.EvaluateSurvivorOffer(actorState, fullType, itemObj, options)
    options = type(options) == "table" and options or {}
    actorState = type(actorState) == "table" and actorState or {}

    local okHygiene, hygieneReason = Eval.CheckHygieneAndCondition(fullType, itemObj, options)
    if not okHygiene then
        return {
            accepted = false,
            tier = "REFUSED",
            unitPrice = 0,
            refused = true,
            refusedReason = hygieneReason,
        }
    end

    local intrinsic, priceSrc = Eval.ResolveIntrinsicPrice(fullType, itemObj, options.fallbackPrice)
    if intrinsic <= 0 then
        return {
            accepted = false,
            tier = "REFUSED",
            unitPrice = 0,
            refused = true,
            refusedReason = priceSrc or "no_value",
        }
    end

    -- Check real remaining carry capacity (unless offering a strictly better bag!).
    local bagScore = Eval.ScoreBag(fullType, itemObj)
    local curBagScore = safeNum(actorState.currentBagScore, 0)
    local isBagUpgrade = bagScore > 0 and bagScore > curBagScore * (1.0 + Eval.UPGRADE_MIN_DELTA_RATIO)

    local itemWeight = safeNum(options.itemWeight
        or safeCall(itemObj, "getActualWeight")
        or safeCall(itemObj, "getWeight"), 0.5)
    local freeWeight = actorState.freeCarryWeight ~= nil and safeNum(actorState.freeCarryWeight, 999) or 999
    if not isBagUpgrade and itemWeight > freeWeight + 0.01 then
        return {
            accepted = false,
            tier = "REFUSED",
            unitPrice = 0,
            refused = true,
            refusedReason = "Pack's full",
        }
    end

    local kind = itemCategoryKind(fullType)
    local needs = type(actorState.needs) == "table" and actorState.needs or {}
    local isUrgentNeed = false
    local needReason = nil

    if kind == "medical" and (needs.bleeding == true or needs.wounded == true or safeNum(needs.bandageCount, 2) < 1) then
        isUrgentNeed = true
        needReason = "Desperately needs meds"
    elseif kind == "food" and (safeNum(needs.hunger, 0) >= 0.45 or safeNum(needs.foodCount, 2) < 1) then
        isUrgentNeed = true
        needReason = "Hungry - needs food"
    elseif kind == "water" and (safeNum(needs.thirst, 0) >= 0.45 or safeNum(needs.waterCount, 1) < 1) then
        isUrgentNeed = true
        needReason = "Thirsty - needs water"
    end

    -- Check weather gear need (cold/rain) using Core WeatherDressing profile.
    local weatherBand = tostring(actorState.weatherBand or WeatherDressing.GetBand() or "NORMAL")
    local clothProf = WeatherDressing.GetClothingProfile(fullType)
    local isWeatherUpgrade = false
    if clothProf and weatherBand == WeatherDressing.BAND_COLD
        and clothProf.insulation >= 0.50
        and safeNum(actorState.clothingInsulation, 0.5) < 0.55
    then
        isWeatherUpgrade = true
        needReason = "Needs winter warmth"
    elseif clothProf and weatherBand == WeatherDressing.BAND_RAIN
        and clothProf.waterRes >= 0.50
        and safeNum(actorState.clothingWaterRes, 0.5) < 0.50
    then
        isWeatherUpgrade = true
        needReason = "Needs rain gear"
    end

    local weaponScore = Eval.ScoreWeapon(fullType, itemObj, actorState.weaponSkillLevel)
    local curWeaponScore = safeNum(actorState.currentWeaponScore, 0)
    local isWeaponUpgrade = weaponScore > 0 and (
        curWeaponScore <= 0
        or weaponScore > curWeaponScore * (1.0 + Eval.UPGRADE_MIN_DELTA_RATIO)
    )

    local armorScore = Eval.ScoreArmor(fullType, itemObj)
    local curArmorScore = safeNum(actorState.currentArmorScore, 0)
    local isArmorUpgrade = armorScore > 0 and armorScore > curArmorScore * (1.0 + Eval.UPGRADE_MIN_DELTA_RATIO)

    local isAmmoMatch = actorState.primaryAmmoType ~= nil
        and tostring(actorState.primaryAmmoType) == tostring(fullType)

    local isUpgrade = isBagUpgrade or isWeaponUpgrade or isArmorUpgrade or isWeatherUpgrade
    local tier = "ACCEPTED"
    local margin = Eval.DEFAULT_BASE_MARGIN_SELL
    local tagText = nil
    local reason = nil

    local tagInfo = marketSenseTags(fullType)
    local isNoveltyItem = tagInfo ~= nil and (
        hasTagInList(tagInfo.expandedTags, NOVELTY_TAGS)
        or hasTagInList(tagInfo.tags, NOVELTY_TAGS)
    )
    local isStapleItem = tagInfo ~= nil and (
        hasTagInList(tagInfo.expandedTags, STAPLE_TAGS)
        or hasTagInList(tagInfo.tags, STAPLE_TAGS)
    )

    if isUrgentNeed then
        tier = "URGENT_NEED"
        margin = 0.85
        tagText = "Urgent Need"
        reason = needReason
    elseif isUpgrade then
        tier = "UPGRADE"
        margin = 0.78
        tagText = isBagUpgrade and "Bag Upgrade"
            or (isWeaponUpgrade and "Weapon Upgrade")
            or (isWeatherUpgrade and "Weather Gear")
            or "Gear Upgrade"
        reason = needReason or ("Better than current " .. string.lower(tagText))
    elseif isAmmoMatch then
        tier = "PREFERRED"
        margin = 0.70
        tagText = "Ammo Match"
        reason = "Matches equipped firearm"
    elseif isNoveltyItem then
        tier = "RELUCTANT"
        margin = 0.25
        tagText = "Novelty"
        reason = "Low survival utility"
    elseif kind == "medical" or kind == "food" or kind == "water" or isStapleItem then
        tier = "ACCEPTED"
        margin = 0.55
        tagText = "Supplies"
    else
        tier = "RELUCTANT"
        margin = 0.35
        tagText = "Low Interest"
    end

    local relBonus = clamp(safeNum(actorState.relationshipModifier, 0), -0.15, 0.15)
    local buyPrice = math.max(1, math.floor(intrinsic * (Eval.DEFAULT_BASE_MARGIN_BUY - relBonus * 0.5) + 0.5))
    local maxSell = math.max(1, math.floor(buyPrice * Eval.NO_ARBITRAGE_RATIO))
    local sellPrice = math.max(1, math.min(maxSell, math.floor(intrinsic * (margin + relBonus * 0.4) + 0.5)))

    return {
        accepted = true,
        tier = tier,
        unitPrice = sellPrice,
        buyReferencePrice = buyPrice,
        intrinsicPrice = intrinsic,
        priceTagText = tagText,
        priceTooltip = reason,
        isUpgrade = isUpgrade,
        isBagUpgrade = isBagUpgrade,
        isWeaponUpgrade = isWeaponUpgrade,
        isArmorUpgrade = isArmorUpgrade,
        isWeatherUpgrade = isWeatherUpgrade,
        isUrgentNeed = isUrgentNeed,
    }
end

-- Computes deterministic modest pocket cash ($0..$80) for an everyday survivor.
function Eval.DerivePocketCash(seed, role, worldAgeHours)
    local days = math.max(0, safeNum(worldAgeHours, 0)) / 24
    local ageScale = clamp(1.0 - (days / 180) * 0.55, 0.45, 1.0)
    local r = string.lower(tostring(role or "civilian"))
    local maxCash = (r == "leader" or r == "quartermaster" or r == "trader") and 80
        or (r == "guard" or r == "medic" or r == "mechanic") and 55
        or 35
    local roll = Util.hash(tostring(seed or "npc") .. ":pocket_cash") % (maxCash + 1)
    return math.floor(roll * ageScale)
end

-- Shared squad/caravan gear-pooling selector: picks the squad member who gets
-- the largest positive upgrade delta from an incoming bag, armor, or weapon.
function Eval.SelectBestSquadUpgradeRecipient(members, fullType, itemObj, options)
    if type(members) ~= "table" or #members == 0 then return nil, 0, nil end
    options = type(options) == "table" and options or {}
    local minDeltaRatio = tonumber(options.minDeltaRatio) or Eval.UPGRADE_MIN_DELTA_RATIO

    local bagScore = Eval.ScoreBag(fullType, itemObj)
    local armorScore = Eval.ScoreArmor(fullType, itemObj)
    local kind = bagScore > 0 and "bag" or (armorScore > 0 and "armor" or "weapon")

    local bestMember = nil
    local bestDelta = 0
    local bestID = nil

    for i = 1, #members do
        local m = members[i]
        if type(m) == "table" and m.alive ~= false and m.locked ~= true then
            local candScore = 0
            local curScore = 0
            if kind == "bag" then
                candScore = bagScore
                curScore = safeNum(m.currentBagScore, 0)
            elseif kind == "armor" then
                candScore = armorScore
                curScore = safeNum(m.currentArmorScore, 0)
            else
                candScore = Eval.ScoreWeapon(fullType, itemObj, m.weaponSkillLevel)
                curScore = safeNum(m.currentWeaponScore, 0)
            end

            local threshold = curScore > 0 and (curScore * (1.0 + minDeltaRatio)) or 0.01
            if candScore > threshold then
                local delta = candScore - curScore
                local id = tostring(m.id or m.actorId or i)
                if bestMember == nil or delta > bestDelta or (delta == bestDelta and id < tostring(bestID)) then
                    bestMember = m
                    bestDelta = delta
                    bestID = id
                end
            end
        end
    end

    return bestMember, bestDelta, bestMember and kind or nil
end

return Eval
