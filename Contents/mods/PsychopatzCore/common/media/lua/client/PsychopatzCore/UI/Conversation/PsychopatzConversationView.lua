require "ISUI/ISPanel"
require "ISUI/ISButton"
require "PsychopatzCore/Debug/PsychopatzDebug"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationAnimator"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationLifecycle"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationLayout"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationSession"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationTheme"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationText"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationOpacity"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationOpacityControl"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationDebugOverlay"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPortrait"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationChat"
require "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationChoices"

PsychopatzConversationView = ISPanel:derive("PsychopatzConversationView")

local Conversation = PsychopatzCore.Conversation
local Animator = Conversation.Animator
local Lifecycle = Conversation.Lifecycle
local Layout = Conversation.Layout
local Text = Conversation.Text
local Theme = Conversation.Theme
local OpacityControl = Conversation.OpacityControl
local Debug = PsychopatzCore.Debug

local function buttonLabel(key, fallback)
    return Text.Resolve({ key = key, fallback = fallback })
end

local function currentPlayer()
    return getPlayer and getPlayer() or nil
end

local function screenVariantFor(spec)
    if type(spec) ~= "table" then return "subtle" end
    local variant = spec.screenVariant
    if variant == nil and type(spec.portrait) == "table" then
        variant = spec.portrait.screenVariant
    end
    return variant or "subtle"
end

local Internal = {
    Conversation = Conversation,
    Layout = Layout,
    Theme = Theme,
    OpacityControl = OpacityControl,
    buttonLabel = buttonLabel,
    screenVariantFor = screenVariantFor,
}
PsychopatzConversationView.Internal = Internal

function PsychopatzConversationView:initialise()
    ISPanel.initialise(self)
    self.background = false
    self.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
end

function PsychopatzConversationView:createChildren()
    ISPanel.createChildren(self)
    local accent = Theme.Resolve(self.spec)
    Internal.buildParts(self)
    Internal.buildControls(self, accent)
    local runtimeDebugEnabled = self.spec.runtimeDebug == true
    if type(Conversation.IsRuntimeDebugEnabled) == "function" then
        runtimeDebugEnabled = Conversation.IsRuntimeDebugEnabled(self.spec)
    end
    if runtimeDebugEnabled then
        self.debugOverlay = PsychopatzConversationDebugOverlay:new(self)
        self.debugOverlay:initialise()
        self.debugOverlay:instantiate()
        -- Keep diagnostics outside the part tree. The conversation parts
        -- may use clipping/stencils; the audit must remain readable while it
        -- reports those parts, even when one is mis-sized or hidden.
        self.debugOverlay:addToUIManager()
        if self.debugOverlay.setAlwaysOnTop then
            self.debugOverlay:setAlwaysOnTop(true)
        end
        if self.debugOverlay.bringToTop then
            self.debugOverlay:bringToTop()
        end
    end
    self:refreshCRTDebugButton()
    self:attachOpacityControls()
    self:refreshOpacityControls()
    if self.debugOverlay and self.debugOverlay.bringToTop then
        self.debugOverlay:bringToTop()
    end
end

function PsychopatzConversationView:attachOpacityControls()
    Internal.attachOpacityControls(self)
end

function PsychopatzConversationView:refreshOpacityControls()
    Internal.refreshOpacityControls(self)
end

function PsychopatzConversationView:onCloseButton()
    if self.spec and type(self.spec.onStandardizedClose) == "function" then
        local ok = pcall(self.spec.onStandardizedClose, self, "close_button", function()
            self:close("close_button")
        end)
        if ok then return end
    end
    self:close("close_button")
end

function PsychopatzConversationView:onResetLayoutButton()
    if self.editMode ~= true then return end
    if Layout and Layout.ResetAll then Layout.ResetAll(true) end
end

function PsychopatzConversationView:canUseDebug()
    return Debug and type(Debug.CanUse) == "function"
        and Debug.CanUse(currentPlayer()) == true
end

function PsychopatzConversationView:isCRTDebugOn()
    return self.crtDebugOverrideActive == true
        and self.crtDebugEnabled == true
end

function PsychopatzConversationView:setCRTDebugEnabled(enabled)
    enabled = enabled == true
    if enabled and not self:canUseDebug() then return false end
    self.crtDebugEnabled = enabled
    self.crtDebugOverrideActive = true
    if self.portraitPart
        and self.portraitPart.setTemporaryScreenVariant
    then
        self.portraitPart:setTemporaryScreenVariant(
            enabled and "crt" or "clean"
        )
    end
    if self.crtDebugButton then
        self.crtDebugButton:setTitle(buttonLabel(
            enabled and "UI_PsychopatzConversation_DebugCRT_On"
                or "UI_PsychopatzConversation_DebugCRT_Off",
            enabled and "CRT DEBUG: ON" or "CRT DEBUG: OFF"
        ))
    end
    return true
end

function PsychopatzConversationView:clearCRTDebug()
    self.crtDebugEnabled = false
    self.crtDebugOverrideActive = false
    if self.portraitPart
        and self.portraitPart.setTemporaryScreenVariant
    then
        self.portraitPart:setTemporaryScreenVariant(nil)
    end
    if self.crtDebugButton then
        self.crtDebugButton:setTitle(buttonLabel(
            "UI_PsychopatzConversation_DebugCRT_Off",
            "CRT DEBUG: OFF"
        ))
    end
end

function PsychopatzConversationView:refreshCRTDebugButton()
    local visible = self.editMode == true and self:canUseDebug()
    if not visible and self.crtDebugOverrideActive then
        self:clearCRTDebug()
    end
    if self.crtDebugButton then
        self.crtDebugButton:setVisible(visible)
        self.crtDebugButton:setTitle(buttonLabel(
            self:isCRTDebugOn()
                and "UI_PsychopatzConversation_DebugCRT_On"
                or "UI_PsychopatzConversation_DebugCRT_Off",
            self:isCRTDebugOn() and "CRT DEBUG: ON" or "CRT DEBUG: OFF"
        ))
    end
end

function PsychopatzConversationView:onCRTDebugButton()
    if not self:canUseDebug() then
        self:clearCRTDebug()
        self:refreshCRTDebugButton()
        return
    end
    self:setCRTDebugEnabled(not self:isCRTDebugOn())
end

function PsychopatzConversationView:start()
    local started, reason = Lifecycle.Begin(self)
    if not started then
        self:close(reason)
        return false
    end
    self.session = Conversation.Session.New(self, self.spec)
    self.session:start()
    -- Full integrations may opt out of the staged opening animation.  The
    -- conversation remains usable even when the game is paused or the UI
    -- manager does not advance an animation frame immediately after opening.
    if self.spec.animateOpening ~= true then
        self.openingAnimationSkipped = true
        Animator.SkipOpen(self.animator)
        self.animationInteractive = true
        self.portraitPart:setReveal(1)
        self.historyPart:setReveal(1)
        self.choicesPart:setReveal(1)
        for _, part in pairs(self.extensionParts or {}) do
            if part.setReveal then part:setReveal(1) end
        end
        local inputPart = self.extensionParts
            and self.extensionParts.msgInput or nil
        if inputPart and inputPart.refreshControls then
            inputPart:refreshControls()
        end
    end
    return true
end

function PsychopatzConversationView:isConversationInteractive()
    local guard = self.spec and self.spec.choiceInteractionGuard
    if type(guard) == "function" then
        local ok, allowed = pcall(guard, self)
        if not ok or allowed == false then return false end
    end
    return self.animationInteractive == true
        and self.editMode ~= true
        and self.closing ~= true
        and self.session ~= nil
        and self.session.busy ~= true
        and #(self.session.queue or {}) == 0
end

function PsychopatzConversationView:onChoiceSelected(choice)
    if self.session then self.session:selectChoice(choice) end
end

-- Consumers may learn new presentation-safe information while a conversation
-- is open (for example, an NPC answering "What's your name?"). Refresh the
-- active definition in place without resetting the message history.
function PsychopatzConversationView:refreshConversationSpec(spec)
    if type(spec) ~= "table" then return false end
    self.spec = spec
    if self.squadStage then
        if type(self.squadStage.setActiveActor) == "function" then
            self.squadStage:setActiveActor(spec.npcID, { animate = true })
        end
        if spec.sceneTitle then
            if type(self.squadStage.setTitle) == "function" then
                self.squadStage:setTitle(spec.sceneTitle)
            else
                self.squadStage.title = { fallback = tostring(spec.sceneTitle) }
            end
        end
        if spec.backgroundID and type(self.squadStage.setBackground) == "function" then
            self.squadStage:setBackground(spec.backgroundID)
        end
    elseif self.portraitPart then
        self.portraitPart:setScreenVariant(screenVariantFor(spec))
        self.portraitPart:setTarget(spec.character, spec.portrait)
        self.portraitPart:setBackground(spec.backgroundID)
    end
    if self.session then
        local prevNpcID = tostring(self.session.npcID or "")
        local prevCtx = self.session.context or {}
        local nextNpcID = tostring(spec.npcID or spec.id or self.session.npcID or "")
        local speakerChanged = (prevNpcID ~= "" and nextNpcID ~= "" and prevNpcID ~= nextNpcID)
        local social
        if speakerChanged then
            social = PsychopatzCore and PsychopatzCore.Conversation
                and PsychopatzCore.Conversation.SocialLines or nil
            if not social then
                local ok, loaded = pcall(require, "PsychopatzCore/Conversation/PsychopatzConversationSocialLines")
                if ok and type(loaded) == "table" then social = loaded end
            end
            self.session.pausedActors = self.session.pausedActors or {}
            if social and prevNpcID ~= "" then
                -- Save the pause-switch exchange to the outgoing speaker's own
                -- history BEFORE switching session.npcID and session.context.
                local sayLine, ackLine = social.ResolvePauseSwitch(prevCtx, prevNpcID .. "->" .. nextNpcID)
                if sayLine and type(self.session.append) == "function" then
                    pcall(self.session.append, self.session, "player", sayLine)
                end
                if ackLine and type(self.session.append) == "function" then
                    pcall(self.session.append, self.session, "npc", ackLine)
                end
                self.session.pausedActors[prevNpcID] = true
            end
        end
        self.session.spec = spec
        self.session.context = spec.context or {}
        self.session.npcID = nextNpcID ~= "" and nextNpcID or self.session.npcID
        self.session.characterUUID = spec.characterUUID
            or self.session.characterUUID
        local nodeID = speakerChanged and (spec.start or "landing") or self.session.currentNodeID
        if speakerChanged and nodeID then
            self.session.currentNodeID = nodeID
        end
        local node = nodeID and spec.nodes and spec.nodes[nodeID] or nil
        if speakerChanged then
            self.session.queue = {}
            self.session.busy = false
            self.session.pendingChoices = nil
            self.session.pendingNext = nil
            self.session.pendingClose = nil
            self.session.pendingCloseReason = nil
            self.session.pendingChoiceHadResponse = nil
            self.session.pendingSuppressNextPrompt = nil
            if type(self.session.clearChoices) == "function" then
                self.session:clearChoices("speaker_switch")
            end
            if self.historyPart and type(self.historyPart.setTyping) == "function" then
                self.historyPart:setTyping(nil)
            end
            local messages = self.session:loadHistory()
            if social and self.session.pausedActors[nextNpcID] == true then
                self.session.pausedActors[nextNpcID] = nil
                local resumeLine = social.ResolveResume(spec.context or {}, nextNpcID)
                if resumeLine and type(self.session.queueMessage) == "function" then
                    self.session:queueMessage("npc", resumeLine)
                end
            elseif type(messages) == "table" and #messages == 0 and node then
                local greeting = node.npc or node.message
                if type(greeting) == "function" then
                    local ok, evaluated = pcall(greeting, self.session.context, self.session)
                    greeting = ok and evaluated or nil
                end
                if greeting then
                    self.session:queueMessage("npc", greeting, {
                        portraitAnimation = node.portraitAnimation,
                    })
                end
            end
        end
        if node then
            self.session.currentNode = node
            local nextChoices = node.choices
            if type(nextChoices) == "function" then
                local okC, evaluated = pcall(nextChoices, self.session.context, self.session)
                nextChoices = okC and evaluated or {}
            end
            nextChoices = nextChoices or {}
            if self.session.pendingChoices or self.session.busy == true
                or #(self.session.queue or {}) > 0
            then
                self.session.pendingChoices = nextChoices
            else
                self.session:setChoices(nextChoices)
            end
        end
    end
    return true
end

function PsychopatzConversationView:savePartLayout(part)
    Layout.Save(part.layoutKey or part.partID, {
        x = part:getX(),
        y = part:getY(),
        width = part:getWidth(),
        height = part:getHeight(),
    }, self.width, self.height, true)
end

function PsychopatzConversationView:applySavedLayout()
    local parts = {
        portrait = self.portraitPart,
        history = self.historyPart,
        choices = self.choicesPart,
    }
    for id, part in pairs(self.extensionParts or {}) do
        parts[id] = part
    end
    local id
    local part
    for id, part in pairs(parts) do
        if part then
            local bounds = Layout.Resolve(part.layoutKey or id, self.width, self.height)
            part:setX(bounds.x)
            part:setY(bounds.y)
            part:setWidth(bounds.width)
            part:setHeight(bounds.height)
            if part.onPartResize then part:onPartResize() end
        end
    end
end

function PsychopatzConversationView:toggleEditMode()
    if self.editMode then self:clearCRTDebug() end
    self.editMode = not self.editMode
    self.portraitPart:setEditMode(self.editMode)
    self.historyPart:setEditMode(self.editMode)
    self.choicesPart:setEditMode(self.editMode)
    for _, part in pairs(self.extensionParts or {}) do
        if part.setEditMode then part:setEditMode(self.editMode) end
    end
    self.layoutButton:setTitle(self.editMode
        and buttonLabel("UI_PsychopatzConversation_SaveLayout", "Done")
        or buttonLabel("UI_PsychopatzConversation_EditLayout", "Edit layout"))
    self.resetLayoutButton:setVisible(self.editMode == true)
    self:refreshCRTDebugButton()
    self:refreshOpacityControls()
    if self.editMode then
        Animator.SkipOpen(self.animator)
        self.portraitPart:setReveal(1)
        self.historyPart:setReveal(1)
        self.choicesPart:setReveal(1)
        for _, part in pairs(self.extensionParts or {}) do
            if part.setReveal then part:setReveal(1) end
        end
    end
end

function PsychopatzConversationView:update()
    ISPanel.update(self)
    local screenW = getCore():getScreenWidth()
    local screenH = getCore():getScreenHeight()
    if self.width ~= screenW or self.height ~= screenH then
        self:setWidth(screenW)
        self:setHeight(screenH)
        self:applySavedLayout()
    end
    if self.suspended and not self.closing then
        -- Suspended conversation (e.g. kept-visible CONVERSATION LOG behind
        -- TradeWindow) skips per-frame z-order, button, and session ticks,
        -- while keeping distance/combat interruption checks active.
        local interruption = Lifecycle.Update(self)
        if interruption and not self.closing then
            self:close(interruption)
        end
        return
    end
    self:refreshCRTDebugButton()
    self:refreshOpacityControls()
    if self.openingAnimationSkipped and not self.closing then
        -- Animator.Get is authoritative for normal staged openings.  A
        -- caller that opts out must remain authoritative on every update;
        -- otherwise the first tick can put the view back into portrait-only
        -- reveal state after start() already exposed every modular part.
        Animator.SkipOpen(self.animator)
    end
    local state = Animator.Get(self.animator)
    self.animationInteractive = state.interactive
    self.portraitPart:setReveal(state.portrait)
    self.historyPart:setReveal(state.history)
    self.choicesPart:setReveal(state.choices)
    for _, part in pairs(self.extensionParts or {}) do
        if part.setReveal then part:setReveal(state.history) end
    end
    local interruption = Lifecycle.Update(self)
    if interruption and not self.closing then
        self:close(interruption)
    end
    if not self.closing and not self.editMode and not self.suspended
        and type(self.spec.refreshPresentation) == "function"
    then
        local ok, refreshed = pcall(
            self.spec.refreshPresentation,
            self
        )
        if ok and type(refreshed) == "table" and refreshed ~= self.spec then
            self:refreshConversationSpec(refreshed)
        end
    end
    if self.session and not self.editMode then self.session:update() end
    if self.closing and state.done then self:destroy() end
end

function PsychopatzConversationView:prerender()
    ISPanel.prerender(self)
    if self.suspended and self.keepHistoryWhileSuspended then
        return
    end
    self:drawRect(0, 0, self.width, self.height, 0.075, 0, 0, 0)
    if self.editMode then
        self:drawRect(0, 0, self.width, self.height, 0.32, 0, 0, 0)
        self:drawTextCentre(
            buttonLabel(
                "UI_PsychopatzConversation_EditHint",
                "Drag panels to move them; drag the bright corner to resize."
            ),
            self.width / 2,
            16,
            0.82, 0.94, 0.86, 1,
            UIFont.Small
        )
    end
end

function PsychopatzConversationView:close(reason)
    if self.closing then return end
    if self.editMode then self:toggleEditMode() end
    if type(reason) ~= "string" then reason = nil end
    self.closeReason = reason or self.closeReason or "closed"
    if (self.closeReason == "close_button" or self.closeReason == "escape")
        and self.session and self.squadStage
    then
        local social = PsychopatzCore and PsychopatzCore.Conversation
            and PsychopatzCore.Conversation.SocialLines or nil
        if not social then
            local ok, loaded = pcall(require, "PsychopatzCore/Conversation/PsychopatzConversationSocialLines")
            if ok and type(loaded) == "table" then social = loaded end
        end
        if social and type(social.ResolveFarewell) == "function" then
            local fw = social.ResolveFarewell(self.session.context or {}, self.session.npcID)
            if fw and fw.playerLine and type(self.session.append) == "function" then
                pcall(self.session.append, self.session, "player", fw.playerLine)
            end
            if fw and fw.npcReply and type(self.session.append) == "function" then
                pcall(self.session.append, self.session, "npc", fw.npcReply)
            end
        end
        if type(self.squadStage.playFarewell) == "function" then
            pcall(self.squadStage.playFarewell, self.squadStage)
        end
    end
    Lifecycle.Finish(self, self.closeReason)
    self.closing = true
    Animator.StartClosing(self.animator)
end

function PsychopatzConversationView:destroy()
    Lifecycle.Finish(self, self.closeReason or "replaced")
    if self.debugOverlay and self.debugOverlay.removeFromUIManager then
        self.debugOverlay:removeFromUIManager()
    end
    if self.pncRuntimeDebugOverlay
        and self.pncRuntimeDebugOverlay.removeFromUIManager
    then
        self.pncRuntimeDebugOverlay:removeFromUIManager()
    end
    if Conversation.instance == self then Conversation.instance = nil end
    local notifications = PsychopatzCore and PsychopatzCore.ActorNotifications or nil
    if self.spec and self.spec.sceneMode == "squad"
        and notifications and type(notifications.SetSuppressed) == "function"
    then
        notifications.SetSuppressed(false)
    end
    self:setVisible(false)
    self:removeFromUIManager()
end

function PsychopatzConversationView:onKeyRelease(key)
    if Keyboard and key == Keyboard.KEY_ESCAPE then
        if self.spec and type(self.spec.onStandardizedClose) == "function" then
            local ok = pcall(self.spec.onStandardizedClose, self, "escape", function()
                self:close("escape")
            end)
            if ok then return true end
        end
        self:close("escape")
        return true
    end
    return ISPanel.onKeyRelease(self, key)
end

function PsychopatzConversationView:new(spec)
    local width = getCore and getCore():getScreenWidth() or 1280
    local height = getCore and getCore():getScreenHeight() or 720
    local o = ISPanel:new(0, 0, width, height)
    setmetatable(o, self)
    self.__index = self
    o.spec = spec or {}
    o.animator = Animator.New()
    o.editMode = false
    o.crtDebugEnabled = false
    o.crtDebugOverrideActive = false
    o.closing = false
    o.animationInteractive = false
    o.lifecycleStarted = false
    o.lifecycleFinished = false
    o.lifecycleState = nil
    o.closeReason = nil
    return o
end

require "PsychopatzCore/UI/Conversation/PsychopatzConversationView_Parts"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationView_Controls"

return PsychopatzConversationView
