-- Dedicated 2-line collapsible Trade Catalog List widget.
-- Completely decoupled from PsychopatzInventoryList / Storage UI.
-- Features compact 36px 2-line rows, collapsible category headers, unified
-- transparency scaling, Shift-click +/-5 steppers, right-click MAX/0 toggle,
-- and right-click category header batch queue/clear. Kahlua2-safe Lua 5.1.

require "ISUI/ISScrollingListBox"
require "PsychopatzCore/UI/PsychopatzUI"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.UI = PsychopatzCore.UI or {}

local UI = PsychopatzCore.UI
local Layout = UI.Layout
local TooltipHost = require "PsychopatzCore/UI/Inventory/PsychopatzInventoryTooltipHost"

ISPsychopatzTradeCatalogList = ISPsychopatzTradeCatalogList
    or ISScrollingListBox:derive("ISPsychopatzTradeCatalogList")
UI.TradeCatalogList = ISPsychopatzTradeCatalogList

local CATEGORY_ROW_HEIGHT = 24
local ITEM_ROW_HEIGHT = 36
local STEPPER_BTN_W = 20
local STEPPER_VAL_W = 26
local STEPPER_GAP = 2
local SCROLLBAR_PAD = 16

local function measureText(text, font)
    if getTextManager then
        return getTextManager():MeasureStringX(font or UIFont.Small, tostring(text or ""))
    end
    return #tostring(text or "") * 7
end

local function ellipsize(text, width)
    text = tostring(text or "")
    if Layout and type(Layout.Ellipsize) == "function" then
        return Layout.Ellipsize(text, UIFont.Small, math.max(1, width))
    end
    return text
end

local function surfaceAlpha(self, weight)
    local base = tonumber(self.surfaceOpacity)
    if base == nil then base = tonumber(self.contentOpacity) or 0.92 end
    return math.max(0, math.min(1, base * (tonumber(weight) or 1)))
end

local function shiftHeld()
    if type(isShiftKeyDown) == "function" then
        local ok, v = pcall(isShiftKeyDown)
        return ok and v == true
    end
    return false
end

local function stepperLayout(self)
    local rightEdge = math.max(80, (tonumber(self.width) or 260) - SCROLLBAR_PAD - 6)
    local plusX = rightEdge - STEPPER_BTN_W
    local valX = plusX - STEPPER_GAP - STEPPER_VAL_W
    local minusX = valX - STEPPER_GAP - STEPPER_BTN_W
    return minusX, valX, plusX, rightEdge
end

local function tagColors(tagText)
    local lower = string.lower(tostring(tagText or ""))
    if string.find(lower, "wanted", 1, true) then
        return 0.98, 0.78, 0.24
    elseif string.find(lower, "specialty", 1, true) or string.find(lower, "shortage", 1, true) then
        return 0.36, 0.86, 0.96
    elseif string.find(lower, "glut", 1, true) or string.find(lower, "low interest", 1, true)
        or string.find(lower, "surplus", 1, true)
    then
        return 0.92, 0.58, 0.34
    elseif string.find(lower, "event", 1, true) then
        return 0.78, 0.60, 0.98
    end
    return 0.68, 0.74, 0.80
end

function ISPsychopatzTradeCatalogList:setOpacityValues(baseOpacity, detailOpacity)
    local base = math.max(0.05, math.min(1, tonumber(baseOpacity) or 0.92))
    local detail = math.max(0.10, math.min(1, tonumber(detailOpacity) or base))
    self.surfaceOpacity = base
    self.contentOpacity = detail
    -- Avoid double-stacking opaque black over PsychopatzWindow's own background:
    -- keep the list backdrop a light translucent tint scaled by base opacity.
    self.backgroundColor = self.backgroundColor or { r = 0.03, g = 0.04, b = 0.05, a = 0.30 }
    self.backgroundColor.a = math.max(0.05, math.min(0.60, base * 0.42))
    if self.borderColor then
        self.borderColor.a = math.min(1, base * 0.85 + 0.12)
    end
end

function ISPsychopatzTradeCatalogList:setContentOpacity(value)
    self:setOpacityValues(value, value)
end

function ISPsychopatzTradeCatalogList:hoveredRowIndex()
    if not self.isMouseOver or not self:isMouseOver() then return nil end
    local idx = tonumber(self.mouseoverselected)
    if idx and idx >= 1 and idx <= #(self.items or {}) then
        return idx
    end
    return nil
end

function ISPsychopatzTradeCatalogList:setRows(rows)
    local prevScroll = self.getYScroll and tonumber(self:getYScroll()) or 0
    self:clear()
    for i = 1, #(rows or {}) do
        local row = rows[i]
        local entry = self:addItem(tostring(row.name or row.categoryLabel or ""), row)
        if entry then
            entry.height = row.categoryHeader == true and CATEGORY_ROW_HEIGHT or ITEM_ROW_HEIGHT
        end
    end
    if self.setYScroll and prevScroll < 0 then
        self:setYScroll(prevScroll)
    end
end

function ISPsychopatzTradeCatalogList:doDrawItem(y, listItem, alt)
    local row = listItem and listItem.item or nil
    if not row then return y + ITEM_ROW_HEIGHT end
    local h = listItem.height or (row.categoryHeader == true and CATEGORY_ROW_HEIGHT or ITEM_ROW_HEIGHT)
    local w = math.max(120, tonumber(self.width) or 260)
    local hovered = self.mouseoverselected == listItem.index

    -- 1. Collapsible category header row
    if row.categoryHeader == true then
        local isRefused = row.isRefusedGroup == true
        local bgA = surfaceAlpha(self, hovered and 0.82 or 0.64)
        if isRefused then
            self:drawRect(0, y, w, h, bgA, 0.14, 0.07, 0.07)
            self:drawRect(0, y, 3, h, 0.95, 0.78, 0.34, 0.34)
        elseif self.side == "sell" then
            self:drawRect(0, y, w, h, bgA, 0.06, 0.12, 0.16)
            self:drawRect(0, y, 3, h, 0.95, 0.35, 0.78, 0.96)
        else
            self:drawRect(0, y, w, h, bgA, 0.14, 0.11, 0.07)
            self:drawRect(0, y, 3, h, 0.95, 0.94, 0.72, 0.28)
        end
        self:drawRect(0, y + h - 1, w, 1, surfaceAlpha(self, 0.35), 0.30, 0.36, 0.42)
        local marker = row.expanded == true and "[-]" or "[+]"
        local title = marker .. " " .. string.upper(tostring(row.categoryLabel or "ITEMS"))
        local trR, trG, trB = 0.92, 0.95, 0.98
        if isRefused then trR, trG, trB = 0.88, 0.56, 0.54
        elseif self.side == "buy" then trR, trG, trB = 0.98, 0.84, 0.48 end
        self:drawText(title, 9, y + 4, trR, trG, trB, 1, UIFont.Small)

        local countText = "(" .. tostring(row.itemCount or 0) .. ")"
        if (tonumber(row.queuedCount) or 0) > 0 then
            countText = tostring(row.queuedCount) .. " queued  " .. countText
        end
        self:drawTextRight(countText, w - SCROLLBAR_PAD - 6, y + 4, 0.65, 0.73, 0.80, 1, UIFont.Small)
        return y + h
    end

    -- 2. Compact 36px 2-line trade item row
    local refused = row.refused == true
    local qty = math.max(0, math.floor(tonumber(row.selectedQuantity) or 0))
    local maxQty = math.max(0, math.floor(tonumber(row.maxSelectable) or tonumber(row.availableQuantity) or 0))
    local queued = qty > 0

    if queued then
        if self.side == "sell" then
            self:drawRect(0, y, w, h, surfaceAlpha(self, 0.46), 0.08, 0.28, 0.19)
            self:drawRect(0, y, 3, h, 0.98, 0.38, 0.90, 0.54)
        else
            self:drawRect(0, y, w, h, surfaceAlpha(self, 0.46), 0.08, 0.24, 0.32)
            self:drawRect(0, y, 3, h, 0.98, 0.30, 0.82, 0.96)
        end
    elseif hovered then
        self:drawRect(0, y, w, h, surfaceAlpha(self, 0.36), 0.20, 0.26, 0.32)
    elseif alt then
        self:drawRect(0, y, w, h, surfaceAlpha(self, 0.20), 0.09, 0.11, 0.14)
    else
        self:drawRect(0, y, w, h, surfaceAlpha(self, 0.08), 0.05, 0.07, 0.09)
    end
    self:drawRect(0, y + h - 1, w, 1, surfaceAlpha(self, 0.24), 0.24, 0.28, 0.34)

    -- Item icon (24x24)
    if row.texture and self.drawTextureScaledAspect then
        local tint = refused and 0.45 or 1.0
        self:drawTextureScaledAspect(row.texture, 7, y + 6, 24, 24, 1, tint, tint, tint)
    end

    local minusX, valX, plusX, rightEdge = stepperLayout(self)
    local textLeft = 37
    local nameAvail = math.max(40, (refused and rightEdge or (minusX - 6)) - textLeft)

    -- Top line: item name
    local nameStr = ellipsize(row.name or row.fullType or "Item", nameAvail)
    local nr, ng, nb = refused and 0.56 or 0.94, refused and 0.58 or 0.96, refused and 0.62 or 0.98
    self:drawText(nameStr, textLeft, y + 2, nr, ng, nb, 1, UIFont.Small)

    -- Top-right stepper controls (omitted on refused rows)
    if not refused then
        local btnY = y + 2
        local btnH = 16
        local canMinus = qty > 0
        local canPlus = qty < maxQty

        self:drawRect(minusX, btnY, STEPPER_BTN_W, btnH, canMinus and 0.84 or 0.36,
            canMinus and 0.28 or 0.10, canMinus and 0.10 or 0.11, canMinus and 0.10 or 0.13)
        self:drawRectBorder(minusX, btnY, STEPPER_BTN_W, btnH, canMinus and 0.88 or 0.34,
            canMinus and 0.84 or 0.32, canMinus and 0.32 or 0.36, canMinus and 0.32 or 0.40)
        self:drawTextCentre("-", minusX + STEPPER_BTN_W / 2, btnY,
            canMinus and 0.98 or 0.46, canMinus and 0.90 or 0.48, canMinus and 0.90 or 0.50, 1, UIFont.Small)

        self:drawRect(valX, btnY, STEPPER_VAL_W, btnH, 0.78, 0.04, 0.05, 0.07)
        self:drawRectBorder(valX, btnY, STEPPER_VAL_W, btnH, queued and 0.90 or 0.38,
            queued and 0.38 or 0.28, queued and 0.82 or 0.32, queued and 0.92 or 0.38)
        self:drawTextCentre(tostring(qty), valX + STEPPER_VAL_W / 2, btnY,
            queued and 0.98 or 0.65, queued and 0.98 or 0.70, queued and 0.98 or 0.74, 1, UIFont.Small)

        self:drawRect(plusX, btnY, STEPPER_BTN_W, btnH, canPlus and 0.86 or 0.36,
            canPlus and 0.10 or 0.10, canPlus and 0.28 or 0.11, canPlus and 0.36 or 0.13)
        self:drawRectBorder(plusX, btnY, STEPPER_BTN_W, btnH, canPlus and 0.90 or 0.34,
            canPlus and 0.30 or 0.32, canPlus and 0.82 or 0.36, canPlus and 0.96 or 0.40)
        self:drawTextCentre("+", plusX + STEPPER_BTN_W / 2, btnY,
            canPlus and 0.96 or 0.46, canPlus and 0.98 or 0.48, canPlus and 1.00 or 0.50, 1, UIFont.Small)
    end

    -- Bottom line: Price + Tag badge + Batch slippage + Stock/Avail
    local subY = y + 18
    local stockStr
    if refused then
        stockStr = "Qty: " .. tostring(row.availableQuantity or 1)
    elseif self.side == "sell" then
        local avail = math.max(0, math.floor(tonumber(row.availableQuantity) or 0))
        if tonumber(row.maxAcceptQty) and tonumber(row.maxAcceptQty) < avail then
            stockStr = "Avail: " .. tostring(avail) .. " (Cap " .. tostring(math.floor(row.maxAcceptQty)) .. ")"
        else
            stockStr = "Avail: " .. tostring(avail)
        end
    else
        stockStr = "Stock: " .. tostring(math.max(0, math.floor(tonumber(row.availableQuantity) or 0)))
    end
    local stockW = measureText(stockStr, UIFont.Small)
    self:drawTextRight(stockStr, rightEdge, subY,
        refused and 0.48 or 0.66, refused and 0.50 or 0.74, refused and 0.54 or 0.80, 1, UIFont.Small)

    local leftCursor = textLeft
    local leftLimit = rightEdge - stockW - 8
    if refused then
        local reasonStr = ellipsize(tostring(row.refusedReason or "Not interested"), math.max(30, leftLimit - leftCursor))
        self:drawText(reasonStr, leftCursor, subY, 0.84, 0.48, 0.46, 1, UIFont.Small)
    else
        local unitPrice = math.max(0, math.floor(tonumber(row.unitPrice) or 0))
        local priceStr = "$" .. tostring(unitPrice)
        local pr, pg, pb = 0.34, 0.84, 0.96
        if self.side == "sell" then pr, pg, pb = 0.42, 0.90, 0.56 end
        self:drawText(priceStr, leftCursor, subY, pr, pg, pb, 1, UIFont.Small)
        leftCursor = leftCursor + measureText(priceStr, UIFont.Small) + 7

        local batchTotal = tonumber(row.batchQuotedTotal)
        if qty > 1 and batchTotal and batchTotal ~= (qty * unitPrice) and leftCursor < leftLimit - 38 then
            local slipStr = "($" .. tostring(batchTotal) .. " batch)"
            self:drawText(slipStr, leftCursor, subY, 0.96, 0.78, 0.34, 1, UIFont.Small)
            leftCursor = leftCursor + measureText(slipStr, UIFont.Small) + 7
        end

        if row.priceTagText and tostring(row.priceTagText) ~= "" and leftCursor < leftLimit - 24 then
            local badgeStr = ellipsize("[" .. tostring(row.priceTagText) .. "]", math.max(20, leftLimit - leftCursor))
            local br, bg, bb = tagColors(row.priceTagText)
            self:drawText(badgeStr, leftCursor, subY, br, bg, bb, 1, UIFont.Small)
        end
    end

    return y + h
end

function ISPsychopatzTradeCatalogList:onMouseMove(dx, dy)
    ISScrollingListBox.onMouseMove(self, dx, dy)
    if self.ownerWindow and TooltipHost and TooltipHost.OnHover then
        TooltipHost.OnHover(self.ownerWindow, self)
    end
end

function ISPsychopatzTradeCatalogList:onMouseMoveOutside(dx, dy)
    ISScrollingListBox.onMouseMoveOutside(self, dx, dy)
    if self.ownerWindow and TooltipHost and TooltipHost.Hide then
        TooltipHost.Hide(self.ownerWindow)
    end
end

function ISPsychopatzTradeCatalogList:onMouseDown(x, y)
    local index = self:rowAt(x, y)
    if not index or index < 1 or index > #(self.items or {}) then
        return ISScrollingListBox.onMouseDown(self, x, y)
    end
    self.selected = index
    local row = self.items[index] and self.items[index].item or nil
    if not row or not self.ownerWindow then return true end

    if row.categoryHeader == true then
        if type(self.ownerWindow.toggleTradeCategory) == "function" then
            self.ownerWindow:toggleTradeCategory(self.side, row.categoryKey)
        end
        return true
    end

    if row.refused == true then
        if type(self.ownerWindow.onTradeRefusedRowClick) == "function" then
            self.ownerWindow:onTradeRefusedRowClick(row)
        end
        return true
    end

    local step = shiftHeld() and 5 or 1
    local minusX, valX, plusX = stepperLayout(self)
    if x >= minusX and x <= (minusX + STEPPER_BTN_W) then
        if type(self.ownerWindow.changeTradeQuantity) == "function" then
            self.ownerWindow:changeTradeQuantity(row, -step)
        end
        return true
    elseif x >= plusX and x <= (plusX + STEPPER_BTN_W) then
        if type(self.ownerWindow.changeTradeQuantity) == "function" then
            self.ownerWindow:changeTradeQuantity(row, step)
        end
        return true
    elseif x >= valX and x <= (valX + STEPPER_VAL_W) then
        return true
    end

    if type(self.ownerWindow.changeTradeQuantity) == "function" then
        self.ownerWindow:changeTradeQuantity(row, step)
    end
    return true
end

function ISPsychopatzTradeCatalogList:onRightMouseUp(x, y)
    local index = self:rowAt(x, y)
    if not index or index < 1 or index > #(self.items or {}) then return false end
    local row = self.items[index] and self.items[index].item or nil
    if not row or not self.ownerWindow then return false end
    if row.categoryHeader == true then
        if row.isRefusedGroup ~= true and type(self.ownerWindow.toggleTradeCategoryQueue) == "function" then
            self.ownerWindow:toggleTradeCategoryQueue(self.side, row.categoryKey)
            return true
        end
        return false
    end
    if row.refused == true then return false end
    if type(self.ownerWindow.toggleTradeRowMax) == "function" then
        self.ownerWindow:toggleTradeRowMax(row)
        return true
    end
    return false
end

function ISPsychopatzTradeCatalogList:new(x, y, width, height, ownerWindow, side)
    local o = ISScrollingListBox:new(x, y, width, height)
    setmetatable(o, self)
    self.__index = self
    o.ownerWindow = ownerWindow
    o.side = side == "sell" and "sell" or "buy"
    o.itemheight = ITEM_ROW_HEIGHT
    o.drawBorder = true
    o.backgroundColor = { r = 0.03, g = 0.04, b = 0.05, a = 0.36 }
    o.borderColor = { r = 0.22, g = 0.30, b = 0.36, a = 0.85 }
    o.surfaceOpacity = 0.92
    o.contentOpacity = 0.96
    return o
end

return ISPsychopatzTradeCatalogList
