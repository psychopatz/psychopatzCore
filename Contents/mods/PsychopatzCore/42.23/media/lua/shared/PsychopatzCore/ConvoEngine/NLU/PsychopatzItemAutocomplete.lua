-- Reusable, icon-ready Item Autocomplete & Autocorrect Subsystem for PsychopatzCore.
-- Queries ALL MarketSense vanilla + auto-registered modded items (auto-refreshing on
-- MarketSense catalog revisions), compiled PZ 1993 category/shorthand slots, and
-- custom third-party mod providers. Every result carries `fullType` / `iconFullType`
-- for PsychopatzImageResolver icons. Indexing lives in _Index.lua.
-- Kahlua2-safe Lua 5.1 (PC_Util.sort); <= 220 LOC.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local ItemMatcher = require "PsychopatzCore/Inventory/PsychopatzInventoryItemMatcher"
local Index = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzItemAutocomplete_Index"

local NLU = PsychopatzCore.ConvoEngine.NLU
local ItemAC = NLU.ItemAutocomplete or {}
NLU.ItemAutocomplete = ItemAC

ItemAC.VERSION = 1
ItemAC.MAX_RESULTS = 8
ItemAC.Providers = ItemAC.Providers or {}
ItemAC.ProviderOrder = ItemAC.ProviderOrder or {}

ItemAC.EnsureIndex = Index.Ensure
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

function ItemAC.Query(rawQuery, options)
    options = type(options) == "table" and options or {}
    local q = Index.NormalizeTerm(rawQuery)
    if #q < 2 then return {} end

    local limit = math.max(1, math.min(12, math.floor(tonumber(options.limit) or ItemAC.MAX_RESULTS)))
    local includeSlots = options.includeSlots ~= false
    local allowExact = options.allowExact ~= false
    local editDist = options.editDist or ItemMatcher.EditDistance
    local idx = Index.Ensure()

    local results, seenKey = {}, {}
    local function push(row)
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

    local function scoreCatalogRec(rec, dist)
        local norm = rec.norm
        local score, mKind = nil, nil
        if norm == q then
            if not allowExact then return end
            score, mKind = 1.00, "exact"
        elseif string.sub(norm, 1, #q) == q then
            score, mKind = 0.88 - math.min(0.12, (#norm - #q) * 0.004), "prefix"
        elseif string.find(" " .. norm, " " .. q, 1, true) ~= nil then
            score, mKind = 0.80 - math.min(0.10, (#norm - #q) * 0.003), "token"
        elseif dist and dist > 0 then
            score, mKind = 0.72 - dist * 0.08, "autocorrect"
        end
        if not score then return end
        push({
            label = rec.label, completion = rec.norm,
            fullType = rec.fullType, iconFullType = rec.fullType,
            category = rec.category, subcategory = rec.subcategory,
            sourceModId = rec.sourceModId, sourceModName = rec.sourceModName,
            isModded = rec.isModded == true, price = rec.price,
            kind = (mKind == "autocorrect") and "autocorrect" or "item",
            matchKind = mKind, distance = dist or 0, score = score,
        })
    end

    -- 1. Prefix + multi-word token buckets (vanilla + ALL MarketSense auto-registered mod items)
    local p2 = string.sub(q, 1, 2)
    local b2 = idx.byP2[p2]
    if type(b2) == "table" then
        for i = 1, #b2 do scoreCatalogRec(b2[i], 0) end
    end
    local bt = idx.byTokenP2[p2]
    if type(bt) == "table" then
        for i = 1, #bt do scoreCatalogRec(bt[i], 0) end
    end

    -- 2. Prefix-first fuzzy Levenshtein autocorrect: runs ONLY when exact/prefix/token
    --    catalog hits are empty, so valid words ("apple") never pull in ~Socks Ankle spam.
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
                        if d and d <= maxD then scoreCatalogRec(pair.rec, d) end
                    end
                end
            end
        end
    end

    -- 3. Compiled 1993 PZ commerce category & shorthand slots (with representative PZ icon)
    if includeSlots then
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
                        push({
                            label = slot.label or term, completion = term,
                            iconFullType = iconFT, category = slot.cat,
                            kind = "category", matchKind = "exact", distance = 0, score = 0.78,
                        })
                    elseif string.sub(term, 1, #q) == q and term ~= q then
                        push({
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
                                push({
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

    -- 4. Custom third-party mod item autocomplete providers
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
                        push(r)
                    end
                end
            end
        end
    end

    PC_Util.sort(results, compareMatches)
    if #results > limit then
        local trimmed = {}
        for i = 1, limit do trimmed[i] = results[i] end
        return trimmed
    end
    return results
end

return ItemAC
