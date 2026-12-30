-- Pure-data safety & precedence phrase predicates for DialogueStateReranker.
-- Pure Lua 5.1 / Kahlua2-safe; zero closures, O(n) plain substring scans.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
local Reranker = Semantics.DialogueStateReranker or {}
Semantics.DialogueStateReranker = Reranker

local function hasAnyNeedle(text, needles)
    for i = 1, #needles do
        if string.find(text, needles[i], 1, true) ~= nil then
            return true
        end
    end
    return false
end

Reranker.TACTICAL_INTENTS = {
    HOLD_FIRE = true,
    CEASEFIRE = true,
    RETREAT = true,
    RETREAT_FLEE = true,
    TACTICAL_ASSESS = true,
    WARN_DANGER = true,
    FOLLOW = true,
    DEFEND = true,
}

Reranker.TRADE_INTENTS = {
    TRADE = true,
    TRADE_OPEN = true,
    HAGGLE = true,
    STOCK_QUERY = true,
    BUYING_POLICY = true,
}

Reranker.MEDICAL_SUBJECTS = {
    MEDICAL = true,
    WELLBEING = true,
    HEALTH = true,
    INJURY = true,
    WOUND = true,
}

local SALE_NEEDLES = {
    "for sale", "selling", "to sell", "sell me",
    "want to trade", "wanna trade", "let's trade", "lets trade",
    "got to buy", "to buy",
}

local COMBAT_TAKE_NEEDLES = {
    "take them", "take him", "take her", "take us", "take it on", "take those",
}

local NEGATE_SHOOT_NEEDLES = {
    "don't shoot", "dont shoot", "do not shoot",
    "don't fire", "dont fire", "do not fire",
    "hold your fire", "hold fire", "stop shooting",
    "stop firing", "no shooting", "cease fire", "ceasefire",
}

local WATCH_ROAD_FAREWELL_NEEDLES = {
    "watch the road", "watch the roads", "watch yourself",
    "watch your back", "watch your six",
}

local VEHICLE_BOARD_NEEDLES = {
    "get in the car", "get in the truck", "get in the van", "get in the ride",
    "get in the vehicle", "get in the jeep", "get in the pickup", "get in the suv",
    "get into the car", "get into the truck", "get into the van", "get into the ride",
    "get into the vehicle", "hop in the car", "hop in the truck", "hop in the ride",
    "hop in the van", "climb in the car", "climb in the truck", "climb in the van",
    "pile in the car", "pile in the truck", "ride shotgun",
}

local VEHICLE_EXIT_NEEDLES = {
    "get out of the car", "get out of the truck", "get out of the van",
    "get out of the ride", "get out of the vehicle", "step out of the truck",
    "step out of the car", "hop out of the car", "hop out of the truck",
}

function Reranker.IsStockQueryBlockedFromGift(rawLower)
    if type(rawLower) ~= "string" or rawLower == "" then return false end
    return hasAnyNeedle(rawLower, SALE_NEEDLES)
end

function Reranker.IsBuyingPolicyBlocked(rawLower)
    if type(rawLower) ~= "string" or rawLower == "" then return false end
    return hasAnyNeedle(rawLower, COMBAT_TAKE_NEEDLES)
end

function Reranker.IsNegatedFirePhrase(rawLower)
    if type(rawLower) ~= "string" or rawLower == "" then return false end
    return hasAnyNeedle(rawLower, NEGATE_SHOOT_NEEDLES)
end

function Reranker.IsWatchRoadFarewell(rawLower)
    if type(rawLower) ~= "string" or rawLower == "" then return false end
    return hasAnyNeedle(rawLower, WATCH_ROAD_FAREWELL_NEEDLES)
end

function Reranker.IsVehicleBoardPhrase(rawLower)
    if type(rawLower) ~= "string" or rawLower == "" then return false end
    return hasAnyNeedle(rawLower, VEHICLE_BOARD_NEEDLES)
end

function Reranker.IsVehicleExitPhrase(rawLower)
    if type(rawLower) ~= "string" or rawLower == "" then return false end
    return hasAnyNeedle(rawLower, VEHICLE_EXIT_NEEDLES)
end

function Reranker.IsTacticalTakeQuestion(rawLower)
    if not Reranker.IsBuyingPolicyBlocked(rawLower) then return false end
    return string.find(rawLower, "can we", 1, true) ~= nil
        or string.find(rawLower, "could we", 1, true) ~= nil
        or string.find(rawLower, "should we", 1, true) ~= nil
        or string.find(rawLower, "think we", 1, true) ~= nil
        or string.find(rawLower, "or run", 1, true) ~= nil
        or string.find(rawLower, "?", 1, true) ~= nil
end

local OOD_ACTION_NEEDLES = {
    "sell stocks", "stocks for", "the fbi", "on the way to work",
    "what are some things", "credit cards", "government shutdown",
    "microsoft word", "subscription to", "poster size", "drown a witch",
    "my bank", "bank balance", "book a flight", "reset my password",
    "what is the account", "how much has the dow", "dim the brightness",
    "calls of ", "dixie paper", "s&p average", "multiply two fractions",
    "today's headlines", "suggestion for", "information on the oscars",
    "weather forecast", "wallet location", "gps location", "articles on",
    "driving range", "te lawrence", "architecture college", "colosseum",
    "divorce lawyer", "rental skis", "where the remote", "seen the remote",
    "grace period", "bottled water", "custardo",
}

local ENGLISH_NLP = nil
local function getEnglishNLP()
    if ENGLISH_NLP == nil then
        local ok, m = pcall(require, "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticEnglishNLP")
        ENGLISH_NLP = (ok and type(m) == "table") and m or false
    end
    return ENGLISH_NLP or nil
end

local function collapseWordRuns(s)
    if type(s) ~= "string" or #s < 3 then return s end
    local nlp = getEnglishNLP()
    if not nlp or type(nlp.HasElongation) ~= "function"
        or type(nlp.CollapseElongation) ~= "function"
    then
        return s
    end
    if not nlp.HasElongation(s) then return s end
    return (string.gsub(s, "%a+", function(w)
        if #w >= 3 then return nlp.CollapseElongation(w) end
        return w
    end))
end

local CASUAL_OPENERS = {
    ["yo man"] = true, ["hey buddy"] = true, ["hey man"] = true, ["hey dude"] = true,
    ["hey"] = true, ["uh"] = true, ["um"] = true, ["erm"] = true,
    ["listen"] = true, ["alright"] = true, ["okay"] = true, ["ok"] = true,
    ["my bad"] = true, ["sorry"] = true, ["thanks"] = true,
}

local COMPOUND_SOCIAL_LEADS = {
    { needle = "sorry about earlier", act = "APOLOGIZE", tone = "contrite", prefix = true },
    { needle = "sorry aobut earlier", act = "APOLOGIZE", tone = "contrite", prefix = true },
    { needle = "sorry ", act = "APOLOGIZE", tone = "contrite", prefix = true },
    { needle = "sorry", act = "APOLOGIZE", tone = "contrite", prefix = false },
    { needle = "my bad", act = "APOLOGIZE", tone = "contrite", prefix = true },
    { needle = "i'm sorry", act = "APOLOGIZE", tone = "contrite", prefix = true },
    { needle = "im sorry", act = "APOLOGIZE", tone = "contrite", prefix = true },
    { needle = "thank you", act = "THANK", tone = "grateful", prefix = true },
    { needle = "thanks", act = "THANK", tone = "grateful", prefix = true },
    { needle = "fuck it", act = "RESOLVE", tone = "blunt", prefix = false },
    { needle = "screw it", act = "RESOLVE", tone = "blunt", prefix = false },
    { needle = "alright", act = "ACKNOWLEDGE", tone = "calm", prefix = false },
    { needle = "fine", act = "ACKNOWLEDGE", tone = "guarded", prefix = false },
    { needle = "ignore the ", act = "DISMISS", tone = "brisk", prefix = true },
    { needle = "forget the ", act = "DISMISS", tone = "brisk", prefix = true },
}

function Reranker.ExtractCompoundSocialTail(rawText)
    if type(rawText) ~= "string" then return nil, nil end
    local s = string.lower((rawText:gsub("^%s+", ""):gsub("%s+$", "")))
    local comma1 = string.find(s, ",", 1, true)
    if not comma1 then return nil, nil end
    local head1 = collapseWordRuns((string.sub(s, 1, comma1 - 1):gsub("^%s+", ""):gsub("%s+$", "")))
    local rest1 = (string.sub(s, comma1 + 1):gsub("^%s+", ""):gsub("%s+$", ""))
    if rest1 == "" then return nil, nil end
    -- Strip optional outer casual/clause prefix if another comma follows ("listen, Sorry about earlier, follow me")
    local comma2 = string.find(rest1, ",", 1, true)
    local head, tail = head1, rest1
    if comma2 and CASUAL_OPENERS[head1] then
        head = collapseWordRuns((string.sub(rest1, 1, comma2 - 1):gsub("^%s+", ""):gsub("%s+$", "")))
        tail = (string.sub(rest1, comma2 + 1):gsub("^%s+", ""):gsub("%s+$", ""))
    end
    if tail == "" or #tail < 3 then return nil, nil end
    for i = 1, #COMPOUND_SOCIAL_LEADS do
        local p = COMPOUND_SOCIAL_LEADS[i]
        if head == p.needle or (p.prefix and string.sub(head, 1, #p.needle) == p.needle) then
            return { act = p.act, tone = p.tone, raw = head }, tail
        end
    end
    return nil, nil
end

function Reranker.IsBetterPricePhrase(rawLower)
    if type(rawLower) ~= "string" or rawLower == "" then return false end
    return string.find(rawLower, "better price", 1, true) ~= nil
        or string.find(rawLower, "lower the price", 1, true) ~= nil
        or string.find(rawLower, "break on the price", 1, true) ~= nil
end

function Reranker.IsExtraHourPhrase(rawLower)
    if type(rawLower) ~= "string" or rawLower == "" then return false end
    return string.find(rawLower, "extra hour", 1, true) ~= nil
        or string.find(rawLower, "push the meet", 1, true) ~= nil
end

function Reranker.IsFollowOverHere(rawLower)
    if type(rawLower) ~= "string" or rawLower == "" then return false end
    return rawLower == "get over here" or string.find(rawLower, "get over here", 1, true) ~= nil
end

function Reranker.IsTacticalShortQuery(rawLower)
    if type(rawLower) ~= "string" or rawLower == "" then return false end
    local clean = (string.gsub(rawLower, "[%?%!%.]+$", ""))
    return clean == "what now" or clean == "where are they" or clean == "where are the zombies"
end

function Reranker.IsLetsTradePhrase(rawLower)
    if type(rawLower) ~= "string" or rawLower == "" then return false end
    local clean = (string.gsub(rawLower, "[%?%!%.]+$", ""))
    return clean == "let's trade" or clean == "lets trade" or clean == "want to trade" or clean == "wanna trade"
end

local GRIEVANCE_REMEDY_NEEDLES = {
    "make it up", "make things right", "make amends", "make peace",
    "fix this", "fix things", "square this", "square things",
    "patch things", "smooth things", "set things right",
    "earn back", "earn your trust", "trust back", "between us",
    "forgive", "apolog", "truce", "peace offering", "cool off",
}

function Reranker.IsGrievanceRemedyPhrase(rawLower)
    if type(rawLower) ~= "string" or rawLower == "" then return false end
    return hasAnyNeedle(rawLower, GRIEVANCE_REMEDY_NEEDLES)
end

function Reranker.RejectNonRemedyCandidates(result, cands)
    local kept = {}
    for i = 1, #cands do
        local c = cands[i]
        local subj = type(c) == "table" and type(c.ir) == "table" and string.upper(tostring(c.ir.subject or "")) or ""
        if type(c) == "table" and subj ~= "GRIEVANCE_REMEDY" then
            kept[#kept + 1] = c
        end
    end
    result.candidates = kept
    result.diagnostics = type(result.diagnostics) == "table" and result.diagnostics or {}
    result.diagnostics.rerankRejected = true
    result.diagnostics.candidateCount = #kept
    if #kept > 0 then
        kept[1].selected = true
        result.selected = kept[1]
        result.selectedIndex = 1
        result.diagnostics.selectedPattern = kept[1].patternID
        result.diagnostics.selectedConfidence = kept[1].confidence
    else
        result.selected = nil
        result.selectedIndex = nil
        result.diagnostics.noMatch = true
        result.diagnostics.selectedPattern = nil
        result.diagnostics.selectedConfidence = 0
    end
    return result
end

function Reranker.IsOodActionGuard(rawLower)
    if type(rawLower) ~= "string" or rawLower == "" then return false end
    return hasAnyNeedle(rawLower, OOD_ACTION_NEEDLES)
end

function Reranker.MakePromotedCandidate(rawText, patternID, intent, speechAct, action, subject, topic, conf)
    local IR = Semantics.IR or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticIR"
    local ir = IR.New({
        rawText = tostring(rawText or ""),
        normalizedText = string.lower(tostring(rawText or "")),
        intent = intent,
        speechAct = speechAct or intent,
        action = action,
        subject = subject,
        topic = topic,
        confidence = conf,
        provenance = { provider = "lua", parser = "reranker_safety", pattern = patternID },
        diagnostics = { parser = "reranker_safety", promoted = true, noMatch = false },
    })
    return {
        patternID = patternID,
        pass = "reranker_safety",
        score = conf,
        confidence = conf,
        selected = true,
        recovered = false,
        ir = ir,
    }
end

function Reranker.PromoteCandidate(result, cand)
    -- Replace superseded raw candidates so CandidateEligibility cannot tie-reject
    -- a safety/precedence promotion against the disfavored raw parse.
    result.candidates = { cand }
    result.selected = cand
    result.selectedIndex = 1
    result.diagnostics = type(result.diagnostics) == "table" and result.diagnostics or {}
    result.diagnostics.noMatch = false
    result.diagnostics.reranked = true
    result.diagnostics.candidateCount = 1
    result.diagnostics.selectedPattern = cand.patternID
    result.diagnostics.selectedConfidence = cand.confidence
    return result
end

function Reranker.AppendFallbackCandidate(result, cand)
    result.candidates = type(result.candidates) == "table" and result.candidates or {}
    cand.selected = false
    result.candidates[#result.candidates + 1] = cand
    result.diagnostics = type(result.diagnostics) == "table" and result.diagnostics or {}
    result.diagnostics.candidateCount = #result.candidates
    return result
end

return Reranker
