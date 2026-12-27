-- Decoupled Core Trade Endpoint contract shared by DynamicTrading,
-- ProjectHoomans survivor barter, and any future commercial addon.
-- Kahlua2-safe Lua 5.1.

local Model = require "PsychopatzCore/UI/Inventory/PsychopatzInventoryModel"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.UI = PsychopatzCore.UI or {}
PsychopatzCore.UI.TradeEndpoint = PsychopatzCore.UI.TradeEndpoint or {}

local Endpoint = PsychopatzCore.UI.TradeEndpoint

function Endpoint.New(traderID, options)
    options = type(options) == "table" and options or {}
    local endpoint = {
        kind = "trade",
        role = "counterparty",
        id = traderID and tostring(traderID) or nil,
        npcID = options.npcID and tostring(options.npcID) or nil,
        snapshot = options.snapshot or {},
        snapshotSerial = 1,
        selectedContainer = "root",
        expandedGroups = {},
        readOnly = false,
    }

    function endpoint:setSnapshot(snapshot)
        self.snapshot = type(snapshot) == "table" and snapshot or {}
        self.snapshotSerial = (tonumber(self.snapshotSerial) or 0) + 1
        return self.snapshot
    end

    function endpoint:payload()
        return self.snapshot
    end

    function endpoint:inventory()
        return nil
    end

    function endpoint:revision()
        return math.max(0, math.floor(tonumber(
            self.snapshot and self.snapshot.stockVersion or 0
        ) or 0))
    end

    function endpoint:snapshotGeneration()
        return math.max(0, math.floor(tonumber(self.snapshotSerial) or 0))
    end

    function endpoint:containers()
        return {{
            id = "root",
            label = tostring(self.snapshot and self.snapshot.stockLabel
                or "For Sale"),
        }}
    end

    function endpoint:rows()
        return Model.BuildTradeStockRows(
            self.snapshot and self.snapshot.items or {}
        )
    end

    function endpoint:priceFor(fullType, operation, itemIDs)
        if operation == "SELL" then
            for _, item in ipairs(self.snapshot and self.snapshot.sellRows or {}) do
                if tostring(item.fullType or "") == tostring(fullType or "") then
                    if type(itemIDs) == "table" and type(item.itemIDs) == "table" then
                        local wanted = {}
                        for _, itemID in ipairs(itemIDs) do
                            wanted[tostring(itemID)] = true
                        end
                        for _, itemID in ipairs(item.itemIDs) do
                            if wanted[tostring(itemID)] then
                                return math.max(0, math.floor(
                                    tonumber(item.unitPrice) or 0))
                            end
                        end
                    elseif type(itemIDs) ~= "table" then
                        return math.max(0, math.floor(tonumber(item.unitPrice) or 0))
                    end
                end
            end
            return 0
        end
        for _, item in ipairs(self.snapshot and self.snapshot.items or {}) do
            if tostring(item.fullType or "") == tostring(fullType or "") then
                local value = operation == "SELL"
                    and item.sellPrice
                    or item.unitPrice
                return math.max(0, math.floor(tonumber(value) or 0))
            end
        end
        return 0
    end

    function endpoint:weight()
        return tonumber(self.snapshot and self.snapshot.usedWeight) or 0,
            tonumber(self.snapshot and self.snapshot.maxWeight) or 0
    end

    function endpoint:requestSnapshot()
        if type(options.requestSnapshot) == "function" then
            return options.requestSnapshot(self) == true
        end
        return false
    end

    function endpoint:send()
        return false, "trade_endpoint_requires_accept"
    end

    function endpoint:quoteRowTotal(side, row, quantity)
        local qty = math.max(0, math.floor(tonumber(quantity) or 0))
        if qty <= 0 then return 0 end
        if type(options.quoteRowTotal) == "function" then
            local quoted = tonumber(options.quoteRowTotal(side, row, qty, self))
            if quoted ~= nil and quoted == quoted and quoted >= 0 then
                return math.floor(quoted)
            end
        end
        local unit = math.max(0, math.floor(tonumber(row and row.unitPrice) or 0))
        return qty * unit
    end

    function endpoint:decorateRow(side, row)
        if type(options.decorateRow) == "function" and type(row) == "table" then
            options.decorateRow(side, row, self)
        end
        if type(row) == "table" and row.refused == true then
            row.restricted = true
            row.catalogCells = type(row.catalogCells) == "table" and row.catalogCells or {}
            row.catalogCells.unitPrice = tostring(row.refusedReason or "Refused")
            row.catalogColors = type(row.catalogColors) == "table" and row.catalogColors or {}
            row.catalogColors.unitPrice = "muted"
        elseif type(row) == "table" and row.priceTagText and tostring(row.priceTagText) ~= "" then
            row.catalogCells = type(row.catalogCells) == "table" and row.catalogCells or {}
            row.catalogCells.unitPrice = "$" .. tostring(math.max(0, math.floor(tonumber(row.unitPrice) or 0)))
                .. " [" .. tostring(row.priceTagText) .. "]"
        end
        if type(row) == "table" and row.priceTooltip and tostring(row.priceTooltip) ~= "" then
            row.tooltipText = tostring(row.priceTooltip)
        end
        return row
    end

    endpoint.allowShortfallGift = options.allowShortfallGift ~= false

    function endpoint:commit(buyRows, sellRows, commitOpts)
        if type(options.commit) ~= "function" then
            return false, "trade_commit_unavailable"
        end
        return options.commit(self, buyRows or {}, sellRows or {}, commitOpts)
    end

    return endpoint
end

return Endpoint
