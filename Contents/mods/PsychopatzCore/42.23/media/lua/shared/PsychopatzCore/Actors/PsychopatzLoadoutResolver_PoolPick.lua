-- Weighted pool picking, condition resolution, firearm check, and item emission for LoadoutResolver.
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local LoadoutConfig = require "PsychopatzCore/Actors/PsychopatzLoadoutConfig"
local LoadoutPools = require "PsychopatzCore/Actors/PsychopatzLoadoutPools"
local MarketSenseBridge = require "PsychopatzCore/Actors/PsychopatzLoadoutMarketSenseBridge"

return function(_, Internal)
    local hashUnit = Internal.hashUnit
    local rollPercent = Internal.rollPercent

    local function resolveConditionMax(fullType)
        local scriptItem = MarketSenseBridge.FindScriptItem(fullType)
        if scriptItem and type(scriptItem.getConditionMax) == "function" then
            local ok, maxCond = pcall(scriptItem.getConditionMax, scriptItem)
            maxCond = ok and tonumber(maxCond) or nil
            if maxCond and maxCond >= 1 then return math.floor(maxCond) end
        end
        return 10
    end

    local function resolveConditionValue(condSpec, fullType, seed, salt, worldAgeBucket, applyWorldAge)
        if type(condSpec) == "number" then
            if condSpec > 1 then return math.max(1, math.floor(condSpec + 0.5)) end
            local maxCond = resolveConditionMax(fullType)
            return math.max(1, math.min(maxCond, math.floor(maxCond * math.max(0.05, math.min(1.0, condSpec)) + 0.5)))
        end
        local lo, hi
        if type(condSpec) == "table" then
            lo = tonumber(condSpec.min) or 0.65
            hi = tonumber(condSpec.max) or 1.0
        elseif applyWorldAge then
            lo, hi = LoadoutConfig.GetConditionRange(worldAgeBucket)
        else
            return nil
        end
        if hi < lo then hi = lo end
        local t = hashUnit(seed, tostring(salt) .. ":cond")
        local ratio = math.max(0.05, math.min(1.0, lo + (hi - lo) * t))
        local maxCond = resolveConditionMax(fullType)
        return math.max(1, math.min(maxCond, math.floor(maxCond * ratio + 0.5)))
    end

    local function entryExistsInEngine(fullType)
        if type(fullType) ~= "string" or fullType == "" then return false end
        if LoadoutPools.IsItemBlacklisted(fullType) then return false end
        if type(getScriptManager) ~= "function" and not (type(rawget(_G, "ScriptManager")) == "table" and ScriptManager.instance) then
            return true
        end
        return MarketSenseBridge.FindScriptItem(fullType) ~= nil
    end

    local function entryMatchesAge(entry, worldAgeBucket, applyWorldAge)
        if not applyWorldAge or type(entry.worldAgeBuckets) ~= "table" then return true end
        if #entry.worldAgeBuckets > 0 then
            for i = 1, #entry.worldAgeBuckets do
                if entry.worldAgeBuckets[i] == worldAgeBucket then return true end
            end
            return false
        end
        return entry.worldAgeBuckets[worldAgeBucket] == true
    end

    local function pickWeightedEntry(entries, seed, salt, usedMap)
        if type(entries) ~= "table" or #entries == 0 then return nil end
        local candidates = {}
        local total = 0
        for i = 1, #entries do
            local e = entries[i]
            if e and (e.items ~= nil or (e.fullType and entryExistsInEngine(e.fullType))) then
                local w = math.max(1, tonumber(e.weight) or 1)
                if type(usedMap) == "table" and e.fullType and usedMap[e.fullType] then
                    w = math.max(1, math.floor(w * 0.25))
                end
                candidates[#candidates + 1] = { entry = e, weight = w }
                total = total + w
            end
        end
        if #candidates == 0 or total <= 0 then return nil end
        local ticket = Util.hash(tostring(seed) .. "|" .. tostring(salt)) % total
        for i = 1, #candidates do
            ticket = ticket - candidates[i].weight
            if ticket < 0 then return candidates[i].entry end
        end
        return candidates[1].entry
    end

    local function pickFromPool(poolID, seed, salt, ctx, usedMap)
        local pool = LoadoutPools.PeekPool(poolID)
        if not pool then return nil, "pool_not_found:" .. tostring(poolID) end

        local msReason = "curated"
        if pool.marketSense ~= nil then
            local mixPct = LoadoutConfig.GetModdedNPCLoadoutMixPercent()
            local moddedCandidates, bridgeReason = MarketSenseBridge.GetModdedCandidates(pool, ctx.worldContext)
            msReason = bridgeReason
            if #moddedCandidates > 0 and rollPercent(seed, tostring(salt) .. ":modded_mix", mixPct) then
                local picked = pickWeightedEntry(moddedCandidates, seed, tostring(salt) .. ":ms", usedMap)
                if picked then return Util.clone(picked), "marketsense" end
            end
        end

        local eligible = {}
        for i = 1, #(pool.entries or {}) do
            local e = pool.entries[i]
            if entryMatchesAge(e, ctx.worldAgeBucket, ctx.applyWorldAge) then
                eligible[#eligible + 1] = e
            end
        end
        if #eligible == 0 then eligible = pool.entries or {} end

        local picked = pickWeightedEntry(eligible, seed, salt, usedMap)
        if not picked then return nil, "pool_no_valid_entries:" .. tostring(poolID) end
        return Util.clone(picked), msReason == "ok" and "curated" or ("curated:" .. tostring(msReason))
    end

    function Internal.resolveSlotEntry(slotKey, slotSpec, seed, ctx, usedMap)
        if type(slotSpec) ~= "table" then return nil, "slot_disabled" end
        local directItem = Util.text(slotSpec.item, Util.text(slotSpec.fullType, Util.text(slotSpec.type, nil)))
        if directItem then
            if not entryExistsInEngine(directItem) then
                if slotSpec.pool then
                    return pickFromPool(slotSpec.pool, seed, "slot:" .. slotKey, ctx, usedMap)
                end
                return nil, "item_unavailable:" .. directItem
            end
            return {
                fullType = directItem,
                type = directItem,
                stack = math.max(1, math.floor(tonumber(slotSpec.stack or slotSpec.quantity) or 1)),
                uses = tonumber(slotSpec.uses),
                fillRatio = tonumber(slotSpec.fillRatio),
                cond = slotSpec.cond ~= nil and Util.clone(slotSpec.cond) or nil,
                ammoCount = slotSpec.ammoCount,
                preferredContainer = Util.text(slotSpec.preferredContainer, nil),
                wornSlot = Util.text(slotSpec.wornSlot, nil),
                attachedSlot = Util.text(slotSpec.attachedSlot, nil),
                equippedSlot = Util.text(slotSpec.equippedSlot, Util.text(slotSpec.equipSlot, nil)),
                grants = type(slotSpec.grants) == "table" and Util.clone(slotSpec.grants) or {},
            }, "direct"
        end
        local poolID = Util.text(slotSpec.pool, nil)
        if not poolID then return nil, "slot_missing_item_or_pool" end
        local picked, source = pickFromPool(poolID, seed, "slot:" .. slotKey, ctx, usedMap)
        if not picked then return nil, source end
        if slotSpec.stack ~= nil or slotSpec.quantity ~= nil then
            picked.stack = math.max(1, math.floor(tonumber(slotSpec.stack or slotSpec.quantity) or 1))
        end
        if slotSpec.uses ~= nil then picked.uses = tonumber(slotSpec.uses) end
        if slotSpec.fillRatio ~= nil then picked.fillRatio = tonumber(slotSpec.fillRatio) end
        if slotSpec.cond ~= nil then picked.cond = Util.clone(slotSpec.cond) end
        if slotSpec.ammoCount ~= nil then picked.ammoCount = slotSpec.ammoCount end
        if slotSpec.preferredContainer ~= nil then
            picked.preferredContainer = Util.text(slotSpec.preferredContainer, nil)
        end
        if slotSpec.wornSlot ~= nil then picked.wornSlot = Util.text(slotSpec.wornSlot, nil) end
        if slotSpec.attachedSlot ~= nil then picked.attachedSlot = Util.text(slotSpec.attachedSlot, nil) end
        if slotSpec.equippedSlot ~= nil or slotSpec.equipSlot ~= nil then
            picked.equippedSlot = Util.text(slotSpec.equippedSlot, Util.text(slotSpec.equipSlot, nil))
        end
        return picked, source
    end

    function Internal.isFirearmType(fullType)
        if type(fullType) ~= "string" or fullType == "" then return false end
        local scriptItem = MarketSenseBridge.FindScriptItem(fullType)
        if scriptItem and type(scriptItem.isRanged) == "function" then
            local ok, ranged = pcall(scriptItem.isRanged, scriptItem)
            if ok and ranged ~= nil then return ranged == true end
        end
        local lower = string.lower(fullType)
        return string.find(lower, "pistol", 1, true) ~= nil
            or string.find(lower, "revolver", 1, true) ~= nil
            or string.find(lower, "shotgun", 1, true) ~= nil
            or string.find(lower, "rifle", 1, true) ~= nil
            or string.find(lower, "assault", 1, true) ~= nil
            or string.find(lower, "smg", 1, true) ~= nil
    end

    function Internal.emitItem(starterItems, seenWorn, bagItemID, spec, defaultKey, ctx, seed)
        local ft = Util.text(spec.fullType, Util.text(spec.type, nil))
        if not ft or LoadoutPools.IsReservedIdentityItem(ft) then return nil end

        local wornSlot = Util.text(spec.wornSlot, nil)
        if spec.onlyIfSlotEmpty == true and wornSlot and seenWorn[wornSlot] then return nil end

        local containerId = Util.text(spec.containerId, nil)
        local pref = Util.text(spec.preferredContainer, nil)
        if not containerId and pref == "bag" and bagItemID then containerId = bagItemID end

        local cond = resolveConditionValue(spec.cond, ft, seed, defaultKey, ctx.worldAgeBucket, ctx.applyWorldAge and spec.applyWear == true)
        local equipSlot = Util.text(spec.equippedSlot, Util.text(spec.equipSlot, nil))
        local out = {
            itemId = Util.text(spec.itemId, nil),
            key = Util.text(spec.key, defaultKey),
            fullType = ft,
            type = ft,
            quantity = math.max(1, math.floor(tonumber(spec.quantity or spec.stack) or 1)),
            stack = math.max(1, math.floor(tonumber(spec.stack or spec.quantity) or 1)),
            containerId = containerId,
            preferredContainer = pref,
            wornSlot = wornSlot,
            attachedSlot = Util.text(spec.attachedSlot, nil),
            equippedSlot = equipSlot,
            cond = cond,
            uses = tonumber(spec.uses),
            fillRatio = tonumber(spec.fillRatio),
            ammoCount = spec.ammoCount,
            itemState = type(spec.itemState) == "table" and Util.clone(spec.itemState) or nil,
            customName = Util.text(spec.customName, nil),
            fav = spec.fav == true and true or nil,
            maxWeight = tonumber(spec.maxWeight),
            weightReduction = tonumber(spec.weightReduction),
            wearableSlot = Util.text(spec.wearableSlot, nil),
        }
        if wornSlot then seenWorn[wornSlot] = true end
        starterItems[#starterItems + 1] = out
        return out
    end
end
