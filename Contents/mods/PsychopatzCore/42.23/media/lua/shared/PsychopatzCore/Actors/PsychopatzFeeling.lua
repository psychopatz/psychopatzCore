-- Canonical 12-Feeling Core Emotional Primitive + Sparse RAM-only 3-Axis PAD (0 Save Bytes).
-- Single source of truth across PsychopatzCore, ProjectHoomans, and DynamicTrading.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next(), zero goto, zero OnTick).

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Feeling = PsychopatzCore.Feeling or {}

local Feeling = PsychopatzCore.Feeling
if type(rawget(PsychopatzCore, "Actors")) == "table" then
    PsychopatzCore.Actors.Feeling = Feeling
end

local Personality = require "PsychopatzCore/Actors/PsychopatzActorPersonality"
local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
local PAD = require "PsychopatzCore/Actors/PsychopatzFeeling_PAD"
local Stimuli = require "PsychopatzCore/Actors/PsychopatzFeeling_Stimuli"
local Layers = require "PsychopatzCore/Actors/PsychopatzFeeling_Layers"
local Coherent = require "PsychopatzCore/Actors/PsychopatzFeeling_Coherent"
Coherent.Attach(Feeling, PAD, Personality)

Feeling.VERSION = 2
Feeling.MAX_STIMULUS_ENTRIES = 128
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
    happy = "positive", grateful = "positive", flirty = "positive", proud = "positive",
    sad = "vulnerable", afraid = "vulnerable", guilty = "vulnerable",
    annoyed = "aversive", angry = "aversive", disgust = "aversive", suspicious = "aversive",
    calm = "baseline",
}
Feeling.FAMILY_TO_VALENCE = {
    positive = "positive", vulnerable = "negative", aversive = "negative", baseline = "neutral",
}
Feeling.INTENSITY_RANK = { mild = 1, moderate = 2, strong = 3 }
Feeling.RANK_TO_INTENSITY = { [1] = "mild", [2] = "moderate", [3] = "strong" }

Dialogue.RegisterConditionField("feeling")
Dialogue.RegisterConditionField("feelingFamily")
Dialogue.RegisterConditionField("feelingIntensity")
Dialogue.RegisterConditionField("secondaryFeeling")
Dialogue.RegisterConditionField("notFeeling")
Dialogue.RegisterConditionField("notFeelingFamily")

Feeling._stimuli = Feeling._stimuli or {}
Feeling._stimulusOrder = Feeling._stimulusOrder or {}
Feeling._padStore = Feeling._padStore or PAD.NewStore()
Feeling._padOrder = Feeling._padStore.order
Feeling._customRules = Feeling._customRules or {}

local function normLower(v)
    if type(v) ~= "string" then return "" end
    return (string.gsub(string.gsub(string.lower(v), "^%s+", ""), "%s+$", ""))
end
local function normUpper(v)
    if type(v) ~= "string" then return "" end
    return (string.gsub(string.gsub(string.upper(v), "^%s+", ""), "%s+$", ""))
end
local function getWorldAgeHours(explicitHours)
    if tonumber(explicitHours) ~= nil then return tonumber(explicitHours) end
    local signals = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if signals and type(signals.GetWorldAgeHours) == "function" then return tonumber(signals.GetWorldAgeHours()) or 0 end
    local gt = getGameTime and getGameTime() or nil
    return (gt and type(gt.getWorldAgeHours) == "function") and (tonumber(gt:getWorldAgeHours()) or 0) or 0
end
local function actorKeyOf(actor, fallbackID)
    if type(actor) == "string" and actor ~= "" then return actor end
    if type(actor) == "table" then
        local id = actor.actorID or actor.actorId or actor.id or actor.npcID or actor.traderID
            or (type(actor.identity) == "table" and (actor.identity.actorID or actor.identity.actorId or actor.identity.id))
            or fallbackID
        if id ~= nil and tostring(id) ~= "" then return tostring(id) end
    end
    return (fallbackID ~= nil and tostring(fallbackID) ~= "") and tostring(fallbackID) or ""
end
local function stimKey(actorKey, targetKey) return tostring(actorKey or "") .. "::" .. tostring(targetKey or "*") end

function Feeling.IsValid(name) return Feeling.FEELING_TO_FAMILY[normLower(name)] ~= nil end
function Feeling.FamilyOf(name) return Feeling.FEELING_TO_FAMILY[normLower(name)] or "baseline" end
function Feeling.Normalize(name, fallback)
    local low = normLower(name)
    return Feeling.FEELING_TO_FAMILY[low] and low or (fallback or "calm")
end
function Feeling.NormalizeIntensity(intensity, fallback)
    local low = normLower(intensity)
    return Feeling.INTENSITY_RANK[low] and low or (fallback or "mild")
end
function Feeling.Reset()
    Feeling._stimuli, Feeling._stimulusOrder = {}, {}
    Feeling._padStore = PAD.NewStore()
    Feeling._padOrder = Feeling._padStore.order
end
function Feeling.CountActivePAD() return #Feeling._padStore.order end

function Feeling.ClearActor(actor, targetKey)
    local aKey = actorKeyOf(actor)
    if aKey == "" then return end
    if targetKey then
        local k = stimKey(aKey, targetKey)
        Feeling._stimuli[k] = nil
        PAD.FreeKey(Feeling._padStore, k)
        local order = Feeling._padStore.order
        for i = #order, 1, -1 do
            if order[i] == k then table.remove(order, i); break end
        end
        return
    end
    local prefix = aKey .. "::"
    Layers.PurgeByPrefix(Feeling._stimuli, Feeling._stimulusOrder, prefix)
    PAD.PurgePrefix(Feeling._padStore, prefix)
end

function Feeling.RegisterStimulusRule(actID, fn)
    local id = normUpper(actID)
    if id == "" or type(fn) ~= "function" then return false end
    Feeling._customRules[id] = fn
    return true
end

function Feeling.GetPAD(actor, targetKey, context, nowHours, preAxes)
    local aKey = actorKeyOf(actor, type(context) == "table" and (context.actorID or context.actorId) or nil)
    local axes = type(preAxes) == "table" and preAxes or nil
    if not axes then
        local prof = Personality.Resolve(actor, context)
        axes = prof and prof.axes or {}
    end
    local base = PAD.Baseline(axes, context)
    if aKey == "" or #Feeling._padStore.order == 0 then return base, false, nil end

    local key = stimKey(aKey, targetKey)
    local entry = PAD.ReadKey(Feeling._padStore, key)
    if not entry and targetKey and targetKey ~= "*" then
        key = stimKey(aKey, "*")
        entry = PAD.ReadKey(Feeling._padStore, key)
    end
    if not entry then return base, false, nil end

    local now = getWorldAgeHours(nowHours or (type(context) == "table" and context.worldAgeHours or nil))
    local cur, decayedToBase = PAD.Decay(entry, base, axes, now, context)
    if decayedToBase then
        PAD.FreeKey(Feeling._padStore, key)
        local order = Feeling._padStore.order
        for i = #order, 1, -1 do
            if order[i] == key then table.remove(order, i); break end
        end
        return base, false, nil
    end
    return cur, true, entry
end

function Feeling.PushImpulse(actor, targetKey, spec)
    if type(spec) ~= "table" then return nil end
    local aKey = actorKeyOf(actor, spec.actorID or spec.actorId)
    if aKey == "" then return nil end

    local prof = Personality.Resolve(actor, spec)
    local axes = prof and prof.axes or {}
    local rel = type(spec.relationship) == "table" and spec.relationship or {
        approval = spec.approval, respect = spec.respect, familiarity = spec.familiarity, state = spec.state,
    }
    local now = getWorldAgeHours(spec.worldAgeHours)
    local base = PAD.Baseline(axes, spec)
    local key = stimKey(aKey, targetKey)
    local existing = PAD.ReadKey(Feeling._padStore, key)
    local cur = existing and select(1, PAD.Decay(existing, base, axes, now, spec)) or { v = base.v, a = base.a, d = base.d }

    local actID = normUpper(spec.actID or spec.stimulus or "")
    local dV, dA, dD, hint, reason = tonumber(spec.dV), tonumber(spec.dA), tonumber(spec.dD), spec.hintFeeling, spec.reason
    if dV == nil and dA == nil and dD == nil and actID ~= "" then
        dV, dA, dD, hint, reason = PAD.ComputeActImpulse(actID, axes, rel, spec)
    end
    dV, dA, dD = tonumber(dV) or 0, tonumber(dA) or 0, tonumber(dD) or 0
    if dV == 0 and dA == 0 and dD == 0 and not hint then return cur end

    local nextV = math.max(-100, math.min(100, math.floor((cur.v + dV) * 10 + 0.5) / 10))
    local nextA = math.max(0, math.min(100, math.floor((cur.a + dA) * 10 + 0.5) / 10))
    local nextD = math.max(-100, math.min(100, math.floor((cur.d + dD) * 10 + 0.5) / 10))
    local nextHint = hint or (existing and nextV <= -20 and existing.hintFeeling) or nil
    local nextAct = actID ~= "" and actID or nil
    local nextReason = reason or ("pad:" .. string.lower(actID ~= "" and actID or "impulse"))
    PAD.WriteKey(Feeling._padStore, key, nextV, nextA, nextD, now, nextHint, Feeling.MAX_STIMULUS_ENTRIES)
    return { v = nextV, a = nextA, d = nextD, updatedAt = now, hintFeeling = nextHint, lastActID = nextAct, reason = nextReason }
end

function Feeling.ProjectPAD(pad, actor, context, hintFeeling, gist)
    local prof = Personality.Resolve(actor, context)
    return PAD.Project(pad, prof and prof.axes or {}, context, hintFeeling, gist)
end

function Feeling.ResolveLegacyMood(pad, feeling, context)
    local ctx = type(context) == "table" and context or {}
    local inten = ctx.feelingIntensity or ctx.intensity or (type(pad) == "table" and tonumber(pad.v) and math.abs(pad.v) >= 52 and "strong") or "mild"
    return Coherent.ProjectLegacyMood(feeling, inten, {
        padV = type(pad) == "table" and pad.v or ctx.padV,
        gist = ctx.gist,
        approval = ctx.approval or (type(ctx.relationship) == "table" and ctx.relationship.approval),
        tired = ctx.tired == true,
        mood = ctx.mood,
    })
end

function Feeling.RecordStimulus(actor, targetKey, spec)
    if type(spec) ~= "table" then return nil end
    local aKey = actorKeyOf(actor, spec.actorID or spec.actorId)
    if aKey == "" then return nil end

    local prof = Personality.Resolve(actor, spec)
    local axes = prof and prof.axes or {}
    local rel = type(spec.relationship) == "table" and spec.relationship or {
        approval = spec.approval, respect = spec.respect, familiarity = spec.familiarity, state = spec.state,
    }
    local fName = spec.feeling and Feeling.Normalize(spec.feeling, nil) or nil
    local inten, sec, reason = spec.feelingIntensity or spec.intensity, spec.secondaryFeeling and Feeling.Normalize(spec.secondaryFeeling, nil) or nil, spec.reason
    local actID = normUpper(spec.actID or spec.stimulus or "")

    if not fName and actID ~= "" then
        local custom = Feeling._customRules[actID]
        if type(custom) == "function" then fName, inten, sec, reason = custom(axes, rel, spec)
        else fName, inten, sec, reason = Stimuli.Evaluate(actID, axes, rel, spec) end
    end
    local padEntry = Feeling.PushImpulse(actor, targetKey, spec)
    if not fName or not Feeling.IsValid(fName) then return padEntry end

    local now = getWorldAgeHours(spec.worldAgeHours)
    local ttl = math.max(0.05, tonumber(spec.ttlHours) or Feeling.DEFAULT_TTL_HOURS)
    local entry = {
        feeling = Feeling.Normalize(fName),
        intensity = Feeling.NormalizeIntensity(inten, "moderate"),
        secondary = (sec and Feeling.IsValid(sec) and sec ~= fName) and sec or nil,
        reason = tostring(reason or ("stimulus:" .. string.lower(actID ~= "" and actID or fName))),
        recordedAt = now, ttlHours = ttl, actID = actID ~= "" and actID or nil,
    }
    local key = stimKey(aKey, targetKey)
    Feeling._stimuli[key] = entry
    Layers.TouchOrder(Feeling._stimuli, Feeling._stimulusOrder, key, Feeling.MAX_STIMULUS_ENTRIES)
    return entry
end

function Feeling.Resolve(actor, context, opts)
    context = type(context) == "table" and context or {}
    opts = type(opts) == "table" and opts or {}

    local reasons = {}
    local prof = Personality.Resolve(actor, context)
    local axes = prof and prof.axes or {}
    local gist = type(opts.gist) == "table" and opts.gist or (type(context.gist) == "table" and context.gist or nil)
    local now = getWorldAgeHours(opts.worldAgeHours or context.worldAgeHours)
    local aKey = actorKeyOf(actor, context.actorID or context.actorId or opts.actorID)
    local tKey = opts.targetKey or context.targetKey or "*"
    local curPAD, hasActivePAD, padEntry = Feeling.GetPAD(actor, tKey, context, now, axes)

    local feeling, intensity, secondary, source = nil, "mild", nil, "baseline"
    if opts.overrideFeeling and Feeling.IsValid(opts.overrideFeeling) then
        feeling = Feeling.Normalize(opts.overrideFeeling)
        intensity = Feeling.NormalizeIntensity(opts.overrideIntensity, "moderate")
        secondary = opts.overrideSecondary and Feeling.Normalize(opts.overrideSecondary, nil) or nil
        source = "override"
        reasons[#reasons + 1] = "override:" .. feeling
    elseif opts.ignoreStimulus ~= true then
        local stim = Layers.ReadActiveStimulus(Feeling, aKey, tKey, now)
        if stim then
            feeling, intensity, secondary, source = stim.feeling, stim.intensity, stim.secondary, "stimulus"
            reasons[#reasons + 1] = stim.reason
            if hasActivePAD and curPAD.v <= -55 and intensity ~= "strong" and stim.ageHours < 0.5 then
                intensity = "strong"
            end
        elseif hasActivePAD and (math.abs(curPAD.v) >= 16 or (gist and gist.unresolvedOffense ~= nil)) then
            local proj = PAD.Project(curPAD, axes, context, padEntry and padEntry.hintFeeling or nil, gist)
            feeling, intensity, secondary, source = proj.feeling, proj.feelingIntensity, proj.secondaryFeeling, "pad"
            reasons[#reasons + 1] = (padEntry and padEntry.reason) or "pad:active"
        end
    end

    if not feeling then
        feeling, intensity, secondary, source = Layers.ResolveFallback(axes, context, reasons)
    end
    if secondary == feeling then secondary = nil end
    local normInten = Feeling.NormalizeIntensity(intensity, "mild")
    local coherent = Feeling.ProjectCoherentState(curPAD, gist, context.relationship, context.bond, actor, {
        feeling = feeling, feelingIntensity = normInten,
        approval = context.approval, respect = context.respect,
        familiarity = context.effectiveFamiliarity or context.familiarity,
        trust = context.trust, hostilityCount = context.hostilityCount,
        relationshipState = context.relationshipState, relationshipTier = context.relationshipTier or context.relTier,
        bondClass = context.bondClass, isEstranged = context.isEstranged,
        role = context.role or context.roleID, archetype = context.archetype,
        isTrader = context.isTrader, hostile = context.hostile, truce = context.truce or context.ceasefireActive,
        socialStyle = context.socialStyle or (prof and prof.socialStyle),
        tired = context.tired, mood = context.mood,
    })
    return {
        feeling = coherent.feeling, feelingFamily = coherent.feelingFamily,
        feelingIntensity = coherent.feelingIntensity,
        secondaryFeeling = secondary, source = source, reasons = reasons,
        valence = Feeling.FAMILY_TO_VALENCE[coherent.feelingFamily] or "neutral",
        pad = { v = curPAD.v, a = curPAD.a, d = curPAD.d },
        legacyMood = coherent.legacyMood,
        stance = coherent.stance, route = coherent.route,
        isCutoff = coherent.isCutoff, canSmallTalk = coherent.canSmallTalk,
        voiceRegister = prof and prof.voiceRegister or nil,
        socialStyle = prof and prof.socialStyle or nil,
    }
end

function Feeling.ApplyToDialogueContext(ctx, resolved)
    if type(ctx) ~= "table" or type(resolved) ~= "table" then return ctx end
    ctx.feeling, ctx.feelingFamily, ctx.feelingIntensity = resolved.feeling, resolved.feelingFamily, resolved.feelingIntensity
    if resolved.secondaryFeeling then ctx.secondaryFeeling = resolved.secondaryFeeling end
    if type(resolved.pad) == "table" then
        ctx.pad, ctx.padV, ctx.padA, ctx.padD = resolved.pad, resolved.pad.v, resolved.pad.a, resolved.pad.d
    end
    if resolved.legacyMood then
        ctx.legacyMood = resolved.legacyMood
        if ctx.mood == nil or ctx.mood == "" then ctx.mood = resolved.legacyMood end
    end
    if ctx.voiceRegister == nil and resolved.voiceRegister then ctx.voiceRegister = resolved.voiceRegister end
    if ctx.socialStyle == nil and resolved.socialStyle then ctx.socialStyle = resolved.socialStyle end
    return ctx
end

function Feeling.RecordDemeanorAxes(actor, axes, opts)
    local stimFeeling, stimIntensity, stimReason = Stimuli.FromDemeanorAxes(axes)
    if not stimFeeling then return nil end
    opts = type(opts) == "table" and opts or {}
    local actorID = opts.actorID or (type(actor) == "table"
        and (actor.coreActorID or actor.actorID or actor.actorId or actor.id)) or nil
    return Feeling.RecordStimulus(actor, opts.targetKey or "*", {
        actorID = actorID,
        feeling = stimFeeling,
        feelingIntensity = stimIntensity,
        reason = stimReason,
        worldAgeHours = opts.worldAgeHours,
        ttlHours = opts.ttlHours or 6.0,
    })
end

function Feeling.ResolveFromDemeanor(actor, demeanor, cond, opts)
    local actorRef = type(actor) == "table" and actor or { actorID = tostring(opts and opts.actorID or "npc") }
    return Feeling.Resolve(actorRef, Stimuli.ContextFromDemeanor(actorRef, demeanor, cond, opts))
end

function Feeling.ComposeWithOpener(poolID, ctx, tokens, seed, opts) return Layers.ComposeWithOpener(Dialogue, poolID, ctx, tokens, seed, opts) end
function Feeling.FormatTrace(resolved) return Layers.FormatTrace(resolved) end
function Feeling.AuditCoverage(options)
    local Audit = PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.DialogueQualityAudit
        or require "PsychopatzCore/ConvoEngine/DialogueQualityAudit"
    return Audit.AuditFeelingCoverage(options)
end
return Feeling
