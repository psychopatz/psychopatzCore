-- Unified PsychopatzCore Convo & Beats Inspector Window.
-- Works standalone for DynamicTrading, with ProjectHoomans, or any adopter
-- registering a provider via PsychopatzCore.ConvoInspector.RegisterProvider().
--   Tab 1 (LIVE FEED):   Real-time spoken lines, skipped beats, & client drops.
--   Tab 2 (DIALOGUES):   All detected .convo / dialogue pools + labeled tester.
--   Tab 3 (BEATS BRAIN): Sandbox pacing, funnel, skip reasons, & nearby NPCs.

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

local function selectedItem(list)
    local entry = list and list:getItem()
    return entry and entry.item or nil
end

local function clearList(list)
    if not list then return end
    list:clear()
    if list.setYScroll then list:setYScroll(0) end
end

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
    for i = 1, #values do
        combo:addOptionWithData(values[i], values[i])
    end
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

    -- Top navigation & actions
    self.tabFeedBtn = UI.CreateButton(self, {
        id = "tab_feed", title = "LIVE FEED",
        target = self, onclick = function() self:setTab("feed") end,
        variant = "primary",
    })
    self.tabDialoguesBtn = UI.CreateButton(self, {
        id = "tab_dialogues", title = "DIALOGUES",
        target = self, onclick = function() self:setTab("dialogues") end,
        variant = "quiet",
    })
    self.tabBrainBtn = UI.CreateButton(self, {
        id = "tab_brain", title = "BEATS BRAIN",
        target = self, onclick = function() self:setTab("brain") end,
        variant = "quiet",
    })
    self.providerCombo = ISComboBox:new(0, 0, 150, 24, self, self.onProviderChanged)
    self.providerCombo:initialise()
    self.providerCombo:instantiate()
    self:addChild(self.providerCombo)

    self.captureBtn = UI.CreateButton(self, {
        id = "toggle_capture", title = "CAPTURE: OFF",
        target = self, onclick = function() self:onToggleCapture() end,
        variant = "quiet",
    })
    self.probeBtn = UI.CreateButton(self, {
        id = "probe_chat", title = "TRIGGER CHAT",
        target = self, onclick = function() self:onProbeLocalChat() end,
        variant = "primary",
    })
    self.clearBtn = UI.CreateButton(self, {
        id = "clear_feed", title = "CLEAR",
        target = self, onclick = function() self:onClearCapture() end,
        variant = "quiet",
    })
    self.refreshBtn = UI.CreateButton(self, {
        id = "refresh_all", title = "REFRESH",
        target = self, onclick = function() self:refreshAll(true) end,
        variant = "quiet",
    })

    -- Tab 1: LIVE FEED
    self.feedList = UI.CreateList(self, { itemHeight = 38, doDrawItem = drawTwoLineRow })
    self.feedDetailKV = UI.CreateKeyValueList(self, {
        itemHeight = 24, labelX = 8, labelY = 4, valueY = 4,
        valueX = 160, valueRightPadding = 8,
    })

    -- Tab 2: DIALOGUES + Labeled Quick Tester
    self.dialogueSearch = UI.CreateTextEntry(self, {
        x = 0, y = 0, width = 240, height = 24,
        tooltip = "Search detected dialogues...",
    })
    self.dialogueSearch.onTextChange = function() self:refreshDialogues() end
    self.dialoguesList = UI.CreateList(self, { itemHeight = 38, doDrawItem = drawTwoLineRow })
    self.dialogueLinesList = UI.CreateList(self, { itemHeight = 38, doDrawItem = drawTwoLineRow })

    self.speakerCombo = ISComboBox:new(0, 0, 160, 22, self, nil)
    self.speakerCombo:initialise()
    self.speakerCombo:instantiate()
    self:addChild(self.speakerCombo)

    self.listenerCombo = ISComboBox:new(0, 0, 160, 22, self, nil)
    self.listenerCombo:initialise()
    self.listenerCombo:instantiate()
    self:addChild(self.listenerCombo)

    self.roleCombo = makeCombo(self, ROLE_OPTIONS)
    self.bondCombo = makeCombo(self, BOND_OPTIONS)
    self.moodCombo = makeCombo(self, MOOD_OPTIONS)
    self.timeCombo = makeCombo(self, TIME_OPTIONS)
    self.speakNowBtn = UI.CreateButton(self, {
        id = "speak_now", title = "SPEAK NOW",
        target = self, onclick = function() self:onSpeakNow() end,
        variant = "success",
    })

    -- Tab 3: BEATS BRAIN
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
    for i = 1, #list do
        self.providerCombo:addOptionWithData(list[i].label, list[i].id)
    end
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
    if tab == "dialogues" or tab == "brain" then
        self.activeTab = tab
    else
        self.activeTab = "feed"
    end
    self:syncTabButtonStates()
    self:applyTabVisibility()
    self:refreshAll(false)
end

function ISPsychopatzConvoInspectorWindow:applyTabVisibility()
    local isFeed = self.activeTab == "feed"
    local isDialogues = self.activeTab == "dialogues"
    local isBrain = self.activeTab == "brain"
    for _, w in ipairs({ self.feedList, self.feedDetailKV }) do
        if w and w.setVisible then w:setVisible(isFeed) end
    end
    for _, w in ipairs({
        self.dialogueSearch, self.dialoguesList, self.dialogueLinesList,
        self.speakerCombo, self.listenerCombo,
        self.roleCombo, self.bondCombo, self.moodCombo, self.timeCombo,
        self.speakNowBtn,
    }) do
        if w and w.setVisible then w:setVisible(isDialogues) end
    end
    for _, w in ipairs({ self.brainKV, self.nearbyList }) do
        if w and w.setVisible then w:setVisible(isBrain) end
    end
end

function ISPsychopatzConvoInspectorWindow:onResponsiveLayout()
    local rect = self:getContentRect({ top = 32, bottom = 10 })
    local gap = 8
    local x = rect.x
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

    -- Tab 1: LIVE FEED
    Layout.SetBounds(self.feedList, rect.x, bodyY, leftW, bodyH)
    Layout.SetBounds(self.feedDetailKV, rightX, bodyY, rightW, bodyH)

    -- Tab 2: DIALOGUES
    Layout.SetBounds(self.dialogueSearch, rect.x, bodyY, leftW, 24)
    Layout.SetBounds(self.dialoguesList, rect.x, bodyY + 28, leftW, math.max(120, bodyH - 28))

    local testerH = 166
    local linesH = math.max(100, bodyH - testerH - 26)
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

    -- Tab 3: BEATS BRAIN
    Layout.SetBounds(self.brainKV, rect.x, bodyY, leftW, bodyH)
    Layout.SetBounds(self.nearbyList, rightX, bodyY, rightW, bodyH)
end

function ISPsychopatzConvoInspectorWindow:refreshFeed()
    local rows = Inspector.GetLiveFeed(self.providerFilter, 64)
    clearList(self.feedList)
    if #rows == 0 then
        self.feedList:addItem("empty", {
            label = Inspector.IsCaptureEnabled()
                and "Waiting for NPC speech or beat evaluations..."
                or "Capture is OFF (zero performance overhead)",
            detail = Inspector.IsCaptureEnabled()
                and "Stand near NPCs or click TRIGGER CHAT to see live decisions."
                or "Click CAPTURE: OFF above to start recording live speech & skip reasons.",
        })
    else
        for i = 1, #rows do
            local r = rows[i]
            self.feedList:addItem(tostring(i), r)
        end
        self.feedList.selected = 1
    end
    self:refreshFeedDetails()
end

function ISPsychopatzConvoInspectorWindow:refreshFeedDetails()
    clearList(self.feedDetailKV)
    local row = selectedItem(self.feedList)
    if not row or not row.status then
        self.feedDetailKV:addItem("info", {
            label = "Tip",
            value = "Select any entry on the left to inspect why it spoke or was skipped.",
        })
        return
    end
    local function add(k, v)
        if v ~= nil and tostring(v) ~= "" then
            self.feedDetailKV:addItem(k, { label = k, value = tostring(v) })
        end
    end
    add("Outcome", row.status)
    add("Source Mod", row.provider)
    add("Speaker", row.speaker)
    add("Listener", row.listener)
    add("Dialogue Pool", row.poolID)
    add("Spoken Line", row.text)
    add("Reason / Blocker", row.reason)
    add("Score / Threshold", row.scoreText)
    add("Details", row.detail)
end

function ISPsychopatzConvoInspectorWindow:refreshDialogues()
    local query = self.dialogueSearch and self.dialogueSearch:getText() or ""
    local items = Inspector.ListDialogues(self.providerFilter, query)
    self.detectedDialogueCount = #items
    local old = selectedItem(self.dialoguesList)
    local oldId = old and old.id or nil
    clearList(self.dialoguesList)
    for i = 1, #items do
        local it = items[i]
        self.dialoguesList:addItem(it.id, {
            id = it.id,
            provider = it.provider,
            variants = it.variants,
            label = it.id,
            detail = "[" .. tostring(it.providerLabel or it.provider) .. "] "
                .. tostring(it.variantCount or 0) .. " lines | "
                .. tostring(it.hits or 0) .. " hits",
        })
        if oldId and it.id == oldId then
            self.dialoguesList.selected = i
        end
    end
    if (self.dialoguesList.selected or 0) < 1 and #items > 0 then
        self.dialoguesList.selected = 1
    end
    self:refreshSelectedDialogueLines()
    self:refreshTestActors()
end

function ISPsychopatzConvoInspectorWindow:refreshSelectedDialogueLines()
    clearList(self.dialogueLinesList)
    local item = selectedItem(self.dialoguesList)
    if not item then
        self.dialogueLinesList:addItem("none", {
            label = "Select a dialogue on the left to preview its lines",
            detail = "All loaded .convo pools from registered mods appear here.",
        })
        return
    end
    local variants = type(item.variants) == "table" and item.variants or {}
    if #variants == 0 then
        self.dialogueLinesList:addItem("empty", {
            label = item.id,
            detail = "No previewable lines in this pool.",
        })
        return
    end
    for i = 1, math.min(#variants, 40) do
        local v = variants[i]
        self.dialogueLinesList:addItem(tostring(i), {
            label = "#" .. tostring(i) .. " " .. tostring(v.id or "line"),
            detail = tostring(v.text or ""),
        })
    end
end

function ISPsychopatzConvoInspectorWindow:refreshTestActors()
    local actors = Inspector.ListTestActors(self.providerFilter)
    self.testActors = actors
    self.speakerCombo:clear()
    self.listenerCombo:clear()
    self.listenerCombo:addOptionWithData("(none)", nil)
    if #actors == 0 then
        self.speakerCombo:addOptionWithData("(no nearby actors)", nil)
        return
    end
    for i = 1, #actors do
        local a = actors[i]
        local label = tostring(a.name or a.id) .. (a.role and (" [" .. tostring(a.role) .. "]") or "")
        self.speakerCombo:addOptionWithData(label, a)
        self.listenerCombo:addOptionWithData(label, a)
    end
    if #actors >= 2 then
        self.speakerCombo.selected = 2 -- Prefer first NPC over player as speaker
        self.listenerCombo.selected = 2 -- Player as listener (index 2 because index 1 is "(none)")
    end
end

function ISPsychopatzConvoInspectorWindow:refreshBrain()
    local snap = Inspector.GetBrainSnapshot(self.providerFilter)
    clearList(self.brainKV)
    for i = 1, #(snap.settingsRows or {}) do
        local r = snap.settingsRows[i]
        self.brainKV:addItem(tostring(r.label or i), r)
    end
    clearList(self.nearbyList)
    local npcs = snap.nearbyActors or {}
    if #npcs == 0 then
        self.nearbyList:addItem("none", {
            label = "No nearby NPCs / active traders detected",
            detail = "Move near NPCs (within 16 tiles) or load a trader provider, then click REFRESH.",
        })
    else
        for i = 1, #npcs do
            local n = npcs[i]
            local spoke = (tonumber(n.lastSpokeAgoMs) or -1) >= 0
                and (tostring(math.floor((n.lastSpokeAgoMs or 0) / 1000)) .. "s ago")
                or "never"
            local isReady = (n.blocker == "Ready" or n.blocker == "eligible")
            self.nearbyList:addItem(tostring(n.id or i), {
                status = isReady and "SPOKE" or "SKIPPED",
                label = tostring(n.name or n.id) .. "  [" .. tostring(n.factionName or "Independent") .. "]",
                detail = tostring(n.job or "Idle")
                    .. " | Last spoke: " .. spoke
                    .. " | Status: " .. tostring(n.blocker or "Ready"),
            })
        end
    end
end

function ISPsychopatzConvoInspectorWindow:refreshAll(requestServer)
    if requestServer then
        Inspector.RequestRefresh(self.providerFilter)
    end
    self:syncCaptureButton()
    if self.activeTab == "feed" then
        self:refreshFeed()
    elseif self.activeTab == "dialogues" then
        self:refreshDialogues()
    else
        self:refreshBrain()
    end
end

function ISPsychopatzConvoInspectorWindow:onToggleCapture()
    Inspector.SetCaptureEnabled(not Inspector.IsCaptureEnabled())
    self:refreshAll(true)
end

function ISPsychopatzConvoInspectorWindow:onProbeLocalChat()
    Inspector.ProbeLocalChat(self.providerFilter)
    self:refreshAll(true)
end

function ISPsychopatzConvoInspectorWindow:onClearCapture()
    Inspector.ClearCapture()
    self:refreshAll(true)
end

function ISPsychopatzConvoInspectorWindow:onSpeakNow()
    local item = selectedItem(self.dialoguesList)
    local speaker = self.speakerCombo and self.speakerCombo:getOptionData(self.speakerCombo.selected) or nil
    local listener = self.listenerCombo and self.listenerCombo:getOptionData(self.listenerCombo.selected) or nil
    local overrides = {
        actorRole = self.roleCombo and self.roleCombo:getOptionData(self.roleCombo.selected) or nil,
        relBond = self.bondCombo and self.bondCombo:getOptionData(self.bondCombo.selected) or nil,
        moodPrimary = self.moodCombo and self.moodCombo:getOptionData(self.moodCombo.selected) or nil,
        timeBand = self.timeCombo and self.timeCombo:getOptionData(self.timeCombo.selected) or nil,
    }
    self.lastTestResult = Inspector.TestDialogue(item, speaker, listener, overrides)
    self:refreshFeed()
end

function ISPsychopatzConvoInspectorWindow:prerender()
    if Inspector.IsCaptureEnabled() then
        local now = getTimeInMillis and tonumber(getTimeInMillis()) or 0
        if now - (self.lastAutoRefreshAt or 0) > 1500 then
            self.lastAutoRefreshAt = now
            self:refreshAll(true)
        end
    end
    if self.activeTab == "feed" then
        local row = selectedItem(self.feedList)
        local key = row and (tostring(row.seq or "") .. ":" .. tostring(row.summary or "")) or nil
        if key ~= self.lastFeedKey then
            self.lastFeedKey = key
            self:refreshFeedDetails()
        end
    elseif self.activeTab == "dialogues" then
        local row = selectedItem(self.dialoguesList)
        local id = row and row.id or nil
        if id ~= self.lastDialogueId then
            self.lastDialogueId = id
            self:refreshSelectedDialogueLines()
        end
    end
    PsychopatzWindow.prerender(self)
end

function ISPsychopatzConvoInspectorWindow:render()
    PsychopatzWindow.render(self)
    if not self.layout then return end
    if self.activeTab == "feed" then
        UI.DrawSectionTitle(self, "LIVE SPEECH & SKIPPED BEAT FEED",
            self.layout.left.x, self.layout.left.y - 20, self.layout.left.width)
        UI.DrawSectionTitle(self, "WHY IT SPOKE OR WAS SKIPPED",
            self.layout.right.x, self.layout.right.y - 20, self.layout.right.width)
    elseif self.activeTab == "dialogues" then
        UI.DrawSectionTitle(self, "DETECTED DIALOGUES (" .. tostring(self.detectedDialogueCount or 0) .. ")",
            self.layout.left.x, self.layout.left.y - 20, self.layout.left.width)
        UI.DrawSectionTitle(self, "LINES IN SELECTED DIALOGUE",
            self.layout.right.x, self.layout.right.y - 20, self.layout.right.width)
        if self.testerLayout then
            local tl = self.testerLayout
            UI.DrawSectionTitle(self, "QUICK TEST (PICK SPEAKERS & CLICK SPEAK NOW)",
                tl.x, tl.y - 20, tl.width)
            local c = Theme.colors.textMuted
            self:drawText("Speaker:", tl.x, tl.y + 4, c.r, c.g, c.b, c.a, UIFont.Small)
            self:drawText("Listener:", tl.x + tl.halfW + 10, tl.y + 4, c.r, c.g, c.b, c.a, UIFont.Small)
            self:drawText("Role:", tl.x, tl.y + 32, c.r, c.g, c.b, c.a, UIFont.Small)
            self:drawText("Bond:", tl.x + tl.halfW + 10, tl.y + 32, c.r, c.g, c.b, c.a, UIFont.Small)
            self:drawText("Mood:", tl.x, tl.y + 60, c.r, c.g, c.b, c.a, UIFont.Small)
            self:drawText("Time:", tl.x + tl.halfW + 10, tl.y + 60, c.r, c.g, c.b, c.a, UIFont.Small)
            if type(self.lastTestResult) == "table" then
                local statusText = self.lastTestResult.ok
                    and ("Spoke: " .. tostring(self.lastTestResult.text or "OK"))
                    or ("Could not speak: " .. tostring(self.lastTestResult.reason or "failed"))
                local sc = self.lastTestResult.ok and (Theme.colors.success or Theme.colors.text) or (Theme.colors.warning or Theme.colors.text)
                self:drawText(
                    Layout.Ellipsize(statusText, UIFont.Small, tl.width - 140),
                    tl.x + 138, tl.y + 94, sc.r, sc.g, sc.b, sc.a, UIFont.Small
                )
            end
        end
    else
        UI.DrawSectionTitle(self, "BEATS BRAIN — SETTINGS, FUNNEL & SKIP REASONS",
            self.layout.left.x, self.layout.left.y - 20, self.layout.left.width)
        UI.DrawSectionTitle(self, "NEARBY NPCs & TRADERS — READY OR BLOCKED",
            self.layout.right.x, self.layout.right.y - 20, self.layout.right.width)
    end
end

function ISPsychopatzConvoInspectorWindow:close()
    PsychopatzWindow.close(self)
    if InspectorUI.instance == self then InspectorUI.instance = nil end
end

function ISPsychopatzConvoInspectorWindow:new(x, y, width, height, options)
    local o = PsychopatzWindow:new(x, y, width, height, options)
    setmetatable(o, self)
    self.__index = self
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
        title = "CONVO & BEATS INSPECTOR",
        resizable = true,
        persistenceKey = "PsychopatzCore.ConvoInspector",
        responsiveSpec = {
            width = 1120, height = 700,
            minWidth = 820, minHeight = 520,
            maxWidth = 1600, maxHeight = 1000,
        },
    })
    win:initialise()
    win:instantiate()
    win:addToUIManager()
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
        id = "psychopatz.convoInspector",
        source = "Psychopatz Core",
        order = 65,
        title = "Convo & Beats Inspector",
        description = "Live speech feed, all detected .convo dialogues, labeled tester, and Beats Brain / nearby NPC readiness across mods.",
        action = function() InspectorUI.Open() end,
    })
end

return InspectorUI
