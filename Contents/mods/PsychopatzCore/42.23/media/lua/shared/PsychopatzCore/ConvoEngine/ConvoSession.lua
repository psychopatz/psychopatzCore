-- ConvoEngine: hand-written
-- Unified, actor-agnostic multi-actor conversation session runtime for PsychopatzCore.
-- Kahlua2 / Lua 5.1 safe.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Dialogue = PsychopatzCore.ConvoEngine.Dialogue
    or require "PsychopatzCore/ConvoEngine/Dialogue"
local DialogueStories = PsychopatzCore.ConvoEngine.DialogueStories
    or require "PsychopatzCore/ConvoEngine/DialogueStories"
local SessionMemory = PsychopatzCore.ConvoEngine.ConvoSessionMemory
    or require "PsychopatzCore/ConvoEngine/ConvoSessionMemory"
local SessionNLP = PsychopatzCore.ConvoEngine.ConvoSessionNLP
    or require "PsychopatzCore/ConvoEngine/ConvoSessionNLP"

local ConvoSession = PsychopatzCore.ConvoEngine.ConvoSession or {}
PsychopatzCore.ConvoEngine.ConvoSession = ConvoSession
local Internal = ConvoSession.Internal or {}
ConvoSession.Internal = Internal
Internal.Methods = Internal.Methods or {}

ConvoSession.VERSION = 2
ConvoSession.MAX_PARTICIPANTS = 6
ConvoSession.DEFAULT_AMBIENT_MAX_TURNS = 6
ConvoSession.RECENCY_PENALTY_LAST = 0.25
ConvoSession.RECENCY_PENALTY_PRIOR = 0.12
ConvoSession.STANCE_CONTRAST_BONUS = 0.10

local _seq = 0

require "PsychopatzCore/ConvoEngine/ConvoSession_Support"
require "PsychopatzCore/ConvoEngine/ConvoSession_Turns"
require "PsychopatzCore/ConvoEngine/ConvoSession_Choice"

local copyShallow = Internal.CopyShallow
local buildParticipantMap = Internal.BuildParticipantMap
local _mt = { __index = Internal.Methods }

function ConvoSession.Open(spec)
    spec = type(spec) == "table" and spec or {}
    local storyID = tostring(spec.storyID or "")
    if storyID == "" then return nil, "story_id_required" end

    local storiesMod = (PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.DialogueStories) or DialogueStories
    local story = storiesMod and type(storiesMod.Get) == "function" and storiesMod.Get(storyID) or nil
    if type(story) ~= "table" or type(story.choices) ~= "table" then
        return nil, "story_not_found:" .. storyID
    end

    local byID, order = buildParticipantMap(spec.participants)
    if #order < 1 then return nil, "participants_required" end

    _seq = _seq + 1
    local mode = (spec.mode == "encounter") and "encounter" or "ambient_circle"

    local working = SessionMemory.NewWorking({
        topic = spec.topic or storyID,
        subject = spec.subject,
        location = spec.location or (type(spec.tokens) == "table" and spec.tokens["scene.location"]),
        world = spec.world,
    })

    local session = {
        id = tostring(spec.id or ("convo_session:" .. tostring(_seq))),
        storyID = storyID,
        nodeID = "start",
        mode = mode,
        status = "active",
        participants = byID,
        participantOrder = order,
        initiatorID = tostring(spec.initiatorID or order[1]),
        waitForActorID = spec.waitForActorID and tostring(spec.waitForActorID) or nil,
        timeoutMs = tonumber(spec.timeoutMs) or nil,
        maxTurns = tonumber(spec.maxTurns)
            or (mode == "ambient_circle" and ConvoSession.DEFAULT_AMBIENT_MAX_TURNS or 16),
        turnCount = 0,
        topic = tostring(spec.topic or storyID),
        subject = spec.subject and tostring(spec.subject) or nil,
        context = copyShallow(spec.context),
        tokens = copyShallow(spec.tokens),
        working = working,
        hooks = type(spec.hooks) == "table" and spec.hooks or {},
        lexicon = spec.lexicon,
        tokenFormatter = spec.tokenFormatter,
        _storiesMod = storiesMod,
        _story = story,
        _activeChoices = nil,
        _suspendedChoices = nil,
        nowHours = tonumber(spec.nowHours) or 0,
    }

    return setmetatable(session, _mt)
end

return ConvoSession
