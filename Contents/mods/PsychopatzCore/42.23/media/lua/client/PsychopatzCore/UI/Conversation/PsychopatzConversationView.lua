require "ISUI/ISPanel"
require "ISUI/ISButton"
require "PsychopatzCore/Debug/PsychopatzDebug"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationAnimator"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationLifecycle"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationLayout"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationSession"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationHost"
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

local function resolveSettings()
    return PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.Settings or nil
end

function PsychopatzConversationView:isSquadMode()
    return self.spec ~= nil and self.spec.sceneMode == "squad"
end

function PsychopatzConversationView:isCRTFilterEnabled()
    if self.crtDebugOverrideActive == true then
        return self.crtDebugEnabled == true
    end
    local settings = resolveSettings()
    if settings and type(settings.IsCRTEnabled) == "function" then
        return settings.IsCRTEnabled(self:isSquadMode()) == true
    end
    local key = self:isSquadMode() and "squad_crtEnabled" or "crtEnabled"
    return not settings or not settings.Get or settings.Get(key, true) ~= false
end

function PsychopatzConversationView:isCRTDebugOn()
    return self:isCRTFilterEnabled()
end

function PsychopatzConversationView:applyCRTFilterToParts(enabled)
    local variant = enabled and "crt" or "subtle"
    if self.portraitPart and self.portraitPart.setScreenVariant then
        self.portraitPart:setScreenVariant(variant)
    end
    if self.squadStage and self.squadStage.setScreenVariant then
        self.squadStage:setScreenVariant(variant)
    end
end

function PsychopatzConversationView:setCRTDebugEnabled(enabled)
    enabled = enabled == true
    self.crtDebugEnabled = enabled
    self.crtDebugOverrideActive = false
    local settings = resolveSettings()
    if settings then
        if type(settings.SetCRTEnabled) == "function" then
            settings.SetCRTEnabled(self:isSquadMode(), enabled, true)
        elseif type(settings.Set) == "function" then
            local key = self:isSquadMode() and "squad_crtEnabled" or "crtEnabled"
            settings.Set(key, enabled, true)
        end
    end
    self:applyCRTFilterToParts(enabled)
    if self.crtDebugButton then
        self.crtDebugButton:setTitle(buttonLabel(
            enabled and "UI_PsychopatzConversation_CRTFilter_On"
                or "UI_PsychopatzConversation_CRTFilter_Off",
            enabled and "CRT Filter: ON" or "CRT Filter: OFF"
        ))
    end
    return true
end

function PsychopatzConversationView:clearCRTDebug()
    self.crtDebugOverrideActive = false
    local enabled = self:isCRTFilterEnabled()
    self.crtDebugEnabled = enabled
    self:applyCRTFilterToParts(enabled)
    if self.crtDebugButton then
        self.crtDebugButton:setTitle(buttonLabel(
            enabled and "UI_PsychopatzConversation_CRTFilter_On"
                or "UI_PsychopatzConversation_CRTFilter_Off",
            enabled and "CRT Filter: ON" or "CRT Filter: OFF"
        ))
    end
end

function PsychopatzConversationView:refreshCRTDebugButton()
    local visible = self.editMode == true
    local enabled = self:isCRTFilterEnabled()
    self:applyCRTFilterToParts(enabled)
    if self.crtDebugButton then
        self.crtDebugButton:setVisible(visible)
        self.crtDebugButton:setTitle(buttonLabel(
            enabled and "UI_PsychopatzConversation_CRTFilter_On"
                or "UI_PsychopatzConversation_CRTFilter_Off",
            enabled and "CRT Filter: ON" or "CRT Filter: OFF"
        ))
    end
end

function PsychopatzConversationView:onCRTDebugButton()
    self:setCRTDebugEnabled(not self:isCRTFilterEnabled())
end

function PsychopatzConversationView:start()
    local started, reason = Lifecycle.Begin(self)
    if not started then
        self:close(reason)
        return false
    end
    local view = self
    self.host = Conversation.Host.New(self.spec, {
        view = self,
        surface = "full",
        skipLifecycle = true,
        skipSessionUpdate = true,
        onEvent = function(eventName)
            if eventName == "spec_refreshed" then
                view:syncVisualPartsForSpec(view.host and view.host.spec or view.spec)
            end
        end,
    })
    self.spec = self.host.spec
    self.session = self.host.session
    self.host:start()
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
    else
        self.openingAnimationSkipped = false
        self.animationInteractive = false
        Animator.StartOpening(self.animator)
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

function PsychopatzConversationView:syncVisualPartsForSpec(spec)
    if type(spec) ~= "table" then return end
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
    if self.relationshipPart and type(self.relationshipPart.setRelationship) == "function" then
        self.relationshipPart:setRelationship(spec.context and spec.context.relationship or nil)
    end
    local inputPart = self.extensionParts and self.extensionParts.msgInput or nil
    if inputPart and type(inputPart.refreshControls) == "function" then
        inputPart:refreshControls()
    end
end

-- Consumers may learn new presentation-safe information while a conversation
-- is open (for example, an NPC answering "What's your name?"). Delegates to the
-- shared PsychopatzConversationHost without resetting message history.
function PsychopatzConversationView:refreshConversationSpec(spec)
    if type(spec) ~= "table" then return false end
    if self.host then
        return self.host:refreshSpec(spec)
    end
    self:syncVisualPartsForSpec(spec)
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
            local key = part.layoutKey or id
            local bounds = Layout.Resolve(key, self.width, self.height)
            if key == "portrait" and self.width > 0 and (bounds.width / self.width) >= 0.60 then
                local def = Layout.defaults and Layout.defaults.portrait
                    or { x = 0.08, y = 0.12, w = 0.24, h = 0.37 }
                bounds = {
                    x = math.floor(def.x * self.width),
                    y = math.floor(def.y * self.height),
                    width = math.floor(def.w * self.width),
                    height = math.floor(def.h * self.height),
                }
            end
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
        and self.host and self.host._dirty == true
    then
        self.host:flushDirty()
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

local BannerRenderer = require "PsychopatzCore/UI/Components/PsychopatzFactionBannerRenderer"

function PsychopatzConversationView:renderBannerOverlay()
    if self.suspended or self:isSquadMode() then return end
    local part = self.portraitPart
    local layout = part and part._bannerOverlay or nil
    if not layout or (part.reveal or 0) <= 0.18 then return end
    local ox = (part.x or 0) + layout.localX
    local oy = (part.y or 0) + layout.localY
    BannerRenderer.DrawBanner(self, layout.banner, ox, oy, layout.w, layout.h, layout)
end

function PsychopatzConversationView:render()
    ISPanel.render(self)
    self:renderBannerOverlay()
    if not self.suspended then
        local dg = PsychopatzCore and PsychopatzCore.UI and PsychopatzCore.UI.DangerGuard or nil
        if dg and type(dg.RenderAlertBanner) == "function" then
            dg.RenderAlertBanner(self)
        end
    end
end

function PsychopatzConversationView:close(reason, opts)
    if self.closing then return end
    if self.editMode then self:toggleEditMode() end
    if type(reason) ~= "string" then reason = nil end
    self.closeReason = reason or self.closeReason or "closed"
    if self.session and type(self.session.resolveAbandon) == "function" then
        self.session:resolveAbandon(self.closeReason)
    end
    local immediate = (self.closeReason == "danger") or (type(opts) == "table" and opts.immediate == true)
    local playedFarewell = false
    if (self.closeReason == "close_button" or self.closeReason == "escape")
        and self.session and self.squadStage
        and not (self.spec and self.spec.suppressFarewellOnClose == true)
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
                pcall(self.session.append, self.session, "npc", fw.npcReply, {
                    performance = { act = "FAREWELL" },
                })
                playedFarewell = true
            end
        end
        if type(self.squadStage.playFarewell) == "function" then
            pcall(self.squadStage.playFarewell, self.squadStage)
        end
    end
    if not playedFarewell and self.session and self.session.conversationID then
        local perf = PsychopatzCore and PsychopatzCore.Performance
            and PsychopatzCore.Performance.Pipeline or nil
        if perf and type(perf.StopSurface) == "function" then
            pcall(perf.StopSurface, self.session.conversationID)
        end
    end
    Lifecycle.Finish(self, self.closeReason)
    self.closing = true
    if immediate then
        self:destroy()
        return
    end
    Animator.StartClosing(self.animator)
end

function PsychopatzConversationView:destroy()
    if self.host and not self.host.closed then
        self.host:close(self.closeReason or "replaced")
    end
    Lifecycle.Finish(self, self.closeReason or "replaced")
    if self.debugOverlay and self.debugOverlay.removeFromUIManager then
        self.debugOverlay:removeFromUIManager()
    end
    if self.pncRuntimeDebugOverlay
        and self.pncRuntimeDebugOverlay.removeFromUIManager
    then
        self.pncRuntimeDebugOverlay:removeFromUIManager()
    end
    local closeCallback = self.spec and self.spec.onClosed or nil
    local wasUserClose = self.closing == true
    local closeReason = self.closeReason
    if Conversation.instance == self then Conversation.instance = nil end
    local notifications = PsychopatzCore and PsychopatzCore.ActorNotifications or nil
    if not Conversation.instance
        and notifications and type(notifications.SetSuppressed) == "function"
    then
        notifications.SetSuppressed(false)
    end
    if wasUserClose and type(closeCallback) == "function" then
        pcall(closeCallback, closeReason)
    end
    if self.squadStage then
        for i = 1, #(self.squadStage.slots or {}) do
            local s = self.squadStage.slots[i]
            local mv = s and s.panel and s.panel.modelView or nil
            if mv then
                if mv.javaObject and type(mv.javaObject.setAnimate) == "function" then
                    pcall(mv.javaObject.setAnimate, mv.javaObject, false)
                end
                if mv.setVisible then mv:setVisible(false) end
            end
            if s and s.panel and s.panel.setVisible then s.panel:setVisible(false) end
        end
        if self.squadStage.setVisible then self.squadStage:setVisible(false) end
    end
    if self.portraitPart and self.portraitPart.portrait and self.portraitPart.portrait.modelView then
        local mv = self.portraitPart.portrait.modelView
        if mv.javaObject and type(mv.javaObject.setAnimate) == "function" then
            pcall(mv.javaObject.setAnimate, mv.javaObject, false)
        end
        if mv.setVisible then mv:setVisible(false) end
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

local okDG, DangerGuard = pcall(require, "PsychopatzCore/UI/Conversation/PsychopatzConversationDangerGuard")
if okDG and type(DangerGuard) == "table" and type(DangerGuard.RegisterGuardedSurface) == "function" then
    DangerGuard.RegisterGuardedSurface("psychopatzcore:conversation_view", {
        priority = 50,
        isOpen = function()
            local v = Conversation and Conversation.instance or nil
            return v ~= nil and v.closing ~= true
        end,
        getContext = function()
            local v = Conversation and Conversation.instance or nil
            if not v or v.closing == true then return nil end
            local spec = v.spec or {}
            local ctx = spec.context or {}
            local entry = ctx.entry or {}
            local isRadio = tostring(spec.mode or "") == "radio"
                or tostring(spec.surfaceProfile or "") == "radio"
                or (type(spec.channel) == "table" and spec.channel.isRemote == true)
                or tostring(ctx.channel or "") == "radio"
            return {
                player = ctx.player or currentPlayer(),
                speakerNPC = spec.character or entry.zombie,
                speakerID = spec.npcID or entry.id,
                speakerName = ctx.npcName or spec.npcName or spec.publicName,
                speakerRecord = entry.record,
                allowHostileParley = ctx.allowHostileParley == true,
                guardThreats = ctx.guardThreats ~= false,
                isRadio = isRadio,
            }
        end,
        warn = function(info)
            local v = Conversation and Conversation.instance or nil
            if not v or v.closing == true then return end
            if v.squadStage and type(v.squadStage.applyAlertStance) == "function" then
                pcall(v.squadStage.applyAlertStance, v.squadStage, true, info)
            end
            if not v.suspended and v.session and info and info.text then
                local meta = {
                    portraitAnimation = "shrug",
                    source = { eventType = "conversation_safety" },
                    performance = { branch = "DANGER_WARNING" },
                }
                if type(v.session.append) == "function" then
                    pcall(v.session.append, v.session, "npc", { text = info.text, fallback = info.text }, meta)
                end
            end
        end,
        abortWarn = function(info)
            local v = Conversation and Conversation.instance or nil
            if not v or v.closing == true then return end
            if v.squadStage and type(v.squadStage.applyAlertStance) == "function" then
                pcall(v.squadStage.applyAlertStance, v.squadStage, false)
            end
            if not v.suspended and v.session and info and info.text and type(v.session.append) == "function" then
                pcall(v.session.append, v.session, "npc", { text = info.text, fallback = info.text })
            end
        end,
        close = function(reason, opts)
            local v = Conversation and Conversation.instance or nil
            if v and v.closing ~= true then
                v:close(reason or "danger", opts or { immediate = true })
            end
        end,
    })
end

return PsychopatzConversationView
