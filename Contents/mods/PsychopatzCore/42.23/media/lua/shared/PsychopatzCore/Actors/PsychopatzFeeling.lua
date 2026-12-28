-- Canonical 12-Feeling Core Emotional Primitive (0 Bytes Persisted).
-- Single source of truth across PsychopatzCore, ProjectHoomans, and DynamicTrading.
-- See Docs/Jobs/UnifiedPrimitiveFeeling/ARCHITECTURE.md.
--
-- Performance & Save Footprint Contract:
--   * 0 bytes persisted to ModData / ModStorage / actors_hot_b*.
--   * Pure O(1) deterministic 4-layer resolver + bounded RAM stimulus cache
--     with lazy WorldAgeHours decay (zero OnTick polling).
--   * Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next(), zero goto).

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Feeling = PsychopatzCore.Feeling or {}

local Feeling = PsychopatzCore.Feeling
if type(rawget(PsychopatzCore, "Actors")) == "table" then
    PsychopatzCore.Actors.Feeling = Feeling
end

local Util = require "PsychopatzCore/Collections/PC_Util"
local Personality = require "PsychopatzCore/Actors/PsychopatzActorPersonality"
local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Feeling.VERSION = 1
Feeling.MAX_STIMULUS_ENTRIES = 96
Feeling.DEFAULT_TTL_HOURS = 2.0

Feeling.CANONICAL = {
    "happy", "grateful", "flirty", "proud",
    "sad", "afraid", "guilty",
    "annoyed", "angry", "disgust", "suspicious",
    "calm",
}

Feeling.FAMILIES = {
    positive = { "happy", "grateful", "flirty", "proud" },
    vulnerable = { "sad", "afraid", "guilty" },
    aversive = { "annoyed", "angry", "disgust", "suspicious" },
    baseline = { "calm" },
}

Feeling.FEELING_TO_FAMILY = {
    happy = "positive",
    grateful = "positive",
    flirty = "positive",
    proud = "positive",
    sad = "vulnerable",
    afraid = "vulnerable",
    guilty = "vulnerable",
    annoyed = "aversive",
    angry = "aversive",
    disgust = "aversive",
    suspicious = "aversive",
    calm = "baseline",
}

Feeling.FAMILY_TO_VALENCE = {
    positive = "positive",
    vulnerable = "negative",
    aversive = "negative",
    baseline = "neutral",
}

Feeling.INTENSITY_RANK = {
    mild = 1,
    moderate = 2,
    strong = 3,
}

Feeling.RANK_TO_INTENSITY = {
    [1] = "mild",
    [2] = "moderate",
    [3] = "strong",
}

-- Register canonical condition fields with Dialogue on load (idempotent).
Dialogue.RegisterConditionField("feeling")
Dialogue.RegisterConditionField("feelingFamily")
Dialogue.RegisterConditionField("feelingIntensity")
Dialogue.RegisterConditionField("secondaryFeeling")
Dialogue.RegisterConditionField("notFeeling")
Dialogue.RegisterConditionField("notFeelingFamily")

-- Bounded RAM-only stimulus store keyed by "actorKey::targetKey".
Feeling._stimuli = Feeling._stimuli or {}
Feeling._stimulusOrder = Feeling._stimulusOrder or {}
Feeling._customRules = Feeling._customRules or {}

local function normLower(v)
    if type(v) ~= "string" then return "" end
    local s = string.lower(v)
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    return s
end

local function normUpper(v)
    if type(v) ~= "string" then return "" end
    local s = string.upper(v)
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    return s
end

local function getWorldAgeHours(explicitHours)
    if tonumber(explicitHours) ~= nil then
        return tonumber(explicitHours)
    end
    local signals = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if signals and type(signals.GetWorldAgeHours) == "function" then
        return tonumber(signals.GetWorldAgeHours()) or 0
    end
    local gt = getGameTime and getGameTime() or nil
    if gt and type(gt.getWorldAgeHours) == "function" then
        return tonumber(gt:getWorldAgeHours()) or 0
    end
    return 0
end

local function actorKeyOf(actor, fallbackID)
    if type(actor) == "string" and actor ~= "" then return actor end
    if type(actor) == "table" then
        local id = actor.actorID or actor.actorId or actor.id or actor.npcID or actor.traderID
            or (type(actor.identity) == "table" and (actor.identity.actorID or actor.identity.actorId or actor.identity.id))
            or fallbackID
        if id ~= nil and tostring(id) ~= "" then return tostring(id) end
    end
    if fallbackID ~= nil and tostring(fallbackID) ~= "" then return tostring(fallbackID) end
    return ""
end

local function stimKey(actorKey, targetKey)
    return tostring(actorKey or "") .. "::" .. tostring(targetKey or "*")
end

function Feeling.IsValid(name)
    return Feeling.FEELING_TO_FAMILY[normLower(name)] ~= nil
end

function Feeling.FamilyOf(name)
    return Feeling.FEELING_TO_FAMILY[normLower(name)] or "baseline"
end

function Feeling.Normalize(name, fallback)
    local low = normLower(name)
    if Feeling.FEELING_TO_FAMILY[low] then return low end
    return fallback or "calm"
end

function Feeling.NormalizeIntensity(intensity, fallback)
    local low = normLower(intensity)
    if Feeling.INTENSITY_RANK[low] then return low end
    return fallback or "mild"
end

function Feeling.Reset()
    Feeling._stimuli = {}
    Feeling._stimulusOrder = {}
end

local function touchStimulusOrder(key)
    local order = Feeling._stimulusOrder
    for i = 1, #order do
        if order[i] == key then
            table.remove(order, i)
            break
        end
    end
    order[#order + 1] = key
    while #order > Feeling.MAX_STIMULUS_ENTRIES do
        local evict = table.remove(order, 1)
        if evict then Feeling._stimuli[evict] = nil end
    end
end

-- Declarative stimulus -> feeling transition rules modulated by 7-axis
-- personality and directed relationship standing.
local function evaluateBuiltinStimulus(actID, axes, rel, opts)
    local agg = tonumber(axes.aggression) or 50
    local bra = tonumber(axes.bravery) or 50
    local cmp = tonumber(axes.compassion) or 50
    local frg = tonumber(axes.forgiveness) or 50
    local soc = tonumber(axes.sociability) or 50
    local mat = tonumber(axes.materialism) or 50

    local app = tonumber(rel.approval) or 0
    local resp = tonumber(rel.respect) or 0
    local hostility = tonumber(opts.hostilityCount) or 0
    local fedUp = opts.fedUp == true
    local patience = normLower(opts.patienceLevel or "")

    if actID == "HATE_SPEECH" then
        return "disgust", "strong", "angry", "stimulus:hate_speech"
    end

    if actID == "SWEAR_VENT" then
        if cmp >= 60 then
            return "calm", "mild", "sad", "stimulus:swear_vent_empathy"
        end
        return "calm", "mild", nil, "stimulus:swear_vent"
    end

    if actID == "INSULT" or actID == "HOSTILE_REMARK" or actID == "MOCK" then
        local sev = normLower(opts.insultSeverity or opts.severity or "")
        if fedUp or hostility >= 2 or agg >= 60 or sev == "severe" then
            local inten = (fedUp or agg >= 70 or hostility >= 3 or sev == "severe") and "strong" or "moderate"
            return "angry", inten, "suspicious", "stimulus:" .. string.lower(actID)
        end
        if bra <= 35 and agg < 50 then
            if cmp >= 60 then
                return "sad", "moderate", "afraid", "stimulus:" .. string.lower(actID) .. "_hurt"
            end
            return "afraid", "moderate", "sad", "stimulus:" .. string.lower(actID) .. "_timid"
        end
        if frg >= 70 and hostility <= 1 and sev ~= "moderate" then
            return "annoyed", "mild", nil, "stimulus:" .. string.lower(actID) .. "_forgiving"
        end
        local baseInten = (sev == "mild" and "mild") or "moderate"
        return "annoyed", baseInten, "angry", "stimulus:" .. string.lower(actID)
    end

    if actID == "THREATEN" then
        if bra >= 62 or agg >= 65 then
            return "angry", "strong", "suspicious", "stimulus:threaten_defiant"
        end
        return "afraid", "strong", "suspicious", "stimulus:threaten_feared"
    end

    if actID == "APOLOGIZE" then
        if frg < 42 and (app <= -20 or hostility >= 2) then
            return "suspicious", "moderate", "annoyed", "stimulus:apologize_guarded"
        end
        if app >= 20 or frg >= 65 then
            return "calm", "mild", "happy", "stimulus:apologize_accepted"
        end
        return "calm", "mild", nil, "stimulus:apologize_settled"
    end

    if actID == "COMPLIMENT" then
        if app <= -20 then
            return "suspicious", "moderate", "annoyed", "stimulus:compliment_distrust"
        end
        if app >= 35 and soc >= 58 then
            local inten = (app >= 65) and "moderate" or "mild"
            return "flirty", inten, "happy", "stimulus:compliment_warm"
        end
        if mat >= 68 or resp >= 45 then
            return "proud", "moderate", "happy", "stimulus:compliment_proud"
        end
        return "happy", "moderate", nil, "stimulus:compliment"
    end

    if actID == "THANK" then
        if cmp >= 55 then
            return "happy", "moderate", "proud", "stimulus:thank_warm"
        end
        return "proud", "mild", "happy", "stimulus:thank"
    end

    if actID == "GIFT" then
        if opts.spoiled == true or opts.giftDisposition == "rejected" or opts.repulsive == true then
            return "disgust", "moderate", "annoyed", "stimulus:gift_repulsive"
        end
        if app <= -40 then
            return "suspicious", "moderate", "grateful", "stimulus:gift_wary"
        end
        local inten = (opts.highValue == true or cmp >= 60 or app >= 30) and "strong" or "moderate"
        return "grateful", inten, "happy", "stimulus:gift"
    end

    if actID == "FLIRT" then
        if app >= 30 and soc >= 45 then
            local inten = (app >= 65) and "strong" or "moderate"
            return "flirty", inten, "happy", "stimulus:flirt_reciprocated"
        end
        if app >= 0 and soc >= 60 then
            return "flirty", "mild", "happy", "stimulus:flirt_playful"
        end
        if app <= -15 or agg >= 68 then
            return "annoyed", "moderate", "disgust", "stimulus:flirt_rebuffed"
        end
        return "suspicious", "mild", "annoyed", "stimulus:flirt_guarded"
    end

    if actID == "EXPRESS_LOVE" then
        local bond = type(rel.bond) == "table" and rel.bond or nil
        local bClass = normLower(opts.bondClass or (bond and bond.class) or "")
        local bKind = normLower(opts.bondKind or (bond and bond.kind) or "")
        local estranged = opts.isEstranged == true or (bond and bond.estranged == true)
        if estranged or app <= -20 or normLower(rel.state or "") == "enemy" or bClass == "enmity" then
            local inten = (app <= -50 or agg >= 65) and "strong" or "moderate"
            return (agg >= 60 and "angry" or "annoyed"), inten, "suspicious", "stimulus:express_love_rejected"
        end
        if bClass == "lover" or bKind == "spouse" then
            local inten = (app >= 65) and "strong" or "moderate"
            return "flirty", inten, "happy", "stimulus:express_love_lover"
        end
        if bClass == "family" then
            local inten = (app >= 60) and "strong" or "moderate"
            return "happy", inten, "grateful", "stimulus:express_love_family"
        end
        if bClass == "friend" or app >= 35 then
            return "grateful", "moderate", "happy", "stimulus:express_love_friend"
        end
        return "suspicious", "mild", "calm", "stimulus:express_love_stranger"
    end

    if actID == "MISS_YOU" then
        local bond = type(rel.bond) == "table" and rel.bond or nil
        local bClass = normLower(opts.bondClass or (bond and bond.class) or "")
        local estranged = opts.isEstranged == true or (bond and bond.estranged == true)
        if estranged or app <= -20 or normLower(rel.state or "") == "enemy" or bClass == "enmity" then
            return "annoyed", "mild", "suspicious", "stimulus:miss_you_rejected"
        end
        if bClass == "lover" or bClass == "family" then
            return "grateful", "strong", "happy", "stimulus:miss_you_close"
        end
        if bClass == "friend" or app >= 25 then
            return "happy", "moderate", "grateful", "stimulus:miss_you_friend"
        end
        return "suspicious", "mild", "calm", "stimulus:miss_you_stranger"
    end

    if actID == "COMFORT" then
        if app <= -30 then
            return "annoyed", "mild", "suspicious", "stimulus:comfort_rejected"
        end
        return "grateful", "moderate", "calm", "stimulus:comfort_received"
    end

    if actID == "JOKE" then
        if app <= -25 or patience == "exhausted" or fedUp then
            return "annoyed", "moderate", nil, "stimulus:joke_bad_timing"
        end
        local inten = (soc >= 55 or app >= 25) and "moderate" or "mild"
        return "happy", inten, nil, "stimulus:joke"
    end

    if actID == "BRAG" then
        if resp >= 30 or app >= 30 then
            return "proud", "mild", "happy", "stimulus:brag_impressed"
        end
        if agg >= 60 or app < 0 then
            return "annoyed", "moderate", "disgust", "stimulus:brag_annoyed"
        end
        return "suspicious", "mild", nil, "stimulus:brag_skeptical"
    end

    if actID == "CONFESS" then
        if cmp >= 55 or frg >= 55 then
            return "sad", "mild", "grateful", "stimulus:confess_empathy"
        end
        if agg >= 65 and frg < 45 then
            return "angry", "moderate", "disgust", "stimulus:confess_outrage"
        end
        return "suspicious", "moderate", "sad", "stimulus:confess_wary"
    end

    if actID == "COMPLAIN" then
        if cmp >= 60 then
            return "sad", "mild", nil, "stimulus:complain_empathy"
        end
        if patience == "exhausted" or agg >= 70 then
            return "annoyed", "mild", nil, "stimulus:complain_impatient"
        end
        return "calm", "mild", nil, "stimulus:complain"
    end

    if actID == "SELF_REFLECTION" then
        if cmp >= 55 then
            return "sad", "mild", "calm", "stimulus:self_reflection_empathy"
        end
        return "calm", "mild", nil, "stimulus:self_reflection"
    end

    if actID == "TRADE_SUCCESS" then
        if opts.generous == true or opts.giftedShortfall == true then
            return "grateful", "moderate", "happy", "stimulus:trade_generous"
        end
        if mat >= 60 then
            return "proud", "mild", "happy", "stimulus:trade_profit"
        end
        return "happy", "mild", nil, "stimulus:trade_success"
    end

    if actID == "TRADE_SPOILED" or actID == "DISGUST" then
        return "disgust", "moderate", "annoyed", "stimulus:" .. string.lower(actID)
    end

    if actID == "TRADE_REFUSED" then
        if fedUp then
            return "angry", "strong", "suspicious", "stimulus:trade_cutoff"
        end
        return "annoyed", "mild", nil, "stimulus:trade_refused"
    end

    if actID == "GUILT" or actID == "CAUGHT_LYING" then
        return "guilty", "moderate", "afraid", "stimulus:" .. string.lower(actID)
    end

    if actID == "GRIEF" or actID == "LOSS" then
        return "sad", "strong", nil, "stimulus:" .. string.lower(actID)
    end

    if actID == "WORLD_DANGER" or actID == "AMBUSH" then
        if bra >= 70 then
            return "angry", "moderate", "afraid", "stimulus:danger_brace"
        end
        return "afraid", "strong", "suspicious", "stimulus:danger"
    end

    return nil
end

function Feeling.RegisterStimulusRule(actID, fn)
    local id = normUpper(actID)
    if id == "" or type(fn) ~= "function" then return false end
    Feeling._customRules[id] = fn
    return true
end

-- Records a RAM-only emotional stimulus for (actor, targetKey). Never persisted.
-- Accepts either an explicit `feeling` or a semantic `actID` evaluated via
-- personality + standing.
function Feeling.RecordStimulus(actor, targetKey, spec)
    if type(spec) ~= "table" then return nil end
    local aKey = actorKeyOf(actor, spec.actorID or spec.actorId)
    if aKey == "" then return nil end

    local prof = Personality.Resolve(actor, spec)
    local axes = prof and prof.axes or {}
    local rel = type(spec.relationship) == "table" and spec.relationship or {
        approval = spec.approval,
        respect = spec.respect,
        familiarity = spec.familiarity,
        state = spec.state,
    }

    local fName = spec.feeling and Feeling.Normalize(spec.feeling, nil) or nil
    local inten = spec.feelingIntensity or spec.intensity
    local sec = spec.secondaryFeeling and Feeling.Normalize(spec.secondaryFeeling, nil) or nil
    local reason = spec.reason

    local actID = normUpper(spec.actID or spec.stimulus or "")
    if not fName and actID ~= "" then
        local custom = Feeling._customRules[actID]
        if type(custom) == "function" then
            fName, inten, sec, reason = custom(axes, rel, spec)
        else
            fName, inten, sec, reason = evaluateBuiltinStimulus(actID, axes, rel, spec)
        end
    end
    if not fName or not Feeling.IsValid(fName) then return nil end

    local now = getWorldAgeHours(spec.worldAgeHours)
    local ttl = tonumber(spec.ttlHours) or Feeling.DEFAULT_TTL_HOURS
    if ttl < 0.05 then ttl = 0.05 end

    local entry = {
        feeling = Feeling.Normalize(fName),
        intensity = Feeling.NormalizeIntensity(inten, "moderate"),
        secondary = (sec and Feeling.IsValid(sec) and sec ~= fName) and sec or nil,
        reason = tostring(reason or ("stimulus:" .. string.lower(actID ~= "" and actID or fName))),
        recordedAt = now,
        ttlHours = ttl,
        actID = actID ~= "" and actID or nil,
    }

    local key = stimKey(aKey, targetKey)
    Feeling._stimuli[key] = entry
    touchStimulusOrder(key)
    return entry
end

-- Lazy WorldAgeHours decay on read (zero OnTick polling).
local function readActiveStimulus(actorKey, targetKey, nowHours)
    if actorKey == "" then return nil end
    local key = stimKey(actorKey, targetKey)
    local entry = Feeling._stimuli[key]
    if not entry and targetKey and targetKey ~= "*" then
        key = stimKey(actorKey, "*")
        entry = Feeling._stimuli[key]
    end
    if not entry then return nil end

    local age = math.max(0, (tonumber(nowHours) or 0) - (tonumber(entry.recordedAt) or 0))
    local ttl = tonumber(entry.ttlHours) or Feeling.DEFAULT_TTL_HOURS
    if age >= ttl then
        Feeling._stimuli[key] = nil
        return nil
    end

    local rank = Feeling.INTENSITY_RANK[entry.intensity] or 2
    if age >= ttl * 0.65 and rank > 1 then
        rank = rank - 1
    end
    return {
        feeling = entry.feeling,
        intensity = Feeling.RANK_TO_INTENSITY[rank] or "mild",
        secondary = entry.secondary,
        reason = entry.reason,
        actID = entry.actID,
        ageHours = age,
    }
end

-- Deterministic 4-layer Feeling Resolver (0 bytes persisted).
-- Priority: 1) Active RAM stimulus > 2) Relationship & patience > 3) Survival/world > 4) Personality baseline.
function Feeling.Resolve(actor, context, opts)
    context = type(context) == "table" and context or {}
    opts = type(opts) == "table" and opts or {}

    local reasons = {}
    local prof = Personality.Resolve(actor, context)
    local axes = prof and prof.axes or {}
    local agg = tonumber(axes.aggression) or 50
    local bra = tonumber(axes.bravery) or 50
    local cmp = tonumber(axes.compassion) or 50
    local soc = tonumber(axes.sociability) or 50
    local loy = tonumber(axes.loyalty) or 50

    local rel = type(context.relationship) == "table" and context.relationship or {}
    local app = tonumber(context.approval ~= nil and context.approval or rel.approval) or 0
    local resp = tonumber(context.respect ~= nil and context.respect or rel.respect) or 0
    local fam = tonumber(context.effectiveFamiliarity or context.familiarity or rel.familiarity) or 0
    local relState = normLower(context.relationshipState or rel.state or "")
    local bondClass = normLower(context.bondClass or (type(rel.bond) == "table" and rel.bond.class) or "")
    local patience = normLower(context.patienceLevel or "")
    local hostility = tonumber(context.hostilityCount) or 0
    local fedUp = context.fedUp == true or context.fed_up == true

    local now = getWorldAgeHours(opts.worldAgeHours or context.worldAgeHours)
    local aKey = actorKeyOf(actor, context.actorID or context.actorId or opts.actorID)
    local tKey = opts.targetKey or context.targetKey or "*"

    local feeling = nil
    local intensity = "mild"
    local secondary = nil
    local source = "baseline"

    -- Explicit override (e.g. test harness or authored scene lock)
    if opts.overrideFeeling and Feeling.IsValid(opts.overrideFeeling) then
        feeling = Feeling.Normalize(opts.overrideFeeling)
        intensity = Feeling.NormalizeIntensity(opts.overrideIntensity, "moderate")
        secondary = opts.overrideSecondary and Feeling.Normalize(opts.overrideSecondary, nil) or nil
        source = "override"
        reasons[#reasons + 1] = "override:" .. feeling
    end

    -- Layer 1: Active RAM stimulus (lazy WorldAgeHours decay)
    if not feeling and opts.ignoreStimulus ~= true then
        local stim = readActiveStimulus(aKey, tKey, now)
        if stim then
            feeling = stim.feeling
            intensity = stim.intensity
            secondary = stim.secondary
            source = "stimulus"
            reasons[#reasons + 1] = stim.reason
        end
    end

    -- Layer 2: Directed relationship & session patience
    if not feeling then
        if fedUp or hostility >= 2 then
            feeling = "angry"
            intensity = (fedUp or hostility >= 3) and "strong" or "moderate"
            secondary = "suspicious"
            source = "relationship"
            reasons[#reasons + 1] = fedUp and "rel:fed_up" or ("rel:hostility_" .. tostring(hostility))
        elseif context.guilty == true then
            feeling = "guilty"
            intensity = "moderate"
            source = "relationship"
            reasons[#reasons + 1] = "ctx:guilty"
        elseif context.disgusted == true then
            feeling = "disgust"
            intensity = "moderate"
            source = "relationship"
            reasons[#reasons + 1] = "ctx:disgusted"
        elseif app <= -50 or relState == "enemy" then
            if resp <= -35 then
                feeling = "disgust"
                secondary = "angry"
            else
                feeling = "angry"
                secondary = "suspicious"
            end
            intensity = (app <= -70) and "strong" or "moderate"
            source = "relationship"
            reasons[#reasons + 1] = "rel:hostile(app=" .. tostring(math.floor(app)) .. ")"
        elseif app <= -20 then
            if agg >= 60 or patience == "low" or patience == "exhausted" then
                feeling = "annoyed"
                secondary = "suspicious"
            else
                feeling = "suspicious"
                secondary = "annoyed"
            end
            intensity = (app <= -35) and "moderate" or "mild"
            source = "relationship"
            reasons[#reasons + 1] = "rel:wary(app=" .. tostring(math.floor(app)) .. ")"
        elseif patience == "exhausted" or context.annoyed == true then
            feeling = "annoyed"
            intensity = (patience == "exhausted") and "moderate" or "mild"
            source = "relationship"
            reasons[#reasons + 1] = "session:patience_low"
        elseif bondClass == "lover" and app >= 40 then
            feeling = "flirty"
            intensity = (app >= 75) and "strong" or "moderate"
            secondary = "happy"
            source = "relationship"
            reasons[#reasons + 1] = "rel:lover_bond"
        elseif app >= 55 and fam >= 35 then
            if resp >= 55 and loy >= 60 then
                feeling = "grateful"
                secondary = "happy"
            else
                feeling = "happy"
                secondary = (soc >= 68) and "flirty" or "grateful"
            end
            intensity = (app >= 75) and "strong" or "moderate"
            source = "relationship"
            reasons[#reasons + 1] = "rel:favorite(app=" .. tostring(math.floor(app)) .. ")"
        elseif app >= 25 then
            feeling = (resp >= 45) and "proud" or "happy"
            intensity = "mild"
            source = "relationship"
            reasons[#reasons + 1] = "rel:friendly(app=" .. tostring(math.floor(app)) .. ")"
        end
    end

    -- Layer 3: Physical & world survival context
    if not feeling then
        local mood = normLower(context.mood or "")
        if context.panicked == true or context.threatened == true or mood == "panicked" then
            feeling = (bra >= 72) and "angry" or "afraid"
            intensity = "strong"
            secondary = (feeling == "angry") and "afraid" or "suspicious"
            source = "world"
            reasons[#reasons + 1] = "world:threat"
        elseif context.grieving == true or mood == "sad" or mood == "unhappy" then
            feeling = "sad"
            intensity = context.grieving == true and "strong" or "moderate"
            source = "world"
            reasons[#reasons + 1] = "world:sad"
        elseif context.injured == true or context.speakerInjured == true then
            feeling = (bra <= 45) and "afraid" or "annoyed"
            intensity = "moderate"
            secondary = "sad"
            source = "world"
            reasons[#reasons + 1] = "world:injured"
        elseif context.hungry == true or context.thirsty == true or context.tired == true then
            feeling = (cmp >= 60) and "sad" or "annoyed"
            intensity = "mild"
            source = "world"
            reasons[#reasons + 1] = "world:survival_strain"
        end
    end

    -- Layer 4: 7-axis personality baseline (gives strangers grounded character)
    if not feeling then
        source = "baseline"
        if fam < 15 and (soc <= 38 or agg >= 65) then
            feeling = "suspicious"
            intensity = "mild"
            reasons[#reasons + 1] = "axis:guarded_stranger"
        elseif soc >= 68 and agg <= 45 then
            feeling = "happy"
            intensity = "mild"
            reasons[#reasons + 1] = "axis:warm_baseline"
        elseif bra >= 70 and loy >= 65 and resp >= 20 then
            feeling = "proud"
            intensity = "mild"
            reasons[#reasons + 1] = "axis:proud_baseline"
        else
            feeling = "calm"
            intensity = "mild"
            reasons[#reasons + 1] = "baseline:calm"
        end
    end

    -- Secondary modulation from physical/world stress if not already set
    if not secondary and source == "relationship" then
        if context.injured == true or context.panicked == true then
            secondary = "afraid"
            reasons[#reasons + 1] = "mod:injured"
        elseif context.worldEra == "deep_winter" or context.snowing == true then
            if feeling == "calm" then secondary = "sad" end
        end
    end

    if secondary == feeling then secondary = nil end
    local famName = Feeling.FEELING_TO_FAMILY[feeling] or "baseline"

    return {
        feeling = feeling,
        feelingFamily = famName,
        feelingIntensity = Feeling.NormalizeIntensity(intensity, "mild"),
        secondaryFeeling = secondary,
        source = source,
        reasons = reasons,
        valence = Feeling.FAMILY_TO_VALENCE[famName] or "neutral",
        voiceRegister = prof and prof.voiceRegister or nil,
        socialStyle = prof and prof.socialStyle or nil,
    }
end

-- Augments a Dialogue context with canonical feeling fields without overwriting
-- existing legacy stance/socialStyle/voiceRegister keys.
function Feeling.ApplyToDialogueContext(ctx, resolved)
    if type(ctx) ~= "table" or type(resolved) ~= "table" then return ctx end
    ctx.feeling = resolved.feeling
    ctx.feelingFamily = resolved.feelingFamily
    ctx.feelingIntensity = resolved.feelingIntensity
    if resolved.secondaryFeeling then
        ctx.secondaryFeeling = resolved.secondaryFeeling
    end
    if ctx.voiceRegister == nil and resolved.voiceRegister then
        ctx.voiceRegister = resolved.voiceRegister
    end
    if ctx.socialStyle == nil and resolved.socialStyle then
        ctx.socialStyle = resolved.socialStyle
    end
    return ctx
end

-- 3-slot compositional helper with double-opener guard:
-- Only prepends `feeling.opener` when the chosen domain variant is NOT already
-- an exact `feeling` variant (or when `opts.forceOpener == true`).
function Feeling.ComposeWithOpener(poolID, ctx, tokens, seed, opts)
    opts = type(opts) == "table" and opts or {}
    local body, vid = Dialogue.Select(poolID, ctx, tokens, seed)
    if type(body) ~= "string" or body == "" then
        return body, vid, nil
    end
    if opts.allowOpener == false or not Dialogue.HasPool("feeling.opener") then
        return body, vid, nil
    end

    -- Check if the chosen domain variant already authored an exact feeling line
    local bodyIsExactFeeling = false
    local pool = Dialogue._pools and Dialogue._pools[poolID] or nil
    if pool and vid then
        for i = 1, #(pool.variants or {}) do
            local v = pool.variants[i]
            if v and v.id == vid and type(v.when) == "table" and v.when.feeling ~= nil then
                bodyIsExactFeeling = true
                break
            end
        end
    end

    if bodyIsExactFeeling and opts.forceOpener ~= true then
        return body, vid, nil
    end

    -- Skip calm baseline opener unless forced so calm lines never double-greet
    local f = normLower(ctx and ctx.feeling or "calm")
    if f == "calm" and opts.forceOpener ~= true then
        return body, vid, nil
    end

    local opener, openerVid = Dialogue.Select("feeling.opener", ctx, tokens, tostring(seed or poolID) .. ":opener")
    if type(opener) == "string" and opener ~= "" then
        return Dialogue.JoinClauses({ opener, body }), vid, openerVid
    end
    return body, vid, nil
end

function Feeling.FormatTrace(resolved)
    if type(resolved) ~= "table" then return "[FEELING] feeling=calm(mild) src=baseline" end
    local sec = resolved.secondaryFeeling and (" secondary=" .. tostring(resolved.secondaryFeeling)) or ""
    local r = (type(resolved.reasons) == "table" and #resolved.reasons > 0)
        and (" reasons=[" .. table.concat(resolved.reasons, ",") .. "]") or ""
    return string.format("[FEELING] feeling=%s(%s) fam=%s%s src=%s%s",
        tostring(resolved.feeling or "calm"),
        tostring(resolved.feelingIntensity or "mild"),
        tostring(resolved.feelingFamily or "baseline"),
        sec,
        tostring(resolved.source or "baseline"),
        r
    )
end

function Feeling.AuditCoverage(options)
    local Audit = PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.DialogueQualityAudit
        or require "PsychopatzCore/ConvoEngine/DialogueQualityAudit"
    return Audit.AuditFeelingCoverage(options)
end

return Feeling
