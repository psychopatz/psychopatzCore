-- PsychopatzInventoryItemMatcher_Scan: bounded recursive B42 inventory scanner
-- (also supports lightweight plain-table player.inv fixtures for headless sandbox CI).
-- Kahlua2-safe Lua 5.1; <= 275 LOC.

local Scan = {}

local CURRENCY_TYPES = {
    ["Base.Money"] = true,
    ["Base.MoneyBundle"] = true,
    ["Base.MoneyStack"] = true,
}

function Scan.NowMs()
    if type(getTimeInMillis) == "function" then return tonumber(getTimeInMillis()) or 0 end
    if type(getTimestampMs) == "function" then return tonumber(getTimestampMs()) or 0 end
    return 0
end

function Scan.Trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

function Scan.NormalizeText(s)
    local t = string.lower(tostring(s or ""))
    t = t:gsub("[%p]", " ")
    t = t:gsub("%s+", " ")
    return Scan.Trim(t)
end

local function safeCall(obj, method, ...)
    if not obj or type(obj[method]) ~= "function" then return nil end
    local ok, val = pcall(obj[method], obj, ...)
    if ok then return val end
    return nil
end

local function formatFluidName(rawName)
    local name = Scan.Trim(rawName)
    if name == "" then return "" end
    local tooltipModel = PsychopatzCore and PsychopatzCore.UI
        and PsychopatzCore.UI.InventoryTooltipModel or nil
    if type(tooltipModel) == "table" and type(tooltipModel.FormatFluidName) == "function" then
        local ok, formatted = pcall(tooltipModel.FormatFluidName, name)
        if ok and type(formatted) == "string" and formatted ~= "" then return formatted end
    end
    if type(getText) == "function" then
        local tr = getText("Fluid_Name_" .. name)
        if type(tr) == "string" and tr ~= "" and tr ~= ("Fluid_Name_" .. name) then return tr end
    end
    local fluidClass = rawget(_G, "Fluid")
    if fluidClass and type(fluidClass.Get) == "function" then
        local ok, f = pcall(fluidClass.Get, name)
        if ok and f then
            local uiName = safeCall(f, "getUiName")
            if type(uiName) == "string" and uiName ~= "" then return uiName end
        end
    end
    return name:gsub("([a-z])([A-Z])", "%1 %2")
end

local function extractFluidInfo(item)
    local fc = safeCall(item, "getFluidContainer")
    if not fc then return nil, 0 end
    local amount = tonumber(safeCall(fc, "getAmount")) or 0
    if amount <= 0.0001 then return nil, 0 end
    local primary = safeCall(fc, "getPrimaryFluid")
    local rawName = nil
    if primary then
        rawName = safeCall(primary, "getFluidTypeString")
            or safeCall(primary, "getTranslatedName")
            or safeCall(primary, "getName")
    end
    if not rawName or rawName == "" then
        rawName = safeCall(fc, "getTranslatedName") or safeCall(fc, "getContainerName")
    end
    if type(rawName) ~= "string" or rawName == "" then return nil, amount end
    return formatFluidName(rawName), amount
end

local function isKeyringOrCurrency(item, fullType)
    if CURRENCY_TYPES[fullType] then return true end
    local catLower = string.lower(tostring(safeCall(item, "getDisplayCategory") or safeCall(item, "getCategory") or ""))
    if catLower == "currency" or catLower == "key" then return true end
    local itemType = tostring(safeCall(item, "getType") or "")
    if itemType == "KeyRing" or string.find(fullType, "KeyRing", 1, true) ~= nil then return true end
    if safeCall(item, "hasTag", "Currency") == true or safeCall(item, "hasTag", "KeyRing") == true then return true end
    return false
end

local function isEquippedOrWorn(player, item)
    if safeCall(item, "isEquipped") == true then return true end
    if player then
        if safeCall(player, "isEquipped", item) == true then return true end
        if safeCall(player, "isEquippedClothing", item) == true then return true end
        if safeCall(player, "getPrimaryHandItem") == item then return true end
        if safeCall(player, "getSecondaryHandItem") == item then return true end
    end
    return false
end

local function inspectMarketSense(fullType)
    local ms = rawget(_G, "MarketSense")
    if not ms or type(ms.GetItem) ~= "function" then return nil end
    local ok, fact = pcall(ms.GetItem, fullType)
    if ok and type(fact) == "table" then return fact end
    return nil
end

local function inspectConditionFlags(item)
    local isRotten = safeCall(item, "isRotten") == true
    local isTainted = safeCall(item, "isTaintedWater") == true or safeCall(item, "isTainted") == true
    local isPoison = (tonumber(safeCall(item, "getPoisonPower")) or 0) > 0 or safeCall(item, "isPoison") == true
    local cond = tonumber(safeCall(item, "getCondition"))
    local condMax = tonumber(safeCall(item, "getConditionMax"))
    local isBroken = safeCall(item, "isBroken") == true
        or (cond ~= nil and condMax ~= nil and condMax > 0 and cond <= 0)
    return isRotten, isTainted, isPoison, isBroken
end

local function buildItemEntry(item, depth)
    local fullType = tostring(safeCall(item, "getFullType") or "")
    if fullType == "" then return nil end
    local itemID = safeCall(item, "getID")
    local displayName = Scan.Trim(safeCall(item, "getDisplayName") or safeCall(item, "getName") or "")
    local customName = Scan.Trim(safeCall(item, "getCustomName") or "")
    local fluidName, fluidAmount = extractFluidInfo(item)
    local msFact = inspectMarketSense(fullType)
    local isRotten, isTainted, isPoison, isBroken = inspectConditionFlags(item)
    if displayName == "" then displayName = string.gsub(fullType, "^[^%.]+%.", "") end

    local effectiveName = displayName
    if fluidName and fluidName ~= "" then
        if not string.find(string.lower(displayName), string.lower(fluidName), 1, true) then
            effectiveName = fluidName .. " (" .. displayName .. ")"
        end
    end

    local baseValue = (msFact and tonumber(msFact.baseValue or msFact.value)) or 1
    local category = (msFact and (msFact.category or msFact.primary))
        or safeCall(item, "getDisplayCategory") or safeCall(item, "getCategory") or "Item"
    return {
        item = item, itemID = itemID, fullType = fullType,
        displayName = effectiveName, rawDisplayName = displayName,
        customName = customName ~= "" and customName or nil,
        fluidName = fluidName, fluidAmount = fluidAmount,
        category = tostring(category), subcategory = msFact and msFact.subcategory or nil,
        tags = msFact and msFact.tags or nil, baseValue = baseValue,
        isRotten = isRotten, isTainted = isTainted, isPoison = isPoison, isBroken = isBroken,
        depth = depth or 0,
        normName = Scan.NormalizeText(effectiveName), normRaw = Scan.NormalizeText(displayName),
        normCustom = customName ~= "" and Scan.NormalizeText(customName) or "",
        normFluid = fluidName and Scan.NormalizeText(fluidName) or "",
        normShort = Scan.NormalizeText(string.gsub(fullType, "^[^%.]+%.", "")),
    }
end

-- Lightweight mock player.inv table scanner for offline sandbox/unit tests:
-- accepts player.inv = { { name = "Apple", fullType = "Base.Apple", qty = 2, rotten = false }, ... }
local function scanMockInvEntries(invList, maxItems)
    local entries = {}
    local seq = 0
    for i = 1, #invList do
        if #entries >= maxItems then break end
        local spec = invList[i]
        if type(spec) == "table" then
            local name = Scan.Trim(spec.displayName or spec.name or "")
            local fullType = tostring(spec.fullType or (name ~= "" and ("Base." .. name:gsub("%s+", "")) or ""))
            if fullType ~= "" and name ~= "" then
                local qty = math.max(0, math.floor(tonumber(spec.qty or spec.quantity or spec.count) or 1))
                for q = 1, qty do
                    if #entries >= maxItems then break end
                    seq = seq + 1
                    local id = spec.itemID and (qty == 1 and spec.itemID or (tostring(spec.itemID) .. "_" .. q)) or ("mock_item_" .. seq)
                    entries[#entries + 1] = {
                        item = spec, itemID = id, fullType = fullType,
                        displayName = name, rawDisplayName = name,
                        customName = spec.customName, fluidName = spec.fluidName, fluidAmount = spec.fluidAmount or 0,
                        category = tostring(spec.category or "Item"), subcategory = spec.subcategory,
                        tags = spec.tags, baseValue = tonumber(spec.baseValue) or 1,
                        isRotten = spec.isRotten == true or spec.rotten == true,
                        isTainted = spec.isTainted == true or spec.tainted == true,
                        isPoison = spec.isPoison == true or spec.poison == true,
                        isBroken = spec.isBroken == true or spec.broken == true,
                        depth = 0,
                        normName = Scan.NormalizeText(name), normRaw = Scan.NormalizeText(name),
                        normCustom = spec.customName and Scan.NormalizeText(spec.customName) or "",
                        normFluid = spec.fluidName and Scan.NormalizeText(spec.fluidName) or "",
                        normShort = Scan.NormalizeText(string.gsub(fullType, "^[^%.]+%.", "")),
                    }
                end
            end
        end
    end
    return entries
end

function Scan.ScanPlayerEntries(player, opts, cache, maxItems, maxDepth, cacheTtlMs)
    opts = type(opts) == "table" and opts or {}
    if not player then return {} end
    if type(player) == "table" and type(player.inv) == "table" and type(player.getInventory) ~= "function" then
        return scanMockInvEntries(player.inv, maxItems)
    end
    local now = Scan.NowMs()
    if opts.bypassCache ~= true and cache.playerRef == player
        and now > 0 and (now - cache.atMs) < cacheTtlMs and #cache.entries > 0
    then
        return cache.entries
    end
    local rootInv = safeCall(player, "getInventory")
    if not rootInv then return {} end

    local entries, visitedContainers = {}, {}
    local queue = { { container = rootInv, depth = 0 } }
    local head = 1
    while head <= #queue and #entries < maxItems do
        local node = queue[head]; head = head + 1
        local container, depth = node.container, node.depth
        if container and not visitedContainers[container] then
            visitedContainers[container] = true
            local list = safeCall(container, "getItems")
            local count = list and tonumber(safeCall(list, "size")) or 0
            for i = 0, count - 1 do
                if #entries >= maxItems then break end
                local item = safeCall(list, "get", i)
                if item then
                    local isFav = safeCall(item, "isFavorite") == true
                    local isEq = isEquippedOrWorn(player, item)
                    local fullType = tostring(safeCall(item, "getFullType") or "")
                    local nestedInv = safeCall(item, "getInventory")
                    if nestedInv and depth < maxDepth then
                        queue[#queue + 1] = { container = nestedInv, depth = depth + 1 }
                    end
                    if not isFav and not isEq and fullType ~= "" and not isKeyringOrCurrency(item, fullType) then
                        local entry = buildItemEntry(item, depth)
                        if entry then entries[#entries + 1] = entry end
                    end
                end
            end
        end
    end
    cache.atMs, cache.playerRef, cache.entries = now, player, entries
    return entries
end

return Scan
