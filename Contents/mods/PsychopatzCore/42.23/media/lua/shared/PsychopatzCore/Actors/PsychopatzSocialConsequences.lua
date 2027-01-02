-- Personality-Modulated Social Consequences & Bounded Word-of-Mouth Reputation Ripple.
-- Shared by PsychopatzCore, ProjectHoomans, and DynamicTrading (DT_STANDALONE + DT_EXPANDED).
-- Ripple & rumor helpers live in PsychopatzSocialConsequences_Ripple.lua (<= 235 LOC).
-- Memoized optional requires (negative-caching false); Kahlua2-safe Lua 5.1.

local Ripple = require "PsychopatzCore/Actors/PsychopatzSocialConsequences_Ripple"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.SocialConsequences = PsychopatzCore.SocialConsequences or {}

local Consequences = PsychopatzCore.SocialConsequences
if type(rawget(PsychopatzCore, "Actors")) == "table" then
    PsychopatzCore.Actors.SocialConsequences = Consequences
end

Consequences.VERSION = 1
Consequences.IRRITATED = -8
Consequences.CUTOFF = -20
Consequences.ENEMY = -35
Consequences.THRESHOLDS = {
    IRRITATED = Consequences.IRRITATED,
    CUTOFF = Consequences.CUTOFF,
    ENEMY = Consequences.ENEMY,
}
Consequences.RIPPLE_MIN_ABS_APPROVAL = 8
Consequences.MAX_RIPPLE_PEERS = 4
Consequences.MAX_RUMORS_PER_ACTOR = 3
Consequences.MAX_RIPPLE_DELTA = 12
Consequences.DEFAULT_PEER_RIPPLE_SCALE = 0.35

Consequences.EVENTS = {
    compliment = { approval = 3, respect = 1, familiarity = 1, ripple = false },
    thank = { approval = 2, respect = 1, familiarity = 1, ripple = false },
    apology = { approval = 4, respect = 2, familiarity = 1, ripple = false },
    insult = { approval = -4, respect = -3, familiarity = 1, ripple = false },
    threat = { approval = -10, respect = -8, familiarity = 1, ripple = true },
    assault = { approval = -24, respect = -18, familiarity = 2, ripple = true },
    saved = { approval = 18, respect = 14, familiarity = 5, ripple = true },
    medical_aid = { approval = 12, respect = 8, familiarity = 4, ripple = true },
    gift = { approval = 6, respect = 2, familiarity = 2, ripple = false },
    gift_major = { approval = 12, respect = 5, familiarity = 3, ripple = true },
    fair_trade = { approval = 3, respect = 2, familiarity = 2, ripple = false },
    generous_trade = { approval = 10, respect = 5, familiarity = 3, ripple = true },
    ripoff = { approval = -12, respect = -10, familiarity = 1, ripple = true },
    vouch = { approval = 6, respect = 4, familiarity = 6, ripple = false },
    lie_caught = { approval = -10, respect = -12, familiarity = 1, ripple = true },
    forced_out = { approval = -8, respect = -5, familiarity = 1, ripple = false },
    forced_out_weather = { approval = -14, respect = -8, familiarity = 1, ripple = true },
}

local _personalityMod, _socialBondsMod, _socialInquiryMod, _socialMod

local function getPersonality()
    if _personalityMod ~= nil then return _personalityMod or nil end
    local p = PsychopatzCore and PsychopatzCore.ActorPersonality or nil
    local mod = (type(p) == "table" and type(p.Resolve) == "function") and p or nil
    if not mod then
        local ok, loaded = pcall(require, "PsychopatzCore/Actors/PsychopatzActorPersonality")
        mod = (ok and type(loaded) == "table") and loaded or false
    end
    _personalityMod = mod
    return mod or nil
end

local function getSocialBonds()
    if _socialBondsMod ~= nil then return _socialBondsMod or nil end
    local b = (PsychopatzCore and (PsychopatzCore.SocialBonds or (PsychopatzCore.Actors and PsychopatzCore.Actors.SocialBonds))) or nil
    local mod = type(b) == "table" and b or nil
    if not mod then
        local ok, loaded = pcall(require, "PsychopatzCore/Actors/PsychopatzSocialBonds")
        mod = (ok and type(loaded) == "table") and loaded or false
    end
    _socialBondsMod = mod
    return mod or nil
end

local function getSocialInquiry()
    if _socialInquiryMod ~= nil then return _socialInquiryMod or nil end
    local q = PsychopatzCore and PsychopatzCore.SocialInquiry or nil
    local mod = type(q) == "table" and q or nil
    if not mod then
        local ok, loaded = pcall(require, "PsychopatzCore/Actors/PsychopatzSocialInquiry")
        mod = (ok and type(loaded) == "table") and loaded or false
    end
    _socialInquiryMod = mod
    return mod or nil
end

local function getSocial()
    if _socialMod ~= nil then return _socialMod or nil end
    local a = PsychopatzCore and PsychopatzCore.Actors or nil
    local mod = (type(a) == "table" and type(a.Social) == "table") and a.Social or nil
    if not mod then
        local ok, loaded = pcall(require, "PsychopatzCore/Actors/PsychopatzSocial")
        mod = (ok and type(loaded) == "table") and loaded or false
    end
    _socialMod = mod
    return mod or nil
end

local function roundInt(n)
    return (n >= 0) and math.floor(n + 0.5) or math.ceil(n - 0.5)
end

function Consequences.ResolveStandingTier(approval, fedUp)
    local app = tonumber(approval) or 0
    if app <= Consequences.ENEMY then return "enemy" end
    if fedUp == true or app <= Consequences.CUTOFF then return "cutoff" end
    if app <= Consequences.IRRITATED then return "irritated" end
    if app >= 45 then return "trusted" end
    if app >= 15 then return "friendly" end
    return "neutral"
end

function Consequences.ClassifyTier(approval, familiarity)
    local app, fam = tonumber(approval) or 0, tonumber(familiarity) or 0
    if app <= Consequences.ENEMY then return "hostile" end
    if app <= -12 then return "wary" end
    if app >= 45 and fam >= 25 then return "trusted" end
    if app >= 15 and fam >= 10 then return "friendly" end
    return "neutral"
end

local function firstNameOf(actor)
    if type(actor) ~= "table" then return nil end
    local id = type(actor.identity) == "table" and actor.identity or {}
    local raw = id.forename or actor.firstName or id.displayName or actor.displayName or actor.name
    if type(raw) ~= "string" or raw == "" then return nil end
    local first = string.match(raw, "^%s*(%S+)")
    if not first or string.lower(first) == "stranger" then return nil end
    return first
end

local function lookupPeerRelationshipToTarget(peerActor, targetActorID)
    if type(peerActor) ~= "table" or not targetActorID or targetActorID == "" then return nil end
    if type(peerActor.social) ~= "table" and type(peerActor.relationships) ~= "table" and type(peerActor.actor) == "table" then
        peerActor = peerActor.actor
    end
    local rels = type(peerActor.social) == "table" and peerActor.social.relationships or peerActor.relationships
    if type(rels) ~= "table" then return nil end
    return rels[targetActorID] or rels["npc:" .. targetActorID] or rels["actor:" .. targetActorID]
end

local function isInNearbySet(actorID, nearbyActorIDs)
    if not actorID or actorID == "" or type(nearbyActorIDs) ~= "table" then return false end
    if nearbyActorIDs[actorID] == true then return true end
    for i = 1, #nearbyActorIDs do
        if tostring(nearbyActorIDs[i] or "") == actorID then return true end
    end
    return false
end

function Consequences.BuildWitnessReaction(targetActor, eventID, candidates, nearbyActorIDs)
    if type(nearbyActorIDs) ~= "table" or type(candidates) ~= "table" or #candidates == 0 then return nil end
    local key = string.lower(tostring(eventID or ""))
    local isNeg = (key == "threat" or key == "assault" or key == "insult" or key == "ripoff" or key == "lie_caught")
    local isPos = (key == "saved" or key == "medical_aid" or key == "gift_major" or key == "generous_trade" or key == "gift")
    if not isNeg and not isPos then return nil end

    local Bonds = getSocialBonds()
    local targetID = type(targetActor) == "table" and tostring(targetActor.actorId or targetActor.actorID or targetActor.id or "") or ""
    local targetFirst = firstNameOf(targetActor) or "them"

    for i = 1, #candidates do
        local c = candidates[i]
        local pid = tostring((type(c) == "table" and (c.peerActorID or c.actorID)) or "")
        if pid ~= "" and isInNearbySet(pid, nearbyActorIDs) then
            local peerActor = type(c) == "table" and c.actor or nil
            local rel = lookupPeerRelationshipToTarget(peerActor, targetID)
            local refLabel = targetFirst
            if type(rel) == "table" and type(rel.bond) == "table" and Bonds and type(Bonds.Describe) == "function" then
                local desc = Bonds.Describe(rel.bond, targetActor, rel)
                if type(desc) == "table" and type(desc.kinNoun) == "string" and desc.kinNoun ~= ""
                    and string.lower(desc.kinNoun) ~= string.lower(targetFirst)
                then refLabel = desc.kinNoun
                elseif rel.bond.class == "family" and type(rel.bond.kind) == "string" and rel.bond.kind ~= "" then
                    refLabel = "my " .. string.lower(rel.bond.kind)
                end
            end
            local text
            if key == "threat" or key == "assault" then text = "Hey - back off " .. refLabel .. " or we're done talking."
            elseif key == "ripoff" or key == "lie_caught" then text = "Don't try pulling a fast one on " .. refLabel .. " - I'm watching."
            elseif key == "insult" then text = "Easy - watch how you talk to " .. refLabel .. "."
            elseif key == "saved" or key == "medical_aid" then text = "Appreciate you looking out for " .. refLabel .. " - won't forget that."
            else text = "That's decent of you - " .. refLabel .. " really needed that." end
            return {
                speakerActorID = pid,
                speakerName = tostring((type(c) == "table" and (c.peerName or c.name)) or "Survivor"),
                eventID = key, polarity = isPos and "positive" or "negative", text = text,
            }
        end
    end
    return nil
end

function Consequences.ComputeDelta(targetActor, eventID, options)
    options = type(options) == "table" and options or {}
    local key = string.lower(tostring(eventID or ""))
    local base = Consequences.EVENTS[key] or {
        approval = tonumber(options.approval) or 0,
        respect = tonumber(options.respect) or 0,
        familiarity = tonumber(options.familiarity) or 0,
        ripple = options.ripple == true,
    }

    local persMod = getPersonality()
    local prof = (persMod and type(persMod.Resolve) == "function") and persMod.Resolve(targetActor) or nil
    local axes = (prof and type(prof.axes) == "table") and prof.axes or {}
    local forg, mat, comp, agg, loy = tonumber(axes.forgiveness) or 50, tonumber(axes.materialism) or 50,
        tonumber(axes.compassion) or 50, tonumber(axes.aggression) or 50, tonumber(axes.loyalty) or 50

    local mult = 1.0
    if base.approval < 0 then
        if forg <= 35 then mult = mult * 1.5 elseif forg >= 65 then mult = mult * 0.75 end
        if key == "ripoff" and mat >= 65 then mult = mult * 1.5 end
        if (key == "threat" or key == "assault") and comp >= 65 then mult = mult * 1.3 end
        if key == "lie_caught" and loy >= 65 then mult = mult * 1.4 end
    elseif key == "apology" then
        if forg >= 65 then mult = mult * 1.5 elseif forg <= 35 then mult = mult * 0.6 end
        if agg <= 35 then mult = mult * 1.4 end
    elseif key == "fair_trade" or key == "generous_trade" or key == "gift" or key == "gift_major" then
        if mat >= 65 then mult = mult * 1.4 end
    elseif key == "saved" or key == "medical_aid" then
        if comp >= 65 then mult = mult * 1.4 end
        if loy >= 65 then mult = mult * 1.3 end
    elseif key == "vouch" then
        if loy >= 65 then mult = mult * 1.3 end
    end

    local app = roundInt((tonumber(base.approval) or 0) * mult)
    local resp = roundInt((tonumber(base.respect) or 0) * mult)
    return {
        eventID = key, approval = app, respect = resp,
        familiarity = tonumber(base.familiarity) or 0, multiplier = mult,
        ripple = base.ripple == true or math.abs(app) >= Consequences.RIPPLE_MIN_ABS_APPROVAL,
    }
end

Ripple.attach(Consequences, {
    getSocialBonds = getSocialBonds,
    getSocialInquiry = getSocialInquiry,
    getSocial = getSocial,
    firstNameOf = firstNameOf,
    lookupPeerRelationshipToTarget = lookupPeerRelationshipToTarget,
})

return Consequences
