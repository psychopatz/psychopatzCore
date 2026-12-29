-- Canonical, Zero-Bloat Core Actor Personality & Derived Speech-Register Primitive.
-- Shared by PsychopatzCore, ProjectHoomans, and DynamicTrading (DT_STANDALONE + DT_EXPANDED).
--
-- Performance & Data-Footprint Contract:
--   * 0 bytes persisted to actors_hot_b* / ModStorage for default actors: the 7 axes
--     are deterministically derived from existing `identitySeed` + `archetypeID`/`role`
--     + ActorTraits `effects.personality`. Only explicit overrides on `actor.personality`
--     override the baseline.
--   * Pure integer arithmetic + bounded 64-entry LRU cache (zero hot-path GC churn).
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next(), zero circular requires).

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ActorPersonality = PsychopatzCore.ActorPersonality or {}

local Personality = PsychopatzCore.ActorPersonality
if type(rawget(PsychopatzCore, "Actors")) == "table" then
    PsychopatzCore.Actors.Personality = Personality
end

Personality.VERSION = 1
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

-- Bounded 64-entry RAM cache keyed by cacheKey -> profile (never persisted).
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
    s = string.gsub(s, "%s+$", "")
    return s
end

local function extractRoleKey(actor)
    if type(actor) ~= "table" then return "" end
    local exts = type(actor.extensions) == "table" and actor.extensions or nil
    local swExt = exts and type(exts["PsychopatzCore.SurvivorWorld"]) == "table" and exts["PsychopatzCore.SurvivorWorld"] or nil
    local raw = actor.role or actor.roleID or (swExt and swExt.role) or actor.archetypeID
        or (type(actor.identity) == "table" and (actor.identity.occupation or actor.identity.archetypeID)) or ""
    if type(raw) == "table" then raw = raw.roleID or raw.id or "" end
    local low = normLower(tostring(raw))
    local base = string.match(low, "^([^%.]+)") or low
    return base
end

local function extractExplicitPersonality(actor)
    if type(actor) ~= "table" then return nil end
    local src = actor.personality
        or (type(actor.persona) == "table" and actor.persona.personality)
        or (type(actor.stats) == "table" and actor.stats.personality)
        or (type(actor.profile) == "table" and actor.profile.personality)
        or nil
    if type(src) ~= "table" then return nil end
    for i = 1, #Personality.AXES do
        if tonumber(src[Personality.AXES[i]]) ~= nil then
            return src
        end
    end
    return nil
end

local function extractTraitsList(actor)
    if type(actor) ~= "table" then return nil end
    if type(actor.traits) == "table" then return actor.traits end
    if type(actor.persona) == "table" and type(actor.persona.traits) == "table" then
        return actor.persona.traits
    end
    return nil
end

local function bandValue(v)
    if v >= 65 then return "high" end
    if v <= 35 then return "low" end
    return "mid"
end

function Personality.Band(v)
    return bandValue(tonumber(v) or 50)
end

local function getVoiceProfileRegistry()
    local ce = PsychopatzCore and PsychopatzCore.ConvoEngine or nil
    return (ce and type(ce.VoiceProfileRegistry) == "table") and ce.VoiceProfileRegistry or nil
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

-- Derives canonical voiceRegister, socialStyle, and 3 zero-byte cadence fields
-- (verbosity, profanityStyle, warmth) from the 7 axes + role + mood.
function Personality.DeriveVoice(axes, actor, mood)
    axes = type(axes) == "table" and axes or {}
    local comp = tonumber(axes.compassion) or 50
    local soc = tonumber(axes.sociability) or 50
    local agg = tonumber(axes.aggression) or 50
    local mat = tonumber(axes.materialism) or 50
    local brav = tonumber(axes.bravery) or 50
    local roleKey = extractRoleKey(actor)

    local vpr = getVoiceProfileRegistry()
    local baseReg = nil
    if vpr and type(vpr.GetVoiceRegister) == "function" and roleKey ~= "" then
        local ok, r = pcall(vpr.GetVoiceRegister, roleKey)
        if ok and type(r) == "string" and r ~= "" then baseReg = r end
    end

    local voiceRegister = baseReg or "guarded"
    if roleKey == "trader" or roleKey == "merchant" then
        voiceRegister = (agg >= 75) and "rough" or "mercantile"
    elseif roleKey == "bandit" or roleKey == "raider" or roleKey == "looter" then
        voiceRegister = "rough"
    elseif agg >= 72 then
        voiceRegister = "rough"
    elseif comp >= 70 and soc >= 60 then
        voiceRegister = "warm"
    elseif brav >= 70 and soc <= 45 then
        voiceRegister = "tactical"
    elseif mat >= 72 and soc >= 50 then
        voiceRegister = "mercantile"
    elseif soc <= 32 then
        voiceRegister = "guarded"
    end

    local moodLow = normLower(tostring(mood or (type(actor) == "table" and actor.mood) or ""))
    local socialStyle = "neutral"
    if moodLow == "hostile" or moodLow == "angry" or moodLow == "fed_up" or agg >= 72 then
        socialStyle = "guarded"
    elseif soc <= 32 then
        socialStyle = "terse"
    elseif comp >= 68 and soc >= 60 then
        socialStyle = "warm"
    elseif soc <= 42 and brav >= 65 then
        socialStyle = "terse"
    end

    local verbosity = "normal"
    if soc <= 35 or socialStyle == "terse" or moodLow == "panicked" then
        verbosity = "terse"
    elseif soc >= 68 and moodLow ~= "fed_up" and moodLow ~= "hostile" then
        verbosity = "chatty"
    end

    local profanityStyle = "mild"
    if agg >= 65 or voiceRegister == "rough" or roleKey == "bandit" or roleKey == "raider" or roleKey == "looter" then
        profanityStyle = "rough"
    elseif agg <= 35 and comp >= 65 and voiceRegister ~= "rough" then
        profanityStyle = "clean"
    end

    local warmth = "steady"
    if moodLow == "hostile" or moodLow == "fed_up" or agg >= 65 or (comp <= 35 and soc <= 45) then
        warmth = "cold"
    elseif (comp >= 65 and agg <= 55) or (soc >= 68 and agg <= 50) or voiceRegister == "warm" then
        warmth = "warm"
    end

    return {
        voiceRegister = voiceRegister,
        socialStyle = socialStyle,
        verbosity = verbosity,
        profanityStyle = profanityStyle,
        warmth = warmth,
    }
end

-- Resolves the canonical 7-axis personality profile + derived voice for any Core/DT/PH actor.
-- NEVER mutates `actor` (0 bytes added to ModStorage / actors_hot_b*).
function Personality.Resolve(actor, options)
    options = type(options) == "table" and options or {}
    local isTable = type(actor) == "table"
    local actorID = isTable and tostring(actor.actorId or actor.actorID or actor.id or "") or tostring(actor or "")
    local explicit = isTable and extractExplicitPersonality(actor) or nil
    local roleKey = isTable and extractRoleKey(actor) or ""
    local rev = isTable and tostring(actor.revision or 0) or "0"
    local mood = tostring(options.mood or (isTable and actor.mood) or "")

    local cacheKey = nil
    if not explicit and actorID ~= "" and options.skipCache ~= true then
        cacheKey = actorID .. "|" .. roleKey .. "|" .. rev .. "|" .. mood
        local hit = Personality._cache[cacheKey]
        if hit then return hit end
    end

    local seed = isTable
        and tostring(actor.identitySeed
            or (type(actor.identity) == "table" and actor.identity.identitySeed)
            or actorID or actor.name or "actor")
        or tostring(actor or "actor")

    local axes = {}
    local nudges = ROLE_NUDGES[roleKey]
    for i = 1, #Personality.AXES do
        local axis = Personality.AXES[i]
        if explicit and tonumber(explicit[axis]) ~= nil then
            axes[axis] = clampAxis(explicit[axis])
        else
            -- Deterministic 18..82 baseline + role nudge -> vivid but realistic spread.
            local roll = stableHash(seed .. ":pers:" .. axis) % 65 -- 0..64 -> 18..82
            local base = 18 + roll
            if nudges and nudges[axis] then
                base = base + nudges[axis]
            end
            axes[axis] = clampAxis(base)
        end
    end

    -- Apply ActorTraits `effects.personality` deltas when traits are present and not explicitly overridden.
    local traits = isTable and extractTraitsList(actor) or nil
    local actorTraits = PsychopatzCore and PsychopatzCore.ActorTraits or nil
    if type(traits) == "table" and actorTraits and type(actorTraits.GetDefinition) == "function" then
        for k, v in pairs(traits) do
            local tid = nil
            if type(k) == "number" and type(v) == "string" then tid = string.lower(v)
            elseif v == true and type(k) == "string" then tid = string.lower(k)
            elseif type(v) == "table" and type(v.id) == "string" then tid = string.lower(v.id) end
            if tid and tid ~= "" then
                local def = actorTraits.GetDefinition(tid)
                local pEff = type(def) == "table" and type(def.effects) == "table"
                    and type(def.effects.personality) == "table" and def.effects.personality or nil
                if pEff then
                    for axis, delta in pairs(pEff) do
                        if axes[axis] ~= nil and (not explicit or tonumber(explicit[axis]) == nil) then
                            axes[axis] = clampAxis(axes[axis] + (tonumber(delta) or 0))
                        end
                    end
                end
            end
        end
    end

    local bands = {}
    for i = 1, #Personality.AXES do
        local axis = Personality.AXES[i]
        bands[axis] = bandValue(axes[axis])
    end

    local voice = Personality.DeriveVoice(axes, actor, mood)
    local profile = {
        axes = axes,
        bands = bands,
        voiceRegister = voice.voiceRegister,
        socialStyle = voice.socialStyle,
        verbosity = voice.verbosity,
        profanityStyle = voice.profanityStyle,
        warmth = voice.warmth,
        source = explicit and "explicit" or "derived",
    }

    if cacheKey then
        cachePut(cacheKey, profile)
    end
    return profile
end

-- Injects canonical banded personality keys + voiceRegister + verbosity into a
-- Dialogue.Select context table without overwriting explicit caller pins.
function Personality.ApplyToDialogueContext(ctx, actor, options)
    if type(ctx) ~= "table" then return nil end
    local profile = Personality.Resolve(actor, options)
    for axis, ctxKey in pairs(AXIS_CTX_KEYS) do
        if ctx[ctxKey] == nil then
            ctx[ctxKey] = profile.bands[axis]
        end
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
