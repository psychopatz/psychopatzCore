-- Personality-Modulated Social Consequences & Bounded Word-of-Mouth Reputation Ripple.
-- Shared by PsychopatzCore, ProjectHoomans, and DynamicTrading (DT_STANDALONE + DT_EXPANDED).
--
-- Performance & Data-Footprint Contract:
--   * 0 new top-level ModData tables: reuses existing actor.social relationships and a
--     strictly bounded per-actor secondhand rumor list (MAX_RUMORS_PER_ACTOR = 3, FIFO).
--   * Event-driven ONLY on major social events (|approvalDelta| >= 8 or ripple=true);
--     small talk never ripples or creates empty edges on peers.
--   * Hard peer fan-out cap: MAX_RIPPLE_PEERS = 4 (caravan/squad/direct SocialBonds only,
--     never O(N) world or faction-wide broadcasts).
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next(), zero circular requires).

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
}

local function getPersonality()
    local p = PsychopatzCore and PsychopatzCore.ActorPersonality or nil
    if type(p) == "table" and type(p.Resolve) == "function" then return p end
    local ok, mod = pcall(require, "PsychopatzCore/Actors/PsychopatzActorPersonality")
    return (ok and type(mod) == "table") and mod or nil
end

local function getSocialBonds()
    local b = PsychopatzCore and PsychopatzCore.SocialBonds or nil
    if type(b) == "table" then return b end
    local ok, mod = pcall(require, "PsychopatzCore/Actors/PsychopatzSocialBonds")
    return (ok and type(mod) == "table") and mod or nil
end

local function getSocialInquiry()
    local q = PsychopatzCore and PsychopatzCore.SocialInquiry or nil
    if type(q) == "table" then return q end
    local ok, mod = pcall(require, "PsychopatzCore/Actors/PsychopatzSocialInquiry")
    return (ok and type(mod) == "table") and mod or nil
end

local function getSocial()
    local a = PsychopatzCore and PsychopatzCore.Actors or nil
    if type(a) == "table" and type(a.Social) == "table" then return a.Social end
    local ok, mod = pcall(require, "PsychopatzCore/Actors/PsychopatzSocial")
    return (ok and type(mod) == "table") and mod or nil
end

local function roundInt(n)
    if n >= 0 then return math.floor(n + 0.5) end
    return math.ceil(n - 0.5)
end

local function clamp(n, lo, hi)
    if n < lo then return lo end
    if n > hi then return hi end
    return n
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
    local app = tonumber(approval) or 0
    local fam = tonumber(familiarity) or 0
    if app <= Consequences.ENEMY then return "hostile" end
    if app <= -12 then return "wary" end
    if app >= 45 and fam >= 25 then return "trusted" end
    if app >= 15 and fam >= 10 then return "friendly" end
    return "neutral"
end

local function detectMilestone(beforeTier, afterTier, delta)
    if beforeTier == afterTier or type(delta) ~= "table" then return nil end
    if (delta.approval or 0) <= 0 then return nil end
    if (beforeTier == "hostile" or beforeTier == "wary")
        and (afterTier == "neutral" or afterTier == "friendly" or afterTier == "trusted")
    then
        return {
            kind = "reconciled",
            fromTier = beforeTier,
            toTier = afterTier,
            line = "Alright... guess I judged you wrong earlier. We're square.",
            detail = "You stepped up when you didn't have to. I'm willing to put the bad blood behind us.",
            followUp = "Glad we're square.",
        }
    end
    if afterTier == "trusted" and beforeTier ~= "trusted" then
        return {
            kind = "became_trusted",
            fromTier = beforeTier,
            toTier = afterTier,
            line = "If things go sideways out here, you're the one I want watching my back.",
            detail = "Hard to find folks you can actually count on anymore. You've earned my trust.",
            followUp = "You can count on me.",
        }
    end
    if afterTier == "friendly" and beforeTier == "neutral" then
        return {
            kind = "became_friendly",
            fromTier = beforeTier,
            toTier = afterTier,
            line = "You know, I wasn't sure about you at first - glad you're on our side.",
            detail = "Out here most strangers mean trouble. Nice to know you're one of the good ones.",
            followUp = "Glad we're on the same page.",
        }
    end
    return nil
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
    if type(peerActor.social) ~= "table" and type(peerActor.relationships) ~= "table"
        and type(peerActor.actor) == "table"
    then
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

-- Builds a 1-line live witness reaction when a bonded/squad peer is physically nearby
-- during a major positive or negative social event (0 OnTick, 0 save bloat).
function Consequences.BuildWitnessReaction(targetActor, eventID, candidates, nearbyActorIDs)
    if type(nearbyActorIDs) ~= "table" or type(candidates) ~= "table" or #candidates == 0 then
        return nil
    end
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
                then
                    refLabel = desc.kinNoun
                elseif rel.bond.class == "family" and type(rel.bond.kind) == "string" and rel.bond.kind ~= "" then
                    refLabel = "my " .. string.lower(rel.bond.kind)
                end
            end
            local text = nil
            if key == "threat" or key == "assault" then
                text = "Hey - back off " .. refLabel .. " or we're done talking."
            elseif key == "ripoff" or key == "lie_caught" then
                text = "Don't try pulling a fast one on " .. refLabel .. " - I'm watching."
            elseif key == "insult" then
                text = "Easy - watch how you talk to " .. refLabel .. "."
            elseif key == "saved" or key == "medical_aid" then
                text = "Appreciate you looking out for " .. refLabel .. " - won't forget that."
            else
                text = "That's decent of you - " .. refLabel .. " really needed that."
            end
            return {
                speakerActorID = pid,
                speakerName = tostring((type(c) == "table" and (c.peerName or c.name)) or "Survivor"),
                eventID = key,
                polarity = isPos and "positive" or "negative",
                text = text,
            }
        end
    end
    return nil
end

-- Computes personality-modulated { approval, respect, familiarity, ripple } for an event.
-- Zero mutations to actor (pure read-only math).
function Consequences.ComputeDelta(targetActor, eventID, options)
    options = type(options) == "table" and options or {}
    local key = string.lower(tostring(eventID or ""))
    local base = Consequences.EVENTS[key]
    if not base then
        base = {
            approval = tonumber(options.approval) or 0,
            respect = tonumber(options.respect) or 0,
            familiarity = tonumber(options.familiarity) or 0,
            ripple = options.ripple == true,
        }
    end

    local persMod = getPersonality()
    local prof = (persMod and type(persMod.Resolve) == "function")
        and persMod.Resolve(targetActor) or nil
    local axes = (prof and type(prof.axes) == "table") and prof.axes or {}
    local forg = tonumber(axes.forgiveness) or 50
    local mat = tonumber(axes.materialism) or 50
    local comp = tonumber(axes.compassion) or 50
    local agg = tonumber(axes.aggression) or 50
    local loy = tonumber(axes.loyalty) or 50

    local mult = 1.0
    if base.approval < 0 then
        if forg <= 35 then mult = mult * 1.5
        elseif forg >= 65 then mult = mult * 0.75 end
        if (key == "ripoff") and mat >= 65 then mult = mult * 1.5 end
        if (key == "threat" or key == "assault") and comp >= 65 then mult = mult * 1.3 end
        if (key == "lie_caught") and loy >= 65 then mult = mult * 1.4 end
    elseif key == "apology" then
        if forg >= 65 then mult = mult * 1.5
        elseif forg <= 35 then mult = mult * 0.6 end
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
    local fam = tonumber(base.familiarity) or 0
    return {
        eventID = key,
        approval = app,
        respect = resp,
        familiarity = fam,
        multiplier = mult,
        ripple = base.ripple == true or math.abs(app) >= Consequences.RIPPLE_MIN_ABS_APPROVAL,
    }
end

local function ensureSocialRel(actor, targetKey)
    if type(actor) ~= "table" then return nil end
    local Social = getSocial()
    if type(actor.social) ~= "table" then
        actor.social = (Social and type(Social.NewState) == "function") and Social.NewState() or { relationships = {}, extensions = {} }
    end
    if Social and type(Social.GetOrCreate) == "function" then
        local rel = Social.GetOrCreate(actor.social, targetKey)
        if type(rel) == "table" then return rel end
    end
    actor.social.relationships = type(actor.social.relationships) == "table" and actor.social.relationships or {}
    local rel = actor.social.relationships[targetKey]
    if type(rel) ~= "table" then
        rel = { targetKey = targetKey, approval = 0, respect = 0, familiarity = 0, state = "neutral" }
        actor.social.relationships[targetKey] = rel
    end
    return rel
end

local function recordBoundedRumor(peerActor, playerKey, rumor)
    if type(peerActor) ~= "table" then return end
    peerActor.social = type(peerActor.social) == "table" and peerActor.social or { relationships = {} }
    peerActor.social.extensions = type(peerActor.social.extensions) == "table" and peerActor.social.extensions or {}
    local list = peerActor.social.extensions.rumors
    if type(list) ~= "table" then
        list = {}
        peerActor.social.extensions.rumors = list
    end
    -- Deduplicate by (playerKey, fromActorID) so repeat events update in place instead of bloating.
    for i = #list, 1, -1 do
        local r = list[i]
        if type(r) == "table" and r.playerKey == playerKey and r.fromActorID == rumor.fromActorID then
            table.remove(list, i)
        end
    end
    list[#list + 1] = {
        playerKey = tostring(playerKey),
        fromActorID = tostring(rumor.fromActorID or ""),
        fromName = tostring(rumor.fromName or "someone"),
        eventID = tostring(rumor.eventID or ""),
        polarity = rumor.polarity == "positive" and "positive" or "negative",
        atHours = tonumber(rumor.atHours) or 0,
    }
    while #list > Consequences.MAX_RUMORS_PER_ACTOR do
        table.remove(list, 1)
    end
end

-- Applies a social consequence to targetActor and, ONLY for major events
-- (|approval| >= 8 or ripple=true), propagates a bounded secondhand impression
-- to at most MAX_RIPPLE_PEERS (4) direct peers via SocialBonds.GetRippleScale.
function Consequences.ApplyAndRipple(targetActor, playerKey, eventID, options, env)
    options = type(options) == "table" and options or {}
    playerKey = tostring(playerKey or "player:local")
    local delta = Consequences.ComputeDelta(targetActor, eventID, options)
    local rippled = {}

    local milestone = nil
    if type(targetActor) == "table" and options.applyToTarget ~= false then
        local rel = ensureSocialRel(targetActor, playerKey)
        if rel then
            local beforeTier = Consequences.ClassifyTier(rel.approval, rel.familiarity)
            rel.approval = clamp((tonumber(rel.approval) or 0) + delta.approval, -100, 100)
            rel.respect = clamp((tonumber(rel.respect) or 0) + delta.respect, -100, 100)
            rel.familiarity = clamp((tonumber(rel.familiarity) or 0) + delta.familiarity, 0, 100)
            local afterTier = Consequences.ClassifyTier(rel.approval, rel.familiarity)
            milestone = detectMilestone(beforeTier, afterTier, delta)
            if milestone then
                milestone.playerKey = playerKey
                targetActor.runtime = type(targetActor.runtime) == "table" and targetActor.runtime or {}
                targetActor.runtime.pendingMilestone = milestone
            end
        end
    end

    if not delta.ripple or math.abs(delta.approval) < Consequences.RIPPLE_MIN_ABS_APPROVAL then
        return { delta = delta, rippled = rippled, milestone = milestone }
    end

    local Inquiry = getSocialInquiry()
    local Bonds = getSocialBonds()
    if not Inquiry or type(Inquiry.ResolvePeers) ~= "function" then
        return { delta = delta, rippled = rippled }
    end

    local targetID = type(targetActor) == "table" and tostring(targetActor.actorId or targetActor.actorID or targetActor.id or "") or ""
    local targetName = firstNameOf(targetActor) or "one of ours"
    local peers = Inquiry.ResolvePeers(targetActor, {
        roster = options.roster,
        maxPeers = Consequences.MAX_RIPPLE_PEERS,
    }, env)

    local limit = math.min(#peers, Consequences.MAX_RIPPLE_PEERS)
    for i = 1, limit do
        local peerEntry = peers[i]
        local peerActor = type(peerEntry) == "table" and peerEntry.actor or nil
        if type(peerActor) == "table" then
            local peerToTarget = lookupPeerRelationshipToTarget(peerActor, targetID)
            local scale = Consequences.DEFAULT_PEER_RIPPLE_SCALE
            if type(peerToTarget) == "table" then
                if type(peerToTarget.bond) == "table" and Bonds and type(Bonds.GetRippleScale) == "function" then
                    scale = tonumber(Bonds.GetRippleScale(peerToTarget.bond, peerToTarget.approval)) or 0
                elseif (tonumber(peerToTarget.approval) or 0) <= -25 or peerToTarget.state == "enemy" then
                    scale = 0
                end
            end

            if scale > 0 then
                local peerApp = clamp(roundInt(delta.approval * scale), -Consequences.MAX_RIPPLE_DELTA, Consequences.MAX_RIPPLE_DELTA)
                local peerResp = clamp(roundInt(delta.respect * scale), -Consequences.MAX_RIPPLE_DELTA, Consequences.MAX_RIPPLE_DELTA)
                if peerApp ~= 0 then
                    local peerRel = ensureSocialRel(peerActor, playerKey)
                    if peerRel then
                        peerRel.approval = clamp((tonumber(peerRel.approval) or 0) + peerApp, -100, 100)
                        peerRel.respect = clamp((tonumber(peerRel.respect) or 0) + peerResp, -100, 100)
                    end
                    local rumor = {
                        fromActorID = targetID,
                        fromName = targetName,
                        eventID = delta.eventID,
                        polarity = peerApp > 0 and "positive" or "negative",
                        atHours = tonumber(options.nowHours) or 0,
                    }
                    recordBoundedRumor(peerActor, playerKey, rumor)
                    rippled[#rippled + 1] = {
                        peerActorID = peerEntry.actorID,
                        peerName = peerEntry.name,
                        actor = peerActor,
                        approvalDelta = peerApp,
                        respectDelta = peerResp,
                        scale = scale,
                        rumor = rumor,
                    }
                end
            end
        end
    end

    local witnessReaction = nil
    if type(options.nearbyActorIDs) == "table" then
        witnessReaction = Consequences.BuildWitnessReaction(targetActor, delta.eventID, rippled, options.nearbyActorIDs)
    end

    return { delta = delta, rippled = rippled, milestone = milestone, witnessReaction = witnessReaction }
end

-- Returns a grounded secondhand rumor struct for `peerActor` regarding `playerKey`
-- (consumed by PsychopatzConvoHooks so peers organically react to your reputation).
function Consequences.GetLatestRumor(peerActor, playerKey)
    if type(peerActor) ~= "table" then return nil end
    local exts = type(peerActor.social) == "table" and peerActor.social.extensions or nil
    local list = type(exts) == "table" and exts.rumors or nil
    if type(list) ~= "table" or #list == 0 then return nil end
    local target = tostring(playerKey or "player:local")
    local alt = string.gsub(target, "^player:", "")
    for i = #list, 1, -1 do
        local r = list[i]
        if type(r) == "table" and (r.playerKey == target or r.playerKey == alt) then
            return r
        end
    end
    return nil
end

function Consequences.FormatRumorLine(peerActor, playerKey)
    local r = Consequences.GetLatestRumor(peerActor, playerKey)
    if not r then return nil, nil end
    local fromName = tostring(r.fromName or "one of ours")
    if r.polarity == "positive" then
        return fromName .. " told me you're straight up - good to see you.", r
    end
    return fromName .. " warned me about you. Watch yourself around my people.", r
end

return Consequences
