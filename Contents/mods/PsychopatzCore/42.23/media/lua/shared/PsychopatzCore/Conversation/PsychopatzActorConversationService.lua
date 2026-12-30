-- Portable offline actor conversation service.
--
-- This is an orchestration boundary over the existing semantic parser,
-- candidate matcher, DialogueRouter and DialogueState. It owns no grammar,
-- translation catalog, LLM client, or gameplay store.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Conversation = PsychopatzCore.Conversation
local Service = Conversation.ActorService or {}
Conversation.ActorService = Service

local Semantics = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
local Router = require "PsychopatzCore/ConvoEngine/DialogueRouter"
local Turn = require "PsychopatzCore/ConvoEngine/DialogueTurn"
local State = require "PsychopatzCore/ConvoEngine/DialogueState"
local IR = Semantics.IR
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local Knowledge = require "PsychopatzCore/Actors/PsychopatzActorKnowledge"

Service.VERSION = 1
Service.MAX_TURNS = 64
Service.MAX_CAPABILITIES = 32

local function tableValue(value)
    return type(value) == "table" and value or {}
end

local function copy(value, seen, depth)
    if type(value) ~= "table" then return value end
    depth = (depth or 0) + 1
    if depth > 16 then return nil end
    seen = seen or {}
    if seen[value] then return seen[value] end
    local output = {}
    seen[value] = output
    for key, item in pairs(value) do
        output[key] = copy(item, seen, depth)
    end
    return output
end

local function actorID(actor)
    return actor and tostring(actor.actorId or actor.id or "") or ""
end

local function actorContext(actor, context)
    local output = copy(tableValue(context))
    -- Preserve mutable conversation WorkingMemory across turns (never discard writes onto a copy).
    if type(context) == "table" and type(context.workingMemory) == "table" then
        output.workingMemory = context.workingMemory
    end
    output.actor = {
        actorId = actorID(actor),
        identity = copy(actor and actor.identity),
        persona = copy(actor and actor.persona),
        personality = copy(actor and actor.social
            and actor.social.personality),
        relationships = copy(actor and actor.social
            and actor.social.relationships),
        providerLease = copy(actor and actor.providerLease),
    }
    local target = output.targetKey or output.playerKey or output.speakerKey
    if target and actor and actor.social and actor.social.relationships then
        local Social = PsychopatzCore and PsychopatzCore.Actors and PsychopatzCore.Actors.Social
        local rel = Social and Social.Get and Social.Get(actor.social, target)
            or actor.social.relationships[target]
        if rel then
            output.actor.relationship = copy(rel)
        end
    end
    return output
end

local function normalizeCapabilities(caps)
    if type(caps) ~= "table" then return nil end
    local set = {}
    for k, v in pairs(caps) do
        if type(k) == "string" and v == true then
            set[k] = true
        elseif type(v) == "string" then
            set[v] = true
        end
    end
    return set
end

local function intersectCapabilities(effectiveCaps, optionCaps)
    if effectiveCaps == nil then
        return optionCaps
    end
    if optionCaps == nil then
        return effectiveCaps
    end
    local result = {}
    for cap, _ in pairs(effectiveCaps) do
        if optionCaps[cap] == true then
            result[cap] = true
        end
    end
    return result
end

local function cleanParticipantName(value)
    if type(value) ~= "string" then return nil end
    local trimmed = (value:gsub("^%s+", ""):gsub("%s+$", ""))
    if trimmed == "" then return nil end
    local lower = string.lower(trimmed)
    if lower == "stranger" or lower == "unknown" or lower == "survivor" then
        return nil
    end
    return trimmed
end

local function fallbackActorParticipants(effectiveContext)
    if type(effectiveContext) ~= "table" then return nil end
    local existing = effectiveContext.groupParticipants
    if type(existing) == "table" and #existing > 0 then
        return existing
    end
    local actor = type(effectiveContext.actor) == "table"
        and effectiveContext.actor or nil
    local identity = actor and type(actor.identity) == "table"
        and actor.identity or nil
    local id = (actor and actor.actorId) or effectiveContext.npcID
    if not id or tostring(id) == "" then return nil end
    local fullName = cleanParticipantName(
        (identity and (identity.fullName or identity.displayName))
            or effectiveContext.npcFullName
    )
    local name = cleanParticipantName(
        (identity and identity.name) or effectiveContext.npcName
    ) or fullName
    local forename = cleanParticipantName(
        (identity and (identity.forename or identity.firstName))
            or effectiveContext.npcFirstName
    )
    local nickname = cleanParticipantName(
        (identity and identity.nickname) or effectiveContext.npcNickname
    )
    if not fullName and not name and not forename and not nickname then
        return nil
    end
    return {
        {
            id = tostring(id),
            fullName = fullName,
            name = name,
            forename = forename,
            firstName = forename,
            nickname = nickname,
        },
    }
end

local function buildEffectiveOptions(effectiveContext, options)
    local effOptions = copy(tableValue(options))
    local effectiveCaps = normalizeCapabilities(effectiveContext and effectiveContext.capabilities)
    if effectiveCaps ~= nil then
        local optionCaps = normalizeCapabilities(options and options.capabilities)
        effOptions.capabilities = intersectCapabilities(effectiveCaps, optionCaps)
    end
    if effOptions.groupParticipants == nil then
        local participants = fallbackActorParticipants(effectiveContext)
        if participants then
            effOptions.groupParticipants = participants
        end
    end
    effOptions.context = effectiveContext
    return effOptions
end

local function responseFrom(decision)
    local response = decision and decision.response
    if type(response) ~= "table" then return nil end
    return copy(response)
end

local function responseText(self, response, context, options)
    if type(response) ~= "table" then return nil end
    if response.text ~= nil then return tostring(response.text) end
    local key = response.key or response.translationKey
    local fallback = response.fallback or response.default
    if type(self.localize) == "function" and key then
        local ok, value = pcall(
            self.localize,
            key,
            copy(response.args or response.translationArgs),
            options.language,
            fallback,
            context
        )
        if ok and value ~= nil then return tostring(value) end
    end
    return fallback and tostring(fallback) or nil
end

local function buildResponse(self, result, context, options)
    local response = self.responsePlanner
        and self.responsePlanner(
            self.actor,
            result,
            self.router.state,
            context,
            options
        )
        or responseFrom(result and result.decision)
    if type(response) ~= "table" then return nil end
    response.text = responseText(self, response, context, options)
    response.actorID = actorID(self.actor)
    response.language = options.language
    return response
end

local function processPart(self, text, context, options, index)
    local result = self.router:Process(text, context, options)
    result.turnPart = index
    return result
end

function Service.New(spec)
    spec = tableValue(spec)
    if type(spec.actor) ~= "table" then return nil, "actor_required" end
    local parser = Semantics.Parser
    -- Adopters that already own a production router may inject that router
    -- here.  This keeps the Core service as the shared actor boundary while
    -- allowing an adopter to retain its existing response/effect lifecycle.
    -- A missing router keeps the standalone Core-only path unchanged.
    local router = spec.router
    if type(router) ~= "table"
        or type(router.Process) ~= "function"
    then
        router = Router.New({
            state = spec.state,
            stateSpec = spec.stateSpec,
            parser = spec.parser or parser.Parse,
            candidateParser = spec.candidateParser or parser.ParseCandidates,
            candidateSelector = spec.candidateSelector,
            contextResolver = spec.contextResolver,
            policy = spec.policy,
            decide = spec.decide,
            context = spec.context,
            options = spec.options,
        })
    end
    local self = setmetatable({
        version = Service.VERSION,
        actor = spec.actor,
        router = router,
        localize = spec.localize,
        responsePlanner = spec.responsePlanner,
        knowledgeReader = spec.knowledgeReader,
        authority = spec.authority or "server",
        capabilities = {},
        capabilityCount = 0,
        turnCount = 0,
        conversationID = spec.conversationID,
    }, { __index = Service })
    return self
end

-- Shared parser boundary for adopters that need Core's bounded compound-turn
-- semantics while retaining their own presentation and effect pipeline.
function Service:ParseTurn(text, options)
    options = tableValue(options)
    local parseOptions = copy(self.router.options or {})
    for key, value in pairs(options) do parseOptions[key] = value end
    if parseOptions.capabilities == nil and parseOptions.context and parseOptions.context.capabilities then
        parseOptions.capabilities = normalizeCapabilities(parseOptions.context.capabilities)
    end
    return Turn.Parse(
        text,
        function(clause, clauseOptions)
            return self.router:ParseCandidates(clause, clauseOptions)
        end,
        parseOptions
    )
end

function Service:Preview(text, context, options)
    local effectiveContext = actorContext(self.actor, context)
    local effectiveOptions = buildEffectiveOptions(effectiveContext, options)
    return self.router:Preview(text, effectiveContext, effectiveOptions)
end

function Service:ProcessIR(ir, context, options)
    local effectiveContext = actorContext(self.actor, context)
    local effectiveOptions = buildEffectiveOptions(effectiveContext, options)
    return self.router:ProcessIR(ir, effectiveContext, effectiveOptions)
end

function Service:Process(text, context, options)
    local effectiveContext = actorContext(self.actor, context)
    local effectiveOptions = buildEffectiveOptions(effectiveContext, options)
    return self.router:Process(text, effectiveContext, effectiveOptions)
end

function Service:ObserveResult(result)
    self.lastResult = copy(result)
    self.turnCount = math.min(Service.MAX_TURNS, self.turnCount + 1)
    return self.lastResult
end

function Service:RegisterCapability(capabilityID, handler, metadata)
    if not Util.isNamespacedKey(capabilityID) then
        return nil, "capability_id_invalid"
    end
    if type(handler) ~= "function" then return nil, "capability_handler_required" end
    if not self.capabilities[capabilityID]
        and self.capabilityCount >= Service.MAX_CAPABILITIES
    then return nil, "capability_limit" end
    if not self.capabilities[capabilityID] then self.capabilityCount = self.capabilityCount + 1 end
    self.capabilities[capabilityID] = {
        id = capabilityID,
        handler = handler,
        metadata = copy(metadata),
    }
    return copy(self.capabilities[capabilityID])
end

function Service:GetCapability(capabilityID)
    local capability = self.capabilities[capabilityID]
    return capability and {
        id = capability.id,
        metadata = copy(capability.metadata),
    } or nil
end

function Service:InvokeCapability(capabilityID, payload, context, authority)
    if authority ~= "server" then return nil, "server_authority_required" end
    local capability = self.capabilities[capabilityID]
    if not capability then return nil, "capability_not_registered" end
    local ok, result, reason = pcall(
        capability.handler,
        self.actor,
        copy(payload),
        actorContext(self.actor, context),
        self.router.state
    )
    if not ok then return nil, "capability_failed" end
    if result == nil and reason ~= nil then return nil, reason end
    return result, reason
end

function Service:GetKnowledge(playerKey, factID, authority)
    if authority ~= "server" then return nil, "server_authority_required" end
    if type(self.knowledgeReader) == "function" then
        local ok, value, reason = pcall(
            self.knowledgeReader,
            self.actor,
            playerKey,
            factID
        )
        if not ok then return nil, "knowledge_reader_failed" end
        return value, reason
    end
    local knowledge = self.actor and self.actor.knowledge
    if not knowledge then
        return nil, "knowledge_unavailable"
    end
    return Knowledge.Get(knowledge, playerKey, factID)
end

function Service:CollectActions(context, options)
    local effectiveContext = actorContext(self.actor, context)
    if Semantics and Semantics.CollectActions then
        return Semantics.CollectActions(effectiveContext, options)
    end
    return {}
end

function Service:Submit(text, context, options)
    options = tableValue(options)
    if type(text) ~= "string" or text == "" then
        return nil, "utterance_required"
    end
    local effectiveContext = actorContext(self.actor, context)
    local effectiveOptions = buildEffectiveOptions(effectiveContext, options)
    local parsed, parseReason = self:ParseTurn(text, effectiveOptions)
    if not parsed then return nil, parseReason end

    local results = {}
    local responses = {}
    if parsed.compound == true then
        for index, part in ipairs(parsed.parts or {}) do
            local result = processPart(
                self, part.text, effectiveContext, effectiveOptions, index
            )
            results[#results + 1] = result
            local response = buildResponse(
                self, result, effectiveContext, effectiveOptions
            )
            if response then responses[#responses + 1] = response end
        end
    else
        local result = processPart(
            self, tostring(parsed.rawText or text), effectiveContext, effectiveOptions, 1
        )
        results[1] = result
        local response = buildResponse(
            self, result, effectiveContext, effectiveOptions
        )
        if response then responses[1] = response end
    end
    self:ObserveResult({
        actorID = actorID(self.actor),
        rawText = text,
        parts = results,
        responses = responses,
    })
    local actions = nil
    if options.collectActions == true then
        actions = self:CollectActions(effectiveContext, effectiveOptions)
    end
    return {
        schemaVersion = Service.VERSION,
        kind = "actor_conversation_result",
        actorID = actorID(self.actor),
        accepted = true,
        rawText = text,
        parseReason = parseReason,
        compound = parsed.compound == true,
        parts = results,
        responses = responses,
        actions = actions,
        pendingQuestion = copy(self.router.state.pendingQuestion),
        pendingRequest = copy(self.router.state.pendingRequest),
        state = self.router:Snapshot(),
        turnCount = self.turnCount,
    }
end

function Service:Snapshot()
    return {
        schemaVersion = Service.VERSION,
        actorID = actorID(self.actor),
        conversationID = self.conversationID,
        turnCount = self.turnCount,
        state = self.router:Snapshot(),
    }
end

-- Restore only the bounded conversational state snapshot emitted by this
-- service.  Provider handoff callers must re-authorize the new channel and
-- bind the restored state to the same actor ID before invoking this method.
function Service:Restore(snapshot)
    if type(snapshot) ~= "table"
        or tonumber(snapshot.schemaVersion) ~= Service.VERSION
    then return nil, "conversation_snapshot_invalid" end
    if tostring(snapshot.actorID or "") ~= actorID(self.actor) then
        return nil, "conversation_actor_mismatch"
    end
    local stateSnapshot = snapshot.state
    if type(stateSnapshot) ~= "table" then
        return nil, "conversation_state_missing"
    end
    local restored = State.New(stateSnapshot)
    if not restored then return nil, "conversation_state_invalid" end
    if not self.router or type(self.router.SetState) ~= "function" then
        return nil, "conversation_state_unsupported"
    end
    local accepted, reason = self.router:SetState(restored)
    if accepted == false then return nil, reason end
    self.turnCount = math.max(0, math.min(Service.MAX_TURNS,
        math.floor(tonumber(snapshot.turnCount) or 0)))
    if snapshot.conversationID ~= nil then
        self.conversationID = tostring(snapshot.conversationID)
    end
    return self:Snapshot()
end

function Service:Reset(keepParticipants)
    self.router.state:Reset(keepParticipants == true)
    self.router.lastResult = nil
    self.router.lastCandidateSet = nil
    self.router.lastCandidateDiagnostics = nil
    self.turnCount = 0
    return self:Snapshot()
end

return Service
