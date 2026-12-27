-- PsychopatzSemanticAutocomplete_Items: MarketSense-backed item & category
-- autocomplete and fuzzy autocorrect source for PsychopatzCore ConvoEngine.
-- Shared across DynamicTrading, ProjectHoomans, and any addon using Core NLU.
-- Kahlua2-safe Lua 5.1 (bounded vocabulary index, zero per-keystroke catalog scans).

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local ItemMatcher = require "PsychopatzCore/Inventory/PsychopatzInventoryItemMatcher"
local Semantics = PsychopatzCore.ConvoEngine.NLU
local Autocomplete = Semantics.Autocomplete
if not Autocomplete or type(Autocomplete.RegisterSource) ~= "function" then
    return
end

local PLAYER_ITEM_STEMS = {
    "here have", "here, have", "take this", "give you",
    "have some", "peace offering", "do you buy", "want my",
    "here is", "here's", "heres", "have this", "sell you",
}

local CATEGORY_TERMS = {
    "food", "medical", "meds", "bandages", "antibiotics",
    "weapons", "guns", "firearms", "ammo", "bullets",
    "tools", "clothing", "clothes", "armor", "winter",
    "bags", "backpack", "books", "magazines",
    "drinks", "water", "alcohol", "whiskey", "wine", "beer",
    "cigarettes", "smokes", "fuel", "gas", "battery", "generator",
    "electronics", "building", "nails", "supplies",
}

local ITEM_QUERY_STEMS = {
    "do you have", "got any", "have any", "have a", "have an",
    "selling any", "do you sell", "are you selling",
    "are you buying", "will you buy", "do you buy", "buying any",
    "want to buy", "looking for", "need any", "want any",
    "how much for", "price of", "what food", "what meds",
    "what weapons", "what tools", "what ammo", "what gear",
}

local cache = {
    revision = -1,
    namesByP1 = {},
    allNames = {},
}

local function normalizeTerm(s)
    local t = string.lower(tostring(s or ""))
    t = t:gsub("^%s+", ""):gsub("%s+$", "")
    t = t:gsub("%s+", " ")
    return t
end

local function ensureMarketSenseVocab()
    local ms = _G.MarketSense
    local reg = ms and ms.ItemsRegistry or nil
    local catalog = reg and reg.state and reg.state.catalog or nil
    if type(catalog) ~= "table" or type(catalog.items) ~= "table" then
        return cache
    end
    local rev = tonumber(catalog.revision) or tonumber(catalog.total) or 1
    if cache.revision == rev and #cache.allNames > 0 then
        return cache
    end

    local namesByP1 = {}
    local allNames = {}
    local seen = {}
    local maxItems = 1200

    for fullType, entry in pairs(catalog.items) do
        if #allNames >= maxItems then break end
        local rawName = type(entry) == "table" and (entry.displayName or entry.name) or nil
        if (not rawName or rawName == "") and type(fullType) == "string" then
            rawName = string.gsub(fullType, "^[^%.]+%.", "")
        end
        local norm = normalizeTerm(rawName)
        if #norm >= 3 and #norm <= 28 and not seen[norm] and string.match(norm, "^[%a]") then
            seen[norm] = true
            allNames[#allNames + 1] = norm
            local p1 = string.sub(norm, 1, 1)
            local bucket = namesByP1[p1]
            if not bucket then
                bucket = {}
                namesByP1[p1] = bucket
            end
            if #bucket < 220 then
                bucket[#bucket + 1] = norm
            end
        end
    end

    cache.revision = rev
    cache.namesByP1 = namesByP1
    cache.allNames = allNames
    return cache
end

local function matchesItemQueryStem(lowerTrimmed)
    for i = 1, #ITEM_QUERY_STEMS do
        if string.find(lowerTrimmed, ITEM_QUERY_STEMS[i], 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function suggestMarketSenseItems(ctx)
    if type(ctx) ~= "table" then return end
    local lastWord = tostring(ctx.lastWord or "")
    if #lastWord < 2 then return end

    local active = ctx.expectsItemSlot == true or matchesItemQueryStem(tostring(ctx.lowerTrimmed or ""))
    if not active then return end

    local head = tostring(ctx.headBeforeWord or "")
    local propose = ctx.propose
    local editDist = ctx.editDist
    if type(propose) ~= "function" then return end

    local added = 0
    local maxAdded = 5

    -- 1. Category & everyday survival terms (prefix + fuzzy autocorrect)
    for i = 1, #CATEGORY_TERMS do
        if added >= maxAdded then break end
        local term = CATEGORY_TERMS[i]
        if term ~= lastWord then
            if string.sub(term, 1, #lastWord) == lastWord then
                propose(term, head .. term, "item", 0.10)
                added = added + 1
            elseif #lastWord >= 3 and type(editDist) == "function" then
                local maxD = (#lastWord >= 5 and #term >= 5) and 2 or 1
                if math.abs(#term - #lastWord) <= maxD then
                    local d = editDist(lastWord, term, maxD)
                    if d and d <= maxD then
                        propose(term, head .. term, "autocorrect", 0.08 - d * 0.02)
                        added = added + 1
                    end
                end
            end
        end
    end

    -- 2. Live MarketSense item display names (vanilla + modded)
    local vocab = ensureMarketSenseVocab()
    local p1 = string.sub(lastWord, 1, 1)
    local bucket = vocab.namesByP1[p1] or {}
    for i = 1, #bucket do
        if added >= maxAdded then break end
        local name = bucket[i]
        if name ~= lastWord then
            if string.sub(name, 1, #lastWord) == lastWord then
                propose(name, head .. name, "item", 0.09)
                added = added + 1
            elseif #lastWord >= 4 and type(editDist) == "function" then
                local firstWord = string.match(name, "^(%S+)") or name
                local maxD = (#lastWord >= 5 and #firstWord >= 5) and 2 or 1
                if math.abs(#firstWord - #lastWord) <= maxD then
                    local d = editDist(lastWord, firstWord, maxD)
                    if d and d <= maxD then
                        propose(name, head .. name, "autocorrect", 0.07 - d * 0.02)
                        added = added + 1
                    end
                end
            end
        end
    end
end

local function matchesPlayerItemStem(lowerTrimmed)
    local cleaned = string.gsub(lowerTrimmed, "'", "")
    for i = 1, #PLAYER_ITEM_STEMS do
        if string.find(cleaned, PLAYER_ITEM_STEMS[i], 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function suggestPlayerInventoryItems(ctx)
    if type(ctx) ~= "table" then return end
    local lowerTrimmed = tostring(ctx.lowerTrimmed or "")
    local focus = ctx.itemFocus or "either"
    local active = focus == "player" or matchesPlayerItemStem(lowerTrimmed)
    if not active then return end

    local opts = type(ctx.options) == "table" and ctx.options or {}
    local player = opts.player or (type(getSpecificPlayer) == "function" and getSpecificPlayer(0) or nil)
    if not player then return end

    local lastWord = tostring(ctx.lastWord or "")
    local head = tostring(ctx.headBeforeWord or "")
    local propose = ctx.propose
    if type(propose) ~= "function" then return end

    local suggestions = ItemMatcher.SuggestCompletions(player, lastWord, { limit = 6 })
    for i = 1, #suggestions do
        local s = suggestions[i]
        local boost = s.kind == "autocorrect" and 0.18 or 0.22
        propose(s.label, head .. s.completion, s.kind, boost)
    end
end

Autocomplete.RegisterSource("core.player_inventory_items", suggestPlayerInventoryItems, 85)
Autocomplete.RegisterSource("core.marketsense_items", suggestMarketSenseItems, 40)
