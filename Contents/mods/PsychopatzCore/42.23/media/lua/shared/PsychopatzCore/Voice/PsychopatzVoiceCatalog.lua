-- Mod-agnostic semantic voice catalog covering all 46 Build 42 stock
-- VoiceMale*/VoiceFemale* suffixes plus extensible custom voice pack hooks.
-- Data-driven policy only; no body or snapshot side effects.
-- Kahlua2-safe Lua 5.1.

require "PsychopatzCore/Voice/PsychopatzVoiceProfile"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Voice = rawget(PsychopatzCore, "Voice") or {}

local Voice = PsychopatzCore.Voice
local Profile = Voice.Profile
local Catalog = Voice.Catalog or {}
Voice.Catalog = Catalog

local function resolveProfile()
    if type(Profile) == "table" and type(Profile.ResolveAlias) == "function" then
        return Profile
    end
    local loaded = (PsychopatzCore and PsychopatzCore.Voice and PsychopatzCore.Voice.Profile) or nil
    if type(loaded) ~= "table" or type(loaded.ResolveAlias) ~= "function" then
        local ok, mod = pcall(require, "PsychopatzCore/Voice/PsychopatzVoiceProfile")
        if ok and type(mod) == "table" then
            loaded = mod
        else
            loaded = PsychopatzCore and PsychopatzCore.Voice and PsychopatzCore.Voice.Profile or nil
        end
    end
    if type(loaded) == "table" and type(loaded.ResolveAlias) == "function" then
        Profile = loaded
        return Profile
    end
    return nil
end

Catalog.VERSION = 1

Catalog.MODE_LOCAL = "local"
Catalog.MODE_WORLD = "world"
Catalog.MODE_UI = "ui"

Catalog.PRIORITY_CRITICAL = 100
Catalog.PRIORITY_CONVERSATION = 80
Catalog.PRIORITY_COMBAT = 60
Catalog.PRIORITY_AMBIENT = 30

local P_CRIT = Catalog.PRIORITY_CRITICAL
local P_CONV = Catalog.PRIORITY_CONVERSATION
local P_COMB = Catalog.PRIORITY_COMBAT
local P_AMB  = Catalog.PRIORITY_AMBIENT

Catalog.Events = Catalog.Events or {
    -- Social & Dialogue (8 stock suffixes + custom pack hooks)
    ["social.greet"] = {
        suffix = "ShoutHey", radioSuffix = "WhisperHey", customCue = "greet",
        mode = "local", priority = P_CONV, cooldown = 1.8, pitchJitter = 2, radioFilter = true,
    },
    ["social.farewell"] = {
        suffix = "ShoutHey", radioSuffix = "WhisperHey", customCue = "farewell",
        mode = "local", priority = P_CONV, cooldown = 1.8, pitchJitter = 2, radioFilter = true,
    },
    ["social.shout"] = {
        suffix = "ShoutHey", radioSuffix = "ShoutMegaphoneHey", customCue = "shout",
        mode = "world", priority = P_COMB, cooldown = 0.8, radius = 30, volume = 30,
        stressHumans = false, pitchJitter = 2, radioFilter = true,
    },
    ["social.shout_hey"] = {
        suffix = "ShoutHey", radioSuffix = "ShoutMegaphoneHey", customCue = "shout",
        mode = "world", priority = P_COMB, cooldown = 0.5, radius = 30, volume = 30,
        stressHumans = false, pitchJitter = 2, radioFilter = true,
    },
    ["social.whisper"] = {
        suffix = "WhisperHey", customCue = "whisper",
        mode = "local", priority = P_CONV, cooldown = 0.8, pitchJitter = 2, radioFilter = true,
    },
    ["social.whisper_hey"] = {
        suffix = "WhisperHey", customCue = "whisper",
        mode = "local", priority = P_CONV, cooldown = 0.5, pitchJitter = 2, radioFilter = true,
    },
    ["social.psst"] = {
        suffix = "WhisperPsst", customCue = "psst",
        mode = "local", priority = P_CONV, cooldown = 0.8, pitchJitter = 2,
    },
    ["social.whisper_psst"] = {
        suffix = "WhisperPsst", customCue = "psst",
        mode = "local", priority = P_CONV, cooldown = 0.5, pitchJitter = 2,
    },
    ["social.come_on"] = {
        suffix = "LureCmon", customCue = "beckon",
        mode = "local", priority = P_CONV, cooldown = 0.5, pitchJitter = 2, radioFilter = true,
    },
    ["social.beckon"] = {
        suffix = "LureCmon", customCue = "beckon",
        mode = "local", priority = P_CONV, cooldown = 1.2, pitchJitter = 2, radioFilter = true,
    },
    ["social.tsk"] = {
        suffix = "LureTsk", customCue = "tsk",
        mode = "local", priority = P_CONV, cooldown = 0.5, pitchJitter = 2, radioFilter = true,
    },
    ["radio.shout"] = {
        suffix = "ShoutMegaphoneHey", customCue = "radio_shout",
        mode = "local", priority = P_CONV, cooldown = 1.2, pitchJitter = 1, radioFilter = true,
    },
    ["radio.whisper"] = {
        suffix = "WhisperMegaphoneHey", customCue = "radio_whisper",
        mode = "local", priority = P_CONV, cooldown = 1.2, pitchJitter = 1, radioFilter = true,
    },
    ["radio.psst"] = {
        suffix = "WhisperMegaphonePsst", customCue = "radio_psst",
        mode = "local", priority = P_CONV, cooldown = 1.2, pitchJitter = 1, radioFilter = true,
    },

    -- Mood & Emotional (6 stock suffixes)
    ["mood.relief"] = {
        suffix = "SighReliefed", customCue = "relief",
        mode = "local", priority = P_CONV, cooldown = 1.5, pitchJitter = 2, radioFilter = true,
    },
    ["mood.sigh"] = {
        suffix = "SighSad", customCue = "sigh",
        mode = "local", priority = P_CONV, cooldown = 1.5, pitchJitter = 2, radioFilter = true,
    },
    ["mood.sad"] = {
        suffix = "SighSad", customCue = "sad",
        mode = "local", priority = P_CONV, cooldown = 1.5, pitchJitter = 2, radioFilter = true,
    },
    ["mood.bored"] = {
        suffix = "SighBored", customCue = "bored",
        mode = "local", priority = P_AMB, cooldown = 2.0, pitchJitter = 2, radioFilter = true,
    },
    ["mood.shiver"] = {
        suffix = "FreezeShiver", customCue = "shiver",
        mode = "local", priority = P_AMB, cooldown = 2.0, pitchJitter = 2,
    },
    ["mood.drunk"] = {
        suffix = "DrunkHic", customCue = "drunk",
        mode = "local", priority = P_AMB, cooldown = 2.5, pitchJitter = 2,
    },
    ["action.smoke"] = {
        suffix = "Smoke", customCue = "smoke",
        mode = "local", priority = P_AMB, cooldown = 3.0, pitchJitter = 1,
    },

    -- Trading / Mercantile (stock fallback + Tier 2 custom pack cues)
    ["trade.open"] = {
        suffix = "LureCmon", radioSuffix = "WhisperHey", customCue = "trade_open",
        mode = "local", priority = P_CONV, cooldown = 1.8, pitchJitter = 2, radioFilter = true,
    },
    ["trade.deal"] = {
        suffix = "SighReliefed", customCue = "trade_deal",
        mode = "local", priority = P_CONV, cooldown = 1.5, pitchJitter = 2, radioFilter = true,
    },
    ["trade.reject"] = {
        suffix = "LureTsk", customCue = "trade_reject",
        mode = "local", priority = P_CONV, cooldown = 1.5, pitchJitter = 2, radioFilter = true,
    },
    ["trade.haggle"] = {
        suffix = "SighBored", customCue = "trade_haggle",
        mode = "local", priority = P_CONV, cooldown = 1.8, pitchJitter = 2, radioFilter = true,
    },

    -- Combat & Melee (6 stock suffixes + surrender/startle/zombie)
    ["combat.attack"] = {
        suffix = "MeleeAttack", customCue = "attack",
        mode = "local", priority = P_COMB, cooldown = 0.4, pitchJitter = 3,
    },
    ["combat.attack_heavy"] = {
        suffix = "MeleeAttackHeavy", customCue = "attack_heavy",
        mode = "local", priority = P_COMB, cooldown = 0.5, pitchJitter = 3,
    },
    ["combat.shove"] = {
        suffix = "MeleeShove", customCue = "shove",
        mode = "local", priority = P_COMB, cooldown = 0.4, pitchJitter = 3,
    },
    ["combat.stab"] = {
        suffix = "MeleeStab", customCue = "stab",
        mode = "local", priority = P_COMB, cooldown = 0.4, pitchJitter = 3,
    },
    ["combat.stab_ground"] = {
        suffix = "MeleeStabOnGround", customCue = "stab_ground",
        mode = "local", priority = P_COMB, cooldown = 0.5, pitchJitter = 3,
    },
    ["combat.stomp"] = {
        suffix = "MeleeStomp", customCue = "stomp",
        mode = "local", priority = P_COMB, cooldown = 0.5, pitchJitter = 3,
    },
    ["combat.surrender"] = {
        suffix = "ShoutHey", customCue = "surrender",
        mode = "local", priority = P_COMB, cooldown = 1.5, pitchJitter = 2,
    },
    ["combat.startle"] = {
        suffix = "PainFromFallLow", customCue = "startle",
        mode = "local", priority = P_COMB, cooldown = 1.2, pitchJitter = 2,
    },
    ["combat.zombie_growl"] = {
        male = "MaleZombieVoiceA", female = "FemaleZombieVoiceA",
        mode = "local", priority = P_COMB, cooldown = 1.5,
    },
    ["combat.zombie_snarl"] = {
        male = "MaleZombieVoiceB", female = "FemaleZombieVoiceB",
        mode = "local", priority = P_COMB, cooldown = 1.5,
    },

    -- Injury & Pain (all 9 stock suffixes)
    ["injury.generic"] = {
        suffix = "PainMoodle", customCue = "pain",
        mode = "local", priority = P_CRIT, cooldown = 0.75, pitchJitter = 2,
    },
    ["injury.moodle"] = {
        suffix = "PainMoodle", customCue = "pain",
        mode = "local", priority = P_CRIT, cooldown = 0.75, pitchJitter = 2,
    },
    ["injury.blunt"] = {
        suffix = "PainFromHitBlunt", customCue = "pain_blunt",
        mode = "local", priority = P_CRIT, cooldown = 0.75, pitchJitter = 2,
    },
    ["injury.bite"] = {
        suffix = "PainFromBite", customCue = "pain_bite",
        mode = "local", priority = P_CRIT, cooldown = 0.75, pitchJitter = 2,
    },
    ["injury.severe"] = {
        suffix = "PainFromBite", customCue = "pain_severe",
        mode = "local", priority = P_CRIT, cooldown = 0.75, pitchJitter = 2,
    },
    ["injury.glass_cut"] = {
        suffix = "PainFromGlassCut", customCue = "pain_cut",
        mode = "local", priority = P_CRIT, cooldown = 0.75, pitchJitter = 2,
    },
    ["injury.fall_low"] = {
        suffix = "PainFromFallLow", customCue = "pain_fall_low",
        mode = "local", priority = P_CRIT, cooldown = 0.75, pitchJitter = 2,
    },
    ["injury.fall_high"] = {
        suffix = "PainFromFallHigh", customCue = "pain_fall_high",
        mode = "local", priority = P_CRIT, cooldown = 0.75, pitchJitter = 2,
    },
    ["injury.wall"] = {
        suffix = "PainFromRunIntoWall", customCue = "pain_wall",
        mode = "local", priority = P_CRIT, cooldown = 0.75, pitchJitter = 2,
    },
    ["injury.scratch"] = {
        suffix = "PainFromScratch", customCue = "pain_scratch",
        mode = "local", priority = P_CRIT, cooldown = 0.75, pitchJitter = 2,
    },
    ["injury.lacerate"] = {
        suffix = "PainFromLacerate", customCue = "pain_lacerate",
        mode = "local", priority = P_CRIT, cooldown = 0.75, pitchJitter = 2,
    },

    -- Death & Incapacitation (all 3 stock suffixes; world-audible)
    ["incapacitated.impact"] = {
        suffix = "DeathAlone", customCue = "downed",
        mode = "world", priority = P_CRIT, cooldown = 1.0,
        radius = 16, volume = 18, stressHumans = false,
    },
    ["death.alone"] = {
        suffix = "DeathAlone", customCue = "death_alone",
        mode = "world", priority = P_CRIT, cooldown = 1.0,
        radius = 18, volume = 20, stressHumans = false,
    },
    ["death.eaten"] = {
        suffix = "DeathEaten", customCue = "death_eaten",
        mode = "world", priority = P_CRIT, cooldown = 1.0,
        radius = 22, volume = 24, stressHumans = false,
    },
    ["death.fall"] = {
        suffix = "DeathFall", customCue = "death_fall",
        mode = "world", priority = P_CRIT, cooldown = 1.0,
        radius = 18, volume = 20, stressHumans = false,
    },

    -- Effort & Movement (all 7 stock suffixes)
    ["effort.exhausted"] = {
        suffix = "Exercise", customCue = "exhausted",
        mode = "local", priority = P_AMB, cooldown = 3.0, pitchJitter = 2,
    },
    ["effort.jump_low"] = {
        suffix = "JumpLow", customCue = "jump_low",
        mode = "local", priority = P_AMB, cooldown = 0.75, pitchJitter = 2,
    },
    ["effort.jump_high"] = {
        suffix = "JumpHigh", customCue = "jump_high",
        mode = "local", priority = P_AMB, cooldown = 0.75, pitchJitter = 2,
    },
    ["effort.climb_window"] = {
        suffix = "ClimbWindow", customCue = "climb_window",
        mode = "local", priority = P_AMB, cooldown = 1.0, pitchJitter = 2,
    },
    ["effort.corpse_drag"] = {
        suffix = "CorpseDragging", customCue = "corpse_drag",
        mode = "local", priority = P_AMB, cooldown = 1.5, pitchJitter = 2,
    },
    ["effort.corpse_low"] = {
        suffix = "CorpseLowEffort", customCue = "corpse_low",
        mode = "local", priority = P_AMB, cooldown = 1.0, pitchJitter = 2,
    },
    ["effort.corpse_high"] = {
        suffix = "CorpseHighEffort", customCue = "corpse_high",
        mode = "local", priority = P_AMB, cooldown = 1.0, pitchJitter = 2,
    },

    -- Respiratory & Medical Actions (all 7 stock suffixes)
    ["respiratory.cough"] = {
        suffix = "Cough", muffledSuffix = "MuffledCough", customCue = "cough",
        mode = "local", priority = P_AMB, cooldown = 2.0, pitchJitter = 2,
    },
    ["respiratory.muffled_cough"] = {
        suffix = "MuffledCough", customCue = "cough_muffled",
        mode = "local", priority = P_AMB, cooldown = 2.0, pitchJitter = 2,
    },
    ["respiratory.sneeze_light"] = {
        suffix = "SneezeLight", customCue = "sneeze_light",
        mode = "local", priority = P_AMB, cooldown = 2.0, pitchJitter = 2,
    },
    ["respiratory.sneeze_heavy"] = {
        suffix = "SneezeHeavy", customCue = "sneeze_heavy",
        mode = "local", priority = P_AMB, cooldown = 2.0, pitchJitter = 2,
    },
    ["action.bandage"] = {
        suffix = "ApplyBandage", customCue = "bandage",
        mode = "local", priority = P_AMB, cooldown = 1.0, chancePercent = 80, pitchJitter = 2,
    },
    ["action.vomit"] = {
        suffix = "Vomit", customCue = "vomit",
        mode = "local", priority = P_AMB, cooldown = 2.0, pitchJitter = 1,
    },
    ["action.sleep"] = {
        suffix = "Sleep", customCue = "sleep",
        mode = "local", priority = P_AMB, cooldown = 2.0, pitchJitter = 1,
    },
}

-- Short-name aliases (backward compatible with PNC_SemanticSpeechPerformance.VOICE_CUES).
Catalog.Aliases = Catalog.Aliases or {
    greet         = "social.greet",
    farewell      = "social.farewell",
    shout         = "social.shout",
    whisper       = "social.whisper",
    psst          = "social.psst",
    relief        = "mood.relief",
    sigh          = "mood.sigh",
    bored         = "mood.bored",
    shiver        = "mood.shiver",
    beckon        = "social.beckon",
    startle       = "combat.startle",
    pain          = "injury.scratch",
    pain_severe   = "injury.severe",
    surrender     = "combat.surrender",
    attack        = "combat.attack",
    cough         = "respiratory.cough",
    cough_muffled = "respiratory.muffled_cough",
    sneeze        = "respiratory.sneeze_light",
    sneeze_heavy  = "respiratory.sneeze_heavy",
    zombie_growl  = "combat.zombie_growl",
    zombie_snarl  = "combat.zombie_snarl",
}

-- Registered custom voice packs (Tier 2 extensibility).
Catalog.Packs = Catalog.Packs or {}
Catalog.PackOrder = Catalog.PackOrder or {}

local function normKey(value)
    local s = string.lower(tostring(value or ""))
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    return s
end

function Catalog.NormalizeEventID(eventID)
    local key = normKey(eventID)
    if key == "" then return nil end
    if Catalog.Events[key] then return key end
    local mapped = Catalog.Aliases[key]
    if mapped and Catalog.Events[mapped] then return mapped end
    return key
end

function Catalog.Get(eventID)
    local id = Catalog.NormalizeEventID(eventID)
    if not id then return nil end
    return Catalog.Events[id]
end

function Catalog.All()
    return Catalog.Events
end

function Catalog.RegisterEvent(eventID, policy)
    local id = normKey(eventID)
    if id == "" or type(policy) ~= "table" then return false, "invalid_event" end
    Catalog.Events[id] = policy
    return true, id
end

function Catalog.RegisterAlias(shortName, eventID)
    local alias = normKey(shortName)
    local target = normKey(eventID)
    if alias == "" or target == "" then return false end
    Catalog.Aliases[alias] = target
    return true
end

function Catalog.ResolveDeathEvent(cause)
    local c = normKey(cause)
    if c == "eaten" or c == "zombie" or c == "bite" or c == "bitten" or c == "swarm" then
        return "death.eaten"
    end
    if c == "fall" or c == "fell" or c == "gravity" then
        return "death.fall"
    end
    return "death.alone"
end

function Catalog.ResolveDamageEvent(damageKind)
    local k = normKey(damageKind)
    if k == "bite" or k == "bitten" then return "injury.bite" end
    if k == "scratch" then return "injury.scratch" end
    if k == "lacerate" or k == "laceration" or k == "slash" or k == "cut" then
        return "injury.lacerate"
    end
    if k == "glass" or k == "glass_cut" then return "injury.glass_cut" end
    if k == "fall_high" then return "injury.fall_high" end
    if k == "fall_low" or k == "fall" then return "injury.fall_low" end
    if k == "wall" or k == "collision" then return "injury.wall" end
    if k == "blunt" or k == "melee" or k == "hit" or k == "bullet" or k == "gunshot" then
        return "injury.blunt"
    end
    return "injury.generic"
end

-- Tier 2: Register an optional custom voice pack.
-- spec = {
--   priority = 50,
--   resolve = function(cueKey, gender, register, opts) return soundName or nil end,
--   -- OR declarative table:
--   cues = {
--     female = { mercantile = { trade_open = "PCVoice_Default_Female_Mercantile_TradeOpen" }, default = { ... } },
--     male   = { ... },
--   }
-- }
local function compareVoicePackOrder(a, b)
    local pa = Catalog.Packs[a] and Catalog.Packs[a].priority or 0
    local pb = Catalog.Packs[b] and Catalog.Packs[b].priority or 0
    if pa ~= pb then return pa > pb end
    return a < b
end

function Catalog.RegisterPack(packID, spec)
    local id = normKey(packID)
    if id == "" or type(spec) ~= "table" then return false, "invalid_pack" end
    spec.id = id
    spec.priority = tonumber(spec.priority) or 50
    Catalog.Packs[id] = spec
    local found = false
    for i = 1, #Catalog.PackOrder do
        if Catalog.PackOrder[i] == id then found = true; break end
    end
    if not found then Catalog.PackOrder[#Catalog.PackOrder + 1] = id end
    local PC_Util = PsychopatzCore and PsychopatzCore.Util
        or require "PsychopatzCore/Collections/PC_Util"
    PC_Util.sort(Catalog.PackOrder, compareVoicePackOrder)
    return true, id
end

function Catalog.UnregisterPack(packID)
    local id = normKey(packID)
    if not Catalog.Packs[id] then return false end
    Catalog.Packs[id] = nil
    for i = #Catalog.PackOrder, 1, -1 do
        if Catalog.PackOrder[i] == id then table.remove(Catalog.PackOrder, i) end
    end
    return true
end

local function lookupPackSound(cueKey, profile, opts)
    if not cueKey or cueKey == "" or #Catalog.PackOrder == 0 then return nil end
    local gender = (type(profile) == "table" and profile.gender)
        or (type(profile) == "table" and profile.isFemale and "female")
        or "male"
    local register = (type(opts) == "table" and opts.register)
        or (type(profile) == "table" and profile.register)
        or "guarded"
    for i = 1, #Catalog.PackOrder do
        local pack = Catalog.Packs[Catalog.PackOrder[i]]
        if pack then
            if type(pack.resolve) == "function" then
                local ok, resolved = pcall(pack.resolve, cueKey, gender, register, opts)
                if ok and type(resolved) == "string" and resolved ~= "" then
                    return resolved
                end
            elseif type(pack.cues) == "table" then
                local byGender = pack.cues[gender] or pack.cues.any
                if type(byGender) == "table" then
                    local byReg = byGender[register] or byGender.default
                    local sound = (type(byReg) == "table" and byReg[cueKey])
                        or (type(byGender.default) == "table" and byGender.default[cueKey])
                    if type(sound) == "string" and sound ~= "" then
                        return sound
                    end
                end
            end
        end
    end
    return nil
end

function Catalog.ResolveSoundName(eventOrPolicy, profile, opts)
    opts = type(opts) == "table" and opts or {}
    local policy = type(eventOrPolicy) == "table"
        and eventOrPolicy
        or Catalog.Get(eventOrPolicy)
    if not policy then
        if type(eventOrPolicy) == "string" and eventOrPolicy ~= "" then
            return Profile.ResolveAlias(profile, eventOrPolicy), nil
        end
        return nil, nil
    end

    -- 1. Custom voice pack override (Tier 2).
    if policy.customCue and opts.skipCustomPacks ~= true then
        local custom = lookupPackSound(policy.customCue, profile, opts)
        if custom then return custom, policy end
    end

    -- 2. Explicit gendered sound names (e.g., zombie growl/snarl).
    if policy.male or policy.female then
        local isFemale = type(profile) == "table" and profile.isFemale == true
        local chosen = isFemale and (policy.female or policy.male) or (policy.male or policy.female)
        return chosen, policy
    end

    -- 3. Contextual stock suffix (muffled mask / radio channel / default).
    local suffix = policy.suffix
    if opts.muffled == true and policy.muffledSuffix then
        suffix = policy.muffledSuffix
    elseif (opts.channelMedium == "radio" or opts.isRadio == true) and policy.radioSuffix then
        suffix = policy.radioSuffix
    end
    if not suffix or suffix == "" then return nil, policy end
    local prof = resolveProfile()
    if not prof then return nil, policy end
    return prof.ResolveAlias(profile, suffix), policy
end

return Catalog
