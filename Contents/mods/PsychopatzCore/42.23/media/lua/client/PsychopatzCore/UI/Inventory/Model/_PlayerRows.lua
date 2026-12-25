local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local function comparePlayerRows(a, b)
    if a.currency ~= b.currency then return a.currency == true end
    return string.lower(a.name or "") < string.lower(b.name or "")
end
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.UI = PsychopatzCore.UI or {}
PsychopatzCore.UI.InventoryModel = PsychopatzCore.UI.InventoryModel or {}

local Helpers = require "PsychopatzCore/UI/Inventory/Model/_Native"
local playerItemRow = Helpers.playerItemRow
local safeCall = Helpers.safeCall
local canFastAggregate = Helpers.canFastAggregate
local nativeQuantity = Helpers.nativeQuantity
local Currency = Helpers.currency

local Model = PsychopatzCore.UI.InventoryModel

local function addAggregateItem(row, item)
    local itemID = tostring(safeCall(item, "getID", ""))
    local quantity = nativeQuantity(item)
    row.stack = row.stack + quantity
    row.weight = row.weight + (row.unitWeight or 0) * quantity
    if itemID ~= "" then
        row.itemIDs[#row.itemIDs + 1] = itemID
        if quantity > 1 then
            row.itemIDQuantities = row.itemIDQuantities or {}
            row.itemIDQuantities[#row.itemIDs] = quantity
        end
        if not row.aggregateFirstID then row.aggregateFirstID = itemID end
        row.aggregateLastID = itemID
    end
end

function Model.BuildPlayerRows(
    containerEntry, player, expandedGroups, giftOnly, giftPreferences,
    options
)
    local rows = {}
    local aggregateRows = {}
    local aggregateByKey = {}
    local currencyRow
    local container = containerEntry and containerEntry.container or nil
    local items = container and container.getItems and container:getItems() or nil
    local equippedSet = Helpers.buildEquippedSet(player)
    local rowOptions = type(options) == "table" and {} or { equippedSet = equippedSet }
    if type(options) == "table" then
        for k, v in pairs(options) do rowOptions[k] = v end
        if rowOptions.equippedSet == nil then rowOptions.equippedSet = equippedSet end
    end
    local skipRestricted = rowOptions.skipRestrictedRows == true
    local skipUnsupportedStacks = rowOptions.skipUnsupportedStacks == true
    local itemFilter = type(rowOptions.itemFilter) == "function" and rowOptions.itemFilter or nil
    if items and items.size and items.get then
        for index = 0, items:size() - 1 do
            local item = items:get(index)
            local fullType = tostring(safeCall(item, "getFullType", ""))
            local aggregateKey
            local aggregate
            if giftOnly ~= true and Currency
                and Currency.IsType(fullType)
            then
                if not skipRestricted and not itemFilter then
                    if not currencyRow then
                        currencyRow = Helpers.newCurrencyRow(
                            containerEntry.id, "player")
                    end
                    Helpers.addCurrencyValue(
                        currencyRow, fullType, nativeQuantity(item), 1)
                end
            elseif skipUnsupportedStacks and nativeQuantity(item) > 1 then
                -- Skip stacked entries before expensive tooltip state probing.
            elseif skipRestricted
                and Model.GetPlayerItemTransferBlockReason(item, player, equippedSet) ~= nil
            then
                -- Skip equipped/favorite/locked/non-empty containers before probing.
            elseif itemFilter
                and itemFilter(item, fullType, tostring(safeCall(item, "getID", ""))) ~= true
            then
                -- Caller excluded this item before row construction / StateSignature.
            elseif giftOnly ~= true and canFastAggregate(item, fullType) then
                aggregateKey = tostring(containerEntry.id) .. "\031" .. fullType
                aggregate = aggregateByKey[aggregateKey]
                if not aggregate then
                    aggregate = playerItemRow(
                        item,
                        containerEntry.id,
                        player,
                        false,
                        giftPreferences,
                        rowOptions
                    )
                    aggregate.name = tostring(
                        Helpers.probe(fullType).name or aggregate.name)
                    aggregate.aggregate = true
                    aggregate.aggregateKey = aggregateKey
                    aggregate.itemIDs = {}
                    aggregate.stack = 0
                    aggregate.weight = 0
                    aggregateByKey[aggregateKey] = aggregate
                    aggregateRows[#aggregateRows + 1] = aggregate
                end
                addAggregateItem(aggregate, item)
            else
                local row = playerItemRow(
                    item,
                    containerEntry.id,
                    player,
                    giftOnly == true,
                    giftPreferences,
                    rowOptions
                )
                if not giftOnly or row.giftValid == true then
                    rows[#rows + 1] = row
                end
            end
        end
    end
    for index = 1, #aggregateRows do
        local row = aggregateRows[index]
        row.aggregateFingerprint = table.concat({
            tostring(row.stack),
            tostring(row.aggregateFirstID or ""),
            tostring(row.aggregateLastID or ""),
        }, ":")
        rows[#rows + 1] = row
    end
    if currencyRow and currencyRow.currencyUnits > 0 then
        rows[#rows + 1] = currencyRow
    end
    PC_Util.sort(rows, comparePlayerRows)
    return Model.GroupRows(rows, expandedGroups)
end

return Model
