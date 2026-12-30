-- Bounded RAM-only multi-turn List Pagination, Ordinal Pickup & Refinement Cursor
-- for PsychopatzConvoWorkingMemory (0 ModData save bytes, zero OnTick polling).
-- Reusable across DynamicTrading (stock/category/recommend/deals lists) and
-- ProjectHoomans (loot/crew/chore lists). Distilled from SGD REQUEST_ALTS,
-- Taskmaster 1-3, and MultiWOZ 2.2/2.4 multi-turn continuation/ordinal patterns.
-- Kahlua2-safe Lua 5.1; <= 250 LOC.

local ListCursor = {}

ListCursor.MAX_ITEMS = 24
ListCursor.DEFAULT_PAGE_SIZE = 4
ListCursor.DEFAULT_TTL_TURNS = 6

local CONTINUE_EXACT = {
    ["more"] = true, ["what more"] = true, ["whats more"] = true, ["what else"] = true,
    ["whats else"] = true, ["any more"] = true, ["anymore"] = true, ["anything else"] = true,
    ["show more"] = true, ["list more"] = true, ["tell me more"] = true, ["keep going"] = true,
    ["go on"] = true, ["continue"] = true, ["next"] = true, ["next page"] = true,
    ["the rest"] = true, ["and the rest"] = true, ["whats the rest"] = true, ["what is the rest"] = true,
    ["show me the rest"] = true, ["list the rest"] = true, ["read the rest"] = true,
    ["read out the rest"] = true, ["tell me the rest"] = true, ["what are the others"] = true,
    ["what are the other ones"] = true, ["what else do you have"] = true,
    ["what else you got"] = true, ["what else do you got"] = true,
    ["what else are you selling"] = true, ["what else are you carrying"] = true,
    ["what else is in your pack"] = true, ["what else is left"] = true,
    ["whats left"] = true, ["what is left"] = true, ["got anything else"] = true,
    ["do you have anything else"] = true, ["have anything else"] = true,
    ["any others"] = true, ["any other ones"] = true, ["other options"] = true,
    ["show other options"] = true, ["what other stuff"] = true, ["what other items"] = true,
    ["what other goods"] = true, ["what other supplies"] = true, ["and"] = true,
}

local ORDINAL_PATTERNS = {
    { idx = 1, pats = { "first one", "1st one", "number one", "number 1", "#1", "the first" } },
    { idx = 2, pats = { "second one", "2nd one", "number two", "number 2", "#2", "the second" } },
    { idx = 3, pats = { "third one", "3rd one", "number three", "number 3", "#3", "the third" } },
    { idx = 4, pats = { "fourth one", "4th one", "number four", "number 4", "#4", "the fourth" } },
    { idx = -1, pats = { "last one", "the last" } },
}

local DECLINE_PHRASES = {
    "no thanks", "nah", "nope", "pass", "not interested", "only looking for",
    "only need", "only want", "just looking for", "just need", "just want",
    "skip those", "skip that", "none of those", "nevermind", "never mind",
}

local function cleanScalar(value, maxLen)
    if value == nil then return nil end
    local s = tostring(value):gsub("^%s+", ""):gsub("%s+$", "")
    if s == "" then return nil end
    local lim = maxLen or 64
    return #s > lim and string.sub(s, 1, lim) or s
end

local function copyBoundedItem(row)
    if type(row) ~= "table" then return nil end
    local disp = cleanScalar(row.displayName or row.name or row.label, 64)
    local ft = cleanScalar(row.fullType, 96)
    if not disp and not ft then return nil end
    return {
        fullType = ft,
        displayName = disp or ft,
        qty = tonumber(row.qty) and math.max(1, math.floor(tonumber(row.qty))) or 1,
        unitPrice = tonumber(row.unitPrice) and math.max(1, math.floor(tonumber(row.unitPrice) + 0.5)) or nil,
        category = cleanScalar(row.category, 32),
        subcategory = cleanScalar(row.subcategory, 32),
        primary = cleanScalar(row.primary, 48),
        chip = cleanScalar(row.chip, 96),
        side = cleanScalar(row.side, 16) or "buy",
        inStock = row.inStock ~= false,
        isPerishable = row.isPerishable == true,
    }
end

function ListCursor.Set(wm, spec)
    if type(wm) ~= "table" then return nil end
    if type(spec) ~= "table" or type(spec.items) ~= "table" or #spec.items == 0 then
        wm.activeList = nil
        return nil
    end
    local items = {}
    local cap = math.min(ListCursor.MAX_ITEMS, #spec.items)
    for i = 1, cap do
        local c = copyBoundedItem(spec.items[i])
        if c then items[#items + 1] = c end
    end
    if #items == 0 then
        wm.activeList = nil
        return nil
    end
    local pageSize = math.max(1, math.min(6, math.floor(tonumber(spec.pageSize) or ListCursor.DEFAULT_PAGE_SIZE)))
    local shown = math.max(0, math.min(#items, math.floor(tonumber(spec.shownCount) or 0)))
    local ttl = math.max(1, math.min(12, math.floor(tonumber(spec.ttlTurns) or ListCursor.DEFAULT_TTL_TURNS)))
    local nowTurn = tonumber(wm.turnCount) or 0
    wm.activeList = {
        kind = cleanScalar(spec.kind, 24) or "stock",
        label = cleanScalar(spec.label, 48),
        category = cleanScalar(spec.category, 32),
        requestedQuery = cleanScalar(spec.requestedQuery, 48),
        referral = cleanScalar(spec.referral, 140),
        sourceTopic = cleanScalar(spec.sourceTopic, 40) or "stock_more",
        items = items,
        total = math.max(#items, math.floor(tonumber(spec.total) or #items)),
        pageSize = pageSize,
        offset = shown,
        lastPageStart = shown > 0 and 1 or 0,
        lastPageEnd = shown,
        expiresAtTurn = nowTurn + ttl,
    }
    return wm.activeList
end

function ListCursor.Get(wm)
    if type(wm) ~= "table" or type(wm.activeList) ~= "table" then return nil end
    local al = wm.activeList
    local nowTurn = tonumber(wm.turnCount) or 0
    if al.expiresAtTurn and nowTurn > al.expiresAtTurn then
        wm.activeList = nil
        return nil
    end
    return al
end

function ListCursor.Clear(wm)
    if type(wm) == "table" then wm.activeList = nil end
end

function ListCursor.Advance(wm, step)
    local al = ListCursor.Get(wm)
    if not al or type(al.items) ~= "table" then return {}, 0, true, nil end
    local pageSize = math.max(1, math.min(6, math.floor(tonumber(step) or al.pageSize or ListCursor.DEFAULT_PAGE_SIZE)))
    local startIdx = (tonumber(al.offset) or 0) + 1
    if startIdx > #al.items then
        return {}, 0, true, al
    end
    local endIdx = math.min(#al.items, startIdx + pageSize - 1)
    local page = {}
    for i = startIdx, endIdx do
        page[#page + 1] = al.items[i]
    end
    al.lastPageStart = startIdx
    al.lastPageEnd = endIdx
    al.offset = endIdx
    al.expiresAtTurn = (tonumber(wm.turnCount) or 0) + ListCursor.DEFAULT_TTL_TURNS
    local remaining = math.max(0, #al.items - endIdx)
    return page, remaining, remaining == 0, al
end

function ListCursor.PickOrdinal(wm, ordinalIdx)
    local al = ListCursor.Get(wm)
    if not al or type(al.items) ~= "table" or #al.items == 0 then return nil end
    local sIdx = math.max(1, tonumber(al.lastPageStart) or 1)
    local eIdx = math.max(sIdx, math.min(#al.items, tonumber(al.lastPageEnd) or math.min(#al.items, al.pageSize or 4)))
    if ordinalIdx == -1 then return al.items[eIdx] end
    local target = sIdx + math.max(1, math.floor(tonumber(ordinalIdx) or 1)) - 1
    if target <= eIdx and al.items[target] then return al.items[target] end
    return al.items[math.min(#al.items, math.max(1, math.floor(tonumber(ordinalIdx) or 1)))]
end

local function detectOrdinal(plain)
    for i = 1, #ORDINAL_PATTERNS do
        local row = ORDINAL_PATTERNS[i]
        for j = 1, #row.pats do
            if string.find(plain, row.pats[j], 1, true) ~= nil then
                return row.idx
            end
        end
    end
    return nil
end

local function matchesDecline(plain)
    for i = 1, #DECLINE_PHRASES do
        local p = DECLINE_PHRASES[i]
        if plain == p or string.find(" " .. plain .. " ", " " .. p .. " ", 1, true) ~= nil
            or string.sub(plain, 1, #p) == p
        then
            return true
        end
    end
    return false
end

local function isContinuationPhrase(plain)
    if CONTINUE_EXACT[plain] then return true end
    if string.sub(plain, 1, 10) == "what more " or string.sub(plain, 1, 10) == "what else "
        or string.sub(plain, 1, 10) == "any other " or string.sub(plain, 1, 9) == "any more "
        or string.sub(plain, 1, 5) == "more "
    then
        -- Keep explicit new-category pivots ("what else in weapons") routed through stock_more
        -- so StockQA can either continue the same category or pivot cleanly.
        if #plain <= 42 then return true end
    end
    return false
end

local CONFIRM_YES = {
    ["yes"] = true, ["yeah"] = true, ["yep"] = true, ["yup"] = true, ["sure"] = true,
    ["deal"] = true, ["ok"] = true, ["okay"] = true, ["alright"] = true, ["sounds good"] = true,
    ["do it"] = true, ["lock it in"] = true, ["take it"] = true, ["ill take it"] = true, ["i'll take it"] = true,
}

local CONFIRM_NO = {
    ["no"] = true, ["nah"] = true, ["nope"] = true, ["cancel"] = true,
    ["nevermind"] = true, ["never mind"] = true, ["pass"] = true, ["forget it"] = true,
}

function ListCursor.PreResolve(wm, plain, rawText, ctx)
    if type(wm) ~= "table" or plain == "" then return nil end
    plain = string.gsub(plain, "%-", " ")
    plain = string.gsub(plain, "%s+", " ")

    -- 0. Pending multi-unit quick-trade confirmation ("deal", "yeah", "nevermind")
    local pqt = type(wm.pendingQuickTrade) == "table" and wm.pendingQuickTrade or nil
    if pqt and pqt.fullType then
        local nowTurn = tonumber(wm.turnCount) or 0
        if pqt.expiresAtTurn and nowTurn > pqt.expiresAtTurn then
            wm.pendingQuickTrade = nil
        elseif CONFIRM_YES[plain] then
            return { kind = "quick_trade_confirm", topic = "quick_trade_confirm", confirmQuickTrade = true, rewrittenText = rawText }
        elseif CONFIRM_NO[plain] then
            return { kind = "quick_trade_confirm", topic = "quick_trade_confirm", confirmQuickTrade = false, rewrittenText = rawText }
        end
    end

    local al = ListCursor.Get(wm)
    if not al then return nil end

    -- 1. Ordinal pickup against the most recently recited page ("how much for the second one?",
    --    "is the first one fresh?", "I'll take two of the second one", "hold the first one")
    local ord = detectOrdinal(plain)
    if ord then
        local picked = ListCursor.PickOrdinal(wm, ord)
        if picked and picked.displayName then
            local name = picked.displayName
            if string.find(plain, "fresh", 1, true) or string.find(plain, "condition", 1, true)
                or string.find(plain, "beat up", 1, true) or string.find(plain, "worn", 1, true)
                or string.find(plain, "spoiled", 1, true) or string.find(plain, "shape", 1, true)
            then
                return { kind = "list_ordinal", topic = "item_condition_check", item = name, pickedItem = picked, rewrittenText = "how is the condition on " .. name .. "?" }
            elseif string.find(plain, "take", 1, true) or string.find(plain, "buy", 1, true) or string.find(plain, "give me", 1, true) or string.find(plain, "grab", 1, true) then
                local qtyStr = string.match(plain, "(%d+)") or (string.find(plain, "all", 1, true) and "all")
                    or (string.find(plain, "two", 1, true) and "2") or (string.find(plain, "couple", 1, true) and "2")
                    or (string.find(plain, "three", 1, true) and "3") or "1"
                return { kind = "list_ordinal", topic = "quick_trade_request", item = name, pickedItem = picked, rewrittenText = "i'll take " .. qtyStr .. " " .. name }
            elseif string.find(plain, "why", 1, true) and (string.find(plain, "expensive", 1, true) or string.find(plain, "steep", 1, true) or string.find(plain, "much", 1, true)) then
                return { kind = "list_ordinal", topic = "price_explain", item = name, pickedItem = picked, rewrittenText = "why is " .. name .. " so expensive?" }
            elseif string.find(plain, "hold", 1, true) or string.find(plain, "save", 1, true) or string.find(plain, "reserve", 1, true) then
                return { kind = "list_ordinal", topic = "radio_hold", item = name, pickedItem = picked, rewrittenText = "hold " .. name .. " and head my way" }
            elseif string.find(plain, "how much", 1, true) or string.find(plain, "price", 1, true) or string.find(plain, "cost", 1, true) or string.find(plain, "how many", 1, true) then
                local prefix = string.find(plain, "how many", 1, true) and "how many " or "how much for "
                return { kind = "list_ordinal", topic = "item_price_check", item = name, pickedItem = picked, rewrittenText = prefix .. name .. "?" }
            end
            return { kind = "list_ordinal", topic = "item_price_check", item = name, pickedItem = picked, rewrittenText = "how much for " .. name .. "?" }
        end
    end

    -- 2. Graceful rejection of an out-of-stock recommendation ("nah, only looking for apples", "pass")
    if al.kind == "recommend" and al.requestedQuery and matchesDecline(plain) then
        return {
            kind = "recommend_decline",
            topic = al.sourceTopic or "stock_more",
            declineRecommend = true,
            item = al.requestedQuery,
            rewrittenText = rawText,
        }
    end

    -- 3. In-list refinement ("anything cheaper?", "anything non perishable?", "something cheaper")
    if plain == "anything cheaper" or plain == "got anything cheaper" or plain == "something cheaper"
        or plain == "cheaper ones" or plain == "anything else cheaper" or plain == "anything non perishable"
        or plain == "anything nonperishable" or plain == "non perishable" or plain == "anything fresh"
    then
        local ref = (string.find(plain, "cheap", 1, true) and "cheapest")
            or ((string.find(plain, "non", 1, true) and string.find(plain, "perish", 1, true)) and "non_perishable")
            or (string.find(plain, "fresh", 1, true) and "perishable")
            or nil
        if ref then
            return { kind = "list_refine", topic = al.sourceTopic or "stock_more", refine = ref, rewrittenText = rawText }
        end
    end

    -- 4. Multi-turn pagination ("what more?", "what else?", "show me the rest", "keep going", "more food")
    if isContinuationPhrase(plain) then
        return {
            kind = "list_continue",
            topic = al.sourceTopic or "stock_more",
            listKind = al.kind,
            rewrittenText = rawText,
        }
    end

    return nil
end

return ListCursor
