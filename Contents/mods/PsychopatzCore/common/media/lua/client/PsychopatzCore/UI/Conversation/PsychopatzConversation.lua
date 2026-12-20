require "PsychopatzCore/Debug/PsychopatzDebugTrace"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationSettings"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationBackgrounds"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationView"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationSession"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationInline"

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
    -- Suppress floating nearby toast cards while the full-screen Encounter view is open.
    local notifications = PsychopatzCore and PsychopatzCore.ActorNotifications or nil
    if spec.sceneMode == "squad" and notifications and type(notifications.SetSuppressed) == "function" then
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

function Conversation.CreateHeadless(spec)
    spec = spec or {}
    local Lifecycle = Conversation.Lifecycle
    local host = {
        spec = spec,
        headless = true,
        session = nil,
        closed = false,
        historyPart = {
            messages = {},
            typingSpeaker = nil,
        },
        choicesPart = {},
        extensionParts = {},
    }
    function host.historyPart:setMessages(messages)
        self.messages = messages or {}
    end
    function host.historyPart:addMessage(message)
        self.messages[#self.messages + 1] = message
    end
    function host.historyPart:setTyping(speaker)
        self.typingSpeaker = speaker
    end
    function host.choicesPart:setChoices(choices)
        self.choices = choices or {}
    end
    function host:isConversationInteractive()
        local guard = self.spec and self.spec.choiceInteractionGuard
        if type(guard) == "function" then
            local ok, allowed = pcall(guard, self)
            if not ok or allowed == false then return false end
        end
        return self.closed ~= true
            and self.session ~= nil
            and self.session.busy ~= true
            and #(self.session.queue or {}) == 0
    end
    -- Visible conversation views receive Lifecycle.Update from their ISPanel
    -- update loop. Headless hosts have no panel, so reusable integrations must
    -- drive the same heartbeat explicitly while the compact UI is open.
    function host:updateLifecycle()
        if self.closed or self.lifecycleFinished then return nil end
        local interruption = Lifecycle and Lifecycle.Update
            and Lifecycle.Update(self) or nil
        if interruption then self:close(interruption) end
        return interruption
    end
    function host:close(reason)
        self.closed = true
        if Lifecycle and Lifecycle.Finish then
            Lifecycle.Finish(self, reason or "headless_closed")
        end
    end
    local started, reason = Lifecycle and Lifecycle.Begin
        and Lifecycle.Begin(host) or true
    if not started then
        host.closed = true
        host.lifecycleError = reason or "lifecycle_rejected"
        return host
    end
    host.session = Conversation.Session.New(host, spec)
    host.session:loadHistory()
    host.session.currentNodeID = spec.start or "start"
    host.session.currentNode = host.session:getNode(host.session.currentNodeID)
    return host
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
