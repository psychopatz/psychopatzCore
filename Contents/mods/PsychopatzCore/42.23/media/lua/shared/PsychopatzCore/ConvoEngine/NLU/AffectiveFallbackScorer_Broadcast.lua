-- 3-Axis (V, A, D) Broadcast affect scoring slice for AffectiveFallbackScorer (E7A/E8B).
-- Impersonal 3rd-person TV/radio news scoring (`skipOODGuard = true`,
-- `allowImpersonal = true`) reusing module-level scratch tables.
-- Kahlua2-safe Lua 5.1; zero hot-path closures, <= 170 LOC.

local AffectEN = require "PsychopatzCore/Definitions/Lexicons/AffectLexicon_EN"

local BroadcastScorer = {}

-- Compact { valence, arousal, dominance, cue } broadcast norms for Knox media jargon.
local BROADCAST_VAD = {
    collapsed = { -0.85, 0.90, -0.78, "fear" }, collapse = { -0.80, 0.88, -0.75, "fear" },
    overrun = { -0.90, 0.94, -0.82, "fear" }, breached = { -0.85, 0.90, -0.78, "fear" },
    breach = { -0.80, 0.88, -0.74, "fear" }, evacuation = { -0.60, 0.82, -0.64, "fear" },
    evacuate = { -0.65, 0.84, -0.66, "fear" }, evacuated = { -0.60, 0.78, -0.62, "fear" },
    quarantine = { -0.55, 0.66, -0.48, "fear" }, containment = { -0.50, 0.68, -0.40, "fear" },
    casualties = { -0.85, 0.28, -0.68, "grief" }, dead = { -0.75, 0.24, -0.62, "grief" },
    infected = { -0.75, 0.82, -0.68, "fear" }, infection = { -0.70, 0.78, -0.62, "fear" },
    outbreak = { -0.75, 0.84, -0.68, "fear" }, epidemic = { -0.75, 0.80, -0.66, "fear" },
    airborne = { -0.70, 0.86, -0.76, "fear" }, virus = { -0.65, 0.76, -0.62, "fear" },
    panic = { -0.80, 0.92, -0.80, "fear" }, riots = { -0.75, 0.88, 0.44, "anger" },
    looting = { -0.70, 0.82, 0.46, "anger" }, martial = { -0.60, 0.74, 0.25, "fear" },
    blackout = { -0.65, 0.34, -0.62, "despair" }, failure = { -0.65, 0.32, -0.64, "despair" },
    storm = { -0.45, 0.72, -0.42, "fear" }, blizzard = { -0.60, 0.76, -0.54, "fear" },
    warning = { -0.45, 0.76, -0.44, "fear" }, emergency = { -0.55, 0.84, -0.56, "fear" },
    trapped = { -0.80, 0.88, -0.82, "fear" }, mayday = { -0.85, 0.94, -0.82, "fear" },
    cannibal = { -0.95, 0.88, 0.42, "anger" }, cannibals = { -0.95, 0.88, 0.42, "anger" },
    butcher = { -0.80, 0.82, 0.40, "anger" }, feast = { -0.45, 0.56, 0.20, "anger" },
    airstrike = { -0.85, 0.92, -0.70, "fear" }, artillery = { -0.75, 0.86, 0.30, "fear" },
    hostiles = { -0.75, 0.84, 0.48, "anger" }, fallback = { -0.55, 0.76, -0.46, "fear" },
    perimeter = { -0.35, 0.68, 0.15, "fear" }, cordon = { -0.45, 0.68, -0.25, "fear" },
    curfew = { -0.45, 0.56, -0.35, "fear" }, fever = { -0.60, 0.52, -0.56, "fear" },
    holding = { 0.18, 0.78, 0.78, "defiance" }, counterattack = { 0.10, 0.88, 0.84, "defiance" },
    defending = { 0.20, 0.80, 0.80, "defiance" }, stand = { 0.15, 0.74, 0.76, "defiance" },
    safe = { 0.55, 0.24, 0.48, "relief" }, rescued = { 0.70, 0.38, 0.54, "relief" },
    stabilized = { 0.60, 0.26, 0.56, "relief" }, restored = { 0.65, 0.28, 0.58, "relief" },
    music = { 0.45, 0.36, 0.30, "warmth" }, recipe = { 0.40, 0.28, 0.32, "warmth" },
    cooking = { 0.35, 0.28, 0.30, "warmth" }, carpentry = { 0.35, 0.32, 0.40, "warmth" },
}

local NEGATION_TOKENS = {
    ["not"] = true, ["no"] = true, never = true, ["don't"] = true,
    dont = true, ["can't"] = true, cant = true, ["won't"] = true,
    wont = true, ["didn't"] = true, didnt = true, ["isn't"] = true,
    isnt = true, ["aren't"] = true, arent = true, ["ain't"] = true,
    aint = true, nothing = true, neither = true, without = true,
}

local _tokScratch = {}
local _cueScratch = {}

local function round1(v)
    return (v >= 0) and (math.floor(v * 10 + 0.5) / 10) or (math.ceil(v * 10 - 0.5) / 10)
end

local function round3(v)
    return (v >= 0) and (math.floor(v * 1000 + 0.5) / 1000) or (math.ceil(v * 1000 - 0.5) / 1000)
end

local function tokenizeIntoScratch(raw, scratch)
    local s = string.lower(tostring(raw or ""))
    s = string.gsub(string.gsub(s, "^%s+", ""), "%s+$", "")
    s = string.gsub(s, "[%.%!%?%,%:%;%\"%(%)%[%]%{%}%/%-]", " ")
    local n = 0
    for w in string.gmatch(s, "%S+") do n = n + 1; scratch[n] = w end
    for i = #scratch, n + 1, -1 do scratch[i] = nil end
    return n
end

function BroadcastScorer.ScoreBroadcast(rawText, _opts)
    if type(rawText) ~= "string" or rawText == "" then return nil end
    local tokCount = tokenizeIntoScratch(rawText, _tokScratch)
    if tokCount < 2 then return nil end

    local getVAD = AffectEN and AffectEN.GetVAD or nil
    local valMap = AffectEN and AffectEN.valence or nil
    local aroMap = AffectEN and AffectEN.arousal or nil
    local domMap = AffectEN and AffectEN.dominance or nil
    local cueMap = AffectEN and AffectEN.cue or nil
    local modMap = AffectEN and AffectEN.modifiers or nil

    for k in pairs(_cueScratch) do _cueScratch[k] = nil end
    local totalVal, totalAro, totalDom, hitCount = 0.0, 0.0, 0.0, 0
    local bestCue, bestCueScore = nil, 0

    for i = 1, tokCount do
        local w = string.gsub(_tokScratch[i], "[^a-z]", "")
        if #w >= 3 then
            local bv = BROADCAST_VAD[w]
            local v, a, d, c
            if getVAD then v, a, d, c = getVAD(w) elseif valMap then v = valMap[w] end
            if v == nil and bv then v, a, d, c = bv[1], bv[2], bv[3], bv[4] end
            if v ~= nil then
                a = a or (aroMap and aroMap[w]) or (bv and bv[2]) or (0.35 + math.abs(v) * 0.40)
                d = d or (domMap and domMap[w]) or (bv and bv[3]) or (v * 0.45)
                local mult = 1.0
                if i > 1 and modMap then
                    local prevW = string.gsub(_tokScratch[i - 1], "[^a-z]", "")
                    if modMap[prevW] then mult = modMap[prevW] end
                end
                local negated = false
                local lookback = (i > 3) and (i - 3) or 1
                for j = lookback, i - 1 do
                    if NEGATION_TOKENS[_tokScratch[j]] then negated = true; break end
                end
                local effV, effA, effD = v * mult, a, d
                if negated then
                    effV = -effV * 0.75
                    if v < 0 and d < 0 then effA, effD = 0.24, 0.40 else effD = -effD * 0.6 end
                end
                totalVal, totalAro, totalDom = totalVal + effV, totalAro + effA, totalDom + effD
                hitCount = hitCount + 1

                c = c or (cueMap and cueMap[w]) or (bv and bv[4])
                if c then
                    if negated then
                        if c == "fear" or c == "despair" or c == "grief" or c == "anger" then c = "relief"
                        elseif c == "warmth" or c == "gratitude" or c == "relief" or c == "defiance" then c = "despair" end
                    end
                    local nextScore = (_cueScratch[c] or 0) + math.max(math.abs(effV), math.abs(effD) * 0.8) + 0.25
                    _cueScratch[c] = nextScore
                    if nextScore > bestCueScore then bestCueScore, bestCue = nextScore, c end
                end
            end
        end
    end

    if hitCount == 0 then return nil end
    local meanVal = math.max(-1.0, math.min(1.0, totalVal / hitCount))
    local meanAro = math.max(0.0, math.min(1.0, totalAro / hitCount))
    local meanDom = math.max(-1.0, math.min(1.0, totalDom / hitCount))

    local kind, quadrant = bestCue, "neutral"
    if bestCue == "defiance" or (meanAro >= 0.68 and meanDom >= 0.55 and meanVal >= -0.45) then
        kind, quadrant = "defiance", "defiance"
    elseif meanVal < -0.20 and meanAro >= 0.62 and meanDom <= -0.25 then
        kind, quadrant = "fear", "panic"
    elseif meanVal < -0.20 and meanAro <= 0.42 and meanDom <= -0.25 then
        kind = (bestCue == "despair") and "despair" or "grief"
        quadrant = "grief"
    elseif not kind then
        if meanVal <= -0.55 then kind, quadrant = "fear", "panic"
        elseif meanVal < -0.15 then kind, quadrant = "despair", "grief"
        elseif meanVal >= 0.40 then kind, quadrant = "warmth", "warmth"
        elseif meanVal > 0.15 then kind, quadrant = "relief", "relief"
        else kind, quadrant = "calm", "neutral" end
    else
        quadrant = (kind == "fear") and "panic" or ((kind == "grief" or kind == "despair") and "grief" or kind)
    end

    return {
        affectKind = kind, emotion = kind, vadQuadrant = quadrant,
        valence = round3(meanVal), arousal = round3(meanAro), dominance = round3(meanDom),
        padDelta = {
            dV = round1(meanVal * 28.0),
            dA = round1((meanAro - 0.35) * 48.0),
            dD = round1(meanDom * 34.0),
        },
        hitCount = hitCount, skipOODGuard = true, allowImpersonal = true,
        source = "broadcast_affect",
    }
end

return BroadcastScorer
