require "PsychopatzCore/UI/PsychopatzUI"
ISPsychopatzTradeWindow = ISPsychopatzTradeWindow or PsychopatzCore.UI.Window:derive("ISPsychopatzTradeWindow")

local UI = PsychopatzCore.UI
local Layout = UI.Layout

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
        playerHeading = tr("UI_PNC_Trading_PlayerHeading", "YOUR OFFER"),
        playerReceives = tr("UI_PNC_Trading_PlayerReceives", "PLAYER RECEIVES"),
        playerPays = tr("UI_PNC_Trading_PlayerPays", "PLAYER PAYS"),
        net = tr("UI_PNC_Trading_Net", "NET"),
        capacity = tr("UI_PNC_Trading_Capacity", "Capacity"),
        budget = tr("UI_PNC_Trading_Budget", "BUDGET"),
        totalCost = tr("UI_PNC_Trading_TotalCost", "TOTAL COST"),
        totalValue = tr("UI_PNC_Trading_TotalValue", "TOTAL VALUE"),
    }
    if ready then STATIC_LABELS = resolved end
    return resolved
end

local function netLabel(netTotal, lbls)
    netTotal = integer(netTotal)
    if netTotal < 0 then
        return lbls.playerReceives .. ": " .. money(-netTotal), 0.55, 0.94, 0.68
    elseif netTotal > 0 then
        return lbls.playerPays .. ": " .. money(netTotal), 0.98, 0.72, 0.32
    end
    return lbls.net .. ": " .. money(0), 0.90, 0.90, 0.90
end

local function ensurePresentationCache(self, paneWidth)
    local lbls = labels()
    local totals = self.tradeTotals or self:getTradeTotals()
    local traderUsed, traderMax = 0, 0
    if self.transferEndpoint and self.transferEndpoint.weight then
        traderUsed, traderMax = self.transferEndpoint:weight()
    end
    local snapshot = self.transferEndpoint and self.transferEndpoint.snapshot or {}
    local budget = tonumber(snapshot and snapshot.budget)
    local rq = type(snapshot and snapshot.rendezvousQuota) == "table" and snapshot.rendezvousQuota or nil
    local rqKey = (rq and rq.active == true and (tonumber(rq.required) or 0) > 0)
        and (tostring(rq.fulfilled or 0) .. "/" .. tostring(rq.required or 0) .. ":" .. tostring(rq.met == true))
        or ""
    local npcName = tostring(self.npcDisplayName or "TRADER")
    local statusText = tostring(self.statusText or "")
    local cache = self._tradePresentationCache
    if not self.tradePresentationDirty and cache
        and cache.paneWidth == paneWidth
        and cache.buyTotal == totals.buyTotal
        and cache.sellTotal == totals.sellTotal
        and cache.netTotal == totals.netTotal
        and cache.budget == budget
        and cache.traderUsed == traderUsed
        and cache.traderMax == traderMax
        and cache.npcName == npcName
        and cache.statusText == statusText
        and cache.rqKey == rqKey
    then
        return cache
    end

    local budgetText = budget and money(budget) or "N/A"
    local directionText, directionR, directionG, directionB = netLabel(totals.netTotal, lbls)
    local capacityText = lbls.capacity .. ": " .. string.format("%.1f / %.1f", traderUsed, traderMax)
    local quotaText = ""
    local quotaMet = false
    if rqKey ~= "" then
        local req = math.max(0, math.floor(tonumber(rq.required) or 0))
        local ful = math.max(0, math.floor(tonumber(rq.fulfilled) or 0))
        quotaMet = rq.met == true or ful >= req
        quotaText = quotaMet
            and string.format("Quota: Met ($%d/$%d)", ful, req)
            or string.format("Quota: $%d/$%d", ful, req)
    end
    cache = {
        paneWidth = paneWidth,
        buyTotal = totals.buyTotal,
        sellTotal = totals.sellTotal,
        netTotal = totals.netTotal,
        budget = budget,
        traderUsed = traderUsed,
        traderMax = traderMax,
        npcName = npcName,
        statusText = statusText,
        rqKey = rqKey,
        quotaText = quotaText,
        quotaMet = quotaMet,
        playerHeading = lbls.playerHeading,
        npcHeading = Layout.Ellipsize(string.upper(npcName), UIFont.Small, paneWidth - 8),
        totalCostText = lbls.totalCost .. ": $" .. tostring(totals.buyTotal),
        totalValueText = lbls.totalValue .. ": $" .. tostring(totals.sellTotal),
        directionText = directionText,
        directionR = directionR,
        directionG = directionG,
        directionB = directionB,
        budgetAndCapacity = Layout.Ellipsize(
            lbls.budget .. ": " .. budgetText .. "    " .. capacityText,
            UIFont.Small, paneWidth - 8
        ),
        statusEllipsized = statusText ~= ""
            and Layout.Ellipsize(statusText, UIFont.Small, self.width - 16) or "",
    }
    self._tradePresentationCache = cache
    self.tradePresentationDirty = false
    return cache
end

function ISPsychopatzTradeWindow:prerender()
    self:applyOpacityStyle()
    self:refreshInventory(false)
    UI.Window.prerender(self)
    local playerX = self.playerPaneX or 8
    local traderX = self.npcPaneX or math.floor(self.width / 2)
    local paneWidth = self.paneWidth or math.floor((self.width - 24) / 2)
    local headingY = self.headingY or (self:titleBarHeight() + 8)
    local opacity = self.contentSurfaceOpacity or 1
    local cache = ensurePresentationCache(self, paneWidth)
    self:drawRect(playerX, headingY - 3, paneWidth, 21, 0.55 * opacity, 0.09, 0.12, 0.16)
    self:drawRect(traderX, headingY - 3, paneWidth, 21, 0.55 * opacity, 0.17, 0.12, 0.08)
    self:drawText(
        cache.playerHeading,
        playerX + 4, headingY, 0.72, 0.86, 1.00, 1, UIFont.Small
    )
    self:drawText(
        cache.npcHeading,
        traderX + 4, headingY, 1.00, 0.82, 0.62, 1, UIFont.Small
    )
    local footerY = self.footerY or ((self.statusY or (self.height - 44)) - 38)
    local statusY = self.statusY or (footerY + 38)

    self:drawRect(playerX, footerY - 6, paneWidth * 2 + 8, 1, 0.72 * opacity, 0.45, 0.66, 0.72)
    self:drawText(
        cache.totalCostText,
        playerX + 4, footerY, 0.96, 0.96, 0.96, 1, UIFont.Small
    )
    self:drawText(
        cache.totalValueText,
        traderX + 4, footerY, 0.55, 0.94, 0.68, 1, UIFont.Small
    )
    if cache.quotaText and cache.quotaText ~= "" then
        local qr, qg, qb = 1.00, 0.80, 0.36
        if cache.quotaMet then qr, qg, qb = 0.48, 0.95, 0.58 end
        self:drawTextRight(
            cache.quotaText, traderX + paneWidth - 4, footerY,
            qr, qg, qb, 1, UIFont.Small
        )
    end
    self:drawText(cache.directionText, playerX + 4, footerY + 18,
        cache.directionR, cache.directionG, cache.directionB, 1, UIFont.Small)
    self:drawTextRight(
        cache.budgetAndCapacity, traderX + paneWidth - 4, footerY + 18,
        0.90, 0.90, 0.90, 1, UIFont.Small
    )
    if cache.statusEllipsized ~= "" then
        self:drawText(
            cache.statusEllipsized,
            8, statusY,
            self.tradeStatusKind == "success" and 0.55 or 0.92,
            self.tradeStatusKind == "success" and 0.94 or 0.82,
            self.tradeStatusKind == "success" and 0.68 or 0.64,
            1, UIFont.Small
        )
    end
end

return ISPsychopatzTradeWindow
