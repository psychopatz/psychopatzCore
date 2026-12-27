-- Trade refresh, tabbed BUY/SELL switching, Deal-First Haggle state & math,
-- totals/weight/wallet validation, interactive portrait reactions, shortfall
-- gift modal, and commit handlers. Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.UI = PsychopatzCore.UI or {}
local UI = PsychopatzCore.UI
local Model = UI.InventoryModel
local I = UI.TradeWindow.Internal
local nowMs, number, tr = I.nowMs, I.number, I.tr
local applyDraft, rowMaxQuantity, selectedItemIDs = I.applyDraft, I.rowMaxQuantity, I.selectedItemIDs
local buildPlayerRows, refreshList, requestTradeSnapshot = I.buildPlayerRows, I.refreshList, I.requestTradeSnapshot
local countPlayerWallet = I.countPlayerWallet

local TRADE_PLAYER_ROWS_RECONCILE_RETRIES = 3
local TRADE_PLAYER_ROWS_RECONCILE_INTERVAL_MS = 100

local function rowUnitWeight(row)
    if type(row) ~= "table" then return 0 end
    local w = tonumber(row.weight) or 0
    local stack = math.max(1, math.floor(number(row.stack or row.availableQuantity, 1)))
    if row.grouped == true and stack > 1 then
        return w / stack
    end
    return w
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
    self.collapsedCategories = self.collapsedCategories or { sell = {}, buy = {} }
    if side == nil or side == "sell" then
        refreshList(self.playerList, self.tradePlayerRows or {}, self.collapsedCategories.sell, self.playerSearchText)
    end
    if side == nil or side == "buy" then
        refreshList(self.npcList, self.tradeStockRows or {}, self.collapsedCategories.buy, self.npcSearchText, self:stockFilterOptions())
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
            self.tradeDraft[side][key] = anyQueued and 0 or rowMaxQuantity(r)
            applyDraft(r, self.tradeDraft[side], self.transferEndpoint)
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

function ISPsychopatzTradeWindow:refreshInventory(force)
    local player = getSpecificPlayer and getSpecificPlayer(0) or getPlayer and getPlayer() or nil
    local endpoint = self.transferEndpoint
    if not endpoint or endpoint.kind ~= "trade" then return end
    local now = nowMs()
    local endpointGeneration = endpoint.snapshotGeneration and endpoint:snapshotGeneration() or nil
    if endpointGeneration ~= nil and tostring(self.tradeSnapshotGeneration or "") ~= tostring(endpointGeneration) then
        self.tradeSnapshotGeneration = endpointGeneration
        self.tradeStateSignatureCache = {}
        self.tradeQuotesStale = false
        self.tradeSnapshotRequestAt = nil
        self.tradeSnapshotRequestDeadlineAt = nil
        self.tradeSnapshotRequestNextAt = nil
        if self.tradeStatusKind == "refresh" then
            self.tradeStatusKind = nil
            self.statusText = nil
        end
        self.tradeInventoryDirty = true
        self.contextSignature = nil
    end
    requestTradeSnapshot(self, now)
    local reconcileRetries = tonumber(self.tradePlayerRowsReconcileRetries) or 0
    if force ~= true and reconcileRetries > 0 and now >= (tonumber(self.tradePlayerRowsReconcileNextAt) or now) then
        self.tradeInventoryDirty = true
        self.tradePlayerRowsReconcileRetries = reconcileRetries - 1
        self.tradePlayerRowsReconcileNextAt = now + TRADE_PLAYER_ROWS_RECONCILE_INTERVAL_MS
    end
    if force == true then self.tradeInventoryDirty = true end
    local endpointRevision = endpoint.revision and endpoint:revision() or 0
    if not self.tradeInventoryDirty and self.tradePlayerRows and self.tradeStockRows
        and tostring(self.tradeSnapshotRevision or "") == tostring(endpointRevision)
        and tostring(self.tradePlayerContainerID or "root") == tostring(self.selectedPlayerContainer or "root")
    then
        return
    end
    self.tradeDraft = self.tradeDraft or { buy = {}, sell = {} }
    self.playerWallet = countPlayerWallet(player)
    self.playerContainers = Model.BuildPlayerContainers(player)
    self.selectedPlayerContainer = self.selectedPlayerContainer or "root"
    local playerContainer = Model.FindContainer(self.playerContainers, self.selectedPlayerContainer)
    if not playerContainer then
        self.selectedPlayerContainer = "root"
        playerContainer = Model.FindContainer(self.playerContainers, "root")
    end
    if self.bagCycleButton and playerContainer then
        local bagLabel = tostring(playerContainer.label or "All Bags")
        if self.bagCycleButton.setTitle then self.bagCycleButton:setTitle(bagLabel) end
    end

    -- Hydrate authoritative haggle session status & live social mood from snapshot
    local snap = endpoint.snapshot
    if type(snap) == "table" and I.Sidebar and type(I.Sidebar.HydrateFromSnapshot) == "function" then
        I.Sidebar.HydrateFromSnapshot(self, snap)
    end
    if type(snap) == "table" and type(snap.haggle) == "table" then
        self.haggleState = {
            patience = tonumber(snap.haggle.patience) or 3,
            maxPatience = tonumber(snap.haggle.maxPatience) or 3,
            lockedOut = snap.haggle.lockedOut == true,
            activeDiscount = tonumber(snap.haggle.activeDiscount) or 0,
            counterDiscount = tonumber(snap.haggle.counterDiscount) or nil,
            demeanorLabel = snap.haggle.demeanorLabel,
            demeanorTone = snap.haggle.demeanorTone,
        }
    end

    local playerRows = buildPlayerRows(self, player, playerContainer)
    local stockRows = endpoint:rows()
    for index = 1, #playerRows do
        local row = playerRows[index]
        if type(endpoint.decorateRow) == "function" then
            endpoint:decorateRow("sell", row)
        end
        applyDraft(row, self.tradeDraft.sell, endpoint)
    end
    for index = 1, #stockRows do
        if type(endpoint.decorateRow) == "function" then
            endpoint:decorateRow("buy", stockRows[index])
        end
        applyDraft(stockRows[index], self.tradeDraft.buy, endpoint)
    end

    self.tradePlayerRows = playerRows
    self.tradeStockRows = stockRows
    self.playerRowsCache = playerRows
    self:refreshVisibleCatalogs(nil)

    local resolvedName = self._titleNameOverride
        or (type(self._titleResolver) == "function" and self._titleResolver(endpoint.id, endpoint.snapshot))
        or (endpoint.snapshot and (endpoint.snapshot.publicName or endpoint.snapshot.displayName or endpoint.snapshot.traderName))
        or "Trader"
    self.npcDisplayName = tostring(resolvedName)
    if self.setTitle then self:setTitle(tr("UI_PNC_Trading_Title", "Trading") .. " - " .. self.npcDisplayName) end

    self:updateTradeTotalsAndControls(nil, true)
    self.contextSignature = tostring(endpoint:revision()) .. "|" .. tostring(#playerRows) .. "|" .. tostring(#stockRows)
    self.tradeInventoryDirty = false
    self.tradePresentationDirty = true
    self.tradeSnapshotRevision = endpointRevision
    self.tradePlayerContainerID = tostring(self.selectedPlayerContainer or "root")
end

function ISPsychopatzTradeWindow:getTradeTotals()
    local output = {
        buyQuantity = 0, sellQuantity = 0,
        buyTotal = 0, sellTotal = 0,
        buyWeight = 0, sellWeight = 0,
    }
    local endpoint = self.transferEndpoint
    local hasQuoter = endpoint and type(endpoint.quoteRowTotal) == "function"
    for _, row in ipairs(self.tradePlayerRows or {}) do
        local quantity = math.max(0, math.floor(number(row.selectedQuantity, 0)))
        output.sellQuantity = output.sellQuantity + quantity
        if quantity > 0 then
            local add = hasQuoter and endpoint:quoteRowTotal("sell", row, quantity) or (quantity * row.unitPrice)
            output.sellTotal = output.sellTotal + math.max(0, math.floor(number(add, 0)))
            output.sellWeight = output.sellWeight + rowUnitWeight(row) * quantity
        end
    end
    for _, row in ipairs(self.tradeStockRows or {}) do
        local quantity = math.max(0, math.floor(number(row.selectedQuantity, 0)))
        output.buyQuantity = output.buyQuantity + quantity
        if quantity > 0 then
            local add = hasQuoter and endpoint:quoteRowTotal("buy", row, quantity) or (quantity * row.unitPrice)
            output.buyTotal = output.buyTotal + math.max(0, math.floor(number(add, 0)))
            output.buyWeight = output.buyWeight + rowUnitWeight(row) * quantity
        end
    end
    output.netTotal = output.buyTotal - output.sellTotal
    output.grossTotal = output.buyTotal + output.sellTotal
    local activeDisc = self.haggleState and tonumber(self.haggleState.activeDiscount) or 0
    local effNet, savings = self:computeHaggledNet(output, activeDisc)
    output.effectiveNetTotal = effNet
    output.haggleSavings = savings
    return output
end

function ISPsychopatzTradeWindow:validateCurrentDeal(totals)
    totals = totals or self:getTradeTotals()
    if self.tradePending then return false, "Submitting trade..." end
    if self.tradeQuotesStale then return false, "Refreshing trader quotes..." end
    if totals.buyQuantity <= 0 and totals.sellQuantity <= 0 then
        return false, "Select items to buy or sell"
    end
    local checkNet = totals.effectiveNetTotal ~= nil and totals.effectiveNetTotal or totals.netTotal
    if self.playerWallet ~= nil and checkNet > self.playerWallet then
        return false, string.format("Need $%d cash (carrying $%d)", checkNet, self.playerWallet)
    end
    if self.transferEndpoint and type(self.transferEndpoint.weight) == "function" then
        local used, maxW = self.transferEndpoint:weight()
        if maxW > 0 and totals.sellWeight > 0 then
            local projected = math.max(0, used - totals.buyWeight) + totals.sellWeight
            if projected > (maxW + 0.01) then
                return false, string.format("Exceeds trader pack capacity (%.1f / %.0f kg)", projected, maxW)
            end
        end
    end
    return true, nil
end

function ISPsychopatzTradeWindow:updateTradeTotalsAndControls(side, skipListRefresh)
    local prevHasCart = self._hasActiveCart == true
    self.tradeTotals = self:getTradeTotals()
    self._hasActiveCart = (self.tradeTotals.buyQuantity + self.tradeTotals.sellQuantity) > 0
    if not self._hasActiveCart and self.haggleBarOpen then
        self.haggleBarOpen = false
    end
    self.tradePresentationDirty = true
    local canAccept, blockReason = self:validateCurrentDeal(self.tradeTotals)
    self.tradeAcceptBlockReason = blockReason
    if self.tradeAcceptButton then
        self.tradeAcceptButton:setEnable(canAccept)
        if self.tradeAcceptButton.setTooltip then
            self.tradeAcceptButton:setTooltip(blockReason)
        else
            self.tradeAcceptButton.tooltip = blockReason
        end
    end
    if type(self.syncHaggleControls) == "function" then
        self:syncHaggleControls()
    end
    if type(self.syncTabButtons) == "function" then
        self:syncTabButtons()
    end
    if prevHasCart ~= self._hasActiveCart and type(self.onResponsiveLayout) == "function" then
        self:onResponsiveLayout()
    end
    if not skipListRefresh then
        local filterMode = tostring(self.stockFilterMode or "all")
        local refreshTarget = (filterMode == "affordable" or filterMode == "queued") and nil or side
        self:refreshVisibleCatalogs(refreshTarget)
    end
end

function ISPsychopatzTradeWindow:onTradeRefusedRowClick(row)
    if not row then return false end
    local reason = tostring(row.refusedReason or "Not interested")
    self.statusText = tostring(row.name or "Item") .. ": " .. reason
    self.tradeStatusKind = "failure"
    if I.Sidebar then
        I.Sidebar.PerformReaction(self, "no", reason, 1400)
    end
    self.tradePresentationDirty = true
    return true
end

function ISPsychopatzTradeWindow:changeTradeQuantity(row, delta)
    if type(row) ~= "table" or row.refused == true or row.categoryHeader == true then return false end
    local side = row.tradeSide == "sell" and "sell" or "buy"
    local key = tostring(row.tradeKey or row.fullType or row.id or "")
    if key == "" then return false end
    self.tradeDraft = self.tradeDraft or { buy = {}, sell = {} }
    local current = math.floor(number(self.tradeDraft[side][key], 0))
    local nextQuantity = math.max(0, math.min(rowMaxQuantity(row), current + math.floor(number(delta, 0))))
    if nextQuantity == current then return true end
    self.tradeDraft[side][key] = nextQuantity
    applyDraft(row, self.tradeDraft[side], self.transferEndpoint)
    -- Subtle live portrait nod when player puts a Wanted or Specialty item on the counter
    if current == 0 and nextQuantity > 0 and I.Sidebar then
        local tag = string.lower(tostring(row.priceTagText or ""))
        if string.find(tag, "wanted", 1, true) then
            I.Sidebar.PerformReaction(self, "thumbsup", "Now that's what I'm looking for.", 1300)
        elseif string.find(tag, "specialty", 1, true) then
            I.Sidebar.PerformReaction(self, "yes", "Good eye.", 1100)
        end
    end
    self:updateTradeTotalsAndControls(side)
    return true
end

function ISPsychopatzTradeWindow:toggleTradeRowMax(row)
    if type(row) ~= "table" or row.refused == true or row.categoryHeader == true then return false end
    local maxQ = rowMaxQuantity(row)
    local cur = math.max(0, math.floor(number(row.selectedQuantity, 0)))
    local delta = (cur >= maxQ) and -cur or (maxQ - cur)
    return self:changeTradeQuantity(row, delta)
end

function ISPsychopatzTradeWindow:onTradeCatalogControl(row, key, control)
    if not row or row.catalogHeader == true or row.categoryHeader == true or key ~= "action" then return false end
    local command = control and control.command
    if command == "decrement" then return self:changeTradeQuantity(row, -1) end
    if command == "increment" then return self:changeTradeQuantity(row, 1) end
    return false
end

function ISPsychopatzTradeWindow:finishSocialEscalationClose(reason)
    local convo = PsychopatzCore and PsychopatzCore.Conversation or nil
    local view = convo and convo.instance or nil
    self:close({ suppressResume = true, immediate = true, reason = reason or "social_escalation" })
    if view and view.closing ~= true and type(view.close) == "function" then
        view:close(reason or "social_escalation", { immediate = true })
    end
    return true
end

function ISPsychopatzTradeWindow:onSocialEscalationClose(args)
    args = type(args) == "table" and args or {}
    local isAggro = args.aggro == true or args.escalationAction == "aggro"
    local reason = args.escalationExit or (isAggro and "social_aggro" or "social_escalation")
    if isAggro then
        -- Immediate 0ms teardown on aggro so the player can draw a weapon & defend!
        local p = (getSpecificPlayer and getSpecificPlayer(0)) or (getPlayer and getPlayer()) or nil
        if p and type(p.Say) == "function" and type(args.responseText) == "string" and args.responseText ~= "" then
            pcall(p.Say, p, "[" .. tostring(self.npcDisplayName or "Trader") .. ": " .. args.responseText .. "]")
        end
        return self:finishSocialEscalationClose(reason)
    end
    -- Tier 3 Cut-Off: lock controls & show final line cleanly for 2.0s, then atomic teardown
    self._socialCloseReason = reason
    self._socialCloseLine = tostring(args.responseText or "Trade's over - pack's closed.")
    self._socialCloseAtMs = nowMs() + 2000
    self.statusText = "Trader cut you off - closing..."
    self.tradeStatusKind = "failure"
    self.haggleBarOpen = false
    if self.tradeAcceptButton and self.tradeAcceptButton.setEnable then self.tradeAcceptButton:setEnable(false) end
    if self.haggleToggleButton and self.haggleToggleButton.setEnable then self.haggleToggleButton:setEnable(false) end
    if self.tradeResetButton and self.tradeResetButton.setEnable then self.tradeResetButton:setEnable(false) end
    if I.Sidebar and type(I.Sidebar.SyncChatFromHost) == "function" then
        I.Sidebar.SyncChatFromHost(self, true)
    end
    self.tradePresentationDirty = true
    return true
end

function ISPsychopatzTradeWindow:onTradeChatSubmit(rawText, entryWidget)
    if self._socialCloseAtMs ~= nil then return false end
    local entry = entryWidget or self.chatEntry
    local raw = rawText
    if raw == nil and entry and type(entry.getText) == "function" then
        raw = tostring(entry:getText() or "")
    end
    raw = string.gsub(string.gsub(tostring(raw or ""), "^%s+", ""), "%s+$", "")
    if raw == "" then return false end
    local host = self.conversationHost
    if host and type(host.submitText) == "function" then
        local ok = host:submitText(raw, entry)
        if I.Sidebar and type(I.Sidebar.TickHost) == "function" then
            I.Sidebar.TickHost(self)
        end
        return ok ~= false
    end
    return false
end

function ISPsychopatzTradeWindow:tradeRequestRows()
    local buyRows, sellRows = {}, {}
    for _, row in ipairs(self.tradeStockRows or {}) do
        if row.selectedQuantity and row.selectedQuantity > 0 then
            buyRows[#buyRows + 1] = { fullType = row.fullType, quantity = row.selectedQuantity }
        end
    end
    for _, row in ipairs(self.tradePlayerRows or {}) do
        if row.selectedQuantity and row.selectedQuantity > 0 then
            local itemIDs, itemIDQuantities = selectedItemIDs(row, row.selectedQuantity)
            sellRows[#sellRows + 1] = {
                fullType = row.fullType, quantity = row.selectedQuantity,
                itemIDs = itemIDs, itemIDQuantities = itemIDQuantities,
            }
        end
    end
    return buyRows, sellRows
end

function ISPsychopatzTradeWindow:submitTradeBasket(buyRows, sellRows, commitOpts)
    if self.tradePending then return false end
    self.tradePending = true
    self.statusText = tr("UI_PNC_Trading_Submitting", "Submitting trade...")
    self.tradeStatusKind = "pending"
    if self.tradeAcceptButton then self.tradeAcceptButton:setEnable(false) end
    local ok, reason = self.transferEndpoint:commit(buyRows, sellRows, commitOpts)
    if ok ~= true then
        self.tradePending = false
        self.tradeStatusKind = "failure"
        self.statusText = tr("UI_PNC_Trading_Failed", "Trade failed") .. ": "
            .. tostring(reason or "unavailable"):gsub("_", " ")
        self:refreshInventory(true)
        return false, reason
    end
    return true
end

function ISPsychopatzTradeWindow:openShortfallGiftModal(buyRows, sellRows, availableCash, shortfall, totalOwed)
    local npcName = tostring(self.npcDisplayName or "Trader")
    local message
    if availableCash > 0 then
        message = string.format(
            "%s only has $%d on hand ($%d short of your $%d payout).\nAccept $%d and gift the remaining $%d? (Improves standing)",
            npcName, availableCash, shortfall, totalOwed, availableCash, shortfall
        )
    else
        message = string.format(
            "%s has no cash on hand.\nGift the full $%d value to them? (Improves standing)",
            npcName, shortfall
        )
    end
    if type(ISModalDialog) == "table" and type(ISModalDialog.new) == "function" then
        local sw = type(getCore) == "function" and getCore() and getCore():getScreenWidth() or 1280
        local sh = type(getCore) == "function" and getCore() and getCore():getScreenHeight() or 720
        local mw, mh = 420, 150
        local modal = ISModalDialog:new(
            math.floor((sw - mw) / 2), math.floor((sh - mh) / 2),
            mw, mh, message, true, self,
            function(target, button)
                if button and button.internal == "YES" and target and target.submitTradeBasket then
                    target:submitTradeBasket(buyRows, sellRows, {
                        acceptShortfallAsGift = true,
                        shortfallValue = shortfall,
                    })
                end
            end
        )
        modal:initialise()
        modal:addToUIManager()
        if modal.bringToTop then modal:bringToTop() end
        self._shortfallGiftModal = modal
        return true, "shortfall_modal_opened"
    end
    self._pendingShortfallGift = {
        buyRows = buyRows, sellRows = sellRows,
        availableCash = availableCash, shortfall = shortfall,
        totalOwed = totalOwed, message = message,
    }
    return true, "shortfall_modal_pending"
end

function ISPsychopatzTradeWindow:onTradeAccept()
    if self.tradePending then return false end
    if self.tradeQuotesStale then
        self.statusText = tr("UI_PNC_Trading_RefreshingQuotes", "Refreshing trader quotes...")
        self.tradeStatusKind = "refresh"
        return false, "trade_snapshot_stale"
    end
    local buyRows, sellRows = self:tradeRequestRows()
    if #buyRows < 1 and #sellRows < 1 then return false end
    local totals = self:getTradeTotals()
    local canAccept, blockReason = self:validateCurrentDeal(totals)
    if not canAccept then
        self.tradeStatusKind = "failure"
        self.statusText = blockReason
        if I.Sidebar then I.Sidebar.PerformReaction(self, "no", blockReason, 1500) end
        return false, blockReason
    end
    local endpoint = self.transferEndpoint
    local snapshot = endpoint and endpoint.snapshot or nil
    local budget = snapshot and tonumber(snapshot.budget) or nil
    local effNet = totals.effectiveNetTotal ~= nil and totals.effectiveNetTotal or totals.netTotal
    if effNet < 0 and budget ~= nil
        and endpoint and endpoint.allowShortfallGift ~= false
    then
        local owed = math.abs(effNet)
        local available = math.max(0, math.floor(budget))
        if owed > available then
            return self:openShortfallGiftModal(buyRows, sellRows, available, owed - available, owed)
        end
    end
    return self:submitTradeBasket(buyRows, sellRows)
end

function ISPsychopatzTradeWindow:onTradeReset()
    self.tradeDraft = { buy = {}, sell = {} }
    self.tradePending = false
    self.haggleBarOpen = false
    self.tradeStatusKind = nil
    self.statusText = nil
    self.tradePlayerRowsReconcileRetries = 0
    self.tradePlayerRowsReconcileNextAt = nil
    if not self.tradeInventoryDirty and self.tradePlayerRows and self.tradeStockRows then
        for index = 1, #self.tradePlayerRows do
            applyDraft(self.tradePlayerRows[index], self.tradeDraft.sell, self.transferEndpoint)
        end
        for index = 1, #self.tradeStockRows do
            applyDraft(self.tradeStockRows[index], self.tradeDraft.buy, self.transferEndpoint)
        end
        self:updateTradeTotalsAndControls(nil)
        return true
    end
    self:markTradeInventoryDirty()
    self:refreshInventory(true)
    return true
end

function ISPsychopatzTradeWindow:onTradeCancel()
    self:close()
    return true
end

function ISPsychopatzTradeWindow:applyTradeResult(result)
    result = type(result) == "table" and result or {}
    self.tradePending = false
    if result.snapshot and self.transferEndpoint and self.transferEndpoint.setSnapshot then
        self.transferEndpoint:setSnapshot(result.snapshot)
    end
    if result.accepted == true then
        local stats = self.tradeSessionStats or { buys = 0, sells = 0, trades = 0 }
        local buyQty, sellQty = 0, 0
        if type(self.tradeDraft) == "table" then
            for _, qty in pairs(self.tradeDraft.buy or {}) do buyQty = buyQty + math.max(0, math.floor(number(qty, 0))) end
            for _, qty in pairs(self.tradeDraft.sell or {}) do sellQty = sellQty + math.max(0, math.floor(number(qty, 0))) end
        end
        if buyQty == 0 then buyQty = math.max(0, math.floor(number(result.buyQuantity, 0))) end
        if sellQty == 0 then sellQty = math.max(0, math.floor(number(result.sellQuantity, 0))) end
        stats.buys = stats.buys + buyQty
        stats.sells = stats.sells + sellQty
        stats.trades = stats.trades + 1
        local gifted = math.max(0, math.floor(number(result.giftedShortfall, 0)))
        if gifted > 0 then
            stats.giftedShortfall = (stats.giftedShortfall or 0) + gifted
            if type(result.giftThankYouLine) == "string" and result.giftThankYouLine ~= "" then
                stats.lastGiftThankYouLine = result.giftThankYouLine
            end
        end
        self.tradeSessionStats = stats
        self.tradeDraft = { buy = {}, sell = {} }
        self.haggleBarOpen = false
        if self.haggleState then
            self.haggleState.activeDiscount = 0
            self.haggleState.counterDiscount = nil
        end
        self.tradeStatusKind = "success"
        if gifted > 0 then
            self.statusText = string.format("Trade complete ($%d gifted - standing improved!)", gifted)
            if I.Sidebar then I.Sidebar.PerformReaction(self, "thankyou", "Thank you!", 2200) end
        else
            self.statusText = tr("UI_PNC_Trading_Complete", "Trade complete")
            if I.Sidebar then I.Sidebar.PerformReaction(self, "thumbsup", "Deal!", 2000) end
        end
        self.tradePlayerRowsReconcileRetries = TRADE_PLAYER_ROWS_RECONCILE_RETRIES
        self.tradePlayerRowsReconcileNextAt = nowMs() + TRADE_PLAYER_ROWS_RECONCILE_INTERVAL_MS
    else
        self.tradeStatusKind = "failure"
        self.statusText = tr("UI_PNC_Trading_Failed", "Trade failed") .. ": "
            .. tostring(result.reason or "rejected"):gsub("_", " ")
        if I.Sidebar then I.Sidebar.PerformReaction(self, "no", "No deal.", 1800) end
        self.tradePlayerRowsReconcileRetries = 0
        self.tradePlayerRowsReconcileNextAt = nil
    end
    self:markTradeInventoryDirty()
    self:refreshInventory(true)
    return result.accepted == true
end
