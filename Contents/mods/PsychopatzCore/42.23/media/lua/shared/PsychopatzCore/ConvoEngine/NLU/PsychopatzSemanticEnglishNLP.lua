-- Modular, data-driven English NLP helper for PsychopatzCore Semantics.
-- Provides shorthand/contraction expansion, elongation collapse, lightweight
-- lemmatization, filler stripping, tone detection, and phonetic skeleton keys.
-- Pure Lua 5.1 / Kahlua2-safe; future language packs plug into NLP.Packs[lang].

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
local NLP = Semantics.EnglishNLP or {}
Semantics.EnglishNLP = NLP

NLP.VERSION = 1
NLP.Packs = NLP.Packs or {}

require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticEnglishNLP_DataEN"
require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticEnglishNLP_Indirect"

local function packFor(lang)
    return NLP.Packs[string.upper(tostring(lang or "EN"))] or NLP.Packs.EN
end

local DOUBLE_LETTER_WORDS = {
    need = true, food = true, keep = true, good = true, look = true, took = true,
    book = true, blood = true, flood = true, sleep = true, feel = true, free = true,
    tree = true, three = true, see = true, seen = true, been = true, deep = true,
    sweep = true, meet = true, feet = true, sweet = true, street = true, sheet = true,
    cool = true, tool = true, pool = true, fool = true, door = true, floor = true,
    poor = true, soon = true, room = true, boot = true, loot = true, root = true,
    foot = true, sorry = true, worry = true, hurry = true, carry = true, all = true,
    call = true, fall = true, hall = true, wall = true, tall = true, small = true,
    ball = true, kill = true, fill = true, hill = true, pill = true, still = true,
    will = true, well = true, tell = true, sell = true, hell = true, bell = true,
    shell = true, smell = true, pull = true, full = true, pass = true, grass = true,
    glass = true, class = true, boss = true, loss = true, cross = true, miss = true,
    kiss = true, less = true, mess = true, bless = true, dress = true, press = true,
    stress = true, guess = true, off = true, stuff = true, better = true, letter = true,
    matter = true, little = true, bottle = true, battle = true, middle = true,
    hammer = true, supply = true, happy = true, pretty = true, follow = true,
    hollow = true, yellow = true, fellow = true, tomorrow = true, ammo = true,
    common = true, cannot = true, gonna = true, wanna = true, gotta = true,
    really = true, actually = true, finally = true, totally = true, bullet = true,
    attack = true, too = true, wood = true, hood = true, stood = true,
}

-- Pure byte-loop check for 3+ consecutive identical ASCII letters.
-- Kahlua2's StringLib.checkCapture has an inverted luaAssert that crashes on
-- pattern backreferences (%1..%9), so never use "(%a)%1%1" in PZ Lua.
function NLP.HasElongation(str)
    if type(str) ~= "string" then return false end
    local len = #str
    if len < 3 then return false end
    local prev = -1
    local run = 0
    for i = 1, len do
        local b = string.byte(str, i)
        local isAlpha = (b >= 65 and b <= 90) or (b >= 97 and b <= 122)
        if isAlpha and b == prev then
            run = run + 1
            if run >= 3 then return true end
        elseif isAlpha then
            prev = b
            run = 1
        else
            prev = -1
            run = 0
        end
    end
    return false
end

-- Collapse 3+ consecutive identical letters: "heyyyyy" -> "hey", "neeever" -> "never",
-- "baaad" -> "bad", "thaaanks" -> "thanks". Preserves valid English double-letter words.
function NLP.CollapseElongation(word)
    word = tostring(word or "")
    if #word < 3 or not NLP.HasElongation(word) then return word, false end
    local out1, out2 = {}, {}
    local prev = nil
    local run = 0
    local changed = false
    for i = 1, #word do
        local ch = string.sub(word, i, i)
        if ch == prev and string.match(ch, "%a") ~= nil then
            run = run + 1
            if run == 2 then
                out2[#out2 + 1] = ch
            else
                changed = true
            end
        else
            prev = ch
            run = 1
            out1[#out1 + 1] = ch
            out2[#out2 + 1] = ch
        end
    end
    if not changed then return word, false end
    local c2 = table.concat(out2)
    local c1 = table.concat(out1)
    if DOUBLE_LETTER_WORDS[string.lower(c2)] then
        return c2, true
    end
    -- Also check if only the elongated run itself collapses to 1 while preserving
    -- non-elongated double letters elsewhere (e.g. "fooollow" -> "follow").
    local hybrid = {}
    local i = 1
    local len = #word
    while i <= len do
        local ch = string.sub(word, i, i)
        local j = i + 1
        if string.match(ch, "%a") ~= nil then
            while j <= len and string.sub(word, j, j) == ch do
                j = j + 1
            end
        end
        local span = j - i
        if span >= 3 then
            hybrid[#hybrid + 1] = ch
        elseif span == 2 then
            hybrid[#hybrid + 1] = ch
            hybrid[#hybrid + 1] = ch
        else
            hybrid[#hybrid + 1] = ch
        end
        i = j
    end
    local chyb = table.concat(hybrid)
    if chyb ~= "" then return chyb, true end
    return c1, true
end

function NLP.ExpandTokens(tokens, lang)
    local pack = packFor(lang)
    local map = pack.shorthand or {}
    local expanded = {}
    local didExpand = false
    local didCollapse = false
    for i = 1, #(tokens or {}) do
        local raw = tostring(tokens[i] or "")
        local w, collapsed = NLP.CollapseElongation(raw)
        if collapsed then didCollapse = true end
        local repl = map[w] or map[raw]
        if type(repl) == "table" then
            didExpand = true
            for j = 1, #repl do
                expanded[#expanded + 1] = repl[j]
            end
        elseif w ~= "" then
            expanded[#expanded + 1] = w
        end
    end
    return expanded, didExpand, didCollapse
end

function NLP.Lemmatize(word, lang)
    local w = string.lower(tostring(word or ""))
    if #w <= 3 then return w end
    local pack = packFor(lang)
    local irr = pack.irregularLemmas and pack.irregularLemmas[w]
    if irr then return irr end
    if #w > 5 and string.sub(w, -3) == "ing" then
        local stem = string.sub(w, 1, -4)
        if #stem >= 3 and string.sub(stem, -1) == string.sub(stem, -2, -2) then
            stem = string.sub(stem, 1, -2)
        end
        return stem
    end
    if #w > 4 and string.sub(w, -3) == "ies" then
        return string.sub(w, 1, -4) .. "y"
    end
    if #w > 4 and string.sub(w, -2) == "ed" and string.sub(w, -3) ~= "eed" then
        local stem = string.sub(w, 1, -3)
        if #stem >= 3 and string.sub(stem, -1) == string.sub(stem, -2, -2) then
            stem = string.sub(stem, 1, -2)
        end
        return stem
    end
    if #w > 4 and (string.sub(w, -3) == "ses" or string.sub(w, -3) == "xes" or string.sub(w, -4) == "ches" or string.sub(w, -4) == "shes") then
        return string.sub(w, 1, -3)
    end
    if #w > 3 and string.sub(w, -1) == "s" and string.sub(w, -2) ~= "ss" and string.sub(w, -2) ~= "us" and string.sub(w, -2) ~= "is" then
        return string.sub(w, 1, -2)
    end
    return w
end

function NLP.LemmatizeTokens(tokens, lang)
    local out = {}
    for i = 1, #(tokens or {}) do
        out[i] = NLP.Lemmatize(tokens[i], lang)
    end
    return out
end

function NLP.StripFillers(tokens, lang)
    local pack = packFor(lang)
    local fillers = pack.fillers or {}
    local out = {}
    for i = 1, #(tokens or {}) do
        local w = tokens[i]
        if not fillers[w] then
            out[#out + 1] = w
        end
    end
    if #out == 0 then return tokens or {} end
    return out
end

local function detectShouting(raw)
    local upper, alpha = 0, 0
    for i = 1, #raw do
        local b = string.byte(raw, i)
        if b >= 65 and b <= 90 then
            upper = upper + 1
            alpha = alpha + 1
        elseif b >= 97 and b <= 122 then
            alpha = alpha + 1
        end
    end
    return alpha >= 6 and (upper / alpha) >= 0.75
end

function NLP.DetectTone(rawText, tokens, lang)
    local pack = packFor(lang)
    local raw = tostring(rawText or "")
    local hasBang = string.find(raw, "!", 1, true) ~= nil
    local hasQuestion = string.find(raw, "?", 1, true) ~= nil
    local isShouting = detectShouting(raw)
    local hostile, urgent, polite, casual, skeptical = 0, 0, 0, 0, 0
    for i = 1, #(tokens or {}) do
        local w = tokens[i]
        if pack.hostileWords and pack.hostileWords[w] then hostile = hostile + 1 end
        if pack.urgentWords and pack.urgentWords[w] then urgent = urgent + 1 end
        if pack.politeWords and pack.politeWords[w] then polite = polite + 1 end
        if pack.casualWords and pack.casualWords[w] then casual = casual + 1 end
        if pack.skepticalWords and pack.skepticalWords[w] then skeptical = skeptical + 1 end
    end
    local lowerRaw = string.lower(raw)
    if string.find(lowerRaw, "get lost", 1, true)
        or string.find(lowerRaw, "none of your business", 1, true)
        or string.find(lowerRaw, "mind your own business", 1, true)
        or string.find(lowerRaw, "who asked", 1, true)
    then
        hostile = hostile + 1
    end
    if hasBang then urgent = urgent + 1 end
    local isRude = hostile > 0 or (isShouting and polite == 0)
    local isPolite = polite > 0 and not isRude
    local isSkeptical = skeptical > 0 and (hasQuestion or hostile == 0)
    local tone = "neutral"
    if isRude then tone = "hostile"
    elseif urgent >= 2 or (urgent >= 1 and hasBang) then tone = "urgent"
    elseif isSkeptical and polite == 0 then tone = "skeptical"
    elseif isPolite then tone = "polite"
    elseif casual > 0 then tone = "casual" end
    return tone, hasQuestion, hasBang, {
        isRude = isRude,
        isShouting = isShouting,
        isPolite = isPolite,
        isSkeptical = isSkeptical,
    }
end

function NLP.ClassifyDialogueAct(tokens, rawText, lang)
    local pack = packFor(lang)
    tokens = type(tokens) == "table" and tokens or {}
    local n = #tokens
    if n == 0 then return nil end
    local first = tokens[1]
    local joined = table.concat(tokens, " ")
    if joined == "never mind" or joined == "forget it" or joined == "cancel" then
        return "DENY"
    end
    if joined == "tell me more" or joined == "what happened" or joined == "go on" or joined == "and then" then
        return "ASK_ELABORATE"
    end
    if joined == "you too" or joined == "same here" or joined == "likewise"
        or joined == "right back at you" or joined == "same to you"
    then
        return "RECIPROCATE"
    end
    if n <= 3 then
        if first == "why" then return "ASK_WHY" end
        if first == "where" then return "ASK_WHERE" end
        if first == "who" then return "ASK_WHO" end
        if pack.confirmWords and pack.confirmWords[first] then return "CONFIRM" end
        if pack.denyWords and pack.denyWords[first] then return "DENY" end
        if pack.thankWords and pack.thankWords[first] then return "THANK" end
        if pack.apologyWords and pack.apologyWords[first] then return "APOLOGIZE" end
        if pack.skepticalWords and pack.skepticalWords[first] then return "CHALLENGE" end
    end
    return nil
end

-- Consonant-skeleton phonetic key for O(1) phonetic fuzzy matching:
-- "medisin" / "medicine" -> "mdsn", "zomby" / "zombie" -> "zmb", "frend" / "friend" -> "frnd".
function NLP.PhoneticKey(word)
    local w = string.lower(tostring(word or ""))
    if #w < 3 then return "" end
    -- Normalize common English phonetic clusters (keep 'sh' distinct from 's'
    -- so weapon-safety words like 'shoot' never collide phonetically with 'stay').
    w = string.gsub(w, "sh", "x")
    w = string.gsub(w, "ph", "f")
    w = string.gsub(w, "ck", "k")
    w = string.gsub(w, "ce", "se")
    w = string.gsub(w, "ci", "si")
    w = string.gsub(w, "cy", "sy")
    w = string.gsub(w, "c", "k")
    w = string.gsub(w, "q", "k")
    w = string.gsub(w, "z", "s")
    w = string.gsub(w, "x", "ks")
    -- Keep first letter, drop interior vowels (a,e,i,o,u,y,h,w), dedupe adjacent consonants
    local first = string.sub(w, 1, 1)
    local out = { first }
    local prev = first
    for i = 2, #w do
        local ch = string.sub(w, i, i)
        if ch ~= "a" and ch ~= "e" and ch ~= "i" and ch ~= "o" and ch ~= "u"
            and ch ~= "y" and ch ~= "h" and ch ~= "w"
            and ch >= "a" and ch <= "z"
            and ch ~= prev
        then
            out[#out + 1] = ch
            prev = ch
        end
    end
    return table.concat(out)
end

function NLP.ExtractQuantity(tokens, lang)
    local pack = packFor(lang)
    local numWords = pack.numberWords or {}
    tokens = type(tokens) == "table" and tokens or {}
    local n = #tokens
    for i = 1, n do
        local w = tokens[i]
        -- Handle "half a dozen" -> 6
        if w == "half" and tokens[i + 1] == "a" and tokens[i + 2] == "dozen" then
            return 6
        end
        local numeric = tonumber(w)
        if numeric and numeric >= 1 and numeric <= 999 and math.floor(numeric) == numeric then
            return numeric
        end
        local mapped = numWords[w]
        if mapped ~= nil then
            -- Avoid false positives on idioms like "one of" or "someone"
            if not (w == "one" and tokens[i + 1] == "of") then
                return mapped
            end
        end
    end
    return nil
end

return NLP
