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
local TradeEndpoint = UI.TradeEndpoint
local Options = require "PsychopatzCore/UI/PsychopatzCommandHubOptions"
local TooltipHost = require "PsychopatzCore/UI/Inventory/PsychopatzInventoryTooltipHost"

ISPsychopatzTradeWindow = ISPsychopatzTradeWindow or UI.Window:derive("ISPsychopatzTradeWindow")

local OPACITY_TARGET_ID = "PsychopatzCore.TradeWindow"
local HEADER_HEIGHT = 28
local TRADE_FOOTER_HEIGHT = 78
local TRADE_STATUS_OFFSET = 38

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
        if ok and value and value ~= "" and value ~= key then return value end
    end
    return fallback
end

TradeWindow.Internal = {
    TRADE_COLUMNS = TRADE_COLUMNS,
    nowMs = nowMs,
    number = number,
    tr = tr,
}

require "PsychopatzCore/UI/Inventory/PsychopatzTradeWindow_Rows"
require "PsychopatzCore/UI/Inventory/PsychopatzTradeWindow_Actions"

local setListMode = TradeWindow.Internal.setListMode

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
        if list and list.setContentOpacity then list:setContentOpacity(detailOpacity) end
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
        lists = { self.playerList }, minWidths = minimums,
        onColumnResizeEnd = function() self.tradeColumnState:save() end,
    })
    self.playerTradeHeader:setContent(tr("UI_PNC_Trading_Item", "Item"), tradeCells, columns)
    self.npcTradeHeader = CatalogHeader.Create(self, columns, {
        lists = { self.npcList }, minWidths = minimums,
        onColumnResizeEnd = function() self.tradeColumnState:save() end,
    })
    self.npcTradeHeader:setContent(tr("UI_PNC_Trading_Item", "Item"), tradeCells, columns)

    self.tradeResetButton = ISButton:new(8, 440, 92, 22,
        tr("UI_PNC_Trading_Reset", "Reset"), self, ISPsychopatzTradeWindow.onTradeReset)
    self.tradeResetButton:initialise(); self.tradeResetButton:instantiate()
    self:addChild(self.tradeResetButton)

    self.tradeAcceptButton = ISButton:new(108, 440, 180, 22,
        tr("UI_PNC_Trading_Accept", "Accept"), self, ISPsychopatzTradeWindow.onTradeAccept)
    self.tradeAcceptButton:initialise(); self.tradeAcceptButton:instantiate()
    self:addChild(self.tradeAcceptButton)

    self.tradeCancelButton = ISButton:new(316, 440, 180, 22,
        tr("UI_PNC_Trading_Cancel", "Cancel"), self, ISPsychopatzTradeWindow.onTradeCancel)
    self.tradeCancelButton:initialise(); self.tradeCancelButton:instantiate()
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

function ISPsychopatzTradeWindow:close()
    local onClose = self._onCloseCallback
    self._onCloseCallback = nil
    if TooltipHost and TooltipHost.Hide then TooltipHost.Hide(self) end
    if Options and Options.UnregisterTarget then Options.UnregisterTarget(OPACITY_TARGET_ID) end
    TradeWindow.instance = nil
    UI.Window.close(self)
    if type(onClose) == "function" then pcall(onClose, self.tradeSessionStats) end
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
            width = 760, height = 470, minWidth = 600, minHeight = 340,
            maxWidth = 1100, maxHeight = 760, anchor = "center",
        }
        local bounds = Layout.ResolveWindow(spec)
        local screenH = getCore and getCore():getScreenHeight() or 720
        local y = math.max(24, math.min(bounds.y, math.floor((screenH - bounds.height) * 0.28)))
        window = ISPsychopatzTradeWindow:new(bounds.x, y, bounds.width, bounds.height, {
            title = tr("UI_PNC_Trading_Title", "Trading"),
            responsiveSpec = spec,
            persistenceKey = "PsychopatzCore:TradeWindow",
            resizable = true,
        })
        window:initialise(); window:instantiate(); window:addToUIManager()
        TradeWindow.instance = window
    end
    if Options and Options.RegisterTarget then Options.RegisterTarget(OPACITY_TARGET_ID, window) end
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
        npcID = options.npcID, snapshot = snapshot,
        requestSnapshot = options.requestSnapshot, commit = options.commit,
        quoteRowTotal = options.quoteRowTotal, decorateRow = options.decorateRow,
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
