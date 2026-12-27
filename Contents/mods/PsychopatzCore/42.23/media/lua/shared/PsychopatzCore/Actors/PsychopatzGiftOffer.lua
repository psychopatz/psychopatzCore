-- Unified spoken gift offer classifier & compound ("Apology + Gift") parser
-- owned by PsychopatzCore. Shared by ProjectHoomans and DynamicTrading.
-- Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
local existingActors = rawget(PsychopatzCore, "Actors")
local GiftOffer = rawget(PsychopatzCore, "GiftOffer") or {}
PsychopatzCore.GiftOffer = GiftOffer
if type(existingActors) == "table" then
    existingActors.GiftOffer = GiftOffer
end

GiftOffer.VERSION = 1

local GENERIC_GIFT_TERMS = {
    gift = true,
    ["a gift"] = true,
    present = true,
    ["a present"] = true,
    something = true,
    stuff = true,
    item = true,
    items = true,
    ["an item"] = true,
    ["peace offering"] = true,
    ["a peace offering"] = true,
    offering = true,
    ["an offering"] = true,
    ["some stuff"] = true,
    ["some things"] = true,
    ["a few things"] = true,
    supplies = true,
}

local function trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function cleanObjectText(raw)
    local t = trim(raw)
    if t == "" then return "" end
    -- Strip trailing "as a peace offering" / "for you"
    t = t:gsub("%s+[Aa][Ss]%s+[Aa]%s+[Pp][Ee][Aa][Cc][Ee]%s+[Oo][Ff][Ff][Ee][Rr][Ii][Nn][Gg]%s*$", "")
    t = t:gsub("%s+[Ff][Oo][Rr]%s+[Yy][Oo][Uu]%s*$", "")
    -- Strip leading articles/determiners
    t = t:gsub("^[Aa][Nn]?%s+", "")
    t = t:gsub("^[Ss][Oo][Mm][Ee]%s+", "")
    t = t:gsub("^[Tt][Hh][Ii][Ss]%s+", "")
    t = t:gsub("^[Tt][Hh][Ee][Ss][Ee]%s+", "")
    t = t:gsub("^[Mm][Yy]%s+", "")
    return trim(t)
end

local function extractObjectQuery(ir)
    if type(ir) ~= "table" then return "" end
    local obj = ir.object
    if type(obj) == "table" then
        return tostring(obj.text or obj.value or "")
    elseif type(obj) == "string" then
        return obj
    end
    local slots = type(ir.slots) == "table" and ir.slots or nil
    if slots then
        local s = slots.item or slots.giftItem or slots.object
        if type(s) == "table" then return tostring(s.value or s.text or "") end
        if type(s) == "string" then return s end
    end
    return ""
end

local function extractQuantity(ir)
    if type(ir) ~= "table" then return 1 end
    local obj = type(ir.object) == "table" and ir.object or nil
    local raw = (obj and obj.quantity)
        or (type(ir.extensions) == "table" and ir.extensions.quantity)
        or 1
    local n = tonumber(raw)
    if n and n >= 1 then return math.floor(n) end
    return 1
end

function GiftOffer.IsGiftIR(ir)
    if type(ir) ~= "table" then return false end
    local ext = type(ir.extensions) == "table" and ir.extensions.giftOffer or nil
    if type(ext) == "table" then return true end
    local intent = string.upper(tostring(ir.intent or ir.speechAct or ""))
    local action = string.upper(tostring(ir.action or ""))
    if intent == "OFFER" and action == "GIFT" then return true end
    if intent == "GIFT" then return true end
    return false
end

-- Classifies a parsed semantic IR into:
--   { kind = "explicit", query, quantity, isPeaceOffering, apologyTopic }
--   { kind = "selection", isPeaceOffering, apologyTopic }
--   nil (not a gift offer)
function GiftOffer.Classify(ir)
    if not GiftOffer.IsGiftIR(ir) then return nil end
    local ext = type(ir.extensions) == "table" and ir.extensions or {}
    local gExt = type(ext.giftOffer) == "table" and ext.giftOffer or {}
    local rawObj = extractObjectQuery(ir)
    local lowerRaw = string.lower(trim(rawObj))
    local isPeace = gExt.isPeaceOffering == true
        or string.find(lowerRaw, "peace offering", 1, true) ~= nil
    local cleaned = cleanObjectText(rawObj)
    local cleanedLower = string.lower(cleaned)
    local apologyTopic = gExt.apologyTopic or ext.apologyTopic

    if gExt.mode == "selection" or cleanedLower == "" or GENERIC_GIFT_TERMS[cleanedLower] or GENERIC_GIFT_TERMS[lowerRaw] then
        return {
            kind = "selection",
            query = nil,
            quantity = extractQuantity(ir),
            isPeaceOffering = isPeace,
            apologyTopic = apologyTopic,
        }
    end

    return {
        kind = "explicit",
        query = cleaned,
        rawQuery = rawObj,
        quantity = extractQuantity(ir),
        isPeaceOffering = isPeace,
        apologyTopic = apologyTopic,
    }
end

-- Parses potentially compound utterances such as:
--   "sorry I snapped at you, take this cranberry juice"
-- using PsychopatzSemanticClauseSplitter so apologyTopic + isPeaceOffering
-- flow cleanly into the gift request.
function GiftOffer.ParseCompound(rawText, parser, options)
    local raw = trim(rawText)
    if raw == "" then return nil end
    local nlu = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU or nil
    local splitter = (nlu and nlu.ClauseSplitter) or nil
    if not splitter then
        local ok, mod = pcall(require, "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticClauseSplitter")
        if ok and type(mod) == "table" then splitter = mod end
    end
    local parserMod = parser or (nlu and nlu.Parser) or nil
    if not splitter or not parserMod or type(splitter.ParseScript) ~= "function" then
        return nil
    end

    local script = splitter.ParseScript(raw, parserMod, options)
    if type(script) ~= "table" or type(script.steps) ~= "table" or #script.steps < 2 then
        return nil
    end

    local apologyIR = nil
    local giftIR = nil
    local apologyText = nil
    for i = 1, #script.steps do
        local step = script.steps[i]
        local act = string.upper(tostring(step.speechAct or step.intent or ""))
        if act == "APOLOGIZE" and not apologyIR then
            apologyIR = step
            apologyText = step.rawText or raw
        elseif GiftOffer.IsGiftIR(step) and not giftIR then
            giftIR = step
        end
    end

    if not (apologyIR and giftIR) then return nil end

    local apTopic = (type(apologyIR.extensions) == "table" and apologyIR.extensions.apologyTopic)
        or (type(apologyIR.slots) == "table" and apologyIR.slots.apologyTopic and apologyIR.slots.apologyTopic.value)
        or nil
    if not apTopic then
        local SocialApology = PsychopatzCore and PsychopatzCore.SocialApology or nil
        if SocialApology and type(SocialApology.ExtractTopicFromText) == "function" then
            apTopic = SocialApology.ExtractTopicFromText(apologyText or raw)
        end
    end

    local classification = GiftOffer.Classify(giftIR)
    if not classification then return nil end
    classification.isPeaceOffering = true
    classification.apologyTopic = apTopic or "general"

    return {
        isCompound = true,
        isPeaceOffering = true,
        apologyTopic = classification.apologyTopic,
        apologyIR = apologyIR,
        giftIR = giftIR,
        classification = classification,
    }
end

return GiftOffer
