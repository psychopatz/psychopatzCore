-- Schema-driven, confidence-scored predictive text & autocorrect for Kahlua2.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
local Registry = Semantics.Registry
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticRegistry"
local Normalizer = Semantics.Normalizer
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticNormalizer"
local ConceptMatcher = Semantics.ConceptMatcher
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticConceptMatcher"
local Rules = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticPatternMatcher_Rules"
local Fuzzy = Semantics.FuzzyMatcher
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticFuzzyMatcher"
local Parser = Semantics.Parser
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticParser"
local Confidence = Semantics.Confidence
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticConfidence"
local IntentClassifier = Semantics.IntentClassifier
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticIntentClassifier"

local Autocomplete = Semantics.Autocomplete or {}
Semantics.Autocomplete = Autocomplete
local Internal = Autocomplete.Internal or {}
Autocomplete.Internal = Internal

Autocomplete.VERSION = 2
Autocomplete.DEFAULT_LIMIT = 4
Autocomplete.MAX_LIMIT = 6
Autocomplete.MAX_PROPOSALS = 10
Autocomplete.MAX_INVENTORY_ITEMS = 32
Autocomplete.INVENTORY_CACHE_MS = 2000
Autocomplete.Sources = Autocomplete.Sources or {}
Autocomplete.SourceOrder = Autocomplete.SourceOrder or {}

local function compareAutocompleteSources(a, b)
    local ra = Autocomplete.Sources[a]
    local rb = Autocomplete.Sources[b]
    local pa = ra and ra.priority or 50
    local pb = rb and rb.priority or 50
    if pa ~= pb then return pa > pb end
    return tostring(a) < tostring(b)
end

function Internal.Trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local trim = Internal.Trim

function Autocomplete.RegisterSource(id, fn, priority)
    if type(id) ~= "string" or id == "" or type(fn) ~= "function" then return false, "invalid_source" end
    local existed = Autocomplete.Sources[id] ~= nil
    Autocomplete.Sources[id] = { id = id, fn = fn, priority = tonumber(priority) or 50 }
    if not existed then Autocomplete.SourceOrder[#Autocomplete.SourceOrder + 1] = id end
    PC_Util.sort(Autocomplete.SourceOrder, compareAutocompleteSources)
    return true, id
end

function Autocomplete.UnregisterSource(id)
    if type(id) ~= "string" or not Autocomplete.Sources[id] then return false end
    Autocomplete.Sources[id] = nil
    for i = #Autocomplete.SourceOrder, 1, -1 do
        if Autocomplete.SourceOrder[i] == id then table.remove(Autocomplete.SourceOrder, i) end
    end
    return true
end

function Autocomplete.ListSources()
    local out = {}
    for i = 1, #Autocomplete.SourceOrder do
        out[#out + 1] = Autocomplete.SourceOrder[i]
    end
    return out
end

local ItemMatcher = require "PsychopatzCore/Inventory/PsychopatzInventoryItemMatcher"
local ItemAutocomplete = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzItemAutocomplete"
Autocomplete.ItemAutocomplete = ItemAutocomplete

local function collectLiveInventoryItems(player)
    local p = player or (type(getSpecificPlayer) == "function" and getSpecificPlayer(0) or nil)
    if not p then return {} end
    local groups = ItemMatcher.ListEligible(p, { limit = Autocomplete.MAX_INVENTORY_ITEMS })
    local out = {}
    for i = 1, #groups do
        local g = groups[i]
        out[#out + 1] = {
            label = g.displayName,
            fullType = g.fullType,
            iconFullType = g.fullType,
            category = g.category,
            qty = g.quantity,
        }
    end
    return out
end

local function extractParticipantNames(participants)
    local out = {}
    local seen = {}
    if type(participants) ~= "table" then return out end
    local function add(v)
        if type(v) ~= "string" then return end
        local cleaned = trim(v)
        local key = string.lower(cleaned)
        if cleaned == "" or #cleaned < 2 or seen[key]
            or key == "stranger" or key == "unknown"
        then
            return
        end
        seen[key] = true
        out[#out + 1] = cleaned
    end
    for i = 1, #participants do
        local p = participants[i]
        if type(p) == "table" then
            add(p.firstName or p.forename)
            add(p.nickname)
            add(p.name or p.fullName)
            if type(p.name) == "string" then
                local first = string.match(p.name, "^(%S+)")
                if first then add(first) end
            end
        end
    end
    return out
end

function Autocomplete.ResetCache()
    if Internal.ResetIndex then Internal.ResetIndex() end
    if Internal.ResetItemsCache then Internal.ResetItemsCache() end
    if ItemAutocomplete and type(ItemAutocomplete.Invalidate) == "function" then ItemAutocomplete.Invalidate() end
    ItemMatcher.ResetCache()
    return true
end

function Autocomplete.FormatChipTitle(item, rawInput)
    if type(item) ~= "table" then return "" end
    local label = tostring(item.label or "")
    if item.kind == "inventory" then return "[" .. label .. "]" end
    if item.kind == "npc_inventory" then
        local price = tonumber(item.price)
        local qty = tonumber(item.qty)
        if price and price > 0 and qty and qty > 0 then
            return string.format("%s $%d (x%d)", label, math.floor(price + 0.5), math.floor(qty))
        elseif price and price > 0 then
            return string.format("%s $%d", label, math.floor(price + 0.5))
        end
        return "[Stock: " .. label .. "]"
    end
    if item.kind == "autocorrect" then return "~" .. label end
    if item.kind == "participant" then return "@" .. label end
    if item.kind == "node" then return ">> " .. label end
    local typed = tostring(rawInput or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local typedLower = string.lower(typed)
    local labelLower = string.lower(label)
    if #typedLower >= 3 and string.sub(labelLower, 1, #typedLower) == typedLower then
        local rest = string.sub(label, #typedLower + 1):gsub("^%s+", "")
        if rest ~= "" then
            return "+ " .. rest
        end
    end
    return label
end

Autocomplete.NpcInventoryProviders = Autocomplete.NpcInventoryProviders or {}
Autocomplete.NpcInventoryProviderOrder = Autocomplete.NpcInventoryProviderOrder or {}
Autocomplete.ParticipantProviders = Autocomplete.ParticipantProviders or {}
Autocomplete.ParticipantProviderOrder = Autocomplete.ParticipantProviderOrder or {}

function Autocomplete.RegisterParticipantProvider(id, fn)
    id = tostring(id or "")
    if id == "" or type(fn) ~= "function" then return false end
    local exists = Autocomplete.ParticipantProviders[id] ~= nil
    Autocomplete.ParticipantProviders[id] = fn
    if not exists then
        Autocomplete.ParticipantProviderOrder[#Autocomplete.ParticipantProviderOrder + 1] = id
    end
    return true
end

function Autocomplete.UnregisterParticipantProvider(id)
    id = tostring(id or "")
    if id == "" or Autocomplete.ParticipantProviders[id] == nil then return false end
    Autocomplete.ParticipantProviders[id] = nil
    local nextOrder = {}
    for i = 1, #Autocomplete.ParticipantProviderOrder do
        if Autocomplete.ParticipantProviderOrder[i] ~= id then nextOrder[#nextOrder + 1] = Autocomplete.ParticipantProviderOrder[i] end
    end
    Autocomplete.ParticipantProviderOrder = nextOrder
    return true
end

function Autocomplete.CollectParticipants(ownerOrCtx)
    for i = 1, #Autocomplete.ParticipantProviderOrder do
        local fn = Autocomplete.ParticipantProviders[Autocomplete.ParticipantProviderOrder[i]]
        if type(fn) == "function" then
            local ok, rows = pcall(fn, ownerOrCtx)
            if ok and type(rows) == "table" and #rows > 0 then return rows end
        end
    end
    return nil
end

function Autocomplete.RegisterNpcInventoryProvider(id, fn)
    id = tostring(id or "")
    if id == "" or type(fn) ~= "function" then return false end
    local exists = Autocomplete.NpcInventoryProviders[id] ~= nil
    Autocomplete.NpcInventoryProviders[id] = fn
    if not exists then
        Autocomplete.NpcInventoryProviderOrder[#Autocomplete.NpcInventoryProviderOrder + 1] = id
    end
    return true
end

function Autocomplete.UnregisterNpcInventoryProvider(id)
    id = tostring(id or "")
    if id == "" or Autocomplete.NpcInventoryProviders[id] == nil then return false end
    Autocomplete.NpcInventoryProviders[id] = nil
    local nextOrder = {}
    for i = 1, #Autocomplete.NpcInventoryProviderOrder do
        if Autocomplete.NpcInventoryProviderOrder[i] ~= id then
            nextOrder[#nextOrder + 1] = Autocomplete.NpcInventoryProviderOrder[i]
        end
    end
    Autocomplete.NpcInventoryProviderOrder = nextOrder
    return true
end

local function collectNpcInventoryItems(options)
    if type(options) ~= "table" then return {} end
    if type(options.npcInventoryItems) == "table" then return options.npcInventoryItems end
    local out, seen = {}, {}
    local function pushEntry(entry)
        local rawName = type(entry) == "table" and (entry.label or entry.name or entry.displayName) or entry
        local s = trim(rawName)
        if s == "" then return end
        local ft = type(entry) == "table" and (entry.fullType or entry.iconFullType) or nil
        local key = string.lower(s) .. "|" .. tostring(ft or "")
        if not seen[key] then
            seen[key] = true
            if type(entry) == "table" then
                out[#out + 1] = {
                    label = s,
                    fullType = ft,
                    iconFullType = entry.iconFullType or ft,
                    category = entry.category,
                    qty = entry.qty,
                    unitPrice = entry.unitPrice,
                }
            else
                out[#out + 1] = { label = s }
            end
        end
    end
    for i = 1, #Autocomplete.NpcInventoryProviderOrder do
        local fn = Autocomplete.NpcInventoryProviders[Autocomplete.NpcInventoryProviderOrder[i]]
        if type(fn) == "function" then
            local ok, rows = pcall(fn, options)
            if ok and type(rows) == "table" then for j = 1, #rows do pushEntry(rows[j]) end end
        end
    end
    if #out == 0 and options.npc and type(options.npc.getInventory) == "function" then
        local okInv, inv = pcall(options.npc.getInventory, options.npc)
        if okInv and inv and type(inv.getItems) == "function" then
            local okItems, list = pcall(inv.getItems, inv)
            if okItems and list and type(list.size) == "function" then
                for i = 0, math.min(list:size(), 120) - 1 do
                    local it = list:get(i)
                    if it and type(it.getDisplayName) == "function" then
                        local okN, dn = pcall(it.getDisplayName, it)
                        local okF, ft = (type(it.getFullType) == "function") and pcall(it.getFullType, it) or false, nil
                        if okN then pushEntry({ label = dn, fullType = okF and ft or nil }) end
                    end
                end
            end
        end
    end
    return out
end

Autocomplete.CollectNpcInventoryItems = collectNpcInventoryItems

local _deps = { Registry, Normalizer, ConceptMatcher, Rules, Fuzzy, Parser, Confidence, IntentClassifier }
require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticAutocomplete_Index"
require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticAutocomplete_Suggest"

Autocomplete.RegisterSource("core.inventory", function(sc)
    if not sc.expectsItemSlot then return end
    local items = type(sc.options.inventoryItems) == "table"
        and sc.options.inventoryItems
        or collectLiveInventoryItems(sc.options.player)
    local lastWord = sc.lastWord
    local headBeforeWord = sc.headBeforeWord
    local editDist = sc.editDist
    local focus = sc.itemFocus or "either"
    local bEmpty  = focus == "player" and 0.17 or (focus == "npc" and 0.10 or 0.15)
    local bPrefix = focus == "player" and 0.21 or (focus == "npc" and 0.12 or 0.18)
    local bSub    = focus == "player" and 0.16 or (focus == "npc" and 0.10 or 0.14)
    local bFuzzy  = focus == "player" and 0.14 or (focus == "npc" and 0.08 or 0.12)
    for i = 1, #items do
        local row = items[i]
        local itemName = tostring(type(row) == "table" and (row.label or row.displayName) or row or "")
        local itemLower = string.lower(itemName)
        local meta = type(row) == "table" and {
            fullType = row.fullType, iconFullType = row.iconFullType or row.fullType,
            category = row.category, qty = row.qty, allowExact = row.fullType ~= nil,
        } or nil
        if lastWord == "" then
            sc.propose(itemName, headBeforeWord .. itemLower, "inventory", bEmpty, meta)
        elseif string.sub(itemLower, 1, #lastWord) == lastWord then
            sc.propose(itemName, headBeforeWord .. itemLower, "inventory", bPrefix, meta)
        elseif string.find(itemLower, lastWord, 1, true) then
            sc.propose(itemName, headBeforeWord .. itemLower, "inventory", bSub, meta)
        elseif #lastWord >= 3 and type(editDist) == "function" then
            local firstW = string.match(itemLower, "^(%S+)") or itemLower
            local d = editDist(lastWord, firstW, 1)
            if d and d <= 1 then
                sc.propose(itemName, headBeforeWord .. itemLower, "inventory", bFuzzy, meta)
            end
        end
    end
end, 80)

Autocomplete.RegisterSource("core.npc_inventory", function(sc)
    if not sc.expectsItemSlot then return end
    local items = collectNpcInventoryItems(sc.options)
    if #items == 0 then return end
    local lastWord = sc.lastWord
    local headBeforeWord = sc.headBeforeWord
    local editDist = sc.editDist
    local focus = sc.itemFocus or "either"
    local bEmpty  = focus == "npc" and 0.19 or (focus == "player" and 0.08 or 0.13)
    local bPrefix = focus == "npc" and 0.23 or (focus == "player" and 0.10 or 0.16)
    local bSub    = focus == "npc" and 0.18 or (focus == "player" and 0.08 or 0.12)
    local bFuzzy  = focus == "npc" and 0.15 or (focus == "player" and 0.07 or 0.10)
    for i = 1, #items do
        local row = items[i]
        local itemName = tostring(type(row) == "table" and (row.label or row.displayName) or row or "")
        local itemLower = string.lower(itemName)
        local meta = type(row) == "table" and {
            fullType = row.fullType, iconFullType = row.iconFullType or row.fullType,
            category = row.category, qty = row.qty, price = row.unitPrice, allowExact = row.fullType ~= nil,
        } or nil
        if lastWord == "" then
            sc.propose(itemName, headBeforeWord .. itemLower, "npc_inventory", bEmpty, meta)
        elseif string.sub(itemLower, 1, #lastWord) == lastWord then
            sc.propose(itemName, headBeforeWord .. itemLower, "npc_inventory", bPrefix, meta)
        elseif string.find(itemLower, lastWord, 1, true) then
            sc.propose(itemName, headBeforeWord .. itemLower, "npc_inventory", bSub, meta)
        elseif #lastWord >= 3 and type(editDist) == "function" then
            local firstW = string.match(itemLower, "^(%S+)") or itemLower
            local d = editDist(lastWord, firstW, 1)
            if d and d <= 1 then
                sc.propose(itemName, headBeforeWord .. itemLower, "npc_inventory", bFuzzy, meta)
            end
        end
    end
end, 78)

Autocomplete.RegisterSource("core.participants", function(sc)
    local lastWord = sc.lastWord
    if not (sc.expectsActorSlot or #lastWord >= 2) then return end
    if type(sc.options.groupParticipants) ~= "table" then return end
    local names = extractParticipantNames(sc.options.groupParticipants)
    local headBeforeWord = sc.headBeforeWord
    local editDist = sc.editDist
    for i = 1, #names do
        local name = names[i]
        local nl = string.lower(name)
        if lastWord == "" and sc.expectsActorSlot then
            sc.propose(name, headBeforeWord .. name .. " ", "participant", 0.12)
        elseif lastWord ~= "" and string.sub(nl, 1, #lastWord) == lastWord and nl ~= lastWord then
            sc.propose(name, headBeforeWord .. name, "participant", 0.12)
        elseif #lastWord >= 3 and type(editDist) == "function" then
            local d = editDist(lastWord, nl, 1)
            if d and d == 1 then
                sc.propose(name, headBeforeWord .. name, "participant", 0.10)
            end
        end
    end
end, 70)

require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticAutocomplete_Items"

return Autocomplete
