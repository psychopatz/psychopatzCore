-- Bounded RAM-only multi-turn commerce focus & follow-up resolver for WorkingMemory.
-- Stores at most 1 activeItemFocus scalar record + 1 activeCategoryFocus string (0 save bytes).
-- Resolves trader follow-ups ("how many left?", "how much for all of them?",
-- "why so expensive?", "what about 9mm?", "swap my axe for it?", "hold those",
-- "keep an eye out for it") seamlessly against the last discussed item/category.
-- Kahlua2-safe Lua 5.1; <= 165 LOC.

local TradeFocus = {}

local _slotsMod = nil
local function getCommerceSlots()
    if _slotsMod ~= nil then return _slotsMod or nil end
    local ok, mod = pcall(require, "PsychopatzCore/Definitions/Lexicons/TradeCommerceSlots_EN")
    _slotsMod = (ok and type(mod) == "table") and mod or false
    return _slotsMod or nil
end

local function cleanScalar(value, maxLen)
    if value == nil then return nil end
    local s = tostring(value):gsub("^%s+", ""):gsub("%s+$", "")
    if s == "" then return nil end
    local lim = maxLen or 64
    if #s > lim then s = string.sub(s, 1, lim) end
    return s
end

function TradeFocus.Set(wm, focus)
    if type(wm) ~= "table" then return nil end
    if type(focus) ~= "table" then
        wm.activeItemFocus = nil
        wm.activeCategoryFocus = nil
        return nil
    end
    local disp = cleanScalar(focus.displayName or focus.name or focus.label, 64)
    local ft = cleanScalar(focus.fullType, 96)
    local cat = cleanScalar(focus.category or focus.cat, 32)
    if disp or ft then
        wm.activeItemFocus = {
            fullType = ft,
            displayName = disp or ft,
            side = cleanScalar(focus.side, 16) or "buy",
            qty = tonumber(focus.qty) and math.max(0, math.floor(tonumber(focus.qty))) or nil,
            unitPrice = tonumber(focus.unitPrice) and math.max(0, math.floor(tonumber(focus.unitPrice))) or nil,
            category = cat,
            fluidType = cleanScalar(focus.fluidType or focus.fluid, 32),
            inStock = focus.inStock ~= false,
            isRecommendation = focus.isRecommendation == true,
            matchTier = cleanScalar(focus.matchTier, 16),
        }
        wm.lastItem = wm.activeItemFocus.displayName
    end
    if cat then
        wm.activeCategoryFocus = cat
    end
    return wm.activeItemFocus
end

function TradeFocus.Get(wm)
    if type(wm) ~= "table" then return nil, nil end
    return wm.activeItemFocus, wm.activeCategoryFocus
end

function TradeFocus.FindSlotLabel(normText)
    if type(normText) ~= "string" or normText == "" then return nil, nil end
    local slots = getCommerceSlots()
    if slots and type(slots.LookupWords) == "function" then
        local words = {}
        for tok in string.gmatch(normText, "[%w]+") do
            words[#words + 1] = tok
        end
        local slot, hit = slots.LookupWords(words, normText)
        if type(slot) == "table" then
            return slot.label or hit, slot
        end
    end
    return nil, nil
end

local function isTraderContext(ctx)
    if type(ctx) ~= "table" then return false end
    local r = string.lower(tostring(ctx.traderRole or ctx.role or ctx.roleID or ""))
    if r == "guard" or r == "caravan_guard" then return false end
    if ctx.isTrader == true or (ctx.traderID ~= nil and tostring(ctx.traderID) ~= "") then return true end
    return r == "trader" or r == "merchant" or r == "merchant_trader"
end

function TradeFocus.PreResolve(wm, plain, rawText, ctx)
    if type(wm) ~= "table" or plain == "" or not isTraderContext(ctx) then return nil end
    local focus = type(wm.activeItemFocus) == "table" and wm.activeItemFocus or nil
    local catFocus = type(wm.activeCategoryFocus) == "string" and wm.activeCategoryFocus or nil
    local focusLabel = (focus and focus.displayName) or catFocus or wm.lastItem
    if not focusLabel or focusLabel == "" then return nil end

    -- 1. Stock count follow-up ("how many left?", "how many do you have?", "how many?")
    if (plain == "how many" or plain == "how many left" or plain == "how many do you have"
        or plain == "how many you got" or plain == "got any left" or plain == "any left")
        and wm.lastBeatEventType == nil
    then
        return {
            kind = "carryover_item_qty",
            topic = "item_price_check",
            item = focusLabel,
            focus = focus,
            rewrittenText = "how many " .. focusLabel .. " do you have?",
        }
    end

    -- 2. Price / bulk quote follow-up ("how much?", "how much for all of them?", "how much for 4?")
    if plain == "how much" or plain == "whats the price" or plain == "what is the price"
        or plain == "how much is it" or plain == "how much are they"
        or string.find(plain, "how much for all", 1, true) ~= nil
        or string.find(plain, "how much for them", 1, true) ~= nil
        or string.find(plain, "how much for it", 1, true) ~= nil
        or string.find(plain, "how much for the whole", 1, true) ~= nil
        or string.match(plain, "^how much for %d+$") ~= nil
    then
        local suffix = string.find(plain, "all", 1, true) and ("all " .. focusLabel)
            or (string.match(plain, "^how much for (%d+)$") and (string.match(plain, "^how much for (%d+)$") .. " " .. focusLabel))
            or focusLabel
        return {
            kind = "carryover_item_price",
            topic = "item_price_check",
            item = focusLabel,
            focus = focus,
            rewrittenText = "how much for " .. suffix .. "?",
        }
    end

    -- 3. Price explanation follow-up ("why so expensive?", "why is it so steep?", "why is that so pricey?")
    if plain == "why so expensive" or plain == "why is it so expensive" or plain == "why is that so expensive"
        or plain == "why so pricey" or plain == "why so steep" or plain == "why is it so steep"
        or plain == "why so much" or plain == "why are they so expensive"
    then
        return {
            kind = "carryover_price_explain",
            topic = "price_explain",
            item = focusLabel,
            focus = focus,
            rewrittenText = "why is " .. focusLabel .. " so expensive?",
        }
    end

    -- 4. Barter swap anaphora ("swap my axe for it", "trade my food for them")
    if (string.find(plain, "swap ", 1, true) ~= nil or string.find(plain, "trade my ", 1, true) ~= nil)
        and (string.find(plain, " for it", 1, true) ~= nil or string.find(plain, " for them", 1, true) ~= nil
            or string.find(plain, " for those", 1, true) ~= nil or string.find(plain, " for that", 1, true) ~= nil)
    then
        local rewritten = string.gsub(rawText, "[Ff][Oo][Rr]%s+[Ii][Tt]", "for " .. focusLabel)
        rewritten = string.gsub(rewritten, "[Ff][Oo][Rr]%s+[Tt][Hh][Ee][Mm]", "for " .. focusLabel)
        rewritten = string.gsub(rewritten, "[Ff][Oo][Rr]%s+[Tt][Hh][Oo][Ss][Ee]", "for " .. focusLabel)
        rewritten = string.gsub(rewritten, "[Ff][Oo][Rr]%s+[Tt][Hh][Aa][Tt]", "for " .. focusLabel)
        return {
            kind = "carryover_barter_swap",
            topic = "barter_swap_check",
            item = focusLabel,
            focus = focus,
            rewrittenText = rewritten,
        }
    end

    -- 5. Radio hold anaphora ("hold it", "hold those and head my way", "save them for me")
    if (string.sub(plain, 1, 5) == "hold " or string.sub(plain, 1, 5) == "save "
        or string.sub(plain, 1, 9) == "set aside")
        and (string.find(plain, "it", 1, true) ~= nil or string.find(plain, "them", 1, true) ~= nil
            or string.find(plain, "those", 1, true) ~= nil or string.find(plain, "that", 1, true) ~= nil)
    then
        return {
            kind = "carryover_radio_hold",
            topic = "radio_hold",
            item = focusLabel,
            focus = focus,
            rewrittenText = "hold " .. focusLabel .. " and head my way",
        }
    end

    -- 6. Sourcing request anaphora ("keep an eye out for it", "let me know if you find one")
    if (string.find(plain, "keep an eye out", 1, true) ~= nil or string.find(plain, "let me know if you find", 1, true) ~= nil
        or string.find(plain, "watch out for", 1, true) ~= nil)
        and (string.find(plain, " it", 1, true) ~= nil or string.find(plain, " one", 1, true) ~= nil
            or string.find(plain, " some", 1, true) ~= nil or string.find(plain, " any", 1, true) ~= nil)
    then
        return {
            kind = "carryover_sourcing",
            topic = "sourcing_request",
            item = focusLabel,
            focus = focus,
            rewrittenText = "keep an eye out for " .. focusLabel,
        }
    end

    return nil
end

return TradeFocus
