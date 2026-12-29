-- Single Linguistic Quantity, Packaging Unit & English Singularization Parser.
-- Serves Gifts, Codeblocks (TRANSFER), Trading, and Autocomplete uniformly.
-- Pure Lua 5.1 / Kahlua2-safe; <= 140 LOC, zero bare table.sort, zero closures.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Quantity = PsychopatzCore.ConvoEngine.NLU.Quantity or {}
PsychopatzCore.ConvoEngine.NLU.Quantity = Quantity
Quantity.VERSION = 1

Quantity.NUMBER_WORDS = {
    a = 1, an = 1, one = 1, two = 2, both = 2, three = 3, four = 4, five = 5,
    six = 6, seven = 7, eight = 8, nine = 9, ten = 10, eleven = 11, twelve = 12,
    thirteen = 13, fourteen = 14, fifteen = 15, sixteen = 16, seventeen = 17,
    eighteen = 18, nineteen = 19, twenty = 20, pair = 2, couple = 2, few = 3, several = 4, dozen = 12,
}
Quantity.UNIT_WORDS = {
    can = "can", cans = "can", box = "box", boxes = "box", pack = "pack", packs = "pack",
    bottle = "bottle", bottles = "bottle", roll = "roll", rolls = "roll", bag = "bag", bags = "bag",
    jar = "jar", jars = "jar", tin = "tin", tins = "tin", carton = "carton", cartons = "carton",
    crate = "crate", crates = "crate", case = "case", cases = "case", round = "round", rounds = "round",
    shell = "shell", shells = "shell",
}
local IRREGULAR = {
    knives = "knife", leaves = "leaf", loaves = "loaf", halves = "half", shelves = "shelf",
    wolves = "wolf", thieves = "thief", axes = "axe", berries = "berry", batteries = "battery",
    supplies = "supply", bandages = "bandage", apples = "apple", bullets = "bullet", pills = "pill",
    matches = "match", watches = "watch", torches = "torch", boxes = "box", glasses = "glass",
    bodies = "body", candies = "candy", cherries = "cherry", zombies = "zombie",
}
local INVARIANT = {
    gas = true, glass = true, grass = true, moss = true, brass = true, compass = true,
    mattress = true, canvas = true, pants = true, jeans = true, shorts = true, scissors = true,
    pliers = true, tweezers = true, clothes = true, meds = true, ammo = true, water = true, food = true,
}
local VOWELS = { a = true, e = true, i = true, o = true, u = true }
local LEAD_DETS = { this = true, these = true, those = true, that = true, the = true, my = true, our = true, extra = true }
local TRAIL_QTY = {
    "half%s+a%s+dozen", "half%s+dozen", "a%s+dozen", "a%s+pair%s+of", "pair%s+of",
    "a%s+couple%s+of", "couple%s+of", "a%s+couple", "a%s+few%s+of", "a%s+few",
    "all%s+of%s+my", "all%s+of%s+the", "all%s+my", "all%s+the", "some%s+of",
}

local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

function Quantity.ParseNumberWord(word)
    local lw = string.lower(trim(word))
    local d = tonumber(lw)
    if d and d >= 1 then return math.floor(d) end
    return Quantity.NUMBER_WORDS[lw]
end

function Quantity.Singularize(word)
    local w = string.lower(trim(word))
    if #w <= 2 or INVARIANT[w] then return w end
    if IRREGULAR[w] then return IRREGULAR[w] end
    if #w >= 4 and string.sub(w, -3) == "ies" and not VOWELS[string.sub(w, -4, -4)] then return string.sub(w, 1, -4) .. "y" end
    local t3, t2 = string.sub(w, -3), string.sub(w, -2)
    if #w >= 4 and (t3 == "ses" or t3 == "xes" or t3 == "zes" or string.sub(w, -4) == "ches" or string.sub(w, -4) == "shes") then return string.sub(w, 1, -3) end
    if #w >= 4 and string.sub(w, -1) == "s" and t2 ~= "ss" and t2 ~= "us" and t2 ~= "is" then return string.sub(w, 1, -2) end
    return w
end

function Quantity.SingularizePhrase(phrase)
    local s = trim(string.lower(tostring(phrase or "")))
    if s == "" then return "" end
    local head, tail = string.match(s, "^(.-)%s+(%S+)$")
    return (head and tail) and (head .. " " .. Quantity.Singularize(tail)) or Quantity.Singularize(s)
end

local function consumeQuantity(tokens, i)
    local w1, w2, w3 = tokens[i], tokens[i + 1], tokens[i + 2]
    if w1 == "half" and w2 == "a" and w3 == "dozen" then return 6, i + 3, true
    elseif w1 == "half" and w2 == "dozen" then return 6, i + 2, true
    elseif w1 == "a" and w2 == "dozen" then return 12, i + 2, true
    elseif w1 == "dozen" then return 12, i + 1, true
    elseif w1 == "a" and (w2 == "pair" or w2 == "couple") then return 2, (w3 == "of") and (i + 3) or (i + 2), true
    elseif w1 == "pair" or w1 == "couple" then return 2, (w2 == "of") and (i + 2) or (i + 1), true
    elseif w1 == "a" and w2 == "few" then return 3, (w3 == "of") and (i + 3) or (i + 2), true
    elseif w1 == "few" then return 3, (w2 == "of") and (i + 2) or (i + 1), true
    elseif w1 == "all" or w1 == "every" or w1 == "everything" then
        local nxt = i + (tokens[i + 1] == "of" and 2 or 1)
        if tokens[nxt] == "the" or tokens[nxt] == "my" or tokens[nxt] == "these" or tokens[nxt] == "those" then nxt = nxt + 1 end
        return "all", nxt, false
    elseif w1 == "some" then return "some", (w2 == "of") and (i + 2) or (i + 1), true end
    local num = Quantity.ParseNumberWord(w1)
    if num then return num, (w2 == "of") and (i + 2) or (i + 1), (w1 == "several") end
    return nil, i, false
end

function Quantity.Parse(rawText)
    local norm = trim(string.lower(tostring(rawText or ""))):gsub("%s+", " ")
    local tokens = {}
    for tok in string.gmatch(norm, "%S+") do tokens[#tokens + 1] = tok end
    local idx = 1
    while idx <= #tokens and LEAD_DETS[tokens[idx]] do idx = idx + 1 end
    local qty, nextIdx, approx = consumeQuantity(tokens, idx)
    while nextIdx <= #tokens and LEAD_DETS[tokens[nextIdx]] do nextIdx = nextIdx + 1 end
    local unit = nil
    if nextIdx + 2 <= #tokens and Quantity.UNIT_WORDS[tokens[nextIdx]] and tokens[nextIdx + 1] == "of" then
        unit = Quantity.UNIT_WORDS[tokens[nextIdx]]
        nextIdx = nextIdx + 2
        while nextIdx <= #tokens and LEAD_DETS[tokens[nextIdx]] do nextIdx = nextIdx + 1 end
    end
    local item = nextIdx <= #tokens and trim(table.concat(tokens, " ", nextIdx, #tokens)) or ""
    local singular = item ~= "" and Quantity.SingularizePhrase(item) or ""
    return {
        quantity = qty, numeric = type(qty) == "number" and qty or nil,
        isAll = qty == "all", approximate = approx == true, hasQuantity = qty ~= nil,
        unit = unit, item = item, singular = singular, stripped = singular ~= "" and singular or item,
    }
end

function Quantity.StripTrailingPrefix(text)
    local t = trim(text)
    if t == "" then return "", nil end
    local lower = string.lower(t)
    local bUnit, uTok = string.match(lower, "^(.-)%s+(%a+%s+of)$")
    if bUnit and uTok and Quantity.UNIT_WORDS[string.match(uTok, "^(%a+)") or ""] then
        local sHead, qTok = Quantity.StripTrailingPrefix(string.sub(t, 1, #bUnit))
        return sHead ~= "" and sHead or trim(string.sub(t, 1, #bUnit)), (qTok and (qTok .. " " .. uTok) or uTok)
    end
    for i = 1, #TRAIL_QTY do
        local before, matched = string.match(lower, "^(.-)%s+(" .. TRAIL_QTY[i] .. ")$")
        if before and matched then return trim(string.sub(t, 1, #before)), matched end
    end
    local beforeW, lastW = string.match(t, "^(.-)%s+(%w+)$")
    if beforeW and lastW then
        local lw = string.lower(lastW)
        if tonumber(lw) ~= nil or Quantity.NUMBER_WORDS[lw] ~= nil or lw == "all" or lw == "some" or lw == "half" or lw == "extra" or lw == "more" then
            return trim(beforeW), lw
        end
    end
    return t, nil
end

return Quantity
