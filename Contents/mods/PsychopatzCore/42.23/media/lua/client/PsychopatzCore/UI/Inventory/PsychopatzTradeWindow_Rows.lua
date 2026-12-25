-- Row building, quote indexing, draft quantity projection, and snapshot requests for TradeWindow.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.UI = PsychopatzCore.UI or {}
local UI = PsychopatzCore.UI
local Model = UI.InventoryModel
local TradeWindow = UI.TradeWindow
local I = TradeWindow.Internal

local number = I.number
local TRADE_COLUMNS = I.TRADE_COLUMNS
local TRADE_SNAPSHOT_REQUEST_COOLDOWN_MS = 750
local TRADE_SNAPSHOT_REQUEST_TIMEOUT_MS = 4000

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

function I.applyDraft(row, draft)
    local key = tostring(row and row.tradeKey or "")
    local quantity = math.max(0, math.floor(number(draft and draft[key], 0)))
    local maximum = I.rowMaxQuantity(row)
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
            I.applyDraft(row, window.tradeDraft and window.tradeDraft.sell)
            refusedRows[#refusedRows + 1] = row
        else
            row.catalogCells.unitPrice = "$" .. tostring(row.unitPrice)
            row.catalogColors.unitPrice = "success"
            I.applyDraft(row, window.tradeDraft and window.tradeDraft.sell)
            if row.unitPrice > 0 then pricedRows[#pricedRows + 1] = row end
        end
    end
    for index = 1, #refusedRows do pricedRows[#pricedRows + 1] = refusedRows[index] end
    return pricedRows
end

function I.refreshList(list, rows)
    if not list then return end
    list:clear()
    for index = 1, #(rows or {}) do
        local row = rows[index]
        list:addItem(row.name, row)
    end
end

function I.setListMode(list, window)
    if not list then return end
    list.selectOnly = true
    list.catalogColumns = window.tradeColumnState and window.tradeColumnState.columns or TRADE_COLUMNS
    list.onCatalogControl = function(_, row, key, control, button)
        if window and window.onTradeCatalogControl then
            return window:onTradeCatalogControl(row, key, control, button)
        end
        return false
    end
    list.ownerWindow = window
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
