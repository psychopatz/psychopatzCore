-- Distilled EN Affective Fallback Scorer & Survival Affordance Matcher (K6-2).
-- Runs ONLY inside TurnPipeline.lua when conf < 0.60, guarded against OOD questions.
-- Pure Lua 5.1 / Kahlua2-safe; <= 250 LOC, < 0.1 ms/turn, zero closures.

local AffectEN = require "PsychopatzCore/Definitions/Lexicons/AffectLexicon_EN"
local AffordancesEN = require "PsychopatzCore/Definitions/Lexicons/SurvivalAffordances_EN"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}
local Scorer = PsychopatzCore.ConvoEngine.NLU.AffectiveFallbackScorer or {}
PsychopatzCore.ConvoEngine.NLU.AffectiveFallbackScorer = Scorer
Scorer.VERSION = 1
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
    for w in string.gmatch(s, "%S+") do
        out[#out + 1] = w
    end
    return out, s
end

-- Returns true if the utterance looks like a factual/task/modern OOD query.
function Scorer.IsGuardedOOD(rawText, tokens)
    local raw = trimLower(rawText)
    if raw == "" then return true end
    if string.find(raw, "?", 1, true) ~= nil then return true end
    for i = 1, #TASK_QUESTION_PREFIXES do
        local p = TASK_QUESTION_PREFIXES[i]
        if string.sub(raw, 1, #p) == p then
            return true
        end
    end
    local toks = tokens
    if type(toks) ~= "table" then
        toks = cleanTokens(raw)
    end
    for i = 1, #toks do
        local w = string.gsub(toks[i], "'", "")
        if OOD_DOMAIN_WORDS[w] then
            return true
        end
    end
    return false
end

-- Matches curated survival symptom phrases ("I'm freezing out here", "I'm bleeding bad").
function Scorer.MatchSurvivalAffordance(rawText, normalized)
    local tokens, clean = cleanTokens(rawText)
    if #tokens < 2 or Scorer.IsGuardedOOD(rawText, tokens) then return nil end
    local entries = AffordancesEN and AffordancesEN.entries or nil
    if type(entries) ~= "table" then return nil end
    local padded = " " .. clean .. " "
    local normPadded = type(normalized) == "table" and type(normalized.normalizedText) == "string"
        and (" " .. string.lower(normalized.normalizedText) .. " ") or nil
    for i = 1, #entries do
        local e = entries[i]
        local needle = " " .. e.phrase .. " "
        if string.find(padded, needle, 1, true) ~= nil
            or (normPadded and string.find(normPadded, needle, 1, true) ~= nil)
        then
            return {
                need = e.need,
                severity = e.severity,
                matchedPhrase = e.phrase,
                source = "survival_affordance",
            }
        end
    end
    return nil
end

-- Scores unseen emotional statements using distilled VADER + GoEmotions lexicon.
function Scorer.Score(rawText, normalized)
    local tokens = cleanTokens(rawText)
    if #tokens < 2 or Scorer.IsGuardedOOD(rawText, tokens) then return nil end

    local valMap = AffectEN and AffectEN.valence or nil
    local cueMap = AffectEN and AffectEN.cue or nil
    local modMap = AffectEN and AffectEN.modifiers or nil
    if type(valMap) ~= "table" then return nil end

    local negSpan = type(normalized) == "table" and type(normalized.negatedSpan) == "table"
        and normalized.negatedSpan or nil
    local litotesVal = type(normalized) == "table" and normalized.litotesValence or nil

    local totalVal = 0.0
    local hitCount = 0
    local cueCounts = {}
    local bestCue, bestCueScore = nil, 0
    local hasPersonal = false
    local contentCount = 0

    for i = 1, #tokens do
        local rawW = tokens[i]
        local w = string.gsub(rawW, "[^a-z]", "")
        if PERSONAL_ANCHORS[rawW] or PERSONAL_ANCHORS[w] then
            hasPersonal = true
        end
        if #w >= 3 then
            contentCount = contentCount + 1
            local v = valMap[w]
            if v ~= nil then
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
                    local lookback = math.max(1, i - 3)
                    for j = lookback, i - 1 do
                        if NEGATION_TOKENS[tokens[j]] then
                            negated = true
                            break
                        end
                    end
                end
                local effV = v * mult
                if negated then effV = -effV * 0.75 end
                totalVal = totalVal + effV
                hitCount = hitCount + 1

                local c = cueMap and cueMap[w] or nil
                if c then
                    if negated then
                        if c == "fear" or c == "despair" or c == "grief" or c == "anger" then
                            c = "relief"
                        elseif c == "warmth" or c == "gratitude" or c == "relief" then
                            c = "despair"
                        end
                    end
                    local nextScore = (cueCounts[c] or 0) + math.abs(effV) + 0.25
                    cueCounts[c] = nextScore
                    if nextScore > bestCueScore then
                        bestCueScore = nextScore
                        bestCue = c
                    end
                end
            end
        end
    end

    if litotesVal == "positive" then
        totalVal = totalVal + 0.60
        hitCount = hitCount + 1
        if not bestCue then bestCue = "relief" end
    elseif litotesVal == "negative" then
        totalVal = totalVal - 0.60
        hitCount = hitCount + 1
        if not bestCue then bestCue = "despair" end
    end

    if hitCount == 0 or contentCount < 2 then return nil end
    if not hasPersonal and hitCount < 2 then return nil end

    local meanVal = totalVal / hitCount
    if meanVal > 1.0 then meanVal = 1.0 elseif meanVal < -1.0 then meanVal = -1.0 end
    local absVal = math.abs(meanVal)
    if absVal < Scorer.VALENCE_THRESHOLD and bestCue == nil then
        return nil
    end

    local kind = bestCue
    if not kind then
        if meanVal <= -0.65 then kind = "despair"
        elseif meanVal < 0 then kind = "grief"
        elseif meanVal >= 0.65 then kind = "warmth"
        else kind = "relief" end
    end
    return {
        affectKind = kind,
        valence = math.floor(meanVal * 1000 + 0.5) / 1000,
        hitCount = hitCount,
        source = "affective_fallback",
    }
end
local BroadcastScorer = require "PsychopatzCore/ConvoEngine/NLU/AffectiveFallbackScorer_Broadcast"
Scorer.ScoreBroadcast = BroadcastScorer.ScoreBroadcast

return Scorer
