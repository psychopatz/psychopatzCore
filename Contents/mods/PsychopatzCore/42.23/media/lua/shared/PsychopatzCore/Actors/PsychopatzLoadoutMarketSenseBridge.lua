-- Optional, hardened MarketSense modded-item sampling bridge for NPC loadouts.
--
-- Six safety gates prevent broken Workshop mods from ever breaking NPCs:
--   1. Core sandbox kill-switch (`UseModdedNPCLoadouts`) & optional MarketSense
--      presence / non-blocking `IsCatalogReady()` cold-start guard.
--   2. ScriptManager `FindItem` existence & mechanical kind check (zero Java
--      InventoryItem allocations).
--   3. Unsafe/gimmick quarantine (explosives, broken weapons, waste, pet food,
--      blood/hair-dye, zero-damage props, blacklisted items/mods).
--   4. Firearm ammo + magazine verification & automatic grant synthesis
--      (ammo-less broken modded guns are rejected before entering the pool).
--   5. Per-pool rarity, price, and mechanical class gating.
--   6. Revision-keyed candidate cache (invalidates automatically when MarketSense
--      catalog, Economy Studio policy, or LoadoutPools revision changes).
--
-- Kahlua2-safe Lua 5.1.

local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local LoadoutConfig = require "PsychopatzCore/Actors/PsychopatzLoadoutConfig"
local LoadoutPools = require "PsychopatzCore/Actors/PsychopatzLoadoutPools"

local Bridge = {}

Bridge.MAX_CACHED_PER_POOL = 64
Bridge.SAMPLE_LIMIT = 96

local UNSAFE_TAGS = {
    WeaponExplosive = true,
    BrokenWeapon = true,
    ["Trade.Unsellable"] = true,
    ["Trade.Novelty"] = true,
    ["Hazard.Explosive"] = true,
    ["Hazard.Broken"] = true,
    LiquidBlood = true,
    LiquidHairDye = true,
    FoodPetFood = true,
    Smoking = false,
}

local cacheByPool = {}

local function safeMethod(obj, name)
    if obj == nil then return nil end
    local fn = obj[name]
    if type(fn) ~= "function" then return nil end
    local ok, val = pcall(fn, obj)
    if not ok then return nil end
    return val
end

local function scriptManager()
    if type(getScriptManager) == "function" then
        local ok, sm = pcall(getScriptManager)
        if ok and sm then return sm end
    end
    local smClass = rawget(_G, "ScriptManager")
    if type(smClass) == "table" and smClass.instance then
        return smClass.instance
    end
    return nil
end

function Bridge.FindScriptItem(fullType)
    if type(fullType) ~= "string" or fullType == "" then return nil end
    local sm = scriptManager()
    if not sm then return nil end
    if type(sm.FindItem) == "function" then
        local ok, item = pcall(sm.FindItem, sm, fullType)
        if ok and item then return item end
    end
    if type(sm.getItem) == "function" then
        local ok, item = pcall(sm.getItem, sm, fullType)
        if ok and item then return item end
    end
    return nil
end

-- Canonicalizes Build 42 ItemKey objects or fullType strings into a Module.Type string.
local function itemKeyString(raw)
    if raw == nil then return nil end
    if type(raw) == "string" then
        local trimmed = Util.text(raw, nil)
        return trimmed
    end
    local keyStr = safeMethod(raw, "getFullType")
        or safeMethod(raw, "toString")
        or tostring(raw)
    return Util.text(keyStr, nil)
end

local function resolveScriptAmmoType(scriptItem)
    local raw = safeMethod(scriptItem, "getAmmoType")
    local ft = itemKeyString(raw)
    if not ft then return nil end
    if not string.find(ft, ".", 1, true) then
        ft = "Base." .. ft
    end
    return ft
end

local function resolveScriptMagazineType(scriptItem)
    local raw = safeMethod(scriptItem, "getMagazineType")
    local ft = itemKeyString(raw)
    if not ft then return nil end
    if not string.find(ft, ".", 1, true) then
        ft = "Base." .. ft
    end
    return ft
end

local function isRangedScriptItem(scriptItem)
    local ranged = safeMethod(scriptItem, "isRanged")
    if ranged ~= nil then return ranged == true end
    local ammo = resolveScriptAmmoType(scriptItem)
    return ammo ~= nil
end

local function isWeaponScriptItem(scriptItem)
    local typeStr = string.lower(tostring(
        safeMethod(scriptItem, "getTypeString")
            or safeMethod(scriptItem, "getType")
            or ""
    ))
    if typeStr == "weapon" then return true end
    local maxDmg = tonumber(safeMethod(scriptItem, "getMaxDamage")) or 0
    return maxDmg > 0
end

local function isShotgunScriptItem(fullType, scriptItem)
    local proj = tonumber(safeMethod(scriptItem, "getProjectileCount")) or 1
    if proj > 1 then return true end
    local lower = string.lower(tostring(fullType or ""))
    if string.find(lower, "shotgun", 1, true) ~= nil then return true end
    local ammo = string.lower(tostring(resolveScriptAmmoType(scriptItem) or ""))
    return string.find(ammo, "shell", 1, true) ~= nil
end

local function isTwoHandedScriptItem(scriptItem)
    if safeMethod(scriptItem, "isTwoHandWeapon") == true then return true end
    if safeMethod(scriptItem, "isRequiresEquippedBothHands") == true then return true end
    local swing = string.lower(tostring(safeMethod(scriptItem, "getSwingAnim") or ""))
    return swing == "rifle" or swing == "heavy" or swing == "spear"
end

local function hasAnyUnsafeTag(entry, excludeTags)
    local lists = { entry.expandedTags, entry.tags }
    for l = 1, 2 do
        local list = lists[l]
        if type(list) == "table" then
            for i = 1, #list do
                local tag = tostring(list[i] or "")
                if UNSAFE_TAGS[tag] == true then return true end
                if type(excludeTags) == "table" and excludeTags[tag] == true then
                    return true
                end
            end
        end
    end
    return false
end

local function matchesAnyTag(entry, requiredTags)
    if type(requiredTags) ~= "table" or #requiredTags == 0 then return true end
    local lists = { entry.expandedTags, entry.tags }
    for l = 1, 2 do
        local list = lists[l]
        if type(list) == "table" then
            for i = 1, #list do
                local tag = tostring(list[i] or "")
                for r = 1, #requiredTags do
                    if tag == requiredTags[r] then return true end
                end
            end
        end
    end
    return false
end

local function isExcludedRarity(entry, excludeRarities)
    if type(excludeRarities) ~= "table" or #excludeRarities == 0 then
        return false
    end
    for i = 1, #excludeRarities do
        local want = tostring(excludeRarities[i] or "")
        local prefixed = string.find(want, ".", 1, true) and want or ("Rarity." .. want)
        if tostring(entry.rarity or "") == want then return true end
        local lists = { entry.expandedTags, entry.tags }
        for l = 1, 2 do
            local list = lists[l]
            if type(list) == "table" then
                for j = 1, #list do
                    if list[j] == want or list[j] == prefixed then return true end
                end
            end
        end
    end
    return false
end

-- Validates a single candidate item against ScriptManager + pool rules and
-- returns a normalized LoadoutPools entry (with auto-synthesized ammo & mag
-- grants for firearms) or nil, reason.
function Bridge.ValidateCandidate(entry, poolSpec)
    if type(entry) ~= "table" then return nil, "entry_required" end
    local ft = Util.text(entry.fullType, nil)
    if not ft then return nil, "full_type_required" end
    if LoadoutPools.IsItemBlacklisted(ft) then return nil, "item_blacklisted" end
    if LoadoutPools.IsModBlacklisted(entry.sourceModId) then return nil, "mod_blacklisted" end

    local msSpec = type(poolSpec) == "table" and poolSpec.marketSense or nil
    if type(msSpec) ~= "table" then return nil, "no_marketsense_spec" end

    if hasAnyUnsafeTag(entry, msSpec.excludeTags) then
        return nil, "unsafe_tag"
    end
    if isExcludedRarity(entry, msSpec.excludeRarities) then
        return nil, "excluded_rarity"
    end
    if not matchesAnyTag(entry, msSpec.anyTags) then
        return nil, "tag_mismatch"
    end

    local scriptItem = Bridge.FindScriptItem(ft)
    local hasSM = scriptManager() ~= nil
    if hasSM and not scriptItem then
        return nil, "script_item_missing"
    end

    local kind = tostring(poolSpec.kind or "generic")
    local grants = {}

    if kind == "melee" then
        if scriptItem then
            if not isWeaponScriptItem(scriptItem) then return nil, "not_weapon" end
            if isRangedScriptItem(scriptItem) then return nil, "is_ranged" end
            if safeMethod(scriptItem, "isUseSelf") == true then return nil, "thrown_or_self" end
            local maxDmg = tonumber(safeMethod(scriptItem, "getMaxDamage")) or 0
            local minDmgReq = tonumber(msSpec.minMaxDamage) or 0.35
            if maxDmg < minDmgReq then return nil, "damage_too_low" end
        end
    elseif kind == "ranged" then
        if not scriptItem then
            -- Never admit an unverified modded firearm without ScriptItem ammo proof.
            return nil, "firearm_script_required"
        end
        if not isWeaponScriptItem(scriptItem) or not isRangedScriptItem(scriptItem) then
            return nil, "not_firearm"
        end
        local firearmClass = tostring(msSpec.firearmClass or "any")
        local isShotgun = isShotgunScriptItem(ft, scriptItem)
        local isTwoHand = isTwoHandedScriptItem(scriptItem)
        if firearmClass == "sidearm" and (isShotgun or isTwoHand) then
            return nil, "not_sidearm"
        elseif firearmClass == "shotgun" and not isShotgun then
            return nil, "not_shotgun"
        elseif firearmClass == "rifle" and (isShotgun or not isTwoHand) then
            return nil, "not_rifle"
        end

        local ammoType = resolveScriptAmmoType(scriptItem)
        if not ammoType or not Bridge.FindScriptItem(ammoType) then
            return nil, "ammo_script_missing"
        end
        local maxAmmo = math.max(1, math.floor(tonumber(safeMethod(scriptItem, "getMaxAmmo")) or 6))
        local ammoMin = tonumber(msSpec.ammoMin) or 12
        local ammoMax = tonumber(msSpec.ammoMax) or 30
        local ammoStack = math.max(ammoMin, math.min(ammoMax, maxAmmo * 2))
        grants[#grants + 1] = {
            key = "ammo_" .. string.gsub(ammoType, "[^%w_]", "_"),
            fullType = ammoType,
            type = ammoType,
            stack = ammoStack,
            preferredContainer = "bag",
        }
        local magType = resolveScriptMagazineType(scriptItem)
        if magType and Bridge.FindScriptItem(magType) then
            grants[#grants + 1] = {
                key = "mag_" .. string.gsub(magType, "[^%w_]", "_"),
                fullType = magType,
                type = magType,
                stack = 1,
                preferredContainer = "bag",
            }
        end
    elseif kind == "bag" then
        if scriptItem then
            local cap = tonumber(safeMethod(scriptItem, "getCapacity")) or 0
            local minCap = tonumber(msSpec.minCapacity) or 8
            if cap < minCap then return nil, "bag_capacity_too_small" end
        end
    elseif kind == "weather" then
        if scriptItem then
            local minIns = tonumber(msSpec.minInsulation)
            local minWater = tonumber(msSpec.minWaterResistance)
            local ins = tonumber(safeMethod(scriptItem, "getInsulation")) or 0
            local water = tonumber(safeMethod(scriptItem, "getWaterResistance")) or 0
            if minIns and ins < minIns then return nil, "insulation_too_low" end
            if minWater and water < minWater then return nil, "water_res_too_low" end
        end
    end

    return {
        fullType = ft,
        type = ft,
        weight = 1,
        stack = 1,
        grants = grants,
        sourceModId = entry.sourceModId,
        fromMarketSense = true,
    }, nil
end

local function marketSenseAPI()
    local ms = rawget(_G, "MarketSense")
    if type(ms) ~= "table" then return nil end
    if type(ms.IsCatalogReady) ~= "function" or ms.IsCatalogReady() ~= true then
        return nil
    end
    if type(ms.SampleItems) ~= "function" then return nil end
    return ms
end

local PROSPERITY_FILTERS = {
    destitute   = { minTier = 1, maxTier = 2, craft = { "Improvised", "Handcrafted" } },
    modest      = { minTier = 1, maxTier = 3, craft = { "Improvised", "Handcrafted", "Manufactured" } },
    established = { minTier = 2, maxTier = 3, craft = { "Handcrafted", "Manufactured" } },
    prosperous  = { minTier = 3, maxTier = 5, craft = { "Manufactured", "Forged", "Military" } },
    opulent     = { minTier = 3, maxTier = 5, craft = { "Manufactured", "Forged", "Military" } },
}

local function resolveProsperityBand(worldContext)
    if type(worldContext) ~= "table" then return nil end
    local band = worldContext.prosperityBand and string.lower(tostring(worldContext.prosperityBand)) or nil
    if band and PROSPERITY_FILTERS[band] then return band end
    local p = tonumber(worldContext.prosperity)
    if p == nil or p ~= p then return nil end
    if p <= 0.22 then return "destitute" end
    if p <= 0.42 then return "modest" end
    if p <= 0.67 then return "established" end
    if p <= 0.87 then return "prosperous" end
    return "opulent"
end

local function currentRevisionKey(ms)
    local catRev = type(ms.GetCatalogRevision) == "function"
        and tonumber(ms.GetCatalogRevision()) or 0
    local polRev = type(ms.GetPolicyRevision) == "function"
        and tonumber(ms.GetPolicyRevision()) or 0
    local priceRev = type(ms.GetPricingRevision) == "function"
        and tonumber(ms.GetPricingRevision()) or 0
    local poolRev = LoadoutPools.GetRevision()
    return tostring(catRev) .. ":" .. tostring(polRev) .. ":" .. tostring(priceRev) .. ":" .. tostring(poolRev)
end

local function sortEntryByFullType(a, b)
    return tostring(a.fullType) < tostring(b.fullType)
end

local function buildQueryOpts(poolSpec, msSpec, bandFilter, seedSuffix)
    return {
        category = msSpec.category,
        subcategory = msSpec.subcategory,
        tag = msSpec.tag,
        craft = (bandFilter and not msSpec.craft) and bandFilter.craft or msSpec.craft,
        tier = msSpec.tier,
        minTier = (bandFilter and not msSpec.minTier and not msSpec.tier) and bandFilter.minTier or msSpec.minTier,
        maxTier = (bandFilter and not msSpec.maxTier and not msSpec.tier) and bandFilter.maxTier or msSpec.maxTier,
        trade = msSpec.trade,
        rarity = msSpec.rarity,
        excludeTags = msSpec.excludeTags,
        moddedOnly = msSpec.moddedOnly ~= false,
        obtainableOnly = true,
        minPrice = msSpec.minPrice,
        maxPrice = msSpec.maxPrice,
        includeTags = true,
        limit = Bridge.SAMPLE_LIMIT,
        seed = "core_loadout:" .. tostring(poolSpec.id) .. (seedSuffix or ""),
    }
end

local function validateRows(rawItems, poolSpec)
    local validated = {}
    local seen = {}
    for i = 1, #(rawItems or {}) do
        if #validated >= Bridge.MAX_CACHED_PER_POOL then break end
        local row = rawItems[i]
        local ft = type(row) == "table" and row.fullType or nil
        if ft and not seen[ft] then
            seen[ft] = true
            local candidate = Bridge.ValidateCandidate(row, poolSpec)
            if candidate then
                validated[#validated + 1] = candidate
            end
        end
    end
    PCUtil.sort(validated, sortEntryByFullType)
    return validated
end

function Bridge.GetModdedCandidates(poolSpec, worldContext)
    if type(poolSpec) ~= "table" or type(poolSpec.marketSense) ~= "table" then
        return {}, "no_marketsense_spec"
    end
    if not LoadoutConfig.UseModdedNPCLoadouts() then
        return {}, "sandbox_disabled"
    end
    if LoadoutConfig.GetModdedNPCLoadoutMixPercent() <= 0 then
        return {}, "mix_percent_zero"
    end
    local ms = marketSenseAPI()
    if not ms then
        return {}, "marketsense_unavailable_or_cold"
    end

    local band = resolveProsperityBand(worldContext)
    local revKey = currentRevisionKey(ms)
    local cacheKey = tostring(poolSpec.id) .. "|" .. tostring(band or "default")
    local cached = cacheByPool[cacheKey]
    if cached and cached.revKey == revKey then
        return cached.entries, cached.reason
    end

    local msSpec = poolSpec.marketSense
    local bandFilter = band and PROSPERITY_FILTERS[band] or nil
    local queryOpts = buildQueryOpts(poolSpec, msSpec, bandFilter, band and (":" .. band) or "")

    local ok, rawItems = pcall(ms.SampleItems, queryOpts)
    if not ok or type(rawItems) ~= "table" then
        cacheByPool[cacheKey] = { revKey = revKey, entries = {}, reason = "sample_failed" }
        return {}, "sample_failed"
    end

    local validated = validateRows(rawItems, poolSpec)
    -- Graceful fallback to unfiltered poolSpec if prosperity narrowing yielded 0 items
    -- (prevents sparse mod packs from going empty at extreme bands).
    if #validated == 0 and bandFilter ~= nil then
        local okFb, fbItems = pcall(ms.SampleItems, buildQueryOpts(poolSpec, msSpec, nil, ""))
        if okFb and type(fbItems) == "table" then
            validated = validateRows(fbItems, poolSpec)
        end
    end

    local reason = #validated > 0 and "ok" or "no_valid_modded_candidates"
    cacheByPool[cacheKey] = {
        revKey = revKey,
        entries = validated,
        reason = reason,
    }
    return validated, reason
end

function Bridge.InvalidateCache()
    cacheByPool = {}
end

return Bridge
