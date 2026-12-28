-- Unified N-Actor ConversationFloor for PsychopatzCore.
-- Consolidates DialogueCircle (personality + SocialBonds kin-defend + heat)
-- and PH GroupFloor (bounded 32-floor / 8-turn ring, command non-redundancy,
-- strict 1-hop bystander interjection cap).
--
-- Zero OnTick polling, zero persisted bytes, Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local SocialBonds = require "PsychopatzCore/Actors/PsychopatzSocialBonds"
local Feeling = require "PsychopatzCore/Actors/PsychopatzFeeling"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Floor = PsychopatzCore.ConvoEngine.ConversationFloor or {}
PsychopatzCore.ConvoEngine.ConversationFloor = Floor

Floor.VERSION = 1
Floor.MAX_PARTICIPANTS = 6
Floor.MAX_FLOORS = 32
Floor.MAX_HISTORY = 8
Floor.MAX_RECENT_SPEAKERS = 6

local floors = {}
local ringKeys = {}
local ringHead = 1

local function touchFloor(groupID)
    local key = tostring(groupID or "default")
    local existing = floors[key]
    if existing then return existing end
    local evicted = ringKeys[ringHead]
    if evicted ~= nil and evicted ~= key then
        floors[evicted] = nil
    end
    ringKeys[ringHead] = key
    ringHead = ringHead + 1
    if ringHead > Floor.MAX_FLOORS then ringHead = 1 end
    local fresh = {
        groupID = key,
        turnCount = 0,
        lastSpeakerID = nil,
        lastSpeakerName = nil,
        lastSpeakerIsNPC = false,
        lastAddresseeID = nil,
        lastIntent = nil,
        lastAction = nil,
        lastSubject = nil,
        lastTopic = nil,
        lastOutcome = nil,
        lastMood = "calm",
        lastHeat = 0,
        lastSpeakerAnnoyed = false,
        lastSpeakerFedUp = false,
        lastSpeakerInjured = false,
        lastWasInterjection = false,
        recentSpeakers = {},
        spokeCounts = {},
        history = {},
    }
    floors[key] = fresh
    return fresh
end

local function pushRecentSpeaker(list, speakerID)
    if speakerID == nil then return end
    local sid = tostring(speakerID)
    for i = #list, 1, -1 do
        if list[i] == sid then table.remove(list, i) end
    end
    list[#list + 1] = sid
    while #list > Floor.MAX_RECENT_SPEAKERS do
        table.remove(list, 1)
    end
end

local function isHigh(val)
    if val == "high" then return true end
    local n = tonumber(val)
    return n ~= nil and n >= 0.65
end

local function personalityOf(actor)
    if type(actor) == "table" and type(actor.personality) == "table" then
        return actor.personality
    end
    return {}
end

local function relBetween(actor, target)
    if type(actor) ~= "table" or type(target) ~= "table" then return {} end
    local rels = type(actor.relationships) == "table" and actor.relationships or nil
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

local function isExcluded(addressing, pid)
    if type(addressing) ~= "table" then return false end
    local excl = addressing.excludedIDs or addressing.excludeIDs
    if type(excl) ~= "table" then return false end
    for i = 1, #excl do
        if tostring(excl[i]) == pid then return true end
    end
    return excl[pid] == true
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

function Floor.Get(groupID)
    return floors[tostring(groupID or "default")]
end

function Floor.RecordTurn(groupID, turn)
    turn = type(turn) == "table" and turn or {}
    local f = touchFloor(groupID)
    f.turnCount = f.turnCount + 1
    f.lastSpeakerID = turn.speakerID
    f.lastSpeakerName = turn.speakerName or (turn.speakerID and tostring(turn.speakerID) or nil)
    f.lastSpeakerIsNPC = turn.speakerIsPlayer ~= true and turn.speakerID ~= nil
    f.lastAddresseeID = turn.addresseeID
    f.lastIntent = turn.intent
    f.lastAction = turn.action
    f.lastSubject = turn.subject
    f.lastTopic = turn.topic
    f.lastOutcome = turn.outcome
    f.lastMood = turn.moodPrimary or "calm"
    local heat = tonumber(turn.heat)
    if heat == nil then
        local intentUp = string.upper(tostring(turn.intent or ""))
        if intentUp == "INSULT" or intentUp == "THREATEN" or intentUp == "HOSTILE_REMARK" or intentUp == "HATE_SPEECH" then
            heat = 35
        else
            heat = math.max(0, (tonumber(f.lastHeat) or 0) - 10)
        end
    end
    f.lastHeat = math.max(0, math.min(100, heat))
    f.lastSpeakerAnnoyed = turn.npcAnnoyed == true
    f.lastSpeakerFedUp = turn.npcFedUp == true
    f.lastSpeakerInjured = turn.speakerInjured == true
    f.lastWasInterjection = turn.isInterjection == true
    if turn.speakerID ~= nil then
        local sid = tostring(turn.speakerID)
        f.spokeCounts[sid] = (f.spokeCounts[sid] or 0) + 1
    end
    pushRecentSpeaker(f.recentSpeakers, turn.speakerID)
    f.history[#f.history + 1] = {
        speakerID = turn.speakerID,
        speakerName = f.lastSpeakerName,
        intent = turn.intent,
        action = turn.action,
        subject = turn.subject,
        outcome = turn.outcome,
        heat = f.lastHeat,
        isInterjection = f.lastWasInterjection,
    }
    while #f.history > Floor.MAX_HISTORY do
        table.remove(f.history, 1)
    end
    return f
end

local function defaultIsRedundant(action, orderKind)
    if type(action) ~= "string" or action == "" or type(orderKind) ~= "string" then return false end
    local a = string.lower(action)
    local o = string.lower(orderKind)
    if o == "" or o == "none" then return false end
    return a == o
end

local function scoreCandidate(p, turn, addressing, floor, isRedundantFn, participantCount)
    if type(p) ~= "table" or p.id == nil or p.alive == false or p.isPlayer == true then return -1 end
    local pid = tostring(p.id)
    if isExcluded(addressing, pid) then return -1 end

    local score = 10
    local action = string.upper(tostring(turn.action or ""))
    local subject = string.upper(tostring(turn.subject or ""))
    local orderKind = string.lower(tostring(p.orderKind or "none"))
    local pers = personalityOf(p)

    if addressing and addressing.vocative and tostring(addressing.targetID or "") == pid then
        score = score + 60
    elseif addressing and addressing.implicitTargetID and tostring(addressing.implicitTargetID) == pid then
        score = score + 20
    elseif floor and floor.lastSpeakerID and tostring(floor.lastSpeakerID) == pid then
        score = score + 12
    end

    if action ~= "" then
        local fn = (type(isRedundantFn) == "function") and isRedundantFn or defaultIsRedundant
        local redundant = fn(action, orderKind) == true
        score = score + (redundant and 4 or 25)
    end

    if subject == "HEALTH" or subject == "WELLBEING" or subject == "MEDICAL" then
        if p.isInjured == true or p.moodInPain == true or p.moodTired == true then
            score = score + 25
        end
    end

    if p.socialStyle == "friendly" or p.moodCheerful == true or isHigh(pers.sociability) then
        score = score + 4
    elseif p.socialStyle == "withdrawn" then
        score = score - 4
    end

    if floor and participantCount > 2 then
        local spokeCount = (floor.spokeCounts and floor.spokeCounts[pid]) or 0
        if spokeCount > 0 then
            score = score - math.min(20, spokeCount * 5)
        end
    end

    return score
end

function Floor.PickInterjection(groupID, participants, primaryTurn, opts)
    opts = type(opts) == "table" and opts or {}
    primaryTurn = type(primaryTurn) == "table" and primaryTurn or {}
    -- Strict 1-hop cap: never chain an interjection onto another interjection.
    if primaryTurn.isInterjection == true then return nil end
    if type(participants) ~= "table" or #participants < 2 then return nil end

    local speakerID = tostring(primaryTurn.speakerID or "")
    local speakerObj = nil
    for i = 1, math.min(#participants, Floor.MAX_PARTICIPANTS) do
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
    local cap = math.min(#participants, Floor.MAX_PARTICIPANTS)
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

            if heat >= 20 and speakerBP >= 3 then
                kind = "back_up"; s = 60
            elseif heat >= 20 and side and (isHigh(pers.loyalty) or isHigh(pers.bravery)) then
                kind = "back_up"; s = 45
            elseif primaryTurn.npcFedUp == true or primaryTurn.npcAnnoyed == true then
                if p.socialStyle == "friendly" or p.socialStyle == "supportive" or isHigh(pers.compassion) then
                    kind = "calm_down"; s = 35
                elseif side then
                    kind = "back_up"; s = 28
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
            end
        end
    end

    if not bestActor then return nil end
    local floorSpeakerName = primaryTurn.speakerName or speakerID
    local tokens = { ["floor.speaker_name"] = floorSpeakerName }
    return {
        id = bestActor.id,
        actor = bestActor,
        actorID = bestActor.id,
        kind = bestKind,
        sideWithPrimary = bestSide,
        sideWithSpeaker = bestSide,
        context = {
            groupSize = cap,
            groupBroadcast = primaryTurn.groupBroadcast == true,
            floorSpeakerIsNPC = primaryTurn.speakerIsPlayer ~= true,
            floorInterjectionKind = bestKind,
            interjectionKind = bestKind,
            floorSideWithSpeaker = bestSide,
            floorSpeakerAnnoyed = primaryTurn.npcAnnoyed == true or primaryTurn.npcFedUp == true,
            floorSpeakerInjured = primaryTurn.speakerInjured == true,
            injured = primaryTurn.speakerInjured == true,
            tokens = tokens,
        },
        tokens = tokens,
    }
end

function Floor.ResolveTurn(groupID, participants, turn, addressing, opts)
    opts = type(opts) == "table" and opts or {}
    turn = type(turn) == "table" and turn or {}
    participants = type(participants) == "table" and participants or {}
    addressing = addressing or turn.addressing or nil
    local floor = Floor.Get(groupID)
    local cap = math.min(#participants, Floor.MAX_PARTICIPANTS)
    local scope = (addressing and addressing.scope == "GROUP_EXCEPT") and "group_except"
        or ((addressing and addressing.broadcast) and "group"
        or ((addressing and addressing.vocative) and "single" or "default"))

    local best, bestScore = nil, -1
    local commandTargetIDs = {}
    local action = string.upper(tostring(turn.action or ""))
    local isRedundantFn = opts.isRedundantFn

    for i = 1, cap do
        local p = participants[i]
        if type(p) == "table" and p.id ~= nil and p.alive ~= false and p.isPlayer ~= true then
            local pid = tostring(p.id)
            local excluded = isExcluded(addressing, pid)
            if not excluded then
                local s = scoreCandidate(p, turn, addressing, floor, isRedundantFn, cap)
                if s > bestScore then
                    bestScore = s
                    best = p
                end
                if scope == "group" or scope == "group_except" then
                    local fn = (type(isRedundantFn) == "function") and isRedundantFn or defaultIsRedundant
                    if action == "" or not fn(action, p.orderKind) then
                        commandTargetIDs[#commandTargetIDs + 1] = p.id
                    end
                elseif scope == "single" and addressing and tostring(addressing.targetID or "") == pid then
                    commandTargetIDs[#commandTargetIDs + 1] = p.id
                end
            end
        end
    end

    if #commandTargetIDs == 0 and best then
        commandTargetIDs[1] = best.id
    end

    local interjector = nil
    if best and cap >= 2 and opts.allowInterjection ~= false then
        interjector = Floor.PickInterjection(groupID, participants, {
            speakerID = best.id,
            speakerName = best.name or best.fullName,
            speakerIsPlayer = false,
            groupBroadcast = (scope == "group" or scope == "group_except"),
            npcAnnoyed = best.npcAnnoyed == true,
            npcFedUp = best.npcFedUp == true,
            speakerInjured = best.isInjured == true,
            moodPrimary = best.moodPrimary,
            intent = turn.intent,
            heat = turn.heat,
            outcome = turn.outcome,
            isInterjection = false,
        }, opts)
    end

    return {
        scope = scope,
        primary = best,
        primaryID = best and best.id or nil,
        commandTargetIDs = commandTargetIDs,
        executors = commandTargetIDs,
        interjector = interjector,
        interjection = interjector,
    }
end

function Floor.SelectResponders(groupID, participants, turn, opts)
    opts = type(opts) == "table" and opts or {}
    turn = type(turn) == "table" and turn or {}
    return Floor.ResolveTurn(groupID, participants, turn, opts.addressing or turn.addressing, opts)
end

function Floor.Reset()
    floors = {}
    ringKeys = {}
    ringHead = 1
end

return Floor
