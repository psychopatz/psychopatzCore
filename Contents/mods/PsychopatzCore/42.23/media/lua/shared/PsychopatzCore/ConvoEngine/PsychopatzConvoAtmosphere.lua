-- Knox Country World-Era Classifier & RAM-Only Session Patience Primitive.
-- Shared by PsychopatzCore, ProjectHoomans, and DynamicTrading (DT_STANDALONE + DT_EXPANDED).
--
-- Performance & Data-Footprint Contract:
--   * 0 bytes persisted to ModData / ModStorage (pure O(1) world-state derivation +
--     ephemeral RAM-only per-session patience struct freed on close).
--   * Zero OnTick polling; TickTurn runs strictly on player submit.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next(), zero circular requires).

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Atmosphere = PsychopatzCore.ConvoEngine.ConvoAtmosphere or {}
PsychopatzCore.ConvoEngine.ConvoAtmosphere = Atmosphere

Atmosphere.VERSION = 1
Atmosphere.VALID_ERAS = {
    early_outbreak = true,
    helicopter_week = true,
    grid_collapse = true,
    deep_winter = true,
    long_haul = true,
}

local function getPersonality()
    local p = PsychopatzCore and PsychopatzCore.ActorPersonality or nil
    if type(p) == "table" and type(p.Resolve) == "function" then return p end
    return nil
end

local function normLower(v)
    if type(v) ~= "string" then return "" end
    local s = string.lower(v)
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    return s
end

-- Classifies current Knox Country world era from existing world state (0 bytes saved).
-- Accepts `{ worldAgeHours, worldDay, power, water, snowing, cold, temperatureC, month }`.
function Atmosphere.ClassifyWorldEra(world)
    world = type(world) == "table" and world or {}
    local days = tonumber(world.worldDay)
    if days == nil then
        local hours = tonumber(world.worldAgeHours) or 0
        days = math.floor(hours / 24)
    end
    local snowing = world.snowing == true
    local cold = world.cold == true or (tonumber(world.temperatureC) ~= nil and tonumber(world.temperatureC) <= 2)
    local month = tonumber(world.month)
    local isWinterMonth = (month == 12 or month == 1 or month == 2)
    local gridDown = (world.power == false) or (world.water == false)

    if snowing or (cold and isWinterMonth) then
        return "deep_winter"
    end
    if days >= 45 then
        return "long_haul"
    end
    if gridDown then
        return "grid_collapse"
    end
    if days >= 5 and days <= 10 then
        return "helicopter_week"
    end
    if days < 5 then
        return "early_outbreak"
    end
    return "grid_collapse"
end

-- Creates an ephemeral RAM-only session patience tracker seeded by personality,
-- mood, physical condition, and weather (0 bytes persisted).
function Atmosphere.NewPatience(actor, context)
    context = type(context) == "table" and context or {}
    local persMod = getPersonality()
    local prof = persMod and persMod.Resolve(actor, { mood = context.mood }) or nil
    local axes = prof and prof.axes or {}
    local soc = tonumber(axes.sociability) or 50
    local agg = tonumber(axes.aggression) or 50
    local base = 8

    if soc >= 68 then base = base + 3
    elseif soc <= 35 then base = base - 2 end
    if agg >= 70 then base = base - 2 end

    local mood = normLower(tostring(context.mood or (type(actor) == "table" and actor.mood) or ""))
    if mood == "panicked" or mood == "fed_up" or mood == "hostile" then
        base = base - 4
    elseif mood == "annoyed" or mood == "stressed" then
        base = base - 2
    end
    if context.injured == true or (type(actor) == "table" and actor.injured == true) then
        base = base - 2
    end
    if context.tired == true then base = base - 1 end
    if context.raining == true or context.snowing == true then base = base - 1 end
    if context.indoors == true then base = base + 1 end

    local activity = normLower(tostring(context.activity or ""))
    if activity == "packing_up" or activity == "rolling_out" or activity == "alert" then
        base = base - 2
    elseif activity == "watch_standing" or activity == "traveling" then
        base = base - 1
    elseif activity == "sitting_rest" or activity == "warming_hands" then
        base = base + 1
    end
    local interrupted = normLower(tostring(context.interruptedActivity or ""))
    if interrupted == "eating" or interrupted == "drinking" or interrupted == "reading" or interrupted == "smoking" then
        base = base - 1
    end

    local maxP = math.max(3, math.min(14, base))
    return {
        current = maxP,
        max = maxP,
        turns = 0,
        wrapCueIssued = false,
    }
end

function Atmosphere.PatienceLevel(patience)
    if type(patience) ~= "table" then return "high" end
    local cur = tonumber(patience.current) or 0
    if cur <= 0 then return "exhausted" end
    if cur <= 2 then return "low" end
    return "high"
end

-- Advances session patience on a player turn submit (0 OnTick).
-- Returns `{ level, current, wrapCue }` where `wrapCue` is a grounded 1993
-- Knox Country wrap-up line only when patience first enters low/exhausted.
function Atmosphere.TickTurn(patience, actor, context, options)
    if type(patience) ~= "table" then
        return { level = "high", current = 8, wrapCue = nil }
    end
    options = type(options) == "table" and options or {}
    context = type(context) == "table" and context or {}
    local cost = tonumber(options.cost) or (options.isRepeat == true and 2 or 1)
    patience.turns = (tonumber(patience.turns) or 0) + 1
    patience.current = math.max(0, (tonumber(patience.current) or 0) - cost)

    local level = Atmosphere.PatienceLevel(patience)
    local cue = nil
    if level ~= "high" and not patience.wrapCueIssued then
        patience.wrapCueIssued = true
        if context.injured == true then
            cue = "Look, I'm bleeding and tired - let's wrap this up quick."
        elseif context.raining == true then
            cue = "Look, I'm soaking wet out here - make the next one quick."
        elseif context.snowing == true or context.cold == true then
            cue = "Freezing my fingers off out here - let's keep it brief."
        elseif tostring(context.role or "") == "guard" then
            cue = "I'm still on watch here - say what you need so I can keep my eyes up."
        elseif tostring(context.voiceRegister or "") == "rough" then
            cue = "Enough small talk. Get to the point or move along."
        else
            cue = "Got plenty to take care of today - let's wrap this up soon."
        end
    end

    return {
        level = level,
        current = patience.current,
        wrapCue = cue,
    }
end

-- Derives physical/environmental strain spillover from existing state (0 bytes saved).
function Atmosphere.ResolvePhysicalStrain(actor, context)
    context = type(context) == "table" and context or {}
    actor = type(actor) == "table" and actor or {}
    local needs = type(actor.needs) == "table" and actor.needs or (type(context.needs) == "table" and context.needs or {})
    local mood = normLower(tostring(context.mood or actor.mood or ""))

    if mood == "panicked" then
        return { strain = "panicked", toneMod = "urgent", leadCue = "Keep your voice down - my nerves are completely shot right now." }
    end
    if context.freezing == true or (context.cold == true and context.indoors ~= true)
        or (tonumber(context.temperatureC) ~= nil and tonumber(context.temperatureC) <= 0 and context.indoors ~= true)
    then
        return { strain = "freezing", toneMod = "clipped", leadCue = "Make it quick - I'm freezing out here." }
    end
    if context.soaked == true or (context.raining == true and context.indoors ~= true) then
        return { strain = "soaked", toneMod = "clipped", leadCue = "Soaked to the bone out here - let's keep this short." }
    end
    if context.exhausted == true or context.tired == true or (tonumber(needs.fatigue) or 0) >= 0.75 then
        return { strain = "exhausted", toneMod = "clipped", leadCue = "Can barely keep my eyes open - what do you need?" }
    end
    if context.starving == true or (tonumber(needs.hunger) or 0) >= 0.75 then
        return { strain = "starving", toneMod = "clipped", leadCue = "Stomach's eating itself - hope you've got something good." }
    end
    return { strain = nil, toneMod = nil, leadCue = nil }
end

-- Detects infection/bite/fever tension from existing actor health state (0 bytes saved).
function Atmosphere.ResolveInfectionTension(actor, context)
    context = type(context) == "table" and context or {}
    actor = type(actor) == "table" and actor or {}
    local health = type(actor.health) == "table" and actor.health or {}
    local body = type(health.body) == "table" and health.body or {}
    local phys = type(health.physiology) == "table" and health.physiology or {}

    local bitten = context.bitten == true or health.bitten == true or body.hasBite == true
        or tostring(context.woundType or body.worstWoundType or "") == "bite"
    if bitten then
        return { kind = "secret_bite", severity = 3 }
    end
    local fever = context.feverish == true or health.feverish == true
        or tostring(phys.feverBand or "") == "feverish"
        or tostring(phys.feverBand or "") == "high_fever"
    if fever then
        return { kind = "fever_scare", severity = 2 }
    end
    local dirty = context.dirtyBandage == true or health.dirtyBandage == true or body.hasDirtyBandage == true
    if dirty then
        return { kind = "dirty_wound", severity = 1 }
    end
    return nil
end

local NON_SMALL_TALK_INTENTS = {
    COMMAND = true, REQUEST = true, ORDER = true,
    MEDICAL = true, HEAL = true, BANDAGE = true,
    TRADE = true, BUY = true, SELL = true, HAGGLE = true, BARTER = true, RENDEZVOUS = true,
    THREATEN = true, SURRENDER = true, COMBAT = true, ALERT = true, WARN = true,
    APOLOGIZE = true, FAREWELL = true, GOODBYE = true, HATE_SPEECH = true,
    INSULT = true, HOSTILE_REMARK = true,
}

local SMALL_TALK_INTENTS = {
    GREET = true, JOKE = true, FLIRT = true, COMPLIMENT = true,
    BRAG = true, SWEAR_VENT = true, COMPLAIN = true,
    SOCIAL_CHAT = true, SMALL_TALK = true,
}

local SMALL_TALK_SUBJECTS = {
    [""] = true, GENERIC = true, SOCIAL = true,
    WEATHER = true, WHATS_UP = true, GOSSIP = true,
    ABOUT_YOU = true, BACKSTORY = true, HOBBIES = true,
    SMALL_TALK = true, RUMOR = true, NEWS = true,
    MOOD = true, WORLD_STATE = true,
}

-- Returns true only for routine small talk that may be politely declined when
-- patience is exhausted. Commands, medical aid, active trade, threats,
-- apologies, and farewells ALWAYS return false so gameplay is never blocked.
function Atmosphere.IsSmallTalkIntent(ir)
    if type(ir) ~= "table" then return false end
    if ir.action ~= nil and tostring(ir.action) ~= "" then return false end
    local intent = string.upper(tostring(ir.intent or ir.speechAct or ""))
    if intent == "" or NON_SMALL_TALK_INTENTS[intent] then return false end
    if SMALL_TALK_INTENTS[intent] then return true end
    if intent == "QUESTION" then
        local subj = string.upper(tostring(ir.subject or ""))
        return SMALL_TALK_SUBJECTS[subj] == true
    end
    return false
end

function Atmosphere.ApplyToDialogueContext(ctx, worldState, patience, actor)
    if type(ctx) ~= "table" then return nil end
    local era = Atmosphere.ClassifyWorldEra(worldState or ctx)
    if ctx.worldEra == nil or ctx.worldEra == "" then
        ctx.worldEra = era
    end
    if type(patience) == "table" then
        ctx.patienceLevel = Atmosphere.PatienceLevel(patience)
    elseif ctx.patienceLevel == nil then
        ctx.patienceLevel = "high"
    end
    local strainInfo = Atmosphere.ResolvePhysicalStrain(actor, ctx)
    if strainInfo and strainInfo.strain and ctx.physicalStrain == nil then
        ctx.physicalStrain = strainInfo.strain
    end
    local infInfo = Atmosphere.ResolveInfectionTension(actor, ctx)
    if infInfo and infInfo.kind and ctx.infectionTension == nil then
        ctx.infectionTension = infInfo.kind
    end
    if type(ctx.lifecycle) == "table" then
        if ctx.activity == nil and type(ctx.lifecycle.activity) == "string" then
            ctx.activity = ctx.lifecycle.activity
        end
        if ctx.interruptedActivity == nil and type(ctx.lifecycle.interruptedActivity) == "string" then
            ctx.interruptedActivity = ctx.lifecycle.interruptedActivity
        end
    end
    return era
end

return Atmosphere
