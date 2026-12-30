-- Generic semantic actor input for the Core conversation shell.
--
-- Integrations provide the actor-service factory, bounded context, and result
-- hook through spec.actorConversation. Core owns the widget lifecycle,
-- player-history append, response queue, and choice restoration so adopters do
-- not grow separate conversation UI implementations.

require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationMsgInput"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Conversation = PsychopatzCore.Conversation
local Input = Conversation.ActorInput or {}
Conversation.ActorInput = Input

Input.VERSION = 1
Input.MAX_INPUT_LENGTH = 4000

local function tableValue(value)
    return type(value) == "table" and value or {}
end

local function configFor(view)
    return tableValue(view and view.spec
        and view.spec.actorConversation)
end

local function invoke(callback, ...)
    if type(callback) ~= "function" then return true, nil end
    local ok, first, second, third = pcall(callback, ...)
    if not ok then return false, "callback_failed", tostring(first) end
    return true, first, second, third
end

local function interactive(view)
    if not view or not view.session then return false end
    if type(view.isConversationInteractive) == "function" then
        return view:isConversationInteractive() == true
    end
    return view.closed ~= true
        and view.closing ~= true
        and view.session.busy ~= true
end

local function textValue(value)
    return tostring(value or "")
end

local function isBlank(value)
    value = textValue(value)
    value = string.gsub(value, "%s+", "")
    return value == ""
end

local function serviceFor(view)
    local session = view and view.session or nil
    if not session then return nil, "conversation_unavailable" end
    if session.actorConversationService then
        return session.actorConversationService
    end

    local config = configFor(view)
    if type(config.createService) ~= "function" then
        return nil, "actor_service_factory_unavailable"
    end
    local ok, service, reason = invoke(config.createService, view)
    if not ok then return nil, reason end
    if type(service) ~= "table" then
        return nil, reason or "actor_service_unavailable"
    end
    session.actorConversationService = service
    return service
end

local function contextFor(view)
    local config = configFor(view)
    if type(config.buildContext) == "function" then
        local ok, context, reason = invoke(config.buildContext, view)
        if not ok then return nil, reason end
        return tableValue(context)
    end
    return tableValue(view and view.spec and view.spec.context)
end

local function optionsFor(view, value, part)
    local config = configFor(view)
    if type(config.buildOptions) == "function" then
        local ok, options, reason = invoke(
            config.buildOptions, view, value, part)
        if not ok then return nil, reason end
        return tableValue(options)
    end
    return {}
end

local function appendPlayerInput(view, value, result)
    local session = view and view.session or nil
    if not session or type(session.append) ~= "function" then
        return false, "conversation_session_unavailable"
    end
    local pipe = PsychopatzCore and PsychopatzCore.Performance and PsychopatzCore.Performance.Pipeline or nil
    local speechAct = type(result) == "table" and (
        result.speechAct
        or (type(result.ir) == "table" and result.ir.speechAct)
        or (type(result.parts) == "table" and result.parts.speechAct)
    ) or nil
    local pPerf = type(result) == "table" and (result.playerPerformance or result.performance) or nil
    local meta = {
        source = "actor_semantic_input",
        provenance = result and result.parts or nil,
    }
    if pPerf ~= nil or speechAct ~= nil then
        if pipe and type(pipe.BuildMessageMeta) == "function" then
            meta = pipe.BuildMessageMeta({
                performance = pPerf,
                speechAct = speechAct,
                provenance = type(result and result.parts) == "table" and result.parts or nil,
            }, session.context, { source = "actor_semantic_input" })
        else
            meta.performance = pPerf
            meta.provenance = type(meta.provenance) == "table" and meta.provenance or {}
            if speechAct ~= nil then meta.provenance.speechAct = speechAct end
        end
    end
    return session:append("player", value, meta) ~= nil
end

local function queueResponses(view, value, result, responses)
    local session = view and view.session or nil
    if not session then return false, "conversation_session_unavailable" end

    local pipe = PsychopatzCore and PsychopatzCore.Performance and PsychopatzCore.Performance.Pipeline or nil
    responses = type(responses) == "table" and responses or {}
    session.pendingChoices = session.currentNode
        and session.currentNode.choices or session.pendingChoices
    session.pendingNext = nil
    session.pendingClose = false
    session.pendingCloseReason = nil

    local queued = 0
    for _, response in ipairs(responses) do
        if response ~= nil then
            local extra = {
                source = "actor_semantic_response",
                input = value,
                actorID = result and result.actorID,
            }
            if type(response) == "table" then
                if response.speakerID ~= nil then
                    extra.speakerID = tostring(response.speakerID)
                    extra.actorID = extra.speakerID
                end
                if type(response.speakerName) == "string" and response.speakerName ~= "" then
                    extra.speakerName = response.speakerName
                end
            end
            local meta
            if pipe and type(pipe.BuildMessageMeta) == "function" then
                meta = pipe.BuildMessageMeta(type(response) == "table" and response or {}, session.context, extra)
            else
                meta = extra
                if type(response) == "table" then
                    if type(response.performance) == "table" then
                        meta.performance = response.performance
                    end
                    if type(response.portraitAnimation) == "string" and response.portraitAnimation ~= "" then
                        meta.portraitAnimation = response.portraitAnimation
                    end
                    if response.feeling ~= nil then meta.feeling = response.feeling end
                    if response.feelingIntensity ~= nil then meta.feelingIntensity = response.feelingIntensity end
                    if response.feelingFamily ~= nil then meta.feelingFamily = response.feelingFamily end
                end
            end
            session:queueMessage("npc", response, meta)
            queued = queued + 1
        end
    end
    if queued == 0 and type(session.finishPending) == "function" then
        session:finishPending()
    end
    return true, queued
end

local function isRemoteSpec(spec)
    if type(spec) ~= "table" then return false end
    if type(spec.channel) == "table" and spec.channel.isRemote == true then
        return true
    end
    return tostring(spec.surfaceProfile or "") == "radio"
        or tostring(spec.mode or "") == "radio"
end

local function hasMultipleTargetsFor(view)
    local spec = view and view.spec or nil
    if not spec or isRemoteSpec(spec) then return false end
    local config = tableValue(spec.actorConversation)
    local checker = config.hasMultipleTargets
    if checker == nil then checker = spec.hasMultipleTargets end
    if type(checker) == "function" then
        local ok, value = invoke(checker, view)
        return ok and value == true
    end
    if type(checker) == "boolean" then
        return checker == true
    end
    local hasHandler = type(spec.onPrevTarget) == "function"
        or type(spec.onNextTarget) == "function"
        or type(config.onPrevTarget) == "function"
        or type(config.onNextTarget) == "function"
    if not hasHandler then return false end
    if type(spec.squadMembers) == "table" and #spec.squadMembers >= 2 then
        return true
    end
    if type(spec.roster) == "table" and #spec.roster >= 2 then
        return true
    end
    return false
end

function Input.GetService(view)
    return serviceFor(view)
end

function Input.GetState(view)
    if not view then
        return {
            visible = false,
            enabled = false,
            statusText = "",
            hasMultipleTargets = false,
        }
    end
    local session = view.session
    local hasMultiple = hasMultipleTargetsFor(view)
    if not session then
        return {
            visible = true,
            enabled = false,
            statusText = "",
            hasMultipleTargets = hasMultiple,
        }
    end
    if session.actorConversationPending == true then
        return {
            visible = true,
            enabled = false,
            statusText = "",
            hasMultipleTargets = hasMultiple,
        }
    end
    local config = configFor(view)
    local status = type(config.statusText) == "function"
        and config.statusText(view) or config.statusText
    return {
        visible = true,
        enabled = interactive(view),
        statusText = status or "",
        sendKey = config.sendKey or "UI_PsychopatzConversation_LLM_Send",
        hasMultipleTargets = hasMultiple,
    }
end

function Input.ResolveText(key, fallback)
    local text = Conversation.Text
    if text and type(text.Resolve) == "function" then
        return text.Resolve({ key = key, fallback = fallback }, fallback)
    end
    return fallback or key or ""
end

function Input.IsAvailable()
    return type(PsychopatzConversationMsgInput) == "table"
        and type(PsychopatzConversationMsgInput.new) == "function"
end

function Input.CreatePart(bounds, options)
    if not Input.IsAvailable() then return nil end
    options = tableValue(options)
    local definition = options.definition
    local definitionPartID = type(definition) == "table"
        and definition.partID or nil
    options.partID = options.partID or definitionPartID or "msgInput"
    options.minimumWidth = options.minimumWidth or 280
    options.minimumHeight = options.minimumHeight or 82
    options.title = options.title or {
        key = "UI_PsychopatzConversation_Panel_MsgInput",
        fallback = "TYPE TO TALK",
    }
    options.submit = options.submit or Input.Submit
    options.getState = options.getState or Input.GetState
    options.resolveText = options.resolveText or Input.ResolveText
    options.maxInputLength = options.maxInputLength
        or Input.MAX_INPUT_LENGTH
    options.submitOnEnter = options.submitOnEnter ~= false
    options.tooltipKey = options.tooltipKey
        or "UI_PsychopatzConversation_LLM_InputTooltip"
    options.sendKey = options.sendKey
        or "UI_PsychopatzConversation_LLM_Send"
    options.sendTitle = options.sendTitle or "SEND"
    local spec = tableValue(options.spec)
    local config = tableValue(spec.actorConversation)
    if options.modeButtons == nil then
        options.modeButtons = spec.modeButtons or config.modeButtons
    end
    if options.initialMode == nil then
        options.initialMode = spec.initialMode or config.initialMode
    end
    if options.onModeChanged == nil then
        options.onModeChanged = spec.onModeChanged or config.onModeChanged
    end
    if options.onModeCommitted == nil then
        options.onModeCommitted = spec.onModeCommitted or config.onModeCommitted
    end
    if options.multiline == nil and (spec.multiline ~= nil or config.multiline ~= nil) then
        options.multiline = (spec.multiline ~= nil) and spec.multiline or config.multiline
    end
    if options.maxInputLines == nil then
        options.maxInputLines = spec.maxInputLines or config.maxInputLines
    end
    if options.maxInputHeight == nil then
        options.maxInputHeight = spec.maxInputHeight or config.maxInputHeight
    end
    local fallbackPrev = options.onPrevTarget or spec.onPrevTarget or config.onPrevTarget
    local fallbackNext = options.onNextTarget or spec.onNextTarget or config.onNextTarget
    if type(fallbackPrev) == "function" then
        options.onPrevTarget = function(view, part)
            local liveSpec = view and view.spec or nil
            local liveConfig = liveSpec and tableValue(liveSpec.actorConversation) or nil
            local fn = (liveSpec and liveSpec.onPrevTarget)
                or (liveConfig and liveConfig.onPrevTarget)
                or fallbackPrev
            if type(fn) == "function" then return fn(view, part) end
            return false
        end
    end
    if type(fallbackNext) == "function" then
        options.onNextTarget = function(view, part)
            local liveSpec = view and view.spec or nil
            local liveConfig = liveSpec and tableValue(liveSpec.actorConversation) or nil
            local fn = (liveSpec and liveSpec.onNextTarget)
                or (liveConfig and liveConfig.onNextTarget)
                or fallbackNext
            if type(fn) == "function" then return fn(view, part) end
            return false
        end
    end
    return PsychopatzConversationMsgInput:new(
        bounds.x, bounds.y, bounds.width, bounds.height, options
    )
end

function Input.Submit(view, value, part)
    value = textValue(value)
    if isBlank(value) then return false, "utterance_required" end
    if not interactive(view) then return false, "conversation_not_interactive" end

    local session = view and view.session or nil
    if not session or session.actorConversationPending == true then
        return false, "actor_conversation_pending"
    end
    local config = configFor(view)
    if type(config.submitMulti) == "function" then
        session.actorConversationPending = true
        local okMulti, handledMulti, multiRes = invoke(config.submitMulti, view, value, part)
        session.actorConversationPending = nil
        if okMulti and handledMulti == true then
            if type(multiRes) == "table" and type(multiRes.responses) == "table" then
                if not appendPlayerInput(view, value, multiRes) then
                    return false, "conversation_history_unavailable"
                end
                local queued, queueReason = queueResponses(view, value, multiRes, multiRes.responses)
                if not queued then return false, queueReason end
                if type(config.onPresented) == "function" then
                    invoke(config.onPresented, view, value, multiRes, nil)
                end
            end
            return true
        end
        if not okMulti then
            invoke(config.onRejected, view, value, handledMulti)
            return false, handledMulti or "multi_submit_failed"
        end
    end
    session.actorConversationPending = true

    local service, serviceReason = serviceFor(view)
    local context, contextReason = contextFor(view)
    local options, optionsReason = optionsFor(view, value, part)
    if not service or not context or not options then
        session.actorConversationPending = nil
        local config = configFor(view)
        invoke(config.onRejected, view, value,
            serviceReason or contextReason or optionsReason)
        return false, serviceReason or contextReason
            or optionsReason or "actor_conversation_unavailable"
    end

    -- External semantic service boundary: protect with pcall so a parser/adapter
    -- exception always clears actorConversationPending and never deadlocks SEND.
    local okSubmit, result, reason = pcall(service.Submit, service, value, context, options)
    session.actorConversationPending = nil
    if not okSubmit then
        local errMsg = tostring(result or "semantic_submit_error")
        invoke(config.onRejected, view, value, errMsg)
        return false, errMsg
    end
    if type(result) ~= "table" or result.accepted ~= true then
        invoke(config.onRejected, view, value,
            reason or result and result.reason or "semantic_rejected")
        return false, reason or result and result.reason
            or "semantic_rejected"
    end

    local config = configFor(view)
    local ok, handled, responseOverride = invoke(
        config.onResult, view, value, result, service)
    if not ok then
        invoke(config.onRejected, view, value, handled)
        return false, handled or "semantic_result_handler_failed"
    end
    if handled == false then
        return false, responseOverride or "semantic_result_rejected"
    end

    if not appendPlayerInput(view, value, result) then
        return false, "conversation_history_unavailable"
    end

    local responses = result.responses
    if type(responseOverride) == "table" then
        responses = responseOverride
    end
    if type(session.tickAtmosphere) == "function" then
        local tick = session:tickAtmosphere(false, result and result.ir or nil)
        if type(tick) == "table" and tick.refused == true and type(tick.refusalText) == "string" then
            if type(config.onPresented) == "function" then
                invoke(config.onPresented, view, value, result, service)
            end
            return true
        end
    end
    local queued, queueReason = queueResponses(
        view, value, result, responses)
    if not queued then return false, queueReason end

    if type(config.onPresented) == "function" then
        invoke(config.onPresented, view, value, result, service)
    end
    return true
end

return Input
