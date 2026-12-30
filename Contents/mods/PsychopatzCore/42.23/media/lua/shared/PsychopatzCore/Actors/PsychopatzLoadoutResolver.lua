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

local Resolver = {}
local Internal = {}

Resolver.BAG_ITEM_ID = "tmpl:bag:0"

local RESERVED_SLOTS = {
    bag = true,
    meleeWeapon = true,
    rangedWeapon = true,
}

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

Internal.hashUnit = hashUnit
Internal.rollPercent = rollPercent

do local _m = require "PsychopatzCore/Actors/PsychopatzLoadoutResolver_Modifiers"; _m(Resolver, Internal) end
do local _m = require "PsychopatzCore/Actors/PsychopatzLoadoutResolver_PoolPick"; _m(Resolver, Internal) end

local isPlayerOwnedContext = Internal.isPlayerOwnedContext
local buildTagSet = Internal.buildTagSet
local buildTraitSet = Internal.buildTraitSet
local mergeKitPatch = Internal.mergeKitPatch
local combineBias = Internal.combineBias
local collectTraitLoadoutEffects = Internal.collectTraitLoadoutEffects
local applyRoleKitModifiers = Internal.applyRoleKitModifiers
local applyWorldContextModifiers = Internal.applyWorldContextModifiers
local resolveSlotEntry = Internal.resolveSlotEntry
local isFirearmType = Internal.isFirearmType
local emitItem = Internal.emitItem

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

    -- 1. Base archetype kit (supports `loadout.kit` as well as `bagChoices`/`items`).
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

    -- 2b. Role combat/utility kit overlay (separates factionRole from archetypeID).
    if type(applyRoleKitModifiers) == "function" and ctx.factionRole then
        local explicitRoleMods = options.roleKitModifiers
            or (type(options.factionKitModifiers) == "table" and options.factionKitModifiers.roleKitModifiers)
            or nil
        kit = applyRoleKitModifiers(kit, slotBiases, ctx.factionRole, explicitRoleMods)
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
    local skipKit = options.skipArchetypeKit == true
    local bagType = nil
    local bagItemID = nil
    local bagSpec = kit.bag
    if not skipKit and bagSpec ~= false then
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
    elseif skipKit and trace then
        trace.skipArchetypeKit = true
        trace.slots.bag = { skipped = true, reason = "skip_archetype_kit" }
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
    elseif not skipKit then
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
    if not skipKit then
        local extraSlotKeys = {}
        for slotKey in pairs(kit) do
            if not RESERVED_SLOTS[slotKey] then
                extraSlotKeys[#extraSlotKeys + 1] = slotKey
            end
        end
        PCUtil.sort(extraSlotKeys, PCUtil.compareStringAsc)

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

        -- Emit any explicit direct `inventory.items` defined on the archetype.
        local staticItems = type(invDef.items) == "table" and invDef.items or {}
        for i = 1, #staticItems do
            local item = Util.clone(staticItems[i])
            emitItem(starterItems, seenWorn, bagItemID, item,
                "tmpl:supply:" .. tostring(item.key or i), ctx, seed)
            if item.equippedSlot == "primary" or item.equipSlot == "primary" then
                equipment.primaryFullType = item.fullType or item.type
            end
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
