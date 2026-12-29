-- Canonical, Zero-Bloat Core Actor Personality & Derived Speech-Register Primitive.
-- Shared by PsychopatzCore, ProjectHoomans, and DynamicTrading (DT_STANDALONE + DT_EXPANDED).
--
-- Performance & Data-Footprint Contract:
--   * 0 bytes persisted to actors_hot_b* / ModStorage for default actors: the 7 axes
--     are deterministically derived from `identitySeed` + `role` + ActorTraits
--     `effects.personality` (scale-safe for both 0..100 ints and legacy 0..1 PH floats).
--   * Pure integer arithmetic + bounded 64-entry LRU cache keyed with traitFingerprint.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next(), zero circular requires).

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ActorPersonality = PsychopatzCore.ActorPersonality or {}

local Personality = PsychopatzCore.ActorPersonality
local Internal = Personality.Internal or {}
Personality.Internal = Internal
if type(rawget(PsychopatzCore, "Actors")) == "table" then
    PsychopatzCore.Actors.Personality = Personality
end

Personality.VERSION = 2
Personality.MAX_CACHE = 64
Personality.AXES = {
    "compassion",
    "sociability",
    "forgiveness",
    "bravery",
    "materialism",
    "aggression",
    "loyalty",
}

local AXIS_CTX_KEYS = {
    compassion = "personalityCompassion",
    sociability = "personalitySociability",
    forgiveness = "personalityForgiveness",
    bravery = "personalityBravery",
    materialism = "personalityMaterialism",
    aggression = "personalityAggression",
    loyalty = "personalityLoyalty",
}

local ROLE_NUDGES = {
    medic = { compassion = 14, aggression = -10, forgiveness = 6 },
    doctor = { compassion = 14, aggression = -10, forgiveness = 6 },
    trader = { materialism = 16, sociability = 8, aggression = -6 },
    merchant = { materialism = 16, sociability = 8, aggression = -6 },
    guard = { bravery = 12, loyalty = 10, sociability = -6 },
    bandit = { aggression = 18, compassion = -16, forgiveness = -12, materialism = 10 },
    raider = { aggression = 20, compassion = -18, forgiveness = -14, bravery = 8 },
    looter = { materialism = 14, aggression = 10, compassion = -10 },
    leader = { loyalty = 12, bravery = 10, sociability = 6 },
    scavenger = { bravery = 6, materialism = 8, sociability = -4 },
    builder = { loyalty = 8, compassion = 4 },
    companion = { loyalty = 10, compassion = 6 },
}

local EXPLICIT_PROBE_KEYS = {
    "compassion", "sociability", "forgiveness", "bravery",
    "materialism", "aggression", "loyalty", "greed", "caution", "empathy",
}

Personality._cache = Personality._cache or {}
Personality._cacheOrder = Personality._cacheOrder or {}

local function clampAxis(v)
    local n = tonumber(v) or 50
    if n < 0 then return 0 end
    if n > 100 then return 100 end
    return math.floor(n + 0.5)
end

local function stableHash(text)
    local h = 5381
    local s = tostring(text or "")
    for i = 1, #s do
        h = ((h * 33) + string.byte(s, i)) % 2147483647
    end
    return h
end

local function normLower(v)
    if type(v) ~= "string" then return "" end
    local s = string.lower(v)
    s = string.gsub(s, "^%s+", "")
    return (string.gsub(s, "%s+$", ""))
end

local function extractRoleKey(actor)
    if type(actor) ~= "table" then return "" end
    local exts = type(actor.extensions) == "table" and actor.extensions or nil
    local swExt = exts and type(exts["PsychopatzCore.SurvivorWorld"]) == "table" and exts["PsychopatzCore.SurvivorWorld"] or nil
    local raw = actor.role or actor.roleID or (swExt and swExt.role) or actor.archetypeID
        or (type(actor.identity) == "table" and (actor.identity.occupation or actor.identity.archetypeID)) or ""
    if type(raw) == "table" then raw = raw.roleID or raw.id or "" end
    local low = normLower(tostring(raw))
    return string.match(low, "^([^%.]+)") or low
end
Internal.ExtractRoleKey = extractRoleKey

local function extractExplicitPersonality(actor)
    if type(actor) ~= "table" then return nil end
    local src = actor.personality
        or (type(actor.persona) == "table" and actor.persona.personality)
        or (type(actor.social) == "table" and actor.social.personality)
        or (type(actor.socialProfile) == "table" and actor.socialProfile.personality)
        or (type(actor.stats) == "table" and actor.stats.personality)
        or (type(actor.profile) == "table" and actor.profile.personality)
        or nil
    if type(src) ~= "table" then return nil end
    for i = 1, #EXPLICIT_PROBE_KEYS do
        if tonumber(src[EXPLICIT_PROBE_KEYS[i]]) ~= nil then return src end
    end
    return nil
end

local function isUnitScaleProfile(src)
    if type(src) ~= "table" or src.scale == 100 then return false end
    local count, hasFrac = 0, false
    for i = 1, #EXPLICIT_PROBE_KEYS do
        local v = tonumber(src[EXPLICIT_PROBE_KEYS[i]])
        if v ~= nil then
            if v > 1.0 or v < 0.0 then return false end
            count = count + 1
            if v > 0.0 and v < 1.0 then hasFrac = true end
        end
    end
    return hasFrac or src.scale == 1 or count >= 2
end

local function readExplicitAxis(src, axis, unitScale)
    local raw = tonumber(src[axis])
    local inverted = false
    if raw == nil then
        if axis == "materialism" then raw = tonumber(src.greed)
        elseif axis == "compassion" then raw = tonumber(src.empathy)
        elseif axis == "bravery" and tonumber(src.caution) ~= nil then
            raw = tonumber(src.caution)
            inverted = true
        end
    end
    if raw == nil then return nil end
    if unitScale then raw = raw * 100 end
    if inverted then raw = 100 - raw end
    return clampAxis(raw)
end

local function extractTraitsList(actor, options)
    local out = nil
    local function addFrom(src)
        if type(src) ~= "table" then return end
        local n = #src
        if n > 0 then
            for i = 1, n do
                local v = src[i]
                local id = (type(v) == "table" and v.id) or v
                if type(id) == "string" and id ~= "" then
                    out = out or {}
                    out[#out + 1] = id
                end
            end
        else
            for k, v in pairs(src) do
                local id = nil
                if type(k) == "number" and type(v) == "string" then id = v
                elseif v == true and type(k) == "string" then id = k
                elseif type(v) == "table" and type(v.id) == "string" then id = v.id end
                if id and id ~= "" then
                    out = out or {}
                    out[#out + 1] = id
                end
            end
        end
    end
    if type(options) == "table" then addFrom(options.traits) end
    if type(actor) == "table" then
        addFrom(actor.traits)
        if type(actor.persona) == "table" then addFrom(actor.persona.traits) end
        addFrom(actor.npcTraits)
        addFrom(actor.dynamicTraits)
    end
    return out
end

local function bandValue(v)
    if v >= 65 then return "high" end
    if v <= 35 then return "low" end
    return "mid"
end

function Personality.Band(v)
    return bandValue(tonumber(v) or 50)
end

local function cachePut(key, value)
    if Personality._cache[key] == nil then
        if #Personality._cacheOrder >= Personality.MAX_CACHE then
            local oldest = table.remove(Personality._cacheOrder, 1)
            if oldest ~= nil then Personality._cache[oldest] = nil end
        end
        Personality._cacheOrder[#Personality._cacheOrder + 1] = key
    end
    Personality._cache[key] = value
end

function Personality.ClearCache()
    Personality._cache = {}
    Personality._cacheOrder = {}
end

local function registerPersonalityFields()
    local dlg = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue or nil
    if type(dlg) == "table" and type(dlg.RegisterConditionField) == "function" then
        dlg.RegisterConditionField("profanityStyle")
        dlg.RegisterConditionField("warmth")
        dlg.RegisterConditionField("verbosity")
    end
end
registerPersonalityFields()

local attachVoice = require "PsychopatzCore/Actors/PsychopatzActorPersonality_Voice"
if type(attachVoice) == "function" then attachVoice(Personality, Internal) end

-- Resolves canonical 7-axis 0..100 personality profile + derived voice for any Core/DT/PH actor.
-- NEVER mutates `actor` (0 bytes added to ModStorage / actors_hot_b*).
function Personality.Resolve(actor, options)
    options = type(options) == "table" and options or {}
    local isTable = type(actor) == "table"
    local actorID = isTable and tostring(actor.actorId or actor.actorID or actor.id or "") or tostring(actor or "")
    local explicit = isTable and extractExplicitPersonality(actor) or nil
    local roleKey = isTable and extractRoleKey(actor) or ""
    local rev = isTable and tostring(actor.revision or 0) or "0"
    local mood = tostring(options.mood or (isTable and actor.mood) or "")

    local traits = extractTraitsList(actor, options)
    local actorTraits = PsychopatzCore and PsychopatzCore.ActorTraits or nil
    local traitFP = (traits and actorTraits and type(actorTraits.Fingerprint) == "function")
        and actorTraits.Fingerprint(traits) or ""
    local traitsRev = (actorTraits and tonumber(actorTraits.Revision)) or 0
    local neutralBase = options.neutralBase == true

    local cacheKey = nil
    if not explicit and not neutralBase and actorID ~= "" and options.skipCache ~= true then
        cacheKey = actorID .. "|" .. roleKey .. "|" .. rev .. "|" .. mood .. "|" .. tostring(traitsRev) .. "|" .. traitFP
        local hit = Personality._cache[cacheKey]
        if hit then return hit end
    end

    local seed = isTable
        and tostring(actor.identitySeed
            or (type(actor.identity) == "table" and actor.identity.identitySeed)
            or actorID or actor.name or "actor")
        or tostring(actor or "actor")

    local unitScale = explicit and isUnitScaleProfile(explicit) or false
    local explicitSet = nil
    local axes = {}
    local nudges = ROLE_NUDGES[roleKey]
    for i = 1, #Personality.AXES do
        local axis = Personality.AXES[i]
        local expVal = explicit and readExplicitAxis(explicit, axis, unitScale) or nil
        if expVal ~= nil then
            axes[axis] = expVal
            explicitSet = explicitSet or {}
            explicitSet[axis] = true
        else
            local base = neutralBase and 50 or (18 + (stableHash(seed .. ":pers:" .. axis) % 65))
            if nudges and nudges[axis] then base = base + nudges[axis] end
            axes[axis] = clampAxis(base)
        end
    end

    -- Apply cached ActorTraits `effects.personality` (already normalized to 0..100 ints)
    -- and collect aggregated `effects.speechStyle` for DeriveVoice.
    local speechStyle = nil
    if traits and actorTraits and type(actorTraits.AggregateModifiers) == "function" then
        local pMod = actorTraits.AggregateModifiers(traits, "personality")
        for axis, delta in pairs(pMod) do
            if axes[axis] ~= nil then
                axes[axis] = clampAxis(axes[axis] + (tonumber(delta) or 0))
            end
        end
        speechStyle = actorTraits.AggregateModifiers(traits, "speechStyle")
    end

    local bands = {}
    for i = 1, #Personality.AXES do
        local axis = Personality.AXES[i]
        bands[axis] = bandValue(axes[axis])
    end

    local voice = Personality.DeriveVoice(axes, actor, mood, speechStyle)
    local profile = {
        axes = axes,
        bands = bands,
        voiceRegister = voice.voiceRegister,
        socialStyle = voice.socialStyle,
        verbosity = voice.verbosity,
        profanityStyle = voice.profanityStyle,
        warmth = voice.warmth,
        traitFingerprint = traitFP,
        source = explicit and "explicit" or "derived",
    }

    if cacheKey then cachePut(cacheKey, profile) end
    return profile
end

-- Injects canonical banded personality keys + voiceRegister + cadence into a Dialogue context.
function Personality.ApplyToDialogueContext(ctx, actor, options)
    if type(ctx) ~= "table" then return nil end
    local profile = Personality.Resolve(actor, options)
    for axis, ctxKey in pairs(AXIS_CTX_KEYS) do
        if ctx[ctxKey] == nil then ctx[ctxKey] = profile.bands[axis] end
    end
    if ctx.voiceRegister == nil or ctx.voiceRegister == "" then ctx.voiceRegister = profile.voiceRegister end
    if ctx.verbosity == nil or ctx.verbosity == "" then ctx.verbosity = profile.verbosity end
    if ctx.profanityStyle == nil or ctx.profanityStyle == "" then ctx.profanityStyle = profile.profanityStyle end
    if ctx.warmth == nil or ctx.warmth == "" then ctx.warmth = profile.warmth end
    if ctx.socialStyle == nil or ctx.socialStyle == "" or ctx.socialStyle == "neutral" then
        if profile.socialStyle ~= "neutral" then ctx.socialStyle = profile.socialStyle end
    end
    return profile
end

return Personality
