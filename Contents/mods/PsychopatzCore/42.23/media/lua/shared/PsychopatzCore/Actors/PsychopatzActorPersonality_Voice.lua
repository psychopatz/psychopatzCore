-- Derived voice cadence and deterministic soft-tendency scoring for ActorPersonality.
-- Cohesive internal slice loaded by PsychopatzActorPersonality.lua (0 save bytes).
-- Kahlua2-safe Lua 5.1 (zero hot-path closures, zero bare table.sort).

local function clamp(v, lo, hi)
    local n = tonumber(v) or lo
    if n < lo then return lo end
    if n > hi then return hi end
    return n
end

local function normLower(v)
    if type(v) ~= "string" then return "" end
    local s = string.lower(v)
    s = string.gsub(s, "^%s+", "")
    return (string.gsub(s, "%s+$", ""))
end

local function stableHash(text)
    local h = 5381
    local s = tostring(text or "")
    for i = 1, #s do
        h = ((h * 33) + string.byte(s, i)) % 2147483647
    end
    return h
end

local function getVoiceProfileRegistry()
    local ce = PsychopatzCore and PsychopatzCore.ConvoEngine or nil
    return (ce and type(ce.VoiceProfileRegistry) == "table") and ce.VoiceProfileRegistry or nil
end

return function(Personality, Internal)
    local extractRoleKey = Internal.ExtractRoleKey

    -- Derives canonical voiceRegister, socialStyle, and 3 zero-byte cadence fields
    -- (verbosity, profanityStyle, warmth) from 7 axes + role + mood + trait speechStyle.
    function Personality.DeriveVoice(axes, actor, mood, speechStyle)
        axes = type(axes) == "table" and axes or {}
        local ss = type(speechStyle) == "table" and speechStyle or {}
        local ssWarmth = tonumber(ss.warmth) or 0
        local ssVerb = tonumber(ss.verbosity) or 0
        local ssHost = tonumber(ss.hostility) or 0
        local ssOpen = tonumber(ss.openness) or 0
        local ssDirect = tonumber(ss.directness) or 0

        local comp = tonumber(axes.compassion) or 50
        local soc = tonumber(axes.sociability) or 50
        local agg = tonumber(axes.aggression) or 50
        local mat = tonumber(axes.materialism) or 50
        local brav = tonumber(axes.bravery) or 50
        local roleKey = extractRoleKey(actor)

        -- Fold trait speechStyle nudges into effective voice thresholds (scale-safe: 0.10 -> +10).
        local sWarm = (math.abs(ssWarmth) <= 1.0) and (ssWarmth * 100) or ssWarmth
        local sVerb = (math.abs(ssVerb) <= 1.0) and (ssVerb * 100) or ssVerb
        local sHost = (math.abs(ssHost) <= 1.0) and (ssHost * 100) or ssHost
        local sOpen = (math.abs(ssOpen) <= 1.0) and (ssOpen * 100) or ssOpen
        local sDirect = (math.abs(ssDirect) <= 1.0) and (ssDirect * 100) or ssDirect

        local effComp = comp + sWarm * 0.6
        local effSoc = soc + sOpen * 0.6 + sVerb * 0.4
        local effAgg = agg + sHost * 0.8

        local vpr = getVoiceProfileRegistry()
        local baseReg = nil
        if vpr and type(vpr.GetVoiceRegister) == "function" and roleKey ~= "" then
            local ok, r = pcall(vpr.GetVoiceRegister, roleKey)
            if ok and type(r) == "string" and r ~= "" then baseReg = r end
        end

        local voiceRegister = baseReg or "guarded"
        if roleKey == "trader" or roleKey == "merchant" then
            voiceRegister = (effAgg >= 75) and "rough" or "mercantile"
        elseif roleKey == "bandit" or roleKey == "raider" or roleKey == "looter" then
            voiceRegister = "rough"
        elseif effAgg >= 72 then
            voiceRegister = "rough"
        elseif effComp >= 70 and effSoc >= 60 then
            voiceRegister = "warm"
        elseif brav >= 70 and effSoc <= 45 then
            voiceRegister = "tactical"
        elseif mat >= 72 and effSoc >= 50 then
            voiceRegister = "mercantile"
        elseif effSoc <= 32 or sOpen <= -14 then
            voiceRegister = "guarded"
        end

        local moodLow = normLower(tostring(mood or (type(actor) == "table" and actor.mood) or ""))
        local socialStyle = "neutral"
        if moodLow == "hostile" or moodLow == "angry" or moodLow == "fed_up" or effAgg >= 72 or sHost >= 8 then
            socialStyle = "guarded"
        elseif effSoc <= 32 or sVerb <= -12 or (sDirect >= 6 and effSoc <= 48) then
            socialStyle = "terse"
        elseif effComp >= 68 and effSoc >= 60 then
            socialStyle = "warm"
        elseif effSoc <= 42 and brav >= 65 then
            socialStyle = "terse"
        elseif sWarm >= 12 and effAgg <= 55 then
            socialStyle = "warm"
        elseif sWarm <= -10 or sOpen <= -15 then
            socialStyle = "guarded"
        end

        local verbosity = "normal"
        if effSoc <= 35 or socialStyle == "terse" or moodLow == "panicked" or sVerb <= -12 then
            verbosity = "terse"
        elseif (effSoc >= 68 or sVerb >= 12) and moodLow ~= "fed_up" and moodLow ~= "hostile" then
            verbosity = "chatty"
        end

        local profanityStyle = "mild"
        if effAgg >= 65 or sHost >= 10 or voiceRegister == "rough"
            or roleKey == "bandit" or roleKey == "raider" or roleKey == "looter"
        then
            profanityStyle = "rough"
        elseif effAgg <= 35 and effComp >= 65 and voiceRegister ~= "rough" then
            profanityStyle = "clean"
        end

        local warmth = "steady"
        if moodLow == "hostile" or moodLow == "fed_up" or effAgg >= 65 or sWarm <= -10 or (effComp <= 35 and effSoc <= 45) then
            warmth = "cold"
        elseif (effComp >= 65 and effAgg <= 55) or (effSoc >= 68 and effAgg <= 50) or sWarm >= 12 or voiceRegister == "warm" then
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

    -- Deterministic soft-tendency helper: combines 0..100 personality axis + PAD +
    -- bond/approval pressure so high axes bias emergent outcomes without making
    -- NPCs rigid vending machines. Zero allocations (returns score, prob, passed).
    function Personality.ScoreTendency(axesOrProfile, axis, opts)
        opts = type(opts) == "table" and opts or {}
        local axes = type(axesOrProfile) == "table"
            and (type(axesOrProfile.axes) == "table" and axesOrProfile.axes or axesOrProfile)
            or {}
        local key = normLower(tostring(axis or ""))
        local base = 50
        if key == "greed" then
            base = tonumber(axes.materialism) or tonumber(axes.greed) or 50
        elseif key == "caution" then
            base = 100 - (tonumber(axes.bravery) or 50)
        else
            base = tonumber(axes[key]) or 50
        end
        if base > 0 and base <= 1.0 and axes.scale ~= 100 then
            local hasGt1 = false
            for _, av in pairs(axes) do
                if type(av) == "number" and av > 1 then hasGt1 = true; break end
            end
            if not hasGt1 then base = base * 100 end
        end

        local pad = type(opts.pad) == "table" and opts.pad or nil
        local padV = tonumber(opts.padV ~= nil and opts.padV or (pad and pad.v)) or 0
        local padA = tonumber(opts.padA ~= nil and opts.padA or (pad and pad.a)) or 0
        local padD = tonumber(opts.padD ~= nil and opts.padD or (pad and pad.d)) or 0
        local padAdj = (padV * (tonumber(opts.padVWeight) or 0.15))
            + ((padA - 20) * (tonumber(opts.padAWeight) or 0))
            + (padD * (tonumber(opts.padDWeight) or 0))

        local app = tonumber(opts.approval) or 0
        local bondAdj = (app * (tonumber(opts.approvalWeight) or 0.12))
            + (tonumber(opts.bondBonus) or 0)
            + (tonumber(opts.bias) or 0)

        local score = clamp(math.floor(base + padAdj + bondAdj + 0.5), 0, 100)
        local loP = tonumber(opts.minProb) or 0.03
        local hiP = tonumber(opts.maxProb) or 0.97
        local prob = clamp(score / 100.0, loP, hiP)
        local passed
        if opts.seed ~= nil then
            local roll = (stableHash(tostring(opts.seed) .. ":tend:" .. key) % 1000) / 1000.0
            passed = (roll < prob)
        else
            passed = (score >= (tonumber(opts.threshold) or 50))
        end
        return score, prob, passed
    end
end
