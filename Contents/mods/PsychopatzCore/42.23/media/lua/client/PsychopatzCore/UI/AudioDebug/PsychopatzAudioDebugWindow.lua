-- Unified Core Audio & Performance Debug Window (promoted from ProjectHoomans).
-- Provides 3 tabs for both ProjectHoomans and standalone DynamicTrading:
--   1. Dialogues (all 46 Build 42 base-game voice suffixes + style/type/pitch)
--   2. SFX (all ScriptManager / GameSounds categories)
--   3. Performance & Portrait (live 3D portrait + register/channel/stealth/death audition)
-- Kahlua2-safe Lua 5.1.

require "ISUI/ISPanel"
require "ISUI/ISLabel"
require "ISUI/ISTabPanel"
require "ISUI/ISComboBox"
require "PsychopatzCore/UI/PsychopatzUI"
require "PsychopatzCore/UI/AudioDebug/PsychopatzAudioDebugModel"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.AudioDebugUI = PsychopatzCore.AudioDebugUI or {}

local AudioUI = PsychopatzCore.AudioDebugUI
local Model = PsychopatzCore.AudioDebug
local UI = PsychopatzCore.UI
local Theme = UI.Theme
local Layout = UI.Layout
local CoreTranslation = PsychopatzCore.Translation

local function tr(key, fallback)
    if CoreTranslation and CoreTranslation.GetKey then
        return CoreTranslation.GetKey(key, fallback)
    end
    local value = getText and getText(key) or nil
    if value and value ~= "" and value ~= key then return value end
    return fallback or key
end

local TEXT = {
    title       = tr("UI_PsychopatzCore_AudioDebug_Title", "AUDIO & PERFORMANCE DEBUG"),
    dialogues   = tr("UI_PsychopatzCore_AudioDebug_Dialogues", "Dialogues"),
    sfx         = tr("UI_PsychopatzCore_AudioDebug_SFX", "SFX"),
    performance = tr("UI_PsychopatzCore_AudioDebug_Performance", "Performance & Portrait"),
    style       = tr("UI_PsychopatzCore_AudioDebug_Style", "VOICE STYLE"),
    voiceType   = tr("UI_PsychopatzCore_AudioDebug_VoiceType", "VOICE TYPE"),
    pitch       = tr("UI_PsychopatzCore_AudioDebug_Pitch", "PITCH"),
    register    = tr("UI_PsychopatzCore_AudioDebug_Register", "REGISTER"),
    channel     = tr("UI_PsychopatzCore_AudioDebug_Channel", "CHANNEL"),
    searchVoice = tr("UI_PsychopatzCore_AudioDebug_SearchVoice", "SEARCH VOICE"),
    searchSFX   = tr("UI_PsychopatzCore_AudioDebug_SearchSFX", "SEARCH SFX"),
    category    = tr("UI_PsychopatzCore_AudioDebug_Category", "CATEGORY"),
    play        = tr("UI_PsychopatzCore_AudioDebug_Play", "PLAY"),
    stop        = tr("UI_PsychopatzCore_AudioDebug_Stop", "STOP"),
    reset       = tr("UI_PsychopatzCore_AudioDebug_Reset", "RESET"),
    refresh     = tr("UI_PsychopatzCore_AudioDebug_Refresh", "REFRESH"),
    metrics     = tr("UI_PsychopatzCore_AudioDebug_Metrics", "METRICS"),
    localPlayer = tr("UI_PsychopatzCore_AudioDebug_LocalPlayer", "LOCAL PLAYER"),
    noPlayer    = tr("UI_PsychopatzCore_AudioDebug_NoPlayer", "NO LOCAL PLAYER"),
    noSelection = tr("UI_PsychopatzCore_AudioDebug_NoSelection", "NO AUDIO SELECTED"),
    playFailed  = tr("UI_PsychopatzCore_AudioDebug_PlayFailed", "PLAY FAILED"),
    stopped     = tr("UI_PsychopatzCore_AudioDebug_Stopped", "STOPPED"),
    resetDone   = tr("UI_PsychopatzCore_AudioDebug_ResetDone", "RESET TO PLAYER"),
}

local function makeLabel(parent, value, colorName)
    local color = Theme.colors[colorName or "text"] or Theme.colors.text
    local label = ISLabel:new(0, 0, 20, tostring(value or ""),
        color.r, color.g, color.b, color.a, UIFont.Small, true)
    label:initialise()
    label.psychopatzThemeColorName = colorName or "text"
    parent:addChild(label)
    return label
end

local function setLabel(label, value)
    UI.SetLabelText(label, value)
end

local function makeCombo(parent, target, callback)
    local combo = ISComboBox:new(0, 0, 1, 26, target, callback)
    combo:initialise()
    combo:instantiate()
    parent:addChild(combo)
    return combo
end

local function selectedItem(list)
    local row = list and list:getItem() or nil
    return row and row.item or nil
end

local function drawVoiceItem(list, y, row, alternate)
    local event = row.item
    UI.DrawListSelection(list, y, list.itemheight, list.selected == row.index, alternate)
    local title = tostring(event.suffix or "")
    local detail = tostring(event.category or "Voice")
    if event.semanticID then
        detail = detail .. " | " .. tostring(event.semanticID)
    end
    list:drawText(Layout.Ellipsize(title, UIFont.Small, list:getWidth() - 14), 8, y + 4,
        Theme.colors.text.r, Theme.colors.text.g, Theme.colors.text.b, Theme.colors.text.a, UIFont.Small)
    list:drawText(Layout.Ellipsize(detail, UIFont.Small, list:getWidth() - 14), 8, y + 22,
        Theme.colors.textMuted.r, Theme.colors.textMuted.g, Theme.colors.textMuted.b, Theme.colors.textMuted.a, UIFont.Small)
    return y + list.itemheight
end

local function drawSFXItem(list, y, row, alternate)
    local sound = row.item
    UI.DrawListSelection(list, y, list.itemheight, list.selected == row.index, alternate)
    list:drawText(Layout.Ellipsize(tostring(sound.name or ""), UIFont.Small, list:getWidth() - 14), 8, y + 4,
        Theme.colors.text.r, Theme.colors.text.g, Theme.colors.text.b, Theme.colors.text.a, UIFont.Small)
    list:drawText(Layout.Ellipsize(tostring(sound.category or ""), UIFont.Small, list:getWidth() - 14), 8, y + 22,
        Theme.colors.textMuted.r, Theme.colors.textMuted.g, Theme.colors.textMuted.b, Theme.colors.textMuted.a, UIFont.Small)
    return y + list.itemheight
end

AudioUI.Internal = AudioUI.Internal or {}
local Internal = AudioUI.Internal
Internal.TEXT = TEXT
Internal.Model = Model
Internal.UI = UI
Internal.Theme = Theme
Internal.Layout = Layout
Internal.makeLabel = makeLabel
Internal.setLabel = setLabel
Internal.makeCombo = makeCombo
Internal.selectedItem = selectedItem
Internal.drawVoiceItem = drawVoiceItem
Internal.drawSFXItem = drawSFXItem

require "PsychopatzCore/UI/AudioDebug/PsychopatzAudioDebugWindow_Dialogue"
require "PsychopatzCore/UI/AudioDebug/PsychopatzAudioDebugWindow_SFX"
require "PsychopatzCore/UI/AudioDebug/PsychopatzAudioDebugWindow_Performance"

ISPsychopatzAudioDebugWindow = PsychopatzWindow:derive("ISPsychopatzAudioDebugWindow")

function ISPsychopatzAudioDebugWindow:initialise()
    PsychopatzWindow.initialise(self)
end

function ISPsychopatzAudioDebugWindow:createChildren()
    PsychopatzWindow.createChildren(self)
    self.tabPanel = ISTabPanel:new(0, self:titleBarHeight(), self.width,
        self.height - self:titleBarHeight() - self:resizeWidgetHeight())
    self.tabPanel:initialise()
    self.tabPanel:instantiate()
    self.tabPanel.tabPadX = Layout.Pixels(10, self.uiScale)
    self.tabPanel.equalTabWidth = false
    self.tabPanel.allowDraggingTabs = false
    self.tabPanel.allowTornOffTabs = false
    self:addChild(self.tabPanel)

    self.dialoguesTab = ISPsychopatzAudioDebugDialoguesTab:new(
        0, self.tabPanel.tabHeight, self.tabPanel.width,
        self.tabPanel.height - self.tabPanel.tabHeight)
    self.dialoguesTab:initialise()
    self.dialoguesTab:instantiate()
    self.tabPanel:addView(TEXT.dialogues, self.dialoguesTab)

    self.sfxTab = ISPsychopatzAudioDebugSFXTab:new(
        0, self.tabPanel.tabHeight, self.tabPanel.width,
        self.tabPanel.height - self.tabPanel.tabHeight)
    self.sfxTab:initialise()
    self.sfxTab:instantiate()
    self.tabPanel:addView(TEXT.sfx, self.sfxTab)

    self.performanceTab = ISPsychopatzAudioDebugPerformanceTab:new(
        0, self.tabPanel.tabHeight, self.tabPanel.width,
        self.tabPanel.height - self.tabPanel.tabHeight)
    self.performanceTab:initialise()
    self.performanceTab:instantiate()
    self.tabPanel:addView(TEXT.performance, self.performanceTab)

    self:onResponsiveLayout()
end

function ISPsychopatzAudioDebugWindow:selectTab(tabName)
    if not self.tabPanel or not tabName then return end
    local wanted = string.lower(tostring(tabName))
    local label = nil
    if wanted == "performance" or wanted == "portrait" then
        label = TEXT.performance
    elseif wanted == "sfx" then
        label = TEXT.sfx
    elseif wanted == "dialogues" or wanted == "dialogue" then
        label = TEXT.dialogues
    end
    if label and type(self.tabPanel.activateView) == "function" then
        pcall(self.tabPanel.activateView, self.tabPanel, label)
    end
end

function ISPsychopatzAudioDebugWindow:onResponsiveLayout()
    if not self.tabPanel then return end
    local titleHeight = self:titleBarHeight()
    local resizeHeight = self:resizeWidgetHeight()
    local top = titleHeight + 8
    local panelHeight = math.max(1, self.height - top - resizeHeight - 8)
    local panelWidth = math.max(1, self.width - 20)
    Layout.SetBounds(self.tabPanel, 10, top, panelWidth, panelHeight)
    local viewHeight = math.max(1, panelHeight - self.tabPanel.tabHeight)
    for _, view in ipairs({ self.dialoguesTab, self.sfxTab, self.performanceTab }) do
        if view then
            Layout.SetBounds(view, 0, self.tabPanel.tabHeight, panelWidth, viewHeight)
            view:onResponsiveLayout()
        end
    end
end

function ISPsychopatzAudioDebugWindow:close()
    Model.StopAll(Model.GetCurrentPlayer())
    self:setVisible(false)
    self:removeFromUIManager()
    AudioUI.instance = nil
end

function ISPsychopatzAudioDebugWindow:new(x, y, width, height, options)
    local object = PsychopatzWindow:new(x, y, width, height, options)
    setmetatable(object, self)
    self.__index = self
    return object
end

local function canUseDebug()
    local dbg = PsychopatzCore and PsychopatzCore.Debug or nil
    if dbg and type(dbg.CanUse) == "function" then
        return dbg.CanUse(getPlayer and getPlayer() or nil) == true
    end
    if isDebugEnabled and isDebugEnabled() then return true end
    return false
end

function AudioUI.Open(initialTab)
    if not canUseDebug() then return nil end
    local window = AudioUI.instance
    if not window then
        window = UI.NewWindow(ISPsychopatzAudioDebugWindow, {
            title = TEXT.title,
            persistenceKey = "psychopatz.audioDebug",
            responsiveSpec = {
                width = 920,
                height = 640,
                minWidth = 640,
                minHeight = 460,
                maxWidth = 1440,
                maxHeight = 960,
            },
        })
        window:initialise()
        window:instantiate()
        AudioUI.instance = window
    end
    window:addToUIManager()
    window:setVisible(true)
    window:bringToTop()
    if initialTab then window:selectTab(initialTab) end
    window:requestResponsiveLayout(true)
    return window
end

function AudioUI.Toggle(initialTab)
    if AudioUI.instance and AudioUI.instance:getIsVisible() then
        AudioUI.instance:close()
        return false
    end
    return AudioUI.Open(initialTab) ~= nil
end

function AudioUI.Reset()
    if AudioUI.instance then
        Model.StopAll(Model.GetCurrentPlayer())
        if AudioUI.instance.removeFromUIManager then
            AudioUI.instance:removeFromUIManager()
        end
    end
    AudioUI.instance = nil
end

if Events and Events.OnResetLua then
    Events.OnResetLua.Add(AudioUI.Reset)
end

return AudioUI
