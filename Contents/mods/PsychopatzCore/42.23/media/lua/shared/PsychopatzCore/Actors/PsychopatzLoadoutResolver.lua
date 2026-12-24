-- Single canonical deterministic loadout resolver for PsychopatzCore.
--
-- Resolution precedence:
--   1. Archetype kit (after `extends` chain flattening)
--   2. Faction profile `kitModifiers` (if `factionType` is provided)
--   3. Priority-sorted `LoadoutPools.GetMatchingOverrides(ctx)`
--   4. Trait `effects.loadout` (registered ActorTraits grants + slotBias)
--   5. Wild-only creation-time world-age & worldContext modifiers
--      (strictly bypassed for player-owned / starting-companion / unique NPCs)
--   6. Call-site overrides (`equipmentSpawnMode`, `kitOverrides`, authored items)
--
-- Outputs canonical starterItems (bag resolved first with `containerId`
-- binding for `preferredContainer == "bag"`), resolved `weaponMode`,
-- `equipment`, `bagType`, and optional `trace` (zero-alloc when trace~=true).
-- Kahlua2-safe Lua 5.1.

local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local Factory = require "PsychopatzCore/Actors/PsychopatzActorFactory"
local LoadoutConfig = require "PsychopatzCore/Actors/PsychopatzLoadoutConfig"
local LoadoutPools = require "PsychopatzCore/Actors/PsychopatzLoadoutPools"
local MarketSenseBridge = require "PsychopatzCore/Actors/PsychopatzLoadoutMarketSenseBridge"

local Resolver = {}

Resolver.BAG_ITEM_ID = "tmpl:bag:0"

local RESERVED_SLOTS = {
    bag = true,
    meleeWeapon = true,
    rangedWeapon = true,
}

local function sortTextAsc(a, b)
    return tostring(a) < tostring(b)
end

local function hashUnit(seed, salt)
    local h = Util.hash(tostring(seed or "actor") .. "|" .. tostring(salt or "roll"))
    return (h % 1000000) / 1000000.0
end

local function rollPercent(seed, salt, chance)
    chance = tonumber(chance) or 0
    if chance <= 0 then return false end
    if chance >= 100 then return true end
    return (hashUnit(seed, salt) * 100.0) < chance
end

local function resolveConditionMax(fullType)
    local scriptItem = MarketSenseBridge.FindScriptItem(fullType)
    if scriptItem and type(scriptItem.getConditionMax) == "function" then
        local ok, maxCond = pcall(scriptItem.getConditionMax, scriptItem)
        maxCond = ok and tonumber(maxCond) or nil
        if maxCond and maxCond >= 1 then
            return math.floor(maxCond)
        end
    end
    return 10
end

local function resolveConditionValue(condSpec, fullType, seed, salt, worldAgeBucket, applyWorldAge)
    if type(condSpec) == "number" then
        if condSpec > 1 then
            return math.max(1, math.floor(condSpec + 0.5))
        end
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

local function isPlayerOwnedContext(options)
    if type(options) ~= "table" then return false end
    if options.isPlayerOwned == true
        or options.recruited == true
        or options.colonyOwned == true
        or options.skipWorldAge == true
    then
        return true
    end
    if options.ownerUsername ~= nil and tostring(options.ownerUsername) ~= "" then
        return true
    end
    if options.ownerCharacterUUID ~= nil and tostring(options.ownerCharacterUUID) ~= "" then
        return true
    end
    if options.uniqueDefinitionId ~= nil and tostring(options.uniqueDefinitionId) ~= "" then
        return true
    end
    local gen = type(options.generation) == "table" and options.generation or nil
    if gen and tostring(gen.source or "") == "starting_companion_trait" then
        return true
    end
    return false
end

local function buildTagSet(tags)
    local set = {}
    if type(tags) ~= "table" then return set end
    for i = 1, #tags do
        local t = Util.text(tags[i], nil)
        if t then set[string.lower(t)] = true end
    end
    return set
end

local function buildTraitSet(traits)
    local set = {}
    local ordered = {}
    if type(traits) ~= "table" then return set, ordered end
    if #traits > 0 then
        for i = 1, #traits do
            local raw = traits[i]
            local id = type(raw) == "table" and (raw.id or raw.traitID) or raw
            id = Util.text(id, nil)
            if id then
                local low = string.lower(id)
                if not set[low] then
                    set[low] = true
                    ordered[#ordered + 1] = low
                end
            end
        end
    else
        for k, v in pairs(traits) do
            if v == true then
                local id = Util.text(k, nil)
                if id then
                    local low = string.lower(id)
                    if not set[low] then
                        set[low] = true
                        ordered[#ordered + 1] = low
                    end
                end
            end
        end
    end
    PCUtil.sort(ordered, sortTextAsc)
    return set, ordered
end

local function mergeKitPatch(target, patch, replaceKit)
    if type(patch) ~= "table" then return target end
    if replaceKit == true then
        target = {}
    end
    for slotKey, slotVal in pairs(patch) do
        local key = tostring(slotKey)
        if slotVal == false then
            target[key] = false
        elseif type(slotVal) == "table" then
            if type(target[key]) == "table" and slotVal.merge == true then
                local merged = Util.clone(target[key])
                for k, v in pairs(slotVal) do
                    if k ~= "merge" then merged[k] = Util.clone(v) end
                end
                target[key] = merged
            else
                target[key] = Util.clone(slotVal)
            end
        elseif type(slotVal) == "string" and slotVal ~= "" then
            target[key] = { item = slotVal }
        end
    end
    return target
end

local function combineBias(baseBias, extra)
    if type(extra) ~= "table" then return baseBias end
    local out = type(baseBias) == "table" and Util.clone(baseBias) or {}
    if tonumber(extra.mult) ~= nil then
        out.mult = (tonumber(out.mult) or 1.0) * tonumber(extra.mult)
    end
    if tonumber(extra.add) ~= nil then
        out.add = (tonumber(out.add) or 0.0) + tonumber(extra.add)
    end
    if tonumber(extra.min) ~= nil then
        out.min = math.max(tonumber(out.min) or 0, tonumber(extra.min))
    end
    if tonumber(extra.max) ~= nil then
        out.max = math.min(tonumber(out.max) or 100, tonumber(extra.max))
    end
    return out
end

local function collectTraitLoadoutEffects(traitList)
    local grants = {}
    local slotBiases = {}
    if #traitList == 0 then return grants, slotBiases end
    local core = rawget(_G, "PsychopatzCore")
    local actors = type(core) == "table" and rawget(core, "Actors") or nil
    local actorTraits = type(actors) == "table" and rawget(actors, "Traits") or nil
    if not actorTraits then
        actorTraits = type(core) == "table" and rawget(core, "ActorTraits") or nil
    end
    if not actorTraits or type(actorTraits.GetDefinition) ~= "function" then
        return grants, slotBiases
    end
    for i = 1, #traitList do
        local def = actorTraits.GetDefinition(traitList[i])
        local loadoutEff = type(def) == "table"
            and type(def.effects) == "table"
            and type(def.effects.loadout) == "table"
            and def.effects.loadout or nil
        if loadoutEff then
            if type(loadoutEff.grants) == "table" then
                for j = 1, #loadoutEff.grants do
                    if type(loadoutEff.grants[j]) == "table" then
                        grants[#grants + 1] = Util.clone(loadoutEff.grants[j])
                    end
                end
            end
            if type(loadoutEff.slotBias) == "table" then
                for slotKey, bias in pairs(loadoutEff.slotBias) do
                    slotBiases[tostring(slotKey)] = combineBias(slotBiases[tostring(slotKey)], bias)
                end
            end
        end
    end
    return grants, slotBiases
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
    if not applyWorldAge or type(entry.worldAgeBuckets) ~= "table" then
        return true
    end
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
            -- Anti-clone variety: softly downweight items already picked by squadmates.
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
        if ticket < 0 then
            return candidates[i].entry
        end
    end
    return candidates[1].entry
end

local function pickFromPool(poolID, seed, salt, ctx, usedMap)
    local pool = LoadoutPools.PeekPool(poolID)
    if not pool then return nil, "pool_not_found:" .. tostring(poolID) end

    -- Optional MarketSense modded item mixing (gated by sandbox + safety bridge).
    local msReason = "curated"
    if pool.marketSense ~= nil then
        local mixPct = LoadoutConfig.GetModdedNPCLoadoutMixPercent()
        local moddedCandidates, bridgeReason = MarketSenseBridge.GetModdedCandidates(pool)
        msReason = bridgeReason
        if #moddedCandidates > 0 and rollPercent(seed, tostring(salt) .. ":modded_mix", mixPct) then
            local picked = pickWeightedEntry(moddedCandidates, seed, tostring(salt) .. ":ms", usedMap)
            if picked then
                return Util.clone(picked), "marketsense"
            end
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

local function resolveSlotEntry(slotKey, slotSpec, seed, ctx, usedMap)
    if type(slotSpec) ~= "table" then return nil, "slot_disabled" end
    local directItem = Util.text(slotSpec.item, Util.text(slotSpec.fullType, Util.text(slotSpec.type, nil)))
    if directItem then
        if not entryExistsInEngine(directItem) then
            -- Fall back to pool if direct item is unavailable (e.g., optional mod absent)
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
    -- Slot-level overrides on stack/container/cond/uses/wornSlot win over pool defaults.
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

local function isFirearmType(fullType)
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

local function emitItem(starterItems, seenWorn, bagItemID, spec, defaultKey, ctx, seed)
    local ft = Util.text(spec.fullType, Util.text(spec.type, nil))
    if not ft or LoadoutPools.IsReservedIdentityItem(ft) then return nil end

    local wornSlot = Util.text(spec.wornSlot, nil)
    if spec.onlyIfSlotEmpty == true and wornSlot and seenWorn[wornSlot] then
        return nil
    end

    local containerId = Util.text(spec.containerId, nil)
    local pref = Util.text(spec.preferredContainer, nil)
    if not containerId and pref == "bag" and bagItemID then
        containerId = bagItemID
    end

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

local function applyWorldContextModifiers(kit, slotBiases, ctx)
    local wc = ctx.worldContext
    if type(wc) ~= "table" or not ctx.applyWorldAge then return end

    -- Late apocalypse scarcity/improvised weapon adaptation for wild actors only.
    if ctx.worldAgeBucket == "late" then
        if type(kit.meleeWeapon) == "table" and kit.meleeWeapon.pool == "melee.civilian" then
            kit.meleeWeapon.pool = "melee.improvised"
        end
        if ctx.factionType == "refugee" and type(kit.medical) == "table"
            and kit.medical.pool == "medical.basic"
        then
            kit.medical.pool = "medical.makeshift"
        end
    end

    local prosperity = tonumber(wc.prosperity)
    if prosperity ~= nil then
        if prosperity <= 0.35 then
            slotBiases.food = combineBias(slotBiases.food, { add = -25 })
            slotBiases.rangedWeapon = combineBias(slotBiases.rangedWeapon, { mult = 0.80 })
        elseif prosperity >= 0.75 then
            slotBiases.food = combineBias(slotBiases.food, { add = 15 })
        end
    end

    local effects = type(wc.activeEventEffects) == "table" and wc.activeEventEffects or nil
    if effects then
        if effects.foodScarcity == true then
            slotBiases.food = combineBias(slotBiases.food, { add = -35 })
        end
        if effects.hostileSurge == true and ctx.factionType == "looter" then
            slotBiases.rangedWeapon = combineBias(slotBiases.rangedWeapon, { add = 15 })
            slotBiases.meleeWeapon = combineBias(slotBiases.meleeWeapon, { add = 10 })
        end
    end
end

-- Resolves a complete canonical loadout for an archetype definition + options.
function Resolver.Resolve(definition, options)
    options = type(options) == "table" and options or {}
    local seed = options.seed or options.identitySeed or options.actorId or definition.id
    local wantTrace = options.trace == true
    local trace = wantTrace and {
        archetypeID = definition.id,
        factionType = options.factionType,
        factionRole = options.factionRole,
        slots = {},
        overridesApplied = {},
        traitsApplied = {},
    } or nil

    local isPlayerOwned = isPlayerOwnedContext(options)
    local worldAgeHours = tonumber(options.worldAgeHours)
        or (type(options.worldContext) == "table" and tonumber(options.worldContext.worldAgeHours))
        or LoadoutConfig.GetWorldAgeHours()
    local worldAgeBucket = LoadoutConfig.ResolveWorldAgeBucket(worldAgeHours)
    local applyWorldAge = not isPlayerOwned
    if trace then
        trace.isPlayerOwned = isPlayerOwned
        trace.worldAgeBucket = applyWorldAge and worldAgeBucket or "bypassed_player_owned"
    end

    local tagSet = buildTagSet(definition.tags)
    local traitSet, traitList = buildTraitSet(options.traits)
    local ctx = {
        archetypeID = definition.id,
        factionType = Util.text(options.factionType, nil),
        factionRole = Util.text(options.factionRole, nil),
        tagSet = tagSet,
        traitSet = traitSet,
        worldAgeBucket = worldAgeBucket,
        applyWorldAge = applyWorldAge,
        season = Util.text(options.season, nil)
            or (type(options.worldContext) == "table" and Util.text(options.worldContext.season, nil))
            or LoadoutConfig.GetSeasonName(),
        worldContext = options.worldContext,
    }

    -- 1. Base archetype kit (supports both new `loadout.kit` and legacy `bagChoices`/`items`).
    local invDef = type(definition.inventory) == "table" and definition.inventory or {}
    local kit = Util.clone(type(invDef.kit) == "table" and invDef.kit or {})
    local slotBiases = {}

    -- 2. Faction profile kit modifiers (optional).
    if type(options.factionKitModifiers) == "table" then
        if type(options.factionKitModifiers.kit) == "table" then
            kit = mergeKitPatch(kit, options.factionKitModifiers.kit, false)
        end
        if type(options.factionKitModifiers.slotBias) == "table" then
            for k, b in pairs(options.factionKitModifiers.slotBias) do
                slotBiases[tostring(k)] = combineBias(slotBiases[tostring(k)], b)
            end
        end
    end

    -- 3. Priority-sorted self-registering LoadoutPools overrides.
    local overrides = LoadoutPools.GetMatchingOverrides(ctx)
    for i = 1, #overrides do
        local ov = overrides[i]
        if type(ov.kit) == "table" then
            kit = mergeKitPatch(kit, ov.kit, ov.replaceKit == true)
            if trace then trace.overridesApplied[#trace.overridesApplied + 1] = ov.id end
        end
    end

    -- 4. Trait `effects.loadout` (registered ActorTraits).
    local traitGrants, traitBiases = collectTraitLoadoutEffects(traitList)
    for k, b in pairs(traitBiases) do
        slotBiases[k] = combineBias(slotBiases[k], b)
    end
    if trace and #traitList > 0 then
        trace.traitsApplied = traitList
    end

    -- 5. Wild-only creation-time world-age & worldContext modifiers.
    applyWorldContextModifiers(kit, slotBiases, ctx)

    -- 6. Call-site kitOverrides (e.g., authoring/unique/debug overrides).
    if type(options.kitOverrides) == "table" then
        kit = mergeKitPatch(kit, options.kitOverrides, false)
    end

    local starterItems = {}
    local seenWorn = {}
    local groupUsed = type(options.groupUsed) == "table" and options.groupUsed or nil
    local usedWeapons = groupUsed and (groupUsed.weapons or {}) or nil
    local usedBags = groupUsed and (groupUsed.bags or {}) or nil

    -- Emit appearance garments first so worn slots are populated before bag/holsters.
    local appearanceItems = type(options.appearanceItems) == "table" and options.appearanceItems or {}
    for aIdx = 1, #appearanceItems do
        local appItem = appearanceItems[aIdx]
        local appType = type(appItem) == "table"
            and Util.text(appItem.fullType, Util.text(appItem.type, nil))
            or Util.text(appItem, nil)
        if appType then
            local appSlot = (type(appItem) == "table" and Util.text(appItem.wornSlot, nil))
                or (Factory and Factory.ResolveBodyLocation and Factory.ResolveBodyLocation(appType))
                or nil
            if not appSlot or not seenWorn[appSlot] then
                emitItem(starterItems, seenWorn, nil, {
                    fullType = appType,
                    wornSlot = appSlot,
                    itemState = type(appItem) == "table" and appItem.itemState or nil,
                }, "tmpl:look:" .. tostring(appType) .. ":" .. tostring(aIdx), ctx, seed)
            end
        end
    end

    -- Resolve bag first so `preferredContainer = "bag"` items receive `containerId`.
    local bagType = nil
    local bagItemID = nil
    local bagSpec = kit.bag
    if bagSpec ~= false then
        if type(bagSpec) == "table" then
            local bagChance = LoadoutConfig.ResolveChance(bagSpec.chance, "bag", slotBiases.bag, false)
            if rollPercent(seed, "kit:bag:chance", bagChance) then
                local picked, src = resolveSlotEntry("bag", bagSpec, seed, ctx, usedBags)
                if picked and picked.fullType then
                    bagType = picked.fullType
                    if usedBags then usedBags[bagType] = true end
                    if trace then trace.slots.bag = { item = bagType, source = src, chance = bagChance } end
                end
            elseif trace then
                trace.slots.bag = { skipped = true, chance = bagChance }
            end
        elseif type(invDef.bagChoices) == "table" and #invDef.bagChoices > 0 then
            bagType = Util.pick(invDef.bagChoices, tostring(seed) .. ":bag:" .. definition.id, 11)
        end
    end
    if bagType then
        local bagSlot = Factory and Factory.ResolveBodyLocation
            and Factory.ResolveBodyLocation(bagType, "Back") or "Back"
        local bagEntry = emitItem(starterItems, seenWorn, nil, {
            itemId = Resolver.BAG_ITEM_ID,
            fullType = bagType,
            wornSlot = bagSlot,
            applyWear = false,
        }, Resolver.BAG_ITEM_ID, ctx, seed)
        if bagEntry then
            bagItemID = bagEntry.itemId
        end
    end

    -- Resolve weapons (honoring `equipmentSpawnMode`: "none"|"melee"|"ranged"|"both").
    local spawnMode = Util.text(options.equipmentSpawnMode, nil)
    local wantsMelee = false
    local wantsRanged = false
    local meleeChance = 0
    local rangedChance = 0

    if spawnMode == "none" then
        wantsMelee, wantsRanged = false, false
    elseif spawnMode == "melee" then
        wantsMelee, wantsRanged = true, false
        meleeChance = 100
    elseif spawnMode == "ranged" then
        wantsMelee, wantsRanged = false, true
        rangedChance = 100
    elseif spawnMode == "both" then
        wantsMelee, wantsRanged = true, true
        meleeChance, rangedChance = 100, 100
    else
        if type(kit.meleeWeapon) == "table" then
            meleeChance = LoadoutConfig.ResolveChance(kit.meleeWeapon.chance, "meleeWeapon", slotBiases.meleeWeapon, true)
            wantsMelee = rollPercent(seed, "kit:meleeWeapon:roll", meleeChance)
        end
        if type(kit.rangedWeapon) == "table" then
            rangedChance = LoadoutConfig.ResolveChance(kit.rangedWeapon.chance, "rangedWeapon", slotBiases.rangedWeapon, true)
            wantsRanged = rollPercent(seed, "kit:rangedWeapon:roll", rangedChance)
        end
    end

    local meleeEntry, meleeSrc = nil, nil
    if wantsMelee then
        local mSpec = type(kit.meleeWeapon) == "table" and kit.meleeWeapon or { pool = "melee.civilian" }
        meleeEntry, meleeSrc = resolveSlotEntry("meleeWeapon", mSpec, seed, ctx, usedWeapons)
        if meleeEntry and meleeEntry.fullType and usedWeapons then
            usedWeapons[meleeEntry.fullType] = true
        end
    end
    local rangedEntry, rangedSrc = nil, nil
    if wantsRanged then
        local rSpec = type(kit.rangedWeapon) == "table" and kit.rangedWeapon or { pool = "ranged.sidearm" }
        rangedEntry, rangedSrc = resolveSlotEntry("rangedWeapon", rSpec, seed, ctx, usedWeapons)
        if rangedEntry and rangedEntry.fullType and usedWeapons then
            usedWeapons[rangedEntry.fullType] = true
        end
    end

    local primaryEntry, reserveEntry, weaponMode
    if meleeEntry and rangedEntry then
        primaryEntry = rangedEntry
        reserveEntry = meleeEntry
        weaponMode = "mixed"
    elseif rangedEntry then
        primaryEntry = rangedEntry
        weaponMode = "ranged"
    elseif meleeEntry then
        primaryEntry = meleeEntry
        weaponMode = "melee"
    else
        weaponMode = "melee"
    end

    local equipment = Util.clone(invDef.equipment or {})
    if primaryEntry and primaryEntry.fullType then
        primaryEntry.equippedSlot = "primary"
        primaryEntry.applyWear = true
        local emittedPrimary = emitItem(starterItems, seenWorn, bagItemID, primaryEntry, "tmpl:weapon:0", ctx, seed)
        if emittedPrimary and emittedPrimary.cond ~= nil then
            primaryEntry.cond = emittedPrimary.cond
        end
        equipment.primaryFullType = primaryEntry.fullType
        for g = 1, #(primaryEntry.grants or {}) do
            local gr = Util.clone(primaryEntry.grants[g])
            gr.key = "tmpl:grant:primary:" .. tostring(gr.key or g)
            emitItem(starterItems, seenWorn, bagItemID, gr, gr.key, ctx, seed)
        end
    end
    if reserveEntry and reserveEntry.fullType then
        reserveEntry.equippedSlot = nil
        reserveEntry.applyWear = true
        local emittedReserve = emitItem(starterItems, seenWorn, bagItemID, reserveEntry, "tmpl:weapon:reserve", ctx, seed)
        if emittedReserve and emittedReserve.cond ~= nil then
            reserveEntry.cond = emittedReserve.cond
        end
        for g = 1, #(reserveEntry.grants or {}) do
            local gr = Util.clone(reserveEntry.grants[g])
            gr.key = "tmpl:grant:reserve:" .. tostring(gr.key or g)
            emitItem(starterItems, seenWorn, bagItemID, gr, gr.key, ctx, seed)
        end
    end

    if trace then
        trace.slots.meleeWeapon = meleeEntry
            and { item = meleeEntry.fullType, source = meleeSrc, chance = meleeChance }
            or { skipped = true, chance = meleeChance, reason = wantsMelee and meleeSrc or "chance_miss" }
        trace.slots.rangedWeapon = rangedEntry
            and { item = rangedEntry.fullType, source = rangedSrc, chance = rangedChance }
            or { skipped = true, chance = rangedChance, reason = wantsRanged and rangedSrc or "chance_miss" }
    end

    -- Resolve all remaining named kit slots in deterministic sorted order.
    local extraSlotKeys = {}
    for slotKey in pairs(kit) do
        if not RESERVED_SLOTS[slotKey] then
            extraSlotKeys[#extraSlotKeys + 1] = slotKey
        end
    end
    PCUtil.sort(extraSlotKeys, sortTextAsc)

    for i = 1, #extraSlotKeys do
        local slotKey = extraSlotKeys[i]
        local slotSpec = kit[slotKey]
        if slotSpec ~= false and type(slotSpec) == "table" then
            local chance = LoadoutConfig.ResolveChance(slotSpec.chance, slotKey, slotBiases[slotKey], false)
            if rollPercent(seed, "kit:" .. slotKey .. ":chance", chance) then
                local count = math.max(1, math.floor(tonumber(slotSpec.count) or 1))
                for c = 1, count do
                    local pickSalt = count > 1 and (slotKey .. ":" .. tostring(c)) or slotKey
                    local picked, src = resolveSlotEntry(pickSalt, slotSpec, seed, ctx, nil)
                    if picked and picked.fullType then
                        emitItem(starterItems, seenWorn, bagItemID, picked,
                            "tmpl:kit:" .. pickSalt, ctx, seed)
                        for g = 1, #(picked.grants or {}) do
                            local gr = Util.clone(picked.grants[g])
                            emitItem(starterItems, seenWorn, bagItemID, gr,
                                "tmpl:kit_grant:" .. pickSalt .. ":" .. tostring(gr.key or g), ctx, seed)
                        end
                        if trace and c == 1 then
                            trace.slots[slotKey] = {
                                item = picked.fullType,
                                stack = picked.stack,
                                source = src,
                                chance = chance,
                                container = (picked.preferredContainer == "bag" and bagItemID) and "bag" or "root",
                            }
                        end
                    elseif trace and c == 1 then
                        trace.slots[slotKey] = { skipped = true, chance = chance, reason = src }
                    end
                end
            elseif trace then
                trace.slots[slotKey] = { skipped = true, chance = chance, reason = "chance_miss" }
            end
        elseif trace then
            trace.slots[slotKey] = { disabled = true }
        end
    end

    -- Emit trait `effects.loadout.grants` (e.g. custom mod trait gear).
    for i = 1, #traitGrants do
        local gSpec = traitGrants[i]
        local slotKey = Util.text(gSpec.slot, "trait_" .. tostring(i))
        local chance = LoadoutConfig.ResolveChance(gSpec.chance, slotKey, nil, false)
        if rollPercent(seed, "trait_grant:" .. slotKey, chance) then
            local picked, src = resolveSlotEntry(slotKey, gSpec, seed, ctx, nil)
            if picked and picked.fullType then
                emitItem(starterItems, seenWorn, bagItemID, picked, "tmpl:trait:" .. slotKey, ctx, seed)
                if trace then
                    trace.slots["trait:" .. slotKey] = { item = picked.fullType, source = src, chance = chance }
                end
            end
        end
    end

    -- Emit any explicit legacy/direct `inventory.items` defined on the archetype.
    local staticItems = type(invDef.items) == "table" and invDef.items or {}
    for i = 1, #staticItems do
        local item = Util.clone(staticItems[i])
        emitItem(starterItems, seenWorn, bagItemID, item,
            "tmpl:supply:" .. tostring(item.key or i), ctx, seed)
        if item.equippedSlot == "primary" or item.equipSlot == "primary" then
            equipment.primaryFullType = item.fullType or item.type
        end
    end

    -- Emit call-site authored / Unique NPC startingItems (superseding primary hand if authored).
    local authoredItems = type(options.startingItems) == "table" and options.startingItems or {}
    for i = 1, #authoredItems do
        local item = Util.clone(authoredItems[i])
        local eqSlot = Util.text(item.equippedSlot, Util.text(item.equipSlot, nil))
        if eqSlot == "primary" then
            -- Clear previously auto-equipped primary slot if an authored primary item exists.
            for s = 1, #starterItems do
                if starterItems[s].equippedSlot == "primary" then
                    starterItems[s].equippedSlot = nil
                end
            end
            equipment.primaryFullType = item.fullType or item.type
            if isFirearmType(equipment.primaryFullType) then
                weaponMode = meleeEntry and "mixed" or "ranged"
            end
        end
        local emitted = emitItem(starterItems, seenWorn, bagItemID, item,
            "tmpl:authored:" .. tostring(item.key or i), ctx, seed)
        if emitted and emitted.maxWeight and not bagItemID then
            bagItemID = emitted.itemId or emitted.key
        end
    end

    if trace then
        trace.weaponMode = weaponMode
        trace.primaryWeapon = equipment.primaryFullType
    end

    return {
        bagType = bagType,
        bagItemID = bagItemID,
        starterItems = starterItems,
        equipment = equipment,
        weaponMode = weaponMode,
        primaryWeapon = primaryEntry,
        reserveWeapon = reserveEntry,
        meleeWeapon = meleeEntry,
        rangedWeapon = rangedEntry,
        worldAgeBucket = applyWorldAge and worldAgeBucket or nil,
        trace = trace,
    }
end

return Resolver
