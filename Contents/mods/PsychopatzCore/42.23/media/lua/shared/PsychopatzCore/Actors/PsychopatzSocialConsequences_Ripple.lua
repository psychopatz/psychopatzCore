-- Bounded word-of-mouth reputation ripple & secondhand rumor query slice
-- for PsychopatzSocialConsequences (E7A Boy-Scout <= 185 LOC slice).
-- Kahlua2-safe Lua 5.1; zero hot-path closures.

local Ripple = {}

local function roundInt(n)
    return (n >= 0) and math.floor(n + 0.5) or math.ceil(n - 0.5)
end

local function clamp(n, lo, hi)
    if n < lo then return lo end
    if n > hi then return hi end
    return n
end

local function detectMilestone(beforeTier, afterTier, delta)
    if beforeTier == afterTier or type(delta) ~= "table" or (delta.approval or 0) <= 0 then return nil end
    if (beforeTier == "hostile" or beforeTier == "wary")
        and (afterTier == "neutral" or afterTier == "friendly" or afterTier == "trusted")
    then
        return {
            kind = "reconciled", fromTier = beforeTier, toTier = afterTier,
            line = "Alright... guess I judged you wrong earlier. We're square.",
            detail = "You stepped up when you didn't have to. I'm willing to put the bad blood behind us.",
            followUp = "Glad we're square.",
        }
    end
    if afterTier == "trusted" and beforeTier ~= "trusted" then
        return {
            kind = "became_trusted", fromTier = beforeTier, toTier = afterTier,
            line = "If things go sideways out here, you're the one I want watching my back.",
            detail = "Hard to find folks you can actually count on anymore. You've earned my trust.",
            followUp = "You can count on me.",
        }
    end
    if afterTier == "friendly" and beforeTier == "neutral" then
        return {
            kind = "became_friendly", fromTier = beforeTier, toTier = afterTier,
            line = "You know, I wasn't sure about you at first - glad you're on our side.",
            detail = "Out here most strangers mean trouble. Nice to know you're one of the good ones.",
            followUp = "Glad we're on the same page.",
        }
    end
    return nil
end

function Ripple.attach(Consequences, deps)
    local getSocialBonds = deps.getSocialBonds
    local getSocialInquiry = deps.getSocialInquiry
    local getSocial = deps.getSocial
    local firstNameOf = deps.firstNameOf
    local lookupPeerRelationshipToTarget = deps.lookupPeerRelationshipToTarget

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
        if type(list) ~= "table" then list = {}; peerActor.social.extensions.rumors = list end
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
        while #list > Consequences.MAX_RUMORS_PER_ACTOR do table.remove(list, 1) end
    end

    function Consequences.ApplyAndRipple(targetActor, playerKey, eventID, options, env)
        options = type(options) == "table" and options or {}
        playerKey = tostring(playerKey or "player:local")
        local delta = Consequences.ComputeDelta(targetActor, eventID, options)
        local rippled, milestone = {}, nil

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

        local Inquiry, Bonds = getSocialInquiry(), getSocialBonds()
        if not Inquiry or type(Inquiry.ResolvePeers) ~= "function" then
            return { delta = delta, rippled = rippled }
        end

        local targetID = type(targetActor) == "table" and tostring(targetActor.actorId or targetActor.actorID or targetActor.id or "") or ""
        local targetName = firstNameOf(targetActor) or "one of ours"
        local peers = Inquiry.ResolvePeers(targetActor, { roster = options.roster, maxPeers = Consequences.MAX_RIPPLE_PEERS }, env)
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
                            fromActorID = targetID, fromName = targetName, eventID = delta.eventID,
                            polarity = peerApp > 0 and "positive" or "negative", atHours = tonumber(options.nowHours) or 0,
                        }
                        recordBoundedRumor(peerActor, playerKey, rumor)
                        rippled[#rippled + 1] = {
                            peerActorID = peerEntry.actorID, peerName = peerEntry.name, actor = peerActor,
                            approvalDelta = peerApp, respectDelta = peerResp, scale = scale, rumor = rumor,
                        }
                    end
                end
            end
        end

        local witnessReaction = (type(options.nearbyActorIDs) == "table")
            and Consequences.BuildWitnessReaction(targetActor, delta.eventID, rippled, options.nearbyActorIDs) or nil
        return { delta = delta, rippled = rippled, milestone = milestone, witnessReaction = witnessReaction }
    end

    function Consequences.GetLatestRumor(peerActor, playerKey)
        if type(peerActor) ~= "table" then return nil end
        local exts = type(peerActor.social) == "table" and peerActor.social.extensions or nil
        local list = type(exts) == "table" and exts.rumors or nil
        if type(list) ~= "table" or #list == 0 then return nil end
        local target, alt = tostring(playerKey or "player:local"), string.gsub(tostring(playerKey or "player:local"), "^player:", "")
        for i = #list, 1, -1 do
            local r = list[i]
            if type(r) == "table" and (r.playerKey == target or r.playerKey == alt) then return r end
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
end

return Ripple
