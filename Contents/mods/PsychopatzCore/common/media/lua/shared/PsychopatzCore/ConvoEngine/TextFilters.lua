-- ConvoEngine: hand-written
-- Shared language filter & smart-number formatting engine in PsychopatzCore.
-- Single source of truth for ProjectHoomans, DynamicTrading, and future mods
-- (Kahlua2-safe Lua 5.1; extensible per language via TextFilters.LangFilters[lang]).

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local okGrammar, Grammar = pcall(require, "PsychopatzCore/Semantics/PsychopatzSemanticEnglishGrammar")
if not okGrammar or type(Grammar) ~= "table" then
    Grammar = PsychopatzCore.Semantics and PsychopatzCore.Semantics.EnglishGrammar or nil
end

local TextFilters = PsychopatzCore.ConvoEngine.TextFilters or {}
PsychopatzCore.ConvoEngine.TextFilters = TextFilters

TextFilters.VERSION = 1
TextFilters.LangFilters = TextFilters.LangFilters or {}

local INVARIANT_PLURALS = {
    dead = true,
    undead = true,
    infected = true,
    people = true,
    folks = true,
    crew = true,
    squad = true,
    ammo = true,
    gear = true,
    supplies = true,
    deer = true,
    fish = true,
    sheep = true,
    species = true,
    police = true,
}

local IRREGULAR_PLURALS = {
    man = "men",
    woman = "women",
    person = "people",
    child = "children",
    knife = "knives",
    life = "lives",
    wife = "wives",
    wolf = "wolves",
    shelf = "shelves",
    leaf = "leaves",
    thief = "thieves",
    loaf = "loaves",
    half = "halves",
    calf = "calves",
    foot = "feet",
    tooth = "teeth",
    goose = "geese",
    mouse = "mice",
    ox = "oxen",
}

local function matchCase(source, replacement)
    if type(source) ~= "string" or source == "" then return replacement end
    local first = string.sub(source, 1, 1)
    if first == string.upper(first) and first ~= string.lower(first) then
        if source == string.upper(source) then
            return string.upper(replacement)
        end
        return string.upper(string.sub(replacement, 1, 1)) .. string.sub(replacement, 2)
    end
    return replacement
end

local function articleForEN(word)
    if Grammar and type(Grammar.Article) == "function" then
        return Grammar.Article(word)
    end
    local lower = string.lower(tostring(word or ""))
    if lower == "" then return "a" end
    local first = string.sub(lower, 1, 1)
    if first == "a" or first == "e" or first == "i" or first == "o" or first == "u" then
        return "an"
    end
    return "a"
end

function TextFilters.PluralizeEN(phrase)
    local text = tostring(phrase or "")
    if text == "" then return "" end
    local lower = string.lower(text)
    if INVARIANT_PLURALS[lower] then return text end
    -- Pluralize the last word in multi-word noun phrases (e.g., "rotting walker", "hunting knife")
    local prefix, last = string.match(text, "^(.-%s+)(%S+)$")
    if not last then prefix, last = "", text end
    local lLast = string.lower(last)
    if INVARIANT_PLURALS[lLast] then return text end
    local irregular = IRREGULAR_PLURALS[lLast]
    if irregular then
        return prefix .. matchCase(last, irregular)
    end
    if string.sub(lLast, -1) == "s" and string.sub(lLast, -2) ~= "ss" then
        return text
    end
    if string.sub(lLast, -2) == "ch" or string.sub(lLast, -2) == "sh"
        or string.sub(lLast, -1) == "x" or string.sub(lLast, -1) == "z"
        or string.sub(lLast, -2) == "ss"
    then
        return prefix .. last .. "es"
    end
    if string.sub(lLast, -1) == "y" then
        local prev = string.sub(lLast, -2, -2)
        if prev ~= "a" and prev ~= "e" and prev ~= "i" and prev ~= "o" and prev ~= "u" then
            return prefix .. string.sub(last, 1, -2) .. "ies"
        end
    end
    return prefix .. last .. "s"
end

function TextFilters.ConjugateEN(verb, isPlural)
    local text = tostring(verb or "")
    if text == "" then return "" end
    if Grammar and type(Grammar.Conjugate) == "function" then
        return Grammar.Conjugate(text, 3, isPlural and "pl" or "sg", "present", "indicative")
    end
    if isPlural then
        if string.lower(text) == "be" then return "are" end
        return text
    end
    local lower = string.lower(text)
    if lower == "be" then return "is" end
    if lower == "have" then return "has" end
    if lower == "do" then return "does" end
    if lower == "go" then return "goes" end
    return text .. "s"
end

function TextFilters.FormatListEN(value, conj, withArticle)
    if type(value) ~= "table" then
        local s = tostring(value or "")
        if s == "" then return "" end
        return withArticle and (articleForEN(s) .. " " .. s) or s
    end
    local items = {}
    for i = 1, #value do
        local s = tostring(value[i] or "")
        s = string.gsub(s, "^%s+", "")
        s = string.gsub(s, "%s+$", "")
        if s ~= "" then
            if withArticle then
                s = articleForEN(s) .. " " .. s
            end
            items[#items + 1] = s
        end
    end
    local n = #items
    if n == 0 then return "" end
    if n == 1 then return items[1] end
    conj = conj or "and"
    if n == 2 then return items[1] .. " " .. conj .. " " .. items[2] end
    return table.concat(items, ", ", 1, n - 1) .. ", " .. conj .. " " .. items[n]
end

function TextFilters.FormatCommas(value)
    local n = tonumber(value)
    if not n then return tostring(value or "") end
    local neg = n < 0
    local absN = math.abs(n)
    local intPart = math.floor(absN)
    local fracPart = absN - intPart
    local s = tostring(intPart)
    local formatted = s
    while true do
        local nextStr, k = string.gsub(formatted, "^(-?%d+)(%d%d%d)", "%1,%2")
        formatted = nextStr
        if k == 0 then break end
    end
    if fracPart > 0.0001 then
        local fracStr = string.format("%.2f", fracPart)
        formatted = formatted .. string.sub(fracStr, 2)
    end
    return neg and ("-" .. formatted) or formatted
end

function TextFilters.FormatApproxEN(value)
    local n = tonumber(value)
    if not n then return tostring(value or "") end
    n = math.floor(n + 0.5)
    if n <= 0 then return "none" end
    if n == 1 then return "one" end
    if n <= 3 then return "a couple" end
    if n <= 6 then return "a few" end
    if n <= 10 then return "several" end
    if n <= 15 then return "about a dozen" end
    return "a whole pack"
end

function TextFilters.FormatCountEN(noun, count)
    local text = tostring(noun or "")
    if text == "" then return "" end
    local n = tonumber(count)
    if not n then return text end
    n = math.floor(n + 0.5)
    if n <= 0 then
        return "no " .. TextFilters.PluralizeEN(text)
    end
    if n == 1 then
        return articleForEN(text) .. " " .. text
    end
    return TextFilters.FormatCommas(n) .. " " .. TextFilters.PluralizeEN(text)
end

local function lookupToken(tokens, key, resolver)
    if type(resolver) == "function" then
        return resolver(tokens, key)
    end
    if type(tokens) ~= "table" or type(key) ~= "string" then return nil end
    if tokens[key] ~= nil then return tokens[key] end
    local cur = tokens
    for seg in string.gmatch(key, "[^%.]+") do
        if type(cur) ~= "table" then return nil end
        cur = cur[seg]
    end
    return cur
end

TextFilters.LangFilters.EN = {
    cap = function(val)
        return (string.gsub(tostring(val or ""), "^([a-z])", string.upper))
    end,
    lower = function(val)
        return (string.gsub(tostring(val or ""), "^([A-Z])", string.lower))
    end,
    a = function(val)
        local text = tostring(val or "")
        if text == "" then return "" end
        return articleForEN(text) .. " " .. text
    end,
    list = function(val) return TextFilters.FormatListEN(val, "and", false) end,
    list_a = function(val) return TextFilters.FormatListEN(val, "and", true) end,
    ["or"] = function(val) return TextFilters.FormatListEN(val, "or", false) end,
    or_a = function(val) return TextFilters.FormatListEN(val, "or", true) end,
    plural = function(val, arg, tokens, resolver)
        if arg and arg ~= "" and type(tokens) == "table" then
            local n = tonumber(lookupToken(tokens, arg, resolver))
            if n == 1 then return tostring(val or "") end
        end
        return TextFilters.PluralizeEN(val)
    end,
    count = function(val, arg, tokens, resolver)
        local n = nil
        if arg and arg ~= "" then
            n = tonumber(arg) or tonumber(lookupToken(tokens, arg, resolver))
        end
        if n == nil then return tostring(val or "") end
        return TextFilters.FormatCountEN(val, n)
    end,
    approx = function(val)
        return TextFilters.FormatApproxEN(val)
    end,
    commas = function(val)
        return TextFilters.FormatCommas(val)
    end,
    money = function(val)
        local n = tonumber(val)
        if not n then return tostring(val or "") end
        return "$" .. TextFilters.FormatCommas(n)
    end,
    verb = function(val, arg, tokens, resolver)
        local isPlural = false
        if arg and arg ~= "" and type(tokens) == "table" then
            local p = tokens[arg .. ".plural"]
            if p == true or tostring(p) == "true" then
                isPlural = true
            else
                local n = tonumber(lookupToken(tokens, arg, resolver))
                if n ~= nil and n ~= 1 then
                    isPlural = true
                end
            end
        end
        return TextFilters.ConjugateEN(val, isPlural)
    end,
}

function TextFilters.Apply(value, filterChain, tokens, lang, resolver)
    local out = value
    if type(filterChain) ~= "string" or filterChain == "" then return tostring(out or "") end
    local pack = TextFilters.LangFilters[string.upper(tostring(lang or "EN"))]
        or TextFilters.LangFilters.EN
    for spec in string.gmatch(filterChain, "[^|]+") do
        local name, arg = string.match(spec, "^([^:]+):?(.*)$")
        local fn = name and pack[name] or nil
        if type(fn) == "function" then
            out = fn(out, arg ~= "" and arg or nil, tokens, resolver)
        end
    end
    return tostring(out or "")
end

return TextFilters
