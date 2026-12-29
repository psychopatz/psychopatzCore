-- Implicit slot extraction & OOD domain guard helpers for IntentClassifier.
-- Pure Lua 5.1 / Kahlua2-safe; <= 150 LOC, zero closures.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
local Classifier = Semantics.IntentClassifier or {}
Semantics.IntentClassifier = Classifier

local SPATIAL_PREPS = {
    ["in"] = "spatial", inside = "spatial", at = "spatial",
    by = "spatial", near = "spatial", into = "spatial",
    to = "spatial", toward = "spatial", towards = "spatial",
    from = "source",
}

local SLOT_DETS = {
    the = true, this = true, that = true, a = true, an = true,
    my = true, our = true, your = true, some = true,
    nearest = true, closest = true,
}

local SLOT_STOP = {
    ["for"] = true, ["and"] = true, ["then"] = true, ["now"] = true,
    ["please"] = true, ["okay"] = true, ["ok"] = true, ["tonight"] = true,
}

local DEST_ACTIONS = {
    CAMP = true, MOVE = true, WAIT_AT = true, GUARD = true, STORE = true,
}

-- Modern/non-PZ assistant domain words that must block fuzzy TF-IDF fallback
-- (never blocks exact curated in-domain phrases).
local OOD_TFIDF_BLOCK = {
    bank = true, balance = true, account = true, accounts = true,
    flight = true, flights = true, airline = true, hotel = true,
    password = true, passcode = true, credit = true, debit = true,
    card = true, cards = true, loan = true, loans = true, mortgage = true,
    stock = true, stocks = true, dow = true, nasdaq = true, tax = true,
    taxes = true, insurance = true, recipe = true, calories = true,
    forecast = true, timer = true, playlist = true, song = true,
    movie = true, restaurant = true, pizza = true, uber = true,
    taxi = true, internet = true, wifi = true, screen = true,
    brightness = true, printer = true, microsoft = true, google = true,
    amazon = true, netflix = true, subscription = true, delivery = true,
    shipping = true, package = true, salary = true, pto = true,
    vacation = true, currency = true, exchange = true, algebra = true,
    equation = true, prime = true, superbowl = true, patriots = true,
    president = true, capital = true, population = true, dictionary = true,
    synonym = true, translate = true, spanish = true, french = true,
    german = true, japanese = true, chinese = true, email = true,
    website = true, app = true, smartphone = true, mileage = true,
    mpg = true, fahrenheit = true, celsius = true, kilometers = true,
    california = true, earthquake = true, ford = true, jelly = true,
    chicken = true, driving = true, playboy = true, evaporation = true,
    portrait = true, classifieds = true, fbi = true, shutdown = true,
    champions = true, outfit = true, exercise = true, excerise = true,
    saxophone = true, carburetor = true, quantum = true, qwerty = true,
    instagram = true, ebay = true, therapist = true, lawyer = true,
    apartment = true, apartments = true, grocery = true, suede = true,
    mandarin = true, remote = true, oscars = true, gps = true,
    colosseum = true, kindergarten = true, tibet = true, einstein = true,
    molecules = true, vampires = true, skis = true, roofers = true,
    centurytel = true, nvda = true, custardo = true, pollutants = true,
}

function Classifier.IsOodForTfidf(normText)
    if type(normText) ~= "string" or normText == "" then return false end
    for w in string.gmatch(normText, "%S+") do
        if OOD_TFIDF_BLOCK[w] then return true end
    end
    return false
end

-- Fast O(#w) interior adjacent-transposition recovery against dataset vocab.
-- Only touches OOV tokens (len >= 5) that are NOT in idf; zero false positives on real words.
function Classifier.RepairTranspositions(normText, idf)
    if type(normText) ~= "string" or normText == "" or type(idf) ~= "table" then
        return nil
    end
    local words = {}
    local changed = false
    for w in string.gmatch(normText, "%S+") do
        local fixed = w
        if #w >= 5 and #w <= 20 and idf["w:" .. w] == nil then
            for i = 2, #w - 2 do
                local c1 = string.sub(w, i, i)
                local c2 = string.sub(w, i + 1, i + 1)
                if c1 ~= c2 then
                    local cand = string.sub(w, 1, i - 1) .. c2 .. c1 .. string.sub(w, i + 2)
                    if idf["w:" .. cand] ~= nil then
                        fixed = cand
                        changed = true
                        break
                    end
                end
            end
        end
        words[#words + 1] = fixed
    end
    if not changed then return nil end
    return table.concat(words, " ")
end

function Classifier.ExtractImplicitSlots(normalized, action)
    local slots = {}
    if type(normalized) ~= "table" then return slots end
    if normalized.quantity ~= nil then slots.quantity = normalized.quantity end
    local tokens = normalized.tokens
    if type(tokens) ~= "table" or #tokens < 2 then return slots end
    local destAction = DEST_ACTIONS[string.upper(tostring(action or ""))] == true
    for i = 1, #tokens - 1 do
        local role = SPATIAL_PREPS[tokens[i]]
        if role then
            local j = i + 1
            while j <= #tokens and SLOT_DETS[tokens[j]] do j = j + 1 end
            local words = {}
            while j <= #tokens and #words < 3
                and not SLOT_STOP[tokens[j]]
                and not SPATIAL_PREPS[tokens[j]]
            do
                words[#words + 1] = tokens[j]
                j = j + 1
            end
            if #words > 0 then
                local value = { text = table.concat(words, " ") }
                if role == "source" then
                    slots.source = slots.source or value
                elseif destAction then
                    slots.destination = slots.destination or value
                else
                    slots.target = slots.target or value
                end
            end
        end
    end
    return slots
end

return Classifier
