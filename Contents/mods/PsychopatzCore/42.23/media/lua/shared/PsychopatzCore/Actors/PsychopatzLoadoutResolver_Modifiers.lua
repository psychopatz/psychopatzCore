-- Kit/trait/world-context modifier helpers for PsychopatzLoadoutResolver.
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local PCUtil = require "PsychopatzCore/Collections/PC_Util"

return function(_, Internal)
    local function sortTextAsc(a, b)
        return tostring(a) < tostring(b)
    end

    function Internal.isPlayerOwnedContext(options)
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
        return gen ~= nil and tostring(gen.source or "") == "starting_companion_trait"
    end

    function Internal.buildTagSet(tags)
        local set = {}
        if type(tags) ~= "table" then return set end
        for i = 1, #tags do
            local t = Util.text(tags[i], nil)
            if t then set[string.lower(t)] = true end
        end
        return set
    end

    function Internal.buildTraitSet(traits)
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

    function Internal.mergeKitPatch(target, patch, replaceKit)
        if type(patch) ~= "table" then return target end
        if replaceKit == true then target = {} end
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

    Internal.combineBias = combineBias

    function Internal.collectTraitLoadoutEffects(traitList)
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

    local DEFAULT_ROLE_KIT_MODIFIERS = {
        guard = {
            slotBias = {
                rangedWeapon = { mult = 1.65, add = 35, min = 85, max = 100 },
                meleeWeapon = { mult = 1.35, add = 20, min = 80, max = 100 },
            },
            kit = {
                rangedWeapon = {
                    pool = "ranged.sidearm",
                    chance = { base = "sandbox", mult = 1.65, add = 35, min = 85, max = 100 },
                },
                meleeWeapon = {
                    pool = "melee.combat",
                    chance = { base = "sandbox", mult = 1.35, add = 20, min = 80, max = 100 },
                },
                pocket = { pool = "pocket.combat", chance = 75 },
            },
        },
        enforcer = {
            slotBias = {
                rangedWeapon = { mult = 1.50, add = 25, min = 75, max = 100 },
                meleeWeapon = { mult = 1.30, add = 20, min = 80, max = 100 },
            },
            kit = {
                meleeWeapon = { pool = "melee.combat", chance = { base = "sandbox", mult = 1.30, add = 20, min = 80, max = 100 } },
            },
        },
    }

    function Internal.applyRoleKitModifiers(kit, slotBiases, factionRole, explicitRoleMods)
        local roleKey = factionRole and string.lower(tostring(factionRole)) or nil
        if not roleKey or roleKey == "" then return kit end
        local defaultMod = DEFAULT_ROLE_KIT_MODIFIERS[roleKey]
        if type(defaultMod) == "table" then
            if type(defaultMod.kit) == "table" then
                for k, v in pairs(defaultMod.kit) do
                    -- Preserve archetype's own ranged pool (e.g. shotgun/rifle) if already authored,
                    -- while elevating chance and guaranteeing combat-viable guard gear.
                    if k == "rangedWeapon" and type(kit.rangedWeapon) == "table" and kit.rangedWeapon.pool then
                        local merged = Util.clone(kit.rangedWeapon)
                        merged.chance = Util.clone(v.chance)
                        kit.rangedWeapon = merged
                    else
                        kit = Internal.mergeKitPatch(kit, { [k] = v }, false)
                    end
                end
            end
            if type(defaultMod.slotBias) == "table" then
                for k, b in pairs(defaultMod.slotBias) do
                    slotBiases[tostring(k)] = combineBias(slotBiases[tostring(k)], b)
                end
            end
        end
        if type(explicitRoleMods) == "table" then
            local roleSpec = explicitRoleMods[roleKey] or (explicitRoleMods.kit or explicitRoleMods.slotBias) and explicitRoleMods or nil
            if type(roleSpec) == "table" then
                if type(roleSpec.kit) == "table" then
                    kit = Internal.mergeKitPatch(kit, roleSpec.kit, false)
                end
                if type(roleSpec.slotBias) == "table" then
                    for k, b in pairs(roleSpec.slotBias) do
                        slotBiases[tostring(k)] = combineBias(slotBiases[tostring(k)], b)
                    end
                end
            end
        end
        return kit
    end

    function Internal.applyWorldContextModifiers(kit, slotBiases, ctx)
        local wc = ctx.worldContext
        if type(wc) ~= "table" or not ctx.applyWorldAge then return end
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
end
