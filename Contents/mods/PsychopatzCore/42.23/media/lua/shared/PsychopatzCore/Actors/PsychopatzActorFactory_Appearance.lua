-- Generated and authored appearance normalization, compaction, and expansion.
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local Json = require "PsychopatzCore/Serialization/PsychopatzJson"

return function(Factory, Internal)
    local function compareKeyStrAsc(left, right)
        return tostring(left) < tostring(right)
    end

    local MALE_HAIR_MODELS = { "Baldspot", "Messy", "Short", "Recede" }
    local FEMALE_HAIR_MODELS = { "Ponytail", "Long2", "Bob", "StraightLong" }
    local HAIR_COLORS = {
        { r = 0.08, g = 0.05, b = 0.03 },
        { r = 0.25, g = 0.12, b = 0.05 },
        { r = 0.72, g = 0.55, b = 0.25 },
        { r = 0.48, g = 0.08, b = 0.03 },
    }
    local SKIN_TONES = { "light", "tan", "olive", "dark" }
    local SKIN_COLORS = {
        { r = 0.86, g = 0.68, b = 0.53 },
        { r = 0.72, g = 0.50, b = 0.36 },
        { r = 0.58, g = 0.38, b = 0.25 },
        { r = 0.38, g = 0.23, b = 0.15 },
    }
    local BEARDS = { "FullBeard", "Goatee", "Moustache", "ShortBoxedBeard" }

    -- Keep the visual contract provider-neutral: Core supplies canonical PZ
    -- ItemBodyLocation item specs so live bodies and portraits share one schema.
    local OUTFIT_LOADOUTS = {
        {
            profile = "caravan_casual",
            outfit = "Survivor",
            items = { "Base.Tshirt_DefaultTEXTURE_TINT", "Base.Trousers_Denim", "Base.Shoes_Random" },
            specs = {
                { type = "Base.Tshirt_DefaultTEXTURE_TINT", wornSlot = "Tshirt" },
                { type = "Base.Trousers_Denim", wornSlot = "Pants" },
                { type = "Base.Shoes_Random", wornSlot = "Shoes" },
            },
        },
        {
            profile = "caravan_workwear",
            outfit = "Survivor",
            items = { "Base.Shirt_Workman", "Base.Trousers_JeanBaggy", "Base.Shoes_WorkBoots" },
            specs = {
                { type = "Base.Shirt_Workman", wornSlot = "Shirt" },
                { type = "Base.Trousers_JeanBaggy", wornSlot = "Pants" },
                { type = "Base.Shoes_WorkBoots", wornSlot = "Shoes" },
            },
        },
        {
            profile = "caravan_field",
            outfit = "Survivor",
            items = { "Base.HoodieDOWN_WhiteTINT", "Base.Trousers_Padded", "Base.Shoes_HikingBoots" },
            specs = {
                { type = "Base.HoodieDOWN_WhiteTINT", wornSlot = "SweaterHat" },
                { type = "Base.Trousers_Padded", wornSlot = "Pants" },
                { type = "Base.Shoes_HikingBoots", wornSlot = "Shoes" },
            },
        },
        {
            profile = "caravan_formal",
            outfit = "Survivor",
            items = { "Base.Shirt_FormalWhite", "Base.Trousers_Suit", "Base.Shoes_Black" },
            specs = {
                { type = "Base.Shirt_FormalWhite", wornSlot = "Shirt" },
                { type = "Base.Trousers_Suit", wornSlot = "Pants" },
                { type = "Base.Shoes_Black", wornSlot = "Shoes" },
            },
        },
    }

    local function generatedAppearanceV1(seed, identity)
        local loadout = Util.pick(OUTFIT_LOADOUTS, seed, 13)
        local isFemale = identity.gender == "female"
        local resolved = {
            skinTone = Util.pick(SKIN_TONES, seed, 3),
            skinTexture = isFemale and "FemaleBody01" or "MaleBody01",
            skinColor = Util.clone(Util.pick(SKIN_COLORS, seed, 9)),
            hairModel = Util.pick(isFemale and FEMALE_HAIR_MODELS or MALE_HAIR_MODELS, seed, 5),
            hairColor = Util.clone(Util.pick(HAIR_COLORS, seed, 7)),
            beardModel = isFemale and "" or Util.pick(BEARDS, seed, 11),
            outfit = loadout.outfit,
            outfitMode = "item",
            outfitProfile = loadout.profile,
            outfitItems = Util.clone(loadout.items),
            outfitItemSpecs = Util.clone(loadout.specs),
            gender = identity.gender,
        }
        local policy = {
            schemaVersion = Factory.APPEARANCE_POLICY_SCHEMA,
            mode = "generated",
            seed = seed,
            generatorVersion = 1,
        }
        return policy, resolved
    end

    local function generatedAppearanceForVersion(version, seed, identity)
        version = Util.integer(version, 0)
        if version ~= 1 then
            return nil, nil, "appearance_generator_unsupported"
        end
        local policy, resolved = generatedAppearanceV1(seed, identity)
        return policy, resolved
    end

    local function buildGeneratedAppearance(seed, identity, version)
        local policy, resolved, reason = generatedAppearanceForVersion(version, seed, identity)
        if not policy then return nil, reason end
        return {
            policySchemaVersion = Factory.APPEARANCE_POLICY_SCHEMA,
            policy = policy,
            resolved = resolved,
            contract = {
                schemaVersion = Factory.APPEARANCE_CONTRACT_SCHEMA,
                mode = "GENERATED_DEFAULT",
                generator = {
                    seed = seed,
                    version = version,
                    archetypeID = identity.archetypeID,
                },
                policyHash = Json.Fingerprint(Json.Encode(policy)),
            },
        }
    end

    local function appearancePolicy(input)
        if type(input) ~= "table" then return nil, false end
        local policy = input.policy
        if type(policy) ~= "table" and input.schemaVersion ~= nil then policy = input end
        if type(policy) ~= "table" then return nil, false end
        local mode = policy.mode or input.mode
        local authored = mode == "authored" or mode == "AUTHORED_POLICY"
            or policy.authority == "authored"
            or (mode == nil and policy.schemaVersion ~= nil)
        if mode == "generated" or mode == "GENERATED_DEFAULT" then authored = false end
        return Util.clone(policy), authored
    end

    local function authoredSlotSpecs(policy)
        local specs = {}
        local slots = type(policy) == "table" and policy.slots or nil
        local keys = {}
        if type(slots) ~= "table" then return specs end
        for key in pairs(slots) do keys[#keys + 1] = key end
        PC_Util.sort(keys, compareKeyStrAsc)
        for _, key in ipairs(keys) do
            local slot = slots[key]
            if type(slot) == "table"
                and (slot.mode == "item" or slot.mode == "selected")
                and (slot.type or slot.fullType)
            then
                specs[#specs + 1] = {
                    type = slot.type or slot.fullType,
                    wornSlot = slot.wornSlot or slot.bodyLocation or key,
                    itemState = Util.clone(slot.itemState),
                }
            end
        end
        return specs
    end

    function Internal.normalizeAppearance(input, seed, identity)
        local policy, authored = appearancePolicy(input)
        if not authored then
            return buildGeneratedAppearance(seed, identity, Factory.GENERATOR_VERSION)
        end

        if Util.integer(policy.schemaVersion, 0) ~= Factory.APPEARANCE_POLICY_SCHEMA then
            return nil, "appearance_schema_unsupported"
        end

        local resolved = type(input) == "table" and input.resolved or nil
        if type(resolved) ~= "table" then
            resolved = {
                outfit = policy.outfit,
                slots = Util.clone(policy.slots),
                skinTone = policy.skinTone,
                hairModel = policy.hairModel,
                hairColor = policy.hairColor,
                beardModel = policy.beardModel,
                gender = identity.gender,
            }
        else
            resolved = Util.clone(resolved)
        end

        if type(resolved.outfitItemSpecs) ~= "table" or #resolved.outfitItemSpecs <= 0 then
            resolved.outfitItemSpecs = authoredSlotSpecs(policy)
        end
        if type(resolved.outfitItems) ~= "table" or #resolved.outfitItems <= 0 then
            resolved.outfitItems = {}
            for index, spec in ipairs(resolved.outfitItemSpecs) do
                resolved.outfitItems[index] = spec.type
            end
        end
        resolved.outfit = resolved.outfit or Util.clone(policy.outfit)
        resolved.outfitMode = resolved.outfitMode or (policy.outfit and policy.outfit.mode)
        resolved.skinTone = resolved.skinTone or policy.skinTone
        resolved.skinTexture = resolved.skinTexture
            or policy.skinTexture
            or (identity.survivor and identity.survivor.skinTexture)
        resolved.skinColor = resolved.skinColor or Util.clone(policy.skinColor)
        resolved.hairModel = resolved.hairModel or policy.hairModel
        resolved.hairColor = resolved.hairColor or Util.clone(policy.hairColor)
        resolved.beardModel = resolved.beardModel or policy.beardModel
        if resolved.hairStubble == nil then
            resolved.hairStubble = policy.hairStubble
                or (identity.survivor and identity.survivor.hairStubble)
        end
        if resolved.beardStubble == nil then
            resolved.beardStubble = policy.beardStubble
                or (identity.survivor and identity.survivor.beardStubble)
        end
        if resolved.chestHair == nil then
            resolved.chestHair = policy.chestHair
                or (identity.survivor and identity.survivor.chestHair)
        end
        resolved.gender = resolved.gender or identity.gender

        return {
            policySchemaVersion = Factory.APPEARANCE_POLICY_SCHEMA,
            policy = policy,
            resolved = resolved,
            contract = {
                schemaVersion = Factory.APPEARANCE_CONTRACT_SCHEMA,
                mode = "AUTHORED_POLICY",
                generator = {
                    seed = seed,
                    version = Factory.GENERATOR_VERSION,
                    archetypeID = identity.archetypeID,
                },
                policyHash = Json.Fingerprint(Json.Encode(policy)),
            },
        }
    end

    function Factory.CompactAppearance(appearance, identity)
        if type(appearance) ~= "table" or type(identity) ~= "table" then
            return nil, "appearance_identity_required"
        end
        local contract = type(appearance.contract) == "table" and appearance.contract or {}
        local generator = type(contract.generator) == "table" and contract.generator or {}
        if contract.mode == "GENERATED_DEFAULT" then
            local version = Util.integer(generator.version, Factory.GENERATOR_VERSION)
            local rebuilt, reason = buildGeneratedAppearance(identity.identitySeed, identity, version)
            if not rebuilt then return nil, reason end
            if Json.Encode(rebuilt) == Json.Encode(appearance) then
                return { schemaVersion = 1, mode = "generated", generatorVersion = version }
            end
        end
        return { schemaVersion = 1, mode = "full", value = Util.clone(appearance) }
    end

    function Factory.ExpandAppearance(compact, identity)
        if type(identity) ~= "table" then
            return nil, "appearance_identity_required"
        end
        if type(compact) == "table"
            and type(compact.policy) == "table"
            and type(compact.resolved) == "table"
            and type(compact.contract) == "table"
        then
            return Util.clone(compact)
        end
        if type(compact) ~= "table" or tonumber(compact.schemaVersion) ~= 1 then
            return nil, "appearance_compact_schema_mismatch"
        end
        if compact.mode == "generated" then
            return buildGeneratedAppearance(identity.identitySeed, identity, compact.generatorVersion)
        end
        if compact.mode == "full" and type(compact.value) == "table" then
            return Util.clone(compact.value)
        end
        return nil, "appearance_compact_mode_invalid"
    end
end
