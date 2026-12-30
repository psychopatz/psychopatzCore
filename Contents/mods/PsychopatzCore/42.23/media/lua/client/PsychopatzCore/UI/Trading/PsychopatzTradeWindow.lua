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
local Theme = UI.Theme
local Layout = UI.Layout
local TradeEndpoint = UI.TradeEndpoint
local Options = require "PsychopatzCore/UI/PsychopatzCommandHubOptions"
local TooltipHost = require "PsychopatzCore/UI/Inventory/PsychopatzInventoryTooltipHost"

ISPsychopatzTradeWindow = ISPsychopatzTradeWindow or UI.Window:derive("ISPsychopatzTradeWindow")

local OPACITY_TARGET_ID = "PsychopatzCore.TradeWindow"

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
require "PsychopatzCore/UI/Trading/PsychopatzTradeWindow_Layout"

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

function ISPsychopatzTradeWindow:close(opts)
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
    if type(onClose) == "function" then pcall(onClose, self.tradeSessionStats, opts) end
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
        local sw, sh = Layout.ScreenSize()
        local userScale = Theme and type(Theme.GetUserScale) == "function" and Theme.GetUserScale() or 1.0
        local spec = {
            width = math.floor(1040 * userScale + 0.5),
            height = math.floor(640 * userScale + 0.5),
            minWidth = 760,
            minHeight = 480,
            maxWidth = math.max(1280, math.floor(sw * 0.94)),
            maxHeight = math.max(760, math.floor(sh * 0.92)),
            anchor = "center",
        }
        local bounds = Layout.ResolveWindow(spec)
        window = ISPsychopatzTradeWindow:new(bounds.x, bounds.y, bounds.width, bounds.height, {
            title = tr("UI_PNC_Trading_Title", "Trading"),
            responsiveSpec = spec,
            persistenceKey = "PsychopatzCore:TradeWindowV5",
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

local okDG, DangerGuard = pcall(require, "PsychopatzCore/UI/Conversation/PsychopatzConversationDangerGuard")
if okDG and type(DangerGuard) == "table" and type(DangerGuard.RegisterGuardedSurface) == "function" then
    DangerGuard.RegisterGuardedSurface("psychopatzcore:trade_window", {
        priority = 100,
        isOpen = function()
            local win = TradeWindow and TradeWindow.instance or nil
            return win ~= nil and (not win.getIsVisible or win:getIsVisible() ~= false)
        end,
        getContext = function()
            local win = TradeWindow and TradeWindow.instance or nil
            if not win then return nil end
            local host = win.conversationHost
            local spec = host and host.spec or nil
            local ctx = spec and spec.context or {}
            local entry = ctx.entry or {}
            return {
                player = ctx.player or (getSpecificPlayer and getSpecificPlayer(0)) or (getPlayer and getPlayer()) or nil,
                speakerNPC = spec and spec.character or entry.zombie,
                speakerID = win.npcId or (spec and spec.npcID),
                speakerName = win.npcDisplayName or (spec and spec.npcName) or "Trader",
                speakerRecord = entry.record,
                guardThreats = ctx.guardThreats ~= false,
                isRadio = false,
                isTradeWindow = true,
            }
        end,
        warn = function(info)
            local win = TradeWindow and TradeWindow.instance or nil
            if not win or not info then return end
            win.statusText = tostring(info.text or "Watch out - threat approaching!")
            win.tradeStatusKind = "failure"
            win.tradePresentationDirty = true
            local host = win.conversationHost
            if host and host.session and type(host.session.append) == "function" and info.text then
                pcall(host.session.append, host.session, "npc", { text = info.text, fallback = info.text }, {
                    portraitAnimation = "shrug",
                    source = { eventType = "conversation_safety" },
                })
            end
            if I.Sidebar and type(I.Sidebar.PerformReaction) == "function" then
                I.Sidebar.PerformReaction(win, "shrug", tostring(info.text or "Watch out!"), 2200)
            end
        end,
        abortWarn = function(info)
            local win = TradeWindow and TradeWindow.instance or nil
            if not win then return end
            win.statusText = tostring((info and info.text) or "Threat cleared.")
            win.tradeStatusKind = "success"
            win.tradePresentationDirty = true
            local host = win.conversationHost
            if host and host.session and type(host.session.append) == "function" and info and info.text then
                pcall(host.session.append, host.session, "npc", { text = info.text, fallback = info.text })
            end
        end,
        close = function(_reason, opts)
            local win = TradeWindow and TradeWindow.instance or nil
            if win and type(win.close) == "function" then
                local closeOpts = { suppressResume = true, immediate = true }
                if type(opts) == "table" then
                    for k, v in pairs(opts) do closeOpts[k] = v end
                    closeOpts.suppressResume = true
                end
                win:close(closeOpts)
            end
        end,
    })
end

return TradeWindow
