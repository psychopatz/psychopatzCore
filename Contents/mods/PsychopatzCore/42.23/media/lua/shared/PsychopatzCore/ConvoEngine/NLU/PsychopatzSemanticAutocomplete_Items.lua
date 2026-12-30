-- PsychopatzSemanticAutocomplete_Items: MarketSense-backed item, live trader stock,
-- PZ shorthand slot, and fuzzy autocorrect source for PsychopatzCore ConvoEngine.
-- Shared across DynamicTrading, ProjectHoomans, and any addon using Core NLU.
-- Scales to 8,000+ vanilla & modded MarketSense items via 2-char prefix buckets
-- (zero 1200-item truncation cliff, zero per-keystroke full catalog scans).
-- Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local ItemMatcher = require "PsychopatzCore/Inventory/PsychopatzInventoryItemMatcher"
local Semantics = PsychopatzCore.ConvoEngine.NLU
local Autocomplete = Semantics.Autocomplete
if not Autocomplete or type(Autocomplete.RegisterSource) ~= "function" then
    return
end
local Internal = Autocomplete.Internal or {}
Autocomplete.Internal = Internal

local _slotsMod = nil
local function getCommerceSlots()
    if _slotsMod ~= nil then return _slotsMod or nil end
    local ok, mod = pcall(require, "PsychopatzCore/Definitions/Lexicons/TradeCommerceSlots_EN")
    _slotsMod = (ok and type(mod) == "table") and mod or false
    return _slotsMod or nil
end

local PLAYER_ITEM_STEMS = {
    "here have", "here, have", "take this", "give you",
    "have some", "peace offering", "do you buy", "want my",
    "here is", "here's", "heres", "have this", "sell you",
    "swap ", "swap my ", "trade my ", "offload ",
    "what will you give for ", "where pays best for ",
}

local CATEGORY_TERMS = {
    "food", "medical", "meds", "bandages", "antibiotics",
    "weapons", "guns", "firearms", "ammo", "bullets",
    "tools", "clothing", "clothes", "armor", "winter",
    "bags", "backpack", "books", "magazines",
    "drinks", "water", "alcohol", "whiskey", "wine", "beer",
    "cigarettes", "smokes", "fuel", "gas", "battery", "generator",
    "electronics", "building", "nails", "supplies", "propane",
    "sledgehammer", "crowbar", "buckshot", "cooler", "tarp",
}

local ITEM_QUERY_STEMS = {
    "do you have", "got any", "have any", "have a", "have an",
    "selling any", "do you sell", "are you selling",
    "are you buying", "will you buy", "do you buy", "buying any",
    "want to buy", "looking for", "need any", "want any",
    "how much for", "price of", "what food", "what meds",
    "what weapons", "what tools", "what ammo", "what gear",
    "what items", "what do you sell", "hold ", "save ",
    "keep an eye out for ", "look out for ", "swap ", "trade my ",
    "why are ", "where pays best for ", "refill ", "cheapest ",
    "best ", "source ", "find me ", "top off ",
}

local cache = {
    revision = -1,
    totalCount = -1,
    namesByP2 = {},
    namesByP1Len = {},
    slotByP1 = nil,
}

local function normalizeTerm(s)
    local t = string.lower(tostring(s or ""))
    t = t:gsub("^%s+", ""):gsub("%s+$", "")
    t = t:gsub("%s+", " ")
    return t
end

local function resetItemsCache()
    cache.revision = -1
    cache.totalCount = -1
    cache.namesByP2 = {}
    cache.namesByP1Len = {}
end
Internal.ResetItemsCache = resetItemsCache

local function ensureSlotIndex()
    if cache.slotByP1 ~= nil then return cache.slotByP1 end
    local byP1 = {}
    local slots = getCommerceSlots()
    local list = slots and slots.ALL_ALIASES or nil
    if type(list) == "table" then
        for i = 1, #list do
            local term = list[i]
            if type(term) == "string" and #term >= 2 then
                local p1 = string.sub(term, 1, 1)
                local b = byP1[p1]
                if not b then b = {}; byP1[p1] = b end
                b[#b + 1] = term
            end
        end
    end
    cache.slotByP1 = byP1
    return byP1
end

local function ensureMarketSenseVocab()
    local ms = _G.MarketSense
    local reg = ms and ms.ItemsRegistry or nil
    local catalog = reg and reg.state and reg.state.catalog or nil
    if type(catalog) ~= "table" or type(catalog.items) ~= "table" then
        return cache
    end
    local rev = tonumber(catalog.revision) or tonumber(catalog.total) or 1
    local declaredTotal = tonumber(catalog.total) or -1
    if cache.revision == rev and cache.totalCount == declaredTotal and cache.indexedCount and cache.indexedCount > 0 then
        return cache
    end

    local namesByP2 = {}
    local namesByP1Len = {}
    local seen = {}
    local indexed = 0

    for fullType, entry in pairs(catalog.items) do
        local rawName = type(entry) == "table" and (entry.displayName or entry.name) or nil
        if (not rawName or rawName == "") and type(fullType) == "string" then
            rawName = string.gsub(fullType, "^[^%.]+%.", "")
        end
        local norm = normalizeTerm(rawName)
        if #norm >= 3 and #norm <= 34 and not seen[norm] and string.match(norm, "^[%a%d]") then
            seen[norm] = true
            indexed = indexed + 1
            local p2 = string.sub(norm, 1, 2)
            local b2 = namesByP2[p2]
            if not b2 then
                b2 = {}
                namesByP2[p2] = b2
            end
            b2[#b2 + 1] = norm

            local firstWord = string.match(norm, "^(%S+)") or norm
            local p1 = string.sub(firstWord, 1, 1)
            local lenKey = p1 .. ":" .. tostring(#firstWord)
            local bl = namesByP1Len[lenKey]
            if not bl then
                bl = {}
                namesByP1Len[lenKey] = bl
            end
            if #bl < 64 then
                bl[#bl + 1] = norm
            end
        end
    end

    cache.revision = rev
    cache.totalCount = declaredTotal
    cache.indexedCount = indexed
    cache.namesByP2 = namesByP2
    cache.namesByP1Len = namesByP1Len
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

local function proposeNpcStock(ctx, lastWord, head, propose, editDist, maxAdded)
    if type(Autocomplete.CollectNpcInventoryItems) ~= "function" then return 0 end
    local items = Autocomplete.CollectNpcInventoryItems(ctx.options)
    if type(items) ~= "table" or #items == 0 then return 0 end
    local added = 0
    for i = 1, #items do
        if added >= maxAdded then break end
        local raw = tostring(items[i] or "")
        local low = normalizeTerm(raw)
        if low ~= "" and low ~= lastWord then
            if string.sub(low, 1, #lastWord) == lastWord then
                propose(raw, head .. low, "npc_inventory", 0.24)
                added = added + 1
            elseif string.find(low, lastWord, 1, true) ~= nil then
                propose(raw, head .. low, "npc_inventory", 0.19)
                added = added + 1
            elseif #lastWord >= 3 and type(editDist) == "function" then
                local fw = string.match(low, "^(%S+)") or low
                local maxD = (#lastWord >= 5 and #fw >= 5) and 2 or 1
                local d = editDist(lastWord, fw, maxD)
                if d and d <= maxD then
                    propose(raw, head .. low, "npc_inventory", 0.16 - d * 0.02)
                    added = added + 1
                end
            end
        end
    end
    return added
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

    local maxAdded = 6
    -- 1. Live NPC stock first (dtcommon.trader_stock & any registered NPC inventory provider)
    local added = proposeNpcStock(ctx, lastWord, head, propose, editDist, 3)

    -- 2. Compiled PZ 1993 shorthand & category aliases (TradeCommerceSlots_EN)
    local slotByP1 = ensureSlotIndex()
    local p1 = string.sub(lastWord, 1, 1)
    local slotBucket = slotByP1[p1]
    if type(slotBucket) == "table" then
        for i = 1, #slotBucket do
            if added >= maxAdded then break end
            local term = slotBucket[i]
            if term ~= lastWord then
                if string.sub(term, 1, #lastWord) == lastWord then
                    propose(term, head .. term, "item", 0.14)
                    added = added + 1
                elseif #lastWord >= 3 and type(editDist) == "function" then
                    local fw = string.match(term, "^(%S+)") or term
                    local maxD = (#lastWord >= 5 and #fw >= 5) and 2 or 1
                    if math.abs(#fw - #lastWord) <= maxD then
                        local d = editDist(lastWord, fw, maxD)
                        if d and d <= maxD then
                            propose(term, head .. term, "autocorrect", 0.10 - d * 0.02)
                            added = added + 1
                        end
                    end
                end
            end
        end
    end

    -- 3. Everyday survival category terms (prefix + fuzzy autocorrect)
    for i = 1, #CATEGORY_TERMS do
        if added >= maxAdded then break end
        local term = CATEGORY_TERMS[i]
        if term ~= lastWord then
            if string.sub(term, 1, #lastWord) == lastWord then
                propose(term, head .. term, "item", 0.11)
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

    -- 4. Full MarketSense catalog via 2-char prefix bucket (no 1200-item cliff, O(bucket) scan)
    local vocab = ensureMarketSenseVocab()
    local p2 = string.sub(lastWord, 1, 2)
    local bucket2 = vocab.namesByP2[p2]
    if type(bucket2) == "table" then
        for i = 1, #bucket2 do
            if added >= maxAdded then break end
            local name = bucket2[i]
            if name ~= lastWord and string.sub(name, 1, #lastWord) == lastWord then
                propose(name, head .. name, "item", 0.09)
                added = added + 1
            end
        end
    end

    -- 5. Bounded length-bucketed fuzzy autocorrect across MarketSense display names (handles 2nd-char typos)
    if added < maxAdded and #lastWord >= 4 and type(editDist) == "function" then
        local wLen = #lastWord
        local maxD = (wLen >= 5) and 2 or 1
        for dLen = -maxD, maxD do
            if added >= maxAdded then break end
            local bLen = vocab.namesByP1Len[p1 .. ":" .. tostring(wLen + dLen)]
            if type(bLen) == "table" then
                for i = 1, #bLen do
                    if added >= maxAdded then break end
                    local name = bLen[i]
                    local firstWord = string.match(name, "^(%S+)") or name
                    if firstWord ~= lastWord then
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
