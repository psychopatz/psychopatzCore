-- Reusable, icon-ready Item Autocomplete & Autocorrect Subsystem for PsychopatzCore.
-- Queries ALL MarketSense vanilla + auto-registered modded items (auto-refreshing on
-- MarketSense catalog revisions), compiled PZ 1993 category/shorthand slots, custom
-- third-party mod providers, and (when `includeAllScripts = true`) every non-obsolete
-- ScriptManager item by display name, short script ID, or Module.Item fullType.
-- Every result carries `fullType` / `iconFullType` for PsychopatzImageResolver icons.
-- Kahlua2-safe Lua 5.1 (PC_Util.sort); zero hot-path closures.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local ItemMatcher = require "PsychopatzCore/Inventory/PsychopatzInventoryItemMatcher"
local Index = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzItemAutocomplete_Index"

local NLU = PsychopatzCore.ConvoEngine.NLU
local ItemAC = NLU.ItemAutocomplete or {}
NLU.ItemAutocomplete = ItemAC

ItemAC.VERSION = 2
ItemAC.MAX_RESULTS = 8
ItemAC.Providers = ItemAC.Providers or {}
ItemAC.ProviderOrder = ItemAC.ProviderOrder or {}

ItemAC.EnsureIndex = Index.Ensure
ItemAC.EnsureAllScripts = Index.EnsureAllScripts
ItemAC.Invalidate = Index.Invalidate
ItemAC.ResolveSlotIcon = Index.ResolveSlotIcon

local function compareProviders(a, b)
    local pa = ItemAC.Providers[a] and ItemAC.Providers[a].priority or 50
    local pb = ItemAC.Providers[b] and ItemAC.Providers[b].priority or 50
    if pa ~= pb then return pa > pb end
    return tostring(a) < tostring(b)
end

local function compareMatches(a, b)
    if math.abs((a.score or 0) - (b.score or 0)) > 0.002 then
        return (a.score or 0) > (b.score or 0)
    end
    if (a.isModded == true) ~= (b.isModded == true) then
        return a.isModded ~= true
    end
    if #tostring(a.label or "") ~= #tostring(b.label or "") then
        return #tostring(a.label or "") < #tostring(b.label or "")
    end
    return tostring(a.label or "") < tostring(b.label or "")
end

function ItemAC.RegisterProvider(id, fn, priority)
    id = tostring(id or "")
    if id == "" or type(fn) ~= "function" then return false end
    local existed = ItemAC.Providers[id] ~= nil
    ItemAC.Providers[id] = { id = id, fn = fn, priority = tonumber(priority) or 50 }
    if not existed then ItemAC.ProviderOrder[#ItemAC.ProviderOrder + 1] = id end
    PC_Util.sort(ItemAC.ProviderOrder, compareProviders)
    return true
end

function ItemAC.UnregisterProvider(id)
    id = tostring(id or "")
    if not ItemAC.Providers[id] then return false end
    ItemAC.Providers[id] = nil
    for i = #ItemAC.ProviderOrder, 1, -1 do
        if ItemAC.ProviderOrder[i] == id then table.remove(ItemAC.ProviderOrder, i) end
    end
    return true
end

local function trimString(s)
    local t = tostring(s or "")
    t = string.gsub(t, "^%s+", "")
    t = string.gsub(t, "%s+$", "")
    return t
end

local function makeCatalogHit(rec, score, mKind, dist)
    return {
        label = rec.label,
        completion = rec.norm,
        fullType = rec.fullType,
        iconFullType = rec.fullType,
        category = rec.category,
        subcategory = rec.subcategory,
        sourceModId = rec.sourceModId,
        sourceModName = rec.sourceModName,
        isModded = rec.isModded == true,
        price = rec.price,
        kind = (mKind == "autocorrect") and "autocorrect" or "item",
        matchKind = mKind,
        distance = dist or 0,
        score = score,
    }
end

local function splitQueryWords(q)
    local words = {}
    for w in string.gmatch(q, "[%w]+") do
        if #w >= 1 then words[#words + 1] = w end
    end
    return words
end

local function matchesAllWords(searchText, words)
    if type(searchText) ~= "string" then return false end
    local padded = " " .. searchText
    for i = 1, #words do
        local w = words[i]
        if string.find(padded, " " .. w, 1, true) == nil
            and string.find(searchText, w, 1, true) == nil
        then
            return false
        end
    end
    return true
end

local function pushUniqueResult(results, seenKey, row)
    local key = tostring(row.fullType or ("slot:" .. tostring(row.completion or row.label)))
    local prev = seenKey[key]
    if prev then
        if (row.score or 0) > (prev.score or 0) then
            for k, v in pairs(row) do prev[k] = v end
        end
        return
    end
    seenKey[key] = row
    results[#results + 1] = row
end

local function scoreModulePrefixed(idx, modPart, itemPart, itemNorm, allowExact, editDist, results, seenKey)
    local buckets = {}
    local exactBucket = idx.byModule[modPart]
    if type(exactBucket) == "table" then
        buckets[#buckets + 1] = exactBucket
    else
        local order = idx.moduleOrder or {}
        for i = 1, #order do
            local m = order[i]
            if string.sub(m, 1, #modPart) == modPart and type(idx.byModule[m]) == "table" then
                buckets[#buckets + 1] = idx.byModule[m]
                if #buckets >= 4 then break end
            end
        end
    end

    local scanned = 0
    for bi = 1, #buckets do
        local list = buckets[bi]
        for i = 1, #list do
            local rec = list[i]
            scanned = scanned + 1
            if itemPart == "" then
                pushUniqueResult(results, seenKey, makeCatalogHit(rec, 0.76, "prefix", 0))
                if #results >= 48 then return end
            else
                local sl = rec.shortLow or ""
                local sn = rec.shortNorm or ""
                local dn = rec.norm or ""
                local score, mKind, dist = nil, nil, 0
                if sl == itemPart or dn == itemNorm then
                    if allowExact then score, mKind = 1.04, "exact" end
                elseif string.sub(sl, 1, #itemPart) == itemPart then
                    score, mKind = 0.94 - math.min(0.10, (#sl - #itemPart) * 0.003), "prefix"
                elseif itemNorm ~= "" and string.sub(dn, 1, #itemNorm) == itemNorm then
                    score, mKind = 0.90 - math.min(0.10, (#dn - #itemNorm) * 0.003), "prefix"
                elseif string.find(sl, itemPart, 1, true) ~= nil
                    or (itemNorm ~= "" and string.find(sn, itemNorm, 1, true) ~= nil)
                    or (itemNorm ~= "" and string.find(dn, itemNorm, 1, true) ~= nil)
                then
                    score, mKind = 0.82 - math.min(0.10, #sl * 0.002), "token"
                elseif #itemPart >= 3 and scanned <= 2000 and type(editDist) == "function" then
                    local maxD = (#itemPart >= 5) and 2 or 1
                    if math.abs(#sl - #itemPart) <= maxD then
                        local d = editDist(itemPart, sl, maxD)
                        if d and d <= maxD then
                            score, mKind, dist = 0.72 - d * 0.07, "autocorrect", d
                        end
                    end
                end
                if score then
                    pushUniqueResult(results, seenKey, makeCatalogHit(rec, score, mKind, dist))
                end
            end
        end
    end
end

local function scoreCatalogRecord(rec, q, rawLow, words, matchFullType, allowExact, dist, results, seenKey)
    local norm = rec.norm or ""
    local score, mKind = nil, nil
    if norm == q then
        if not allowExact then return end
        score, mKind = 1.00, "exact"
    elseif matchFullType and (rec.fullLow == rawLow or rec.shortLow == rawLow or rec.shortNorm == q) then
        if not allowExact then return end
        score, mKind = (rec.fullLow == rawLow) and 1.04 or 0.99, "exact"
    elseif string.sub(norm, 1, #q) == q then
        score, mKind = 0.88 - math.min(0.12, (#norm - #q) * 0.004), "prefix"
    elseif matchFullType and #rawLow >= 2 and rec.shortLow and string.sub(rec.shortLow, 1, #rawLow) == rawLow then
        score, mKind = 0.87 - math.min(0.12, (#rec.shortLow - #rawLow) * 0.004), "prefix"
    elseif string.find(" " .. norm, " " .. q, 1, true) ~= nil then
        score, mKind = 0.80 - math.min(0.10, (#norm - #q) * 0.003), "token"
    elseif matchFullType and #rawLow >= 2 and rec.shortLow and string.find(rec.shortLow, rawLow, 1, true) ~= nil then
        score, mKind = 0.79 - math.min(0.10, (#rec.shortLow - #rawLow) * 0.003), "token"
    elseif matchFullType and words and #words >= 2 and matchesAllWords(rec.searchText, words) then
        score, mKind = 0.81 - math.min(0.10, math.max(0, #norm - #q) * 0.002), "token"
    elseif dist and dist > 0 then
        score, mKind = 0.72 - dist * 0.08, "autocorrect"
    end
    if not score then return end
    pushUniqueResult(results, seenKey, makeCatalogHit(rec, score, mKind, dist))
end

local function collectCandidateBuckets(idx, q, rawLow, words, matchFullType)
    local buckets = {}
    local seenBucket = {}
    local function addBucket(b)
        if type(b) == "table" and not seenBucket[b] then
            seenBucket[b] = true
            buckets[#buckets + 1] = b
        end
    end

    if #q >= 2 then
        local p2 = string.sub(q, 1, 2)
        addBucket(idx.byP2[p2])
        addBucket(idx.byTokenP2[p2])
    end
    if matchFullType then
        if idx.byFullTypeLow[rawLow] then
            addBucket({ idx.byFullTypeLow[rawLow] })
        end
        addBucket(idx.byShortLow[rawLow])
        if #rawLow >= 2 then
            addBucket(idx.byShortP2[string.sub(rawLow, 1, 2)])
        end
        if words and #words >= 2 then
            for wi = 1, #words do
                local w = words[wi]
                if #w >= 2 then
                    local wp2 = string.sub(w, 1, 2)
                    addBucket(idx.byP2[wp2])
                    addBucket(idx.byTokenP2[wp2])
                    addBucket(idx.byShortP2[wp2])
                    addBucket(idx.byModule[w])
                end
            end
        end
    end
    return buckets
end

function ItemAC.Query(rawQuery, options)
    options = type(options) == "table" and options or {}
    local trimmed = trimString(rawQuery)
    local rawLow = string.lower(trimmed)
    local includeAllScripts = options.includeAllScripts == true
    local matchFullType = options.matchFullType == true or includeAllScripts
    local limit = math.max(1, math.min(20, math.floor(tonumber(options.limit) or ItemAC.MAX_RESULTS)))
    local includeSlots = options.includeSlots ~= false
    local allowExact = options.allowExact ~= false
    local editDist = options.editDist or ItemMatcher.EditDistance

    local modPart, itemPart = nil, nil
    if matchFullType then
        modPart, itemPart = string.match(rawLow, "^([%w_%-]+)%.(.*)$")
    end

    local q = Index.NormalizeTerm(trimmed)
    if not modPart and #q < 2 and #rawLow < 2 then return {} end

    local idx = includeAllScripts and Index.EnsureAllScripts() or Index.Ensure()
    local results, seenKey = {}, {}

    if modPart then
        local itemNorm = Index.NormalizeTerm(itemPart or "")
        scoreModulePrefixed(idx, modPart, itemPart or "", itemNorm, allowExact, editDist, results, seenKey)
    else
        local words = (matchFullType and string.find(q, " ", 1, true) ~= nil) and splitQueryWords(q) or nil
        local buckets = collectCandidateBuckets(idx, q, rawLow, words, matchFullType)
        for bi = 1, #buckets do
            local list = buckets[bi]
            for i = 1, #list do
                scoreCatalogRecord(list[i], q, rawLow, words, matchFullType, allowExact, 0, results, seenKey)
            end
        end

        -- Prefix-first fuzzy Levenshtein autocorrect: runs ONLY when exact/prefix/token
        -- catalog hits are empty, so valid words ("apple") never pull in typo noise.
        if #results == 0 and #q >= 3 and not string.find(q, " ", 1, true) and type(editDist) == "function" then
            local p1 = string.sub(q, 1, 1)
            local maxD = (#q >= 5) and 2 or 1
            for dLen = -maxD, maxD do
                local bl = idx.byTokenLen[p1 .. ":" .. tostring(#q + dLen)]
                if type(bl) == "table" then
                    for i = 1, #bl do
                        local pair = bl[i]
                        if pair.tok ~= q then
                            local d = editDist(q, pair.tok, maxD)
                            if d and d <= maxD then
                                scoreCatalogRecord(pair.rec, q, rawLow, nil, matchFullType, allowExact, d, results, seenKey)
                            end
                        end
                    end
                end
            end
        end
    end

    -- Compiled 1993 PZ commerce category & shorthand slots (ConvoEngine)
    if includeSlots and not modPart and #q >= 2 then
        local slots = Index.GetCommerceSlots()
        local byP1 = Index.EnsureSlotByP1()
        local sb = byP1[string.sub(q, 1, 1)]
        if type(sb) == "table" and slots and type(slots.BY_ALIAS) == "table" then
            for i = 1, #sb do
                local term = sb[i]
                local slot = slots.BY_ALIAS[term]
                if slot then
                    local iconFT = Index.ResolveSlotIcon(slot)
                    if term == q and allowExact then
                        pushUniqueResult(results, seenKey, {
                            label = slot.label or term, completion = term,
                            iconFullType = iconFT, category = slot.cat,
                            kind = "category", matchKind = "exact", distance = 0, score = 0.78,
                        })
                    elseif string.sub(term, 1, #q) == q and term ~= q then
                        pushUniqueResult(results, seenKey, {
                            label = term, completion = term,
                            iconFullType = iconFT, category = slot.cat,
                            kind = "category", matchKind = "prefix", distance = 0, score = 0.74,
                        })
                    elseif #q >= 3 and type(editDist) == "function" then
                        local fw = string.match(term, "^(%S+)") or term
                        local maxD = (#q >= 5 and #fw >= 5) and 2 or 1
                        if math.abs(#fw - #q) <= maxD and fw ~= q then
                            local d = editDist(q, fw, maxD)
                            if d and d <= maxD then
                                pushUniqueResult(results, seenKey, {
                                    label = term, completion = term,
                                    iconFullType = iconFT, category = slot.cat,
                                    kind = "autocorrect", matchKind = "autocorrect", distance = d, score = 0.64 - d * 0.05,
                                })
                            end
                        end
                    end
                end
            end
        end
    end

    -- Custom third-party mod item autocomplete providers
    if not modPart and #q >= 2 then
        for i = 1, #ItemAC.ProviderOrder do
            local prov = ItemAC.Providers[ItemAC.ProviderOrder[i]]
            if prov and type(prov.fn) == "function" then
                local okP, rows = pcall(prov.fn, q, options)
                if okP and type(rows) == "table" then
                    for j = 1, #rows do
                        local r = rows[j]
                        if type(r) == "table" and (r.label or r.completion) then
                            r.completion = r.completion or Index.NormalizeTerm(r.label)
                            r.iconFullType = r.iconFullType or r.fullType
                            r.score = tonumber(r.score) or 0.75
                            pushUniqueResult(results, seenKey, r)
                        end
                    end
                end
            end
        end
    end

    PC_Util.sort(results, compareMatches)
    if #results > limit then
        local trimmedOut = {}
        for i = 1, limit do trimmedOut[i] = results[i] end
        return trimmedOut
    end
    return results
end

-- Deterministic resolver from display name, typo, short script ID, or fullType
-- (case-insensitive) to a canonical Module.ItemName fullType for spawning & pickers.
function ItemAC.ResolveItemID(rawQuery, options)
    options = type(options) == "table" and options or {}
    local trimmed = trimString(rawQuery)
    if trimmed == "" then return nil, nil end

    local includeAllScripts = options.includeAllScripts ~= false
    local idx = includeAllScripts and Index.EnsureAllScripts() or Index.Ensure()

    local sm = type(getScriptManager) == "function" and getScriptManager() or nil
    if sm then
        local si = nil
        if type(sm.getItem) == "function" then
            local okG, found = pcall(sm.getItem, sm, trimmed)
            if okG and found then si = found end
        end
        if not si and type(sm.FindItem) == "function" then
            local okF, found = pcall(sm.FindItem, sm, trimmed)
            if okF and found then si = found end
        end
        if si then
            local ft = (type(si.getFullName) == "function" and tostring(si:getFullName() or "")) or trimmed
            if ft ~= "" then
                local rec = idx.byFullType[ft]
                if rec then return ft, makeCatalogHit(rec, 1.05, "exact", 0) end
                local dn = type(si.getDisplayName) == "function" and tostring(si:getDisplayName() or ft) or ft
                return ft, { fullType = ft, iconFullType = ft, label = dn, matchKind = "exact", score = 1.05 }
            end
        end
    end

    local low = string.lower(trimmed)
    local exactFT = idx.byFullTypeLow[low]
    if exactFT then
        return exactFT.fullType, makeCatalogHit(exactFT, 1.04, "exact", 0)
    end

    local shortList = idx.byShortLow[low]
    if type(shortList) == "table" and #shortList > 0 then
        local best = shortList[1]
        for i = 1, #shortList do
            if shortList[i].isModded ~= true then
                best = shortList[i]
                break
            end
        end
        return best.fullType, makeCatalogHit(best, 0.99, "exact", 0)
    end

    local hits = ItemAC.Query(trimmed, {
        includeAllScripts = includeAllScripts,
        matchFullType = true,
        includeSlots = false,
        allowExact = true,
        limit = 1,
    })
    if type(hits) == "table" and hits[1] and hits[1].fullType then
        return hits[1].fullType, hits[1]
    end
    return nil, nil
end

return ItemAC
