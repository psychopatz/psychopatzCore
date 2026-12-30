-- PsychopatzSemanticAutocomplete_Items: Icon-ready item, live trader stock,
-- player inventory, PZ shorthand slot, and MarketSense (vanilla + auto-registered
-- modded item) autocomplete/autocorrect adapter for PsychopatzCore ConvoEngine.
-- Delegates indexing & fuzzy lookup to reusable PsychopatzItemAutocomplete.
-- Kahlua2-safe Lua 5.1; <= 215 LOC.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local ItemMatcher = require "PsychopatzCore/Inventory/PsychopatzInventoryItemMatcher"
local ItemAC = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzItemAutocomplete"
local Semantics = PsychopatzCore.ConvoEngine.NLU
local Autocomplete = Semantics.Autocomplete
if not Autocomplete or type(Autocomplete.RegisterSource) ~= "function" then
    return
end
local Internal = Autocomplete.Internal or {}
Autocomplete.Internal = Internal

local PLAYER_ITEM_STEMS = {
    "here have", "here, have", "take this", "give you",
    "have some", "peace offering", "do you buy", "want my",
    "here is", "here's", "heres", "have this", "sell you",
    "swap ", "swap my ", "trade my ", "offload ",
    "what will you give for ", "where pays best for ",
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

-- Words that are pure social/command prefixes and should not trigger standalone
-- item popups when typed alone without an item-query stem.
local STANDALONE_NON_ITEM_WORDS = {
    sor = true, sorry = true, hag = true, haggle = true,
    hello = true, hey = true, thanks = true, thank = true, please = true,
    where = true, what = true, when = true, why = true, how = true, who = true,
    follow = true, stay = true, wait = true, crouch = true, guard = true,
    check = true, watch = true, head = true, pile = true, loot = true,
    hold = true, stop = true, come = true, move = true, trade = true,
}

local function normalizeTerm(s)
    local t = string.lower(tostring(s or ""))
    t = string.gsub(t, "^%s+", "")
    t = string.gsub(t, "%s+$", "")
    t = string.gsub(t, "%s+", " ")
    return t
end

local function resetItemsCache()
    if ItemAC and type(ItemAC.Invalidate) == "function" then
        ItemAC.Invalidate()
    end
end
Internal.ResetItemsCache = resetItemsCache

local function matchesItemQueryStem(lowerTrimmed)
    for i = 1, #ITEM_QUERY_STEMS do
        if string.find(lowerTrimmed, ITEM_QUERY_STEMS[i], 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function proposeNpcStock(ctx, lastWord, head, propose, editDist, maxAdded, allowExact)
    if type(Autocomplete.CollectNpcInventoryItems) ~= "function" then return 0 end
    local items = Autocomplete.CollectNpcInventoryItems(ctx.options)
    if type(items) ~= "table" or #items == 0 then return 0 end
    local added = 0
    for i = 1, #items do
        if added >= maxAdded then break end
        local row = items[i]
        local raw = tostring(type(row) == "table" and (row.label or row.name or row.displayName) or row or "")
        local ft = type(row) == "table" and (row.fullType or row.iconFullType) or nil
        local low = normalizeTerm(raw)
        if low ~= "" and (allowExact or low ~= lastWord) then
            local meta = {
                fullType = ft, iconFullType = ft,
                category = type(row) == "table" and row.category or nil,
                qty = type(row) == "table" and row.qty or nil,
                price = type(row) == "table" and row.unitPrice or nil,
                allowExact = allowExact == true and ft ~= nil,
            }
            if low == lastWord then
                propose(raw, head .. low, "npc_inventory", 0.28, meta)
                added = added + 1
            elseif string.sub(low, 1, #lastWord) == lastWord then
                propose(raw, head .. low, "npc_inventory", 0.24, meta)
                added = added + 1
            elseif string.find(low, lastWord, 1, true) ~= nil then
                propose(raw, head .. low, "npc_inventory", 0.19, meta)
                added = added + 1
            elseif #lastWord >= 3 and type(editDist) == "function" then
                local fw = string.match(low, "^(%S+)") or low
                local maxD = (#lastWord >= 5 and #fw >= 5) and 2 or 1
                local d = editDist(lastWord, fw, maxD)
                if d and d <= maxD then
                    propose(raw, head .. low, "npc_inventory", 0.16 - d * 0.02, meta)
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

    local lowerTrimmed = tostring(ctx.lowerTrimmed or "")
    local head = tostring(ctx.headBeforeWord or "")
    local stemActive = ctx.expectsItemSlot == true or matchesItemQueryStem(lowerTrimmed)
    local standaloneActive = (not stemActive) and head == "" and #lastWord >= 3
        and not STANDALONE_NON_ITEM_WORDS[lastWord]
    if not stemActive and not standaloneActive then return end

    local propose = ctx.propose
    local editDist = ctx.editDist
    if type(propose) ~= "function" then return end

    local maxAdded = 8
    local added = 0
    -- 1. Live NPC stock first (dtcommon.trader_stock & any registered NPC inventory provider)
    added = added + proposeNpcStock(ctx, lastWord, head, propose, editDist, 3, true)

    -- 2. Reusable ItemAutocomplete query across ALL MarketSense vanilla + auto-registered
    --    modded items, ScriptManager fallback, compiled category slots, and custom providers.
    local hits = ItemAC.Query(lastWord, {
        limit = maxAdded,
        includeSlots = stemActive,
        allowExact = true,
        editDist = editDist,
    })
    for i = 1, #hits do
        if added >= maxAdded then break end
        local h = hits[i]
        -- In standalone mode, require an actual item match (exact/prefix/token or distance-1 typo)
        -- so random non-item words never spam unrelated items.
        local allowHit = stemActive
            or (h.matchKind == "exact" or h.matchKind == "prefix" or h.matchKind == "token")
            or (h.matchKind == "autocorrect" and (tonumber(h.distance) or 9) <= 1 and #lastWord >= 4)
        if allowHit then
            local baseBoost
            if h.matchKind == "exact" then
                baseBoost = stemActive and 0.22 or 0.24
            elseif h.matchKind == "prefix" then
                baseBoost = stemActive and 0.16 or 0.18
            elseif h.matchKind == "token" then
                baseBoost = stemActive and 0.13 or 0.15
            else
                baseBoost = stemActive and 0.10 or 0.12
            end
            propose(h.label, head .. h.completion, h.kind or "item", baseBoost, {
                fullType = h.fullType,
                iconFullType = h.iconFullType or h.fullType,
                category = h.category,
                subcategory = h.subcategory,
                sourceModId = h.sourceModId,
                sourceModName = h.sourceModName,
                isModded = h.isModded == true,
                price = h.price,
                matchKind = h.matchKind,
                allowExact = (h.fullType ~= nil or h.iconFullType ~= nil),
            })
            added = added + 1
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
        propose(s.label, head .. s.completion, s.kind, boost, {
            fullType = s.fullType,
            iconFullType = s.fullType,
            allowExact = s.fullType ~= nil,
        })
    end
end

Autocomplete.RegisterSource("core.player_inventory_items", suggestPlayerInventoryItems, 85)
Autocomplete.RegisterSource("core.marketsense_items", suggestMarketSenseItems, 40)
