-- Lightweight clause-head Semantic Role Labeling (SRL), scoped negation,
-- factuality (reported/hypothetical/protest), contrast/repair, and sarcasm analyzer.
-- Kahlua2 / Lua 5.1 safe (no bare table.sort, no next(), no hot-path closures).

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local PragmaticRoles = PsychopatzCore.ConvoEngine.NLU.PragmaticRoles or {}
PsychopatzCore.ConvoEngine.NLU.PragmaticRoles = PragmaticRoles
local EnglishNLP = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticEnglishNLP"

local CASUAL_LEAD_PREFIXES = {
    "yo man", "hey buddy", "hey man", "hey dude", "hey", "uh", "um", "erm",
    "listen", "alright", "okay", "ok", "well", "look",
}

local function collapseWords(s)
    if type(s) ~= "string" or #s < 3
        or not EnglishNLP or type(EnglishNLP.HasElongation) ~= "function"
        or type(EnglishNLP.CollapseElongation) ~= "function"
        or not EnglishNLP.HasElongation(s)
    then
        return s
    end
    return (string.gsub(s, "%a+", function(w)
        if #w >= 3 then
            local c = EnglishNLP.CollapseElongation(w)
            return c
        end
        return w
    end))
end

local function stripLeadingCasualPrefix(s)
    if type(s) ~= "string" then return s end
    local commaIdx = string.find(s, ",", 1, true)
    if not commaIdx or commaIdx < 2 then return s end
    local head = string.gsub(string.sub(s, 1, commaIdx - 1), "^%s+", "")
    head = string.gsub(head, "%s+$", "")
    local tail = string.gsub(string.sub(s, commaIdx + 1), "^%s+", "")
    if tail == "" then return s end
    for i = 1, #CASUAL_LEAD_PREFIXES do
        if head == CASUAL_LEAD_PREFIXES[i] then
            return tail
        end
    end
    return s
end

local function trimLower(s)
    if type(s) ~= "string" then return "" end
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    s = string.gsub(s, "%s+", " ")
    return string.lower(s)
end

local function stripPunct(s)
    s = string.gsub(s, "[%.%!%?%:%;]+", " ")
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    s = string.gsub(s, "%s+", " ")
    return s
end

local function tokenize(s)
    local out = {}
    local noComma = string.gsub(s, ",", " ")
    for w in string.gmatch(noComma, "%S+") do
        out[#out + 1] = w
    end
    return out
end

local LISTENER_KIN = {
    ["mom"] = true, ["mother"] = true, ["dad"] = true, ["father"] = true,
    ["sister"] = true, ["brother"] = true, ["wife"] = true, ["husband"] = true,
    ["girlfriend"] = true, ["boyfriend"] = true, ["family"] = true, ["kids"] = true,
    ["dog"] = true, ["mate"] = true, ["friend"] = true,
}

local THIRD_PARTY_PRONOUNS = {
    ["he"] = "he", ["he's"] = "he", ["hes"] = "he", ["him"] = "he", ["his"] = "he",
    ["she"] = "she", ["she's"] = "she", ["shes"] = "she", ["her"] = "she", ["hers"] = "she",
    ["they"] = "they", ["they're"] = "they", ["theyre"] = "they", ["them"] = "they", ["their"] = "they",
}

local function detectContrast(text)
    if string.find(text, "not you%s*$") ~= nil then
        return "REPAIR_NOT_YOU"
    end
    if string.find(text, "just kidding") ~= nil
        or string.find(text, "just joking") ~= nil
        or string.find(text, "i'?m joking") ~= nil
        or string.find(text, "im joking") ~= nil
        or string.find(text, "j/k") ~= nil
    then
        return "REPAIR_JOKE"
    end
    if string.find(text, ",%s*sorry%s*$") ~= nil
        or string.find(text, ",%s*my bad%s*$") ~= nil
    then
        return "REPAIR_SORRY"
    end
    return nil
end

local function splitMainAndAdjuncts(text)
    -- Strip trailing comma repair clauses first
    local base = text
    local adjuncts = {}
    local commaIdx = string.find(base, ",", 1, true)
    if commaIdx then
        local tail = trimLower(string.sub(base, commaIdx + 1))
        if tail ~= "" then
            adjuncts[#adjuncts + 1] = tail
        end
        base = trimLower(string.sub(base, 1, commaIdx - 1))
    end
    -- Split subordinate adjunct introduced by "for", "because", "when", "since", "after", "while", "before"
    local markers = { " for ", " because ", " when ", " since ", " after ", " while ", " before " }
    local bestIdx = nil
    for i = 1, #markers do
        local pos = string.find(base, markers[i], 1, true)
        if pos and pos > 3 and (bestIdx == nil or pos < bestIdx) then
            bestIdx = pos
        end
    end
    if bestIdx then
        adjuncts[#adjuncts + 1] = trimLower(string.sub(base, bestIdx + 1))
        base = trimLower(string.sub(base, 1, bestIdx - 1))
    end
    return stripPunct(base), adjuncts
end

local function detectFactuality(clean)
    local stripped = clean
    stripped = string.gsub(stripped, "^yo man,%s*", "")
    stripped = string.gsub(stripped, "^hey buddy,%s*", "")
    stripped = string.gsub(stripped, "^hey,%s*", "")
    stripped = string.gsub(stripped, "^sorry,%s*", "")
    stripped = string.gsub(stripped, "^my bad,%s*", "")
    stripped = string.gsub(stripped, "^alright,%s*", "")
    stripped = string.gsub(stripped, "^okay,%s*", "")
    stripped = string.gsub(stripped, "^listen,%s*", "")
    stripped = string.gsub(stripped, "^uh,%s*", "")
    stripped = string.gsub(stripped, "^um,%s*", "")
    if string.find(stripped, "^don'?t call me ") ~= nil
        or string.find(stripped, "^do not call me ") ~= nil
        or string.find(stripped, "^stop calling me ") ~= nil
        or string.find(stripped, "^quit calling me ") ~= nil
    then
        return "PROTEST"
    end
    if string.find(stripped, "^he called you ") ~= nil
        or string.find(stripped, "^she called you ") ~= nil
        or string.find(stripped, "^they called you ") ~= nil
        or string.find(stripped, "^he said you") ~= nil
        or string.find(stripped, "^she said you") ~= nil
        or string.find(stripped, "^they said you") ~= nil
        or string.find(stripped, "^someone called you ") ~= nil
        or string.find(stripped, "^somebody called you ") ~= nil
        or string.find(stripped, "^heard someone ") ~= nil
        or string.find(stripped, "^i heard someone ") ~= nil
        or string.find(stripped, "^herad someone ") ~= nil
        or string.find(stripped, "^heard somebody ") ~= nil
        or string.find(stripped, "^someone said you") ~= nil
        or string.find(stripped, "^they told me you") ~= nil
        or string.find(stripped, "^he told me you") ~= nil
        or string.find(stripped, "^she told me you") ~= nil
        or string.find(stripped, "^not saying you'?re ") ~= nil
        or string.find(stripped, "^not saying youre ") ~= nil
        or string.find(stripped, "^i'?m not saying you") ~= nil
        or string.find(stripped, "^im not saying you") ~= nil
    then
        return "REPORTED"
    end
    if string.find(stripped, "^if i ") ~= nil
        or string.find(stripped, "^if you ") ~= nil
        or string.find(stripped, "^if we ") ~= nil
        or string.find(stripped, "^imagine if ") ~= nil
        or string.find(stripped, "^suppose ") ~= nil
    then
        return "HYPOTHETICAL"
    end
    return "ASSERTED"
end

local function detectSarcasm(clean)
    return string.find(clean, "^real smart%f[%A]") ~= nil
        or string.find(clean, "^nice job genius%f[%A]") ~= nil
        or string.find(clean, "^good job genius%f[%A]") ~= nil
        or string.find(clean, "^thanks for nothing%f[%A]") ~= nil
        or string.find(clean, "^yeah right%f[%A]") ~= nil
        or string.find(clean, "^oh great%f[%A]") ~= nil
        or string.find(clean, "^oh brilliant%f[%A]") ~= nil
        or string.find(clean, "^way to go genius%f[%A]") ~= nil
        or string.find(clean, "^smooth move%f[%A]") ~= nil
end

local function detectThirdPartyPronoun(tokens)
    for i = 1, #tokens do
        local p = THIRD_PARTY_PRONOUNS[tokens[i]]
        if p then return p end
    end
    return nil
end

local function extractWorldComplaintTarget(mainClause)
    local target = string.match(mainClause, "^fuck this (.+)$")
        or string.match(mainClause, "^fuck these (.+)$")
        or string.match(mainClause, "^fuck that (.+)$")
        or string.match(mainClause, "^fuck the (.+)$")
        or string.match(mainClause, "^damn this (.+)$")
        or string.match(mainClause, "^damn these (.+)$")
        or string.match(mainClause, "^goddamn this (.+)$")
        or string.match(mainClause, "^this goddamn (.+)$")
        or string.match(mainClause, "^this fucking (.+)$")
        or string.match(mainClause, "^these fucking (.+)$")
        or string.match(mainClause, "^i fucking hate this (.+)$")
        or string.match(mainClause, "^i fucking hate these (.+)$")
        or string.match(mainClause, "^i hate this fucking (.+)$")
        or string.match(mainClause, "^i hate these fucking (.+)$")
    if target and target ~= "" and not string.find(target, "^you%f[%A]") and target ~= "guy" then
        return stripPunct(target)
    end
    return nil
end

local function hasSecondPersonObject(tokens)
    for i = 1, #tokens do
        local w = tokens[i]
        if w == "you" or w == "u" or w == "yourself" then
            return "LISTENER"
        end
        if w == "your" and i < #tokens then
            local nextW = tokens[i + 1]
            if LISTENER_KIN[nextW] then
                return "LISTENER_KIN"
            end
            return "LISTENER"
        end
    end
    return nil
end

local function detectSubjectAndTarget(mainClause, tokens, complaintTarget)
    if complaintTarget then
        return "SELF", "WORLD"
    end
    local first = tokens[1] or ""
    local second = tokens[2] or ""
    -- Leading 1st-person subject
    if first == "i'm" or first == "im" or (first == "i" and (second == "am" or second == "feel" or second == "was")) then
        local obj = hasSecondPersonObject(tokens)
        if obj then
            return "SELF", obj
        end
        return "SELF", "SELF"
    end
    if first == "i" or first == "i'd" or first == "id" or first == "i've" or first == "ive" then
        local obj = hasSecondPersonObject(tokens)
        if obj then return "SELF", obj end
        return "SELF", "NONE"
    end
    -- Leading 2nd-person subject
    if first == "you" or first == "you're" or first == "youre" or first == "u" or first == "your" then
        return "LISTENER", "LISTENER"
    end
    -- Leading 3rd-person subject (gossip / talking about someone else)
    if THIRD_PARTY_PRONOUNS[first] then
        return "THIRD_PARTY", "THIRD_PARTY"
    end
    if (first == "that" or first == "this") and (second == "guy" or second == "dude" or second == "bastard" or second == "woman" or second == "man" or second == "jerk") then
        return "THIRD_PARTY", "THIRD_PARTY"
    end
    -- Any remaining 2nd-person target
    local obj = hasSecondPersonObject(tokens)
    if obj then
        return "NONE", obj
    end
    return "NONE", "NONE"
end

local function detectScopedNegation(tokens)
    local limit = math.min(#tokens, 5)
    for i = 1, limit do
        local w = tokens[i]
        if w == "not" or w == "never" or w == "ain't" or w == "aint" or w == "aren't" or w == "arent" or w == "isn't" or w == "isnt" then
            return true
        end
    end
    return false
end

function PragmaticRoles.Analyze(rawText)
    local lowered = collapseWords(trimLower(rawText))
    local contrast = detectContrast(lowered)
    local strippedLead = stripLeadingCasualPrefix(lowered)
    local mainClause, adjuncts = splitMainAndAdjuncts(strippedLead)
    local clean = stripPunct(strippedLead)
    local mainTokens = tokenize(mainClause)
    local allTokens = tokenize(clean)
    local factuality = detectFactuality(clean)
    local sarcasm = detectSarcasm(clean)
    local complaintTarget = extractWorldComplaintTarget(mainClause)
    local subject, target = detectSubjectAndTarget(mainClause, mainTokens, complaintTarget)
    local negated = detectScopedNegation(mainTokens)
    local thirdPartyPronoun = detectThirdPartyPronoun(mainTokens)
    return {
        raw = rawText,
        clean = clean,
        mainClause = mainClause,
        adjuncts = adjuncts,
        tokens = mainTokens,
        allTokens = allTokens,
        subject = subject,
        target = target,
        negated = negated,
        factuality = factuality,
        contrast = contrast,
        sarcasm = sarcasm,
        complaintTarget = complaintTarget,
        thirdPartyPronoun = thirdPartyPronoun,
    }
end

return PragmaticRoles
