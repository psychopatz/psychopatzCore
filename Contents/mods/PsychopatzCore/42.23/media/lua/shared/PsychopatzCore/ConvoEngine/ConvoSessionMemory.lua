-- ConvoEngine: hand-written
-- Lightweight 3-tier conversational memory for PsychopatzCore.ConvoEngine.ConvoSession:
--   Tier 1: RAM-only working memory (wraps DialogueState + 1-deep Facade pivot stack + stances).
--   Tier 2: RAM-only episodic ring buffer + sparse 8-field ConversationGist (MAX_TRACKED_ACTORS = 128).
--   Tier 3: Consolidated significant grievances / good deeds written to PsychopatzSocial.memoryBank.
-- Kahlua2 / Lua 5.1 safe.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local RingCache = require "PsychopatzCore/Collections/PC_RingCache"
local DialogueState = PsychopatzCore.ConvoEngine.DialogueState
    or require "PsychopatzCore/ConvoEngine/DialogueState"
local WorkingMemory = (PsychopatzCore.ConvoEngine.NLU and PsychopatzCore.ConvoEngine.NLU.WorkingMemory)
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory"
local attachGist = require "PsychopatzCore/ConvoEngine/ConvoSessionMemory_Gist"

local Memory = PsychopatzCore.ConvoEngine.ConvoSessionMemory or {}
PsychopatzCore.ConvoEngine.ConvoSessionMemory = Memory
PsychopatzCore.ConvoEngine.SessionMemory = Memory

Memory.VERSION = 2
Memory.MAX_EPISODIC_PER_ACTOR = 6
Memory.MAX_TRACKED_ACTORS = 128

Memory._actorCache = Memory._actorCache or RingCache.NewMap(Memory.MAX_TRACKED_ACTORS)
Memory._episodicByActor = Memory._actorCache.map

local function cleanStr(value, maxLen)
    if value == nil then return nil end
    local s = tostring(value)
    if s == "" then return nil end
    maxLen = tonumber(maxLen) or 96
    if #s > maxLen then s = string.sub(s, 1, maxLen) end
    return s
end

-- Tier 1: Create per-session working memory wrapping DialogueState.
function Memory.NewWorking(spec)
    spec = type(spec) == "table" and spec or {}
    local state = DialogueState.New({
        currentTopic = spec.topic,
        scene = { location = cleanStr(spec.location, 96) },
        world = type(spec.world) == "table" and spec.world or {},
    })
    return {
        state = state,
        lastLocation = cleanStr(spec.location, 96),
        lastSpeakerID = nil,
        lastObject = cleanStr(spec.subject or spec.topic, 96),
        lastPerson = nil,
        stancesByActor = {},
        suspended = nil,
        turnHistory = {},
        _turnHead = 0,
        workingMemory = WorkingMemory.New(),
    }
end

function Memory.RecordTurn(working, turn)
    if type(working) ~= "table" or type(turn) ~= "table" then return end
    working.lastSpeakerID = cleanStr(turn.speakerID, 128) or working.lastSpeakerID
    if turn.targetID then working.lastPerson = cleanStr(turn.targetID, 128) end
    if turn.location then
        working.lastLocation = cleanStr(turn.location, 96)
        if working.state and type(working.state.scene) == "table" then
            working.state.scene.location = working.lastLocation
        end
    end
    if turn.topic and working.state then
        if working.state.currentTopic and working.state.currentTopic ~= turn.topic then
            working.state.previousTopic = working.state.currentTopic
        end
        working.state.currentTopic = cleanStr(turn.topic, 64)
    end
    if turn.subject then working.lastObject = cleanStr(turn.subject, 96) end
    if turn.speakerID and turn.stance then
        working.stancesByActor[tostring(turn.speakerID)] = tostring(turn.stance)
    end
    if working.state then
        working.state.lastIntent = turn.intent or working.state.lastIntent
        working.state.lastEvent = {
            speaker = turn.speakerID, recipient = turn.targetID, target = turn.targetID,
            object = turn.object or turn.subject or turn.topic,
            intent = turn.intent, topic = turn.topic,
        }
    end
    local hist = working.turnHistory
    local entry = {
        speakerID = working.lastSpeakerID, nodeID = cleanStr(turn.nodeID, 64),
        intent = cleanStr(turn.intent, 48), stance = cleanStr(turn.stance, 32),
        topic = cleanStr(turn.topic, 64),
    }
    if #hist < 12 then
        hist[#hist + 1] = entry
        working._turnHead = #hist
    else
        local nextSlot = ((tonumber(working._turnHead) or 0) % 12) + 1
        hist[nextSlot] = entry
        working._turnHead = nextSlot
    end
    if type(working.workingMemory) == "table" then
        WorkingMemory.RecordTurn(working.workingMemory, {
            intent = turn.intent, branch = turn.branch, topic = turn.topic,
            peerID = turn.peerID or turn.targetID, peerName = turn.peerName,
            item = turn.item, place = turn.location,
        })
    end
end

function Memory.Suspend(working, frame)
    if type(working) ~= "table" or type(frame) ~= "table" then return false end
    working.suspended = {
        storyID = cleanStr(frame.storyID, 128), nodeID = cleanStr(frame.nodeID, 64),
        topic = cleanStr(frame.topic, 64), subject = cleanStr(frame.subject, 64),
    }
    return true
end

function Memory.PeekSuspended(working) return type(working) == "table" and working.suspended or nil end

function Memory.PopSuspended(working)
    if type(working) ~= "table" then return nil end
    local frame = working.suspended
    working.suspended = nil
    return frame
end

function Memory.AbandonSuspended(working)
    if type(working) == "table" then working.suspended = nil end
end

-- Tier 2: Compact O(1) episodic ring buffer per actor (RAM-only).
function Memory.RecordEpisode(actorID, summary)
    actorID = cleanStr(actorID, 128)
    if not actorID or type(summary) ~= "table" then return false end
    local ring = Memory._actorCache:Get(actorID)
    if not ring then
        ring = RingCache.NewList(Memory.MAX_EPISODIC_PER_ACTOR)
        Memory._actorCache:Put(actorID, ring)
    end
    ring:Push({
        storyID = cleanStr(summary.storyID, 128), topic = cleanStr(summary.topic, 64),
        outcome = cleanStr(summary.outcome, 48), stance = cleanStr(summary.stance, 32),
        location = cleanStr(summary.location, 96), atHours = tonumber(summary.atHours) or 0,
    })
    return true
end

function Memory.GetRecentEpisodes(actorID)
    actorID = cleanStr(actorID, 128)
    if not actorID then return {} end
    local ring = Memory._actorCache:Get(actorID)
    return ring and ring:ToArray() or {}
end

function Memory.HasRecentlyDiscussed(actorID, topic, nowHours, maxAgeHours)
    topic = cleanStr(topic, 64)
    if not topic then return false, nil end
    local list = Memory.GetRecentEpisodes(actorID)
    local nowH, maxAge = tonumber(nowHours) or 0, tonumber(maxAgeHours) or 6
    for i = #list, 1, -1 do
        local ep = list[i]
        if ep.topic == topic and (nowH <= 0 or ep.atHours <= 0 or (nowH - ep.atHours) <= maxAge) then
            return true, ep
        end
    end
    return false, nil
end

attachGist(Memory)

function Memory.ResetAll()
    Memory._actorCache:Clear()
    Memory._episodicByActor = Memory._actorCache.map
    if type(Memory.ResetGists) == "function" then
        Memory.ResetGists()
    else
        Memory._gists = {}
        Memory._gistOrder = {}
    end
end

return Memory
