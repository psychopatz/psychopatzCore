-- Unified spoken gift offer classifier, compound ("Apology + Gift") parser,
-- and deterministic voice-conditioned outcome evaluator owned by PsychopatzCore.
-- Shared by ProjectHoomans, DynamicTrading, and convo_sandbox.
-- Kahlua2-safe Lua 5.1; <= 335 LOC.

local Quantity = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticQuantity"
local ItemMatcher = require "PsychopatzCore/Inventory/PsychopatzInventoryItemMatcher"
local Channel = require "PsychopatzCore/Conversation/PsychopatzConversationChannel"
local MicroPlanner = require "PsychopatzCore/ConvoEngine/MicroPlanner"

PsychopatzCore = PsychopatzCore or {}
local existingActors = rawget(PsychopatzCore, "Actors")
local GiftOffer = rawget(PsychopatzCore, "GiftOffer") or {}
PsychopatzCore.GiftOffer = GiftOffer
if type(existingActors) == "table" then existingActors.GiftOffer = GiftOffer end

GiftOffer.VERSION = 3

local GENERIC_GIFT_TERMS = {
    gift = true, ["a gift"] = true, present = true, ["a present"] = true,
    something = true, stuff = true, item = true, items = true, ["an item"] = true,
    ["peace offering"] = true, ["a peace offering"] = true, offering = true,
    ["an offering"] = true, ["some stuff"] = true, ["some things"] = true,
    ["a few things"] = true, supplies = true,
}

local function trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function cleanObjectText(raw)
    local t = trim(raw)
    if t == "" then return "" end
    t = t:gsub("%s+[Aa][Ss]%s+[Aa]%s+[Pp][Ee][Aa][Cc][Ee]%s+[Oo][Ff][Ff][Ee][Rr][Ii][Nn][Gg]%s*$", "")
    t = t:gsub("%s+[Ee][Ss][Pp][Ee][Cc][Ii][Aa][Ll][Ll][Yy]%s+[Ff][Oo][Rr]%s+[Yy][Oo][Uu]%s*$", "")
    t = t:gsub("%s+[Jj][Uu][Ss][Tt]%s+[Ff][Oo][Rr]%s+[Yy][Oo][Uu]%s*$", "")
    t = t:gsub("%s+[Ff][Oo][Rr]%s+[Yy][Oo][Uu]%s*$", "")
    t = t:gsub("%s+[Ee][Ss][Pp][Ee][Cc][Ii][Aa][Ll][Ll][Yy]%s*$", "")
    return trim(t)
end

local function extractObjectQuery(ir)
    if type(ir) ~= "table" then return "" end
    local obj = ir.object
    if type(obj) == "table" then return tostring(obj.rawText or obj.text or obj.value or "")
    elseif type(obj) == "string" then return obj end
    local slots = type(ir.slots) == "table" and ir.slots or nil
    if slots then
        local s = slots.item or slots.giftItem or slots.object
        if type(s) == "table" then return tostring(s.value or s.text or "") end
        if type(s) == "string" then return s end
    end
    return ""
end

local function resolveApologyTopic(rawText)
    local SocialApology = PsychopatzCore and PsychopatzCore.SocialApology or nil
    if SocialApology and type(SocialApology.ExtractTopicFromText) == "function" then
        return SocialApology.ExtractTopicFromText(rawText)
    end
    return "general"
end

-- Voice-conditioned compositional gift reply backed by EpistemicReference + MicroPlanner + SurfaceLexicon.
local function composeGiftReply(kind, cls, match, ctx, saltTag)
    ctx = type(ctx) == "table" and ctx or {}
    local itemLabel = tostring((match and match.displayName) or (cls and cls.query) or "that")
    local tokens = {}
    if type(ctx.tokens) == "table" then
        for k, v in pairs(ctx.tokens) do tokens[k] = v end
    end
    tokens["slot.item"] = itemLabel
    tokens["slot.echo_target"] = itemLabel
    tokens["slot.qty"] = tostring((match and match.transferQuantity) or (cls and cls.quantity) or 1)

    local body, opKey, clKey, skipOp, skipCl = "", "opener.gift", "closer.pad", false, false
    if kind == "radio_blocked" then
        body = "Can't hand {slot.echo_target} through a radio, {listener.vocative} - hold onto it until we meet in person."
        opKey, clKey, skipCl = "opener.pad", "closer.trade", true
    elseif kind == "selection" then
        body = (cls and cls.isPeaceOffering)
            and "Show me what you're offering, {listener.vocative}."
            or "What have you got in your pack, {listener.vocative}?"
        opKey, skipCl = "opener.pad", true
    elseif kind == "empty" then
        body = "Doesn't look like you've got any {slot.echo_target} on you, {listener.vocative}."
        opKey, skipCl = "opener.pad", true
    elseif kind == "ambiguous" then
        body = "Which one did you mean, {listener.vocative}? Pick it from your pack."
        opKey, skipOp, skipCl = "opener.pad", true, true
    elseif kind == "backfire" then
        local kw = (match and match.isPoison and "poisoned")
            or (match and match.isTainted and "tainted") or "rotten"
        tokens["slot.spoil_kind"] = kw
        body = "That {slot.echo_target} is {slot.spoil_kind} - keep it away from me, {listener.vocative}."
        opKey, clKey = "opener.pad", "closer.pad"
    elseif kind == "partial" then
        body = "Only {slot.qty} on you, {listener.vocative}, so I'll take what you can spare."
        opKey, clKey = "opener.gift", "closer.pad"
    else
        body = (cls and cls.isPeaceOffering)
            and "I hear your apology, {listener.vocative} - thanks for the {slot.echo_target}."
            or "Thanks for the {slot.echo_target}, {listener.vocative}."
        opKey, clKey = "opener.gift", "closer.pad"
    end

    local assembled = MicroPlanner and type(MicroPlanner.AssembleReply) == "function"
        and MicroPlanner.AssembleReply({
            body = body, openerKey = opKey, closerKey = clKey,
            skipOpener = skipOp, skipCloser = skipCl,
            echoTarget = itemLabel, tag = "gift:" .. tostring(kind),
        }, ctx, tokens, { salt = tostring(ctx.actorID or "npc") .. ":gift:" .. tostring(saltTag or kind) }) or nil
    if assembled and type(assembled.text) == "string" and assembled.text ~= "" then
        return assembled.text
    end
    return "Thanks for the " .. itemLabel .. "."
end

function GiftOffer.IsGiftIR(ir)
    if type(ir) ~= "table" then return false end
    local ext = type(ir.extensions) == "table" and ir.extensions.giftOffer or nil
    if type(ext) == "table" then return true end
    local intent = string.upper(tostring(ir.intent or ir.speechAct or ""))
    local action = string.upper(tostring(ir.action or ""))
    return (intent == "OFFER" and action == "GIFT") or intent == "GIFT"
end

function GiftOffer.Classify(ir)
    if not GiftOffer.IsGiftIR(ir) then return nil end
    local ext = type(ir.extensions) == "table" and ir.extensions or {}
    local gExt = type(ext.giftOffer) == "table" and ext.giftOffer or {}
    local rawObj = extractObjectQuery(ir)
    local lowerRaw = string.lower(trim(rawObj))
    local socialLead = type(ir.socialLead) == "table" and ir.socialLead or nil
    local hasApologyLead = socialLead ~= nil and string.upper(tostring(socialLead.act or "")) == "APOLOGIZE"
    local isPeace = gExt.isPeaceOffering == true or hasApologyLead
        or string.find(lowerRaw, "peace offering", 1, true) ~= nil
    local apologyTopic = gExt.apologyTopic or ext.apologyTopic
        or (hasApologyLead and resolveApologyTopic(socialLead.raw or ir.rawText) or nil)

    local cleaned = cleanObjectText(rawObj)
    local parsedQty = Quantity.Parse(cleaned)
    local objTbl = type(ir.object) == "table" and ir.object or nil
    local explicitQty = tonumber(objTbl and objTbl.quantity) or tonumber(ext.quantity)
    local qty = parsedQty.numeric or (explicitQty and explicitQty >= 1 and math.floor(explicitQty)) or 1
    local itemQuery = (parsedQty.singular ~= "" and parsedQty.singular)
        or (parsedQty.item ~= "" and parsedQty.item)
        or cleaned
    local itemLower = string.lower(trim(itemQuery))

    if gExt.mode == "selection" or itemLower == ""
        or GENERIC_GIFT_TERMS[itemLower] or GENERIC_GIFT_TERMS[lowerRaw]
    then
        return {
            kind = "selection", query = nil, quantity = qty,
            isPeaceOffering = isPeace, apologyTopic = apologyTopic,
        }
    end

    return {
        kind = "explicit", query = itemQuery, rawQuery = parsedQty.item ~= "" and parsedQty.item or cleaned,
        quantity = qty, unit = parsedQty.unit or gExt.unit or (objTbl and objTbl.unit),
        isPeaceOffering = isPeace, apologyTopic = apologyTopic,
    }
end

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
    if not splitter or not parserMod or type(splitter.ParseScript) ~= "function" then return nil end

    local script = splitter.ParseScript(raw, parserMod, options)
    if type(script) ~= "table" or type(script.steps) ~= "table" or #script.steps < 2 then return nil end
    local apologyIR, giftIR, apologyText = nil, nil, nil
    for i = 1, #script.steps do
        local step = script.steps[i]
        local act = string.upper(tostring(step.speechAct or step.intent or ""))
        if act == "APOLOGIZE" and not apologyIR then
            apologyIR, apologyText = step, step.rawText or raw
        elseif GiftOffer.IsGiftIR(step) and not giftIR then
            giftIR = step
        end
    end
    if not (apologyIR and giftIR) then return nil end

    local apTopic = (type(apologyIR.extensions) == "table" and apologyIR.extensions.apologyTopic)
        or (type(apologyIR.slots) == "table" and apologyIR.slots.apologyTopic and apologyIR.slots.apologyTopic.value)
        or resolveApologyTopic(apologyText or raw)
    local classification = GiftOffer.Classify(giftIR)
    if not classification then return nil end
    classification.isPeaceOffering = true
    classification.apologyTopic = apTopic or "general"

    return {
        isCompound = true, isPeaceOffering = true, apologyTopic = classification.apologyTopic,
        apologyIR = apologyIR, giftIR = giftIR, classification = classification,
    }
end

local function applyDisgustBackfire(ctx)
    if type(ctx) ~= "table" then return end
    ctx.feeling = "disgust"
    ctx.feelingFamily = "aversive"
    local pad = type(ctx.pad) == "table" and ctx.pad or nil
    if pad then
        pad.v = math.max(-100, (tonumber(pad.v) or 0) - 24)
        pad.a = math.min(100, (tonumber(pad.a) or 0) + 12)
        pad.d = math.min(100, (tonumber(pad.d) or 0) + 8)
    end
    local feelingMod = PsychopatzCore and PsychopatzCore.Feeling or nil
    if feelingMod and type(feelingMod.PushImpulse) == "function" and type(ctx.actor) == "table" then
        pcall(feelingMod.PushImpulse, ctx.actor, ctx.targetKey or "player:local", {
            dV = -24, dA = 12, dD = 8,
            hintFeeling = "disgust",
            reason = "rotten_gift_backfire",
            worldAgeHours = ctx.worldAgeHours,
        })
    end
end

local function notifyPromisesAndApology(classification, match, ctx)
    if type(ctx) ~= "table" then return nil, nil end
    local apResult, promiseResult = nil, nil
    if classification.isPeaceOffering then
        local apMod = PsychopatzCore and PsychopatzCore.SocialApology or nil
        if apMod and type(apMod.Evaluate) == "function" and type(ctx.actor) == "table" then
            local ok, res = pcall(apMod.Evaluate, ctx.actor, ctx.relationship, nil, {
                rawText = ctx.rawText, targetKey = ctx.targetKey or "player:local",
                withGift = true, peaceOffering = true, topic = classification.apologyTopic,
            })
            if ok and type(res) == "table" then apResult = res end
        end
    end
    local promMod = PsychopatzCore and PsychopatzCore.SocialPromises or nil
    if promMod and type(promMod.FulfillByKind) == "function" then
        local ok, res = pcall(promMod.FulfillByKind, ctx.actor, ctx.targetKey or "player:local", "gift", {
            query = classification.query, fullType = match.fullType, quantity = match.transferQuantity,
        })
        if ok and res ~= nil then promiseResult = res end
    end
    return apResult, promiseResult
end

function GiftOffer.EvaluateTurn(rawText, ir, player, channelOrMode, ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local raw = tostring(rawText or (type(ir) == "table" and ir.rawText) or "")
    local compound = (raw ~= "" and string.find(raw, ",", 1, true) ~= nil)
        and GiftOffer.ParseCompound(raw, ctx.parser, ctx) or nil
    local cls = (compound and compound.classification) or GiftOffer.Classify(ir)
    if not cls then return nil end

    local channel = Channel.Resolve(channelOrMode or ctx.channel or ctx.channelMedium or ctx.mode or "in_person")
    if not Channel.HasCapability(channel, "physicalGift") then
        return {
            handled = true, status = "radio_blocked", branch = "GIFT_RADIO_BLOCKED",
            classification = cls, acceptedQty = 0, requestedQty = cls.quantity,
            reply = Channel.WrapDelivery(
                composeGiftReply("radio_blocked", cls, nil, ctx, raw),
                channel, tostring(ctx.actorID or "npc")),
        }
    end
    if cls.kind == "selection" then
        return {
            handled = true, status = "selection", branch = "GIFT_PICKER",
            classification = cls, requestedQty = cls.quantity,
            isPeaceOffering = cls.isPeaceOffering == true, apologyTopic = cls.apologyTopic,
            reply = composeGiftReply("selection", cls, nil, ctx, raw),
        }
    end

    local match = player and ItemMatcher.Match(player, cls.query, {
        requestedQty = cls.quantity, isPeaceOffering = cls.isPeaceOffering, apologyTopic = cls.apologyTopic,
        bypassCache = ctx.bypassCache == true,
    }) or { status = "not_found", stockStatus = "empty", requestedQty = cls.quantity, availableQuantity = 0, candidates = {} }

    if match.status == "not_found" then
        return {
            handled = true, status = "empty", branch = "GIFT_NOT_FOUND",
            classification = cls, match = match, requestedQty = cls.quantity, acceptedQty = 0,
            reply = composeGiftReply("empty", cls, match, ctx, raw),
        }
    end
    if match.status == "ambiguous" then
        return {
            handled = true, status = "ambiguous", branch = "GIFT_AMBIGUOUS",
            classification = cls, match = match, chips = match.chips,
            requestedQty = cls.quantity, isPeaceOffering = cls.isPeaceOffering == true, apologyTopic = cls.apologyTopic,
            reply = composeGiftReply("ambiguous", cls, match, ctx, raw),
        }
    end
    if match.isBackfire then
        applyDisgustBackfire(ctx)
        return {
            handled = true, status = "backfire", branch = "GIFT_ROTTEN_BACKFIRE",
            classification = cls, match = match, feeling = "disgust", feelingFamily = "aversive",
            isRotten = match.isRotten == true, isTainted = match.isTainted == true, isPoison = match.isPoison == true,
            requestedQty = cls.quantity, acceptedQty = 0,
            reply = composeGiftReply("backfire", cls, match, ctx, raw),
        }
    end

    local apRes, promRes = notifyPromisesAndApology(cls, match, ctx)
    if match.stockStatus == "partial" then
        return {
            handled = true, status = "partial", branch = "GIFT_PARTIAL_ACCEPTED",
            classification = cls, match = match,
            requestedQty = cls.quantity, acceptedQty = match.transferQuantity, shortfall = match.shortfall,
            itemIDs = match.transferItemIDs, fullType = match.fullType, displayName = match.displayName,
            isPeaceOffering = cls.isPeaceOffering == true, apologyTopic = cls.apologyTopic,
            apologyEvaluation = apRes, promiseFulfilled = promRes,
            reply = composeGiftReply("partial", cls, match, ctx, raw),
        }
    end
    return {
        handled = true, status = "exact", branch = "GIFT_ACCEPTED",
        classification = cls, match = match,
        requestedQty = cls.quantity, acceptedQty = match.transferQuantity, shortfall = 0,
        itemIDs = match.transferItemIDs, fullType = match.fullType, displayName = match.displayName,
        isPeaceOffering = cls.isPeaceOffering == true, apologyTopic = cls.apologyTopic,
        apologyEvaluation = apRes, promiseFulfilled = promRes,
        reply = composeGiftReply("exact", cls, match, ctx, raw),
    }
end

return GiftOffer
