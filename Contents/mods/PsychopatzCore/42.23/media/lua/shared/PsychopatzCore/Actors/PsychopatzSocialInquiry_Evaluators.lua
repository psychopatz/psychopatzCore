-- Built-in social inquiry aspect evaluators, knowledge formatter, and nearby interjections.
-- Loaded by PsychopatzSocialInquiry.lua; attaches evaluators on Inquiry.Internal and public helpers.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.SocialInquiry = PsychopatzCore.SocialInquiry or {}

local Inquiry = PsychopatzCore.SocialInquiry
local I = Inquiry.Internal

local function pickPoolOrFallback(poolID, ctx, fallback)
    local dlg = I.getDialogue()
    if dlg and type(dlg.Pick) == "function" then
        local ok, line = pcall(dlg.Pick, poolID, ctx or {})
        if ok and type(line) == "string" and line ~= "" then
            return line
        end
    end
    return fallback
end

local function formatRoleClause(peer)
    local roleKey = I.lowerTrim(peer.roleID)
    local baseRole = string.match(roleKey, "^([^%.]+)") or roleKey
    if type(peer.roleHint) == "string" and peer.roleHint ~= "" then
        return peer.roleHint
    end
    if I.ROLE_DESCRIPTIONS[baseRole] then
        return I.ROLE_DESCRIPTIONS[baseRole]
    end
    if peer.roleLabel and peer.roleLabel ~= "" then
        return "works as our " .. string.lower(peer.roleLabel)
    end
    return "travels with us and pulls their weight"
end

local function sanitizePeerSummaries(peers)
    local out = {}
    for i = 1, #peers do
        local p = peers[i]
        out[#out + 1] = {
            actorID = p.actorID,
            name = p.name,
            fullName = p.fullName,
            roleID = p.roleID,
            roleLabel = p.roleLabel,
            factionID = p.factionID,
            factionName = p.factionName,
            nameKnown = true,
        }
    end
    return out
end

local function buildPeerReferral(peer, speakerRel, peerBond, extraFacts)
    local facts = {}
    if peer.name and peer.name ~= "" then
        facts["identity.name"] = { value = peer.name, status = "known" }
    end
    if peer.roleID and peer.roleID ~= "" then
        facts["role.identity"] = {
            value = { roleID = peer.roleID, roleLabel = peer.roleLabel or peer.roleID },
            status = "known",
        }
    end
    if peer.factionID and peer.factionID ~= "" and peer.factionName and peer.factionName ~= "" then
        facts["faction.identity"] = {
            value = { factionID = peer.factionID, factionName = peer.factionName },
            status = "known",
        }
    end
    if type(extraFacts) == "table" then
        for k, v in pairs(extraFacts) do
            facts[k] = v
        end
    end
    local approval = tonumber(speakerRel and speakerRel.approval) or 0
    local peerWarm = (not peerBond) or (peerBond.relationQuadrant ~= "despise" and peerBond.isEstranged ~= true)
    local vouch = (approval >= Inquiry.VOUCH_MIN_APPROVAL) and peerWarm
    return {
        subjectActorID = peer.actorID,
        facts = facts,
        vouch = vouch,
    }
end

local function naturalPeerMention(peer, bond)
    local name = tostring(peer and peer.name or "")
    if type(bond) == "table" and (bond.bondClass == "family" or bond.bondClass == "lover")
        and type(bond.kinNoun) == "string" and bond.kinNoun ~= ""
    then
        return "my " .. bond.kinNoun .. " " .. name
    end
    return name
end

local function formatExtraPeersPhrase(extraCount)
    if extraCount == 1 then return " and one other" end
    if extraCount == 2 then return " and a couple others" end
    return " and a few others"
end

function I.pickPoolOrFallback(poolID, ctx, fallback)
    return pickPoolOrFallback(poolID, ctx, fallback)
end

function I.sanitizePeerSummaries(peers)
    return sanitizePeerSummaries(peers)
end

function I.buildPeerReferral(peer, speakerRel, peerBond, extraFacts)
    return buildPeerReferral(peer, speakerRel, peerBond, extraFacts)
end

function I.evaluateRoster(speakerActor, peers, speakerRel, env)
    if #peers == 0 then
        local text = pickPoolOrFallback("core.social_inquiry.solo", {
            stance = speakerRel.stance or "neutral",
        }, "It's just me out here. Nobody else watching my back.")
        return text, {}, {}
    end

    local referrals = {}
    local bonds = {}
    for i = 1, #peers do
        local bond = I.describePeerBond(speakerActor, peers[i].actor)
        bonds[i] = bond
        referrals[#referrals + 1] = buildPeerReferral(peers[i], speakerRel, bond)
    end

    local text
    if #peers == 1 then
        local p1 = peers[1]
        local b1 = bonds[1]
        local mention1 = naturalPeerMention(p1, b1)
        if b1 and (b1.bondClass == "family" or b1.bondClass == "lover") then
            text = "Just me and " .. mention1 .. " out here - " .. p1.name .. " " .. formatRoleClause(p1) .. "."
        elseif b1 and b1.relationQuadrant == "close" then
            text = "It's me and " .. p1.name .. " out here - " .. formatRoleClause(p1) .. ". Solid company."
        else
            text = p1.name .. " is with me - " .. formatRoleClause(p1) .. "."
        end
    elseif #peers == 2 then
        local p1, p2 = peers[1], peers[2]
        local m1 = naturalPeerMention(p1, bonds[1])
        local m2 = naturalPeerMention(p2, bonds[2])
        text = "I'm traveling with " .. m1 .. " and " .. m2 .. ". "
            .. p1.name .. " " .. formatRoleClause(p1) .. "."
    else
        local names = {}
        local shown = math.min(3, #peers)
        for i = 1, shown do
            names[#names + 1] = naturalPeerMention(peers[i], bonds[i])
        end
        local extraCount = #peers - shown
        if extraCount > 0 then
            text = "I'm running with " .. table.concat(names, ", ")
                .. formatExtraPeersPhrase(extraCount) .. "."
        else
            local last = table.remove(names)
            text = "I'm running with " .. table.concat(names, ", ") .. ", and " .. last .. "."
        end
    end

    if (tonumber(speakerRel.approval) or 0) >= Inquiry.VOUCH_MIN_APPROVAL then
        text = text .. " Tell " .. (#peers == 1 and I.pronounsFor(peers[1].actor).obj or "them")
            .. " I sent you if you cross paths."
    end
    return text, sanitizePeerSummaries(peers), referrals
end

function I.evaluateGroupCheckIn(speakerActor, peers, speakerRel)
    if #peers == 0 then
        return "Just you and me right now, and I've got no complaints.", {}, {}
    end

    local referrals = {}
    local closePeer, closeBond = nil, nil
    local tensePeer, tenseBond = nil, nil
    for i = 1, #peers do
        local p = peers[i]
        local bond = I.describePeerBond(speakerActor, p.actor)
        referrals[#referrals + 1] = buildPeerReferral(p, speakerRel, bond)
        if bond.isEstranged == true or bond.relationQuadrant == "despise" or bond.relationQuadrant == "tense" then
            if not tensePeer or bond.approval < tenseBond.approval then
                tensePeer, tenseBond = p, bond
            end
        elseif bond.relationQuadrant == "close" or bond.relationQuadrant == "warm"
            or bond.bondClass == "family" or bond.bondClass == "lover"
        then
            if not closePeer or bond.approval > closeBond.approval then
                closePeer, closeBond = p, bond
            end
        end
    end

    local text
    if tensePeer and closePeer then
        local cMention = naturalPeerMention(closePeer, closeBond)
        text = "Mostly holding steady - " .. cMention .. " has been good to lean on, though "
            .. tensePeer.name .. " and I have been rubbing each other the wrong way."
    elseif tensePeer then
        if tenseBond.relationQuadrant == "despise" or tenseBond.isEstranged == true then
            text = "Honestly? Me and " .. tensePeer.name .. " aren't seeing eye to eye at all. I'm keeping my distance."
        else
            text = "Getting by, mostly. " .. tensePeer.name .. " and I have had a few rough words lately, nothing we can't work through."
        end
    elseif closePeer then
        local cMention = naturalPeerMention(closePeer, closeBond)
        if #peers == 1 then
            text = "Real well. Having " .. cMention .. " around keeps my head on straight."
        else
            text = "We're pulling together alright. " .. cMention .. " has been watching my back, and the rest are holding their end."
        end
    elseif #peers == 1 then
        text = "Me and " .. peers[1].name .. " are getting along fine - quiet, steady, no drama."
    else
        text = "Everyone's pulling their weight - " .. peers[1].name .. ", " .. peers[2].name
            .. (#peers > 2 and ", the whole lot" or "") .. ". No complaints from me."
    end
    return text, sanitizePeerSummaries(peers), referrals
end

function I.evaluateRole(speakerActor, peer, speakerRel)
    local p = I.pronounsFor(peer.actor)
    local bond = I.describePeerBond(speakerActor, peer.actor)
    local text = peer.name .. " " .. formatRoleClause(peer) .. "."
    if peer.roleLabel and peer.roleLabel ~= "" then
        text = peer.name .. "'s our " .. string.lower(peer.roleLabel) .. " - " .. p.subj .. " " .. formatRoleClause(peer) .. "."
    end
    return text, sanitizePeerSummaries({ peer }), { buildPeerReferral(peer, speakerRel, bond) }
end

function I.evaluatePersonality(speakerActor, peer, speakerRel, speakerID)
    local bond = I.describePeerBond(speakerActor, peer.actor)
    local comp = Inquiry.ComposePersonalityImpression(peer.actor, bond, {
        quirk = peer.quirk,
    }, tostring(speakerID or "") .. ":" .. tostring(peer.actorID))
    local extraFacts = {}
    for i = 1, #comp.axes do
        local a = comp.axes[i]
        extraFacts["personality." .. a.axis] = { value = a.band, status = "suspected" }
    end
    if comp.quirk then
        extraFacts["social.quirk"] = { value = comp.quirk, status = "suspected" }
    end
    return comp.text, sanitizePeerSummaries({ peer }), { buildPeerReferral(peer, speakerRel, bond, extraFacts) }
end

function I.evaluateOpinion(speakerActor, peer, speakerRel, speakerID)
    local bond = I.describePeerBond(speakerActor, peer.actor)
    local p = I.pronounsFor(peer.actor)
    local text
    local sentiment = "neutral"
    if bond.isEstranged then
        sentiment = "estranged"
        local kin = I.formatKinNoun(bond.kinNoun, peer.name)
        text = "We share history - " .. peer.name .. "'s " .. kin
            .. " - but we haven't seen eye to eye in a long time."
    elseif bond.bondClass == "family" then
        sentiment = "family"
        local kin = I.formatKinNoun(bond.kinNoun, "family")
        text = peer.name .. "'s " .. kin .. ". I'd put myself between " .. p.obj .. " and a horde without thinking twice."
    elseif bond.bondClass == "lover" then
        sentiment = "lover"
        text = peer.name .. " means everything to me. Keeping " .. p.obj .. " safe is half the reason I'm still breathing."
    elseif bond.relationQuadrant == "despise" then
        sentiment = "hostile"
        text = "Honestly? " .. peer.name .. " rubs me the wrong way. We keep out of each other's hair and leave it at that."
    elseif bond.relationQuadrant == "tense" then
        sentiment = "tense"
        text = "Me and " .. peer.name .. " butt heads now and then, but we make it work when it counts."
    elseif bond.relationQuadrant == "close" then
        sentiment = "close"
        text = peer.name .. "'s one of the few people left I actually trust with my back turned."
    elseif bond.relationQuadrant == "warm" then
        sentiment = "warm"
        text = "Good folks. Never had a reason to doubt " .. peer.name .. "."
    else
        sentiment = "neutral"
        text = "We get along fine. " .. peer.name .. " does " .. p.poss .. " job and I do mine."
    end
    local extraFacts = {
        ["social.opinion." .. tostring(speakerID or "peer")] = {
            value = sentiment,
            status = "suspected",
        },
    }
    local atm = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.ConvoAtmosphere or nil
    if atm and type(atm.ResolveInfectionTension) == "function" and type(peer.actor) == "table" then
        local inf = atm.ResolveInfectionTension(peer.actor, nil)
        if type(inf) == "table" and inf.kind then
            text = text .. " Keep this between us, though - " .. p.subj .. "'s been looking pale and hiding a bandage lately."
            extraFacts["health.suspected_infection"] = { value = inf.kind, status = "suspected" }
        end
    end
    return text, sanitizePeerSummaries({ peer }), { buildPeerReferral(peer, speakerRel, bond, extraFacts) }
end

function I.evaluateWhereabouts(speakerActor, peer, speakerRel)
    local bond = I.describePeerBond(speakerActor, peer.actor)
    local p = I.pronounsFor(peer.actor)
    local loc = peer.locationLabel
    if (not loc or loc == "") and type(peer.actor) == "table" then
        local area = peer.actor.locationLabel or peer.actor.settlementName or peer.actor.regionName
        if type(area) == "string" and area ~= "" then
            loc = area
        elseif tonumber(peer.actor.x) and tonumber(peer.actor.y) then
            local callout = PsychopatzCore and PsychopatzCore.LocationCallout or nil
            if callout and type(callout.Describe) == "function" then
                local ok, desc = pcall(callout.Describe, tonumber(peer.actor.x), tonumber(peer.actor.y))
                if ok and type(desc) == "string" and desc ~= "" then loc = desc end
            end
        end
    end
    local text
    if loc and loc ~= "" then
        text = "Last I checked, " .. peer.name .. " was around " .. loc .. "."
    else
        text = peer.name .. " should still be nearby with the rest of our setup - " .. p.subj .. " doesn't wander far."
    end
    local extraFacts = {}
    if loc and loc ~= "" then
        extraFacts["location.last_known"] = { value = loc, status = "suspected" }
    end
    return text, sanitizePeerSummaries({ peer }), { buildPeerReferral(peer, speakerRel, bond, extraFacts) }
end

function Inquiry.FormatKnowledgeSummary(snapshot)
    if type(snapshot) ~= "table" then return nil end
    local parts = {}
    local hints = snapshot.personalityHints
    if type(hints) == "table" then
        for i = 1, #I.AXIS_ORDER do
            local axis = I.AXIS_ORDER[i]
            local rec = hints[axis]
            local band = type(rec) == "table" and rec.value or rec
            local map = I.HINT_LABELS[axis]
            if map and band and map[band] then
                parts[#parts + 1] = map[band]
                if #parts >= 2 then break end
            end
        end
    end
    local qKey = I.lowerTrim(snapshot.socialQuirk or "")
    if qKey ~= "" and I.QUIRK_SHORT_LABELS[qKey] then
        parts[#parts + 1] = I.QUIRK_SHORT_LABELS[qKey]
    end
    if #parts == 0 then return nil end
    return "Word of mouth: " .. table.concat(parts, " | ")
end

local function isActorInNearbySet(actorID, nearbyActorIDs)
    if not actorID or actorID == "" or type(nearbyActorIDs) ~= "table" then return false end
    if nearbyActorIDs[actorID] == true then return true end
    for i = 1, #nearbyActorIDs do
        if tostring(nearbyActorIDs[i] or "") == actorID then return true end
    end
    return false
end

function Inquiry.TryNearbyInterjection(speakerActor, targetPeer, eventKind, nearbyActorIDs, salt)
    if type(nearbyActorIDs) ~= "table" then return nil end
    local kind = I.lowerTrim(eventKind or "")
    if kind == "threat" or kind == "assault" or kind == "insult" or kind == "ripoff"
        or kind == "saved" or kind == "medical_aid" or kind == "gift" or kind == "gift_major"
    then
        local peers = Inquiry.ResolvePeers(speakerActor, { maxPeers = 3 })
        local sc = PsychopatzCore and PsychopatzCore.SocialConsequences or nil
        if sc and type(sc.BuildWitnessReaction) == "function" and #peers > 0 then
            local wit = sc.BuildWitnessReaction(speakerActor, kind, peers, nearbyActorIDs)
            if wit then return wit end
        end
        if kind == "threat" then
            local speakerFirst = I.extractNames(speakerActor) or "them"
            for i = 1, #peers do
                local p = peers[i]
                if isActorInNearbySet(p.actorID, nearbyActorIDs) then
                    local idx = (I.stableHash(tostring(salt or p.actorID) .. ":thr") % 2) + 1
                    local line = (idx == 1)
                        and ("Hey - step back from " .. speakerFirst .. ".")
                        or ("Easy there. Don't push " .. speakerFirst .. ".")
                    return { speakerActorID = p.actorID, speakerName = p.name, text = line }
                end
            end
        end
        return nil
    end

    if type(targetPeer) == "table" and targetPeer.actorID and targetPeer.name
        and isActorInNearbySet(targetPeer.actorID, nearbyActorIDs)
        and (kind == "personality" or kind == "opinion" or kind == "role")
    then
        local idx = (I.stableHash(tostring(salt or targetPeer.actorID) .. ":" .. kind) % 2) + 1
        local line = (idx == 1)
            and "Hey, I'm standing right here, you know."
            or "You can just ask me yourself."
        return {
            speakerActorID = targetPeer.actorID,
            speakerName = targetPeer.name,
            text = line,
        }
    end
    return nil
end

return Inquiry
