-- Provider-neutral Unique NPC definition catalog and actor generator.
-- Produces the exact same canonical Core actor schema (identity, appearance,
-- personalInventory.equipment.worn) used by archetypes, DTAbstract, DTLive,
-- and ProjectHoomans so live bodies and portraits maintain 1:1 parity.
-- Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local Factory = require "PsychopatzCore/Actors/PsychopatzActorFactory"

local UniqueNPCs = {}
UniqueNPCs.SCHEMA_VERSION = 2
UniqueNPCs.Definitions = UniqueNPCs.Definitions or {}
UniqueNPCs.Ordered = UniqueNPCs.Ordered or {}

local function _sortAsc(a, b)
    return tostring(a) < tostring(b)
end

local function safeID(value)
    local text = Util.text(value, nil)
    if not text or #text < 3 or #text > 128 then return nil end
    if string.match(text, "^[%w_%-%.:]+$") == nil then return nil end
    return text
end

function UniqueNPCs.Normalize(definition)
    if type(definition) ~= "table" then
        return nil, "invalid_definition"
    end
    local id = safeID(definition.uniqueDefinitionId or definition.id)
    if not id then return nil, "unique_definition_id_required" end
    local displayName = Util.text(definition.displayName, nil)
    if not displayName then return nil, "display_name_required:" .. id end
    local isFemale = definition.isFemale
    if type(isFemale) ~= "boolean" then
        local gender = string.lower(tostring(
            definition.gender
            or (type(definition.identity) == "table" and definition.identity.gender)
            or "male"
        ))
        isFemale = (gender == "female")
    end

    local output = Util.clone(definition)
    output.id = id
    output.uniqueDefinitionId = id
    output.displayName = displayName
    output.isFemale = isFemale
    output.gender = isFemale and "female" or "male"
    output.archetypeID = Util.text(definition.archetypeID, "general")
    output.identitySeed = definition.identitySeed
        or definition.generationSeed
        or id
    return output
end

function UniqueNPCs.Register(definition, options)
    options = type(options) == "table" and options or {}
    local normalized, reason = UniqueNPCs.Normalize(definition)
    if not normalized then return false, reason end
    local existing = UniqueNPCs.Definitions[normalized.id]
    if existing and options.override ~= true then
        return false, "duplicate_unique_definition:" .. normalized.id
    end
    if not existing then
        UniqueNPCs.Ordered[#UniqueNPCs.Ordered + 1] = normalized.id
    end
    UniqueNPCs.Definitions[normalized.id] = normalized
    return true, normalized.id
end

function UniqueNPCs.Unregister(id)
    id = safeID(id)
    if not id or not UniqueNPCs.Definitions[id] then
        return false, "definition_missing"
    end
    UniqueNPCs.Definitions[id] = nil
    for i = #UniqueNPCs.Ordered, 1, -1 do
        if UniqueNPCs.Ordered[i] == id then
            table.remove(UniqueNPCs.Ordered, i)
        end
    end
    return true
end

function UniqueNPCs.Get(id)
    id = safeID(id)
    if not id or not UniqueNPCs.Definitions[id] then return nil end
    return Util.clone(UniqueNPCs.Definitions[id])
end

function UniqueNPCs.Has(id)
    id = safeID(id)
    return id ~= nil and UniqueNPCs.Definitions[id] ~= nil
end

function UniqueNPCs.List()
    local output = {}
    for i = 1, #UniqueNPCs.Ordered do
        local def = UniqueNPCs.Definitions[UniqueNPCs.Ordered[i]]
        if def then output[#output + 1] = Util.clone(def) end
    end
    return output
end

-- Converts a unique NPC definition (or registered ID) into a canonical Core
-- actor creation spec with resolved appearance garments and explicit starting
-- items unified in starterItems using canonical ItemBodyLocation wornSlots.
function UniqueNPCs.BuildActorSpec(defOrID, options)
    options = type(options) == "table" and options or {}
    local def = type(defOrID) == "table" and defOrID or UniqueNPCs.Get(defOrID)
    if not def then return nil, "unique_definition_not_found" end
    local normalized, reason = UniqueNPCs.Normalize(def)
    if not normalized then return nil, reason end

    local actorId = Util.text(options.actorId or options.id, nil)
        or ("unique:" .. normalized.id)
    local seed = options.seed or normalized.identitySeed or actorId
    local identity = type(normalized.identity) == "table"
        and Util.clone(normalized.identity) or {}
    identity.displayName = normalized.displayName
    identity.gender = normalized.gender
    identity.isFemale = normalized.isFemale
    identity.identitySeed = seed
    identity.archetypeID = normalized.archetypeID
    identity.survivor = type(identity.survivor) == "table"
        and identity.survivor or {}
    identity.survivor.gender = normalized.gender

    local appearance = type(normalized.appearance) == "table"
        and Util.clone(normalized.appearance) or nil
    local starterItems = {}
    local wornSeen = {}

    local function pushStarter(entry, fallbackSlot)
        if type(entry) ~= "table" then return end
        local fullType = Util.text(entry.fullType or entry.type, nil)
        if not fullType then return end
        local rawSlot = entry.wornSlot or entry.bodyLocation or fallbackSlot
        local resolvedSlot = rawSlot
            and Factory.ResolveBodyLocation(fullType, rawSlot)
            or nil
        if resolvedSlot then
            if wornSeen[resolvedSlot] then resolvedSlot = nil end
            if resolvedSlot then wornSeen[resolvedSlot] = true end
        end
        starterItems[#starterItems + 1] = {
            fullType = fullType,
            type = fullType,
            quantity = math.max(1, math.floor(tonumber(entry.quantity or entry.stack) or 1)),
            stack = math.max(1, math.floor(tonumber(entry.stack or entry.quantity) or 1)),
            wornSlot = resolvedSlot,
            equippedSlot = entry.equippedSlot or entry.equipSlot,
            attachedSlot = entry.attachedSlot,
            key = Util.text(entry.key or entry.templateKey, nil),
            itemState = type(entry.itemState) == "table" and Util.clone(entry.itemState) or nil,
        }
    end

    -- 1. Authored explicit startingItems / equipment first so they win slots.
    if type(normalized.startingItems) == "table" then
        for i = 1, #normalized.startingItems do
            pushStarter(normalized.startingItems[i], nil)
        end
    end
    local eq = type(normalized.equipment) == "table" and normalized.equipment or nil
    if eq then
        if type(eq.worn) == "table" then
            local slots = {}
            for slot in pairs(eq.worn) do slots[#slots + 1] = tostring(slot) end
            PC_Util.sort(slots, _sortAsc)
            for i = 1, #slots do
                local slot = slots[i]
                local ft = eq.worn[slot]
                if ft then
                    pushStarter({ fullType = ft, wornSlot = slot }, slot)
                end
            end
        end
        if eq.primaryFullType then
            pushStarter({ fullType = eq.primaryFullType, equippedSlot = "primary" }, nil)
        end
        if eq.secondaryFullType then
            pushStarter({ fullType = eq.secondaryFullType, equippedSlot = "secondary" }, nil)
        end
    end

    -- 2. Authored appearance slot items fill any remaining worn slots.
    if type(appearance) == "table" then
        local slots = (type(appearance.policy) == "table" and appearance.policy.slots)
            or appearance.slots
        if type(slots) == "table" then
            local keys = {}
            for k in pairs(slots) do keys[#keys + 1] = tostring(k) end
            PC_Util.sort(keys, _sortAsc)
            for i = 1, #keys do
                local k = keys[i]
                local slot = slots[k]
                if type(slot) == "table"
                    and (slot.mode == "item" or slot.mode == "selected")
                    and (slot.type or slot.fullType)
                then
                    pushStarter({
                        fullType = slot.type or slot.fullType,
                        wornSlot = slot.wornSlot or slot.bodyLocation or k,
                        itemState = slot.itemState,
                    }, k)
                end
            end
        end
    end

    local extensions = type(normalized.extensions) == "table"
        and Util.clone(normalized.extensions) or {}
    extensions["PsychopatzCore.UniqueNPC"] = {
        uniqueDefinitionId = normalized.id,
        version = tonumber(normalized.version) or 1,
    }

    return {
        actorId = actorId,
        ownerMod = Util.text(options.ownerMod or normalized.sourceMod, "PsychopatzCore"),
        archetypeID = normalized.archetypeID,
        identitySeed = seed,
        identity = identity,
        appearance = appearance,
        starterItems = #starterItems > 0 and starterItems or nil,
        persona = normalized.persona,
        knowledge = normalized.knowledge,
        extensions = extensions,
        source = {
            kind = "unique_npc",
            uniqueDefinitionId = normalized.id,
        },
        world = options.world,
    }
end

-- Creates and registers a canonical Core actor from a unique NPC definition.
function UniqueNPCs.Generate(defOrID, options, registry)
    local spec, reason = UniqueNPCs.BuildActorSpec(defOrID, options)
    if not spec then return nil, reason end
    local target = registry
        or (PsychopatzCore and PsychopatzCore.Actors and PsychopatzCore.Actors.DefaultRegistry)
    if not target or type(target.Create) ~= "function" then
        return nil, "actor_registry_unavailable"
    end
    return target:Create(spec)
end

return UniqueNPCs
