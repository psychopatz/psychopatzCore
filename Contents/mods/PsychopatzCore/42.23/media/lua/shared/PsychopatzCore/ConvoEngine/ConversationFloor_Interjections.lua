-- Relational/personality bystander interjection scoring for Core ConversationFloor.
-- Strict 1-hop cap: never chains an interjection onto another interjection.
-- Zero OnTick polling, zero persisted bytes, Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local SocialBonds = require "PsychopatzCore/Actors/PsychopatzSocialBonds"
local Feeling = require "PsychopatzCore/Actors/PsychopatzFeeling"

local Interjections = {}

local function normAxis100(val)
    local n = tonumber(val)
    if n == nil then return 50 end
    if n >= 0 and n <= 1.0 then return n * 100 end
    return n
end

local TACTICAL_OR_RUMOR_INTENTS = {
    TACTICAL_ASSESS = true, ATTACK = true, RETREAT = true, RETREAT_FLEE = true,
    SHARE_GROUNDED_NEWS = true, WARN_DANGER = true,
}
local TACTICAL_OR_RUMOR_SUBJECTS = {
    TACTICS = true, THREAT = true, WORLD_GOSSIP = true, RADIO_GOSSIP = true, RUMOR = true,
}
local RUMOR_KEYS = { WORLD_GOSSIP = true, RADIO_GOSSIP = true, RUMOR = true, SHARE_GROUNDED_NEWS = true }

local function resolveKinDefenseMeta(interjector, targetActor, relToTarget)
    if type(relToTarget) ~= "table" then return nil, nil end
    local rawBond = type(relToTarget.bond) == "table" and relToTarget.bond or nil
    local kind = string.lower(tostring((rawBond and rawBond.kind) or relToTarget.bondKind or (type(relToTarget.bond) == "string" and relToTarget.bond) or ""))
    local cls = string.lower(tostring((rawBond and rawBond.class) or relToTarget.bondClass or ""))
    local estranged = (rawBond and rawBond.estranged == true) or (tonumber(relToTarget.approval) or 0) <= -25
    if estranged then return nil, nil end
    if kind == "mother" then return "kin_parent", "Mom" end
    if kind == "father" then return "kin_parent", "Dad" end
    if kind == "grandmother" then return "kin_parent", "Grandma" end
    if kind == "grandfather" then return "kin_parent", "Grandpa" end
    if kind == "sister" then return "kin_sibling", "your sister" end
    if kind == "brother" then return "kin_sibling", "your brother" end
    if kind == "spouse" or kind == "lover" or cls == "lover" then
        local tName = type(targetActor) == "table" and (targetActor.firstName or targetActor.name) or "them"
        return "kin_lover", tostring(tName)
    end
    if cls == "family" then
        local tName = type(targetActor) == "table" and (targetActor.firstName or targetActor.name) or "family"
        return "kin_family", tostring(tName)
    end
    return nil, nil
end

function Interjections.IsHigh(val)
    if val == "high" then return true end
    local n = tonumber(val)
    if n == nil then return false end
    return (n > 1.0 and n >= 65) or (n <= 1.0 and n >= 0.65)
end

function Interjections.PersonalityOf(actor)
    if type(actor) == "table" and type(actor.personality) == "table" then
        return actor.personality
    end
    return {}
end

local function relBetween(actor, target)
    if type(actor) ~= "table" or type(target) ~= "table" then return {} end
    local rels = type(actor.relationships) == "table" and actor.relationships or nil
    if not rels and type(actor.social) == "table" and type(actor.social.relationships) == "table" then
        rels = actor.social.relationships
    end
    if not rels then return {} end
    local tid = tostring(target.id or "")
    return type(rels[tid]) == "table" and rels[tid] or {}
end

local function bondPriority(rel)
    if type(rel) ~= "table" then return 0, false end
    if type(rel.bond) == "table" and SocialBonds and type(SocialBonds.Describe) == "function" then
        local d = SocialBonds.Describe(rel.bond, nil, rel)
        if d.bondClass == "family" and not d.isEstranged then return 3, true end
        if d.bondClass == "lover" and d.relBond ~= "ex_lover" then return 3, true end
        if d.bondClass == "friend" then return 2, true end
        if d.bondClass == "enmity" then return -2, false end
    else
        local b = string.lower(tostring(rel.bond or ""))
        if b == "family" or b == "lover" or b == "spouse" then return 3, true end
        if b == "friend" then return 2, true end
        if b == "rival" or b == "nemesis" or b == "enmity" then return -2, false end
    end
    return 0, false
end

local function isAllied(actor, target, rel)
    if type(actor) ~= "table" or type(target) ~= "table" then return false, 0 end
    local bp, bondedAlly = bondPriority(rel)
    if bondedAlly then return true, bp end
    local allied = (tonumber(rel.trust) or 0) >= 20
        or (tonumber(rel.approval) or 0) >= 20
        or (actor.factionID ~= nil and actor.factionID == target.factionID)
    return allied, allied and 1 or bp
end

local function resolveSideWithSpeaker(interjector, speaker, speakerID, relLookup)
    if type(relLookup) == "function" then
        local ok, tier = PC_Util.safeBoundary("conversation_floor.rel_lookup", relLookup, interjector.id, speakerID)
        if ok and tier ~= nil then
            local t = string.lower(tostring(tier))
            if t == "hostile" or t == "wary" or t == "enemy" or t == "rival" then return false end
            if t == "ally" or t == "trusted" or t == "friendly" or t == "friend" or t == "lover" then return true end
        end
    end
    if type(speaker) == "table" then
        local rel = relBetween(interjector, speaker)
        local bp = bondPriority(rel)
        if bp >= 2 then return true end
        if bp <= -2 then return false end
        if (tonumber(rel.approval) or 0) <= -15 then return false end
        if (tonumber(rel.trust) or 0) >= 20 or (tonumber(rel.approval) or 0) >= 20 then return true end
    end
    return interjector.socialStyle ~= "withdrawn" and interjector.socialStyle ~= "hostile"
end

function Interjections.Pick(Floor, groupID, participants, primaryTurn, opts)
    opts = type(opts) == "table" and opts or {}
    primaryTurn = type(primaryTurn) == "table" and primaryTurn or {}
    -- Strict 1-hop cap: never chain an interjection onto another interjection.
    if primaryTurn.isInterjection == true then return nil end
    if type(participants) ~= "table" or #participants < 2 then return nil end

    local speakerID = tostring(primaryTurn.speakerID or "")
    local speakerObj = nil
    local cap = math.min(#participants, Floor.MAX_PARTICIPANTS)
    for i = 1, cap do
        local p = participants[i]
        if type(p) == "table" and tostring(p.id or "") == speakerID then speakerObj = p; break end
    end
    local floor = Floor.Get(groupID)
    local heat = tonumber(primaryTurn.heat) or (floor and tonumber(floor.lastHeat)) or 0
    local intentUp = string.upper(tostring(primaryTurn.intent or ""))
    if heat < 20 and (intentUp == "INSULT" or intentUp == "THREATEN" or intentUp == "HOSTILE_REMARK" or intentUp == "HATE_SPEECH") then
        heat = 35
    end

    local bestActor, bestKind, bestScore, bestSide = nil, nil, 0, true
    local bestDefenseKind, bestTargetKin, bestDisagreeDomain, bestDisagreeReason = nil, nil, nil, nil
    local isHigh = Interjections.IsHigh
    local personalityOf = Interjections.PersonalityOf
    local subjUp = string.upper(tostring(primaryTurn.subject or ""))
    local actionUp = string.upper(tostring(primaryTurn.action or ""))
    local topicLow = string.lower(tostring(primaryTurn.topic or ""))
    local isTactOrRumor = TACTICAL_OR_RUMOR_INTENTS[intentUp] or TACTICAL_OR_RUMOR_INTENTS[actionUp]
        or TACTICAL_OR_RUMOR_SUBJECTS[subjUp] or topicLow == "tactics" or topicLow == "road_danger" or topicLow == "world_gossip" or topicLow == "rumor"
    local isRumor = RUMOR_KEYS[intentUp] or RUMOR_KEYS[subjUp] or topicLow == "world_gossip" or topicLow == "radio_gossip" or topicLow == "rumor"
    local speakerPers = personalityOf(speakerObj)
    local speakerBra = normAxis100(speakerPers.bravery)
    local speakerAgg = normAxis100(speakerPers.aggression)

    for i = 1, cap do
        local p = participants[i]
        if type(p) == "table" and p.id ~= nil and p.alive ~= false
            and p.isPlayer ~= true and tostring(p.id) ~= speakerID
        then
            local relToSpeaker = relBetween(p, speakerObj)
            local _, speakerBP = isAllied(p, speakerObj, relToSpeaker)
            local side = resolveSideWithSpeaker(p, speakerObj, speakerID, opts.relLookup)
            local pers = personalityOf(p)
            local kind, s = nil, 0
            local defKind, tgtKin, disDom, disReason = nil, nil, nil, nil

            if heat >= 20 and speakerBP >= 3 then
                kind = "back_up"; s = 65
                defKind, tgtKin = resolveKinDefenseMeta(p, speakerObj, relToSpeaker)
                defKind = defKind or "kin_family"
            elseif heat >= 20 and side and (isHigh(pers.loyalty) or isHigh(pers.bravery) or p.isCompanion == true) then
                kind = "back_up"; s = 48
                defKind = "squad"
            elseif isTactOrRumor and speakerObj then
                local pBra = normAxis100(pers.bravery)
                local pAgg = normAxis100(pers.aggression)
                local braDiff = pBra - speakerBra
                local aggDiff = pAgg - speakerAgg
                if math.abs(braDiff) >= 35 or math.abs(aggDiff) >= 35 then
                    kind = "disagree"
                    s = 42 + math.floor(math.max(math.abs(braDiff), math.abs(aggDiff)) * 0.2)
                    disDom = isRumor and "rumor" or "tactical"
                    local delta = (math.abs(braDiff) >= math.abs(aggDiff)) and braDiff or aggDiff
                    disReason = (delta > 0) and "bolder_than_speaker" or "cautious_than_speaker"
                end
            elseif primaryTurn.npcFedUp == true or primaryTurn.npcAnnoyed == true then
                if p.socialStyle == "friendly" or p.socialStyle == "supportive" or isHigh(pers.compassion) then
                    kind = "calm_down"; s = 35
                elseif side then
                    kind = "back_up"; s = 28
                    defKind = "squad"
                else
                    kind = "disagree"; s = 22
                end
            elseif primaryTurn.speakerInjured == true or primaryTurn.moodPrimary == "in_pain"
                or primaryTurn.moodPrimary == "panicked"
            then
                if side or p.socialStyle == "friendly" or p.socialStyle == "supportive" or isHigh(pers.compassion) then
                    kind = "concern"; s = 28
                end
            elseif primaryTurn.groupBroadcast == true then
                kind = "chime_in"; s = 18
            elseif not side and (primaryTurn.outcome == "rejected" or primaryTurn.outcome == "redundant" or heat >= 10) then
                kind = "disagree"; s = 16
            end

            if kind and Feeling and type(Feeling.Resolve) == "function" then
                local fRes = Feeling.Resolve(p, { actorID = tostring(p.id), injured = p.isInjured == true })
                if fRes.feeling == "angry" or fRes.feeling == "proud" then s = s + 4
                elseif fRes.feeling == "afraid" then s = s - 4 end
            end

            if kind and s > bestScore then
                bestScore = s
                bestActor = p
                bestKind = kind
                bestSide = side
                bestDefenseKind = defKind
                bestTargetKin = tgtKin
                bestDisagreeDomain = disDom
                bestDisagreeReason = disReason
            end
        end
    end

    if not bestActor then return nil end
    local floorSpeakerName = primaryTurn.speakerName or speakerID
    local tokens = {
        ["floor.speaker_name"] = floorSpeakerName,
        ["floor.target_kin"] = bestTargetKin,
        ["listener.name"] = primaryTurn.listenerName or opts.listenerName or nil,
    }
    return {
        id = bestActor.id,
        actor = bestActor,
        actorID = bestActor.id,
        kind = bestKind,
        defenseKind = bestDefenseKind,
        disagreeDomain = bestDisagreeDomain,
        disagreeReason = bestDisagreeReason,
        sideWithPrimary = bestSide,
        sideWithSpeaker = bestSide,
        context = {
            groupSize = cap,
            groupBroadcast = primaryTurn.groupBroadcast == true,
            floorSpeakerIsNPC = primaryTurn.speakerIsPlayer ~= true,
            floorInterjectionKind = bestKind,
            interjectionKind = bestKind,
            defenseKind = bestDefenseKind,
            disagreeDomain = bestDisagreeDomain,
            disagreeReason = bestDisagreeReason,
            floorSideWithSpeaker = bestSide,
            floorSpeakerAnnoyed = primaryTurn.npcAnnoyed == true or primaryTurn.npcFedUp == true,
            floorSpeakerInjured = primaryTurn.speakerInjured == true,
            injured = primaryTurn.speakerInjured == true,
            tokens = tokens,
        },
        tokens = tokens,
    }
end

return Interjections
