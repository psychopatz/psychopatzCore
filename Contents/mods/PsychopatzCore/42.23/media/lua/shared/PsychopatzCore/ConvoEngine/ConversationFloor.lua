-- Unified N-Actor ConversationFloor for PsychopatzCore.
-- Bounded 32-floor / 8-turn ring, primary responder scoring, command
-- non-redundancy, and strict 1-hop bystander interjections (delegated to
-- ConversationFloor_Interjections.lua).
--
-- Zero OnTick polling, zero persisted bytes, Kahlua2-safe Lua 5.1.

local Interjections = require "PsychopatzCore/ConvoEngine/ConversationFloor_Interjections"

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

local function isExcluded(addressing, pid)
    if type(addressing) ~= "table" then return false end
    local excl = addressing.excludedIDs or addressing.excludeIDs
    if type(excl) ~= "table" then return false end
    for i = 1, #excl do
        if tostring(excl[i]) == pid then return true end
    end
    return excl[pid] == true
end

local function defaultIsRedundant(action, orderKind)
    if type(action) ~= "string" or action == "" or type(orderKind) ~= "string" then return false end
    local a = string.lower(action)
    local o = string.lower(orderKind)
    if o == "" or o == "none" then return false end
    return a == o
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

local function scoreCandidate(p, turn, addressing, floor, isRedundantFn, participantCount)
    if type(p) ~= "table" or p.id == nil or p.alive == false or p.isPlayer == true then return -1 end
    local pid = tostring(p.id)
    if isExcluded(addressing, pid) then return -1 end

    local score = 10
    local action = string.upper(tostring(turn.action or ""))
    local subject = string.upper(tostring(turn.subject or ""))
    local orderKind = string.lower(tostring(p.orderKind or "none"))
    local pers = Interjections.PersonalityOf(p)

    if addressing and addressing.vocative and tostring(addressing.targetID or "") == pid then
        score = score + 60
    elseif addressing and addressing.implicitTargetID and tostring(addressing.implicitTargetID) == pid then
        score = score + 20
    elseif floor and floor.lastSpeakerID and tostring(floor.lastSpeakerID) == pid then
        score = score + 12
    end

    if action ~= "" then
        local fn = (type(isRedundantFn) == "function") and isRedundantFn or defaultIsRedundant
        score = score + (fn(action, orderKind) == true and 4 or 25)
    end

    if subject == "HEALTH" or subject == "WELLBEING" or subject == "MEDICAL" then
        if p.isInjured == true or p.moodInPain == true or p.moodTired == true then
            score = score + 25
        end
    end

    if p.socialStyle == "friendly" or p.moodCheerful == true or Interjections.IsHigh(pers.sociability) then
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
    return Interjections.Pick(Floor, groupID, participants, primaryTurn, opts)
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
            if not isExcluded(addressing, pid) then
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
