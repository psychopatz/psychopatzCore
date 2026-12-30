-- Canonical Actor Archetype Registry with `extends` inheritance and single
-- unified loadout resolution via PsychopatzLoadoutResolver.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort).

local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local Json = require "PsychopatzCore/Serialization/PsychopatzJson"
local Archetype = require "PsychopatzCore/Actors/PsychopatzActorArchetype"
local Factory = require "PsychopatzCore/Actors/PsychopatzActorFactory"
local LoadoutResolver = require "PsychopatzCore/Actors/PsychopatzLoadoutResolver"
local LoadoutPools = require "PsychopatzCore/Actors/PsychopatzLoadoutPools"

local Registry = {}
Registry.__index = Registry

local MAX_EXTENDS_DEPTH = 16

local function fingerprint(value)
    return Json.Fingerprint(Json.Encode(value))
end

local function sameDefinition(left, right)
    return fingerprint(left) == fingerprint(right)
end

local function normalizeAlias(value)
    return Util.text(value, nil)
end

local function itemType(value)
    if type(value) == "table" then
        return Util.text(value.fullType, Util.text(value.type, nil))
    end
    return Util.text(value, nil)
end

local function hasTableEntries(tbl)
    if type(tbl) ~= "table" then return false end
    for _ in pairs(tbl) do return true end
    return false
end

local function copyAppearanceItem(value)
    local fullType = itemType(value)
    if not fullType then return nil end
    if type(value) == "table" then
        local output = Util.clone(value)
        output.fullType = fullType
        output.type = fullType
        if Factory and type(Factory.ResolveBodyLocation) == "function" then
            output.wornSlot = Factory.ResolveBodyLocation(fullType, output.wornSlot or output.bodyLocation)
        end
        return output
    end
    return {
        fullType = fullType,
        type = fullType,
        wornSlot = Factory and type(Factory.ResolveBodyLocation) == "function"
            and Factory.ResolveBodyLocation(fullType) or nil,
    }
end

local function pickVariant(pool, seed, archetypeID, usedOutfits)
    local count = type(pool) == "table" and #pool or 0
    if count == 0 then return nil, nil end
    local start = (Util.hash(tostring(seed) .. ":appearance:" .. archetypeID) + 7) % count + 1
    if type(usedOutfits) == "table" then
        for offset = 0, count - 1 do
            local idx = ((start - 1 + offset) % count) + 1
            local key = tostring(archetypeID) .. ":" .. tostring(idx)
            if not usedOutfits[key] then
                usedOutfits[key] = true
                return pool[idx], idx
            end
        end
    end
    return pool[start], start
end

local function appearancePlan(source, gender, seed, archetypeID, usedOutfits)
    local input = type(source) == "table" and source or {}
    local variants = input.variants or input.looks
    local items = {}
    local specs = {}

    if type(variants) ~= "table" then
        local resolved = type(input.resolved) == "table" and input.resolved or {}
        local values = resolved.outfitItemSpecs or resolved.outfitItems or {}
        for index = 1, #values do
            local item = copyAppearanceItem(values[index])
            if item then
                items[#items + 1] = item.fullType
                specs[#specs + 1] = item
            end
        end
        local slotMap = (type(input.policy) == "table" and type(input.policy.slots) == "table" and input.policy.slots)
            or (type(input.slots) == "table" and input.slots)
            or nil
        if #specs == 0 and slotMap then
            local slotKeys = {}
            for sk in pairs(slotMap) do slotKeys[#slotKeys + 1] = tostring(sk) end
            PCUtil.sort(slotKeys, PCUtil.compareStringAsc)
            for si = 1, #slotKeys do
                local sk = slotKeys[si]
                local entry = slotMap[sk]
                if type(entry) == "table"
                    and (entry.mode == nil or entry.mode == "item" or entry.mode == "selected")
                    and (entry.type or entry.fullType)
                then
                    local item = copyAppearanceItem({
                        fullType = entry.fullType or entry.type,
                        wornSlot = entry.wornSlot or entry.bodyLocation or sk,
                        itemState = entry.itemState,
                    })
                    if item then
                        items[#items + 1] = item.fullType
                        specs[#specs + 1] = item
                    end
                elseif type(entry) == "string" and entry ~= "" then
                    local item = copyAppearanceItem({ fullType = entry, wornSlot = sk })
                    if item then
                        items[#items + 1] = item.fullType
                        specs[#specs + 1] = item
                    end
                end
            end
            local cloned = Util.clone(input)
            cloned.resolved = type(cloned.resolved) == "table" and cloned.resolved or {}
            cloned.resolved.outfitItems = items
            cloned.resolved.outfitItemSpecs = specs
            cloned.resolved.gender = tostring(gender or "male"):lower()
            return cloned, specs, Util.clone(input.spawnOutfit or {})
        end
        return Util.clone(input), specs, Util.clone(input.spawnOutfit or {})
    end

    gender = tostring(gender or "male"):lower()
    local pool = variants[gender] or variants.male or variants.female
    if type(pool) ~= "table" then pool = {} end
    local variant = pickVariant(pool, seed, archetypeID, usedOutfits)
    local values
    if type(variant) == "table" and type(variant.items) == "table" then
        values = variant.items
    else
        values = type(variant) == "table" and variant or {}
    end

    for index = 1, #values do
        local item = copyAppearanceItem(values[index])
        if item then
            items[#items + 1] = item.fullType
            specs[#specs + 1] = item
        end
    end

    local spawnOutfit = Util.clone(input.spawnOutfit or {})
    return {
        schemaVersion = 2,
        mode = "authored",
        authority = "authored",
        policy = {
            schemaVersion = 2,
            mode = "authored",
            authority = "authored",
            outfit = { mode = "random" },
            slots = {},
        },
        resolved = {
            outfitMode = "random",
            outfitItems = items,
            outfitItemSpecs = specs,
            gender = gender,
        },
    }, specs, spawnOutfit
end

local function selectedIdentity(definition, options, seed)
    local source = type(options.identity) == "table"
        and Util.clone(options.identity) or {}
    local profiles = type(definition.identity) == "table"
        and definition.identity.profiles or nil
    local survivor = type(source.survivor) == "table"
        and source.survivor or {}
    local gender = Util.text(source.gender, nil)
        or (source.isFemale == true and "female" or nil)
        or (options.isFemale == true and "female" or nil)
        or (options.isFemale == false and "male" or nil)
        or Util.text(definition.identity and definition.identity.gender, nil)
        or "male"

    local sourceHasValue = hasTableEntries(source)
    if type(profiles) == "table" and #profiles > 0 and not sourceHasValue then
        local profileIndex = tonumber(options.identityIndex)
        local profile
        if profileIndex then
            profileIndex = math.max(1, math.floor(profileIndex))
            profile = profiles[((profileIndex - 1) % #profiles) + 1]
        else
            profile = Util.pick(profiles, tostring(seed) .. ":identity", 17)
        end
        if type(profile) == "table" then source = Util.clone(profile) end
        survivor = type(source.survivor) == "table" and source.survivor or {}
        gender = Util.text(source.gender, gender)
    end

    local forename = Util.text(source.forename, Util.text(survivor.forename, nil))
    local surname = Util.text(source.surname, Util.text(survivor.surname, nil))
    source.schemaVersion = tonumber(source.schemaVersion) or 1
    source.identitySeed = seed
    source.archetypeID = definition.id
    source.gender = gender
    source.survivor = Util.clone(survivor)
    source.survivor.gender = gender
    if forename then source.survivor.forename = forename end
    if surname then source.survivor.surname = surname end
    if not source.displayName and forename and surname then
        source.displayName = forename .. " " .. surname
    end
    return source
end

local function mergeInherited(parent, child)
    local out = Util.clone(parent)
    out.id = child.id
    out.extends = child.extends
    out.label = child.label or out.label
    out.sourceMod = child.sourceMod or out.sourceMod
    out.visualProfile = child.visualProfile or out.visualProfile
    out.role = child.role or out.role
    if child.spawnWeight ~= nil then out.spawnWeight = child.spawnWeight end
    if type(child.resourceWeights) == "table" then
        out.resourceWeights = Util.clone(child.resourceWeights)
    end
    if child.excludeFromRandomRoll ~= nil then
        out.excludeFromRandomRoll = child.excludeFromRandomRoll
    end
    out.aliases = Util.clone(child.aliases or {})

    -- Union tags cleanly.
    local tagSeen = {}
    local mergedTags = {}
    for _, list in ipairs({ parent.tags or {}, child.tags or {} }) do
        for i = 1, #list do
            if not tagSeen[list[i]] then
                tagSeen[list[i]] = true
                mergedTags[#mergedTags + 1] = list[i]
            end
        end
    end
    out.tags = mergedTags

    if hasTableEntries(child.identity) then
        out.identity = Util.clone(child.identity)
    end
    if hasTableEntries(child.appearance) then
        out.appearance = Util.clone(child.appearance)
    end

    out.skillBias = Util.clone(parent.skillBias or {})
    for skillID, bias in pairs(child.skillBias or {}) do
        out.skillBias[skillID] = Util.clone(bias)
    end

    local pInv = type(parent.inventory) == "table" and parent.inventory or {}
    local cInv = type(child.inventory) == "table" and child.inventory or {}
    local mergedKit = Util.clone(pInv.kit or {})
    for slotKey, slotVal in pairs(cInv.kit or {}) do
        if slotVal == false then
            mergedKit[slotKey] = false
        else
            mergedKit[slotKey] = Util.clone(slotVal)
        end
    end
    out.inventory = {
        bagChoices = #(cInv.bagChoices or {}) > 0
            and Util.clone(cInv.bagChoices)
            or Util.clone(pInv.bagChoices or {}),
        attached = hasTableEntries(cInv.attached)
            and Util.clone(cInv.attached)
            or Util.clone(pInv.attached or {}),
        items = #(cInv.items or {}) > 0
            and Util.clone(cInv.items)
            or Util.clone(pInv.items or {}),
        kit = mergedKit,
        equipment = hasTableEntries(cInv.equipment)
            and Util.clone(cInv.equipment)
            or Util.clone(pInv.equipment or {}),
    }

    out.extensions = Util.clone(parent.extensions or {})
    for extKey, extVal in pairs(child.extensions or {}) do
        out.extensions[extKey] = Util.clone(extVal)
    end
    return out
end

function Registry.new()
    return setmetatable({
        definitions = {},
        aliases = {},
        errors = {},
        revision = 0,
        _resolvedCache = {},
        _resolvedRevision = -1,
    }, Registry)
end

function Registry:ResolveID(value)
    local id = normalizeAlias(value)
    if not id then return nil end
    if self.aliases[id] then return self.aliases[id] end
    if self.definitions[id] then return id end
    local lower = string.lower(id)
    if self.aliases[lower] then return self.aliases[lower] end
    if self.definitions[lower] then return lower end
    return nil
end

function Registry:Register(source)
    local definition, reason = Archetype.Normalize(source)
    if not definition then
        self.errors[#self.errors + 1] = {
            id = type(source) == "table" and source.id or nil,
            reason = reason,
        }
        return false, reason
    end

    local existing = self.definitions[definition.id]
    if existing then
        if sameDefinition(existing, definition) then
            return true, "already_registered"
        end
        self.errors[#self.errors + 1] = {
            id = definition.id,
            reason = "archetype_id_conflict",
        }
        return false, "archetype_id_conflict"
    end

    for aliasIndex = 1, #definition.aliases do
        local alias = definition.aliases[aliasIndex]
        local resolved = self:ResolveID(alias)
        if resolved and resolved ~= definition.id then
            self.errors[#self.errors + 1] = {
                id = definition.id,
                reason = "archetype_alias_conflict:" .. tostring(alias),
            }
            return false, "archetype_alias_conflict"
        end
    end

    self.definitions[definition.id] = definition
    self.aliases[definition.id] = definition.id
    for aliasIndex = 1, #definition.aliases do
        self.aliases[definition.aliases[aliasIndex]] = definition.id
    end
    self.revision = self.revision + 1
    return true, "registered"
end

function Registry:Get(value)
    local id = self:ResolveID(value)
    local definition = id and self.definitions[id] or nil
    return definition and Util.clone(definition) or nil
end

function Registry:Has(value)
    return self:ResolveID(value) ~= nil
end

-- Returns a definition with its full `extends` parent chain flattened.
function Registry:GetResolved(value)
    local id = self:ResolveID(value)
    if not id then return nil, "archetype_not_found" end

    if self._resolvedRevision ~= self.revision then
        self._resolvedCache = {}
        self._resolvedRevision = self.revision
    end
    if self._resolvedCache[id] then
        return Util.clone(self._resolvedCache[id])
    end

    local chain = {}
    local seen = {}
    local cursor = id
    while cursor do
        if seen[cursor] then
            return nil, "archetype_extends_cycle:" .. tostring(cursor)
        end
        if #chain >= MAX_EXTENDS_DEPTH then
            return nil, "archetype_extends_depth_exceeded"
        end
        local def = self.definitions[cursor]
        if not def then
            return nil, "archetype_parent_not_found:" .. tostring(cursor)
        end
        seen[cursor] = true
        chain[#chain + 1] = def
        cursor = def.extends and self:ResolveID(def.extends) or def.extends
    end

    local resolved = Util.clone(chain[#chain])
    for i = #chain - 1, 1, -1 do
        resolved = mergeInherited(resolved, chain[i])
    end
    self._resolvedCache[id] = resolved
    return Util.clone(resolved)
end

-- Resolve one authored archetype into the single canonical provider-neutral
-- actor plan used by Core Registry, SurvivorWorld, ProjectHoomans, and
-- DynamicTrading.
function Registry:ResolvePlan(value, options)
    options = type(options) == "table" and options or {}
    local definition, resolveErr = self:GetResolved(value)
    if not definition then
        return nil, resolveErr or "archetype_not_found"
    end

    local seed = options.seed or options.identitySeed or options.actorId or definition.id
    local identity = selectedIdentity(definition, options, seed)
    local usedOutfits = type(options.groupUsed) == "table"
        and options.groupUsed.outfits or nil
    local appearanceSource = type(options.appearance) == "table"
        and options.appearance or definition.appearance
    local appearance, appearanceItems, spawnOutfit = appearancePlan(
        appearanceSource,
        identity.gender,
        seed,
        definition.id,
        usedOutfits
    )
    if type(appearance) == "table" and type(appearance.resolved) == "table" then
        for _, key in ipairs({
            "skinTone", "skinTexture", "skinColor", "hairModel",
            "hairColor", "beardModel",
        }) do
            if identity.survivor[key] == nil then
                identity.survivor[key] = Util.clone(appearance.resolved[key])
            end
        end
    end

    local loadoutOpts = Util.clone(options)
    loadoutOpts.seed = seed
    loadoutOpts.appearanceItems = appearanceItems
    local loadout = LoadoutResolver.Resolve(definition, loadoutOpts)

    return {
        schemaVersion = 2,
        archetypeID = definition.id,
        sourceID = normalizeAlias(value),
        definition = definition,
        identity = identity,
        appearance = appearance,
        appearanceItems = appearanceItems,
        spawnOutfit = spawnOutfit,
        inventory = Util.clone(definition.inventory),
        bagType = loadout.bagType,
        bagItemID = loadout.bagItemID,
        starterItems = loadout.starterItems,
        equipment = loadout.equipment,
        weaponMode = loadout.weaponMode,
        primaryWeapon = loadout.primaryWeapon,
        reserveWeapon = loadout.reserveWeapon,
        meleeWeapon = loadout.meleeWeapon,
        rangedWeapon = loadout.rangedWeapon,
        worldAgeBucket = loadout.worldAgeBucket,
        trace = loadout.trace,
    }
end

function Registry:Extend(id, patch)
    local key = normalizeAlias(id)
    if not key or not self.definitions[key] then
        local resolved = self:ResolveID(key)
        if not resolved then
            self.errors[#self.errors + 1] = {
                id = key,
                reason = "archetype_not_found",
            }
            return false, "archetype_not_found"
        end
        key = resolved
    end
    if type(patch) ~= "table" then return false, "archetype_patch_invalid" end

    local def = self.definitions[key]
    local changed = false

    if type(patch.extensions) == "table" then
        def.extensions = def.extensions or {}
        for extKey, extVal in pairs(patch.extensions) do
            if not Util.isNamespacedKey(extKey) then
                return false, "extension_namespace_invalid"
            end
            if not Util.isSerializable(extVal) then
                return false, "extension_not_serializable"
            end
            local prev = def.extensions[extKey]
            if not prev or not sameDefinition(prev, extVal) then
                def.extensions[extKey] = Util.clone(extVal)
                changed = true
            end
        end
    end

    if type(patch.tags) == "table" then
        def.tags = def.tags or {}
        local seen = {}
        for i = 1, #def.tags do seen[def.tags[i]] = true end
        for i = 1, #patch.tags do
            local tag = Util.text(patch.tags[i], nil)
            if tag and not seen[tag] then
                seen[tag] = true
                def.tags[#def.tags + 1] = tag
                changed = true
            end
        end
    end

    if patch.role ~= nil and (def.role == nil or def.role == "") then
        def.role = Util.text(patch.role, nil)
        changed = true
    end
    if patch.visualProfile ~= nil and (def.visualProfile == nil or def.visualProfile == "") then
        def.visualProfile = Util.text(patch.visualProfile, nil)
        changed = true
    end
    if tonumber(patch.spawnWeight) and tonumber(patch.spawnWeight) > 0
        and def.spawnWeight ~= tonumber(patch.spawnWeight)
    then
        def.spawnWeight = tonumber(patch.spawnWeight)
        changed = true
    end
    if type(patch.resourceWeights) == "table" then
        local normPatch = Archetype.Normalize({
            id = def.id,
            resourceWeights = patch.resourceWeights,
        })
        if normPatch and type(normPatch.resourceWeights) == "table"
            and (not def.resourceWeights or not sameDefinition(def.resourceWeights, normPatch.resourceWeights))
        then
            def.resourceWeights = normPatch.resourceWeights
            changed = true
        end
    end

    if changed then
        self.revision = self.revision + 1
        return true, "extended"
    end
    return true, "already_extended"
end

function Registry:ListByExtension(extKey)
    local key = Util.text(extKey, nil)
    if not key then return {} end
    local ids = {}
    for id, def in pairs(self.definitions) do
        if type(def.extensions) == "table" and def.extensions[key] ~= nil then
            ids[#ids + 1] = id
        end
    end
    PCUtil.sort(ids, PCUtil.compareStringAsc)
    local output = {}
    for i = 1, #ids do
        output[#output + 1] = Util.clone(self.definitions[ids[i]])
    end
    return output
end

function Registry:List()
    local output = {}
    local ids = {}
    for id in pairs(self.definitions) do ids[#ids + 1] = id end
    PCUtil.sort(ids, PCUtil.compareStringAsc)
    for i = 1, #ids do
        output[#output + 1] = Util.clone(self.definitions[ids[i]])
    end
    return output
end

function Registry:ValidateAll()
    local issues = {}
    local ids = {}
    for id in pairs(self.definitions) do ids[#ids + 1] = id end
    PCUtil.sort(ids, PCUtil.compareStringAsc)
    local hasPools = #LoadoutPools.ListPools() > 0
    for i = 1, #ids do
        local id = ids[i]
        local resolved, err = self:GetResolved(id)
        if not resolved then
            issues[#issues + 1] = "archetype_resolve_failed:" .. id .. ":" .. tostring(err)
        elseif hasPools and type(resolved.inventory) == "table" and type(resolved.inventory.kit) == "table" then
            for slotKey, slotSpec in pairs(resolved.inventory.kit) do
                if type(slotSpec) == "table" and type(slotSpec.pool) == "string" then
                    if not LoadoutPools.PeekPool(slotSpec.pool) then
                        issues[#issues + 1] = "missing_pool:" .. id .. "." .. tostring(slotKey) .. "=" .. slotSpec.pool
                    end
                end
            end
        end
    end
    return #issues == 0, issues
end

function Registry:ListErrors()
    return Util.clone(self.errors)
end

function Registry:Count()
    local count = 0
    for _ in pairs(self.definitions) do count = count + 1 end
    return count
end

return Registry
