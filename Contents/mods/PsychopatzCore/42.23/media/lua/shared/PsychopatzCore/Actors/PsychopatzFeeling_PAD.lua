-- Sparse RAM-only 3-axis PAD (Valence, Arousal, Dominance) affect engine.
-- Internal cohesive slice owned by PsychopatzCore.Feeling (0 save bytes, 0 OnTick).
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next(), zero goto).

local BondCurves = require "PsychopatzCore/Actors/PsychopatzFeeling_BondCurves"

local PAD = {}
PAD.VERSION = 1

local function clamp(v, lo, hi) local n = tonumber(v) or 0; return (n < lo and lo) or (n > hi and hi) or n end
local function round1(v) local n = tonumber(v) or 0; return (n >= 0) and (math.floor(n * 10 + 0.5) / 10) or (math.ceil(n * 10 - 0.5) / 10) end
local function normLower(v) return type(v) == "string" and (string.gsub(string.gsub(string.lower(v), "^%s+", ""), "%s+$", "")) or "" end
local function normUpper(v) return type(v) == "string" and (string.gsub(string.gsub(string.upper(v), "^%s+", ""), "%s+$", "")) or "" end

-- Deterministic resting baseline (V0, A0, D0) from 7-axis personality,
-- physical condition (PNC_Mood / needs / injury), and directed social standing.
function PAD.Baseline(axes, context)
    axes = type(axes) == "table" and axes or {}
    context = type(context) == "table" and context or {}
    local rel = type(context.relationship) == "table" and context.relationship or {}

    local soc = tonumber(axes.sociability) or 50
    local agg = tonumber(axes.aggression) or 50
    local bra = tonumber(axes.bravery) or 50
    local cmp = tonumber(axes.compassion) or 50
    local loy = tonumber(axes.loyalty) or 50

    local app = tonumber(context.approval ~= nil and context.approval or rel.approval) or 0
    local resp = tonumber(context.respect ~= nil and context.respect or rel.respect) or 0
    local fam = tonumber(context.effectiveFamiliarity or context.familiarity or rel.familiarity) or 0
    local relState = normLower(context.relationshipState or rel.state or "")
    local bondClass = normLower(context.bondClass or (type(rel.bond) == "table" and rel.bond.class) or "")

    local v0 = ((soc - 50) * 0.20) + ((cmp - 50) * 0.10) - ((agg - 50) * 0.18) + (app * 0.55) + (resp * 0.15)
    if relState == "enemy" or bondClass == "enmity" then v0 = v0 - 25 end
    if bondClass == "lover" and app >= 20 then v0 = v0 + 12
    elseif bondClass == "family" and app >= 0 then v0 = v0 + 8 end
    if fam < 15 and (soc <= 38 or agg >= 65) then v0 = v0 - 8 end

    local a0 = 18 + math.max(0, (agg - 50) * 0.25) + math.max(0, (soc - 50) * 0.12)
    local d0 = ((bra - 50) * 0.45) + ((agg - 50) * 0.25) + ((loy - 50) * 0.10)

    local stress = tonumber(context.stress) or 0
    local pain = tonumber(context.pain) or 0
    local unhappiness = tonumber(context.unhappiness) or 0
    local boredom = tonumber(context.boredom) or 0
    if stress > 1 then stress = stress / 100 end
    if pain > 1 then pain = pain / 100 end
    if unhappiness > 1 then unhappiness = unhappiness / 100 end
    if boredom > 1 then boredom = boredom / 100 end

    if context.panicked == true or context.threatened == true then
        v0, a0, d0 = v0 - 30, a0 + 48, d0 + ((bra >= 72) and 15 or -35)
    end
    if context.grieving == true then v0, a0, d0 = v0 - 32, a0 - 4, d0 - 15 end
    if context.injured == true or context.speakerInjured == true or pain >= 0.45 then
        v0, a0, d0 = v0 - (14 + pain * 18), a0 + 16, d0 - ((bra <= 45) and 18 or 6)
    end
    if stress >= 0.35 then v0, a0 = v0 - (stress * 18), a0 + (stress * 26) end
    if unhappiness >= 0.35 then v0 = v0 - (unhappiness * 24) end
    if boredom >= 0.50 then v0, a0 = v0 - (boredom * 8), a0 - 6 end
    if context.tired == true then v0, a0 = v0 - 8, a0 - 10 end
    if context.hungry == true or context.thirsty == true then v0, a0 = v0 - 10, a0 + 6 end

    return { v = round1(clamp(v0, -100, 100)), a = round1(clamp(a0, 0, 100)), d = round1(clamp(d0, -100, 100)) }
end

-- Lazy WorldAgeHours decay toward (V0, A0, D0) modulated by forgiveness.
-- High forgiveness cools fast (~2-3h); low forgiveness holds a grudge (18-30h).
function PAD.Decay(entry, baseline, axes, nowHours, context)
    if type(entry) ~= "table" then
        return { v = baseline.v, a = baseline.a, d = baseline.d }, true
    end
    local updatedAt = tonumber(entry.updatedAt) or 0
    local elapsed = math.max(0, (tonumber(nowHours) or updatedAt) - updatedAt)
    if elapsed <= 0 then
        return { v = entry.v, a = entry.a, d = entry.d }, false
    end

    local forg = clamp(tonumber(axes and axes.forgiveness) or 50, 0, 100)
    local grudgeRatio = (100 - forg) / 100
    local bondMult = type(context) == "table" and BondCurves.DecayMultiplier(context, context.relationship, context.bond, context.actor) or 1.0
    local halfLifeV = ((tonumber(entry.v) or 0) < (tonumber(baseline.v) or 0))
        and ((2.0 + (grudgeRatio * grudgeRatio * 26.0)) * bondMult)
        or (3.5 + ((forg / 100) * 2.5))
    local fV = 0.5 ^ (elapsed / halfLifeV)
    local fA = 0.5 ^ (elapsed / (1.5 + (grudgeRatio * 4.5)))
    local fD = 0.5 ^ (elapsed / (2.5 + (grudgeRatio * 6.0)))

    local v = round1(clamp(baseline.v + ((entry.v - baseline.v) * fV), -100, 100))
    local a = round1(clamp(baseline.a + ((entry.a - baseline.a) * fA), 0, 100))
    local d = round1(clamp(baseline.d + ((entry.d - baseline.d) * fD), -100, 100))
    local nearBase = (math.abs(v - baseline.v) < 1.5) and (math.abs(a - baseline.a) < 1.5)
        and (math.abs(d - baseline.d) < 1.5) and (elapsed >= 0.5)
    return { v = v, a = a, d = d }, nearBase
end

-- Computes personality-modulated (dV, dA, dD, hintFeeling, reason) for a social act.
local function computeRawActImpulse(actID, axes, rel, opts)
    opts = type(opts) == "table" and opts or {}
    axes = type(axes) == "table" and axes or {}
    rel = type(rel) == "table" and rel or {}

    local id = normUpper(actID)
    local agg = tonumber(axes.aggression) or 50
    local bra = tonumber(axes.bravery) or 50
    local cmp = tonumber(axes.compassion) or 50
    local frg = tonumber(axes.forgiveness) or 50
    local soc = tonumber(axes.sociability) or 50
    local app = tonumber(rel.approval) or tonumber(opts.approval) or 0
    local sev = normLower(opts.insultSeverity or opts.severity or "")
    local kind = normLower(opts.insultKind or opts.offenseKind or "")
    local strikes = math.max(1, tonumber(opts.offenseCount) or tonumber(opts.hostilityCount) or 1)

    if kind == "vile_harassment" or id == "VILE_HARASSMENT" then
        local negScale = (frg <= 35) and 1.25 or ((frg >= 70) and 0.90 or 1.0)
        local dD = (bra <= 35 and agg < 50) and -20 or 15
        local hint = (agg >= 68 and strikes >= 2) and "angry" or "disgust"
        return -45 * negScale * (strikes >= 2 and 1.15 or 1.0), 35, dD, hint, "pad:vile_harassment"
    end
    if id == "HATE_SPEECH" or kind == "hate_speech" then
        return -50, 38, (bra <= 35 and agg < 50) and -18 or 18, "disgust", "pad:hate_speech"
    end
    if id == "INSULT" or id == "HOSTILE_REMARK" or id == "MOCK" then
        local baseV = (sev == "severe") and -36 or ((sev == "mild") and -14 or -24)
        local baseA = (sev == "severe") and 28 or ((sev == "mild") and 12 or 20)
        local mult = ((strikes >= 2) and 1.25 or 1.0) * ((frg <= 35) and 1.25 or ((frg >= 70) and 0.72 or 1.0))
        local dD = (bra <= 35 and agg < 50) and -22 or ((agg >= 60 or bra >= 60) and 16 or 6)
        return baseV * mult, baseA * ((strikes >= 2) and 1.25 or 1.0), dD, nil, "pad:" .. string.lower(id)
    end
    if id == "THREATEN" then
        local dD = (bra >= 62 or agg >= 65) and 20 or -35
        return -35, 40, dD, (dD < 0 and "afraid" or "angry"), "pad:threaten"
    end
    if id == "DEESCALATE" then
        return tonumber(opts.deescalateDV) or 0, tonumber(opts.deescalateDA) or -25, -4, nil, "pad:deescalate"
    end
    if id == "APOLOGIZE" then
        local out = normLower(opts.apologyOutcome or "")
        if out == "apology_spam" then return -2, 6, 2, "annoyed", "pad:apology_spam" end
        if out == "unforgivable" or out == "no_grievance" then return 0, 0, 0, nil, "pad:apology_" .. out end
        if out == "generic_mismatch" or opts.apologyAccepted == false then return 2, -2, 0, "suspicious", "pad:apology_insufficient" end
        if out == "needs_gift_or_deed" then
            local gradV = (opts.specificMatch == true) and (14 + (frg / 100) * 8) or 8
            local gradA = (opts.specificMatch == true) and -14 or -8
            return gradV, gradA, -2, (opts.specificMatch == true) and nil or "suspicious", "pad:apology_gradual"
        end
        local recV = 18 + (frg / 100) * 12 + (out == "matched_specific" and 6 or 0)
        return recV, -20, -4, nil, "pad:apology_accepted"
    end
    if id == "MEDICAL_AID" or id == "SAVED" then
        local baseV = (id == "SAVED") and 42 or 30
        return baseV * (0.85 + (cmp / 100) * 0.45), 10, 6, "grateful", "pad:" .. string.lower(id)
    end
    if id == "GIFT" then
        if opts.spoiled == true or opts.repulsive == true or opts.giftDisposition == "rejected" then
            return -28, 18, 8, "disgust", "pad:gift_repulsive"
        end
        if opts.isPeaceOffering == true then return 22, -16, -2, "grateful", "pad:gift_peace_offering" end
        return (opts.highValue == true) and 26 or 18, 8, 4, (app <= -40 and "suspicious" or "grateful"), "pad:gift"
    end
    if id == "COMPLIMENT" then
        if app <= -20 then return -4, 6, 4, "suspicious", "pad:compliment_distrust" end
        return 12 + (soc / 100) * 6, 6, 4, nil, "pad:compliment"
    end
    if id == "THANK" then return 8 + (cmp / 100) * 6, 4, 4, nil, "pad:thank" end
    if id == "COMFORT" then
        if app <= -30 then return -6, 8, 4, "annoyed", "pad:comfort_rejected" end
        return 16 + (cmp / 100) * 8, -10, 2, "grateful", "pad:comfort"
    end
    if id == "FLIRT" then
        if app <= -15 or agg >= 68 then return -12, 12, 6, "annoyed", "pad:flirt_rebuffed" end
        return 12 + (soc / 100) * 8, 12, 4, "flirty", "pad:flirt"
    end
    if id == "JOKE" then
        if app <= -25 or opts.fedUp == true then return -10, 8, 4, "annoyed", "pad:joke_bad_timing" end
        return 10 + (soc / 100) * 6, 8, 2, "happy", "pad:joke"
    end
    if id == "EXPRESS_LOVE" or id == "MISS_YOU" then
        if app <= -20 or opts.isEstranged == true then return -14, 10, 4, "annoyed", "pad:affection_rejected" end
        return (id == "EXPRESS_LOVE") and 22 or 16, 10, 4, nil, "pad:" .. string.lower(id)
    end
    if id == "TRADE_SPOILED" or id == "DISGUST" then return -25, 16, 6, "disgust", "pad:disgust" end
    if id == "TRADE_SUCCESS" then return 12, 4, 6, nil, "pad:trade_success" end
    if id == "TRADE_REFUSED" then return -12, 10, 4, "annoyed", "pad:trade_refused" end
    if id == "GUILT" or id == "CAUGHT_LYING" then return -20, 14, -18, "guilty", "pad:guilt" end
    if id == "GRIEF" or id == "LOSS" then return -38, 10, -20, "sad", "pad:grief" end
    if id == "WORLD_DANGER" or id == "AMBUSH" then
        local dD = (bra >= 70) and 14 or -30
        return -24, 38, dD, (bra >= 70 and "angry" or "afraid"), "pad:danger"
    end
    return 0, 0, 0, nil, nil
end

function PAD.ComputeActImpulse(actID, axes, rel, opts)
    local dV, dA, dD, hint, reason = computeRawActImpulse(actID, axes, rel, opts)
    if dV == 0 and dA == 0 and dD == 0 and not hint then return dV, dA, dD, hint, reason end
    local id = normUpper(actID)
    local mdV, mdA, mdD, mHint = BondCurves.ModulateImpulse(id, dV, dA, dD, hint, rel, opts)
    return mdV, mdA, mdD, mHint, reason
end

-- Deterministic projection of (V, A, D) + optional hint/gist into the 12 canonical feelings.
function PAD.Project(pad, axes, context, hintFeeling, gist)
    pad = type(pad) == "table" and pad or { v = 0, a = 18, d = 0 }
    axes = type(axes) == "table" and axes or {}
    context = type(context) == "table" and context or {}

    local v, a, d = tonumber(pad.v) or 0, tonumber(pad.a) or 18, tonumber(pad.d) or 0
    local bra, agg, cmp = tonumber(axes.bravery) or 50, tonumber(axes.aggression) or 50, tonumber(axes.compassion) or 50
    local offense = type(gist) == "table" and gist.unresolvedOffense or nil

    local feeling, intensity, secondary = "calm", "mild", nil
    if v <= -14 then
        if hintFeeling == "guilty" then
            feeling, secondary = "guilty", "afraid"
        elseif hintFeeling == "disgust" or offense == "vile_harassment" or offense == "hate_speech" then
            feeling = (agg >= 72 and v <= -65 and a >= 65) and "angry" or "disgust"
            secondary = (feeling == "disgust") and "angry" or "disgust"
        elseif d <= -15 and (bra <= 45 or hintFeeling == "afraid" or a >= 50) then
            feeling = (a >= 42 or hintFeeling == "afraid") and "afraid" or "sad"
            secondary = (feeling == "afraid") and "sad" or "afraid"
        elseif hintFeeling == "sad" or (a <= 28 and v <= -25 and agg < 55) then
            feeling, secondary = "sad", (cmp >= 60) and "calm" or "afraid"
        elseif a >= 46 or v <= -42 or agg >= 62 then
            feeling, secondary = "angry", "suspicious"
        elseif hintFeeling == "suspicious" or (d < 5 and v > -32) then
            feeling, secondary = "suspicious", "annoyed"
        else
            feeling, secondary = "annoyed", (v <= -28) and "angry" or "suspicious"
        end
        local mag = math.abs(v)
        intensity = (mag >= 52 or (mag >= 38 and a >= 55)) and "strong" or ((mag >= 24 or a >= 36) and "moderate" or "mild")
    elseif v >= 16 then
        if hintFeeling == "grateful" then feeling, secondary = "grateful", "happy"
        elseif hintFeeling == "flirty" then feeling, secondary = "flirty", "happy"
        elseif hintFeeling == "proud" or (d >= 22 and a >= 25) then feeling, secondary = "proud", "happy"
        else feeling, secondary = "happy", (cmp >= 60) and "grateful" or nil end
        intensity = (v >= 52) and "strong" or ((v >= 28) and "moderate" or "mild")
    elseif hintFeeling == "suspicious" or (a >= 35 and v <= -5) then
        feeling, intensity = "suspicious", "mild"
    end

    if secondary == feeling then secondary = nil end
    return {
        feeling = feeling,
        feelingIntensity = intensity,
        secondaryFeeling = secondary,
        legacyMood = PAD.ResolveLegacyMood(pad, feeling, {
            feelingIntensity = intensity,
            gist = gist,
            approval = context.approval,
            tired = context.tired,
            mood = context.mood,
        }),
    }
end

-- Read-only legacy mood projection strictly derived from canonical feeling + intensity.
function PAD.ResolveLegacyMood(pad, feeling, context)
    pad = type(pad) == "table" and pad or { v = 0, a = 18, d = 0 }
    context = type(context) == "table" and context or {}
    local f, v = normLower(feeling or "calm"), tonumber(pad.v) or 0
    local inten = normLower(context.feelingIntensity or context.intensity or "")
    if inten == "" then inten = (math.abs(v) >= 52) and "strong" or ((math.abs(v) >= 24) and "moderate" or "mild") end
    local proj = PsychopatzCore and PsychopatzCore.Feeling and PsychopatzCore.Feeling.ProjectLegacyMood or nil
    if type(proj) == "function" then
        return proj(f, inten, {
            padV = v, gist = context.gist, tired = context.tired == true, mood = context.mood,
            approval = context.approval or (type(context.relationship) == "table" and context.relationship.approval),
        })
    end
    if (f == "angry" or f == "disgust") and inten == "strong" then return "fed_up" end
    if f == "angry" or f == "disgust" or f == "annoyed" then return "annoyed" end
    return (f == "happy" or f == "grateful") and "cheerful" or (context.tired == true and "tired" or "calm")
end

-- Flat stride-5 SoA sparse PAD store (50 active entries <= 256 array slots = 4 KB in Lua 5.1).
local PAD_STRIDE = 5

function PAD.NewStore() return { slot = {}, data = {}, free = {}, order = {}, nextSlot = 0 } end

function PAD.FreeKey(st, key)
    local slot = st.slot[key]
    if not slot then return end
    st.slot[key] = nil
    local b = (slot - 1) * PAD_STRIDE
    for i = 1, PAD_STRIDE do st.data[b + i] = nil end
    st.free[#st.free + 1] = slot
end

function PAD.WriteKey(st, key, v, a, d, updatedAt, hint, maxEntries)
    local slot = st.slot[key]
    if not slot then
        local nFree = #st.free
        if nFree > 0 then
            slot = st.free[nFree]
            st.free[nFree] = nil
        else
            st.nextSlot = st.nextSlot + 1
            slot = st.nextSlot
        end
        st.slot[key] = slot
    end
    local b = (slot - 1) * PAD_STRIDE
    local data = st.data
    data[b + 1], data[b + 2], data[b + 3], data[b + 4], data[b + 5] = v, a, d, updatedAt, hint
    local order = st.order
    for i = 1, #order do
        if order[i] == key then table.remove(order, i); break end
    end
    order[#order + 1] = key
    while #order > (maxEntries or 128) do
        local evict = table.remove(order, 1)
        if evict then PAD.FreeKey(st, evict) end
    end
end

function PAD.ReadKey(st, key)
    local slot = st.slot[key]
    if not slot then return nil end
    local b = (slot - 1) * PAD_STRIDE
    local data = st.data
    return { v = data[b + 1], a = data[b + 2], d = data[b + 3], updatedAt = data[b + 4], hintFeeling = data[b + 5] }
end

function PAD.PurgePrefix(st, prefix)
    local order = st.order
    for i = #order, 1, -1 do
        local k = order[i]
        if string.sub(k, 1, #prefix) == prefix then
            PAD.FreeKey(st, k)
            table.remove(order, i)
        end
    end
end

return PAD
