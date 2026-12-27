-- Decoupled Core Trading Window (Spacious 2-Column Asymmetric Counter UI).
-- Left (~40%): Unified PsychopatzConversationPortrait (with world backdrop,
--   weather, banner & live animations) + Identity/Wallet/Cash/Pack/Quota card
--   + PsychopatzConversationChat + PsychopatzConversationMsgInput (with full
--   Core NLU autocomplete & Tab accept).
-- Right (~60%): Tabbed BUY (Stock) | SELL (Your Offer) wide catalog with
--   collapsible categories, search + bag/filter pills, shared Counter Cart
--   strip, and expandable inline Deal-First Haggle Bar.
-- Bottom: Unified Barter Settlement Bar (Reset, Buying <-> Selling, Net /
--   Haggled Savings, [Haggle], [Accept Deal], [Close]).
-- Kahlua2-safe Lua 5.1.

require "ISUI/ISButton"
pcall(require, "ISUI/ISTextEntryBox")
require "PsychopatzCore/UI/PsychopatzUI"
require "PsychopatzCore/UI/Inventory/PsychopatzInventoryModel"
require "PsychopatzCore/UI/Trading/PsychopatzTradeEndpoint"
require "PsychopatzCore/UI/Trading/PsychopatzTradeCatalogList"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.UI = PsychopatzCore.UI or {}
PsychopatzCore.UI.TradeWindow = PsychopatzCore.UI.TradeWindow or {}

local TradeWindow = PsychopatzCore.UI.TradeWindow
local UI = PsychopatzCore.UI
local Layout = UI.Layout
local TradeEndpoint = UI.TradeEndpoint
local TradeCatalogList = UI.TradeCatalogList
local Options = require "PsychopatzCore/UI/PsychopatzCommandHubOptions"
local TooltipHost = require "PsychopatzCore/UI/Inventory/PsychopatzInventoryTooltipHost"

ISPsychopatzTradeWindow = ISPsychopatzTradeWindow or UI.Window:derive("ISPsychopatzTradeWindow")

local OPACITY_TARGET_ID = "PsychopatzCore.TradeWindow"
local FOOTER_BAR_HEIGHT = 46
local TAB_BAR_HEIGHT = 26
local SEARCH_BAR_HEIGHT = 22
local FILTER_BAR_HEIGHT = 20
local CART_STRIP_HEIGHT = 48
local HAGGLE_BAR_HEIGHT = 50

local STOCK_FILTERS = {
    { id = "all", label = "All", tooltip = "Show all trader stock." },
    { id = "queued", label = "Queued", tooltip = "Show only items currently in your cart." },
    { id = "special", label = "Special", tooltip = "Show Wanted, Specialty, Shortage, and Event tagged items." },
    { id = "affordable", label = "Afford", tooltip = "Show items within your Wallet + queued Sell offer." },
}

local HAGGLE_PRESETS = {
    { pct = 0.05, label = "5%",  tooltip = "Fair ask (5% better deal - lowest risk)." },
    { pct = 0.10, label = "10%", tooltip = "Fair-bold ask (10% better deal)." },
    { pct = 0.15, label = "15%", tooltip = "Bold ask (15% better deal - moderate risk)." },
    { pct = 0.25, label = "25%", tooltip = "Greedy demand (25% better deal - high risk, costs 2 Patience on miss)." },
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
    nowMs = nowMs,
    number = number,
    tr = tr,
}

require "PsychopatzCore/UI/Trading/PsychopatzTradeWindow_Rows"
require "PsychopatzCore/UI/Trading/PsychopatzTradeWindow_Sidebar"
require "PsychopatzCore/UI/Trading/PsychopatzTradeWindow_Actions"

local I = TradeWindow.Internal

function ISPsychopatzTradeWindow:initialise()
    UI.Window.initialise(self)
    if Options and Options.ApplyWindowOpacity and Options.GetOpacity then
        Options.ApplyWindowOpacity(self, Options.GetOpacity())
    end
end

function ISPsychopatzTradeWindow:getPartOpacity(_, role)
    if not Options then return 0.92 end
    if tostring(role or "surface"):lower() == "detail" then
        if type(Options.GetContentOpacity) == "function" then
            return Options.GetContentOpacity("detail")
        end
        return math.min(1, (Options.GetOpacity and Options.GetOpacity() or 0.92) + 0.08)
    end
    return Options.GetOpacity and Options.GetOpacity() or 0.92
end

function ISPsychopatzTradeWindow:getPartOpacitySignature()
    if Options and type(Options.GetContentOpacitySignature) == "function" then
        return Options.GetContentOpacitySignature()
    end
    return "default"
end

function ISPsychopatzTradeWindow:applyOpacityStyle()
    if not Options or not Options.GetContentOpacitySignature then return false end
    local signature = Options.GetContentOpacitySignature()
    if self.lastContentOpacitySignature == signature then return false end
    local baseOpacity = Options.GetOpacity and Options.GetOpacity() or 0.92
    local surfaceOpacity = Options.GetContentOpacity and Options.GetContentOpacity("surface") or baseOpacity
    local detailOpacity = Options.GetContentOpacity and Options.GetContentOpacity("detail") or baseOpacity
    if Options.ApplyWindowOpacity then
        Options.ApplyWindowOpacity(self, baseOpacity)
    end
    self.commandHubOpacity = baseOpacity
    self.contentSurfaceOpacity = surfaceOpacity
    self.contentDetailOpacity = detailOpacity
    self.contentOpacity = detailOpacity
    for _, list in ipairs({ self.playerList, self.npcList }) do
        if list then
            if type(list.setOpacityValues) == "function" then
                list:setOpacityValues(baseOpacity, detailOpacity)
            elseif type(list.setContentOpacity) == "function" then
                list:setContentOpacity(detailOpacity)
            end
        end
    end
    if self.msgInputPart and type(self.msgInputPart.refreshOpacity) == "function" then
        self.msgInputPart:refreshOpacity()
    end
    self.lastContentOpacitySignature = signature
    return true
end

local function createSearchEntry(parent, onChanged)
    if not ISTextEntryBox or type(ISTextEntryBox.new) ~= "function" then return nil end
    local box = ISTextEntryBox:new("", 0, 0, 120, SEARCH_BAR_HEIGHT)
    box:initialise()
    box:instantiate()
    if box.setClearButton then box:setClearButton(true) end
    if box.setMaxTextLength then box:setMaxTextLength(64) end
    box.onTextChange = function(entry)
        if type(onChanged) == "function" then
            onChanged(entry and entry.getInternalText and entry:getInternalText()
                or entry and entry.getText and entry:getText() or "")
        end
    end
    parent:addChild(box)
    return box
end

function ISPsychopatzTradeWindow:syncTabButtons()
    local active = tostring(self.activeCatalogTab or "buy")
    local totals = self.tradeTotals or { buyQuantity = 0, sellQuantity = 0 }
    local buyCount = #(self.tradeStockRows or {})
    local sellCount = 0
    for _, r in ipairs(self.tradePlayerRows or {}) do
        if r and r.refused ~= true then sellCount = sellCount + 1 end
    end
    local buyTitle = string.format("BUY: STOCK (%d)%s", buyCount,
        (totals.buyQuantity or 0) > 0 and ("  [" .. tostring(totals.buyQuantity) .. "]") or "")
    local sellTitle = string.format("SELL: YOUR OFFER (%d)%s", sellCount,
        (totals.sellQuantity or 0) > 0 and ("  [" .. tostring(totals.sellQuantity) .. "]") or "")

    if self.buyTabButton then
        if self.buyTabButton.setTitle then self.buyTabButton:setTitle(buyTitle) end
        if active == "buy" then
            self.buyTabButton.backgroundColor = { r = 0.22, g = 0.16, b = 0.06, a = 0.94 }
            self.buyTabButton.backgroundColorMouseOver = { r = 0.28, g = 0.20, b = 0.08, a = 0.98 }
            self.buyTabButton.borderColor = { r = 0.96, g = 0.76, b = 0.28, a = 0.96 }
        else
            self.buyTabButton.backgroundColor = { r = 0.06, g = 0.08, b = 0.10, a = 0.72 }
            self.buyTabButton.backgroundColorMouseOver = { r = 0.12, g = 0.15, b = 0.19, a = 0.88 }
            self.buyTabButton.borderColor = { r = 0.26, g = 0.32, b = 0.38, a = 0.75 }
        end
    end
    if self.sellTabButton then
        if self.sellTabButton.setTitle then self.sellTabButton:setTitle(sellTitle) end
        if active == "sell" then
            self.sellTabButton.backgroundColor = { r = 0.07, g = 0.20, b = 0.26, a = 0.94 }
            self.sellTabButton.backgroundColorMouseOver = { r = 0.10, g = 0.28, b = 0.36, a = 0.98 }
            self.sellTabButton.borderColor = { r = 0.35, g = 0.82, b = 0.96, a = 0.96 }
        else
            self.sellTabButton.backgroundColor = { r = 0.06, g = 0.08, b = 0.10, a = 0.72 }
            self.sellTabButton.backgroundColorMouseOver = { r = 0.12, g = 0.15, b = 0.19, a = 0.88 }
            self.sellTabButton.borderColor = { r = 0.26, g = 0.32, b = 0.38, a = 0.75 }
        end
    end
end

function ISPsychopatzTradeWindow:syncStockFilterButtons()
    local active = tostring(self.stockFilterMode or "all")
    for _, entry in ipairs(self.stockFilterButtons or {}) do
        local btn = entry.button
        local isSel = (entry.id == active)
        if btn then
            if isSel then
                btn.backgroundColor = { r = 0.12, g = 0.34, b = 0.44, a = 0.94 }
                btn.backgroundColorMouseOver = { r = 0.16, g = 0.44, b = 0.56, a = 0.98 }
                btn.borderColor = { r = 0.36, g = 0.84, b = 0.96, a = 0.95 }
            else
                btn.backgroundColor = { r = 0.07, g = 0.09, b = 0.12, a = 0.72 }
                btn.backgroundColorMouseOver = { r = 0.14, g = 0.18, b = 0.24, a = 0.90 }
                btn.borderColor = { r = 0.24, g = 0.30, b = 0.36, a = 0.75 }
            end
        end
    end
end

function ISPsychopatzTradeWindow:syncHaggleControls()
    local hasHaggle = self.haggleHandler ~= nil
    local hs = self.haggleState or {}
    local locked = hs.lockedOut == true or (hs.patience ~= nil and hs.patience <= 0)
    local hasCart = self._hasActiveCart == true
    local activeDisc = tonumber(hs.activeDiscount) or 0
    local counterDisc = tonumber(hs.counterDiscount) or nil

    if self.haggleToggleButton then
        if self.haggleToggleButton.setVisible then self.haggleToggleButton:setVisible(hasHaggle) end
        local title = activeDisc > 0
            and string.format("Haggle (-%d%%)", math.floor(activeDisc * 100 + 0.5))
            or (locked and "Haggle (Locked)" or "Haggle")
        if self.haggleToggleButton.setTitle then self.haggleToggleButton:setTitle(title) end
        if self.haggleToggleButton.setEnable then
            self.haggleToggleButton:setEnable(hasHaggle and hasCart and not locked and not self.tradePending)
        end
        if self.haggleToggleButton.setTooltip then
            self.haggleToggleButton:setTooltip(
                locked and "Trader lost patience for haggling today."
                or (not hasCart and "Add items to your cart first to negotiate the deal.")
                or "Negotiate a better price on the items currently on the counter."
            )
        end
    end

    local barOpen = hasHaggle and self.haggleBarOpen == true
    local askPct = tonumber(self.haggleAskDiscount) or 0.10
    for _, entry in ipairs(self.hagglePresetButtons or {}) do
        local btn = entry.button
        if btn then
            if btn.setVisible then btn:setVisible(barOpen) end
            if btn.setEnable then btn:setEnable(barOpen and not locked and not self.hagglePending) end
            local isSel = math.abs(entry.pct - askPct) < 0.005
            if isSel then
                btn.backgroundColor = { r = 0.28, g = 0.21, b = 0.05, a = 0.96 }
                btn.borderColor = { r = 0.98, g = 0.80, b = 0.26, a = 0.96 }
            else
                btn.backgroundColor = { r = 0.08, g = 0.10, b = 0.12, a = 0.82 }
                btn.borderColor = { r = 0.30, g = 0.36, b = 0.42, a = 0.80 }
            end
        end
    end
    if self.haggleOfferButton then
        if self.haggleOfferButton.setVisible then self.haggleOfferButton:setVisible(barOpen) end
        if self.haggleOfferButton.setEnable then
            self.haggleOfferButton:setEnable(barOpen and not locked and not self.hagglePending)
        end
    end
    if self.haggleAcceptCounterButton then
        local showCounter = barOpen and counterDisc ~= nil and counterDisc > 0
        if self.haggleAcceptCounterButton.setVisible then
            self.haggleAcceptCounterButton:setVisible(showCounter)
        end
        if showCounter and self.haggleAcceptCounterButton.setTitle then
            self.haggleAcceptCounterButton:setTitle(
                string.format("Accept %d%%", math.floor(counterDisc * 100 + 0.5))
            )
        end
        if self.haggleAcceptCounterButton.setEnable then
            self.haggleAcceptCounterButton:setEnable(showCounter and not self.hagglePending)
        end
    end
    if self.haggleCancelButton then
        if self.haggleCancelButton.setVisible then self.haggleCancelButton:setVisible(barOpen) end
    end
end

function ISPsychopatzTradeWindow:createChildren()
    UI.Window.createChildren(self)
    self.activeCatalogTab = "buy"
    self.stockFilterMode = "all"
    self.haggleBarOpen = false
    self.haggleAskDiscount = 0.10

    -- Left Sidebar (Unified Portrait + Identity/Stats + ConversationChat + MsgInput)
    if I.Sidebar and type(I.Sidebar.Create) == "function" then
        I.Sidebar.Create(self)
    end

    -- Right Top Segmented Tabs: [BUY: STOCK] | [SELL: YOUR OFFER]
    self.buyTabButton = ISButton:new(400, 30, 260, TAB_BAR_HEIGHT,
        "BUY: STOCK", self, function(target) target:setActiveCatalogTab("buy") end)
    self.buyTabButton:initialise(); self.buyTabButton:instantiate()
    self:addChild(self.buyTabButton)

    self.sellTabButton = ISButton:new(664, 30, 260, TAB_BAR_HEIGHT,
        "SELL: YOUR OFFER", self, function(target) target:setActiveCatalogTab("sell") end)
    self.sellTabButton:initialise(); self.sellTabButton:instantiate()
    self:addChild(self.sellTabButton)

    -- Dedicated wide 2-line collapsible Trade Catalog Lists (one visible per tab)
    self.npcList = TradeCatalogList:new(400, 96, 560, 420, self, "buy")
    self.npcList:initialise(); self.npcList:instantiate()
    self:addChild(self.npcList)

    self.playerList = TradeCatalogList:new(400, 96, 560, 420, self, "sell")
    self.playerList:initialise(); self.playerList:instantiate()
    self:addChild(self.playerList)

    -- Search Bars + Bag Switcher + Fold Toggle
    self.npcSearchEntry = createSearchEntry(self, function(text)
        self.npcSearchText = tostring(text or "")
        self:refreshVisibleCatalogs("buy")
    end)
    self.playerSearchEntry = createSearchEntry(self, function(text)
        self.playerSearchText = tostring(text or "")
        self:refreshVisibleCatalogs("sell")
    end)

    self.bagCycleButton = ISButton:new(820, 62, 86, SEARCH_BAR_HEIGHT,
        "All Bags", self, ISPsychopatzTradeWindow.cyclePlayerContainer)
    self.bagCycleButton:initialise(); self.bagCycleButton:instantiate()
    self.bagCycleButton.tooltip = "Switch between All Bags, Main Inventory, or equipped Backpacks."
    self:addChild(self.bagCycleButton)

    self.npcCollapseButton = ISButton:new(910, 62, 54, SEARCH_BAR_HEIGHT,
        "Fold", self, function(target) target:toggleAllCategories(target.activeCatalogTab) end)
    self.npcCollapseButton:initialise(); self.npcCollapseButton:instantiate()
    self.npcCollapseButton.tooltip = "Collapse or expand all categories on this tab."
    self:addChild(self.npcCollapseButton)

    -- Quick Stock Filter Pills (Buy tab)
    self.stockFilterButtons = {}
    for _, def in ipairs(STOCK_FILTERS) do
        local filterID = def.id
        local btn = ISButton:new(400, 88, 70, FILTER_BAR_HEIGHT, def.label, self, function(target)
            target:setStockFilter(filterID)
        end)
        btn:initialise(); btn:instantiate()
        btn.tooltip = def.tooltip
        self:addChild(btn)
        self.stockFilterButtons[#self.stockFilterButtons + 1] = { id = filterID, button = btn }
    end

    -- Inline Deal-First Haggle Bar Controls
    self.hagglePresetButtons = {}
    for _, def in ipairs(HAGGLE_PRESETS) do
        local pct = def.pct
        local btn = ISButton:new(408, 490, 44, 22, def.label, self, function(target)
            target:setHaggleAskDiscount(pct)
        end)
        btn:initialise(); btn:instantiate()
        btn.tooltip = def.tooltip
        btn:setVisible(false)
        self:addChild(btn)
        self.hagglePresetButtons[#self.hagglePresetButtons + 1] = { pct = pct, button = btn }
    end

    self.haggleOfferButton = ISButton:new(620, 490, 96, 22,
        "Make Offer", self, ISPsychopatzTradeWindow.onHaggleMakeOffer)
    self.haggleOfferButton:initialise(); self.haggleOfferButton:instantiate()
    self.haggleOfferButton.backgroundColor = { r = 0.26, g = 0.19, b = 0.04, a = 0.94 }
    self.haggleOfferButton.backgroundColorMouseOver = { r = 0.40, g = 0.29, b = 0.06, a = 0.98 }
    self.haggleOfferButton.borderColor = { r = 0.96, g = 0.78, b = 0.24, a = 0.95 }
    self.haggleOfferButton:setVisible(false)
    self:addChild(self.haggleOfferButton)

    self.haggleAcceptCounterButton = ISButton:new(720, 490, 92, 22,
        "Accept Counter", self, ISPsychopatzTradeWindow.onHaggleAcceptCounter)
    self.haggleAcceptCounterButton:initialise(); self.haggleAcceptCounterButton:instantiate()
    self.haggleAcceptCounterButton.backgroundColor = { r = 0.10, g = 0.34, b = 0.20, a = 0.94 }
    self.haggleAcceptCounterButton.backgroundColorMouseOver = { r = 0.16, g = 0.46, b = 0.28, a = 0.98 }
    self.haggleAcceptCounterButton.borderColor = { r = 0.38, g = 0.88, b = 0.54, a = 0.95 }
    self.haggleAcceptCounterButton:setVisible(false)
    self:addChild(self.haggleAcceptCounterButton)

    self.haggleCancelButton = ISButton:new(820, 490, 56, 22,
        "Hide", self, function(target) target:toggleHaggleBar(false) end)
    self.haggleCancelButton:initialise(); self.haggleCancelButton:instantiate()
    self.haggleCancelButton:setVisible(false)
    self:addChild(self.haggleCancelButton)

    -- Unified Bottom Barter Controls
    self.tradeResetButton = ISButton:new(10, 540, 68, 26,
        tr("UI_PNC_Trading_Reset", "Reset"), self, ISPsychopatzTradeWindow.onTradeReset)
    self.tradeResetButton:initialise(); self.tradeResetButton:instantiate()
    self:addChild(self.tradeResetButton)

    self.haggleToggleButton = ISButton:new(620, 540, 92, 26,
        "Haggle", self, function(target) target:toggleHaggleBar() end)
    self.haggleToggleButton:initialise(); self.haggleToggleButton:instantiate()
    self.haggleToggleButton.backgroundColor = { r = 0.24, g = 0.18, b = 0.04, a = 0.94 }
    self.haggleToggleButton.backgroundColorMouseOver = { r = 0.38, g = 0.28, b = 0.06, a = 0.98 }
    self.haggleToggleButton.borderColor = { r = 0.92, g = 0.74, b = 0.20, a = 0.94 }
    self.haggleToggleButton.backgroundColorEnabled = { r = 0.24, g = 0.18, b = 0.04, a = 0.94 }
    self.haggleToggleButton.borderColorEnabled = { r = 0.92, g = 0.74, b = 0.20, a = 0.94 }
    self:addChild(self.haggleToggleButton)

    self.tradeAcceptButton = ISButton:new(718, 540, 126, 26,
        tr("UI_PNC_Trading_AcceptDeal", "Accept Deal"), self, ISPsychopatzTradeWindow.onTradeAccept)
    self.tradeAcceptButton:initialise(); self.tradeAcceptButton:instantiate()
    self.tradeAcceptButton.backgroundColor = { r = 0.10, g = 0.34, b = 0.20, a = 0.94 }
    self.tradeAcceptButton.backgroundColorMouseOver = { r = 0.16, g = 0.48, b = 0.28, a = 0.98 }
    self.tradeAcceptButton.borderColor = { r = 0.36, g = 0.88, b = 0.52, a = 0.94 }
    self.tradeAcceptButton.backgroundColorEnabled = { r = 0.10, g = 0.34, b = 0.20, a = 0.94 }
    self.tradeAcceptButton.borderColorEnabled = { r = 0.36, g = 0.88, b = 0.52, a = 0.94 }
    self:addChild(self.tradeAcceptButton)

    self.tradeCancelButton = ISButton:new(850, 540, 68, 26,
        tr("UI_PNC_Trading_Close", "Close"), self, ISPsychopatzTradeWindow.onTradeCancel)
    self.tradeCancelButton:initialise(); self.tradeCancelButton:instantiate()
    self:addChild(self.tradeCancelButton)

    if TooltipHost and type(TooltipHost.Install) == "function" then
        TooltipHost.Install(self, {
            adapter = {
                lists = function(win)
                    return win.activeCatalogTab == "sell" and { win.playerList } or { win.npcList }
                end,
                playerFor = function()
                    return getSpecificPlayer and getSpecificPlayer(0) or getPlayer and getPlayer() or nil
                end,
            },
        })
    end

    self:syncStockFilterButtons()
    self:setActiveCatalogTab("buy")
end

function ISPsychopatzTradeWindow:onResponsiveLayout()
    if not self.playerList or not self.npcList then return end
    local titleH = self:titleBarHeight()
    local resizeH = self:resizeWidgetHeight()
    local pad = 10

    local footerH = FOOTER_BAR_HEIGHT
    local footerY = self.height - resizeH - footerH - 4
    local contentTop = titleH + 6
    local contentBottom = footerY - 6

    -- Spacious 2-Column Asymmetric Split: Left ~39% (350..420px), Right ~61%
    local sidebarW = math.max(330, math.min(420, math.floor(self.width * 0.39)))
    local catX = pad + sidebarW + 12
    local catW = math.max(360, self.width - catX - pad)

    if I.Sidebar and type(I.Sidebar.Layout) == "function" then
        I.Sidebar.Layout(self, pad, contentTop, sidebarW, contentBottom)
    end

    -- Top Segmented BUY | SELL Tabs
    local tabGap = 6
    local tabW = math.floor((catW - tabGap) / 2)
    Layout.SetBounds(self.buyTabButton, catX, contentTop, tabW, TAB_BAR_HEIGHT)
    Layout.SetBounds(self.sellTabButton, catX + tabW + tabGap, contentTop, catW - tabW - tabGap, TAB_BAR_HEIGHT)

    -- Search + Bag/Fold row
    local searchY = contentTop + TAB_BAR_HEIGHT + 5
    local foldW = 54
    local bagW = 92
    local isSell = (self.activeCatalogTab == "sell")
    if self.npcCollapseButton then
        Layout.SetBounds(self.npcCollapseButton, catX + catW - foldW, searchY, foldW, SEARCH_BAR_HEIGHT)
    end
    if self.bagCycleButton then
        Layout.SetBounds(self.bagCycleButton, catX + catW - foldW - 4 - bagW, searchY, bagW, SEARCH_BAR_HEIGHT)
    end
    if self.playerSearchEntry then
        Layout.SetBounds(self.playerSearchEntry, catX, searchY,
            math.max(90, catW - foldW - bagW - 8), SEARCH_BAR_HEIGHT)
    end
    if self.npcSearchEntry then
        Layout.SetBounds(self.npcSearchEntry, catX, searchY,
            math.max(90, catW - foldW - 4), SEARCH_BAR_HEIGHT)
    end

    -- Quick Filter Pills (Buy tab only)
    local filterY = searchY + SEARCH_BAR_HEIGHT + 4
    local listTop = isSell and (searchY + SEARCH_BAR_HEIGHT + 5) or (filterY + FILTER_BAR_HEIGHT + 5)
    local filterCount = #(self.stockFilterButtons or {})
    if filterCount > 0 then
        local fGap = 4
        local fW = math.max(54, math.floor((catW - fGap * (filterCount - 1)) / filterCount))
        for i = 1, filterCount do
            local btn = self.stockFilterButtons[i].button
            local fx = catX + (i - 1) * (fW + fGap)
            local fw = (i == filterCount) and math.max(44, catX + catW - fx) or fW
            Layout.SetBounds(btn, fx, filterY, fw, FILTER_BAR_HEIGHT)
        end
    end

    -- Bottom of right column: Optional Haggle Bar + Optional Counter Cart Strip
    local bottomCursor = contentBottom
    if self.haggleBarOpen and self.haggleHandler then
        local hh = HAGGLE_BAR_HEIGHT
        local hy = bottomCursor - hh
        self.haggleBarY = hy
        self.haggleBarH = hh
        bottomCursor = hy - 5

        local ctrlY = hy + 23
        local px = catX + 8
        for _, entry in ipairs(self.hagglePresetButtons or {}) do
            Layout.SetBounds(entry.button, px, ctrlY, 44, 22)
            px = px + 48
        end
        local hideW = 54
        local hideX = catX + catW - 8 - hideW
        Layout.SetBounds(self.haggleCancelButton, hideX, ctrlY, hideW, 22)
        local offerW = 92
        local offerX = hideX - 4 - offerW
        Layout.SetBounds(self.haggleOfferButton, offerX, ctrlY, offerW, 22)
        local counterW = 96
        Layout.SetBounds(self.haggleAcceptCounterButton, offerX - 4 - counterW, ctrlY, counterW, 22)
    else
        self.haggleBarY = nil
        self.haggleBarH = 0
    end

    if self._hasActiveCart then
        local ch = CART_STRIP_HEIGHT
        local cy = bottomCursor - ch
        self.cartBoxY = cy
        self.cartBoxH = ch
        bottomCursor = cy - 5
    else
        self.cartBoxY = nil
        self.cartBoxH = 0
    end

    local listH = math.max(110, bottomCursor - listTop)
    Layout.SetBounds(self.npcList, catX, listTop, catW, listH)
    Layout.SetBounds(self.playerList, catX, listTop, catW, listH)

    -- Unified Bottom Barter Bar
    local btnY = footerY + 10
    local btnH = 26
    local resetW = 68
    local closeW = 68
    local acceptW = 126
    local haggleW = self.haggleHandler and 104 or 0
    local closeX = self.width - pad - closeW
    local acceptX = closeX - 6 - acceptW
    local rightBlockX = acceptX
    Layout.SetBounds(self.tradeResetButton, pad, btnY, resetW, btnH)
    Layout.SetBounds(self.tradeAcceptButton, acceptX, btnY, acceptW, btnH)
    Layout.SetBounds(self.tradeCancelButton, closeX, btnY, closeW, btnH)
    if self.haggleToggleButton and haggleW > 0 then
        local haggleX = acceptX - 6 - haggleW
        Layout.SetBounds(self.haggleToggleButton, haggleX, btnY, haggleW, btnH)
        rightBlockX = haggleX
    end

    self.catalogX = catX
    self.catalogW = catW
    self.footerBarY = footerY
    self.footerBarH = footerH
    self.footerSummaryX = pad + resetW + 14
    self.footerRightButtonsX = rightBlockX
end

function ISPsychopatzTradeWindow:setTransferEndpoint(endpoint, titleName, options)
    options = type(options) == "table" and options or {}
    self.transferEndpoint = endpoint
    self.tradeMode = true
    self.npcId = endpoint and endpoint.npcID or nil
    self.npcDisplayName = titleName
    self.haggleHandler = type(options.haggle) == "table" and options.haggle or nil
    self.haggleState = type(options.haggleState) == "table" and options.haggleState or {
        patience = 3, maxPatience = 3, lockedOut = false, activeDiscount = 0, counterDiscount = nil,
    }
    self.haggleBarOpen = false
    self.hagglePending = false
    self.haggleAskDiscount = 0.10
    self.tradeDraft = { buy = {}, sell = {} }
    self.collapsedCategories = { sell = {}, buy = {} }
    self.playerSearchText = ""
    self.npcSearchText = ""
    self.stockFilterMode = "all"
    self._hasActiveCart = false
    if self.playerSearchEntry and self.playerSearchEntry.setText then self.playerSearchEntry:setText("") end
    if self.npcSearchEntry and self.npcSearchEntry.setText then self.npcSearchEntry:setText("") end
    self:syncStockFilterButtons()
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
    if I.Sidebar and type(I.Sidebar.BindTarget) == "function" then
        I.Sidebar.BindTarget(self, options)
    end
    self:refreshInventory(true)
    self:setActiveCatalogTab("buy")
    self:syncHaggleControls()
end

function ISPsychopatzTradeWindow:markTradeInventoryDirty()
    self.tradeInventoryDirty = true
    self.contextSignature = nil
    return true
end

function ISPsychopatzTradeWindow:close()
    local onClose = self._onCloseCallback
    self._onCloseCallback = nil
    if I.Sidebar and type(I.Sidebar.UnbindTarget) == "function" then
        I.Sidebar.UnbindTarget(self)
    end
    self.conversationHost = nil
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
            width = 1000, height = 620, minWidth = 780, minHeight = 480,
            maxWidth = 1420, maxHeight = 880, anchor = "center",
        }
        local bounds = Layout.ResolveWindow(spec)
        window = ISPsychopatzTradeWindow:new(bounds.x, bounds.y, bounds.width, bounds.height, {
            title = tr("UI_PNC_Trading_Title", "Trading"),
            responsiveSpec = spec,
            persistenceKey = "PsychopatzCore:TradeWindowV4",
            resizable = true,
        })
        window:initialise(); window:instantiate(); window:addToUIManager()
        TradeWindow.instance = window
    end
    if Options and Options.RegisterTarget then Options.RegisterTarget(OPACITY_TARGET_ID, window) end
    window.lastContentOpacitySignature = nil
    window:applyOpacityStyle()
    window:setVisible(true)
    if window.setAlwaysOnTop then window:setAlwaysOnTop(true) end
    return window
end

-- Supports BOTH canonical signatures seamlessly:
--   1. TradeWindow.Open(traderID, snapshot, options)
--   2. TradeWindow.Open(existingEndpoint, options)
function TradeWindow.Open(traderIDOrEndpoint, snapshotOrOptions, maybeOptions)
    local endpoint, options
    if type(traderIDOrEndpoint) == "table" and traderIDOrEndpoint.kind == "trade" then
        endpoint = traderIDOrEndpoint
        options = type(snapshotOrOptions) == "table" and snapshotOrOptions or {}
    else
        options = type(maybeOptions) == "table" and maybeOptions or {}
        endpoint = TradeEndpoint.New(traderIDOrEndpoint, {
            npcID = options.npcID,
            snapshot = snapshotOrOptions,
            requestSnapshot = options.requestSnapshot,
            commit = options.commit,
            quoteRowTotal = options.quoteRowTotal,
            decorateRow = options.decorateRow,
            allowShortfallGift = options.allowShortfallGift,
        })
    end
    local window = getOrCreateWindow()
    window._titleNameOverride = options.titleName or options.title
    window._titleResolver = options.titleResolver
    window._onCloseCallback = options.onClose
    window:setTransferEndpoint(endpoint, window._titleNameOverride, options)
    window:bringToTop()
    return window
end

function TradeWindow.OnTradeResult(result)
    local window = TradeWindow.instance
    if not window or not result then return false end
    return window:applyTradeResult(result)
end

function TradeWindow.OnHaggleResult(result)
    local window = TradeWindow.instance
    if not window or not result then return false end
    return window:applyHaggleResult(result)
end

function TradeWindow.Close()
    if TradeWindow.instance then TradeWindow.instance:close() end
end

require "PsychopatzCore/UI/Trading/PsychopatzTradeWindow_Presentation"

return TradeWindow
