require "PsychopatzCore/UI/Conversation/PsychopatzConversationHistory"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationText"
require "PsychopatzCore/Conversation/PsychopatzConversationMessage"
require "PsychopatzCore/Debug/PsychopatzDebugTrace"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Conversation = PsychopatzCore.Conversation
local History = Conversation.History
local Message = Conversation.Message
local Session = Conversation.Session or {}
Conversation.Session = Session
local I = Session.Internal or {}
Session.Internal = I

local okPerf, PerformancePipeline = pcall(require, "PsychopatzCore/Performance/PsychopatzPerformancePipeline")
if not okPerf or type(PerformancePipeline) ~= "table" then
    PerformancePipeline = nil
end
local DebugTrace = PsychopatzCore.DebugTrace

I.PerformancePipeline = PerformancePipeline
I.DebugTrace = DebugTrace

local function traceEnabled()
    return DebugTrace and DebugTrace.IsEnabled
        and DebugTrace.IsEnabled() == true
end

local function choiceDiagnostic(session, event, data)
    if not traceEnabled() or not DebugTrace
        or type(DebugTrace.Record) ~= "function"
    then
        return
    end
    data = type(data) == "table" and data or {}
    data.conversationID = session and session.conversationID or nil
    data.npcID = session and session.npcID or nil
    DebugTrace.Record({
        source = "PsychopatzCore",
        event = event,
        data = data,
    })
end

local function now()
    return getTimeInMillis and getTimeInMillis()
        or getTimestampMs and getTimestampMs()
        or (getGameTime and getGameTime()
            and getGameTime():getWorldAgeHours() * 3600000)
        or 0
end

local function isClosed(session)
    local view = session and session.view or nil
    return session and session.closed == true
        or view and (view.lifecycleFinished == true
            or view.closed == true or view.closing == true) or false
end

local function trimActiveMessages(session)
    local limit = tonumber(session and session.spec
        and session.spec.activeMessageLimit)
    local view = session and session.view or nil
    local history = view and view.historyPart or nil
    local messages = history and history.messages or nil
    if not limit or limit < 1 or type(messages) ~= "table" then return end
    limit = math.min(512, math.floor(limit))
    while #messages > limit do table.remove(messages, 1) end
end

local function evaluate(value, context, ...)
    if type(value) == "function" then return value(context, ...) end
    return value
end

I.traceEnabled = traceEnabled
I.choiceDiagnostic = choiceDiagnostic
I.now = now
I.isClosed = isClosed
I.trimActiveMessages = trimActiveMessages
I.evaluate = evaluate

function Session.New(view, spec)
    spec = spec or {}
    local context = spec.context or {}
    local persistHistory = spec.persistHistory ~= false
    local self = {
        view = view,
        spec = spec,
        namespace = spec.namespace or "default",
        npcID = spec.npcID or spec.id or "unknown",
        characterUUID = spec.characterUUID or "unbound",
        persistHistory = persistHistory,
        context = context,
        saveUUID = spec.saveUUID
            or (persistHistory and Message.GetSaveID() or "ephemeral"),
        conversationID = spec.conversationID or Message.NewID("conversation"),
        participants = spec.participants or {},
        sequence = 0,
        queue = {},
        busy = false,
        lastNpcMessageAt = nil,
        _afterResponseQueue = {},
        surfaceStack = {},
        presentedChoices = {},
    }
    setmetatable(self, { __index = Session })
    return self
end

function Session:loadHistory()
    local messages = self.persistHistory and History.Get(
        self.namespace, self.npcID, self.characterUUID
    ) or {}
    self.view.historyPart:setMessages(messages)
    return messages
end

function Session:start()
    self:loadHistory()
    self:syncRestingMood()
    self:enterNode(self.spec.start or "start", self.spec.suppressStartPrompt == true)
end

function Session:getNode(nodeID)
    local node = self.spec.nodes and self.spec.nodes[nodeID] or nil
    if type(node) == "function" then node = node(self.context, self) end
    return node
end

require "PsychopatzCore/UI/Conversation/PsychopatzConversationSession_BranchStack"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationSession_Messaging"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationSession_Flow"

return Session
