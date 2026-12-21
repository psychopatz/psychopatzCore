require "ISUI/ISButton"
require "PsychopatzCore/UI/PsychopatzUI"
require "PsychopatzCore/UI/Catalog/PsychopatzCatalogHeader"
require "PsychopatzCore/UI/Inventory/PsychopatzInventoryList"
require "PsychopatzCore/UI/Inventory/PsychopatzInventoryModel"
require "PsychopatzCore/UI/Inventory/PsychopatzTradeEndpoint"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.UI = PsychopatzCore.UI or {}
PsychopatzCore.UI.TradeWindow = PsychopatzCore.UI.TradeWindow or {}

local TradeWindow = PsychopatzCore.UI.TradeWindow
local UI = PsychopatzCore.UI
local Layout = UI.Layout
local CatalogHeader = UI.CatalogHeader
local Model = UI.InventoryModel
local TradeEndpoint = UI.TradeEndpoint
local Options = require "PsychopatzCore/UI/PsychopatzCommandHubOptions"
local TooltipHost = require "PsychopatzCore/UI/Inventory/PsychopatzInventoryTooltipHost"

ISPsychopatzTradeWindow = ISPsychopatzTradeWindow or UI.Window:derive("ISPsychopatzTradeWindow")

local OPACITY_TARGET_ID = "PsychopatzCore.TradeWindow"
local HEADER_HEIGHT = 28
local TRADE_FOOTER_HEIGHT = 78
local TRADE_STATUS_OFFSET = 38
local TRADE_PLAYER_ROWS_RECONCILE_RETRIES = 3
local TRADE_PLAYER_ROWS_RECONCILE_INTERVAL_MS = 100
local TRADE_SNAPSHOT_REQUEST_COOLDOWN_MS = 750
local TRADE_SNAPSHOT_REQUEST_TIMEOUT_MS = 4000

local TRADE_COLUMNS = {
    { key = "category", x = 0.44 },
    { key = "availability", x = 0.61 },
    { key = "unitPrice", x = 0.72 },
    { key = "action", x = 0.84 },
}

local function nowMs()
    return (getTimeInMillis and tonumber(getTimeInMillis())) or 0
end

local function number(value, fallback)
    value = tonumber(value)
    return value or fallback or 0
end

local function tr(key, fallback)
    if getText then
        local ok, value = pcall(getText, key)
        if ok and value and value ~= "" and value ~= key then
            return value
        end
    end
    return fallback
end

local function rowQuantity(row)
    return math.max(0, math.floor(number(row and row.availableQuantity, 0)))
end

local function rowMaxQuantity(row)
    if type(row) ~= "table" or row.refused == true then return 0 end
    local available = rowQuantity(row)
    local cap = tonumber(row.maxAcceptQty)
    if cap ~= nil then
        return math.max(0, math.min(available, math.floor(cap)))
    end
    return available
end

local function quoteKey(fullType, itemID)
    return tostring(fullType or "") .. "\031" .. tostring(itemID or "")
end

local function buildSellIndex(endpoint)
    local quoteIndex = {}
    local metaIndex = {}
    local snapshot = endpoint and endpoint.snapshot or {}
    for _, sellRow in ipairs(snapshot.sellRows or {}) do
        local fullType = tostring(sellRow.fullType or "")
        local unitPrice = math.max(0, math.floor(number(sellRow.unitPrice, 0)))
        local meta = {
            unitPrice = unitPrice,
            maxAcceptQty = sellRow.maxAcceptQty ~= nil and math.max(0, math.floor(number(sellRow.maxAcceptQty, 0))) or nil,
            refused = sellRow.refused == true,
            refusedReason = sellRow.refusedReason ~= nil and tostring(sellRow.refusedReason) or nil,
        }
        if fullType ~= "" and type(sellRow.itemIDs) == "table" then
            for _, itemID in ipairs(sellRow.itemIDs) do
                if tostring(itemID or "") ~= "" then
                    local key = quoteKey(fullType, itemID)
                    quoteIndex[key] = unitPrice
                    metaIndex[key] = meta
                end
            end
        end
    end
    return quoteIndex, metaIndex
end

local function findRowSellMeta(row, metaIndex)
    if type(row) ~= "table" or type(metaIndex) ~= "table" then return nil end
    local ids = row.itemIDs
    if type(ids) == "table" then
        local firstMeta = nil
        for i = 1, #ids do
            local meta = metaIndex[quoteKey(row.fullType, ids[i])]
            if meta then
                if not firstMeta then firstMeta = meta end
                if row.refused == true and meta.refused == true then return meta end
                if row.unitPrice == 0 and meta.refused == true then return meta end
                if row.unitPrice and row.unitPrice > 0 and meta.refused ~= true then return meta end
            end
        end
        return firstMeta
    end
    return metaIndex[quoteKey(row.fullType, row.id)]
end

local function playerSellPrice(endpoint, row)
    if row and row.tradeQuote ~= nil then
        return math.max(0, math.floor(number(row.tradeQuote, 0)))
    end
    if endpoint and endpoint.priceFor then
        return endpoint:priceFor(row.fullType, "SELL", row.itemIDs or { row.id })
    end
    return number(row.unitPrice, 0)
end

local function applyDraft(row, draft)
    local key = tostring(row and row.tradeKey or "")
    local quantity = math.max(0, math.floor(number(draft and draft[key], 0)))
    local maximum = rowMaxQuantity(row)
    local refused = row and row.refused == true
    row.selectedQuantity = refused and 0 or math.min(maximum, quantity)
    row.catalogCells = row.catalogCells or {}
    row.catalogColors = row.catalogColors or {}
    if refused then
        row.restricted = true
        row.catalogCells.unitPrice = tostring(row.refusedReason or "Refused")
        row.catalogColors.unitPrice = "muted"
    end
    row.catalogCells.action = tostring(row.selectedQuantity)
    row.catalogControls = {
        action = {
            { id = "trade_minus", title = "-", command = "decrement",
                enabled = not refused and row.selectedQuantity > 0, variant = "quiet" },
            { id = "trade_value", title = tostring(row.selectedQuantity),
                enabled = false, variant = "quiet" },
            { id = "trade_plus", title = "+", command = "increment",
                enabled = not refused and row.selectedQuantity < maximum, variant = "primary" },
        },
    }
end

local function selectedItemIDs(row, requestedQuantity)
    local ids = row and row.itemIDs or { row and row.id }
    local quantities = row and row.itemIDQuantities or nil
    local outputIDs = {}
    local outputQuantities = {}
    local selected = 0
    requestedQuantity = math.max(0, math.floor(number(requestedQuantity, 0)))
    for index = 1, #(ids or {}) do
        if selected >= requestedQuantity then break end
        local itemID = ids[index]
        local available = math.max(1, math.floor(number(
            quantities and quantities[index], 1)))
        local take = math.min(available, requestedQuantity - selected)
        if itemID and take > 0 then
            outputIDs[#outputIDs + 1] = itemID
            outputQuantities[#outputQuantities + 1] = take
            selected = selected + take
        end
    end
    return outputIDs, outputQuantities
end

local function buildPlayerRows(window, player, container)
    local endpoint = window.transferEndpoint
    local quoteIndex, metaIndex = buildSellIndex(endpoint)
    local rows = Model.BuildTradePlayerRows(
        container, player, nil, nil,
        {
            stateSignatureCache = window.tradeStateSignatureCache,
            quoteForItem = function(item)
                return quoteIndex[quoteKey(
                    item and item.fullType,
                    item and item.id
                )] or 0
            end,
            includeItem = function(_item, fullType, itemID)
                local key = quoteKey(fullType, itemID)
                local meta = metaIndex[key]
                return (quoteIndex[key] or 0) > 0 or (meta ~= nil and meta.refused == true)
            end,
        }
    )
    local pricedRows = {}
    local refusedRows = {}
    for index = 1, #rows do
        local row = rows[index]
        row.unitPrice = math.max(0, math.floor(number(
            playerSellPrice(endpoint, row), 0)))
        local meta = findRowSellMeta(row, metaIndex)
        if meta then
            if meta.maxAcceptQty ~= nil then
                row.maxAcceptQty = meta.maxAcceptQty
            end
            if meta.refused == true then
                row.refused = true
                row.refusedReason = meta.refusedReason
            end
        end
        row.catalogCells = row.catalogCells or {}
        row.catalogColors = row.catalogColors or {}
        if row.refused == true then
            row.restricted = true
            row.catalogCells.unitPrice = tostring(row.refusedReason or "Refused")
            row.catalogColors.unitPrice = "muted"
            applyDraft(row, window.tradeDraft and window.tradeDraft.sell)
            refusedRows[#refusedRows + 1] = row
        else
            row.catalogCells.unitPrice = "$" .. tostring(row.unitPrice)
            row.catalogColors.unitPrice = "success"
            applyDraft(row, window.tradeDraft and window.tradeDraft.sell)
            if row.unitPrice > 0 then
                pricedRows[#pricedRows + 1] = row
            end
        end
    end
    for index = 1, #refusedRows do
        pricedRows[#pricedRows + 1] = refusedRows[index]
    end
    return pricedRows
end

local function refreshList(list, rows)
    if not list then return end
    list:clear()
    for index = 1, #(rows or {}) do
        local row = rows[index]
        list:addItem(row.name, row)
    end
end

local function setListMode(list, window)
    if not list then return end
    list.selectOnly = true
    list.catalogColumns = window.tradeColumnState
        and window.tradeColumnState.columns or TRADE_COLUMNS
    list.onCatalogControl = function(_, row, key, control, button)
        if window and window.onTradeCatalogControl then
            return window:onTradeCatalogControl(row, key, control, button)
        end
        return false
    end
    list.ownerWindow = window
end

local function requestTradeSnapshot(window, now)
    if not window.tradeQuotesStale then return false end
    local nextAt = tonumber(window.tradeSnapshotRequestNextAt)
    if nextAt and now < nextAt then return false end
    local requestedAt = tonumber(window.tradeSnapshotRequestAt)
    local deadlineAt = tonumber(window.tradeSnapshotRequestDeadlineAt)
    if requestedAt and deadlineAt and now < deadlineAt then return false end
    local endpoint = window.transferEndpoint
    if not endpoint or type(endpoint.requestSnapshot) ~= "function" then
        return false
    end
    local ok = endpoint:requestSnapshot()
    window.tradeSnapshotRequestNextAt = now + TRADE_SNAPSHOT_REQUEST_COOLDOWN_MS
    if ok == true then
        window.tradeSnapshotRequestAt = now
        window.tradeSnapshotRequestDeadlineAt = now + TRADE_SNAPSHOT_REQUEST_TIMEOUT_MS
    else
        window.tradeSnapshotRequestAt = nil
        window.tradeSnapshotRequestDeadlineAt = nil
    end
    return ok == true
end

function ISPsychopatzTradeWindow:initialise()
    UI.Window.initialise(self)
    if Options and Options.ApplyOpacity and Options.GetOpacity then
        Options.ApplyOpacity(self, Options.GetOpacity())
    end
end

function ISPsychopatzTradeWindow:applyOpacityStyle()
    if not Options or not Options.GetContentOpacitySignature then return false end
    local signature = Options.GetContentOpacitySignature()
    if self.lastContentOpacitySignature == signature then return false end
    local surfaceOpacity = Options.GetContentOpacity("surface")
    local detailOpacity = Options.GetContentOpacity("detail")
    self.contentSurfaceOpacity = surfaceOpacity
    self.contentDetailOpacity = detailOpacity
    self.contentOpacity = detailOpacity
    for _, list in ipairs({ self.playerList, self.npcList }) do
        Options.ApplySurfaceOpacity(list, "detail")
        if list and list.setContentOpacity then
            list:setContentOpacity(detailOpacity)
        end
    end
    self.lastContentOpacitySignature = signature
    return true
end

function ISPsychopatzTradeWindow:createChildren()
    UI.Window.createChildren(self)
    self.playerList = PsychopatzCore.UI.InventoryList:new(8, 76, 300, 360, self, "player")
    self.playerList:initialise()
    self.playerList:instantiate()
    self:addChild(self.playerList)

    self.npcList = PsychopatzCore.UI.InventoryList:new(316, 76, 300, 360, self, "npc")
    self.npcList:initialise()
    self.npcList:instantiate()
    self:addChild(self.npcList)

    self.tradeColumnState = CatalogHeader.CreateColumnState({
        namespace = "PsychopatzTradeUI",
        fileName = "PsychopatzCore_TradeUI.txt",
        key = "tradeColumns",
        columns = TRADE_COLUMNS,
    })
    local columns = self.tradeColumnState.columns
    local minimums = { 110, 80, 70, 80, 80 }
    local tradeCells = {
        category = tr("UI_PNC_Trading_Category", "Category"),
        availability = tr("UI_PNC_Trading_Available", "Available"),
        unitPrice = tr("UI_PNC_Trading_Price", "Price"),
        action = tr("UI_PNC_Trading_Offer", "Offer"),
    }
    self.playerTradeHeader = CatalogHeader.Create(self, columns, {
        lists = { self.playerList },
        minWidths = minimums,
        onColumnResizeEnd = function() self.tradeColumnState:save() end,
    })
    self.playerTradeHeader:setContent(tr("UI_PNC_Trading_Item", "Item"), tradeCells, columns)
    self.npcTradeHeader = CatalogHeader.Create(self, columns, {
        lists = { self.npcList },
        minWidths = minimums,
        onColumnResizeEnd = function() self.tradeColumnState:save() end,
    })
    self.npcTradeHeader:setContent(tr("UI_PNC_Trading_Item", "Item"), tradeCells, columns)

    self.tradeResetButton = ISButton:new(8, 440, 92, 22,
        tr("UI_PNC_Trading_Reset", "Reset"), self, ISPsychopatzTradeWindow.onTradeReset)
    self.tradeResetButton:initialise()
    self.tradeResetButton:instantiate()
    self:addChild(self.tradeResetButton)

    self.tradeAcceptButton = ISButton:new(108, 440, 180, 22,
        tr("UI_PNC_Trading_Accept", "Accept"), self, ISPsychopatzTradeWindow.onTradeAccept)
    self.tradeAcceptButton:initialise()
    self.tradeAcceptButton:instantiate()
    self:addChild(self.tradeAcceptButton)

    self.tradeCancelButton = ISButton:new(316, 440, 180, 22,
        tr("UI_PNC_Trading_Cancel", "Cancel"), self, ISPsychopatzTradeWindow.onTradeCancel)
    self.tradeCancelButton:initialise()
    self.tradeCancelButton:instantiate()
    self:addChild(self.tradeCancelButton)

    setListMode(self.playerList, self)
    setListMode(self.npcList, self)
    self:onResponsiveLayout()
end

function ISPsychopatzTradeWindow:onResponsiveLayout()
    if not self.playerList or not self.npcList then return end
    local titleHeight = self:titleBarHeight()
    local top = titleHeight + 74
    local bottom = TRADE_FOOTER_HEIGHT + self:resizeWidgetHeight()
    local gap = 8
    local paneWidth = math.max(180, math.floor((self.width - gap * 3) / 2))
    local listHeight = math.max(120, self.height - top - bottom)
    local buttonY = top + listHeight + 4
    local traderX = gap * 2 + paneWidth
    Layout.SetBounds(self.playerList, gap, top, paneWidth, listHeight)
    Layout.SetBounds(self.npcList, traderX, top, paneWidth, listHeight)
    if self.playerTradeHeader then
        Layout.SetBounds(self.playerTradeHeader, gap, top - HEADER_HEIGHT, paneWidth, HEADER_HEIGHT)
        if self.playerTradeHeader.layoutSplitters then self.playerTradeHeader:layoutSplitters() end
    end
    if self.npcTradeHeader then
        Layout.SetBounds(self.npcTradeHeader, traderX, top - HEADER_HEIGHT, paneWidth, HEADER_HEIGHT)
        if self.npcTradeHeader.layoutSplitters then self.npcTradeHeader:layoutSplitters() end
    end
    Layout.SetBounds(self.tradeResetButton, gap, buttonY, 92, 22)
    Layout.SetBounds(self.tradeAcceptButton, gap + 100, buttonY, math.max(80, paneWidth - 100), 22)
    Layout.SetBounds(self.tradeCancelButton, traderX, buttonY, paneWidth, 22)
    self.playerPaneX = gap
    self.npcPaneX = traderX
    self.paneWidth = paneWidth
    self.headingY = titleHeight + 8
    self.footerY = buttonY + 27
    self.statusY = self.footerY + TRADE_STATUS_OFFSET
end

function ISPsychopatzTradeWindow:setTransferEndpoint(endpoint, titleName)
    self.transferEndpoint = endpoint
    self.tradeMode = true
    self.npcId = endpoint and endpoint.npcID or nil
    self.npcDisplayName = titleName
    self.tradeDraft = { buy = {}, sell = {} }
    self.tradeSessionStats = { buys = 0, sells = 0, trades = 0 }
    self.tradePending = false
    self.tradeStateSignatureCache = {}
    self.tradeQuotesStale = false
    self.tradeSnapshotRequestAt = nil
    self.tradeSnapshotRequestDeadlineAt = nil
    self.tradeSnapshotRequestNextAt = nil
    self.tradeSnapshotRevision = nil
    self.tradeSnapshotGeneration = endpoint and endpoint.snapshotGeneration and endpoint:snapshotGeneration() or nil
    self.tradeInventoryDirty = true
    self.tradePlayerContainerID = nil
    self.tradePlayerRowsReconcileRetries = 0
    self.tradePlayerRowsReconcileNextAt = nil
    self.statusText = nil
    self.tradeStatusKind = nil
    setListMode(self.playerList, self)
    setListMode(self.npcList, self)
    self:refreshInventory(true)
    self:onResponsiveLayout()
end

function ISPsychopatzTradeWindow:markTradeInventoryDirty()
    self.tradeInventoryDirty = true
    self.contextSignature = nil
    return true
end

function ISPsychopatzTradeWindow:refreshInventory(force)
    local player = getSpecificPlayer and getSpecificPlayer(0)
        or getPlayer and getPlayer() or nil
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
        for index = 1, #refusedSellRows do
            acceptedSellRows[#acceptedSellRows + 1] = refusedSellRows[index]
        end
        playerRows = acceptedSellRows
    end
    for index = 1, #stockRows do
        applyDraft(stockRows[index], self.tradeDraft.buy)
        if type(endpoint.decorateRow) == "function" then
            endpoint:decorateRow("buy", stockRows[index])
        end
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
    if self.setTitle then
        self:setTitle(tr("UI_PNC_Trading_Title", "Trading") .. " - " .. self.npcDisplayName)
    end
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
            if hasQuoter then
                output.sellTotal = output.sellTotal + math.max(0, math.floor(number(endpoint:quoteRowTotal("sell", row, quantity), 0)))
            else
                output.sellTotal = output.sellTotal + quantity * math.max(0, math.floor(number(row.unitPrice, 0)))
            end
        end
    end
    for _, row in ipairs(self.tradeStockRows or {}) do
        local quantity = math.max(0, math.floor(number(row.selectedQuantity, 0)))
        output.buyQuantity = output.buyQuantity + quantity
        if quantity > 0 then
            if hasQuoter then
                output.buyTotal = output.buyTotal + math.max(0, math.floor(number(endpoint:quoteRowTotal("buy", row, quantity), 0)))
            else
                output.buyTotal = output.buyTotal + quantity * math.max(0, math.floor(number(row.unitPrice, 0)))
            end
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
        if self.playerList and self.playerList.invalidateCatalogControls then
            self.playerList:invalidateCatalogControls()
        end
        if self.npcList and self.npcList.invalidateCatalogControls then
            self.npcList:invalidateCatalogControls()
        end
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

function ISPsychopatzTradeWindow:onInventoryRowClick(_, row)
    return self:changeTradeQuantity(row, 1)
end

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
                fullType = row.fullType,
                quantity = row.selectedQuantity,
                itemIDs = itemIDs,
                itemIDQuantities = itemIDQuantities,
            }
        end
    end
    return buyRows, sellRows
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
    self.tradePending = true
    self.statusText = tr("UI_PNC_Trading_Submitting", "Submitting trade...")
    self.tradeStatusKind = "pending"
    self.tradeAcceptButton:setEnable(false)
    local ok, reason = self.transferEndpoint:commit(buyRows, sellRows)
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

function ISPsychopatzTradeWindow:onTradeReset()
    self.tradeDraft = { buy = {}, sell = {} }
    self.tradePending = false
    self.tradeStatusKind = nil
    self.statusText = nil
    self.tradePlayerRowsReconcileRetries = 0
    self.tradePlayerRowsReconcileNextAt = nil
    if not self.tradeInventoryDirty and self.tradePlayerRows and self.tradeStockRows then
        for index = 1, #self.tradePlayerRows do
            applyDraft(self.tradePlayerRows[index], self.tradeDraft.sell)
        end
        for index = 1, #self.tradeStockRows do
            applyDraft(self.tradeStockRows[index], self.tradeDraft.buy)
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
        local buyQty = 0
        local sellQty = 0
        if type(self.tradeDraft) == "table" then
            for _, qty in pairs(self.tradeDraft.buy or {}) do
                buyQty = buyQty + math.max(0, math.floor(number(qty, 0)))
            end
            for _, qty in pairs(self.tradeDraft.sell or {}) do
                sellQty = sellQty + math.max(0, math.floor(number(qty, 0)))
            end
        end
        if buyQty == 0 then buyQty = math.max(0, math.floor(number(result.buyQuantity, 0))) end
        if sellQty == 0 then sellQty = math.max(0, math.floor(number(result.sellQuantity, 0))) end
        stats.buys = stats.buys + buyQty
        stats.sells = stats.sells + sellQty
        stats.trades = stats.trades + 1
        self.tradeSessionStats = stats
        self.tradeDraft = { buy = {}, sell = {} }
        self.tradeStatusKind = "success"
        self.statusText = tr("UI_PNC_Trading_Complete", "Trade complete")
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

function ISPsychopatzTradeWindow:close()
    local onClose = self._onCloseCallback
    self._onCloseCallback = nil
    if TooltipHost and TooltipHost.Hide then TooltipHost.Hide(self) end
    if Options and Options.UnregisterTarget then Options.UnregisterTarget(OPACITY_TARGET_ID) end
    TradeWindow.instance = nil
    UI.Window.close(self)
    if type(onClose) == "function" then
        pcall(onClose, self.tradeSessionStats)
    end
end

function ISPsychopatzTradeWindow:new(x, y, width, height, options)
    local o = UI.Window.new(self, x, y, width, height, options or {})
    o.resizable = true
    o.tradeMode = true
    return o
end

local function getOrCreateWindow()
    local window = TradeWindow.instance
    if not window then
        local spec = {
            width = 760, height = 470,
            minWidth = 600, minHeight = 340,
            maxWidth = 1100, maxHeight = 760,
            anchor = "center",
        }
        local bounds = Layout.ResolveWindow(spec)
        local screenH = getCore and getCore():getScreenHeight() or 720
        -- Shift slightly upward so the kept-visible CONVERSATION LOG fits below cleanly.
        local y = math.max(24, math.min(bounds.y, math.floor((screenH - bounds.height) * 0.28)))
        window = ISPsychopatzTradeWindow:new(bounds.x, y, bounds.width, bounds.height, {
            title = tr("UI_PNC_Trading_Title", "Trading"),
            responsiveSpec = spec,
            persistenceKey = "PsychopatzCore:TradeWindow",
            resizable = true,
        })
        window:initialise()
        window:instantiate()
        window:addToUIManager()
        TradeWindow.instance = window
    end
    if Options and Options.RegisterTarget then
        Options.RegisterTarget(OPACITY_TARGET_ID, window)
    end
    window:setVisible(true)
    if window.setAlwaysOnTop then window:setAlwaysOnTop(true) end
    return window
end

function TradeWindow.Open(traderID, snapshot, options)
    options = type(options) == "table" and options or {}
    local window = getOrCreateWindow()
    window._titleNameOverride = options.titleName
    window._titleResolver = options.titleResolver
    window._onCloseCallback = options.onClose
    local endpoint = TradeEndpoint.New(traderID, {
        npcID = options.npcID,
        snapshot = snapshot,
        requestSnapshot = options.requestSnapshot,
        commit = options.commit,
        quoteRowTotal = options.quoteRowTotal,
        decorateRow = options.decorateRow,
    })
    window:setTransferEndpoint(endpoint, options.titleName)
    window:bringToTop()
    return window
end

function TradeWindow.OnTradeResult(result)
    local window = TradeWindow.instance
    if not window or not result then return false end
    return window:applyTradeResult(result)
end

function TradeWindow.Close()
    if TradeWindow.instance then TradeWindow.instance:close() end
end

require "PsychopatzCore/UI/Inventory/PsychopatzTradeWindow_Presentation"

return TradeWindow
