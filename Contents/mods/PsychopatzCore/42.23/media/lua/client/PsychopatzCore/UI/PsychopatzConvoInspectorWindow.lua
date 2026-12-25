-- Unified PsychopatzCore Convo & Beats Inspector Window.
-- Tab 1: LIVE FEED | Tab 2: DIALOGUES | Tab 3: BEATS BRAIN.

require "PsychopatzCore/UI/PsychopatzUI"
require "PsychopatzCore/UI/PsychopatzDebugHubWindow"
require "PsychopatzCore/Conversation/PsychopatzConvoInspector"
require "ISUI/ISComboBox"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoInspectorUI = PsychopatzCore.ConvoInspectorUI or {}

local InspectorUI = PsychopatzCore.ConvoInspectorUI
local Inspector = PsychopatzCore.ConvoInspector
local UI = PsychopatzCore.UI
local Theme = UI.Theme
local Layout = UI.Layout

local ROLE_OPTIONS = { "(auto)", "colonist", "companion", "trader", "survivor", "looter", "bandit", "guard" }
local BOND_OPTIONS = { "(auto)", "stranger", "friend", "lover", "spouse", "family", "rival" }
local MOOD_OPTIONS = { "(auto)", "calm", "cheerful", "tired", "stressed", "unhappy", "hungry", "in_pain" }
local TIME_OPTIONS = { "(auto)", "dawn", "day", "dusk", "night" }

local function drawTwoLineRow(list, y, entry, alternate)
    local item = entry.item or {}
    UI.DrawListSelection(list, y, list.itemheight, list.selected == entry.index, alternate)
    local color = Theme.colors.text
    local muted = Theme.colors.textMuted
    if item.status == "SPOKE" then
        color = Theme.colors.success or color
    elseif item.status == "SKIPPED" or item.status == "CLIENT_DROP" or item.status == "DROP" then
        color = Theme.colors.warning or color
    end
    list:drawText(
        Layout.Ellipsize(tostring(item.label or item.summary or ""), UIFont.Small, list:getWidth() - 14),
        7, y + 3, color.r, color.g, color.b, color.a, UIFont.Small
    )
    list:drawText(
        Layout.Ellipsize(tostring(item.detail or ""), UIFont.Small, list:getWidth() - 14),
        7, y + 20, muted.r, muted.g, muted.b, muted.a, UIFont.Small
    )
    return y + list.itemheight
end

local function makeCombo(parent, values)
    local combo = ISComboBox:new(0, 0, 140, 22, parent, nil)
    combo:initialise()
    combo:instantiate()
    for i = 1, #values do combo:addOptionWithData(values[i], values[i]) end
    combo:selectData(values[1])
    parent:addChild(combo)
    return combo
end

local function setButtonVariant(btn, variant)
    if not btn then return end
    btn.variant = variant
    if UI and type(UI.ApplyButtonVariant) == "function" then
        pcall(UI.ApplyButtonVariant, btn, variant)
    end
end

ISPsychopatzConvoInspectorWindow = PsychopatzWindow:derive("ISPsychopatzConvoInspectorWindow")

function ISPsychopatzConvoInspectorWindow:initialise()
    PsychopatzWindow.initialise(self)
end

function ISPsychopatzConvoInspectorWindow:createChildren()
    PsychopatzWindow.createChildren(self)
    self.activeTab = "feed"
    self.providerFilter = "ALL"
    self.lastAutoRefreshAt = 0
    self.lastTestResult = nil
    self.detectedDialogueCount = 0

    self.tabFeedBtn = UI.CreateButton(self, {
        id = "tab_feed", title = "LIVE FEED", target = self,
        onclick = function() self:setTab("feed") end, variant = "primary",
    })
    self.tabDialoguesBtn = UI.CreateButton(self, {
        id = "tab_dialogues", title = "DIALOGUES", target = self,
        onclick = function() self:setTab("dialogues") end, variant = "quiet",
    })
    self.tabBrainBtn = UI.CreateButton(self, {
        id = "tab_brain", title = "BEATS BRAIN", target = self,
        onclick = function() self:setTab("brain") end, variant = "quiet",
    })
    self.providerCombo = ISComboBox:new(0, 0, 150, 24, self, self.onProviderChanged)
    self.providerCombo:initialise(); self.providerCombo:instantiate()
    self:addChild(self.providerCombo)

    self.captureBtn = UI.CreateButton(self, {
        id = "toggle_capture", title = "CAPTURE: OFF", target = self,
        onclick = function() self:onToggleCapture() end, variant = "quiet",
    })
    self.probeBtn = UI.CreateButton(self, {
        id = "probe_chat", title = "TRIGGER CHAT", target = self,
        onclick = function() self:onProbeLocalChat() end, variant = "primary",
    })
    self.clearBtn = UI.CreateButton(self, {
        id = "clear_feed", title = "CLEAR", target = self,
        onclick = function() self:onClearCapture() end, variant = "quiet",
    })
    self.refreshBtn = UI.CreateButton(self, {
        id = "refresh_all", title = "REFRESH", target = self,
        onclick = function() self:refreshAll(true) end, variant = "quiet",
    })

    self.feedList = UI.CreateList(self, { itemHeight = 38, doDrawItem = drawTwoLineRow })
    self.feedDetailKV = UI.CreateKeyValueList(self, {
        itemHeight = 24, labelX = 8, labelY = 4, valueY = 4,
        valueX = 160, valueRightPadding = 8,
    })

    self.dialogueSearch = UI.CreateTextEntry(self, {
        x = 0, y = 0, width = 240, height = 24,
        tooltip = "Search detected dialogues...",
    })
    self.dialogueSearch.onTextChange = function() self:refreshDialogues() end
    self.dialoguesList = UI.CreateList(self, { itemHeight = 38, doDrawItem = drawTwoLineRow })
    self.dialogueLinesList = UI.CreateList(self, { itemHeight = 38, doDrawItem = drawTwoLineRow })

    self.speakerCombo = ISComboBox:new(0, 0, 160, 22, self, nil)
    self.speakerCombo:initialise(); self.speakerCombo:instantiate(); self:addChild(self.speakerCombo)
    self.listenerCombo = ISComboBox:new(0, 0, 160, 22, self, nil)
    self.listenerCombo:initialise(); self.listenerCombo:instantiate(); self:addChild(self.listenerCombo)

    self.roleCombo = makeCombo(self, ROLE_OPTIONS)
    self.bondCombo = makeCombo(self, BOND_OPTIONS)
    self.moodCombo = makeCombo(self, MOOD_OPTIONS)
    self.timeCombo = makeCombo(self, TIME_OPTIONS)
    self.speakNowBtn = UI.CreateButton(self, {
        id = "speak_now", title = "SPEAK NOW", target = self,
        onclick = function() self:onSpeakNow() end, variant = "success",
    })

    self.brainKV = UI.CreateKeyValueList(self, {
        itemHeight = 24, labelX = 8, labelY = 4, valueY = 4,
        valueX = 195, valueRightPadding = 8,
    })
    self.nearbyList = UI.CreateList(self, { itemHeight = 38, doDrawItem = drawTwoLineRow })

    self:rebuildProviderCombo()
    self:syncTabButtonStates()
    self:syncCaptureButton()
    self:applyTabVisibility()
    self:requestResponsiveLayout(true)
    self:refreshAll(true)
end

function ISPsychopatzConvoInspectorWindow:rebuildProviderCombo()
    if not self.providerCombo then return end
    self.providerCombo:clear()
    self.providerCombo:addOptionWithData("All Mods", "ALL")
    local list = Inspector.ListProviders()
    for i = 1, #list do self.providerCombo:addOptionWithData(list[i].label, list[i].id) end
    self.providerCombo:selectData(self.providerFilter or "ALL")
end

function ISPsychopatzConvoInspectorWindow:onProviderChanged()
    self.providerFilter = self.providerCombo and self.providerCombo:getOptionData(self.providerCombo.selected) or "ALL"
    self:refreshAll(true)
end

function ISPsychopatzConvoInspectorWindow:syncTabButtonStates()
    setButtonVariant(self.tabFeedBtn, self.activeTab == "feed" and "primary" or "quiet")
    setButtonVariant(self.tabDialoguesBtn, self.activeTab == "dialogues" and "primary" or "quiet")
    setButtonVariant(self.tabBrainBtn, self.activeTab == "brain" and "primary" or "quiet")
end

function ISPsychopatzConvoInspectorWindow:syncCaptureButton()
    if not self.captureBtn then return end
    local on = Inspector.IsCaptureEnabled()
    self.captureBtn:setTitle(on and "CAPTURE: ON" or "CAPTURE: OFF")
    setButtonVariant(self.captureBtn, on and "success" or "quiet")
end

function ISPsychopatzConvoInspectorWindow:setTab(tab)
    self.activeTab = (tab == "dialogues" or tab == "brain") and tab or "feed"
    self:syncTabButtonStates()
    self:applyTabVisibility()
    self:refreshAll(false)
end

function ISPsychopatzConvoInspectorWindow:applyTabVisibility()
    local isFeed, isDialogues, isBrain = self.activeTab == "feed", self.activeTab == "dialogues", self.activeTab == "brain"
    for _, w in ipairs({ self.feedList, self.feedDetailKV }) do if w and w.setVisible then w:setVisible(isFeed) end end
    for _, w in ipairs({
        self.dialogueSearch, self.dialoguesList, self.dialogueLinesList,
        self.speakerCombo, self.listenerCombo,
        self.roleCombo, self.bondCombo, self.moodCombo, self.timeCombo, self.speakNowBtn,
    }) do if w and w.setVisible then w:setVisible(isDialogues) end end
    for _, w in ipairs({ self.brainKV, self.nearbyList }) do if w and w.setVisible then w:setVisible(isBrain) end end
end

function ISPsychopatzConvoInspectorWindow:onResponsiveLayout()
    local rect = self:getContentRect({ top = 32, bottom = 10 })
    local gap, x = 8, rect.x
    Layout.SetBounds(self.tabFeedBtn, x, rect.y, 98, 26); x = x + 104
    Layout.SetBounds(self.tabDialoguesBtn, x, rect.y, 102, 26); x = x + 108
    Layout.SetBounds(self.tabBrainBtn, x, rect.y, 108, 26); x = x + 116
    Layout.SetBounds(self.providerCombo, x, rect.y + 1, 138, 24)

    local rx = rect.x + rect.width
    Layout.SetBounds(self.refreshBtn, rx - 82, rect.y, 82, 26); rx = rx - 88
    Layout.SetBounds(self.clearBtn, rx - 68, rect.y, 68, 26); rx = rx - 74
    Layout.SetBounds(self.probeBtn, rx - 122, rect.y, 122, 26); rx = rx - 128
    Layout.SetBounds(self.captureBtn, rx - 118, rect.y, 118, 26)

    local bodyY = rect.y + 52
    local bodyH = math.max(200, rect.height - 52)
    local leftW = math.max(300, math.floor(rect.width * 0.46))
    local rightX = rect.x + leftW + gap
    local rightW = math.max(260, rect.width - leftW - gap)

    self.layout = {
        left = { x = rect.x, y = bodyY, width = leftW, height = bodyH },
        right = { x = rightX, y = bodyY, width = rightW, height = bodyH },
    }
    Layout.SetBounds(self.feedList, rect.x, bodyY, leftW, bodyH)
    Layout.SetBounds(self.feedDetailKV, rightX, bodyY, rightW, bodyH)
    Layout.SetBounds(self.dialogueSearch, rect.x, bodyY, leftW, 24)
    Layout.SetBounds(self.dialoguesList, rect.x, bodyY + 28, leftW, math.max(120, bodyH - 28))

    local linesH = math.max(100, bodyH - 166 - 26)
    Layout.SetBounds(self.dialogueLinesList, rightX, bodyY, rightW, linesH)

    local ty = bodyY + linesH + 26
    local halfW = math.floor((rightW - 10) / 2)
    local labelW = 64
    local comboW = math.max(70, halfW - labelW)
    self.testerLayout = { x = rightX, y = ty, width = rightW, halfW = halfW, labelW = labelW }
    Layout.SetBounds(self.speakerCombo, rightX + labelW, ty, comboW, 22)
    Layout.SetBounds(self.listenerCombo, rightX + halfW + 10 + labelW, ty, comboW, 22)
    Layout.SetBounds(self.roleCombo, rightX + labelW, ty + 28, comboW, 22)
    Layout.SetBounds(self.bondCombo, rightX + halfW + 10 + labelW, ty + 28, comboW, 22)
    Layout.SetBounds(self.moodCombo, rightX + labelW, ty + 56, comboW, 22)
    Layout.SetBounds(self.timeCombo, rightX + halfW + 10 + labelW, ty + 56, comboW, 22)
    Layout.SetBounds(self.speakNowBtn, rightX, ty + 88, 130, 28)

    Layout.SetBounds(self.brainKV, rect.x, bodyY, leftW, bodyH)
    Layout.SetBounds(self.nearbyList, rightX, bodyY, rightW, bodyH)
end

require "PsychopatzCore/UI/PsychopatzConvoInspectorWindow_Tabs"

function ISPsychopatzConvoInspectorWindow:close()
    PsychopatzWindow.close(self)
    if InspectorUI.instance == self then InspectorUI.instance = nil end
end

function ISPsychopatzConvoInspectorWindow:new(x, y, width, height, options)
    local o = PsychopatzWindow:new(x, y, width, height, options)
    setmetatable(o, self); self.__index = self
    return o
end

function InspectorUI.Open()
    if InspectorUI.instance then
        InspectorUI.instance:setVisible(true)
        InspectorUI.instance:bringToTop()
        InspectorUI.instance:rebuildProviderCombo()
        InspectorUI.instance:refreshAll(true)
        return InspectorUI.instance
    end
    local win = UI.NewWindow(ISPsychopatzConvoInspectorWindow, {
        title = "CONVO & BEATS INSPECTOR", resizable = true,
        persistenceKey = "PsychopatzCore.ConvoInspector",
        responsiveSpec = {
            width = 1120, height = 700, minWidth = 820, minHeight = 520,
            maxWidth = 1600, maxHeight = 1000,
        },
    })
    win:initialise(); win:instantiate(); win:addToUIManager()
    InspectorUI.instance = win
    return win
end

function InspectorUI.Close()
    if InspectorUI.instance then InspectorUI.instance:close() end
end

function InspectorUI.Toggle()
    if InspectorUI.instance and InspectorUI.instance:getIsVisible() then
        InspectorUI.Close()
        return false
    end
    return InspectorUI.Open() ~= nil
end

if PsychopatzCore.DebugHub and type(PsychopatzCore.DebugHub.RegisterTool) == "function" then
    PsychopatzCore.DebugHub.RegisterTool({
        id = "psychopatz.convoInspector", source = "Psychopatz Core", order = 65,
        title = "Convo & Beats Inspector",
        description = "Live speech feed, all detected Dialogue pools, labeled tester, and Beats Brain / nearby NPC readiness across mods.",
        action = function() InspectorUI.Open() end,
    })
end

return InspectorUI
