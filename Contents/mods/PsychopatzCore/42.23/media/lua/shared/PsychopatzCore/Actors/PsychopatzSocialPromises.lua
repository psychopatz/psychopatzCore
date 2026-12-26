-- Micro-Favors / Promises & Cross-NPC Alias / Bluff Contradiction Primitive.
-- Shared by PsychopatzCore, ProjectHoomans, and DynamicTrading (DT_STANDALONE + DT_EXPANDED).
--
-- Performance & Data-Footprint Contract:
--   * Compact bounded storage on existing `actor.social.extensions`:
--       - `playerClaims`: max 8 player entries (1 short claimedName string each)
--       - `activePromise`: max 1 active promise per actor per player (48h TTL)
--   * Zero OnTick polling: expiry checks run lazily on conversation open; alias
--     contradiction checks inspect at most 4 direct peers on identity claim.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next(), zero circular requires).

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.SocialPromises = PsychopatzCore.SocialPromises or {}

local Promises = PsychopatzCore.SocialPromises
if type(rawget(PsychopatzCore, "Actors")) == "table" then
    PsychopatzCore.Actors.SocialPromises = Promises
end

Promises.VERSION = 1
Promises.MAX_PLAYER_CLAIMS = 8
Promises.MAX_PROMISE_HOURS = 48
Promises.MAX_ALIAS_CHECK_PEERS = 4

local QUIRK_FAVORS = {
    smoker = { itemTag = "cigarettes", itemLabel = "a pack of cigarettes", count = 1 },
    coffee_lover = { itemTag = "coffee", itemLabel = "some coffee", count = 1 },
    bookworm = { itemTag = "book", itemLabel = "a readable book or magazine", count = 1 },
    sweet_tooth = { itemTag = "candy", itemLabel = "a candy bar or soda", count = 1 },
}

local function getSocialInquiry()
    local q = PsychopatzCore and PsychopatzCore.SocialInquiry or nil
    if type(q) == "table" then return q end
    local ok, mod = pcall(require, "PsychopatzCore/Actors/PsychopatzSocialInquiry")
    return (ok and type(mod) == "table") and mod or nil
end

local function getSocialConsequences()
    local sc = PsychopatzCore and PsychopatzCore.SocialConsequences or nil
    if type(sc) == "table" then return sc end
    local ok, mod = pcall(require, "PsychopatzCore/Actors/PsychopatzSocialConsequences")
    return (ok and type(mod) == "table") and mod or nil
end

local function getPersonality()
    local p = PsychopatzCore and PsychopatzCore.ActorPersonality or nil
    if type(p) == "table" then return p end
    return nil
end

local function trim(s)
    if type(s) ~= "string" then return "" end
    local out = string.gsub(s, "^%s+", "")
    out = string.gsub(out, "%s+$", "")
    return out
end

local function normLower(s)
    return string.lower(trim(tostring(s or "")))
end

local function ensureExtensions(actor)
    if type(actor) ~= "table" then return nil end
    actor.social = type(actor.social) == "table" and actor.social or { relationships = {} }
    actor.social.extensions = type(actor.social.extensions) == "table" and actor.social.extensions or {}
    return actor.social.extensions
end

local function normalizePlayerKey(playerKey)
    local k = trim(tostring(playerKey or "player:local"))
    if k == "" then return "player:local" end
    return k
end

-- ============================================================================
-- 1. Cross-NPC Alias & Bluff Contradiction Detection
-- ============================================================================

-- Stores the name a player claimed to this actor (1 compact string per player,
-- bounded to MAX_PLAYER_CLAIMS = 8).
function Promises.RecordPlayerClaim(actor, playerKey, claimedName, isBluff, nowHours)
    local exts = ensureExtensions(actor)
    if not exts then return false end
    local cleanName = trim(tostring(claimedName or ""))
    if cleanName == "" then return false end
    if #cleanName > 32 then cleanName = string.sub(cleanName, 1, 32) end

    local pKey = normalizePlayerKey(playerKey)
    exts.playerClaims = type(exts.playerClaims) == "table" and exts.playerClaims or {}
    local order = type(exts.playerClaimsOrder) == "table" and exts.playerClaimsOrder or {}
    exts.playerClaimsOrder = order

    if exts.playerClaims[pKey] == nil then
        while #order >= Promises.MAX_PLAYER_CLAIMS do
            local oldest = table.remove(order, 1)
            if oldest then exts.playerClaims[oldest] = nil end
        end
        order[#order + 1] = pKey
    end
    exts.playerClaims[pKey] = {
        name = cleanName,
        isBluff = isBluff == true,
        atHours = tonumber(nowHours) or 0,
    }
    return true
end

function Promises.GetPlayerClaim(actor, playerKey)
    if type(actor) ~= "table" then return nil end
    local exts = type(actor.social) == "table" and actor.social.extensions or nil
    local claims = type(exts) == "table" and exts.playerClaims or nil
    if type(claims) ~= "table" then return nil end
    local pKey = normalizePlayerKey(playerKey)
    return claims[pKey] or claims[string.gsub(pKey, "^player:", "")]
end

-- Checks at most MAX_ALIAS_CHECK_PEERS (4) direct peers to see if the player
-- previously gave a contradicting name to a teammate/family member.
function Promises.CheckAliasContradiction(speakerActor, playerKey, newClaimedName, options, env)
    options = type(options) == "table" and options or {}
    local cleanNew = trim(tostring(newClaimedName or ""))
    if type(speakerActor) ~= "table" or cleanNew == "" then return nil end
    local newLow = string.lower(cleanNew)
    local newFirst = string.match(newLow, "^(%S+)") or newLow

    -- Check speaker's own memory first ("Wait, you told me your name was Jack earlier.")
    local selfClaim = Promises.GetPlayerClaim(speakerActor, playerKey)
    if type(selfClaim) == "table" and selfClaim.name then
        local oldFirst = string.match(string.lower(selfClaim.name), "^(%S+)") or string.lower(selfClaim.name)
        if oldFirst ~= "" and oldFirst ~= newFirst then
            return {
                contradicted = true,
                source = "self",
                peerName = nil,
                previousName = selfClaim.name,
                newName = cleanNew,
                line = "Hold on - earlier you told me your name was " .. selfClaim.name .. ". Which is it?",
                choices = {
                    { id = "bluff.admit", label = "[Truth] Fair - I didn't know if I could trust you.", utterance = "Fair - I didn't know if I could trust you.", mode = "truth" },
                    { id = "bluff.double_down", label = "[Bluff] You must've misheard me.", utterance = "You must've misheard me.", mode = "bluff" },
                    { id = "bluff.intimidate", label = "[Intimidate] Doesn't matter what I told you.", utterance = "Doesn't matter what I told you.", mode = "intimidate" },
                },
            }
        end
    end

    local Inquiry = getSocialInquiry()
    if not Inquiry or type(Inquiry.ResolvePeers) ~= "function" then return nil end
    local peers = Inquiry.ResolvePeers(speakerActor, {
        roster = options.roster,
        maxPeers = Promises.MAX_ALIAS_CHECK_PEERS,
    }, env)

    for i = 1, math.min(#peers, Promises.MAX_ALIAS_CHECK_PEERS) do
        local p = peers[i]
        local peerClaim = type(p) == "table" and Promises.GetPlayerClaim(p.actor, playerKey) or nil
        if type(peerClaim) == "table" and peerClaim.name then
            local oldFirst = string.match(string.lower(peerClaim.name), "^(%S+)") or string.lower(peerClaim.name)
            if oldFirst ~= "" and oldFirst ~= newFirst then
                return {
                    contradicted = true,
                    source = "peer",
                    peerActorID = p.actorID,
                    peerName = p.name,
                    previousName = peerClaim.name,
                    newName = cleanNew,
                    line = "Hold on - " .. tostring(p.name) .. " said your name was " .. peerClaim.name .. ". Which is it?",
                    choices = {
                        { id = "bluff.admit", label = "[Truth] Fair - I didn't know if I could trust you folks yet.", utterance = "Fair - I didn't know if I could trust you folks yet.", mode = "truth" },
                        { id = "bluff.double_down", label = "[Bluff] Must've misheard me over the noise.", utterance = "Must've misheard me over the noise.", mode = "bluff" },
                        { id = "bluff.intimidate", label = "[Intimidate] Doesn't matter what I told them.", utterance = "Doesn't matter what I told them.", mode = "intimidate" },
                    },
                }
            end
        end
    end
    return nil
end

function Promises.ResolveContradiction(speakerActor, playerKey, mode, options, env)
    options = type(options) == "table" and options or {}
    local m = normLower(mode)
    local sc = getSocialConsequences()
    local persMod = getPersonality()
    local prof = persMod and persMod.Resolve(speakerActor) or nil
    local forg = (prof and prof.axes and tonumber(prof.axes.forgiveness)) or 50

    if m == "truth" then
        if options.realName then
            Promises.RecordPlayerClaim(speakerActor, playerKey, options.realName, false, options.nowHours)
        end
        local res = sc and sc.ApplyAndRipple(speakerActor, playerKey, "apology", options, env) or nil
        return {
            resolved = true,
            outcome = "forgiven",
            text = "Fair enough. Smart to stay careful out here - just shoot straight with me from now on.",
            consequence = res,
        }
    elseif m == "intimidate" then
        local res = sc and sc.ApplyAndRipple(speakerActor, playerKey, "threat", options, env) or nil
        return {
            resolved = true,
            outcome = "hostile",
            text = "Watch your mouth. Try pulling that stunt with my people again and we're done.",
            consequence = res,
        }
    else
        if forg >= 70 then
            return {
                resolved = true,
                outcome = "bluff_passed",
                text = "Alright, maybe they mixed it up. Doesn't matter - just keep things straight.",
            }
        end
        local res = sc and sc.ApplyAndRipple(speakerActor, playerKey, "lie_caught", options, env) or nil
        return {
            resolved = true,
            outcome = "bluff_caught",
            text = "Don't play me for a fool. Word travels fast around here when someone lies about their name.",
            consequence = res,
        }
    end
end

-- ============================================================================
-- 2. Micro-Favors & Promises ("Scratch My Back")
-- ============================================================================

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
    if quirk ~= "" and QUIRK_FAVORS[quirk] then
        return QUIRK_FAVORS[quirk]
    end
    if options.injured == true or (type(speakerActor) == "table" and speakerActor.injured == true) then
        return { itemTag = "bandage", itemLabel = "a clean bandage", count = 1 }
    end
    return { itemTag = "canned_food", itemLabel = "a couple cans of food", count = 2 }
end

-- Offers a bounded micro-favor (max 1 active promise per actor per player, 48h TTL).
function Promises.OfferMicroFavor(speakerActor, playerKey, goalAspect, options)
    local exts = ensureExtensions(speakerActor)
    if not exts then return nil, "actor_required" end
    options = type(options) == "table" and options or {}
    local pKey = normalizePlayerKey(playerKey)
    local nowH = tonumber(options.nowHours) or 0
    local ttl = tonumber(options.ttlHours) or Promises.MAX_PROMISE_HOURS
    local spec = pickFavorSpec(speakerActor, options)
    local goal = normLower(goalAspect or "trust")

    exts.activePromises = type(exts.activePromises) == "table" and exts.activePromises or {}
    local promise = {
        id = "prom:" .. pKey .. ":" .. tostring(math.floor(nowH)),
        playerKey = pKey,
        goalAspect = goal,
        itemTag = spec.itemTag,
        itemLabel = spec.itemLabel,
        count = spec.count,
        createdAt = nowH,
        expiresAt = nowH + ttl,
        status = "active",
    }
    -- Strictly max 1 active promise per player on this actor.
    exts.activePromises[pKey] = promise

    local line = "Tell you what - bring me " .. spec.itemLabel
        .. " and I'll make it worth your while."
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
    return true, {
        fulfilled = p,
        text = "You actually came through with " .. tostring(p.itemLabel)
            .. ". Good to meet someone who still keeps their word out here.",
        consequence = res,
    }
end

-- Lazy expiry check (0 OnTick; called on conversation open).
function Promises.CheckExpiredPromise(speakerActor, playerKey, nowHours, options, env)
    local p = Promises.GetActivePromise(speakerActor, playerKey)
    if not p then return nil end
    local nowH = tonumber(nowHours) or 0
    if nowH <= 0 or nowH <= (tonumber(p.expiresAt) or 0) then
        return nil
    end
    local exts = ensureExtensions(speakerActor)
    local pKey = normalizePlayerKey(playerKey)
    exts.activePromises[pKey] = nil
    exts.lastBrokenPromise = {
        playerKey = pKey,
        itemLabel = p.itemLabel,
        brokenAt = nowH,
    }
    local sc = getSocialConsequences()
    local res = sc and sc.ApplyAndRipple(speakerActor, pKey, "lie_caught", options, env) or nil
    return {
        expired = p,
        text = "Said you'd bring " .. tostring(p.itemLabel)
            .. " - guess your word doesn't mean much out here.",
        consequence = res,
    }
end

return Promises
