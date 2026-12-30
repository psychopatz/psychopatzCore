-- Core-owned unified headless inline conversation presentation shell.
-- Delegates session, active-host registry, and speaker-label resolution to Host.

require "PsychopatzCore/UI/Conversation/PsychopatzConversationText"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Channel = require "PsychopatzCore/Conversation/PsychopatzConversationChannel"
local Conversation = PsychopatzCore.Conversation
local Inline = Conversation.Inline or {}
Conversation.Inline = Inline

local DEFAULT_WIDTH = 460
local DEFAULT_HEIGHT = 120

Inline.active = Inline.active or nil
Inline._tickRegistered = Inline._tickRegistered or false
Inline._savedPosition = Inline._savedPosition or nil

Inline.Internal = {
    DEFAULT_WIDTH = DEFAULT_WIDTH,
    DEFAULT_HEIGHT = DEFAULT_HEIGHT,
}

require "PsychopatzCore/UI/Conversation/PsychopatzConversationInline_Layout"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationInline_Tick"

local I = Inline.Internal

function Inline.ResolveText(value, fallback)
    local Text = Conversation.Text
    if type(value) == "table" then
        local fb = value.fallback or value.text or fallback or ""
        if Text and type(Text.Resolve) == "function" then
            local out = Text.Resolve(value, fb)
            if out ~= nil and tostring(out) ~= "" then return tostring(out) end
        end
        return tostring(fb)
    end
    if value ~= nil then
        local str = tostring(value)
        if str ~= "" then
            if Text and type(Text.Resolve) == "function" then
                local out = Text.Resolve(str, str)
                if out ~= nil and tostring(out) ~= "" then return tostring(out) end
            end
            return str
        end
    end
    return tostring(fallback or "")
end

function Inline.SyncToRadio(win)
    local active = Inline.active
    if not active or not active.isRadio or not active.part then return false end
    local body = (win and not win._closed) and I.radioBodyRect(win) or nil
    if not body then return false end
    local pw = tonumber(active.part.getWidth and active.part:getWidth() or active.part.width) or DEFAULT_WIDTH
    local ph = tonumber(active.part.getHeight and active.part:getHeight() or active.part.height) or DEFAULT_HEIGHT
    local prev = active._lastRadioRect
    if prev and prev.x == body.x and prev.y == body.y and prev.w == body.w
        and prev.h == body.h and prev.pw == pw and prev.ph == ph
    then
        return false
    end
    I.positionPart(active.part, false, active)
    return true
end

function Inline.Close(reason)
    local active = Inline.active
    if not active then return false end
    Inline.active = nil
    I.detachTickHook()
    I.destroyPart(active.part)
    local spec = active.host and active.host.spec or active.spec
    if active.host and active.host.closed ~= true and type(active.host.close) == "function" then
        pcall(active.host.close, active.host, reason or "inline_closed")
    end
    if spec and type(spec.onInlineClose) == "function" then
        pcall(spec.onInlineClose, reason or "inline_closed", active)
    end
    return true
end

function Inline.GetActive()
    return Inline.active
end

function Inline.IsActive()
    return Inline.active ~= nil and Inline.active.part ~= nil
end

function Inline.RefreshTitle()
    local active = Inline.active
    if not active or not active.part then return false end
    return I.syncTitleForState(active)
end

function Inline.Open(spec)
    spec = type(spec) == "table" and spec or {}
    if not Conversation.Host or type(Conversation.Host.New) ~= "function" then
        pcall(require, "PsychopatzCore/UI/Conversation/PsychopatzConversationHost")
    end
    if type(PsychopatzConversationMsgInput) ~= "table" then
        pcall(require, "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationMsgInput")
    end
    if not Conversation.ActorInput then
        pcall(require, "PsychopatzCore/UI/Conversation/PsychopatzActorConversationInput")
    end
    if type(PsychopatzConversationMsgInput) ~= "table"
        or type(PsychopatzConversationMsgInput.new) ~= "function"
    then
        return nil, "inline_input_widget_unavailable"
    end

    if Conversation.instance and type(Conversation.instance.close) == "function" then
        pcall(Conversation.instance.close, Conversation.instance, "inline_opened")
    end
    Inline.Close("replaced")

    local resolvedChannel = Channel.Resolve(spec)
    local surfaceProfile = I.resolveSurfaceProfile(spec, resolvedChannel)
    local isRadio = (surfaceProfile == "radio")
    local surface = isRadio and "inline_radio" or "inline_world"

    local state = {
        host = nil, part = nil, spec = spec, surfaceProfile = surfaceProfile,
        isRadio = isRadio, speakerName = "Stranger",
        quickReplies = {}, transcript = {}, lastStatus = "", dirty = false,
    }

    local onEvent = function(eventName)
        if eventName == "spec_refreshed" or eventName == "snapshot_changed" then
            state.spec = state.host and state.host.spec or state.spec
            I.syncTitleForState(state)
        end
    end
    local host = spec.existingHost or Conversation.Host.New(spec, { surface = surface, onEvent = onEvent })
    if not host or host.closed == true or not host.session then
        return nil, host and host.lifecycleError or "headless_host_failed"
    end
    state.host = host
    if spec.existingHost then
        host._onEvent = onEvent
        host.surface = surface
        if host.channel then host.channel.surface = surface end
    end
    state.spec = host.spec
    state.speakerName = host:resolveSpeakerLabel()

    local baseAddMessage = host.historyPart and host.historyPart.addMessage
    if host.historyPart then
        function host.historyPart:addMessage(message)
            if type(baseAddMessage) == "function" then baseAddMessage(self, message) end
            if type(message) ~= "table" then return end
            local text = tostring(message.text or Inline.ResolveText(message.payload, ""))
            if text == "" then return end
            local kind = tostring(message.speaker or "npc")
            local currentLabel = host:resolveSpeakerLabel()
            state.speakerName = currentLabel
            local name
            if kind == "player" then
                name = tostring(message.speakerName or "You")
            else
                local primaryID = tostring((host.session and host.session.npcID) or (host.spec and host.spec.npcID) or "")
                local msgID = tostring(message.speakerID or message.npcUUID or "")
                local isOtherSpeaker = msgID ~= "" and primaryID ~= "" and msgID ~= primaryID
                if (isOtherSpeaker or message.ambient == true)
                    and type(message.speakerName) == "string" and message.speakerName ~= ""
                then
                    name = message.speakerName
                else
                    name = currentLabel
                end
            end
            local added = I.appendTranscript(state, kind, name, text)
            if added then
                if kind ~= "player" then
                    state.lastStatus = name .. ": " .. text
                    host._statusText = state.lastStatus
                end
                local skipOverhead = type(message.presentationState) == "table"
                    and message.presentationState.skipInlineOverhead == true
                if not skipOverhead then
                    I.speakOverhead(state, I.currentPlayer(), kind, name, text)
                end
            end
            state.dirty = true
        end
    end

    local baseSetChoices = host.choicesPart and host.choicesPart.setChoices
    if host.choicesPart then
        function host.choicesPart:setChoices(choices)
            if type(baseSetChoices) == "function" then baseSetChoices(self, choices) end
            state.quickReplies = I.buildQuickReplies(choices, host.spec and host.spec.maxQuickReplies)
            host._quickReplies = state.quickReplies
            state.dirty = true
        end
    end

    local titleVal = I.formatTitle(host.spec, host.channel, state.speakerName, isRadio)
    local onExpand = nil
    if type(spec.onExpandFullView) == "function" then
        onExpand = function()
            local expandFn = host.spec and host.spec.onExpandFullView or spec.onExpandFullView
            Inline.Close("expanded_full_view")
            if type(expandFn) == "function" then expandFn() end
        end
    end

    local part = PsychopatzConversationMsgInput:new(
        0, 0,
        tonumber(spec.inlineWidth) or DEFAULT_WIDTH,
        tonumber(spec.inlineHeight) or DEFAULT_HEIGHT,
        I.buildWidgetOptions(spec, host, state, isRadio, titleVal, onExpand)
    )
    if not part then
        if not spec.existingHost then host:close("widget_create_failed") end
        return nil, "inline_input_widget_unavailable"
    end

    state.part = part
    Inline.active = state

    if type(part.initialise) == "function" then part:initialise() end
    if type(part.instantiate) == "function" then part:instantiate() end
    if type(part.addToUIManager) == "function" then part:addToUIManager() end
    if type(part.setReveal) == "function" then part:setReveal(1) end
    if type(part.setAlwaysOnTop) == "function" then part:setAlwaysOnTop(true) end
    I.positionPart(part, true, state)

    if not spec.existingHost and type(host.start) == "function" then host:start() end
    if #(state.quickReplies or {}) == 0 and host.choicesPart
        and type(host.choicesPart.choices) == "table" and #host.choicesPart.choices > 0
    then
        state.quickReplies = I.buildQuickReplies(host.choicesPart.choices, host.spec and host.spec.maxQuickReplies)
        host._quickReplies = state.quickReplies
    elseif #(state.quickReplies or {}) == 0 and host.session and host.session.currentNode
        and type(host.evaluateNodeChoices) == "function"
    then
        local initialChoices = host:evaluateNodeChoices(host.session.currentNode)
        if type(initialChoices) == "table" and #initialChoices > 0 then
            state.quickReplies = I.buildQuickReplies(initialChoices, host.spec and host.spec.maxQuickReplies)
            host._quickReplies = state.quickReplies
        end
    end

    if type(part.refreshControls) == "function" then
        part._refreshDirty = true
        part:refreshControls(true)
    end
    I.positionPart(part, false, state)
    if type(part.bringToTop) == "function" then part:bringToTop() end
    if part.entry and type(part.entry.focus) == "function" then
        pcall(part.entry.focus, part.entry)
    end

    if spec.skipInlineTick ~= true then I.ensureTickHook() end
    return host
end

Conversation.OpenInline = Inline.Open
Conversation.CloseInline = Inline.Close
Conversation.GetInline = Inline.GetActive

return Inline
