-- Distilled 3-Axis (V, A, D) EN Affective Fallback Scorer & 6-Field Causal Survival Graph.
-- Runs on low-confidence/fallback turns (guarded against OOD questions); delegates
-- 6-field causal affordances to AffectiveFallbackScorer_Affordances.lua and broadcast
-- scoring to AffectiveFallbackScorer_Broadcast.lua.
-- Pure Lua 5.1 / Kahlua2-safe; <= 270 LOC, < 0.1 ms/turn, zero hot-path closures.

local AffectEN = require "PsychopatzCore/Definitions/Lexicons/AffectLexicon_EN"
local AffordanceSlice = require "PsychopatzCore/ConvoEngine/NLU/AffectiveFallbackScorer_Affordances"
local BroadcastScorer = require "PsychopatzCore/ConvoEngine/NLU/AffectiveFallbackScorer_Broadcast"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}
local Scorer = PsychopatzCore.ConvoEngine.NLU.AffectiveFallbackScorer or {}
PsychopatzCore.ConvoEngine.NLU.AffectiveFallbackScorer = Scorer
Scorer.VERSION = 2
Scorer.VALENCE_THRESHOLD = 0.45

local TASK_QUESTION_PREFIXES = {
    "what ", "whats ", "what's ", "who ", "whos ", "who's ",
    "where ", "wheres ", "where's ", "when ", "why ", "how ",
    "can i ", "could i ", "can you ", "could you ", "would you ",
    "do you ", "does ", "did ", "is there ", "are there ", "will ",
    "tell me ", "show me ", "find ", "look up ", "calculate ",
    "convert ", "translate ", "define ", "spell ", "set ", "turn ",
    "play ", "book ", "order ", "schedule ", "cancel ", "change ",
    "update ", "reset ", "check ", "transfer ", "pay ", "buy ",
    "renew ", "open ", "close ", "delete ", "add ", "remove ",
    "send ", "email ", "call ", "text ", "remind ", "search ",
    "recommend ", "suggest ", "give me ", "list ", "name ",
    "are you ", "create ", "pull up ", "explain ", "read ", "describe ",
    "i need to ", "i want to ", "i'd like to ", "id like to ",
    "i would like to ", "please ",
}

local OOD_DOMAIN_WORDS = {
    bank = true, balance = true, account = true, accounts = true,
    flight = true, flights = true, airline = true, hotel = true,
    password = true, passcode = true, credit = true, debit = true,
    card = true, cards = true, loan = true, loans = true, mortgage = true,
    stock = true, stocks = true, dow = true, nasdaq = true, tax = true,
    taxes = true, insurance = true, recipe = true, calories = true,
    forecast = true, timer = true, playlist = true, song = true,
    movie = true, restaurant = true, pizza = true, uber = true,
    taxi = true, phone = true, internet = true, wifi = true,
    screen = true, brightness = true, printer = true, microsoft = true,
    google = true, amazon = true, netflix = true, subscription = true,
    delivery = true, shipping = true, package = true, salary = true,
    pto = true, vacation = true, currency = true, exchange = true,
    algebra = true, equation = true, prime = true, superbowl = true,
    president = true, capital = true, population = true, dictionary = true,
    synonym = true, translate = true, spanish = true, french = true,
    german = true, japanese = true, chinese = true, email = true,
    website = true, app = true, smartphone = true, bill = true,
    bills = true, routing = true, pin = true, apr = true,
    paycheck = true, refund = true, receipt = true, invoice = true,
    mileage = true, mpg = true, fahrenheit = true, celsius = true,
    kilometers = true, inches = true, centimeters = true,
}

local NEGATION_TOKENS = {
    ["not"] = true, ["no"] = true, never = true, ["don't"] = true,
    dont = true, ["can't"] = true, cant = true, ["won't"] = true,
    wont = true, ["didn't"] = true, didnt = true, ["isn't"] = true,
    isnt = true, ["aren't"] = true, arent = true, ["ain't"] = true,
    aint = true, nothing = true, neither = true, without = true,
}

local PERSONAL_ANCHORS = {
    i = true, im = true, ["i'm"] = true, ive = true, ["i've"] = true,
    me = true, my = true, myself = true, we = true, ["we're"] = true,
    were = true, us = true, our = true, you = true, your = true,
    ["you're"] = true, youre = true, everything = true, everyone = true,
    nobody = true, friends = true, family = true, alive = true,
    survived = true, god = true, hell = true, out = true, here = true,
}

local function trimLower(s)
    s = string.lower(tostring(s or ""))
    s = string.gsub(s, "^%s+", "")
    return string.gsub(s, "%s+$", "")
end

local function cleanTokens(raw)
    local s = trimLower(raw)
    s = string.gsub(s, "[%.%!%?%,%:%;%\"%(%)%[%]%{%}]", " ")
    local out = {}
    for w in string.gmatch(s, "%S+") do out[#out + 1] = w end
    return out, s
end

local function round1(v)
    return (v >= 0) and (math.floor(v * 10 + 0.5) / 10) or (math.ceil(v * 10 - 0.5) / 10)
end

local function round3(v)
    return (v >= 0) and (math.floor(v * 1000 + 0.5) / 1000) or (math.ceil(v * 1000 - 0.5) / 1000)
end

function Scorer.IsGuardedOOD(rawText, tokens)
    local raw = trimLower(rawText)
    if raw == "" then return true end
    if string.find(raw, "?", 1, true) ~= nil then return true end
    for i = 1, #TASK_QUESTION_PREFIXES do
        local p = TASK_QUESTION_PREFIXES[i]
        if string.sub(raw, 1, #p) == p then return true end
    end
    local toks = type(tokens) == "table" and tokens or cleanTokens(raw)
    for i = 1, #toks do
        if OOD_DOMAIN_WORDS[string.gsub(toks[i], "'", "")] then return true end
    end
    return false
end

-- Scores unseen emotional statements on 3 axes: (Valence, Arousal, Dominance) -> PAD delta.
function Scorer.Score(rawText, normalized)
    local tokens = cleanTokens(rawText)
    if #tokens < 2 or Scorer.IsGuardedOOD(rawText, tokens) then return nil end

    local getVAD = AffectEN and AffectEN.GetVAD or nil
    local valMap = AffectEN and AffectEN.valence or nil
    local aroMap = AffectEN and AffectEN.arousal or nil
    local domMap = AffectEN and AffectEN.dominance or nil
    local cueMap = AffectEN and AffectEN.cue or nil
    local modMap = AffectEN and AffectEN.modifiers or nil
    if type(getVAD) ~= "function" and type(valMap) ~= "table" then return nil end

    local negSpan = type(normalized) == "table" and type(normalized.negatedSpan) == "table" and normalized.negatedSpan or nil
    local litotesVal = type(normalized) == "table" and normalized.litotesValence or nil

    local totalVal, totalAro, totalDom, hitCount, contentCount = 0.0, 0.0, 0.0, 0, 0
    local cueCounts, bestCue, bestCueScore, hasPersonal = {}, nil, 0, false

    for i = 1, #tokens do
        local rawW = tokens[i]
        local w = string.gsub(rawW, "[^a-z]", "")
        if PERSONAL_ANCHORS[rawW] or PERSONAL_ANCHORS[w] then hasPersonal = true end
        if #w >= 3 then
            contentCount = contentCount + 1
            local v, a, d, c
            if getVAD then v, a, d, c = getVAD(w) else v = valMap[w] end
            if v ~= nil then
                a = a or (aroMap and aroMap[w]) or (0.35 + math.abs(v) * 0.40)
                d = d or (domMap and domMap[w]) or (v * 0.45)
                local mult = 1.0
                if i > 1 and modMap then
                    local prevW = string.gsub(tokens[i - 1], "[^a-z]", "")
                    if modMap[prevW] then mult = modMap[prevW] end
                end
                local negated = false
                if negSpan and negSpan.active == true and negSpan.startIdx and negSpan.endIdx then
                    if i > negSpan.startIdx and i <= negSpan.endIdx then negated = true end
                end
                if not negated then
                    local lookback = (i > 3) and (i - 3) or 1
                    for j = lookback, i - 1 do
                        if NEGATION_TOKENS[tokens[j]] then negated = true; break end
                    end
                end
                local effV, effA, effD = v * mult, a, d
                if negated then
                    effV = -effV * 0.75
                    if v < 0 and d < 0 then effA, effD = 0.24, 0.40 else effD = -effD * 0.6 end
                end
                totalVal, totalAro, totalDom = totalVal + effV, totalAro + effA, totalDom + effD
                hitCount = hitCount + 1

                c = c or (cueMap and cueMap[w]) or nil
                if c then
                    if negated then
                        if c == "fear" or c == "despair" or c == "grief" or c == "anger" then c = "relief"
                        elseif c == "warmth" or c == "gratitude" or c == "relief" or c == "defiance" then c = "despair" end
                    end
                    local weight = math.max(math.abs(effV), math.abs(effD) * 0.8) + 0.25
                    local nextScore = (cueCounts[c] or 0) + weight
                    cueCounts[c] = nextScore
                    if nextScore > bestCueScore then bestCueScore, bestCue = nextScore, c end
                end
            end
        end
    end

    if litotesVal == "positive" then
        totalVal, totalAro, totalDom, hitCount = totalVal + 0.60, totalAro + 0.26, totalDom + 0.38, hitCount + 1
        if not bestCue then bestCue = "relief" end
    elseif litotesVal == "negative" then
        totalVal, totalAro, totalDom, hitCount = totalVal - 0.60, totalAro + 0.26, totalDom - 0.55, hitCount + 1
        if not bestCue then bestCue = "despair" end
    end

    if hitCount == 0 or contentCount < 2 then return nil end
    if not hasPersonal and hitCount < 2 then return nil end

    local meanVal = math.max(-1.0, math.min(1.0, totalVal / hitCount))
    local meanAro = math.max(0.0, math.min(1.0, totalAro / hitCount))
    local meanDom = math.max(-1.0, math.min(1.0, totalDom / hitCount))
    local highAgencySignal = (meanAro >= 0.70 and meanDom >= 0.55)
    if math.abs(meanVal) < Scorer.VALENCE_THRESHOLD and bestCue == nil and not highAgencySignal then
        return nil
    end

    local kind, quadrant = bestCue, "neutral"
    if bestCue == "defiance" or (meanAro >= 0.68 and meanDom >= 0.55 and meanVal >= -0.45) then
        kind, quadrant = "defiance", "defiance"
    elseif meanVal < -0.20 and meanAro >= 0.62 and meanDom <= -0.25 then
        kind, quadrant = "fear", "panic"
    elseif meanVal < -0.20 and meanAro <= 0.42 and meanDom <= -0.25 then
        kind = (bestCue == "despair") and "despair" or "grief"
        quadrant = "grief"
    elseif meanVal < -0.20 and meanAro >= 0.62 and meanDom >= 0.25 then
        kind, quadrant = "anger", "anger"
    elseif not kind then
        if meanVal <= -0.65 then kind, quadrant = "despair", "grief"
        elseif meanVal < 0 then kind, quadrant = "grief", "grief"
        elseif meanVal >= 0.65 then kind, quadrant = "warmth", "warmth"
        else kind, quadrant = "relief", "relief" end
    else
        quadrant = (kind == "fear") and "panic" or ((kind == "grief" or kind == "despair") and "grief" or kind)
    end

    return {
        affectKind = kind, vadQuadrant = quadrant,
        valence = round3(meanVal), arousal = round3(meanAro), dominance = round3(meanDom),
        padDelta = {
            dV = round1(meanVal * 28.0),
            dA = round1((meanAro - 0.35) * 48.0),
            dD = round1(meanDom * 34.0),
        },
        hitCount = hitCount, source = "affective_fallback",
    }
end

function Scorer.ApplyToPAD(scored, actor, targetKey, ctx)
    if type(scored) ~= "table" or type(scored.padDelta) ~= "table" then return nil end
    ctx = type(ctx) == "table" and ctx or {}
    local feel = PsychopatzCore and PsychopatzCore.Feeling or nil
    local hint = nil
    if scored.vadQuadrant == "panic" or scored.affectKind == "fear" then hint = "afraid"
    elseif scored.vadQuadrant == "grief" or scored.affectKind == "grief" or scored.affectKind == "despair" then hint = "sad"
    elseif scored.vadQuadrant == "defiance" or scored.affectKind == "defiance" then hint = "proud"
    elseif scored.affectKind == "anger" then hint = "angry"
    elseif scored.affectKind == "gratitude" then hint = "grateful"
    elseif scored.affectKind == "warmth" or scored.affectKind == "relief" then hint = "happy" end
    if feel and type(feel.PushImpulse) == "function" and (type(actor) == "table" or ctx.actorID or ctx.npcID) then
        return feel.PushImpulse(actor or ctx.actorID or ctx.npcID, targetKey or ctx.targetKey or "player:local", {
            actor = type(actor) == "table" and actor or nil,
            actorID = ctx.actorID or ctx.npcID,
            dV = scored.padDelta.dV, dA = scored.padDelta.dA, dD = scored.padDelta.dD,
            hintFeeling = hint, reason = "vad:" .. tostring(scored.vadQuadrant or scored.affectKind or "affect"),
            worldAgeHours = ctx.worldAgeHours,
        })
    end
    return nil
end

AffordanceSlice.attach(Scorer, cleanTokens, OOD_DOMAIN_WORDS)
Scorer.ScoreBroadcast = BroadcastScorer.ScoreBroadcast

return Scorer
