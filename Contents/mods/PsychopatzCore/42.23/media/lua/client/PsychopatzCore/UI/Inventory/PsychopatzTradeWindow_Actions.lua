-- Trade refresh, totals calculation, draft mutations, and commit/result handlers for TradeWindow.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.UI = PsychopatzCore.UI or {}
local UI = PsychopatzCore.UI
local Model = UI.InventoryModel
local I = UI.TradeWindow.Internal
local nowMs, number, tr = I.nowMs, I.number, I.tr
local applyDraft, rowMaxQuantity, selectedItemIDs = I.applyDraft, I.rowMaxQuantity, I.selectedItemIDs
local buildPlayerRows, refreshList, requestTradeSnapshot = I.buildPlayerRows, I.refreshList, I.requestTradeSnapshot

local TRADE_PLAYER_ROWS_RECONCILE_RETRIES = 3
local TRADE_PLAYER_ROWS_RECONCILE_INTERVAL_MS = 100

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
    self.playerContainers = Model.BuildPlayerContainers(player)
    self.selectedPlayerContainer = self.selectedPlayerContainer or "root"
    local playerContainer = Model.FindContainer(self.playerContainers, self.selectedPlayerContainer)
    if not playerContainer then
        self.selectedPlayerContainer = "root"
        playerContainer = Model.FindContainer(self.playerContainers, "root")
    end
    local playerRows = buildPlayerRows(self, player, playerContainer)
    local stockRows = endpoint:rows()
    local acceptedSellRows, refusedSellRows = nil, nil
    for index = 1, #playerRows do
        local row = playerRows[index]
        if type(endpoint.decorateRow) == "function" then
            endpoint:decorateRow("sell", row)
            if row.refused == true or row.maxAcceptQty ~= nil then
                applyDraft(row, self.tradeDraft.sell)
            end
        end
        if row.refused == true then
            if not refusedSellRows then refusedSellRows = {} end
            refusedSellRows[#refusedSellRows + 1] = row
        elseif refusedSellRows then
            if not acceptedSellRows then
                acceptedSellRows = {}
                for prev = 1, index - 1 do
                    if playerRows[prev].refused ~= true then
                        acceptedSellRows[#acceptedSellRows + 1] = playerRows[prev]
                    end
                end
            end
            acceptedSellRows[#acceptedSellRows + 1] = row
        end
    end
    if refusedSellRows and acceptedSellRows then
        for index = 1, #refusedSellRows do acceptedSellRows[#acceptedSellRows + 1] = refusedSellRows[index] end
        playerRows = acceptedSellRows
    end
    for index = 1, #stockRows do
        applyDraft(stockRows[index], self.tradeDraft.buy)
        if type(endpoint.decorateRow) == "function" then endpoint:decorateRow("buy", stockRows[index]) end
    end
    self.tradePlayerRows = playerRows
    self.tradeStockRows = stockRows
    self.playerRowsCache = playerRows
    refreshList(self.playerList, playerRows)
    refreshList(self.npcList, stockRows)
    local resolvedName = self._titleNameOverride
        or (type(self._titleResolver) == "function" and self._titleResolver(endpoint.id, endpoint.snapshot))
        or (endpoint.snapshot and (endpoint.snapshot.publicName or endpoint.snapshot.displayName or endpoint.snapshot.traderName))
        or "Trader"
    self.npcDisplayName = tostring(resolvedName)
    if self.setTitle then self:setTitle(tr("UI_PNC_Trading_Title", "Trading") .. " - " .. self.npcDisplayName) end
    self.tradeTotals = self:getTradeTotals()
    if self.tradeAcceptButton then
        local hasRows = self.tradeTotals.buyQuantity > 0 or self.tradeTotals.sellQuantity > 0
        self.tradeAcceptButton:setEnable(not self.tradePending and not self.tradeQuotesStale and hasRows)
    end
    self.contextSignature = tostring(endpoint:revision()) .. "|" .. tostring(#playerRows) .. "|" .. tostring(#stockRows)
    self.tradeInventoryDirty = false
    self.tradePresentationDirty = true
    self.tradeSnapshotRevision = endpointRevision
    self.tradePlayerContainerID = tostring(self.selectedPlayerContainer or "root")
end

function ISPsychopatzTradeWindow:getTradeTotals()
    local output = { buyQuantity = 0, sellQuantity = 0, buyTotal = 0, sellTotal = 0 }
    local endpoint = self.transferEndpoint
    local hasQuoter = endpoint and type(endpoint.quoteRowTotal) == "function"
    for _, row in ipairs(self.tradePlayerRows or {}) do
        local quantity = math.max(0, math.floor(number(row.selectedQuantity, 0)))
        output.sellQuantity = output.sellQuantity + quantity
        if quantity > 0 then
            local add = hasQuoter and endpoint:quoteRowTotal("sell", row, quantity) or (quantity * row.unitPrice)
            output.sellTotal = output.sellTotal + math.max(0, math.floor(number(add, 0)))
        end
    end
    for _, row in ipairs(self.tradeStockRows or {}) do
        local quantity = math.max(0, math.floor(number(row.selectedQuantity, 0)))
        output.buyQuantity = output.buyQuantity + quantity
        if quantity > 0 then
            local add = hasQuoter and endpoint:quoteRowTotal("buy", row, quantity) or (quantity * row.unitPrice)
            output.buyTotal = output.buyTotal + math.max(0, math.floor(number(add, 0)))
        end
    end
    output.netTotal = output.buyTotal - output.sellTotal
    return output
end

function ISPsychopatzTradeWindow:updateTradeTotalsAndControls(side)
    self.tradeTotals = self:getTradeTotals()
    self.tradePresentationDirty = true
    if self.tradeAcceptButton then
        local hasRows = self.tradeTotals.buyQuantity > 0 or self.tradeTotals.sellQuantity > 0
        self.tradeAcceptButton:setEnable(not self.tradePending and not self.tradeQuotesStale and hasRows)
    end
    local targetList = side == "sell" and self.playerList or side == "buy" and self.npcList or nil
    if targetList then
        if targetList.invalidateCatalogControls then targetList:invalidateCatalogControls() end
    else
        if self.playerList and self.playerList.invalidateCatalogControls then self.playerList:invalidateCatalogControls() end
        if self.npcList and self.npcList.invalidateCatalogControls then self.npcList:invalidateCatalogControls() end
    end
end

function ISPsychopatzTradeWindow:changeTradeQuantity(row, delta)
    if type(row) ~= "table" or row.refused == true then return false end
    local side = row.tradeSide == "sell" and "sell" or "buy"
    local key = tostring(row.tradeKey or row.fullType or row.id or "")
    if key == "" then return false end
    self.tradeDraft = self.tradeDraft or { buy = {}, sell = {} }
    local current = math.floor(number(self.tradeDraft[side][key], 0))
    local nextQuantity = math.max(0, math.min(rowMaxQuantity(row), current + math.floor(number(delta, 0))))
    if nextQuantity == current then return true end
    self.tradeDraft[side][key] = nextQuantity
    applyDraft(row, self.tradeDraft[side])
    self:updateTradeTotalsAndControls(side)
    return true
end

function ISPsychopatzTradeWindow:onTradeCatalogControl(row, key, control)
    if not row or row.catalogHeader == true or key ~= "action" then return false end
    local command = control and control.command
    if command == "decrement" then return self:changeTradeQuantity(row, -1) end
    if command == "increment" then return self:changeTradeQuantity(row, 1) end
    return false
end

function ISPsychopatzTradeWindow:onInventoryRowClick(_, row) return self:changeTradeQuantity(row, 1) end
function ISPsychopatzTradeWindow:onInventoryRowRightClick() return false end
function ISPsychopatzTradeWindow:onInventoryRowDragStart() return false end
function ISPsychopatzTradeWindow:showTradeContext() return false end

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
            math.floor((sw - mw) / 2),
            math.floor((sh - mh) / 2),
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
    -- Headless / test fallback: record pending confirmation payload so callers/tests can inspect or confirm.
    self._pendingShortfallGift = {
        buyRows = buyRows,
        sellRows = sellRows,
        availableCash = availableCash,
        shortfall = shortfall,
        totalOwed = totalOwed,
        message = message,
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
    local endpoint = self.transferEndpoint
    local snapshot = endpoint and endpoint.snapshot or nil
    local budget = snapshot and tonumber(snapshot.budget) or nil
    if totals.netTotal < 0 and budget ~= nil
        and endpoint and endpoint.allowShortfallGift ~= false
    then
        local owed = math.abs(totals.netTotal)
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
    self.tradeStatusKind = nil
    self.statusText = nil
    self.tradePlayerRowsReconcileRetries = 0
    self.tradePlayerRowsReconcileNextAt = nil
    if not self.tradeInventoryDirty and self.tradePlayerRows and self.tradeStockRows then
        for index = 1, #self.tradePlayerRows do applyDraft(self.tradePlayerRows[index], self.tradeDraft.sell) end
        for index = 1, #self.tradeStockRows do applyDraft(self.tradeStockRows[index], self.tradeDraft.buy) end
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
        self.tradeStatusKind = "success"
        if gifted > 0 then
            self.statusText = string.format(
                "Trade complete ($%d gifted - standing improved!)", gifted
            )
        else
            self.statusText = tr("UI_PNC_Trading_Complete", "Trade complete")
        end
        self.tradePlayerRowsReconcileRetries = TRADE_PLAYER_ROWS_RECONCILE_RETRIES
        self.tradePlayerRowsReconcileNextAt = nowMs() + TRADE_PLAYER_ROWS_RECONCILE_INTERVAL_MS
    else
        self.tradeStatusKind = "failure"
        self.statusText = tr("UI_PNC_Trading_Failed", "Trade failed") .. ": "
            .. tostring(result.reason or "rejected"):gsub("_", " ")
        self.tradePlayerRowsReconcileRetries = 0
        self.tradePlayerRowsReconcileNextAt = nil
    end
    self:markTradeInventoryDirty()
    self:refreshInventory(true)
    return result.accepted == true
end
