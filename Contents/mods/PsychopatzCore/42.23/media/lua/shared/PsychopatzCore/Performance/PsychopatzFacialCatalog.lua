-- Canonical 3-layer facial expression catalog for PsychopatzCore.Performance.Facial.
-- 1:1 with PsychopatzCore.Feeling.CANONICAL (12 feelings) + 12 physical/vocal reflexes
-- and deterministic 0-based <m_BaseTextures> indexing for PC_{M,F}_Face{Upper,Blink,Mouth}.xml.
-- Pure Lua 5.1 / Kahlua2-safe (zero bare table.sort, zero closures, zero engine patches).

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Performance = rawget(PsychopatzCore, "Performance") or {}
PsychopatzCore.Performance.Facial = rawget(PsychopatzCore.Performance, "Facial") or {}

local Facial = PsychopatzCore.Performance.Facial
local Catalog = Facial.Catalog or {}
Facial.Catalog = Catalog

Catalog.VERSION = 1
Catalog.TONE_COUNT = 5

Catalog.UPPER_VARIANTS = {
    "calm",
    "happy",
    "grateful",
    "flirty",
    "proud",
    "sad",
    "afraid",
    "guilty",
    "annoyed",
    "angry",
    "disgust",
    "suspicious",
    "drowsy",
}

Catalog.BLINK_VARIANTS = {
    "blink",
    "squeeze",
}

Catalog.MOUTH_VARIANTS = {
    "neutral",
    "smile",
    "smirk",
    "frown",
    "tense_o",
    "scowl",
    "sneer",
    "flat",
    "talk_half",
    "talk_wide",
    "smile_open",
    "frown_open",
    "grit_open",
    "yawn",
    "sneeze",
    "cough",
    "shout",
    "gasp",
    "kiss",
    "gag",
    "vis_o",
    "vis_e",
    "vis_fv",
    "vis_m",
    "chew",
}

local UPPER_INDEX = {}
for i = 1, #Catalog.UPPER_VARIANTS do
    UPPER_INDEX[Catalog.UPPER_VARIANTS[i]] = i - 1
end

local BLINK_INDEX = {}
for i = 1, #Catalog.BLINK_VARIANTS do
    BLINK_INDEX[Catalog.BLINK_VARIANTS[i]] = i - 1
end

local MOUTH_INDEX = {}
for i = 1, #Catalog.MOUTH_VARIANTS do
    MOUTH_INDEX[Catalog.MOUTH_VARIANTS[i]] = i - 1
end

Catalog.LAYER_INDEX_MAPS = {
    upper = UPPER_INDEX,
    blink = BLINK_INDEX,
    mouth = MOUTH_INDEX,
}

Catalog.ITEM_TYPES = {
    male = {
        upper = "Base.PC_M_FaceUpper",
        blink = "Base.PC_M_FaceBlink",
        mouth = "Base.PC_M_FaceMouth",
    },
    female = {
        upper = "Base.PC_F_FaceUpper",
        blink = "Base.PC_F_FaceBlink",
        mouth = "Base.PC_F_FaceMouth",
    },
}

Catalog.FEELINGS = {
    calm = {
        id = "calm", family = "baseline", upper = "calm",
        restingMouth = "neutral", speakHalf = "talk_half", speakWide = "talk_wide", strongWide = "talk_wide",
        blinkMinMs = 2600, blinkMaxMs = 5200, blinkDurMs = 135,
    },
    happy = {
        id = "happy", family = "positive", upper = "happy",
        restingMouth = "smile", speakHalf = "talk_half", speakWide = "smile_open", strongWide = "smile_open",
        blinkMinMs = 2400, blinkMaxMs = 4600, blinkDurMs = 120,
    },
    grateful = {
        id = "grateful", family = "positive", upper = "grateful",
        restingMouth = "smile", speakHalf = "talk_half", speakWide = "smile_open", strongWide = "smile_open",
        blinkMinMs = 2800, blinkMaxMs = 5400, blinkDurMs = 150,
    },
    flirty = {
        id = "flirty", family = "positive", upper = "flirty",
        restingMouth = "smirk", speakHalf = "talk_half", speakWide = "smile_open", strongWide = "smile_open",
        blinkMinMs = 3000, blinkMaxMs = 5800, blinkDurMs = 190,
    },
    proud = {
        id = "proud", family = "positive", upper = "proud",
        restingMouth = "smirk", speakHalf = "talk_half", speakWide = "talk_wide", strongWide = "smile_open",
        blinkMinMs = 2800, blinkMaxMs = 5500, blinkDurMs = 130,
    },
    sad = {
        id = "sad", family = "vulnerable", upper = "sad",
        restingMouth = "frown", speakHalf = "frown_open", speakWide = "frown_open", strongWide = "frown_open",
        blinkMinMs = 3200, blinkMaxMs = 6200, blinkDurMs = 230,
    },
    afraid = {
        id = "afraid", family = "vulnerable", upper = "afraid",
        restingMouth = "tense_o", speakHalf = "frown_open", speakWide = "gasp", strongWide = "gasp",
        blinkMinMs = 1200, blinkMaxMs = 2600, blinkDurMs = 100,
    },
    guilty = {
        id = "guilty", family = "vulnerable", upper = "guilty",
        restingMouth = "frown", speakHalf = "talk_half", speakWide = "frown_open", strongWide = "frown_open",
        blinkMinMs = 1800, blinkMaxMs = 3600, blinkDurMs = 170,
    },
    annoyed = {
        id = "annoyed", family = "aversive", upper = "annoyed",
        restingMouth = "scowl", speakHalf = "talk_half", speakWide = "grit_open", strongWide = "grit_open",
        blinkMinMs = 3000, blinkMaxMs = 6000, blinkDurMs = 210,
    },
    angry = {
        id = "angry", family = "aversive", upper = "angry",
        restingMouth = "scowl", speakHalf = "grit_open", speakWide = "talk_wide", strongWide = "shout",
        blinkMinMs = 3600, blinkMaxMs = 7200, blinkDurMs = 110,
    },
    disgust = {
        id = "disgust", family = "aversive", upper = "disgust",
        restingMouth = "sneer", speakHalf = "grit_open", speakWide = "talk_wide", strongWide = "gag",
        blinkMinMs = 2500, blinkMaxMs = 5000, blinkDurMs = 160,
    },
    suspicious = {
        id = "suspicious", family = "aversive", upper = "suspicious",
        restingMouth = "flat", speakHalf = "talk_half", speakWide = "talk_wide", strongWide = "grit_open",
        blinkMinMs = 3400, blinkMaxMs = 6600, blinkDurMs = 150,
    },
}

Catalog.FAMILY_DEFAULT_FEELING = {
    baseline = "calm",
    positive = "happy",
    vulnerable = "sad",
    aversive = "annoyed",
}

Catalog.BUILTIN_REFLEXES = {
    yawn = {
        id = "yawn", sustained = false,
        beats = {
            { durMs = 280, upper = "drowsy", blink = nil, mouth = "talk_half" },
            { durMs = 1050, upper = "drowsy", blink = "blink", mouth = "yawn" },
            { durMs = 340, upper = "drowsy", blink = nil, mouth = "talk_half" },
        },
    },
    sneeze = {
        id = "sneeze", sustained = false,
        beats = {
            { durMs = 320, upper = "afraid", blink = nil, mouth = "gasp" },
            { durMs = 420, upper = "disgust", blink = "squeeze", mouth = "sneeze" },
            { durMs = 260, upper = "annoyed", blink = "blink", mouth = "neutral" },
        },
    },
    cough = {
        id = "cough", sustained = false,
        beats = {
            { durMs = 220, upper = "annoyed", blink = "squeeze", mouth = "cough" },
            { durMs = 140, upper = "annoyed", blink = nil, mouth = "talk_half" },
            { durMs = 260, upper = "disgust", blink = "squeeze", mouth = "cough" },
            { durMs = 180, upper = "annoyed", blink = nil, mouth = "neutral" },
        },
    },
    pain = {
        id = "pain", sustained = false,
        beats = {
            { durMs = 520, upper = "angry", blink = "squeeze", mouth = "grit_open" },
            { durMs = 260, upper = "sad", blink = nil, mouth = "frown_open" },
        },
    },
    shout = {
        id = "shout", sustained = false,
        beats = {
            { durMs = 140, upper = "angry", blink = nil, mouth = "grit_open" },
            { durMs = 620, upper = "angry", blink = nil, mouth = "shout" },
            { durMs = 220, upper = "angry", blink = nil, mouth = "grit_open" },
        },
    },
    gasp = {
        id = "gasp", sustained = false,
        beats = {
            { durMs = 560, upper = "afraid", blink = nil, mouth = "gasp" },
            { durMs = 340, upper = "afraid", blink = nil, mouth = "tense_o" },
        },
    },
    cry = {
        id = "cry", sustained = false,
        beats = {
            { durMs = 420, upper = "sad", blink = "squeeze", mouth = "frown_open" },
            { durMs = 300, upper = "sad", blink = nil, mouth = "frown" },
            { durMs = 480, upper = "sad", blink = "squeeze", mouth = "frown_open" },
            { durMs = 320, upper = "sad", blink = nil, mouth = "frown" },
        },
    },
    laugh = {
        id = "laugh", sustained = false,
        beats = {
            { durMs = 240, upper = "happy", blink = "squeeze", mouth = "smile_open" },
            { durMs = 150, upper = "happy", blink = nil, mouth = "smile" },
            { durMs = 260, upper = "happy", blink = "squeeze", mouth = "smile_open" },
            { durMs = 150, upper = "happy", blink = nil, mouth = "smile" },
            { durMs = 280, upper = "happy", blink = "squeeze", mouth = "smile_open" },
        },
    },
    kiss = {
        id = "kiss", sustained = false,
        beats = {
            { durMs = 260, upper = "flirty", blink = nil, mouth = "kiss" },
            { durMs = 580, upper = "flirty", blink = "blink", mouth = "kiss" },
            { durMs = 340, upper = "flirty", blink = nil, mouth = "smile" },
        },
    },
    gag = {
        id = "gag", sustained = false,
        beats = {
            { durMs = 260, upper = "disgust", blink = nil, mouth = "sneer" },
            { durMs = 620, upper = "disgust", blink = "squeeze", mouth = "gag" },
            { durMs = 280, upper = "disgust", blink = nil, mouth = "sneer" },
        },
    },
    shiver = {
        id = "shiver", sustained = false,
        beats = {
            { durMs = 200, upper = "afraid", blink = nil, mouth = "grit_open" },
            { durMs = 180, upper = "afraid", blink = "squeeze", mouth = "tense_o" },
            { durMs = 220, upper = "afraid", blink = nil, mouth = "grit_open" },
            { durMs = 200, upper = "afraid", blink = "squeeze", mouth = "tense_o" },
            { durMs = 220, upper = "afraid", blink = nil, mouth = "grit_open" },
        },
    },
    sleep = {
        id = "sleep", sustained = true,
        beats = {
            { durMs = 4000, upper = "drowsy", blink = "blink", mouth = "neutral" },
        },
    },
}

-- 4 Built-in Looping / Short Consumable Activities (self-registered into ActivityRegistry).
Catalog.BUILTIN_ACTIVITIES = {
    eat = {
        id = "eat",
        loop = true,
        beats = {
            { durMs = 240, upper = nil, blink = nil, mouth = "talk_half" },
            { durMs = 280, upper = nil, blink = nil, mouth = "chew" },
            { durMs = 220, upper = nil, blink = nil, mouth = "vis_m" },
            { durMs = 260, upper = nil, blink = nil, mouth = "chew" },
        },
    },
    drink = {
        id = "drink",
        loop = true,
        beats = {
            { durMs = 340, upper = nil, blink = nil, mouth = "kiss" },
            { durMs = 420, upper = nil, blink = nil, mouth = "vis_o" },
            { durMs = 260, upper = nil, blink = "blink", mouth = "vis_m" },
            { durMs = 240, upper = nil, blink = nil, mouth = "neutral" },
        },
    },
    smoke = {
        id = "smoke",
        loop = true,
        beats = {
            { durMs = 520, upper = "drowsy", blink = nil, mouth = "kiss" },
            { durMs = 480, upper = "drowsy", blink = "blink", mouth = "vis_m" },
            { durMs = 720, upper = nil, blink = nil, mouth = "vis_o" },
            { durMs = 480, upper = nil, blink = nil, mouth = "neutral" },
        },
    },
    pills = {
        id = "pills",
        loop = false,
        beats = {
            { durMs = 280, upper = nil, blink = nil, mouth = "talk_wide" },
            { durMs = 300, upper = nil, blink = "blink", mouth = "vis_m" },
            { durMs = 240, upper = nil, blink = nil, mouth = "neutral" },
        },
    },
}

-- Automatic *stage direction* keyword -> facial reflex mapping (zero edits to 1,000+ Dialogue pools).
Catalog.STAGE_REFLEX_HINTS = {
    { needle = "sneez", reflex = "sneeze" },
    { needle = "achoo", reflex = "sneeze" },
    { needle = "cough", reflex = "cough" },
    { needle = "yawn", reflex = "yawn" },
    { needle = "laugh", reflex = "laugh" },
    { needle = "chuckl", reflex = "laugh" },
    { needle = "giggl", reflex = "laugh" },
    { needle = "sob", reflex = "cry" },
    { needle = "weep", reflex = "cry" },
    { needle = "cries", reflex = "cry" },
    { needle = "crying", reflex = "cry" },
    { needle = "winc", reflex = "pain" },
    { needle = "groan", reflex = "pain" },
    { needle = "flinch", reflex = "gasp" },
    { needle = "gasp", reflex = "gasp" },
    { needle = "shiver", reflex = "shiver" },
    { needle = "trembl", reflex = "shiver" },
    { needle = "gag", reflex = "gag" },
    { needle = "retch", reflex = "gag" },
    { needle = "kiss", reflex = "kiss" },
    { needle = "shout", reflex = "shout" },
    { needle = "yell", reflex = "shout" },
}

-- Precomputed vanilla Build 42 player voice sound names -> reflex (0 runtime string concat).
Catalog.PLAYER_VOICE_SOUNDS = {
    male = {
        { sound = "VoiceMaleCough", reflex = "cough" },
        { sound = "VoiceMaleSneezeLight", reflex = "sneeze" },
        { sound = "VoiceMaleSneezeHeavy", reflex = "sneeze" },
        { sound = "VoiceMaleShoutHey", reflex = "shout" },
        { sound = "VoiceMalePainMoodle", reflex = "pain" },
        { sound = "VoiceMalePainFromBite", reflex = "pain" },
        { sound = "VoiceMalePainFromScratch", reflex = "pain" },
        { sound = "VoiceMaleVomit", reflex = "gag" },
    },
    female = {
        { sound = "VoiceFemaleCough", reflex = "cough" },
        { sound = "VoiceFemaleSneezeLight", reflex = "sneeze" },
        { sound = "VoiceFemaleSneezeHeavy", reflex = "sneeze" },
        { sound = "VoiceFemaleShoutHey", reflex = "shout" },
        { sound = "VoiceFemalePainMoodle", reflex = "pain" },
        { sound = "VoiceFemalePainFromBite", reflex = "pain" },
        { sound = "VoiceFemalePainFromScratch", reflex = "pain" },
        { sound = "VoiceFemaleVomit", reflex = "gag" },
    },
}

-- Core viseme texture names pre-warmed on first portrait bind to prevent 1-frame texture stall.
Catalog.PREWARM_VISEMES = {
    "talk_half", "talk_wide", "vis_o", "vis_e", "vis_fv", "vis_m",
}

-- Automatic voice-event -> reflex mapping (PsychopatzVoiceCatalog -> Performance.Facial)
Catalog.VOICE_EVENT_TO_REFLEX = {
    ["respiratory.sneeze_light"] = "sneeze",
    ["respiratory.sneeze_heavy"] = "sneeze",
    ["respiratory.cough"] = "cough",
    ["respiratory.muffled_cough"] = "cough",
    ["social.shout"] = "shout",
    ["social.shout_hey"] = "shout",
    ["combat.startle"] = "gasp",
    ["mood.shiver"] = "shiver",
    ["action.vomit"] = "gag",
    ["action.sleep"] = "sleep",
    ["injury.generic"] = "pain",
    ["injury.moodle"] = "pain",
    ["injury.blunt"] = "pain",
    ["injury.bite"] = "pain",
    ["injury.severe"] = "pain",
    ["injury.glass_cut"] = "pain",
    ["injury.fall_low"] = "pain",
    ["injury.fall_high"] = "pain",
    ["injury.wall"] = "pain",
    ["injury.scratch"] = "pain",
    ["injury.lacerate"] = "pain",
    ["combat.attack_heavy"] = "pain",
    ["effort.corpse_high"] = "pain",
    ["death.alone"] = "shout",
    ["death.eaten"] = "shout",
    ["death.fall"] = "shout",
}

-- Automatic animation-id -> reflex mapping (CoreGestures / CoreEmotions -> Performance.Facial)
Catalog.ANIM_TO_REFLEX = {
    ["idle.yawn"] = "yawn",
    ["yawn"] = "yawn",
    ["emotion.happy.v3"] = "laugh",
    ["emotion.happy.v4"] = "laugh",
    ["reaction.clap"] = "laugh",
    ["emotion.sad.v2"] = "cry",
    ["emotion.sad.v4"] = "cry",
    ["social.cry_standing_quiet"] = "cry",
    ["social.cry_standing_sob"] = "cry",
    ["emotion.angry.v4"] = "shout",
    ["emotion.afraid.v2"] = "shiver",
    ["emotion.afraid.v4"] = "gasp",
    ["reaction.freeze"] = "gasp",
    ["emotion.disgust.v4"] = "gag",
    ["emotion.flirty.v4"] = "kiss",
}

local function normLower(value)
    if type(value) ~= "string" then return "" end
    local s = string.lower(value)
    s = string.gsub(s, "^%s+", "")
    return (string.gsub(s, "%s+$", ""))
end

function Catalog.NormalizeToneIndex(toneZeroBased)
    local t = math.floor(tonumber(toneZeroBased) or 0)
    if t < 0 then return 0 end
    if t >= Catalog.TONE_COUNT then return Catalog.TONE_COUNT - 1 end
    return t
end

-- Returns 0-based ClothingItem <m_BaseTextures> index (or nil if invalid).
function Catalog.GetTextureIndex(layer, variant, toneZeroBased)
    local map = Catalog.LAYER_INDEX_MAPS[normLower(layer)]
    if not map then return nil end
    local vIdx = map[normLower(variant)]
    if vIdx == nil then return nil end
    return (vIdx * Catalog.TONE_COUNT) + Catalog.NormalizeToneIndex(toneZeroBased)
end

function Catalog.GetItemType(isFemale, layer)
    local gender = isFemale == true and "female" or "male"
    local map = Catalog.ITEM_TYPES[gender]
    return map and map[normLower(layer)] or nil
end

function Catalog.GetFeeling(feelingOrFamily)
    local key = normLower(feelingOrFamily)
    if key ~= "" and Catalog.FEELINGS[key] then
        return Catalog.FEELINGS[key]
    end
    local fromFamily = Catalog.FAMILY_DEFAULT_FEELING[key]
    if fromFamily and Catalog.FEELINGS[fromFamily] then
        return Catalog.FEELINGS[fromFamily]
    end
    return Catalog.FEELINGS.calm
end

function Catalog.ResolveReflexForVoice(voiceEvent)
    local key = normLower(voiceEvent)
    if key == "" then return nil end
    if Catalog.VOICE_EVENT_TO_REFLEX[key] then
        return Catalog.VOICE_EVENT_TO_REFLEX[key]
    end
    if string.sub(key, 1, 7) == "injury." then
        return "pain"
    end
    if string.sub(key, 1, 6) == "death." then
        return "shout"
    end
    return nil
end

function Catalog.ResolveReflexForStageDirection(segText)
    if type(segText) ~= "string" or segText == "" then return nil end
    local low = string.lower(segText)
    local hints = Catalog.STAGE_REFLEX_HINTS
    for i = 1, #hints do
        if string.find(low, hints[i].needle, 1, true) then
            return hints[i].reflex
        end
    end
    return nil
end

function Catalog.ResolvePlayerActionActivity(performingAction, foodType)
    local act = normLower(performingAction)
    if act == "" then return nil end
    local food = normLower(foodType)
    if act == "eat" then
        if food == "cigarettes" or food == "pipe" or food == "cigar" or string.find(food, "smoke", 1, true) then
            return "smoke"
        end
        if food == "drink" or food == "bottle" or food == "popcan" then
            return "drink"
        end
        return "eat"
    end
    if act == "drink" or act == "drink_tap" or string.sub(act, 1, 5) == "drink" then
        return "drink"
    end
    if act == "takepills" or act == "pills" then
        return "pills"
    end
    if act == "smoke" then
        return "smoke"
    end
    return nil
end

function Catalog.ResolveReflexForAnimation(animID)
    local key = normLower(animID)
    if key == "" then return nil end
    return Catalog.ANIM_TO_REFLEX[key]
end

return Catalog
