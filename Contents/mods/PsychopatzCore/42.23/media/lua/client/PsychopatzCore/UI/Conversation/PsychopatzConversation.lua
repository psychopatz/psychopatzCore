require "PsychopatzCore/Debug/PsychopatzDebugTrace"
require "PsychopatzCore/Conversation/PsychopatzConversationChannel"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationSettings"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackgrounds"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackdrop"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationHost"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationView"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationSession"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationInline"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationDangerGuard"

local Conversation = PsychopatzCore.Conversation

function Conversation.IsRuntimeDebugEnabled(spec)
    if type(spec) == "table" and spec.runtimeDebug == true then
        return true
    end
    return Conversation.Settings
        and type(Conversation.Settings.Get) == "function"
        and Conversation.Settings.Get("showRuntimeDebug", false) == true
end

function Conversation.SetRuntimeDebug(enabled)
    if not Conversation.Settings
        or type(Conversation.Settings.Set) ~= "function"
    then
        return false
    end
    Conversation.Settings.Set("showRuntimeDebug", enabled == true, true)
    return enabled == true
end

function Conversation.Open(spec)
    spec = spec or {}
    if Conversation.Inline and type(Conversation.Inline.Close) == "function" then
        Conversation.Inline.Close("full_view_opened")
    end
    if Conversation.instance then Conversation.instance:destroy() end
    local view = PsychopatzConversationView:new(spec)
    view:initialise()
    view:instantiate()
    view:addToUIManager()
    -- A conversation is a modal full-screen surface.  Put it above the
    -- vanilla speed controls and other previously-open UI so the close
    -- control and the conversation diagnostics cannot be occluded.
    if view.setAlwaysOnTop then view:setAlwaysOnTop(true) end
    if view.bringToTop then view:bringToTop() end
    -- Suppress floating nearby toast cards while ANY full-screen Conversation UI is open.
    local notifications = PsychopatzCore and PsychopatzCore.ActorNotifications or nil
    if notifications and type(notifications.SetSuppressed) == "function" then
        notifications.SetSuppressed(true)
    end
    Conversation.instance = view
    view:start()
    if spec.editMode then view:toggleEditMode() end
    return view
end

local function setPartVisible(part, visible)
    if part and type(part.setVisible) == "function" then
        part:setVisible(visible == true)
    end
end

function Conversation.Suspend(options)
    local view = Conversation.instance
    if not view then return false end
    options = type(options) == "table" and options or {}
    local keepHistory = options.keepHistory == true
    view.suspended = true
    view.keepHistoryWhileSuspended = keepHistory
    if keepHistory then
        setPartVisible(view.squadStage, false)
        setPartVisible(view.portraitPart, false)
        setPartVisible(view.choicesPart, false)
        if view.extensionParts then
            for _, part in pairs(view.extensionParts) do
                setPartVisible(part, false)
            end
        end
        setPartVisible(view.editButton, false)
        setPartVisible(view.closeButton, false)
        setPartVisible(view.resetLayoutButton, false)
        setPartVisible(view.crtDebugButton, false)
        setPartVisible(view.historyPart, true)
        if view.setAlwaysOnTop then view:setAlwaysOnTop(false) end
        if view.setVisible then view:setVisible(true) end
    else
        if view.setVisible then view:setVisible(false) end
    end
    return true
end

function Conversation.Resume()
    local view = Conversation.instance
    if not view then return false end
    local hadKeptHistory = view.keepHistoryWhileSuspended == true
    view.suspended = false
    view.keepHistoryWhileSuspended = false
    if hadKeptHistory then
        if view.squadStage then
            setPartVisible(view.squadStage, true)
        else
            setPartVisible(view.portraitPart, true)
        end
        setPartVisible(view.choicesPart, true)
        if view.extensionParts then
            for _, part in pairs(view.extensionParts) do
                setPartVisible(part, true)
            end
        end
        setPartVisible(view.editButton, true)
        setPartVisible(view.closeButton, true)
        setPartVisible(view.historyPart, true)
    end
    if view.setVisible then view:setVisible(true) end
    if view.setAlwaysOnTop then view:setAlwaysOnTop(true) end
    if view.bringToTop then view:bringToTop() end
    return true
end

function Conversation.Close()
    if Conversation.instance then Conversation.instance:close() end
end

function Conversation.CreateHeadless(spec, options)
    spec = spec or {}
    options = type(options) == "table" and options or {}
    if Conversation.Host and type(Conversation.Host.New) == "function" then
        return Conversation.Host.New(spec, {
            surface = options.surface or spec.surface or "inline_world",
            onEvent = options.onEvent,
            historyPart = options.historyPart,
            choicesPart = options.choicesPart,
            extensionParts = options.extensionParts,
            skipLifecycle = options.skipLifecycle,
            skipSessionUpdate = options.skipSessionUpdate,
        })
    end
    return nil, "conversation_host_unavailable"
end

function Conversation.OpenPreview(editMode)
    return Conversation.Open({
        namespace = "psychopatz-preview",
        npcID = "preview",
        backgroundID = "twilight",
        editMode = editMode == true,
        portrait = {
            id = "preview",
            identitySeed = 9127,
            isFemale = false,
            faceOnly = true,
            preferDescriptor = true,
            appearance = {
                hairModel = "Short",
                beardModel = "Goatee",
            },
        },
        start = "start",
        nodes = {
            start = {
                npc = {
                    key = "UI_PsychopatzConversation_PreviewGreeting",
                    fallback = "Evening. This is a preview of the conversation interface.",
                    delayMs = 150,
                },
                choices = {
                    {
                        text = {
                            key = "UI_PsychopatzConversation_PreviewChoice",
                            fallback = "Show me another message.",
                        },
                        response = {
                            key = "UI_PsychopatzConversation_PreviewReply",
                            fallback = "Messages stay here for the current in-game day.",
                        },
                        next = "finish",
                    },
                    {
                        text = {
                            key = "UI_PsychopatzConversation_Goodbye",
                            fallback = "Goodbye.",
                        },
                        close = true,
                    },
                },
            },
            finish = {
                choices = {
                    {
                        text = {
                            key = "UI_PsychopatzConversation_Goodbye",
                            fallback = "Goodbye.",
                        },
                        response = {
                            key = "UI_PsychopatzConversation_PreviewGoodbye",
                            fallback = "Stay safe out there.",
                        },
                        close = true,
                    },
                },
            },
        },
    })
end

function Conversation.OpenLayoutEditor()
    return Conversation.OpenPreview(true)
end

return Conversation
