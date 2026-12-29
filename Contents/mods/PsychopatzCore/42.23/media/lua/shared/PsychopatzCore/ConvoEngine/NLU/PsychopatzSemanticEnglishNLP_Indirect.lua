-- Pure-data EN indirect-speech prefix normalization & litotes valence rules.
-- Strips polite indirect request frames ("any chance you could ...",
-- "mind watching ...", "would you please ...", "could you maybe ...") while
-- preserving rawText and stamping normalized.indirectRequest = true.
-- Pure Lua 5.1 / Kahlua2-safe; zero regex backtracking, zero closures.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
local NLP = Semantics.EnglishNLP or {}
Semantics.EnglishNLP = NLP

-- Ordered longest-first so multi-word polite wrappers strip in one O(n) pass.
NLP.IndirectRequestPrefixes = {
    "i would really appreciate it if you could ",
    "i would appreciate it if you could ",
    "i would appreciate it if you can ",
    "would you mind if i asked you to ",
    "if it is not too much trouble ",
    "if it's not too much trouble ",
    "if its not too much trouble ",
    "is there any chance you could ",
    "is there any chance you can ",
    "is there any chance we could ",
    "is there any chance we can ",
    "i was wondering if you could ",
    "i was wondering if you can ",
    "do you think you could maybe ",
    "any chance you could maybe ",
    "would it be alright if you ",
    "would it be possible to ",
    "was wondering if you could ",
    "was wondering if you can ",
    "do you think you could ",
    "do you think you can ",
    "do you think we could ",
    "do you think we can ",
    "if you would not mind ",
    "if you wouldn't mind ",
    "if you wouldnt mind ",
    "would you be willing to ",
    "could you go ahead and ",
    "would you go ahead and ",
    "when you get a chance ",
    "when you get a minute ",
    "when you get a second ",
    "when you have a second ",
    "when you have a minute ",
    "wondering if you could ",
    "wondering if you can ",
    "any chance you could ",
    "any chance you can ",
    "any chance we could ",
    "any chance we can ",
    "would you be able to ",
    "could you be able to ",
    "can you be able to ",
    "if you do not mind ",
    "if you don't mind ",
    "if you dont mind ",
    "do me a favor and ",
    "do me a solid and ",
    "would you possibly ",
    "could you possibly ",
    "would you please ",
    "could you please ",
    "can you please ",
    "will you please ",
    "would you kindly ",
    "could you kindly ",
    "would you maybe ",
    "could you maybe ",
    "can you maybe ",
    "please could you ",
    "please would you ",
    "please can you ",
    "think you could ",
    "think you can ",
    "could you just ",
    "would you just ",
    "can you just ",
    "be a pal and ",
    "if you could ",
    "if you can ",
}

-- "mind <verb>ing ..." polite frames; only fire when followed by a real -ing verb.
NLP.MindGerundPrefixes = {
    "would you mind ",
    "do you mind ",
    "you mind ",
    "mind ",
}

local GERUND_TO_BASE = {
    watching = "watch", holding = "hold", guarding = "guard", waiting = "wait",
    coming = "come", following = "follow", helping = "help", covering = "cover",
    grabbing = "grab", bringing = "bring", checking = "check", staying = "stay",
    moving = "move", getting = "get", giving = "give", handing = "hand",
    sharing = "share", healing = "heal", patching = "patch", bandaging = "bandage",
    carrying = "carry", looting = "loot", searching = "search", scavenging = "scavenge",
    trading = "trade", taking = "take", dropping = "drop", putting = "put",
    keeping = "keep", backing = "back", looking = "look", sitting = "sit",
    resting = "rest", eating = "eat", drinking = "drink", sleeping = "sleep",
    clearing = "clear", stopping = "stop", leaving = "leave", opening = "open",
    closing = "close", locking = "lock", barricading = "barricade", driving = "drive",
    boarding = "board", leading = "lead", scouting = "scout", patrolling = "patrol",
    defending = "defend", protecting = "protect", telling = "tell", showing = "show",
    giving_me = "give",
}

local BARE_PRONOUN_STOP = {
    it = true, that = true, this = true, me = true, you = true,
    him = true, her = true, them = true, us = true,
}

-- Pure-data EN litotes polarity table (non-destructive marker for NLU & Affect).
NLP.LitotesRules = {
    { phrase = "not half bad",        valence = "positive" },
    { phrase = "not too bad",         valence = "positive" },
    { phrase = "not too shabby",      valence = "positive" },
    { phrase = "not the worst",       valence = "positive" },
    { phrase = "could have been worse", valence = "positive" },
    { phrase = "could be worse",      valence = "positive" },
    { phrase = "nothing to sneeze at", valence = "positive" },
    { phrase = "pretty decent",       valence = "positive" },
    { phrase = "not terrible",        valence = "positive" },
    { phrase = "not awful",           valence = "positive" },
    { phrase = "not shabby",          valence = "positive" },
    { phrase = "not a bad",           valence = "positive" },
    { phrase = "not bad",             valence = "positive" },
    { phrase = "hardly bad",          valence = "positive" },
    { phrase = "no slouch",           valence = "positive" },
    { phrase = "not hopeless",        valence = "positive" },
    { phrase = "not looking great",   valence = "negative" },
    { phrase = "not looking good",    valence = "negative" },
    { phrase = "not exactly safe",    valence = "negative" },
    { phrase = "less than ideal",     valence = "negative" },
    { phrase = "not very good",       valence = "negative" },
    { phrase = "not so good",         valence = "negative" },
    { phrase = "not too good",        valence = "negative" },
    { phrase = "not the best",        valence = "negative" },
    { phrase = "far from safe",       valence = "negative" },
    { phrase = "hardly safe",         valence = "negative" },
    { phrase = "not thrilled",        valence = "negative" },
    { phrase = "not great",           valence = "negative" },
    { phrase = "not ideal",           valence = "negative" },
    { phrase = "not happy",           valence = "negative" },
    { phrase = "not good",            valence = "negative" },
    { phrase = "not safe",            valence = "negative" },
}

local function trimStr(s)
    s = string.gsub(tostring(s or ""), "^%s+", "")
    return string.gsub(s, "%s+$", "")
end

local function hasPhraseBoundary(haystack, needle)
    local padded = " " .. haystack .. " "
    return string.find(padded, " " .. needle .. " ", 1, true) ~= nil
end

local function lemmatizeGerund(word)
    local mapped = GERUND_TO_BASE[word]
    if mapped then return mapped end
    if #word > 5 and string.sub(word, -3) == "ing" then
        local stem = string.sub(word, 1, -4)
        if #stem >= 3 and string.sub(stem, -1) == string.sub(stem, -2, -2) then
            stem = string.sub(stem, 1, -2)
        end
        return stem
    end
    return nil
end

function NLP.DetectLitotes(normText, lang)
    if string.upper(tostring(lang or "EN")) ~= "EN" then return nil end
    local text = trimStr(string.lower(tostring(normText or "")))
    if text == "" then return nil end
    for i = 1, #NLP.LitotesRules do
        local rule = NLP.LitotesRules[i]
        if hasPhraseBoundary(text, rule.phrase) then
            return {
                phrase = rule.phrase,
                valence = rule.valence,
            }
        end
    end
    return nil
end

function NLP.NormalizeIndirectAndLitotes(normText, lang)
    if string.upper(tostring(lang or "EN")) ~= "EN" then
        return normText, false, nil, nil
    end
    local text = trimStr(string.lower(tostring(normText or "")))
    if text == "" then return text, false, nil, nil end

    local litotes = NLP.DetectLitotes(text, lang)
    local stripped = text
    local isIndirect = false
    local matchedPrefix = nil

    -- 1. Try polite indirect-request prefix frames (longest-first).
    for i = 1, #NLP.IndirectRequestPrefixes do
        local p = NLP.IndirectRequestPrefixes[i]
        if string.sub(stripped, 1, #p) == p then
            local rest = trimStr(string.sub(stripped, #p + 1))
            if rest ~= "" and not BARE_PRONOUN_STOP[rest] then
                stripped = rest
                isIndirect = true
                matchedPrefix = trimStr(p)
                break
            end
        end
    end

    -- 2. Try "mind <verb>ing ..." frames (guarded against "mind your own business").
    if not isIndirect then
        for i = 1, #NLP.MindGerundPrefixes do
            local p = NLP.MindGerundPrefixes[i]
            if string.sub(stripped, 1, #p) == p then
                local rest = trimStr(string.sub(stripped, #p + 1))
                local firstWord, tail = string.match(rest, "^(%S+)%s*(.*)$")
                if firstWord then
                    local baseVerb = lemmatizeGerund(firstWord)
                    if baseVerb and baseVerb ~= "" then
                        stripped = (tail and tail ~= "") and (baseVerb .. " " .. tail) or baseVerb
                        isIndirect = true
                        matchedPrefix = trimStr(p)
                        break
                    end
                end
            end
        end
    end

    return stripped, isIndirect, matchedPrefix, litotes
end

return NLP
