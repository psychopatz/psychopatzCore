-- 2-Column Counter Presentation, Shared Counter Cart Strip, Inline Deal-First
-- Haggle Bar, Search Placeholders, and Unified Bottom Barter Settlement Bar.
-- Kahlua2-safe Lua 5.1.

require "PsychopatzCore/UI/PsychopatzUI"
ISPsychopatzTradeWindow = ISPsychopatzTradeWindow
    or PsychopatzCore.UI.Window:derive("ISPsychopatzTradeWindow")

local UI = PsychopatzCore.UI
local Theme = UI.Theme
local Layout = UI.Layout
local I = UI.TradeWindow.Internal
local okBanner, BannerRenderer = pcall(require,
    "PsychopatzCore/UI/Components/PsychopatzFactionBannerRenderer")
if not okBanner or type(BannerRenderer) ~= "table" then BannerRenderer = nil end

local function integer(value)
    value = tonumber(value)
    return value and math.floor(value) or 0
end

local function money(value)
    return "$" .. tostring(integer(value))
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

local STATIC_LABELS = nil

local function labels()
    if STATIC_LABELS then return STATIC_LABELS end
    local ready = type(getText) == "function"
    local resolved = {
        playerReceives = tr("UI_PNC_Trading_PlayerReceives", "YOU RECEIVE"),
        playerPays = tr("UI_PNC_Trading_PlayerPays", "YOU PAY"),
        evenBarter = tr("UI_PNC_Trading_EvenBarter", "EVEN BARTER"),
        buying = tr("UI_PNC_Trading_Buying", "Buying"),
        selling = tr("UI_PNC_Trading_Selling", "Selling"),
    }
    if ready then STATIC_LABELS = resolved end
    return resolved
end

local function netLabel(effNet, grossTotal, savings, lbls)
    effNet = integer(effNet)
    savings = integer(savings)
    local tag = savings > 0 and ("  (-$" .. tostring(savings) .. " haggled)") or ""
    if effNet < 0 then
        local bonusTag = savings > 0 and ("  (+$" .. tostring(savings) .. " haggled)") or ""
        return lbls.playerReceives .. ": " .. money(-effNet) .. bonusTag, 0.44, 0.94, 0.58
    elseif effNet > 0 then
        return lbls.playerPays .. ": " .. money(effNet) .. tag, 0.98, 0.74, 0.30
    elseif integer(grossTotal) > 0 then
        return lbls.evenBarter .. " ($0)", 0.36, 0.88, 0.96
    end
    return "SELECT ITEMS TO TRADE", 0.62, 0.68, 0.74
end

local function riskBandFor(pct)
    pct = tonumber(pct) or 0.10
    if pct >= 0.25 then return "Greedy", 0.96, 0.42, 0.36 end
    if pct >= 0.13 then return "Bold", 0.96, 0.76, 0.28 end
    return "Fair", 0.44, 0.92, 0.56
end

local function ensurePresentationCache(self, catalogW)
    local lbls = labels()
    local totals = self.tradeTotals or self:getTradeTotals()
    local traderUsed, traderMax = 0, 0
    if self.transferEndpoint and self.transferEndpoint.weight then
        traderUsed, traderMax = self.transferEndpoint:weight()
    end
    local projectedUsed = math.max(0, traderUsed - (tonumber(totals.buyWeight) or 0))
        + (tonumber(totals.sellWeight) or 0)
    local snapshot = self.transferEndpoint and self.transferEndpoint.snapshot or {}
    local budget = tonumber(snapshot and snapshot.budget)
    local rq = type(snapshot and snapshot.rendezvousQuota) == "table" and snapshot.rendezvousQuota or nil
    local rqKey = (rq and rq.active == true and (tonumber(rq.required) or 0) > 0)
        and (tostring(rq.fulfilled or 0) .. "+" .. tostring(totals.grossTotal or 0)
            .. "/" .. tostring(rq.required or 0) .. ":" .. tostring(rq.met == true))
        or ""
    local npcName = tostring(self.npcDisplayName or "TRADER")
    local statusText = tostring(self.statusText or self.tradeAcceptBlockReason or "")
    local wallet = self.playerWallet
    local hs = self.haggleState or {}
    local haggleKey = tostring(hs.patience or 0) .. ":" .. tostring(hs.activeDiscount or 0)
        .. ":" .. tostring(hs.counterDiscount or 0) .. ":" .. tostring(self.haggleAskDiscount or 0)
        .. ":" .. tostring(self.haggleBarOpen == true)

    local cache = self._tradePresentationCache
    if not self.tradePresentationDirty and cache
        and cache.catalogW == catalogW
        and cache.buyTotal == totals.buyTotal
        and cache.sellTotal == totals.sellTotal
        and cache.buyQty == totals.buyQuantity
        and cache.sellQty == totals.sellQuantity
        and cache.netTotal == totals.netTotal
        and cache.effectiveNetTotal == totals.effectiveNetTotal
        and cache.haggleSavings == totals.haggleSavings
        and cache.budget == budget
        and cache.playerWallet == wallet
        and cache.traderUsed == traderUsed
        and cache.projectedTraderUsed == projectedUsed
        and cache.traderMax == traderMax
        and cache.npcName == npcName
        and cache.statusText == statusText
        and cache.rqKey == rqKey
        and cache.haggleKey == haggleKey
    then
        return cache
    end

    local budgetText = budget and money(budget) or "N/A"
    local effNet = totals.effectiveNetTotal ~= nil and totals.effectiveNetTotal or totals.netTotal
    local directionText, directionR, directionG, directionB =
        netLabel(effNet, totals.grossTotal, totals.haggleSavings, lbls)
    local quotaText = ""
    local quotaMet = false
    if rqKey ~= "" then
        local req = math.max(0, math.floor(tonumber(rq.required) or 0))
        local ful = math.max(0, math.floor(tonumber(rq.fulfilled) or 0))
        local queuedGross = math.max(0, math.floor(tonumber(totals.grossTotal) or 0))
        local projFul = ful + queuedGross
        quotaMet = rq.met == true or projFul >= req
        if rq.met == true or ful >= req then
            quotaText = string.format("Quota Met $%d/$%d", ful, req)
        elseif queuedGross > 0 then
            quotaText = string.format("Quota $%d->%d/$%d", ful, projFul, req)
        else
            quotaText = string.format("Quota $%d/$%d", ful, req)
        end
    end

    local summaryStr = string.format(
        "%s: $%d (%d)   <->   %s: $%d (%d)",
        lbls.buying, integer(totals.buyTotal), integer(totals.buyQuantity),
        lbls.selling, integer(totals.sellTotal), integer(totals.sellQuantity)
    )

    -- Preview for inline Haggle Bar
    local askPct = tonumber(self.haggleAskDiscount) or 0.10
    local askNet, askDelta = self:computeHaggledNet(totals, askPct)
    local askSummary
    if totals.netTotal > 0 then
        askSummary = string.format("Fair: Pay $%d  ->  Ask: Pay $%d (-%d%%)",
            totals.netTotal, askNet, math.floor(askPct * 100 + 0.5))
    elseif totals.netTotal < 0 then
        askSummary = string.format("Fair: Get $%d  ->  Ask: Get $%d (+%d%%)",
            math.abs(totals.netTotal), math.abs(askNet), math.floor(askPct * 100 + 0.5))
    else
        askSummary = string.format("Even Barter  ->  Ask: +$%d sweetener (%d%%)",
            askDelta, math.floor(askPct * 100 + 0.5))
    end
    local riskLabel, riskR, riskG, riskB = riskBandFor(askPct)

    cache = {
        catalogW = catalogW,
        buyTotal = totals.buyTotal,
        sellTotal = totals.sellTotal,
        buyQty = totals.buyQuantity,
        sellQty = totals.sellQuantity,
        netTotal = totals.netTotal,
        effectiveNetTotal = effNet,
        haggleSavings = totals.haggleSavings or 0,
        budget = budget,
        budgetText = budgetText,
        playerWallet = wallet,
        traderUsed = traderUsed,
        projectedTraderUsed = projectedUsed,
        traderMax = traderMax,
        npcName = npcName,
        archetypeLabel = snapshot and snapshot.archetypeLabel or nil,
        statusText = statusText,
        rqKey = rqKey,
        haggleKey = haggleKey,
        quotaText = quotaText,
        quotaMet = quotaMet,
        summaryText = summaryStr,
        directionText = directionText,
        directionR = directionR,
        directionG = directionG,
        directionB = directionB,
        haggleAskSummary = askSummary,
        riskLabel = riskLabel,
        riskR = riskR,
        riskG = riskG,
        riskB = riskB,
        statusEllipsized = statusText ~= ""
            and Layout.Ellipsize(statusText, UIFont.Small, math.max(120, self.width - 360)) or "",
    }
    self._tradePresentationCache = cache
    self.tradePresentationDirty = false
    return cache
end

local function drawSearchHint(win, entry, hint)
    if not entry then return end
    if entry.getIsVisible and entry:getIsVisible() == false then return end
    local text = (entry.getInternalText and entry:getInternalText())
        or (entry.getText and entry:getText()) or ""
    if tostring(text) ~= "" then return end
    if entry.isFocused and entry:isFocused() then return end
    local ex = entry.getX and entry:getX() or entry.x or 0
    local ey = entry.getY and entry:getY() or entry.y or 0
    win:drawText(hint, ex + 6, ey + 4, 0.50, 0.58, 0.64, 0.85, UIFont.Small)
end

function ISPsychopatzTradeWindow:prerender()
    self:applyOpacityStyle()
    if I.Sidebar and type(I.Sidebar.TickHost) == "function" then
        I.Sidebar.TickHost(self)
    end
    self:refreshInventory(false)
    UI.Window.prerender(self)

    local catX = self.catalogX or 400
    local catW = self.catalogW or 580
    local baseAlpha = self.commandHubOpacity or 0.92
    local cache = ensurePresentationCache(self, catW)

    -- Vertical divider separating Left Counter Sidebar (~40%) & Right Catalog (~60%)
    local divX = catX - 6
    local barTop = self:titleBarHeight() + 6
    local footerTop = (self.footerBarY or (self.height - 54)) - 4
    self:drawRect(divX, barTop, 1, math.max(40, footerTop - barTop),
        math.min(1, baseAlpha * 0.65), 0.28, 0.44, 0.54)

    -- Lazy faction banner check: if faction knowledge arrives mid-trade, open
    -- the bottom-left banner slot automatically on the next layout pass.
    if not self._footerFactionBanner and I.Sidebar
        and type(I.Sidebar.ResolveFactionBanner) == "function"
    then
        local resolved = I.Sidebar.ResolveFactionBanner(self)
        if resolved then
            self._footerFactionBanner = resolved
            if type(self.onResponsiveLayout) == "function" then
                self:onResponsiveLayout()
            end
        end
    end

    -- Left Sidebar Stats Card (Portrait / Chat / MsgInput are native unified children)
    if I.Sidebar and type(I.Sidebar.Draw) == "function" then
        I.Sidebar.Draw(self, cache)
    end

    local scale = tonumber(self.tradeUIScale) or 1.0
    local subFont = (Theme and Theme.Font) and Theme.Font(scale, "sub") or UIFont.Small
    local titleFont = (Theme and Theme.Font) and Theme.Font(scale, "title") or UIFont.Medium
    local subH = (Theme and Theme.FontHeight) and Theme.FontHeight(subFont) or 14

    -- Expandable Inline Deal-First Haggle Bar directly above the footer
    if self.haggleBarOpen and self.haggleBarY and self.haggleBarH and self.haggleBarH > 0 then
        local hy = self.haggleBarY
        local hh = self.haggleBarH
        local hs = self.haggleState or {}
        local p = math.max(0, tonumber(hs.patience) or 3)
        local mp = math.max(1, tonumber(hs.maxPatience) or 3)
        self:drawRect(catX, hy, catW, hh, math.max(0.20, baseAlpha * 0.70), 0.08, 0.07, 0.04)
        self:drawRect(catX, hy, 3, hh, 0.96, 0.96, 0.74, 0.24)
        self:drawRectBorder(catX, hy, catW, hh, math.min(1, baseAlpha * 0.85), 0.86, 0.68, 0.22)

        -- Top row of Haggle Bar: Title + Patience pips + Target summary + Risk band
        self:drawText("HAGGLE DEAL", catX + 8, hy + 4, 0.98, 0.84, 0.36, 1, subFont)
        local titleW = (Theme and Theme.TextWidth) and Theme.TextWidth(subFont, "HAGGLE DEAL") or 84
        local pipX = catX + 14 + titleW
        local pipSz = math.max(7, math.floor(8 * scale + 0.5))
        local pipStep = pipSz + 4
        for i = 1, mp do
            local filled = i <= p
            self:drawRect(pipX + (i - 1) * pipStep, hy + math.max(5, math.floor((subH - pipSz) / 2) + 4), pipSz, pipSz,
                filled and 0.95 or 0.30,
                filled and 0.96 or 0.45,
                filled and 0.78 or 0.48,
                filled and 0.24 or 0.52)
        end
        local infoX = pipX + mp * pipStep + 10
        local infoAvail = math.max(80, catW - (infoX - catX) - 70)
        self:drawText(Layout.Ellipsize(cache.haggleAskSummary or "", subFont, infoAvail),
            infoX, hy + 4, 0.92, 0.94, 0.96, 1, subFont)
        self:drawTextRight(cache.riskLabel or "Fair", catX + catW - 8, hy + 4,
            cache.riskR or 0.5, cache.riskG or 0.9, cache.riskB or 0.6, 1, subFont)
    end

    -- Unified Bottom Barter Settlement Bar
    local barY = self.footerBarY or (self.height - 54)
    local barH = self.footerBarH or 48
    self:drawRect(8, barY - 3, self.width - 16, 1, math.min(1, baseAlpha * 0.80), 0.30, 0.58, 0.68)
    self:drawRect(8, barY - 2, self.width - 16, barH, math.max(0.14, baseAlpha * 0.54), 0.03, 0.045, 0.06)

    local midX = self.footerSummaryX or 20
    local summaryTop = barY + math.max(3, math.floor(4 * scale + 0.5))
    self:drawText(cache.summaryText, midX, summaryTop, 0.86, 0.90, 0.94, 1, subFont)
    self:drawText(cache.directionText, midX, summaryTop + subH + 2,
        cache.directionR, cache.directionG, cache.directionB, 1, titleFont)

    if cache.statusEllipsized ~= "" and self.tradeStatusKind ~= nil then
        local sr, sg, sb = 0.86, 0.78, 0.56
        if self.tradeStatusKind == "success" then sr, sg, sb = 0.44, 0.94, 0.58
        elseif self.tradeStatusKind == "failure" then sr, sg, sb = 0.96, 0.44, 0.40 end
        self:drawTextRight(cache.statusEllipsized, (self.footerRightButtonsX or (self.width - 300)) - 12,
            summaryTop + subH + 3, sr, sg, sb, 1, subFont)
    end
end

function ISPsychopatzTradeWindow:render()
    UI.Window.render(self)
    drawSearchHint(self, self.playerSearchEntry, "Search your offer...")
    drawSearchHint(self, self.npcSearchEntry, "Search trader stock...")

    -- Draw the trader's animated hanging Faction Banner in the bottom-left footer
    -- slot (former Reset spot) AFTER children render so it is always crisp & unobstructed!
    local bannerInfo = self._footerFactionBanner
        or (I.Sidebar and type(I.Sidebar.ResolveFactionBanner) == "function"
            and I.Sidebar.ResolveFactionBanner(self))
    if bannerInfo and BannerRenderer and type(BannerRenderer.DrawBanner) == "function"
        and self.footerBannerW and self.footerBannerW > 0
    then
        -- Temporarily clear parent clip so the banner's hanging swallowtail tails never clip
        if type(self.finishRenderClip) == "function" then
            self:finishRenderClip()
        end
        local scale = tonumber(self.tradeUIScale) or 1.0
        local bw = math.max(26, math.min(44, math.floor(30 * scale + 0.5)))
        local bh = math.max(38, math.min(60, math.floor(42 * scale + 0.5)))
        local bx = (self.footerBannerX or 14) + math.max(0, math.floor((self.footerBannerW - bw) * 0.5))
        local by = (self.footerBannerY or (self.height - 56)) + 3
        BannerRenderer.DrawBanner(self, bannerInfo.banner, bx, by, bw, bh, {
            alpha = math.min(1, (self.commandHubOpacity or 0.92) + 0.08),
            accentColor = bannerInfo.accentColor,
            fallbackGlyph = bannerInfo.glyph,
            useBannerBackground = true,
            wind = 0.24,
        })
    end
    local dg = PsychopatzCore and PsychopatzCore.UI and PsychopatzCore.UI.DangerGuard or nil
    if dg and type(dg.RenderAlertBanner) == "function" then
        dg.RenderAlertBanner(self)
    end
    if self._socialCloseAtMs and self.drawRect then
        local w = tonumber(self.width) or 400
        local topY = (type(self.titleBarHeight) == "function" and tonumber(self:titleBarHeight())) or 18
        local barW = math.max(160, w - 20)
        self:drawRect(10, topY + 2, barW, 24, 0.92, 0.34, 0.06, 0.06)
        if self.drawRectBorder then
            self:drawRectBorder(10, topY + 2, barW, 24, 0.95, 0.96, 0.34, 0.28)
        end
        if self.drawTextCentre then
            self:drawTextCentre("TRADER CUT YOU OFF - PACKING UP...", 10 + barW / 2, topY + 6,
                1.0, 0.94, 0.88, 1.0, UIFont and UIFont.Small or nil)
        end
    end
end

return ISPsychopatzTradeWindow
