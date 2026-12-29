-- Dialogue_Match: predicate matching, token rendering, stance/env helpers, context normalization.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Disclosure = PsychopatzCore.Actors and PsychopatzCore.Actors.DisclosureTraits
    or require "PsychopatzCore/Actors/PsychopatzDisclosureTraits"
local Dialogue = PsychopatzCore.ConvoEngine.Dialogue
local Internal = Dialogue.Internal
local trim = Internal.Trim
local canonicalRole = Internal.CanonicalRole

local function matchValue(actual, expected)
    if type(expected) == "table" then
        if expected.min ~= nil or expected.max ~= nil then
            local n = tonumber(actual)
            if n == nil then return false end
            if expected.min ~= nil and n < expected.min then return false end
            if expected.max ~= nil and n > expected.max then return false end
            return true
        end
        for i = 1, #expected do
            if matchValue(actual, expected[i]) then return true end
        end
        return false
    end
    if type(expected) == "boolean" then
        if actual == nil then return false end
        return actual == expected
    end
    if type(expected) == "number" then
        return tonumber(actual) == expected
    end
    if actual == nil then return false end
    return string.lower(tostring(actual)) == string.lower(tostring(expected))
end

local function matchesRangeOrEq(actual, expected)
    return matchValue(actual, expected)
end

function Internal.CheckWhen(variant, ctx, tokens, traitSet, playerTraitSet, knowsSet)
    local when = variant.when
    if not when then return true, nil end

    local traitsList = variant.lowerTraits or when.traits
    if type(traitsList) == "table" then
        for i = 1, #traitsList do
            local tid = string.lower(tostring(traitsList[i]))
            if tid == "forthcoming" then
                if not ctx.isForthcoming and not traitSet[tid] then return false, "trait:" .. tid end
            elseif tid == "guarded" or tid == "withdrawn" then
                if not ctx.isGuarded and not traitSet[tid] then return false, "trait:" .. tid end
            elseif not traitSet[tid] then
                return false, "trait:" .. tid
            end
        end
    end
    local notTraitsList = variant.lowerNotTraits or when.notTraits
    if type(notTraitsList) == "table" then
        for i = 1, #notTraitsList do
            local tid = string.lower(tostring(notTraitsList[i]))
            if tid == "forthcoming" and ctx.isForthcoming then return false, "notTrait:" .. tid end
            if (tid == "guarded" or tid == "withdrawn") and ctx.isGuarded then return false, "notTrait:" .. tid end
            if traitSet[tid] then return false, "notTrait:" .. tid end
        end
    end
    local playerTraitsList = variant.lowerPlayerTraits or when.playerTraits
    if type(playerTraitsList) == "table" then
        for i = 1, #playerTraitsList do
            local ptid = string.lower(tostring(playerTraitsList[i]))
            if not playerTraitSet[ptid] then
                return false, "playerTrait:" .. ptid
            end
        end
    end
    if type(when.knows) == "table" then
        for i = 1, #when.knows do
            if not knowsSet[string.lower(tostring(when.knows[i]))] then
                return false, "missing_fact:" .. tostring(when.knows[i])
            end
        end
    end
    if type(when.missing) == "table" then
        for i = 1, #when.missing do
            if knowsSet[string.lower(tostring(when.missing[i]))] then
                return false, "already_known:" .. tostring(when.missing[i])
            end
        end
    end
    if type(when.requiresTokens) == "table" then
        for i = 1, #when.requiresTokens do
            local tk = when.requiresTokens[i]
            local tv = tokens and tokens[tk]
            if tv == nil or trim(tv) == "" then return false, "token:" .. tk end
        end
    end
    if type(when.env) == "table" then
        for ek, ev in pairs(when.env) do
            if not matchValue(ctx[ek], ev) then return false, "env." .. ek end
        end
    end

    for k, expected in pairs(when) do
        if k == "role" or k == "roleID" or k == "actorRole" then
            local actualRole = canonicalRole(ctx.roleID or ctx.actorRole or ctx.role)
            if type(expected) == "table" then
                local matched = false
                for i = 1, #expected do
                    if actualRole == canonicalRole(expected[i]) then matched = true; break end
                end
                if not matched then return false, "role" end
            elseif actualRole ~= canonicalRole(expected) then
                return false, "role"
            end
        elseif k == "channel" or k == "channelMedium" then
            local actualCh = ctx.channelMedium or ctx.channel or "in_person"
            if not matchValue(actualCh, expected) then return false, "channel" end
        elseif k == "signal" or k == "signalQuality" or k == "channelSignalQuality" then
            if not matchValue(ctx.signalQuality or ctx.channelSignalQuality, expected) then
                return false, "signal"
            end
        elseif k == "familiarity" then
            if not matchesRangeOrEq(ctx.effectiveFamiliarity or ctx.familiarity, expected) then
                return false, "familiarity"
            end
        elseif k == "notFeeling" then
            if ctx.feeling ~= nil and matchValue(ctx.feeling, expected) then
                return false, "notFeeling"
            end
        elseif k == "notFeelingFamily" then
            if ctx.feelingFamily ~= nil and matchValue(ctx.feelingFamily, expected) then
                return false, "notFeelingFamily"
            end
        elseif k == "traits" or k == "notTraits" or k == "playerTraits"
            or k == "env" or k == "knows" or k == "missing" or k == "requiresTokens"
        then
            -- handled above
        else
            if not matchesRangeOrEq(ctx[k], expected) then return false, k end
        end
    end
    return true, nil
end

function Dialogue.RenderTokens(template, tokens)
    if type(template) ~= "string" or template == "" then return "" end
    local tf = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.TextFilters or nil
    if not tf then
        local okTF, modTF = pcall(require, "PsychopatzCore/ConvoEngine/TextFilters")
        if okTF and type(modTF) == "table" then tf = modTF end
    end
    local out = string.gsub(template, "{([%w_%.]+)(|?[^}]*)}", function(key, filterPart)
        local val = tokens and tokens[key] or nil
        if val == nil then return "" end
        if type(filterPart) == "string" and #filterPart > 1 then
            local chain = string.sub(filterPart, 2)
            if tf and type(tf.Apply) == "function" then
                return tf.Apply(val, chain, tokens, "EN")
            end
            local s = tostring(val)
            if chain == "cap" then return (string.gsub(s, "^([a-z])", string.upper))
            elseif chain == "lower" then return string.lower(s) end
            return s
        end
        return tostring(val)
    end)
    out = trim(out)
    out = string.gsub(out, "([^%.])%.%.([^%.])", "%1.%2")
    out = string.gsub(out, "%s+([%.,!%?])", "%1")
    return out
end

function Dialogue.EnsureSentence(clause)
    clause = trim(clause)
    if clause == "" then return "" end
    local last = string.sub(clause, -1)
    if last ~= "." and last ~= "!" and last ~= "?" then
        return clause .. "."
    end
    return clause
end

function Dialogue.JoinClauses(clauses)
    local out = ""
    for i = 1, #clauses do
        local c = Dialogue.EnsureSentence(clauses[i])
        if c ~= "" then
            out = (out == "") and c or (out .. " " .. c)
        end
    end
    return out
end

function Dialogue.ResolveStance(ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local Feeling = PsychopatzCore and PsychopatzCore.Feeling or nil
    if Feeling and type(Feeling.ProjectCoherentState) == "function" then
        local proj = Feeling.ProjectCoherentState(
            ctx.pad, ctx.gist, ctx.relationship, ctx.bond, ctx.speakerActor or ctx.actor, ctx
        )
        return proj.stance
    end
    local explicit = type(ctx.stance) == "string" and string.lower(ctx.stance) or nil
    if explicit == "positive" or explicit == "neutral" or explicit == "negative" then return explicit end
    local approval = tonumber(ctx.approval or (type(ctx.relationship) == "table" and ctx.relationship.approval)) or 0
    if approval <= -15 then return "negative" end
    if approval >= 20 then return "positive" end
    return "neutral"
end

function Dialogue.PickEnvHookTopic(ctx)
    if type(ctx) ~= "table" then return nil end
    if ctx.injured == true then return "injured" end
    if ctx.foggy == true then return "fog" end
    if ctx.raining == true then return "rain" end
    if ctx.snowing == true then return "snow" end
    if ctx.wind == true then return "wind" end
    if ctx.cold == true then return "cold" end
    if ctx.hot == true then return "hot" end
    if ctx.isNightOrDusk == true then return "night" end
    if ctx.tired == true then return "tired" end
    return nil
end

function Internal.NormalizeContext(rawCtx, outCtx)
    local ctx = outCtx or {}
    if type(rawCtx) == "table" then
        for k, v in pairs(rawCtx) do ctx[k] = v end
    end
    local eff, delta, hasForth, hasGuard = Disclosure.EffectiveFamiliarity(ctx.familiarity, ctx.traits)
    ctx.familiarity = tonumber(ctx.familiarity) or 0
    ctx.effectiveFamiliarity = eff
    ctx.disclosureDelta = delta
    ctx.isForthcoming = hasForth
    ctx.isGuarded = hasGuard
    ctx.stance = Dialogue.ResolveStance(ctx)
    ctx.channelMedium = ctx.channelMedium or ctx.channel or "in_person"
    ctx.turnIndex = tonumber(ctx.turnIndex) or 0
    ctx.envTopic = Dialogue.PickEnvHookTopic(ctx)
    ctx.hasEnvHook = ctx.envTopic ~= nil
    if ctx.timeOfDay == nil then
        local hr = tonumber(ctx.hour or ctx.worldHour)
        if hr ~= nil then
            if hr >= 5 and hr < 6.5 then ctx.timeOfDay = "dawn"
            elseif hr >= 6.5 and hr < 12 then ctx.timeOfDay = "morning"
            elseif hr >= 12 and hr < 18 then ctx.timeOfDay = "afternoon"
            elseif hr >= 18 and hr < 21 then ctx.timeOfDay = "dusk"
            else ctx.timeOfDay = "night"
            end
        end
    end
    if ctx.annoyed == nil and ctx.npcAnnoyed ~= nil then ctx.annoyed = ctx.npcAnnoyed end
    if ctx.fed_up == nil and ctx.npcFedUp ~= nil then ctx.fed_up = ctx.npcFedUp end
    if ctx.combatStyle == nil then
        if ctx.combatReactionStyle ~= nil then ctx.combatStyle = ctx.combatReactionStyle
        elseif ctx.speakerStyle ~= nil then ctx.combatStyle = ctx.speakerStyle end
    end
    if ctx.voiceRegister == nil and ctx.actorVoiceRegister ~= nil then ctx.voiceRegister = ctx.actorVoiceRegister end
    if ctx.role == nil and ctx.actorRole ~= nil then ctx.role = ctx.actorRole end
    if ctx.mood == nil then
        local Feeling = PsychopatzCore and PsychopatzCore.Feeling or nil
        if ctx.moodPanicked == true then ctx.mood = "panicked"
        elseif ctx.moodInPain == true then ctx.mood = "in_pain"
        elseif ctx.moodStressed == true then ctx.mood = "stressed"
        elseif ctx.moodUnhappy == true then ctx.mood = "unhappy"
        elseif ctx.moodBored == true then ctx.mood = "bored"
        elseif Feeling and type(Feeling.ProjectCoherentState) == "function" then
            local proj = Feeling.ProjectCoherentState(
                ctx.pad, ctx.gist, ctx.relationship, ctx.bond, ctx.speakerActor or ctx.actor, {
                    feeling = ctx.feeling, feelingFamily = ctx.feelingFamily,
                    feelingIntensity = ctx.feelingIntensity, approval = ctx.approval,
                    respect = ctx.respect, familiarity = ctx.effectiveFamiliarity or ctx.familiarity,
                    tired = ctx.tired == true or ctx.moodTired == true,
                    injured = ctx.injured == true, panicked = ctx.panicked == true,
                }
            )
            ctx.mood = (ctx.moodCheerful == true and proj.legacyMood == "calm") and "cheerful" or proj.legacyMood
        elseif ctx.moodTired == true then ctx.mood = "tired"
        elseif ctx.moodCheerful == true then ctx.mood = "cheerful"
        end
    end
    -- Canonical Feeling normalization:
    -- 1. If a caller passes only `feeling`, derive `feelingFamily` from PsychopatzCore.Feeling.
    -- 2. If neither `feeling` nor `feelingFamily` is set, project `stance` (resolved from
    --    socialStyle / relTier / trust / approval) onto `feelingFamily` so legacy callers
    --    automatically trigger `feelingFamily = "positive" | "aversive"` variants.
    if ctx.feeling ~= nil and ctx.feelingFamily == nil then
        local Feeling = PsychopatzCore and PsychopatzCore.Feeling or nil
        if type(Feeling) == "table" and type(Feeling.FamilyOf) == "function" then
            ctx.feelingFamily = Feeling.FamilyOf(ctx.feeling)
        end
    elseif ctx.feeling == nil and ctx.feelingFamily == nil then
        if ctx.stance == "positive" then
            ctx.feelingFamily = "positive"
        elseif ctx.stance == "negative" then
            ctx.feelingFamily = "aversive"
        end
    end
    return ctx
end
