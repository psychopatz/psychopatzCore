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
    if type(id) ~= "string" or id == "" or type(fn) ~= "function" then
        return false, "invalid_source"
    end
    local rec = {
        id = id,
        fn = fn,
        priority = tonumber(priority) or 50,
    }
    local existed = Autocomplete.Sources[id] ~= nil
    Autocomplete.Sources[id] = rec
    if not existed then
        Autocomplete.SourceOrder[#Autocomplete.SourceOrder + 1] = id
    end
    PC_Util.sort(Autocomplete.SourceOrder, compareAutocompleteSources)
    return true, id
end

function Autocomplete.UnregisterSource(id)
    if type(id) ~= "string" or not Autocomplete.Sources[id] then return false end
    Autocomplete.Sources[id] = nil
    for i = #Autocomplete.SourceOrder, 1, -1 do
        if Autocomplete.SourceOrder[i] == id then
            table.remove(Autocomplete.SourceOrder, i)
        end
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

local inventoryCache = {
    at = -99999,
    items = {},
}

local function nowMs()
    if type(getTimeInMillis) == "function" then return tonumber(getTimeInMillis()) or 0 end
    if type(getTimestampMs) == "function" then return tonumber(getTimestampMs()) or 0 end
    return 0
end

local function collectLiveInventoryItems(player)
    local now = nowMs()
    if now > 0 and (now - inventoryCache.at) < Autocomplete.INVENTORY_CACHE_MS
        and #inventoryCache.items > 0
    then
        return inventoryCache.items
    end
    local p = player or (type(getSpecificPlayer) == "function" and getSpecificPlayer(0) or nil)
    if not p or type(p.getInventory) ~= "function" then return {} end
    local okInv, inv = pcall(p.getInventory, p)
    if not okInv or not inv or type(inv.getItems) ~= "function" then return {} end
    local okItems, list = pcall(inv.getItems, inv)
    if not okItems or not list or type(list.size) ~= "function" then return {} end
    local out = {}
    local seen = {}
    local size = math.min(tonumber(list:size()) or 0, 200)
    for i = 0, size - 1 do
        local item = list:get(i)
        if item then
            local name = (type(item.getDisplayName) == "function" and item:getDisplayName())
                or (type(item.getName) == "function" and item:getName())
                or nil
            if type(name) == "string" then
                name = trim(name)
                local key = string.lower(name)
                if name ~= "" and not seen[key] then
                    seen[key] = true
                    out[#out + 1] = name
                    if #out >= Autocomplete.MAX_INVENTORY_ITEMS then break end
                end
            end
        end
    end
    PC_Util.sort(out)
    inventoryCache.at = now
    inventoryCache.items = out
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
    inventoryCache.at = -99999
    inventoryCache.items = {}
    return true
end

function Autocomplete.FormatChipTitle(item, rawInput)
    if type(item) ~= "table" then return "" end
    local label = tostring(item.label or "")
    if item.kind == "inventory" then return "[" .. label .. "]" end
    if item.kind == "autocorrect" then return "~" .. label end
    if item.kind == "participant" then return "@" .. label end
    if item.kind == "node" then return "» " .. label end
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
    for i = 1, #items do
        local itemName = tostring(items[i] or "")
        local itemLower = string.lower(itemName)
        if lastWord == "" then
            sc.propose(itemName, headBeforeWord .. itemLower, "inventory", 0.15)
        elseif string.sub(itemLower, 1, #lastWord) == lastWord then
            sc.propose(itemName, headBeforeWord .. itemLower, "inventory", 0.18)
        elseif string.find(itemLower, lastWord, 1, true) then
            sc.propose(itemName, headBeforeWord .. itemLower, "inventory", 0.14)
        elseif #lastWord >= 3 and type(editDist) == "function" then
            local firstW = string.match(itemLower, "^(%S+)") or itemLower
            local d = editDist(lastWord, firstW, 1)
            if d and d <= 1 then
                sc.propose(itemName, headBeforeWord .. itemLower, "inventory", 0.12)
            end
        end
    end
end, 80)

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
