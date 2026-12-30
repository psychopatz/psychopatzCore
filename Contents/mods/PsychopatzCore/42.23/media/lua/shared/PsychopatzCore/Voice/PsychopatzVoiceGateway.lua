-- Optional, mod-agnostic conversation voice gateway.
-- Adapts resolved Conversation.Message events into a bounded Core packet stream.
-- Opt-in: zero event subscriptions and zero tick callbacks when no source exists.

require "PsychopatzCore/Conversation/PsychopatzConversationMessage"
require "PsychopatzCore/Events/PC_EventBus"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.VoiceGateway = rawget(PsychopatzCore, "VoiceGateway") or {}

local Gateway = PsychopatzCore.VoiceGateway
local Message = PsychopatzCore.Conversation.Message
local EventBus = PsychopatzCore.Events
local PZEvents = Events

Gateway.VERSION = 1
Gateway.NAMESPACE = "psychopatzcore.voice"
Gateway.CHANNEL = "utterances"
Gateway.EVENT_TYPE = "PsychopatzCore.Voice.Utterance"
Gateway.LIFECYCLE_EVENT_TYPE = "PsychopatzCore.Voice.Lifecycle"
Gateway.ENQUEUE_EVENT = "speech.enqueue"
Gateway.MAX_TEXT = 3900
Gateway.MAX_PENDING = 64
Gateway.MAX_RECENT = 256
Gateway.PENDING_TTL_MS = 15000
Gateway.CHANNEL_EVENTS = 128

local OWNER_TOKEN = Gateway
Gateway.Internal = Gateway.Internal or {}
local I = Gateway.Internal
I.state = I.state or {
    sources = {}, sourceOrder = {}, pending = {}, recent = {}, recentOrder = {},
    channelReady = false, commandsRegistered = false,
    tickInstalled = false, resetInstalled = false, lastEnsureAt = 0,
}
local S = I.state

function I.nowMs()
    if getTimeInMillis then return tonumber(getTimeInMillis()) or 0 end
    if getTimestampMs then return tonumber(getTimestampMs()) or 0 end
    return 0
end

function I.text(value, limit)
    local result = string.gsub(tostring(value or ""), "^%s+", "")
    result = string.gsub(result, "%s+$", "")
    if limit and #result > limit then result = string.sub(result, 1, limit) end
    return result
end

function I.bridge()
    return PsychopatzCore and PsychopatzCore.Bridge or nil
end

local function bridgeCanPublish()
    local current = I.bridge()
    if not current or type(current.RegisterPacketChannel) ~= "function"
        or type(current.PublishPacket) ~= "function"
    then return false end
    return current.lifecycle == nil or current.lifecycle == "READY"
end

local function bridgeConfigured()
    local bootstrap = PsychopatzCore and PsychopatzCore.BridgeBootstrap or nil
    if bootstrap and type(bootstrap.IsEnabled) == "function" then
        local ok, enabled = pcall(bootstrap.IsEnabled)
        if not ok or enabled ~= true then return false end
    end
    return bridgeCanPublish()
end

local function registerLifecycleCommands()
    if S.commandsRegistered then return true end
    local current = I.bridge()
    if not current or type(current.RegisterCommand) ~= "function" then return false end
    local commands = { "speechStarted", "speechFinished", "speechFailed" }
    local function lifecycleHandler(command)
        return function(_, arguments) return Gateway.ReceiveLifecycle(command, arguments) end
    end
    for index = 1, #commands do
        local command = commands[index]
        local ok, reason = current.RegisterCommand(Gateway.NAMESPACE, command, {
            readOnly = false, category = "voice", handler = lifecycleHandler(command),
        })
        if not ok and reason ~= "duplicate_command" then return false end
    end
    S.commandsRegistered = true
    return true
end

function I.ensureChannel(force)
    if not bridgeCanPublish() then S.channelReady = false; return false end
    local currentTime = I.nowMs()
    if not force and currentTime - S.lastEnsureAt < 500 then return S.channelReady end
    S.lastEnsureAt = currentTime
    local current = I.bridge()
    if not S.channelReady then
        local ok, reason = current.RegisterPacketChannel(
            Gateway.NAMESPACE, Gateway.CHANNEL, { maxEvents = Gateway.CHANNEL_EVENTS })
        S.channelReady = ok == true or reason == "duplicate_channel"
        if S.channelReady and type(current.SetPacketSnapshot) == "function" then
            pcall(current.SetPacketSnapshot, Gateway.NAMESPACE, Gateway.CHANNEL,
                { schema_version = Gateway.VERSION, ephemeral = true })
        end
    end
    if S.channelReady then registerLifecycleCommands() end
    return S.channelReady
end

local function recentKey(sourceID, message)
    return tostring(sourceID) .. ":" .. tostring(message.messageID or "")
end

local function remember(key)
    if S.recent[key] then return end
    S.recent[key] = true
    S.recentOrder[#S.recentOrder + 1] = key
    while #S.recentOrder > Gateway.MAX_RECENT do
        local expired = table.remove(S.recentOrder, 1)
        S.recent[expired] = nil
    end
end

do local _m = require "PsychopatzCore/Voice/PsychopatzVoiceGateway_Envelope"; _m.attach(Gateway) end

local function onMessage(message)
    if type(message) ~= "table" or #S.sourceOrder == 0 then return end
    if not bridgeConfigured() then return end
    for index = 1, #S.sourceOrder do
        local sourceID = S.sourceOrder[index]
        local source = S.sources[sourceID]
        if source and I.sourceAccepts(source, message) then
            local key = recentKey(sourceID, message)
            if S.recent[key] ~= true then
                local envelope = I.buildEnvelope(sourceID, message, I.enrich(source, message))
                if envelope then
                    local accepted = I.publishEnvelope(envelope, source)
                    if accepted then remember(key) end
                end
            end
            return
        end
    end
end

local function onTick()
    if #S.sourceOrder == 0 then return end
    if bridgeConfigured() then
        I.ensureChannel(false)
        I.flushPending()
    end
end

local function coreTickRequired()
    for index = 1, #S.sourceOrder do
        local source = S.sources[S.sourceOrder[index]]
        if source and source.externalTick ~= true then return true end
    end
    return false
end

local function refreshTickSubscription()
    local required = coreTickRequired()
    local tickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
    if not tickBus then
        local mod = require "PsychopatzCore/Events/PC_TickBus"
        tickBus = (PsychopatzCore and PsychopatzCore.TickBus) or (type(mod) == "table" and mod.TickBus) or nil
    end
    if required and not S.tickInstalled and tickBus and type(tickBus.Subscribe) == "function" then
        tickBus.Subscribe("pc.voice_gateway", onTick, { priority = 80 })
        S.tickInstalled = true
    elseif not required and S.tickInstalled and tickBus and type(tickBus.Unsubscribe) == "function" then
        tickBus.Unsubscribe("pc.voice_gateway")
        S.tickInstalled = false
    end
end

local function resetRuntime()
    S.pending, S.recent, S.recentOrder = {}, {}, {}
    S.channelReady, S.commandsRegistered, S.lastEnsureAt = false, false, 0
end

function Gateway.ReceiveLifecycle(command, arguments)
    if type(arguments) ~= "table" then
        return nil, "INVALID_ARGUMENTS", "Voice lifecycle payload is not an object."
    end
    local event = I.copyScalarMap(arguments, 24)
    event.event = command
    event.version = Gateway.VERSION
    if EventBus and EventBus.emit then EventBus.emit(Gateway.LIFECYCLE_EVENT_TYPE, event) end
    return { accepted = true, event = command }
end

function Gateway.RegisterSource(sourceID, options)
    sourceID = I.text(sourceID, 96)
    if sourceID == "" then return false, "invalid_source" end
    options = type(options) == "table" and options or {}
    if not S.sources[sourceID] then S.sourceOrder[#S.sourceOrder + 1] = sourceID end
    S.sources[sourceID] = options
    if #S.sourceOrder == 1 then
        if EventBus and EventBus.subscribe then EventBus.subscribe(Message.EVENT_TYPE, onMessage, OWNER_TOKEN) end
        if PZEvents and PZEvents.OnResetLua and PZEvents.OnResetLua.Add then
            PZEvents.OnResetLua.Add(resetRuntime)
            S.resetInstalled = true
        end
    end
    refreshTickSubscription()
    I.ensureChannel(true)
    return true
end

function Gateway.UnregisterSource(sourceID)
    sourceID = I.text(sourceID, 96)
    if not S.sources[sourceID] then return false end
    S.sources[sourceID] = nil
    local retainedPending = {}
    for pendingIndex = 1, #S.pending do
        if S.pending[pendingIndex].envelope.source_mod ~= sourceID then
            retainedPending[#retainedPending + 1] = S.pending[pendingIndex]
        end
    end
    S.pending = retainedPending
    for index = #S.sourceOrder, 1, -1 do
        if S.sourceOrder[index] == sourceID then table.remove(S.sourceOrder, index) end
    end
    refreshTickSubscription()
    if #S.sourceOrder == 0 then
        if EventBus and EventBus.clearOwner then EventBus.clearOwner(OWNER_TOKEN) end
        if S.resetInstalled and PZEvents and PZEvents.OnResetLua and PZEvents.OnResetLua.Remove then
            PZEvents.OnResetLua.Remove(resetRuntime)
        end
        S.tickInstalled, S.resetInstalled = false, false
        resetRuntime()
    end
    return true
end

function Gateway.Enable(options)
    options = type(options) == "table" and options or {}
    return Gateway.RegisterSource(options.source_mod or options.sourceMod or "default", options)
end

function Gateway.Disable(sourceID) return Gateway.UnregisterSource(sourceID or "default") end
function Gateway.Reset() resetRuntime() end
Gateway.Update = onTick
function Gateway.IsBridgeReady() return bridgeConfigured() end

-- Returns true when the TTS bridge is active and a registered source will
-- handle this conversation message, allowing the Performance Pipeline to
-- suppress overlapping short vocal barks while keeping animations active.
function Gateway.WillHandle(message)
    if type(message) ~= "table" or #S.sourceOrder == 0 then return false end
    if not bridgeConfigured() then return false end
    for index = 1, #S.sourceOrder do
        local source = S.sources[S.sourceOrder[index]]
        if source and I.sourceAccepts(source, message) then
            return true
        end
    end
    return false
end

function Gateway.Cancel(cancelGroup)
    cancelGroup = I.text(cancelGroup, 128)
    if cancelGroup == "" then return 0 end
    local retained, removed = {}, 0
    for index = 1, #S.pending do
        local speech = S.pending[index].envelope.speech
        if speech and I.text(speech.cancel_group or speech.cancelGroup) == cancelGroup then
            removed = removed + 1
        else
            retained[#retained + 1] = S.pending[index]
        end
    end
    S.pending = retained
    return removed
end

function Gateway.GetStatus()
    local registered = {}
    for index = 1, #S.sourceOrder do registered[index] = S.sourceOrder[index] end
    return {
        version = Gateway.VERSION, namespace = Gateway.NAMESPACE,
        channel = Gateway.CHANNEL, channel_ready = S.channelReady,
        pending = #S.pending, sources = registered, enabled = #S.sourceOrder > 0,
    }
end

return Gateway
