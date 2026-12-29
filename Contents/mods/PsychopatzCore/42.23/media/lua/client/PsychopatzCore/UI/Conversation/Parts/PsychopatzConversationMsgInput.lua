-- Reusable headless/compact conversation input widget. The owner supplies
-- submission, state, transcript, and quick-reply callbacks so the component
-- works in both a full conversation view and any compact/radio inline host.
require "ISUI/ISButton"
require "PsychopatzCore/UI/Core/PsychopatzUITheme"
require "PsychopatzCore/UI/Components/PsychopatzImageResolver"
require "PsychopatzCore/UI/Components/PsychopatzUIControls"
require "PsychopatzCore/UI/Components/PsychopatzTextEntry"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPart"

PsychopatzConversationMsgInput = PsychopatzConversationPart:derive(
    "PsychopatzConversationMsgInput"
)
-- Inlined from PsychopatzConversationMsgInput_Foundation.lua
local Internal = (function()
local Conversation = PsychopatzCore.Conversation
local Text = Conversation.Text
local UI = PsychopatzCore.UI
local Opacity = Conversation.Opacity
local Foundation = {}

local function applyControlOpacity(control, contentAlpha)
    if not control then return end
    local fields = {
        "backgroundColor",
        "backgroundColorMouseOver",
        "backgroundColorEnabled",
        "borderColor",
        "borderColorEnabled",
        "textColor",
        "textColor2",
        "textColorEnabled",
        "textureColor",
    }
    for _, field in ipairs(fields) do
        local color = control[field]
        if color then
            control.conversationOpacityColors =
                control.conversationOpacityColors or {}
            local state = control.conversationOpacityColors[field]
            if not state or state.color ~= color then
                state = { color = color, alpha = tonumber(color.a) or 1 }
                control.conversationOpacityColors[field] = state
            end
            color.a = state.alpha * contentAlpha
        end
    end
end

local function resolved(callback, key, fallback)
    if type(callback) == "function" then
        return callback(key, fallback)
    end
    return Text.Resolve({ key = key, fallback = fallback }, fallback)
end

local function optionTitle(component, definition)
    local title = definition and definition.title
    if type(title) == "table" then
        return resolved(
            component.resolveText,
            title.key,
            title.fallback or definition.id or ""
        )
    end
    if title ~= nil then return tostring(title) end
    local key = definition and (definition.titleKey or definition.key)
    return key and resolved(
        component.resolveText,
        key,
        definition.id or ""
    ) or ""
end

local function notifyNativeControlState(component, event, button)
    if type(component.onNativeControlState) == "function" then
        component.onNativeControlState(
            component.owner,
            component,
            event,
            button
        )
    end
end

-- GameKeyboard.isKeyDown() intentionally reports false while a text entry is
-- focused. The raw Keyboard API remains available for Shift+Enter handling.
local function isShiftKeyDown()
    if not Keyboard or type(Keyboard.isKeyDown) ~= "function" then
        return false
    end
    return Keyboard.isKeyDown(Keyboard.KEY_LSHIFT)
        or Keyboard.isKeyDown(Keyboard.KEY_RSHIFT)
end

Foundation.resolved = resolved
Foundation.optionTitle = optionTitle
Foundation.isShiftKeyDown = isShiftKeyDown
Foundation.UI = UI
Foundation.Opacity = Opacity
Foundation.applyControlOpacity = applyControlOpacity
Foundation.notifyNativeControlState = notifyNativeControlState

return Foundation
end)()
PsychopatzConversationMsgInput.Internal = Internal
-- Inlined from PsychopatzConversationMsgInput_Setup.lua
do
local MsgInput = PsychopatzConversationMsgInput

function MsgInput:createChildren()
    MsgInput.Internal.createChildren(self)
end

function MsgInput:new(x, y, width, height, options)
    options = options or {}
    options.partID = options.partID or "msgInput"
    options.minimumWidth = options.minimumWidth or 280
    options.minimumHeight = options.minimumHeight or 82
    options.title = options.title or {
        key = "UI_PsychopatzConversation_Panel_MsgInput",
        fallback = "TYPE TO TALK",
    }
    local object = PsychopatzConversationPart.new(
        self, x, y, width, height, options
    )
    setmetatable(object, self)
    self.__index = self
    object.options = options
    object.submit = options.submit
    object.getStateCallback = options.getState
    object.resolveText = options.resolveText
    object.maxInputLength = tonumber(options.maxInputLength) or 4000
    object.modeButtons = {}
    object.inputMode = options.initialMode
    object.styledInputMode = nil
    object.psychopatzThemeRevision = nil
    object.lastConversationOpacitySignature = nil
    object.lastConversationOpacityReveal = nil
    if not object.inputMode and options.modeButtons then
        local first = options.modeButtons[1]
        object.inputMode = first and (first.mode or first.id) or nil
    end
    object.onModeChanged = options.onModeChanged
    object.onModeCommitted = options.onModeCommitted
    object.onVisualRefresh = options.onVisualRefresh
    object.onNativeControlState = options.onNativeControlState
    object.toggleButton = nil
    object.toggleValue = options.initialToggleValue == true
    object.onToggleChanged = options.onToggleChanged
    object.multiline = options.multiline ~= false
    object.submitOnEnter = options.submitOnEnter ~= false
    object.maxInputLines = math.max(
        1,
        tonumber(options.maxInputLines) or 6
    )
    object.maxInputHeight = math.max(
        26,
        tonumber(options.maxInputHeight) or 122
    )
    object.inputHeight = 26
    object.lineHeight = math.max(12, tonumber(options.lineHeight) or 16)
    object.onClose = options.onClose
    object.onExpand = options.onExpand
    object.onQuickReply = options.onQuickReply
    object.quickReplyLayout = options.quickReplyLayout or "pills"
    object.quickReplyButtons = {}
    object.quickReplies = {}
    object.transcript = {}
    object.transcriptHeight = 0
    object.maxTranscriptLines = math.max(0, tonumber(options.maxTranscriptLines) or 4)
    object.draggable = options.draggable == true
    object.onDragged = options.onDragged
    object.statusText = options.initialStatus or ""
    object.showClose = options.showClose == true or options.onClose ~= nil
    object._refreshSignature = nil
    object._refreshDirty = true
    return object
end

end
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationMsgInput_Controls"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationMsgInput_Layout"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationMsgInput_Autocomplete"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationMsgInput_Interaction"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationMsgInput_Visuals"

return PsychopatzConversationMsgInput
