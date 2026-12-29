-- Reusable bounded recursive player inventory item matcher & fuzzy autocorrect
-- utility owned by PsychopatzCore. Sole player-inventory scanner/scorer shared by
-- Autocomplete, ProjectHoomans semantic gifting, and DynamicTrading spoken/clicked gifts.
-- Kahlua2-safe Lua 5.1; <= 330 LOC (scanner in PsychopatzInventoryItemMatcher_Scan.lua).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Scan = require "PsychopatzCore/Inventory/PsychopatzInventoryItemMatcher_Scan"
local Quantity = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticQuantity"

PsychopatzCore = PsychopatzCore or {}
local existingInv = rawget(PsychopatzCore, "Inventory")
local ItemMatcher = (type(existingInv) == "table" and rawget(existingInv, "ItemMatcher"))
    or rawget(PsychopatzCore, "ItemMatcher")
    or {}
if type(existingInv) == "table" then existingInv.ItemMatcher = ItemMatcher end
PsychopatzCore.ItemMatcher = ItemMatcher

ItemMatcher.VERSION = 2
ItemMatcher.CACHE_TTL_MS = 1500
ItemMatcher.MAX_DEPTH = 4
ItemMatcher.MAX_ITEMS = 256
ItemMatcher.MAX_EDIT_DISTANCE = 2

local _cache = { atMs = -99999, playerRef = nil, entries = {} }
local trim = Scan.Trim
local normalizeText = Scan.NormalizeText

function ItemMatcher.EditDistance(a, b, maxDist)
    a, b = tostring(a or ""), tostring(b or "")
    local la, lb = #a, #b
    maxDist = tonumber(maxDist) or ItemMatcher.MAX_EDIT_DISTANCE
    if a == b then return 0 end
    if math.abs(la - lb) > maxDist then return maxDist + 1 end
    if la == 0 then return lb end
    if lb == 0 then return la end
    local prev, curr = {}, {}
    for j = 0, lb do prev[j] = j end
    for i = 1, la do
        curr[0] = i
        local rowMin, ca = i, string.byte(a, i)
        for j = 1, lb do
            local cost = (ca == string.byte(b, j)) and 0 or 1
            local best = prev[j] + 1
            if curr[j - 1] + 1 < best then best = curr[j - 1] + 1 end
            if prev[j - 1] + cost < best then best = prev[j - 1] + cost end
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
    for w in string.gmatch(tostring(s or ""), "%S+") do out[#out + 1] = w end
    return out
end

local function scoreSingleQuery(queryNorm, qTokens, entry)
    local fields = {
        { text = entry.normFluid, weight = 1.05 },
        { text = entry.normName, weight = 1.00 },
        { text = entry.normRaw, weight = 0.96 },
        { text = entry.normCustom, weight = 1.02 },
        { text = entry.normShort, weight = 0.90 },
        { text = entry.normSubcategory, weight = 0.88 },
        { text = entry.normCategory, weight = 0.82 },
    }
    if type(entry.extraNormFields) == "table" then
        for i = 1, #entry.extraNormFields do
            fields[#fields + 1] = entry.extraNormFields[i]
        end
    end
    local best = 0
    for i = 1, #fields do
        local f, w = fields[i].text, fields[i].weight
        if f and f ~= "" then
            if f == queryNorm then
                best = math.max(best, 1.0 * w)
            elseif string.sub(f, 1, #queryNorm) == queryNorm then
                best = math.max(best, 0.92 * w)
            elseif string.find(f, queryNorm, 1, true) ~= nil then
                best = math.max(best, 0.85 * w)
            else
                local fTokens = splitTokens(f)
                if #qTokens > 0 and #fTokens > 0 then
                    local matched = 0
                    for qi = 1, #qTokens do
                        local qt, tBest = qTokens[qi], 0
                        for fi = 1, #fTokens do
                            local ft = fTokens[fi]
                            if ft == qt then
                                tBest = 1.0; break
                            elseif #qt >= 3 and string.sub(ft, 1, #qt) == qt then
                                tBest = math.max(tBest, 0.88)
                            elseif #qt >= 3 then
                                local md = (#qt >= 5 and #ft >= 5) and 2 or 1
                                local d = ItemMatcher.EditDistance(qt, ft, md)
                                if d <= md then tBest = math.max(tBest, d == 1 and 0.80 or 0.72) end
                            end
                        end
                        matched = matched + tBest
                    end
                    local ratio = matched / #qTokens
                    if ratio >= 0.65 then best = math.max(best, ratio * 0.82 * w) end
                end
            end
        end
    end
    return best
end

local function scoreCandidate(queryNorm, qTokens, singularNorm, sTokens, entry)
    local s1 = scoreSingleQuery(queryNorm, qTokens, entry)
    if singularNorm and singularNorm ~= "" and singularNorm ~= queryNorm then
        local s2 = scoreSingleQuery(singularNorm, sTokens, entry)
        if s2 > s1 then s1 = s2 end
    end
    return s1
end

local function compareGroupsByValue(a, b)
    local aBad = (a.isRotten or a.isTainted or a.isPoison or a.isBroken) and 1 or 0
    local bBad = (b.isRotten or b.isTainted or b.isPoison or b.isBroken) and 1 or 0
    if aBad ~= bBad then return aBad < bBad end
    local av, bv = tonumber(a.baseValue) or 0, tonumber(b.baseValue) or 0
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
    local groupsByKey, groups = {}, {}
    for i = 1, #entries do
        local e = entries[i]
        if not filterFn or filterFn(e.item, e) == true then
            local stateTag = (e.isRotten and "R" or "") .. (e.isTainted and "T" or "")
                .. (e.isPoison and "P" or "") .. (e.isBroken and "B" or "")
            local gKey = e.fullType .. "|" .. tostring(e.fluidName or "") .. "|" .. stateTag
            local g = groupsByKey[gKey]
            if not g then
                g = {
                    key = gKey, itemID = e.itemID, itemIDs = {}, items = {},
                    fullType = e.fullType, displayName = e.displayName, rawDisplayName = e.rawDisplayName,
                    customName = e.customName, fluidName = e.fluidName,
                    category = e.category, subcategory = e.subcategory, tags = e.tags, baseValue = e.baseValue,
                    isRotten = e.isRotten, isTainted = e.isTainted, isPoison = e.isPoison, isBroken = e.isBroken,
                    quantity = 0, normName = e.normName, normRaw = e.normRaw, normCustom = e.normCustom,
                    normFluid = e.normFluid, normShort = e.normShort,
                    normCategory = normalizeText(e.category),
                    normSubcategory = e.subcategory and normalizeText(e.subcategory) or "",
                    extraNormFields = nil,
                }
                if type(e.tags) == "table" then
                    g.extraNormFields = g.extraNormFields or {}
                    for ti = 1, #e.tags do
                        local tn = normalizeText(e.tags[ti])
                        if tn ~= "" then g.extraNormFields[#g.extraNormFields + 1] = { text = tn, weight = 0.80 } end
                    end
                end
                if enrichFn then enrichFn(g, e.item) end
                groupsByKey[gKey] = g
                groups[#groups + 1] = g
            end
            g.quantity = g.quantity + 1
            if e.itemID ~= nil then g.itemIDs[#g.itemIDs + 1] = e.itemID end
            g.items[#g.items + 1] = e.item
        end
    end
    PC_Util.sort(groups, compareGroupsByValue)
    return groups
end

function ItemMatcher.ResetCache()
    _cache.atMs, _cache.playerRef, _cache.entries = -99999, nil, {}
    return true
end

function ItemMatcher.ListEligible(player, opts)
    opts = type(opts) == "table" and opts or {}
    local entries = Scan.ScanPlayerEntries(player, opts, _cache, ItemMatcher.MAX_ITEMS, ItemMatcher.MAX_DEPTH, ItemMatcher.CACHE_TTL_MS)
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
    local reqQty = math.max(1, math.floor(tonumber(opts.requestedQty or opts.quantity) or 1))
    local parsedQty = Quantity and Quantity.Parse(tostring(query or "")) or nil
    local rawItem = (parsedQty and parsedQty.item ~= "") and parsedQty.item or tostring(query or "")
    if opts.requestedQty == nil and opts.quantity == nil and parsedQty and parsedQty.numeric then
        reqQty = parsedQty.numeric
    end
    local qNorm = normalizeText(rawItem)
    local singularNorm = (parsedQty and parsedQty.singular ~= "") and normalizeText(parsedQty.singular) or normalizeText(Quantity.SingularizePhrase(qNorm))
    if qNorm == "" then
        return { status = "not_found", stockStatus = "empty", query = tostring(query or ""), requestedQty = reqQty, availableQuantity = 0, candidates = {} }
    end
    local groups = ItemMatcher.ListEligible(player, opts)
    local qTokens, sTokens = splitTokens(qNorm), splitTokens(singularNorm)
    local scored, minScore = {}, tonumber(opts.minScore) or 0.58
    for i = 1, #groups do
        local g = groups[i]
        local s = scoreCandidate(qNorm, qTokens, singularNorm, sTokens, g)
        if s >= minScore then
            local row = {}
            for k, v in pairs(g) do row[k] = v end
            row.score = s
            scored[#scored + 1] = row
        end
    end
    if #scored == 0 then
        return { status = "not_found", stockStatus = "empty", query = tostring(query or ""), requestedQty = reqQty, availableQuantity = 0, candidates = {} }
    end

    PC_Util.sort(scored, compareScoredMatches)
    local top, second = scored[1], scored[2]
    local margin = tonumber(opts.margin) or 0.08
    local isAmbiguous = second ~= nil and margin >= 0 and top.score < 0.96 and math.abs(top.score - second.score) < margin
    if isAmbiguous then
        local cands, chips = {}, {}
        for i = 1, math.min(5, #scored) do
            local c = scored[i]
            cands[i] = c
            chips[i] = {
                label = c.displayName, itemID = c.itemID, fullType = c.fullType,
                availableQuantity = c.quantity, requestedQty = reqQty,
                isPeaceOffering = opts.isPeaceOffering == true, apologyTopic = opts.apologyTopic,
            }
        end
        return {
            status = "ambiguous", stockStatus = "ambiguous", query = tostring(query or ""),
            requestedQty = reqQty, isPeaceOffering = opts.isPeaceOffering == true, apologyTopic = opts.apologyTopic,
            score = top.score, candidates = cands, chips = chips,
        }
    end

    local avail = tonumber(top.quantity) or 0
    local transferQty = math.min(reqQty, avail)
    local transferIDs = {}
    for i = 1, math.min(transferQty, #(top.itemIDs or {})) do
        transferIDs[i] = top.itemIDs[i]
    end
    local isBackfire = (top.isRotten == true or top.isTainted == true or top.isPoison == true)
    return {
        status = "matched",
        stockStatus = (avail >= reqQty) and "exact" or "partial",
        query = tostring(query or ""),
        requestedQty = reqQty,
        availableQuantity = avail,
        transferQuantity = transferQty,
        shortfall = math.max(0, reqQty - avail),
        itemID = top.itemID, itemIDs = top.itemIDs, transferItemIDs = transferIDs,
        items = top.items, fullType = top.fullType, displayName = top.displayName,
        fluidName = top.fluidName, quantity = avail, baseValue = top.baseValue,
        isRotten = top.isRotten, isTainted = top.isTainted, isPoison = top.isPoison,
        isBroken = top.isBroken, isBackfire = isBackfire, score = top.score, candidates = scored,
    }
end

local function compareSuggestions(a, b)
    if math.abs((a.score or 0) - (b.score or 0)) > 0.005 then return (a.score or 0) > (b.score or 0) end
    return tostring(a.label) < tostring(b.label)
end

function ItemMatcher.SuggestCompletions(player, lastWord, opts)
    opts = type(opts) == "table" and opts or {}
    local lw = string.lower(trim(lastWord))
    local limit = math.max(1, math.min(12, tonumber(opts.limit) or 6))
    local groups = ItemMatcher.ListEligible(player, opts)
    local out, seen = {}, {}
    local function push(label, completion, kind, score, g)
        local key = string.lower(completion)
        if seen[key] then return end
        seen[key] = true
        out[#out + 1] = { label = label, completion = completion, kind = kind, score = score, itemID = g.itemID, fullType = g.fullType }
    end
    for i = 1, #groups do
        local g = groups[i]
        local termLower = string.lower(trim((g.fluidName and g.fluidName ~= "") and g.fluidName or g.rawDisplayName))
        local fullLower = string.lower(trim(g.displayName))
        if termLower ~= "" then
            if lw == "" then push(g.displayName, termLower, "inventory", 0.70, g)
            elseif termLower ~= lw then
                if string.sub(termLower, 1, #lw) == lw then push(g.displayName, termLower, "inventory", 0.95, g)
                elseif string.find(termLower, lw, 1, true) ~= nil or string.find(fullLower, lw, 1, true) ~= nil then push(g.displayName, termLower, "inventory", 0.85, g)
                elseif #lw >= 3 then
                    local firstWord = string.match(termLower, "^(%S+)") or termLower
                    local maxD = (#lw >= 5 and #firstWord >= 5) and 2 or 1
                    local d = ItemMatcher.EditDistance(lw, firstWord, maxD)
                    if d <= maxD then push(g.displayName, termLower, "autocorrect", 0.82 - d * 0.05, g) end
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
