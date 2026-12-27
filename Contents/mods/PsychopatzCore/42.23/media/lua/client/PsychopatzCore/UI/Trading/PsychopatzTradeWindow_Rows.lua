-- Row building, search & quick-pill filtering, collapsible category grouping,
-- wallet & weight helpers for the decoupled Core TradeWindow. Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Currency = require "PsychopatzCore/Economy/PsychopatzCurrency"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.UI = PsychopatzCore.UI or {}
local UI = PsychopatzCore.UI
local Model = UI.InventoryModel
local TradeWindow = UI.TradeWindow
local I = TradeWindow.Internal

local number = I.number
local TRADE_SNAPSHOT_REQUEST_COOLDOWN_MS = 750
local TRADE_SNAPSHOT_REQUEST_TIMEOUT_MS = 4000
local REFUSED_CATEGORY_KEY = "__refused__"

local function rowQuantity(row)
    return math.max(0, math.floor(number(row and row.availableQuantity, 0)))
end

function I.rowMaxQuantity(row)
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
    local quoteIndex, metaIndex = {}, {}
    local snapshot = endpoint and endpoint.snapshot or {}
    for _, sellRow in ipairs(snapshot.sellRows or {}) do
        local fullType = tostring(sellRow.fullType or "")
        local unitPrice = math.max(0, math.floor(number(sellRow.unitPrice, 0)))
        local meta = {
            unitPrice = unitPrice,
            maxAcceptQty = sellRow.maxAcceptQty ~= nil
                and math.max(0, math.floor(number(sellRow.maxAcceptQty, 0))) or nil,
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

function I.applyDraft(row, draft, endpoint)
    local key = tostring(row and row.tradeKey or "")
    local quantity = math.max(0, math.floor(number(draft and draft[key], 0)))
    local maximum = I.rowMaxQuantity(row)
    local refused = row and row.refused == true
    row.maxSelectable = maximum
    row.selectedQuantity = refused and 0 or math.min(maximum, quantity)
    row.batchQuotedTotal = nil
    if not refused and row.selectedQuantity > 1 and endpoint and type(endpoint.quoteRowTotal) == "function" then
        local side = row.tradeSide == "sell" and "sell" or "buy"
        row.batchQuotedTotal = math.max(0, math.floor(number(endpoint:quoteRowTotal(side, row, row.selectedQuantity), 0)))
    end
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

function I.selectedItemIDs(row, requestedQuantity)
    local ids = row and row.itemIDs or { row and row.id }
    local quantities = row and row.itemIDQuantities or nil
    local outputIDs, outputQuantities = {}, {}
    local selected = 0
    requestedQuantity = math.max(0, math.floor(number(requestedQuantity, 0)))
    for index = 1, #(ids or {}) do
        if selected >= requestedQuantity then break end
        local itemID = ids[index]
        local available = math.max(1, math.floor(number(quantities and quantities[index], 1)))
        local take = math.min(available, requestedQuantity - selected)
        if itemID and take > 0 then
            outputIDs[#outputIDs + 1] = itemID
            outputQuantities[#outputQuantities + 1] = take
            selected = selected + take
        end
    end
    return outputIDs, outputQuantities
end

function I.countPlayerWallet(player)
    if not player or type(player.getInventory) ~= "function" then return nil end
    local okInv, inv = pcall(player.getInventory, player)
    if not okInv or not inv then return nil end
    if Currency and type(Currency.Snapshot) == "function" then
        local okSnap, snap = pcall(Currency.Snapshot, inv, { recursive = true })
        if okSnap and type(snap) == "table" then
            return math.max(0, math.floor(tonumber(snap.units) or 0))
        end
    end
    return nil
end

function I.buildPlayerRows(window, player, container)
    local endpoint = window.transferEndpoint
    local quoteIndex, metaIndex = buildSellIndex(endpoint)
    local rows = Model.BuildTradePlayerRows(
        container, player, nil, nil,
        {
            stateSignatureCache = window.tradeStateSignatureCache,
            quoteForItem = function(item)
                return quoteIndex[quoteKey(item and item.fullType, item and item.id)] or 0
            end,
            includeItem = function(_item, fullType, itemID)
                local key = quoteKey(fullType, itemID)
                local meta = metaIndex[key]
                return (quoteIndex[key] or 0) > 0 or (meta ~= nil and meta.refused == true)
            end,
        }
    )
    local pricedRows, refusedRows = {}, {}
    for index = 1, #rows do
        local row = rows[index]
        row.unitPrice = math.max(0, math.floor(number(playerSellPrice(endpoint, row), 0)))
        local meta = findRowSellMeta(row, metaIndex)
        if meta then
            if meta.maxAcceptQty ~= nil then row.maxAcceptQty = meta.maxAcceptQty end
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
            I.applyDraft(row, window.tradeDraft and window.tradeDraft.sell, endpoint)
            refusedRows[#refusedRows + 1] = row
        else
            row.catalogCells.unitPrice = "$" .. tostring(row.unitPrice)
            row.catalogColors.unitPrice = "success"
            I.applyDraft(row, window.tradeDraft and window.tradeDraft.sell, endpoint)
            if row.unitPrice > 0 then pricedRows[#pricedRows + 1] = row end
        end
    end
    for index = 1, #refusedRows do pricedRows[#pricedRows + 1] = refusedRows[index] end
    return pricedRows
end

local function compareCategoryAsc(a, b)
    if a.isRefused ~= b.isRefused then return b.isRefused == true end
    return string.lower(tostring(a.label or "")) < string.lower(tostring(b.label or ""))
end

local function compareItemRowAsc(a, b)
    local aWanted = string.find(string.lower(tostring(a.priceTagText or "")), "wanted", 1, true) ~= nil
    local bWanted = string.find(string.lower(tostring(b.priceTagText or "")), "wanted", 1, true) ~= nil
    if aWanted ~= bWanted then return aWanted end
    local an = string.lower(tostring(a.name or a.fullType or ""))
    local bn = string.lower(tostring(b.name or b.fullType or ""))
    if an ~= bn then return an < bn end
    return tostring(a.tradeKey or "") < tostring(b.tradeKey or "")
end

local function matchesQuery(row, queryLower)
    if queryLower == "" then return true end
    local name = string.lower(tostring(row.name or row.fullType or ""))
    if string.find(name, queryLower, 1, true) then return true end
    local cat = string.lower(tostring(row.category or ""))
    if string.find(cat, queryLower, 1, true) then return true end
    local tag = string.lower(tostring(row.priceTagText or ""))
    if tag ~= "" and string.find(tag, queryLower, 1, true) then return true end
    local ref = string.lower(tostring(row.refusedReason or ""))
    if ref ~= "" and string.find(ref, queryLower, 1, true) then return true end
    return false
end

local function matchesQuickFilter(row, filterOpts)
    if type(filterOpts) ~= "table" then return true end
    local mode = tostring(filterOpts.mode or "all")
    if mode == "all" or mode == "" then return true end
    if mode == "queued" then
        return (tonumber(row.selectedQuantity) or 0) > 0
    elseif mode == "special" then
        return row.priceTagText ~= nil and tostring(row.priceTagText) ~= ""
    elseif mode == "affordable" then
        if row.refused == true then return false end
        local cap = tonumber(filterOpts.spendingPower)
        if cap == nil then return true end
        return (tonumber(row.unitPrice) or 0) <= cap
    end
    return true
end

function I.buildCategorizedDisplayRows(rows, collapsedMap, queryText, filterOpts)
    collapsedMap = type(collapsedMap) == "table" and collapsedMap or {}
    local queryLower = string.lower(string.gsub(tostring(queryText or ""), "^%s+", ""))
    queryLower = string.gsub(queryLower, "%s+$", "")
    local activeFilter = type(filterOpts) == "table" and tostring(filterOpts.mode or "all") ~= "all"

    local buckets = {}
    local order = {}
    for i = 1, #(rows or {}) do
        local row = rows[i]
        if type(row) == "table" and matchesQuery(row, queryLower) and matchesQuickFilter(row, filterOpts) then
            local isRefused = row.refused == true
            local label = isRefused and "Refused" or tostring(row.category or "Misc")
            if label == "" then label = "Misc" end
            local key = isRefused and REFUSED_CATEGORY_KEY or string.lower(label)
            local bucket = buckets[key]
            if not bucket then
                bucket = {
                    key = key,
                    label = label,
                    isRefused = isRefused,
                    items = {},
                    queuedCount = 0,
                }
                buckets[key] = bucket
                order[#order + 1] = bucket
            end
            bucket.items[#bucket.items + 1] = row
            if (tonumber(row.selectedQuantity) or 0) > 0 then
                bucket.queuedCount = bucket.queuedCount + 1
            end
        end
    end

    PC_Util.sort(order, compareCategoryAsc)

    local output = {}
    for i = 1, #order do
        local bucket = order[i]
        PC_Util.sort(bucket.items, compareItemRowAsc)
        local defaultCollapsed = bucket.isRefused == true
        local isCollapsed = collapsedMap[bucket.key]
        if isCollapsed == nil then isCollapsed = defaultCollapsed end
        local expanded = (queryLower ~= "") or activeFilter or (isCollapsed ~= true)
        output[#output + 1] = {
            categoryHeader = true,
            categoryKey = bucket.key,
            categoryLabel = bucket.label,
            isRefusedGroup = bucket.isRefused == true,
            itemCount = #bucket.items,
            queuedCount = bucket.queuedCount,
            expanded = expanded,
            name = bucket.label,
        }
        if expanded then
            for j = 1, #bucket.items do
                output[#output + 1] = bucket.items[j]
            end
        end
    end
    return output, #order
end

function I.refreshList(list, rows, collapsedMap, queryText, filterOpts)
    if not list then return end
    local displayRows = I.buildCategorizedDisplayRows(rows, collapsedMap, queryText, filterOpts)
    if type(list.setRows) == "function" then
        list:setRows(displayRows)
        return
    end
    list:clear()
    for index = 1, #displayRows do
        local row = displayRows[index]
        list:addItem(tostring(row.name or row.categoryLabel or ""), row)
    end
end

function I.requestTradeSnapshot(window, now)
    if not window.tradeQuotesStale then return false end
    local nextAt = tonumber(window.tradeSnapshotRequestNextAt)
    if nextAt and now < nextAt then return false end
    local requestedAt = tonumber(window.tradeSnapshotRequestAt)
    local deadlineAt = tonumber(window.tradeSnapshotRequestDeadlineAt)
    if requestedAt and deadlineAt and now < deadlineAt then return false end
    local endpoint = window.transferEndpoint
    if not endpoint or type(endpoint.requestSnapshot) ~= "function" then return false end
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
