local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local Persona = require "PsychopatzCore/Actors/PsychopatzActorPersona"
local Knowledge = require "PsychopatzCore/Actors/PsychopatzActorKnowledge"
local cachedActorNames = false
local function getActorNames()
    local existing = PsychopatzCore and PsychopatzCore.ActorNames or nil
    if type(existing) == "table" and type(existing.Generate) == "function" then
        cachedActorNames = existing
        return existing
    end
    if cachedActorNames == false then
        local ok, loaded = pcall(require, "PsychopatzCore/Actors/PsychopatzActorNames")
        cachedActorNames = (ok and type(loaded) == "table") and loaded or nil
    end
    return cachedActorNames
end

local Factory = {}
local Internal = {}

Factory.SCHEMA = "PsychopatzCore.NPC"
Factory.SCHEMA_VERSION = 1
Factory.APPEARANCE_POLICY_SCHEMA = 2
Factory.APPEARANCE_CONTRACT_SCHEMA = 1
Factory.GENERATOR_VERSION = 1

do local _m = require "PsychopatzCore/Actors/PsychopatzActorFactory_Appearance"; _m(Factory, Internal) end
local normalizeAppearance = Internal.normalizeAppearance

local FORENAMES = { "Alex", "Avery", "Casey", "Drew", "Jordan", "Morgan" }
local SURNAMES = { "Bennett", "Carter", "Hayes", "Marlow", "Parker", "Reed" }
local GENDERS = { "female", "male" }
local VOICES = { "calm", "gruff", "warm", "clear" }
-- Single canonical clothing-slot resolver shared across Core, DTAbstract,
-- DTLive, and ProjectHoomans. Uses PZ's native ScriptManager when live; falls
-- back to an injectable test resolver or deterministic vanilla prefix mapping
-- in headless runs. Never invents non-canonical aliases like Torso_Upper or Legs.
local FALLBACK_SLOT_PATTERNS = {
    { "^Base%.Bag_", "Back" },
    { "^Base%.Hat_", "Hat" },
    { "^Base%.Glasses_", "Eyes" },
    { "^Base%.Scarf_", "Scarf" },
    { "^Base%.Gloves_", "Hands" },
    { "^Base%.Tshirt_", "Tshirt" },
    { "^Base%.TankTop", "TankTop" },
    { "^Base%.Shirt_", "Shirt" },
    { "^Base%.Hoodie", "SweaterHat" },
    { "^Base%.Sweater", "Sweater" },
    { "^Base%.Jacket_", "Jacket" },
    { "^Base%.Poncho", "Jacket" },
    { "^Base%.Vest_", "TorsoExtraVest" },
    { "^Base%.Dress_", "Dress" },
    { "^Base%.Skirt_", "Skirt" },
    { "^Base%.Shorts_", "ShortPants" },
    { "^Base%.Trousers_", "Pants" },
    { "^Base%.Socks_", "Socks" },
    { "^Base%.Shoes_", "Shoes" },
}

local function canonicalSlotName(value)
    if value == nil then return nil end
    local text = tostring(value)
    if text == "" then return nil end
    return string.match(text, "([^:%.]+)$") or text
end

function Factory.ResolveBodyLocation(fullType, explicitSlot)
    local ft = fullType ~= nil and tostring(fullType) or ""
    if ft ~= "" and type(Factory.BodyLocationResolver) == "function" then
        local ok, resolved = pcall(Factory.BodyLocationResolver, ft)
        if ok and resolved ~= nil and tostring(resolved) ~= "" then
            return canonicalSlotName(resolved)
        end
    end
    if ft ~= "" and getScriptManager then
        local okSM, sm = pcall(getScriptManager)
        if okSM and sm then
            local finder = sm.FindItem or sm.getItem
            if type(finder) == "function" then
                local okItem, script = pcall(finder, sm, ft)
                if okItem and script and type(script.getBodyLocation) == "function" then
                    local okLoc, loc = pcall(script.getBodyLocation, script)
                    if okLoc and loc ~= nil and tostring(loc) ~= "" then
                        return canonicalSlotName(loc)
                    end
                end
            end
        end
    end
    if explicitSlot ~= nil and tostring(explicitSlot) ~= "" then
        return canonicalSlotName(explicitSlot)
    end
    for i = 1, #FALLBACK_SLOT_PATTERNS do
        local entry = FALLBACK_SLOT_PATTERNS[i]
        if string.match(ft, entry[1]) then
            return entry[2]
        end
    end
    return nil
end

local function generatedVoice(seed)
    local voice = Util.pick(VOICES, seed, 1)
    local voiceType = Util.hash(seed .. ":voice") % 4 + 1
    local pitch = 0.9 + (Util.hash(seed .. ":pitch") % 5) * 0.05
    return {
        schemaVersion = 1,
        voice = voice,
        voicePrefix = voice,
        voiceType = voiceType,
        voicePitch = pitch,
        complete = true,
    }
end

local function normalizeVoice(identity, seed)
    local survivor = type(identity.survivor) == "table" and identity.survivor or {}
    local supplied = survivor.voiceProfile
    if type(supplied) ~= "table" then supplied = survivor.voice end

    if type(supplied) == "table" then
        local voice = Util.clone(supplied)
        voice.schemaVersion = Util.integer(voice.schemaVersion, 1)
        voice.complete = voice.complete == true
        return voice
    end

    if survivor.voice ~= nil then
        return {
            schemaVersion = 1,
            voice = survivor.voice,
            voicePrefix = survivor.voicePrefix,
            voiceType = survivor.voiceType,
            voicePitch = survivor.voicePitch,
            complete = survivor.voicePrefix ~= nil
                and survivor.voiceType ~= nil and survivor.voicePitch ~= nil,
        }
    end

    return generatedVoice(seed)
end

local function resolveSuppliedGender(spec, supplied, survivor, seed)
    local explicit = Util.text(survivor.gender, Util.text(supplied.gender, nil))
    if explicit then return explicit end
    if type(supplied.isFemale) == "boolean" then
        return supplied.isFemale and "female" or "male"
    end
    if type(survivor.isFemale) == "boolean" then
        return survivor.isFemale and "female" or "male"
    end
    if type(spec.isFemale) == "boolean" then
        return spec.isFemale and "female" or "male"
    end
    return Util.pick(GENDERS, seed, 23)
end

local function generateActorName(seed, gender, archID, explicitFirst, explicitLast, usedNames)
    local isFemale = (gender == "female")
    local maxAttempts = type(usedNames) == "table" and 8 or 1
    local chosenFirst, chosenLast
    for attempt = 1, maxAttempts do
        local attemptSeed = attempt == 1 and seed or (tostring(seed) .. ":uniq:" .. tostring(attempt))
        local full
        local ActorNames = getActorNames()
        if ActorNames and type(ActorNames.Generate) == "function" then
            full = ActorNames.Generate(attemptSeed, isFemale, archID or "core.actor", {
                namespace = "psychopatz.actor.name",
                firstName = explicitFirst,
                surname = explicitLast,
            })
        end
        local fn = explicitFirst or (type(full) == "string" and string.match(full, "^(%S+)"))
            or Util.pick(FORENAMES, attemptSeed, 17)
        local sn = explicitLast or (type(full) == "string" and string.match(full, "%s+(%S+)%s*$"))
            or Util.pick(SURNAMES, attemptSeed, 19)
        chosenFirst, chosenLast = fn, sn
        local key = string.lower(tostring(fn) .. " " .. tostring(sn))
        if type(usedNames) ~= "table" or not usedNames[key] then
            if type(usedNames) == "table" then usedNames[key] = true end
            return fn, sn
        end
    end
    if type(usedNames) == "table" and chosenFirst and chosenLast then
        usedNames[string.lower(tostring(chosenFirst) .. " " .. tostring(chosenLast))] = true
    end
    return chosenFirst, chosenLast
end

local function normalizeIdentity(spec, seed)
    local supplied = type(spec.identity) == "table" and spec.identity or {}
    local survivor = type(supplied.survivor) == "table" and supplied.survivor or {}
    local gender = resolveSuppliedGender(spec, supplied, survivor, seed)
    local archID = Util.text(supplied.archetypeID, Util.text(spec.archetypeID, "core.actor"))
    local explicitDisplay = Util.text(supplied.displayName, nil)
    local explicitFirst = Util.text(survivor.forename, nil)
    local explicitLast = Util.text(survivor.surname, nil)
    if explicitDisplay and not explicitFirst then
        explicitFirst = string.match(explicitDisplay, "^(%S+)")
    end
    if explicitDisplay and not explicitLast then
        explicitLast = string.match(explicitDisplay, "%s+(%S+)%s*$")
    end
    local usedNames = type(spec.usedNames) == "table" and spec.usedNames
        or (type(spec.groupUsed) == "table" and type(spec.groupUsed.names) == "table" and spec.groupUsed.names)
        or nil
    local forename, surname
    if explicitFirst and explicitLast then
        forename, surname = explicitFirst, explicitLast
        if type(usedNames) == "table" then
            usedNames[string.lower(forename .. " " .. surname)] = true
        end
    else
        forename, surname = generateActorName(seed, gender, archID, explicitFirst, explicitLast, usedNames)
    end
    local identity = {
        schemaVersion = 1,
        identitySeed = seed,
        archetypeID = archID,
        displayName = explicitDisplay or (forename .. " " .. surname),
        familyId = Util.text(supplied.familyId, Util.text(spec.familyId, nil)),
        age = tonumber(supplied.age or spec.age),
        generatorVersion = Factory.GENERATOR_VERSION,
        gender = gender,
        isFemale = (gender == "female"),
        survivor = {
            forename = forename,
            surname = surname,
            gender = gender,
            female = (gender == "female"),
            skinTexture = survivor.skinTexture,
            hairModel = survivor.hairModel,
            beardModel = survivor.beardModel,
            hairStubble = survivor.hairStubble,
            beardStubble = survivor.beardStubble,
            chestHair = survivor.chestHair,
            skinColor = survivor.skinColor,
            hairColor = survivor.hairColor,
        },
    }
    local voice = normalizeVoice({ survivor = survivor }, seed)
    identity.survivor.voiceProfile = voice
    identity.survivor.voice = voice.voice
    identity.survivor.voicePrefix = voice.voicePrefix
    identity.survivor.voiceType = voice.voiceType
    identity.survivor.voicePitch = voice.voicePitch
    return identity
end

function Factory.ValidateSpec(spec)
    if type(spec) ~= "table" then return false, "spec_required" end
    if spec.actorId ~= nil and Util.text(spec.actorId, nil) == nil then
        return false, "actor_id_required"
    end
    if spec.extensions ~= nil and type(spec.extensions) ~= "table" then
        return false, "extensions_required"
    end
    for key, value in pairs(spec.extensions or {}) do
        if not Util.isNamespacedKey(key) or not Util.isSerializable(value) then
            return false, "extension_namespace_invalid"
        end
    end
    if spec.appearance ~= nil and type(spec.appearance) ~= "table" then
        return false, "appearance_required"
    end
    if spec.persona ~= nil or spec.backstory ~= nil then
        local persona, reason = Persona.NewState(spec.persona or {
            backstory = spec.backstory,
        })
        if not persona then return false, reason end
    end
    if spec.knowledge ~= nil then
        local knowledge, reason = Knowledge.NewState(spec.knowledge)
        if not knowledge then return false, reason end
    end
    return true
end

function Factory.Generate(spec)
    local valid, reason = Factory.ValidateSpec(spec)
    if not valid then return nil, reason end

    local ownerMod = Util.text(spec.ownerMod, "PsychopatzCore")
    local suppliedId = Util.text(spec.actorId, nil)
    local identitySpec = type(spec.identity) == "table" and spec.identity or {}
    local seed = spec.identitySeed or identitySpec.identitySeed
    if type(seed) ~= "string" and type(seed) ~= "number" then seed = nil end
    if not seed then seed = suppliedId or (ownerMod .. ":" .. tostring(Util.hash(spec.archetypeID))) end
    local actorId = suppliedId or "pnc:core:" .. tostring(Util.hash(ownerMod .. ":" .. seed))
    local identity = normalizeIdentity(spec, seed)
    local appearance, appearanceReason = normalizeAppearance(spec.appearance, seed, identity)
    if not appearance then return nil, appearanceReason end
    local persona, personaReason = Persona.NewState(spec.persona or {
        backstory = spec.backstory,
    })
    if not persona then return nil, personaReason end
    local knowledge, knowledgeReason = Knowledge.NewState(spec.knowledge)
    if not knowledge then return nil, knowledgeReason end

    return {
        schema = Factory.SCHEMA,
        schemaVersion = Factory.SCHEMA_VERSION,
        actorId = actorId,
        ownerMod = ownerMod,
        revision = 1,
        identity = identity,
        appearance = appearance,
        persona = persona,
        knowledge = knowledge,
        extensions = Util.clone(spec.extensions or {}),
        source = Util.clone(spec.source),
        social = Util.clone(spec.social),
        world = Util.clone(spec.world),
    }
end

function Factory.ValidateActor(actor)
    if type(actor) ~= "table" then return false, "actor_required" end
    if actor.schema ~= Factory.SCHEMA
        or Util.integer(actor.schemaVersion, 0) ~= Factory.SCHEMA_VERSION
    then
        return false, "actor_schema_mismatch"
    end
    if Util.text(actor.actorId, nil) == nil then return false, "actor_id_required" end
    if Util.text(actor.ownerMod, nil) == nil then return false, "owner_mod_required" end
    if Util.integer(actor.revision, 0) < 1 then return false, "revision_required" end
    if type(actor.identity) ~= "table" or type(actor.appearance) ~= "table" then
        return false, "identity_appearance_required"
    end
    if (type(actor.identity.identitySeed) ~= "string"
        and type(actor.identity.identitySeed) ~= "number")
        or type(actor.identity.survivor) ~= "table"
    then
        return false, "identity_contract_invalid"
    end
    if Util.integer(actor.appearance.policySchemaVersion, 0)
        ~= Factory.APPEARANCE_POLICY_SCHEMA
        or type(actor.appearance.policy) ~= "table"
        or type(actor.appearance.resolved) ~= "table"
        or type(actor.appearance.contract) ~= "table"
    then
        return false, "appearance_contract_invalid"
    end
    if actor.persona ~= nil then
        local personaValid, personaReason = Persona.Validate(actor.persona)
        if not personaValid then return false, personaReason end
    end
    if actor.knowledge ~= nil then
        local knowledgeValid, knowledgeReason = Knowledge.Validate(actor.knowledge)
        if not knowledgeValid then return false, knowledgeReason end
    end
    if not Util.isSerializable(actor) then return false, "actor_not_serializable" end
    return true
end

function Factory.ValidateActorPatch(actor, patch)
    if type(actor) ~= "table" then return false, "actor_required" end
    if actor.schema ~= Factory.SCHEMA
        or Util.integer(actor.schemaVersion, 0) ~= Factory.SCHEMA_VERSION
    then
        return false, "actor_schema_mismatch"
    end
    if Util.text(actor.actorId, nil) == nil then return false, "actor_id_required" end
    if Util.text(actor.ownerMod, nil) == nil then return false, "owner_mod_required" end
    if Util.integer(actor.revision, 0) < 1 then return false, "revision_required" end
    if type(actor.identity) ~= "table" or type(actor.appearance) ~= "table" then
        return false, "identity_appearance_required"
    end
    patch = type(patch) == "table" and patch or actor
    if patch.identity ~= nil then
        if (type(actor.identity.identitySeed) ~= "string"
            and type(actor.identity.identitySeed) ~= "number")
            or type(actor.identity.survivor) ~= "table"
        then
            return false, "identity_contract_invalid"
        end
    end
    if patch.appearance ~= nil then
        if Util.integer(actor.appearance.policySchemaVersion, 0)
            ~= Factory.APPEARANCE_POLICY_SCHEMA
            or type(actor.appearance.policy) ~= "table"
            or type(actor.appearance.resolved) ~= "table"
            or type(actor.appearance.contract) ~= "table"
        then
            return false, "appearance_contract_invalid"
        end
    end
    if patch.persona ~= nil and actor.persona ~= nil then
        local personaValid, personaReason = Persona.Validate(actor.persona)
        if not personaValid then return false, personaReason end
    end
    if patch.knowledge ~= nil and actor.knowledge ~= nil then
        local knowledgeValid, knowledgeReason = Knowledge.Validate(actor.knowledge)
        if not knowledgeValid then return false, knowledgeReason end
    end
    if not Util.isSerializable(patch) then return false, "actor_not_serializable" end
    return true
end

return Factory
