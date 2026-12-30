-- Catalog tab/filter/category controls, container cycling, and Deal-First
-- Haggle state & handlers for ISPsychopatzTradeWindow. Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.UI = PsychopatzCore.UI or {}
local UI = PsychopatzCore.UI

local function internal()
    return UI.TradeWindow and UI.TradeWindow.Internal or {}
end

function ISPsychopatzTradeWindow:hasActiveRendezvousQuota()
    local snap = self.transferEndpoint and self.transferEndpoint.snapshot or nil
    local rq = type(snap) == "table" and type(snap.rendezvousQuota) == "table" and snap.rendezvousQuota or nil
    return rq ~= nil and rq.active == true and (tonumber(rq.required) or 0) > 0
end

function ISPsychopatzTradeWindow:setActiveCatalogTab(tab)
    tab = (tostring(tab or "") == "sell") and "sell" or "buy"
    self.activeCatalogTab = tab
    if self.playerList and self.playerList.setVisible then
        self.playerList:setVisible(tab == "sell")
    end
    if self.npcList and self.npcList.setVisible then
        self.npcList:setVisible(tab == "buy")
    end
    if self.playerSearchEntry and self.playerSearchEntry.setVisible then
        self.playerSearchEntry:setVisible(tab == "sell")
    end
    if self.bagCycleButton and self.bagCycleButton.setVisible then
        self.bagCycleButton:setVisible(tab == "sell")
    end
    if self.npcSearchEntry and self.npcSearchEntry.setVisible then
        self.npcSearchEntry:setVisible(tab == "buy")
    end
    if self.npcCollapseButton and self.npcCollapseButton.setVisible then
        self.npcCollapseButton:setVisible(true)
    end
    for _, entry in ipairs(self.stockFilterButtons or {}) do
        if entry.button and entry.button.setVisible then
            entry.button:setVisible(tab == "buy")
        end
    end
    if type(self.syncTabButtons) == "function" then
        self:syncTabButtons()
    end
    if type(self.onResponsiveLayout) == "function" then
        self:onResponsiveLayout()
    end
    self.tradePresentationDirty = true
    return true
end

function ISPsychopatzTradeWindow:stockFilterOptions()
    local mode = tostring(self.stockFilterMode or "all")
    local totals = self.tradeTotals or self:getTradeTotals()
    local wallet = self.playerWallet
    local spendingPower = nil
    if wallet ~= nil then
        spendingPower = math.max(0, wallet + (tonumber(totals.sellTotal) or 0))
    end
    return { mode = mode, spendingPower = spendingPower }
end

function ISPsychopatzTradeWindow:setStockFilter(mode)
    mode = tostring(mode or "all")
    self.stockFilterMode = mode
    if type(self.syncStockFilterButtons) == "function" then
        self:syncStockFilterButtons()
    end
    self:refreshVisibleCatalogs("buy")
    return true
end

function ISPsychopatzTradeWindow:refreshVisibleCatalogs(side)
    local I = internal()
    self.collapsedCategories = self.collapsedCategories or { sell = {}, buy = {} }
    if side == nil or side == "sell" then
        I.refreshList(self.playerList, self.tradePlayerRows or {}, self.collapsedCategories.sell, self.playerSearchText)
    end
    if side == nil or side == "buy" then
        I.refreshList(self.npcList, self.tradeStockRows or {}, self.collapsedCategories.buy, self.npcSearchText, self:stockFilterOptions())
    end
    if type(self.syncTabButtons) == "function" then
        self:syncTabButtons()
    end
end

function ISPsychopatzTradeWindow:toggleTradeCategory(side, categoryKey)
    if not categoryKey or tostring(categoryKey) == "" then return false end
    side = side == "sell" and "sell" or "buy"
    self.collapsedCategories = self.collapsedCategories or { sell = {}, buy = {} }
    local map = self.collapsedCategories[side]
    local defaultCollapsed = (categoryKey == "__refused__")
    local current = map[categoryKey]
    if current == nil then current = defaultCollapsed end
    map[categoryKey] = not current
    self:refreshVisibleCatalogs(side)
    return true
end

function ISPsychopatzTradeWindow:toggleTradeCategoryQueue(side, categoryKey)
    if not categoryKey or categoryKey == "__refused__" then return false end
    local I = internal()
    side = side == "sell" and "sell" or "buy"
    local rows = side == "sell" and (self.tradePlayerRows or {}) or (self.tradeStockRows or {})
    local matches = {}
    local anyQueued = false
    for i = 1, #rows do
        local r = rows[i]
        if r and r.refused ~= true then
            local k = string.lower(tostring(r.category or "Misc"))
            if k == "" then k = "misc" end
            if k == categoryKey then
                matches[#matches + 1] = r
                if (tonumber(r.selectedQuantity) or 0) > 0 then anyQueued = true end
            end
        end
    end
    if #matches == 0 then return false end
    self.tradeDraft = self.tradeDraft or { buy = {}, sell = {} }
    for i = 1, #matches do
        local r = matches[i]
        local key = tostring(r.tradeKey or r.fullType or r.id or "")
        if key ~= "" then
            self.tradeDraft[side][key] = anyQueued and 0 or I.rowMaxQuantity(r)
            I.applyDraft(r, self.tradeDraft[side], self.transferEndpoint)
        end
    end
    self:updateTradeTotalsAndControls(side)
    return true
end

function ISPsychopatzTradeWindow:toggleAllCategories(side)
    side = side or self.activeCatalogTab or "buy"
    side = side == "sell" and "sell" or "buy"
    self.collapsedCategories = self.collapsedCategories or { sell = {}, buy = {} }
    local rows = side == "sell" and (self.tradePlayerRows or {}) or (self.tradeStockRows or {})
    local map = self.collapsedCategories[side]
    local anyExpanded = false
    for i = 1, #rows do
        local r = rows[i]
        if r and r.refused ~= true then
            local k = string.lower(tostring(r.category or "Misc"))
            if map[k] ~= true then anyExpanded = true; break end
        end
    end
    local targetCollapsed = anyExpanded
    for i = 1, #rows do
        local r = rows[i]
        if r then
            local k = r.refused == true and "__refused__" or string.lower(tostring(r.category or "Misc"))
            map[k] = targetCollapsed
        end
    end
    self:refreshVisibleCatalogs(side)
    return true
end

function ISPsychopatzTradeWindow:cyclePlayerContainer()
    local containers = self.playerContainers or {}
    if #containers <= 1 then return false end
    local cur = tostring(self.selectedPlayerContainer or "root")
    local idx = 1
    for i = 1, #containers do
        if tostring(containers[i].id or "") == cur then idx = i; break end
    end
    local nextIdx = (idx % #containers) + 1
    self.selectedPlayerContainer = tostring(containers[nextIdx].id or "root")
    self:markTradeInventoryDirty()
    self:refreshInventory(true)
    return true
end

function ISPsychopatzTradeWindow:getActiveCartEntries()
    local number = internal().number
    local entries = {}
    for _, row in ipairs(self.tradePlayerRows or {}) do
        local q = math.max(0, math.floor(number(row.selectedQuantity, 0)))
        if q > 0 then
            entries[#entries + 1] = { side = "sell", row = row, quantity = q, name = row.name or row.fullType }
        end
    end
    for _, row in ipairs(self.tradeStockRows or {}) do
        local q = math.max(0, math.floor(number(row.selectedQuantity, 0)))
        if q > 0 then
            entries[#entries + 1] = { side = "buy", row = row, quantity = q, name = row.name or row.fullType }
        end
    end
    return entries
end

-- Computes exact Deal-First Haggle net adjustment matching server math:
--   * Buying (net > 0): reduces net payment by discount% (min $1 off)
--   * Selling (net < 0): increases net payout by discount% (capped cleanly)
--   * Even barter (net == 0, gross > 0): modest cash sweetener (discount * gross * 0.5)
function ISPsychopatzTradeWindow:computeHaggledNet(totals, discount)
    local number = internal().number
    totals = totals or self:getTradeTotals()
    local rawNet = math.floor(number(totals.netTotal, 0))
    local gross = math.floor(number(totals.grossTotal, 0))
    local d = math.max(0, math.min(0.40, tonumber(discount) or 0))
    if d <= 0 or gross <= 0 then return rawNet, 0 end
    if rawNet > 0 then
        local save = math.max(1, math.floor(rawNet * d + 0.5))
        save = math.min(rawNet - 1, save)
        if save < 0 then save = 0 end
        return rawNet - save, save
    elseif rawNet < 0 then
        local basePay = math.abs(rawNet)
        local bonus = math.max(1, math.floor(basePay * d + 0.5))
        local maxBonus = math.floor(basePay * 0.35)
        local buyTotal = math.max(0, math.floor(number(totals.buyTotal, 0)))
        local sellTotal = math.max(0, math.floor(number(totals.sellTotal, 0)))
        if buyTotal > 0 then
            local arbCap = math.max(0, math.floor(buyTotal * 0.92) - sellTotal)
            if arbCap < maxBonus then maxBonus = arbCap end
        end
        bonus = math.max(0, math.min(bonus, maxBonus))
        return -(basePay + bonus), bonus
    else
        local sweetener = math.max(1, math.floor(gross * d * 0.35 + 0.5))
        return -sweetener, sweetener
    end
end

function ISPsychopatzTradeWindow:toggleHaggleBar(forceState)
    if not self.haggleHandler then return false end
    local nextOpen = forceState ~= nil and (forceState == true) or (self.haggleBarOpen ~= true)
    if nextOpen then
        local totals = self.tradeTotals or self:getTradeTotals()
        if (totals.buyQuantity + totals.sellQuantity) <= 0 then
            self.statusText = "Queue items first before haggling."
            self.tradeStatusKind = "failure"
            return false
        end
    end
    self.haggleBarOpen = nextOpen
    if nextOpen then
        self.haggleAskDiscount = tonumber(self.haggleAskDiscount) or 0.10
    end
    if type(self.syncHaggleControls) == "function" then
        self:syncHaggleControls()
    end
    if type(self.onResponsiveLayout) == "function" then
        self:onResponsiveLayout()
    end
    self.tradePresentationDirty = true
    return true
end

function ISPsychopatzTradeWindow:setHaggleAskDiscount(pct)
    local I = internal()
    pct = math.max(0.05, math.min(0.35, tonumber(pct) or 0.10))
    self.haggleAskDiscount = pct
    if type(self.syncHaggleControls) == "function" then
        self:syncHaggleControls()
    end
    if pct >= 0.25 and I.Sidebar then
        I.Sidebar.PerformReaction(self, "shrug", "Bold ask...", 1100)
    end
    self.tradePresentationDirty = true
    return true
end

function ISPsychopatzTradeWindow:onHaggleMakeOffer()
    local I = internal()
    local handler = self.haggleHandler
    if not handler or type(handler.submitOffer) ~= "function" then return false end
    local hs = self.haggleState or {}
    if hs.lockedOut == true or (hs.patience ~= nil and hs.patience <= 0) then
        if I.Sidebar then I.Sidebar.PerformReaction(self, "no", "Prices are final.", 1600) end
        return false
    end
    local totals = self.tradeTotals or self:getTradeTotals()
    if (totals.buyQuantity + totals.sellQuantity) <= 0 then return false end
    local askPct = tonumber(self.haggleAskDiscount) or 0.10
    self.hagglePending = true
    if type(self.syncHaggleControls) == "function" then self:syncHaggleControls() end
    local ok = handler.submitOffer(self, {
        requestedDiscount = askPct,
        buyTotal = totals.buyTotal,
        sellTotal = totals.sellTotal,
        netTotal = totals.netTotal,
        grossTotal = totals.grossTotal,
    })
    if ok ~= true then
        self.hagglePending = false
        if type(self.syncHaggleControls) == "function" then self:syncHaggleControls() end
    end
    return ok == true
end

function ISPsychopatzTradeWindow:onHaggleAcceptCounter()
    local handler = self.haggleHandler
    if not handler or type(handler.acceptCounter) ~= "function" then return false end
    local hs = self.haggleState or {}
    if not hs.counterDiscount or hs.counterDiscount <= 0 then return false end
    self.hagglePending = true
    if type(self.syncHaggleControls) == "function" then self:syncHaggleControls() end
    local ok = handler.acceptCounter(self, hs.counterDiscount)
    if ok ~= true then
        self.hagglePending = false
        if type(self.syncHaggleControls) == "function" then self:syncHaggleControls() end
    end
    return ok == true
end

function ISPsychopatzTradeWindow:applyHaggleResult(result)
    local I = internal()
    result = type(result) == "table" and result or {}
    self.hagglePending = false
    self.haggleState = self.haggleState or {}
    local hs = self.haggleState
    if result.patience ~= nil then hs.patience = math.max(0, math.floor(tonumber(result.patience) or 0)) end
    if result.maxPatience ~= nil then hs.maxPatience = math.max(1, math.floor(tonumber(result.maxPatience) or 3)) end
    if result.lockedOut ~= nil then hs.lockedOut = result.lockedOut == true end
    if result.appliedDiscount ~= nil then
        hs.activeDiscount = math.max(0, tonumber(result.appliedDiscount) or 0)
    elseif result.discount ~= nil then
        hs.activeDiscount = math.max(0, tonumber(result.discount) or 0)
    end
    hs.counterDiscount = tonumber(result.counterDiscount) or nil
    hs.demeanorLabel = type(result.demeanorLabel) == "string" and result.demeanorLabel or nil
    hs.demeanorTone = type(result.demeanorTone) == "string" and result.demeanorTone or nil
    hs.lastOutcome = tostring(result.outcome or "")

    local outcome = hs.lastOutcome
    local anim = result.portraitAnimation
    if not anim then
        if outcome == "accepted" or outcome == "counter_accepted" then anim = "thumbsup"
        elseif outcome == "counter" then anim = "shrug"
        elseif outcome == "walked_away" or outcome == "locked" then anim = "thumbsdown"
        else anim = "no" end
    end
    if I.Sidebar then
        I.Sidebar.PerformReaction(self, anim, tostring(result.replyText or outcome), 2100)
    end
    if outcome == "accepted" or outcome == "counter_accepted" then
        self.haggleBarOpen = false
        self.statusText = string.format("Haggle locked: %d%% better deal!", math.floor((hs.activeDiscount or 0) * 100 + 0.5))
        self.tradeStatusKind = "success"
    elseif outcome == "walked_away" or outcome == "locked" then
        hs.lockedOut = true
        self.haggleBarOpen = false
        self.statusText = "Trader lost patience - prices are final today."
        self.tradeStatusKind = "failure"
    elseif outcome == "counter" and hs.counterDiscount then
        self.statusText = string.format("Counter-offer: %d%% off - accept or push again.",
            math.floor(hs.counterDiscount * 100 + 0.5))
        self.tradeStatusKind = "refresh"
    else
        self.statusText = "Offer declined."
        self.tradeStatusKind = "failure"
    end
    self:updateTradeTotalsAndControls(nil, true)
    if type(self.syncHaggleControls) == "function" then self:syncHaggleControls() end
    if type(self.onResponsiveLayout) == "function" then self:onResponsiveLayout() end
    return true
end

return UI.TradeWindow
