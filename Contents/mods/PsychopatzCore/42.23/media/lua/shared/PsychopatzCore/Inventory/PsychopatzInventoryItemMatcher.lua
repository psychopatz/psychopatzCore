-- Reusable bounded recursive player inventory item matcher & fuzzy autocorrect
-- utility owned by PsychopatzCore. Shared by PsychopatzSemanticAutocomplete,
-- ProjectHoomans semantic gifting, and DynamicTrading spoken/clicked gifts.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, bounded recursion, exact B42 itemID).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PsychopatzCore = PsychopatzCore or {}
local existingInv = rawget(PsychopatzCore, "Inventory")
local ItemMatcher = (type(existingInv) == "table" and rawget(existingInv, "ItemMatcher"))
    or rawget(PsychopatzCore, "ItemMatcher")
    or {}
if type(existingInv) == "table" then
    existingInv.ItemMatcher = ItemMatcher
end
PsychopatzCore.ItemMatcher = ItemMatcher

ItemMatcher.VERSION = 1
ItemMatcher.CACHE_TTL_MS = 1500
ItemMatcher.MAX_DEPTH = 4
ItemMatcher.MAX_ITEMS = 256
ItemMatcher.MAX_EDIT_DISTANCE = 2

local CURRENCY_TYPES = {
    ["Base.Money"] = true,
    ["Base.MoneyBundle"] = true,
    ["Base.MoneyStack"] = true,
}

local _cache = {
    atMs = -99999,
    playerRef = nil,
    entries = {},
}

local function nowMs()
    if type(getTimeInMillis) == "function" then
        return tonumber(getTimeInMillis()) or 0
    end
    if type(getTimestampMs) == "function" then
        return tonumber(getTimestampMs()) or 0
    end
    return 0
end

local function trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function normalizeText(s)
    local t = string.lower(tostring(s or ""))
    t = t:gsub("[%p]", " ")
    t = t:gsub("%s+", " ")
    return trim(t)
end

local function safeCall(obj, method, ...)
    if not obj or type(obj[method]) ~= "function" then return nil end
    local ok, val = pcall(obj[method], obj, ...)
    if ok then return val end
    return nil
end

local function formatFluidName(rawName)
    local name = trim(rawName)
    if name == "" then return "" end
    local tooltipModel = PsychopatzCore and PsychopatzCore.UI
        and PsychopatzCore.UI.InventoryTooltipModel or nil
    if type(tooltipModel) == "table" and type(tooltipModel.FormatFluidName) == "function" then
        local ok, formatted = pcall(tooltipModel.FormatFluidName, name)
        if ok and type(formatted) == "string" and formatted ~= "" then
            return formatted
        end
    end
    if type(getText) == "function" then
        local tr = getText("Fluid_Name_" .. name)
        if type(tr) == "string" and tr ~= "" and tr ~= ("Fluid_Name_" .. name) then
            return tr
        end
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
        rawName = safeCall(fc, "getTranslatedName")
            or safeCall(fc, "getContainerName")
    end
    if type(rawName) ~= "string" or rawName == "" then return nil, amount end
    return formatFluidName(rawName), amount
end

local function isKeyringOrCurrency(item, fullType)
    if CURRENCY_TYPES[fullType] then return true end
    local cat = tostring(safeCall(item, "getDisplayCategory") or safeCall(item, "getCategory") or "")
    local catLower = string.lower(cat)
    if catLower == "currency" or catLower == "key" then return true end
    local itemType = tostring(safeCall(item, "getType") or "")
    if itemType == "KeyRing" or string.find(fullType, "KeyRing", 1, true) ~= nil then
        return true
    end
    if safeCall(item, "hasTag", "Currency") == true or safeCall(item, "hasTag", "KeyRing") == true then
        return true
    end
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
    local isPoison = (tonumber(safeCall(item, "getPoisonPower")) or 0) > 0
        or safeCall(item, "isPoison") == true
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
    local displayName = trim(safeCall(item, "getDisplayName") or safeCall(item, "getName") or "")
    local customName = trim(safeCall(item, "getCustomName") or "")
    local fluidName, fluidAmount = extractFluidInfo(item)
    local msFact = inspectMarketSense(fullType)
    local isRotten, isTainted, isPoison, isBroken = inspectConditionFlags(item)

    if displayName == "" then
        displayName = string.gsub(fullType, "^[^%.]+%.", "")
    end

    local effectiveName = displayName
    if fluidName and fluidName ~= "" then
        local dnLower = string.lower(displayName)
        local fnLower = string.lower(fluidName)
        if not string.find(dnLower, fnLower, 1, true) then
            effectiveName = fluidName .. " (" .. displayName .. ")"
        end
    end

    local baseValue = (msFact and tonumber(msFact.baseValue or msFact.value)) or 1
    local category = (msFact and (msFact.category or msFact.primary))
        or safeCall(item, "getDisplayCategory")
        or safeCall(item, "getCategory")
        or "Item"
    local subcategory = msFact and msFact.subcategory or nil
    local tags = msFact and msFact.tags or nil

    return {
        item = item,
        itemID = itemID,
        fullType = fullType,
        displayName = effectiveName,
        rawDisplayName = displayName,
        customName = customName ~= "" and customName or nil,
        fluidName = fluidName,
        fluidAmount = fluidAmount,
        category = tostring(category),
        subcategory = subcategory,
        tags = tags,
        baseValue = baseValue,
        isRotten = isRotten,
        isTainted = isTainted,
        isPoison = isPoison,
        isBroken = isBroken,
        depth = depth or 0,
        normName = normalizeText(effectiveName),
        normRaw = normalizeText(displayName),
        normCustom = customName ~= "" and normalizeText(customName) or "",
        normFluid = fluidName and normalizeText(fluidName) or "",
        normShort = normalizeText(string.gsub(fullType, "^[^%.]+%.", "")),
    }
end

local function scanPlayerEntries(player, opts)
    opts = type(opts) == "table" and opts or {}
    if not player then return {} end

    local now = nowMs()
    if opts.bypassCache ~= true
        and _cache.playerRef == player
        and now > 0 and (now - _cache.atMs) < ItemMatcher.CACHE_TTL_MS
        and #_cache.entries > 0
    then
        return _cache.entries
    end

    local rootInv = safeCall(player, "getInventory")
    if not rootInv then return {} end

    local entries = {}
    local visitedContainers = {}
    local queue = { { container = rootInv, depth = 0 } }
    local head = 1

    while head <= #queue and #entries < ItemMatcher.MAX_ITEMS do
        local node = queue[head]
        head = head + 1
        local container = node.container
        local depth = node.depth
        if container and not visitedContainers[container] then
            visitedContainers[container] = true
            local list = safeCall(container, "getItems")
            local count = list and tonumber(safeCall(list, "size")) or 0
            for i = 0, count - 1 do
                if #entries >= ItemMatcher.MAX_ITEMS then break end
                local item = safeCall(list, "get", i)
                if item then
                    local isFav = safeCall(item, "isFavorite") == true
                    local isEq = isEquippedOrWorn(player, item)
                    local fullType = tostring(safeCall(item, "getFullType") or "")
                    local nestedInv = safeCall(item, "getInventory")
                    -- Always traverse equipped/carried bags up to MAX_DEPTH
                    if nestedInv and depth < ItemMatcher.MAX_DEPTH then
                        queue[#queue + 1] = { container = nestedInv, depth = depth + 1 }
                    end
                    if not isFav and not isEq and fullType ~= ""
                        and not isKeyringOrCurrency(item, fullType)
                    then
                        local entry = buildItemEntry(item, depth)
                        if entry then
                            entries[#entries + 1] = entry
                        end
                    end
                end
            end
        end
    end

    _cache.atMs = now
    _cache.playerRef = player
    _cache.entries = entries
    return entries
end

-- Kahlua2-safe bounded Levenshtein distance (returns maxDist + 1 if exceeded).
function ItemMatcher.EditDistance(a, b, maxDist)
    a = tostring(a or "")
    b = tostring(b or "")
    local la, lb = #a, #b
    maxDist = tonumber(maxDist) or ItemMatcher.MAX_EDIT_DISTANCE
    if a == b then return 0 end
    if math.abs(la - lb) > maxDist then return maxDist + 1 end
    if la == 0 then return lb end
    if lb == 0 then return la end

    local prev = {}
    local curr = {}
    for j = 0, lb do prev[j] = j end
    for i = 1, la do
        curr[0] = i
        local rowMin = i
        local ca = string.byte(a, i)
        for j = 1, lb do
            local cost = (ca == string.byte(b, j)) and 0 or 1
            local del = prev[j] + 1
            local ins = curr[j - 1] + 1
            local sub = prev[j - 1] + cost
            local best = del
            if ins < best then best = ins end
            if sub < best then best = sub end
            curr[j] = best
            if best < rowMin then rowMin = best end
        end
        if rowMin > maxDist then return maxDist + 1 end
        for j = 0, lb do prev[j] = curr[j] end
    end
    return prev[lb]
end

local function splitTokens(s)
    local out = {}
    for w in string.gmatch(tostring(s or ""), "%S+") do
        out[#out + 1] = w
    end
    return out
end

local function scoreCandidate(queryNorm, qTokens, entry)
    local fields = {
        { text = entry.normFluid, weight = 1.05 },
        { text = entry.normName, weight = 1.00 },
        { text = entry.normRaw, weight = 0.96 },
        { text = entry.normCustom, weight = 1.02 },
        { text = entry.normShort, weight = 0.90 },
    }
    local best = 0
    for i = 1, #fields do
        local f = fields[i].text
        local w = fields[i].weight
        if f and f ~= "" then
            if f == queryNorm then
                best = math.max(best, 1.0 * w)
            elseif string.sub(f, 1, #queryNorm) == queryNorm then
                best = math.max(best, 0.92 * w)
            elseif string.find(f, queryNorm, 1, true) ~= nil then
                best = math.max(best, 0.85 * w)
            else
                -- Token overlap + fuzzy per-token edit distance
                local fTokens = splitTokens(f)
                if #qTokens > 0 and #fTokens > 0 then
                    local matched = 0
                    for qi = 1, #qTokens do
                        local qt = qTokens[qi]
                        local tBest = 0
                        for fi = 1, #fTokens do
                            local ft = fTokens[fi]
                            if ft == qt then
                                tBest = 1.0; break
                            elseif #qt >= 3 and string.sub(ft, 1, #qt) == qt then
                                tBest = math.max(tBest, 0.88)
                            elseif #qt >= 3 then
                                local md = (#qt >= 5 and #ft >= 5) and 2 or 1
                                local d = ItemMatcher.EditDistance(qt, ft, md)
                                if d <= md then
                                    tBest = math.max(tBest, d == 1 and 0.80 or 0.72)
                                end
                            end
                        end
                        matched = matched + tBest
                    end
                    local ratio = matched / #qTokens
                    if ratio >= 0.65 then
                        best = math.max(best, ratio * 0.82 * w)
                    end
                end
            end
        end
    end
    return best
end

local function compareGroupsByValue(a, b)
    local aBad = (a.isRotten or a.isTainted or a.isPoison or a.isBroken) and 1 or 0
    local bBad = (b.isRotten or b.isTainted or b.isPoison or b.isBroken) and 1 or 0
    if aBad ~= bBad then return aBad < bBad end
    local av = tonumber(a.baseValue) or 0
    local bv = tonumber(b.baseValue) or 0
    if math.abs(av - bv) > 0.01 then return av > bv end
    return tostring(a.displayName) < tostring(b.displayName)
end

local function compareScoredMatches(a, b)
    if math.abs((a.score or 0) - (b.score or 0)) > 0.005 then
        return (a.score or 0) > (b.score or 0)
    end
    return compareGroupsByValue(a, b)
end

local function groupEligibleEntries(entries, opts)
    opts = type(opts) == "table" and opts or {}
    local filterFn = type(opts.filter) == "function" and opts.filter or nil
    local enrichFn = type(opts.enrich) == "function" and opts.enrich or nil
    local groupsByKey = {}
    local groups = {}

    for i = 1, #entries do
        local e = entries[i]
        if not filterFn or filterFn(e.item, e) == true then
            local stateTag = (e.isRotten and "R" or "")
                .. (e.isTainted and "T" or "")
                .. (e.isPoison and "P" or "")
                .. (e.isBroken and "B" or "")
            local gKey = e.fullType .. "|" .. tostring(e.fluidName or "") .. "|" .. stateTag
            local g = groupsByKey[gKey]
            if not g then
                g = {
                    key = gKey,
                    itemID = e.itemID,
                    itemIDs = {},
                    items = {},
                    fullType = e.fullType,
                    displayName = e.displayName,
                    rawDisplayName = e.rawDisplayName,
                    customName = e.customName,
                    fluidName = e.fluidName,
                    category = e.category,
                    subcategory = e.subcategory,
                    tags = e.tags,
                    baseValue = e.baseValue,
                    isRotten = e.isRotten,
                    isTainted = e.isTainted,
                    isPoison = e.isPoison,
                    isBroken = e.isBroken,
                    quantity = 0,
                    normName = e.normName,
                    normRaw = e.normRaw,
                    normCustom = e.normCustom,
                    normFluid = e.normFluid,
                    normShort = e.normShort,
                }
                if enrichFn then
                    enrichFn(g, e.item)
                end
                groupsByKey[gKey] = g
                groups[#groups + 1] = g
            end
            g.quantity = g.quantity + 1
            if e.itemID ~= nil then
                g.itemIDs[#g.itemIDs + 1] = e.itemID
            end
            g.items[#g.items + 1] = e.item
        end
    end

    PC_Util.sort(groups, compareGroupsByValue)
    return groups
end

function ItemMatcher.ResetCache()
    _cache.atMs = -99999
    _cache.playerRef = nil
    _cache.entries = {}
    return true
end

function ItemMatcher.ListEligible(player, opts)
    opts = type(opts) == "table" and opts or {}
    local entries = scanPlayerEntries(player, opts)
    local groups = groupEligibleEntries(entries, opts)
    local limit = tonumber(opts.limit)
    if limit and limit > 0 and #groups > limit then
        local trimmed = {}
        for i = 1, limit do trimmed[i] = groups[i] end
        return trimmed
    end
    return groups
end

function ItemMatcher.Match(player, query, opts)
    opts = type(opts) == "table" and opts or {}
    local qNorm = normalizeText(query)
    if qNorm == "" then
        return { status = "not_found", query = tostring(query or ""), candidates = {} }
    end
    local groups = ItemMatcher.ListEligible(player, opts)
    local qTokens = splitTokens(qNorm)
    local scored = {}
    local minScore = tonumber(opts.minScore) or 0.58

    for i = 1, #groups do
        local g = groups[i]
        local s = scoreCandidate(qNorm, qTokens, g)
        if s >= minScore then
            local row = {}
            for k, v in pairs(g) do row[k] = v end
            row.score = s
            scored[#scored + 1] = row
        end
    end

    if #scored == 0 then
        return { status = "not_found", query = tostring(query or ""), candidates = {} }
    end

    PC_Util.sort(scored, compareScoredMatches)
    local top = scored[1]
    local second = scored[2]
    local isAmbiguous = second ~= nil
        and top.score < 0.96
        and math.abs(top.score - second.score) < 0.08

    if isAmbiguous then
        local cands = {}
        for i = 1, math.min(5, #scored) do cands[i] = scored[i] end
        return {
            status = "ambiguous",
            query = tostring(query or ""),
            score = top.score,
            candidates = cands,
        }
    end

    return {
        status = "matched",
        query = tostring(query or ""),
        itemID = top.itemID,
        itemIDs = top.itemIDs,
        items = top.items,
        fullType = top.fullType,
        displayName = top.displayName,
        fluidName = top.fluidName,
        quantity = top.quantity,
        baseValue = top.baseValue,
        isRotten = top.isRotten,
        isTainted = top.isTainted,
        isPoison = top.isPoison,
        isBroken = top.isBroken,
        score = top.score,
        candidates = scored,
    }
end

local function compareSuggestions(a, b)
    if math.abs((a.score or 0) - (b.score or 0)) > 0.005 then
        return (a.score or 0) > (b.score or 0)
    end
    return tostring(a.label) < tostring(b.label)
end

function ItemMatcher.SuggestCompletions(player, lastWord, opts)
    opts = type(opts) == "table" and opts or {}
    local lw = string.lower(trim(lastWord))
    local limit = math.max(1, math.min(12, tonumber(opts.limit) or 6))
    local groups = ItemMatcher.ListEligible(player, opts)
    local out = {}
    local seen = {}

    local function push(label, completion, kind, score, g)
        local key = string.lower(completion)
        if seen[key] then return end
        seen[key] = true
        out[#out + 1] = {
            label = label,
            completion = completion,
            kind = kind,
            score = score,
            itemID = g.itemID,
            fullType = g.fullType,
        }
    end

    for i = 1, #groups do
        local g = groups[i]
        local candidateTerm = (g.fluidName and g.fluidName ~= "") and g.fluidName or g.rawDisplayName
        local termLower = string.lower(trim(candidateTerm))
        local fullLower = string.lower(trim(g.displayName))
        if termLower ~= "" then
            if lw == "" then
                push(g.displayName, termLower, "inventory", 0.70, g)
            elseif termLower ~= lw then
                if string.sub(termLower, 1, #lw) == lw then
                    push(g.displayName, termLower, "inventory", 0.95, g)
                elseif string.find(termLower, lw, 1, true) ~= nil
                    or string.find(fullLower, lw, 1, true) ~= nil
                then
                    push(g.displayName, termLower, "inventory", 0.85, g)
                elseif #lw >= 3 then
                    local firstWord = string.match(termLower, "^(%S+)") or termLower
                    local maxD = (#lw >= 5 and #firstWord >= 5) and 2 or 1
                    local d = ItemMatcher.EditDistance(lw, firstWord, maxD)
                    if d <= maxD then
                        push(g.displayName, termLower, "autocorrect", 0.82 - d * 0.05, g)
                    end
                end
            end
        end
    end

    PC_Util.sort(out, compareSuggestions)
    if #out > limit then
        local trimmed = {}
        for i = 1, limit do trimmed[i] = out[i] end
        return trimmed
    end
    return out
end

return ItemMatcher
