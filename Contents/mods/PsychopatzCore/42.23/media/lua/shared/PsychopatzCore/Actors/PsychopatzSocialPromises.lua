-- Micro-Favors / Promises & Cross-NPC Alias Contradiction Primitive (E7A).
-- Shared by PsychopatzCore, ProjectHoomans, and DynamicTrading.
-- Alias contradiction logic lives in PsychopatzSocialPromises_Aliases.lua (<= 235 LOC).
-- Bounded storage on existing actor.social.extensions: max 1 active promise per pair
-- (48h TTL), max 8 player claims, 0 OnTick polling. Kahlua2-safe Lua 5.1.

local Aliases = require "PsychopatzCore/Actors/PsychopatzSocialPromises_Aliases"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.SocialPromises = PsychopatzCore.SocialPromises or {}

local Promises = PsychopatzCore.SocialPromises
if type(rawget(PsychopatzCore, "Actors")) == "table" then
    PsychopatzCore.Actors.SocialPromises = Promises
end

Promises.VERSION = 3
Promises.MAX_PLAYER_CLAIMS = 8
Promises.MAX_PROMISE_HOURS = 48
Promises.MAX_SOURCING_HOURS = 72
Promises.FAVOR_DISCOUNT_BONUS = 0.08
Promises.MAX_ALIAS_CHECK_PEERS = 4

local QUIRK_FAVORS = {
    smoker = { itemTag = "cigarettes", itemLabel = "a pack of cigarettes", count = 1 },
    coffee_lover = { itemTag = "coffee", itemLabel = "some coffee", count = 1 },
    bookworm = { itemTag = "book", itemLabel = "a readable book or magazine", count = 1 },
    sweet_tooth = { itemTag = "candy", itemLabel = "a candy bar or soda", count = 1 },
}

local _inquiryMod, _conseqMod, _feelingMod, _sessionMemMod

local function getSocialInquiry()
    if _inquiryMod ~= nil then return _inquiryMod or nil end
    local q = PsychopatzCore and PsychopatzCore.SocialInquiry or nil
    local mod = type(q) == "table" and q or nil
    if not mod then local ok, l = pcall(require, "PsychopatzCore/Actors/PsychopatzSocialInquiry"); mod = (ok and type(l) == "table") and l or false end
    _inquiryMod = mod; return mod or nil
end

local function getSocialConsequences()
    if _conseqMod ~= nil then return _conseqMod or nil end
    local sc = PsychopatzCore and PsychopatzCore.SocialConsequences or nil
    local mod = type(sc) == "table" and sc or nil
    if not mod then local ok, l = pcall(require, "PsychopatzCore/Actors/PsychopatzSocialConsequences"); mod = (ok and type(l) == "table") and l or false end
    _conseqMod = mod; return mod or nil
end

local function getFeeling()
    if _feelingMod ~= nil then return _feelingMod or nil end
    local f = PsychopatzCore and PsychopatzCore.Feeling or nil
    local mod = type(f) == "table" and f or nil
    if not mod then local ok, l = pcall(require, "PsychopatzCore/Actors/PsychopatzFeeling"); mod = (ok and type(l) == "table") and l or false end
    _feelingMod = mod; return mod or nil
end

local function getSessionMemory()
    if _sessionMemMod ~= nil then return _sessionMemMod or nil end
    local ce = PsychopatzCore and PsychopatzCore.ConvoEngine or nil
    local sm = ce and (ce.SessionMemory or ce.ConvoSessionMemory) or nil
    local mod = type(sm) == "table" and sm or nil
    if not mod then local ok, l = pcall(require, "PsychopatzCore/ConvoEngine/ConvoSessionMemory"); mod = (ok and type(l) == "table") and l or false end
    _sessionMemMod = mod; return mod or nil
end

local function getPersonality()
    local p = PsychopatzCore and PsychopatzCore.ActorPersonality or nil
    return type(p) == "table" and p or nil
end

local function trim(s)
    if type(s) ~= "string" then return "" end
    return (string.gsub(string.gsub(s, "^%s+", ""), "%s+$", ""))
end

local function normLower(s) return string.lower(trim(tostring(s or ""))) end

local function ensureExtensions(actor)
    if type(actor) ~= "table" then return nil end
    actor.social = type(actor.social) == "table" and actor.social or { relationships = {} }
    actor.social.extensions = type(actor.social.extensions) == "table" and actor.social.extensions or {}
    return actor.social.extensions
end

local function normalizePlayerKey(playerKey)
    local k = trim(tostring(playerKey or "player:local"))
    return k ~= "" and k or "player:local"
end

local function actorIDOf(actor)
    if type(actor) ~= "table" then return "" end
    return tostring(actor.actorID or actor.actorId or actor.id or "")
end

local function pushPromisePADAndGist(actor, pKey, mode, itemLabel, nowHours)
    local aID = actorIDOf(actor)
    if aID == "" then return end
    local feel, sm = getFeeling(), getSessionMemory()
    if mode == "fulfilled" then
        if feel and type(feel.PushImpulse) == "function" then
            feel.PushImpulse(actor, pKey, {
                actor = actor, actorID = aID, dV = 26, dA = 8, dD = 4,
                hintFeeling = "grateful", reason = "promise:fulfilled", worldAgeHours = nowHours,
            })
        end
        if sm and type(sm.UpdateGist) == "function" then
            sm.UpdateGist(aID, pKey, {
                lastTone = "warm", playerStance = "cooperative",
                goodTurnTag = "kept_promise",
                goodTurnRef = "bringing " .. tostring(itemLabel or "what I asked for"),
                tensionDrop = 25, worldAgeHours = nowHours,
            })
        end
    elseif mode == "lie_caught" or mode == "broken" then
        if feel and type(feel.PushImpulse) == "function" then
            feel.PushImpulse(actor, pKey, {
                actor = actor, actorID = aID, dV = -26, dA = 20, dD = 8,
                hintFeeling = "suspicious", reason = "promise:" .. mode, worldAgeHours = nowHours,
            })
        end
        if sm and type(sm.UpdateGist) == "function" then
            sm.UpdateGist(aID, pKey, {
                offense = "lie_caught", severity = "moderate",
                offenseRef = (mode == "lie_caught") and "giving different names to my people" or "breaking your promise",
                worldAgeHours = nowHours,
            })
        end
    end
end

Aliases.attach(Promises, {
    trim = trim, normLower = normLower, ensureExtensions = ensureExtensions,
    normalizePlayerKey = normalizePlayerKey, getSocialInquiry = getSocialInquiry,
    getSocialConsequences = getSocialConsequences, getPersonality = getPersonality,
    pushPromisePADAndGist = pushPromisePADAndGist,
})

local function pickFavorSpec(speakerActor, options)
    options = type(options) == "table" and options or {}
    if type(options.itemTag) == "string" and options.itemTag ~= "" then
        return {
            itemTag = options.itemTag,
            itemLabel = tostring(options.itemLabel or options.itemTag),
            count = tonumber(options.count) or 1,
        }
    end
    local quirk = normLower(options.quirk or (type(speakerActor) == "table" and speakerActor.quirk) or "")
    if quirk == "" and type(speakerActor) == "table" and type(speakerActor.traits) == "table" then
        for i = 1, #speakerActor.traits do
            local tk = normLower(speakerActor.traits[i])
            if QUIRK_FAVORS[tk] then quirk = tk; break end
        end
    end
    if quirk ~= "" and QUIRK_FAVORS[quirk] then return QUIRK_FAVORS[quirk] end
    if options.injured == true or (type(speakerActor) == "table" and speakerActor.injured == true) then
        return { itemTag = "bandage", itemLabel = "a clean bandage", count = 1 }
    end
    return { itemTag = "canned_food", itemLabel = "a couple cans of food", count = 2 }
end

function Promises.OfferMicroFavor(speakerActor, playerKey, goalAspect, options)
    local exts = ensureExtensions(speakerActor)
    if not exts then return nil, "actor_required" end
    options = type(options) == "table" and options or {}
    local pKey = normalizePlayerKey(playerKey)
    if options.replace ~= true and Promises.GetActivePromise(speakerActor, pKey) ~= nil then
        return nil, "active_promise_exists"
    end
    local nowH = tonumber(options.nowHours) or 0
    local ttl = tonumber(options.ttlHours) or Promises.MAX_PROMISE_HOURS
    local spec = pickFavorSpec(speakerActor, options)
    local goal = normLower(goalAspect or "trust")

    exts.activePromises = type(exts.activePromises) == "table" and exts.activePromises or {}
    local promise = {
        id = "prom:" .. pKey .. ":" .. tostring(math.floor(nowH)),
        playerKey = pKey, goalAspect = goal,
        itemTag = spec.itemTag, itemLabel = spec.itemLabel, count = spec.count,
        createdAt = nowH, ttlHours = ttl, expiresAt = nowH + ttl, status = "active",
    }
    exts.activePromises[pKey] = promise

    local line = "Tell you what - bring me " .. spec.itemLabel .. " and I'll make it worth your while."
    if goal == "whereabouts" then
        line = "Bring me " .. spec.itemLabel .. " first, and I'll tell you where they're camped."
    elseif goal == "discount" then
        line = "Rustle up " .. spec.itemLabel .. " for me and I'll cut you a fair deal on my pack."
    end
    return promise, line
end

function Promises.GetActivePromise(speakerActor, playerKey)
    if type(speakerActor) ~= "table" then return nil end
    local exts = type(speakerActor.social) == "table" and speakerActor.social.extensions or nil
    local map = type(exts) == "table" and exts.activePromises or nil
    if type(map) ~= "table" then return nil end
    local pKey = normalizePlayerKey(playerKey)
    local p = map[pKey] or map[string.gsub(pKey, "^player:", "")]
    if type(p) == "table" and p.status == "active" then return p end
    return nil
end

function Promises.FulfillPromise(speakerActor, playerKey, options, env)
    options = type(options) == "table" and options or {}
    local p = Promises.GetActivePromise(speakerActor, playerKey)
    if not p then return false, "no_active_promise" end
    local exts = ensureExtensions(speakerActor)
    local pKey = normalizePlayerKey(playerKey)
    exts.activePromises[pKey] = nil
    exts.lastBrokenPromise = nil

    local sc = getSocialConsequences()
    local res = sc and sc.ApplyAndRipple(speakerActor, pKey, "gift_major", options, env) or nil
    if p.goalAspect == "discount" then
        local nowH = tonumber(options.nowHours) or 0
        exts.favorDiscountCredit = {
            playerKey = pKey,
            bonus = Promises.FAVOR_DISCOUNT_BONUS,
            itemLabel = tostring(p.itemLabel or "that favor"),
            grantedAt = nowH,
            expiresAt = nowH + Promises.MAX_PROMISE_HOURS,
        }
    end
    pushPromisePADAndGist(speakerActor, pKey, "fulfilled", p.itemLabel, options.nowHours)
    return true, {
        fulfilled = p,
        text = "You actually came through with " .. tostring(p.itemLabel)
            .. ". Good to meet someone who still keeps their word out here.",
        consequence = res,
    }
end

function Promises.CheckExpiredPromise(speakerActor, playerKey, nowHours, options, env)
    local p = Promises.GetActivePromise(speakerActor, playerKey)
    if not p then return nil end
    local nowH = tonumber(nowHours) or 0
    if nowH <= 0 or nowH <= (tonumber(p.expiresAt) or 0) then return nil end
    local exts = ensureExtensions(speakerActor)
    local pKey = normalizePlayerKey(playerKey)
    exts.activePromises[pKey] = nil
    exts.lastBrokenPromise = { playerKey = pKey, itemLabel = p.itemLabel, brokenAt = nowH }
    local sc = getSocialConsequences()
    local res = sc and sc.ApplyAndRipple(speakerActor, pKey, "lie_caught", options, env) or nil
    pushPromisePADAndGist(speakerActor, pKey, "broken", p.itemLabel, nowH)
    return {
        expired = p,
        text = "Said you'd bring " .. tostring(p.itemLabel)
            .. " - guess your word doesn't mean much out here.",
        consequence = res,
    }
end

function Promises.GetFavorDiscount(speakerActor, playerKey, nowHours)
    if type(speakerActor) ~= "table" then return 0, nil end
    local exts = type(speakerActor.social) == "table" and speakerActor.social.extensions or nil
    local credit = type(exts) == "table" and exts.favorDiscountCredit or nil
    if type(credit) ~= "table" then return 0, nil end
    local pKey = normalizePlayerKey(playerKey)
    local owner = tostring(credit.playerKey or "")
    if owner ~= pKey and owner ~= string.gsub(pKey, "^player:", "") then return 0, nil end
    local nowH = tonumber(nowHours) or 0
    if nowH > 0 and (tonumber(credit.expiresAt) or 0) > 0 and nowH > credit.expiresAt then
        exts.favorDiscountCredit = nil
        return 0, nil
    end
    return tonumber(credit.bonus) or Promises.FAVOR_DISCOUNT_BONUS, credit
end

function Promises.ConsumeFavorDiscount(speakerActor, playerKey, nowHours)
    local bonus, credit = Promises.GetFavorDiscount(speakerActor, playerKey, nowHours)
    if bonus <= 0 or not credit then return 0, nil end
    local exts = ensureExtensions(speakerActor)
    if exts then exts.favorDiscountCredit = nil end
    return bonus, credit
end

-- Bounded sourcing request ("keep an eye out for X") on actor.social.extensions:
-- max 1 active request per trader/actor, flat scalar payload, 72h default TTL.
function Promises.RegisterSourcingRequest(speakerActor, playerKey, spec)
    local exts = ensureExtensions(speakerActor)
    if not exts or type(spec) ~= "table" then return nil, "invalid_sourcing_request" end
    local pKey = normalizePlayerKey(playerKey)
    local nowH = tonumber(spec.nowHours) or 0
    local existing = exts.sourcingRequest
    if type(existing) == "table" and existing.status == "active" then
        local expired = nowH > 0 and (tonumber(existing.expiresAt) or 0) > 0 and nowH > existing.expiresAt
        if not expired and tostring(existing.playerKey or "") ~= pKey and spec.replace ~= true then
            return nil, "sourcing_slot_busy"
        end
    end
    local label = trim(tostring(spec.label or spec.displayName or spec.itemKey or ""))
    if label == "" then return nil, "sourcing_item_required" end
    local ttl = math.max(12, tonumber(spec.ttlHours) or Promises.MAX_SOURCING_HOURS)
    local req = {
        id = "src:" .. pKey .. ":" .. tostring(math.floor(nowH)),
        playerKey = pKey,
        itemKey = normLower(spec.itemKey or label),
        fullType = spec.fullType and tostring(spec.fullType) or nil,
        cat = spec.cat and tostring(spec.cat) or nil,
        sub = spec.sub and tostring(spec.sub) or nil,
        tag = spec.tag and tostring(spec.tag) or nil,
        label = label,
        createdAt = nowH,
        expiresAt = nowH + ttl,
        status = "active",
    }
    exts.sourcingRequest = req
    return req
end

function Promises.GetSourcingRequest(speakerActor, playerKey, nowHours)
    if type(speakerActor) ~= "table" then return nil end
    local exts = type(speakerActor.social) == "table" and speakerActor.social.extensions or nil
    local req = type(exts) == "table" and exts.sourcingRequest or nil
    if type(req) ~= "table" or req.status ~= "active" then return nil end
    local nowH = tonumber(nowHours) or 0
    if nowH > 0 and (tonumber(req.expiresAt) or 0) > 0 and nowH > req.expiresAt then
        exts.sourcingRequest = nil
        return nil
    end
    if playerKey ~= nil and tostring(playerKey) ~= "" then
        local pKey = normalizePlayerKey(playerKey)
        if tostring(req.playerKey or "") ~= pKey
            and tostring(req.playerKey or "") ~= string.gsub(pKey, "^player:", "")
        then
            return nil
        end
    end
    return req
end

function Promises.FulfillSourcingRequest(speakerActor, playerKey, options)
    options = type(options) == "table" and options or {}
    local req = Promises.GetSourcingRequest(speakerActor, playerKey, options.nowHours)
    if not req then return false, "no_active_sourcing" end
    local exts = ensureExtensions(speakerActor)
    if exts then exts.sourcingRequest = nil end
    return true, {
        fulfilled = req,
        foundFullType = options.foundFullType and tostring(options.foundFullType) or req.fullType,
        foundLabel = tostring(options.foundLabel or req.label),
        playerKey = req.playerKey,
    }
end

function Promises.CancelSourcingRequest(speakerActor, playerKey)
    local req = Promises.GetSourcingRequest(speakerActor, playerKey)
    if not req then return false end
    local exts = ensureExtensions(speakerActor)
    if exts then exts.sourcingRequest = nil end
    return true
end

function Promises.CheckExpiredSourcingRequest(speakerActor, nowHours)
    if type(speakerActor) ~= "table" then return nil end
    local exts = type(speakerActor.social) == "table" and speakerActor.social.extensions or nil
    local req = type(exts) == "table" and exts.sourcingRequest or nil
    if type(req) ~= "table" or req.status ~= "active" then return nil end
    local nowH = tonumber(nowHours) or 0
    if nowH > 0 and (tonumber(req.expiresAt) or 0) > 0 and nowH > req.expiresAt then
        exts.sourcingRequest = nil
        return req
    end
    return nil
end

return Promises
