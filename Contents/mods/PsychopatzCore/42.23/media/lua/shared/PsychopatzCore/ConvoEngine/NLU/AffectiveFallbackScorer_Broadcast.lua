-- Broadcast affect scoring slice for AffectiveFallbackScorer (E7A).
-- Impersonal 3rd-person TV/radio news scoring (`skipOODGuard = true`,
-- `allowImpersonal = true`) reusing module-level scratch tables.
-- Kahlua2-safe Lua 5.1; zero hot-path closures, <= 160 LOC.

local AffectEN = require "PsychopatzCore/Definitions/Lexicons/AffectLexicon_EN"

local BroadcastScorer = {}

local BROADCAST_LEXICON_VALENCE = {
    collapsed = -0.85, collapse = -0.80, overrun = -0.90, breached = -0.85, breach = -0.80,
    evacuation = -0.60, evacuate = -0.65, evacuated = -0.60, quarantine = -0.55,
    containment = -0.50, casualties = -0.85, dead = -0.75, infected = -0.75,
    infection = -0.70, outbreak = -0.75, epidemic = -0.75, airborne = -0.70,
    virus = -0.65, panic = -0.80, riots = -0.75, looting = -0.70, martial = -0.60,
    blackout = -0.65, failure = -0.65, storm = -0.45, blizzard = -0.60,
    warning = -0.45, emergency = -0.55, trapped = -0.80, mayday = -0.85,
    cannibal = -0.95, cannibals = -0.95, butcher = -0.80, feast = -0.45,
    airstrike = -0.85, artillery = -0.75, hostiles = -0.75, fallback = -0.55,
    perimeter = -0.35, cordon = -0.45, curfew = -0.45, fever = -0.60,
    safe = 0.55, rescued = 0.70, stabilized = 0.60, restored = 0.65,
    music = 0.45, recipe = 0.40, cooking = 0.35, carpentry = 0.35,
}

local BROADCAST_LEXICON_CUE = {
    collapsed = "fear", collapse = "fear", overrun = "fear", breached = "fear", breach = "fear",
    evacuation = "fear", evacuate = "fear", quarantine = "fear", casualties = "grief",
    dead = "grief", infected = "fear", infection = "fear", outbreak = "fear",
    airborne = "fear", virus = "fear", panic = "fear", riots = "anger", looting = "anger",
    blackout = "despair", failure = "despair", storm = "fear", blizzard = "fear",
    warning = "fear", emergency = "fear", trapped = "fear", mayday = "fear",
    cannibal = "anger", cannibals = "anger", butcher = "anger", airstrike = "fear",
    hostiles = "anger", fallback = "fear", fever = "fear",
    safe = "relief", rescued = "relief", stabilized = "relief", restored = "relief",
    music = "warmth", recipe = "warmth", cooking = "warmth", carpentry = "warmth",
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

local function tokenizeIntoScratch(raw, scratch)
    local s = string.lower(tostring(raw or ""))
    s = string.gsub(string.gsub(s, "^%s+", ""), "%s+$", "")
    s = string.gsub(s, "[%.%!%?%,%:%;%\"%(%)%[%]%{%}%/%-]", " ")
    local n = 0
    for w in string.gmatch(s, "%S+") do
        n = n + 1
        scratch[n] = w
    end
    for i = #scratch, n + 1, -1 do scratch[i] = nil end
    return n
end

function BroadcastScorer.ScoreBroadcast(rawText, _opts)
    if type(rawText) ~= "string" or rawText == "" then return nil end
    local tokCount = tokenizeIntoScratch(rawText, _tokScratch)
    if tokCount < 2 then return nil end

    local valMap = AffectEN and AffectEN.valence or nil
    local cueMap = AffectEN and AffectEN.cue or nil
    local modMap = AffectEN and AffectEN.modifiers or nil

    for k in pairs(_cueScratch) do _cueScratch[k] = nil end
    local totalVal, hitCount = 0.0, 0
    local bestCue, bestCueScore = nil, 0

    for i = 1, tokCount do
        local w = string.gsub(_tokScratch[i], "[^a-z]", "")
        if #w >= 3 then
            local v = (valMap and valMap[w]) or BROADCAST_LEXICON_VALENCE[w]
            if v ~= nil then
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
                local effV = v * mult
                if negated then effV = -effV * 0.75 end
                totalVal = totalVal + effV
                hitCount = hitCount + 1

                local c = (cueMap and cueMap[w]) or BROADCAST_LEXICON_CUE[w]
                if c then
                    if negated then
                        if c == "fear" or c == "despair" or c == "grief" or c == "anger" then
                            c = "relief"
                        elseif c == "warmth" or c == "gratitude" or c == "relief" then
                            c = "despair"
                        end
                    end
                    local nextScore = (_cueScratch[c] or 0) + math.abs(effV) + 0.25
                    _cueScratch[c] = nextScore
                    if nextScore > bestCueScore then
                        bestCueScore = nextScore
                        bestCue = c
                    end
                end
            end
        end
    end

    if hitCount == 0 then return nil end
    local meanVal = totalVal / hitCount
    if meanVal > 1.0 then meanVal = 1.0 elseif meanVal < -1.0 then meanVal = -1.0 end
    local kind = bestCue
    if not kind then
        if meanVal <= -0.55 then kind = "fear"
        elseif meanVal < -0.15 then kind = "despair"
        elseif meanVal >= 0.40 then kind = "warmth"
        elseif meanVal > 0.15 then kind = "relief"
        else kind = "calm" end
    end
    return {
        affectKind = kind,
        emotion = kind,
        valence = math.floor(meanVal * 1000 + 0.5) / 1000,
        hitCount = hitCount,
        skipOODGuard = true,
        allowImpersonal = true,
        source = "broadcast_affect",
    }
end

return BroadcastScorer
