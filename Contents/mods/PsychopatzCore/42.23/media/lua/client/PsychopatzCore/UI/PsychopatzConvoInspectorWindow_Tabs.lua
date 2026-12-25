-- Tab refresh, tester actions, and rendering for ISPsychopatzConvoInspectorWindow.

PsychopatzCore = PsychopatzCore or {}
local Inspector = PsychopatzCore.ConvoInspector
local UI = PsychopatzCore.UI
local Theme = UI.Theme
local Layout = UI.Layout

local function selectedItem(list)
    local entry = list and list:getItem()
    return entry and entry.item or nil
end

local function clearList(list)
    if not list then return end
    list:clear()
    if list.setYScroll then list:setYScroll(0) end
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
        for i = 1, #rows do self.feedList:addItem(tostring(i), rows[i]) end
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
            id = it.id, provider = it.provider, variants = it.variants, label = it.id,
            detail = "[" .. tostring(it.providerLabel or it.provider) .. "] "
                .. tostring(it.variantCount or 0) .. " lines | "
                .. tostring(it.hits or 0) .. " hits",
        })
        if oldId and it.id == oldId then self.dialoguesList.selected = i end
    end
    if (self.dialoguesList.selected or 0) < 1 and #items > 0 then self.dialoguesList.selected = 1 end
    self:refreshSelectedDialogueLines()
    self:refreshTestActors()
end

function ISPsychopatzConvoInspectorWindow:refreshSelectedDialogueLines()
    clearList(self.dialogueLinesList)
    local item = selectedItem(self.dialoguesList)
    if not item then
        self.dialogueLinesList:addItem("none", {
            label = "Select a dialogue on the left to preview its lines",
            detail = "All loaded Dialogue pools from registered mods appear here.",
        })
        return
    end
    local variants = type(item.variants) == "table" and item.variants or {}
    if #variants == 0 then
        self.dialogueLinesList:addItem("empty", { label = item.id, detail = "No previewable lines in this pool." })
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
        self.speakerCombo.selected = 2
        self.listenerCombo.selected = 2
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
                and (tostring(math.floor((n.lastSpokeAgoMs or 0) / 1000)) .. "s ago") or "never"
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
    if requestServer then Inspector.RequestRefresh(self.providerFilter) end
    self:syncCaptureButton()
    if self.activeTab == "feed" then self:refreshFeed()
    elseif self.activeTab == "dialogues" then self:refreshDialogues()
    else self:refreshBrain() end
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
        if key ~= self.lastFeedKey then self.lastFeedKey = key; self:refreshFeedDetails() end
    elseif self.activeTab == "dialogues" then
        local row = selectedItem(self.dialoguesList)
        local id = row and row.id or nil
        if id ~= self.lastDialogueId then self.lastDialogueId = id; self:refreshSelectedDialogueLines() end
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
            UI.DrawSectionTitle(self, "QUICK TEST (PICK SPEAKERS & CLICK SPEAK NOW)", tl.x, tl.y - 20, tl.width)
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
                local sc = self.lastTestResult.ok and (Theme.colors.success or Theme.colors.text)
                    or (Theme.colors.warning or Theme.colors.text)
                self:drawText(Layout.Ellipsize(statusText, UIFont.Small, tl.width - 140),
                    tl.x + 138, tl.y + 94, sc.r, sc.g, sc.b, sc.a, UIFont.Small)
            end
        end
    else
        UI.DrawSectionTitle(self, "BEATS BRAIN - SETTINGS, FUNNEL & SKIP REASONS",
            self.layout.left.x, self.layout.left.y - 20, self.layout.left.width)
        UI.DrawSectionTitle(self, "NEARBY NPCs & TRADERS - READY OR BLOCKED",
            self.layout.right.x, self.layout.right.y - 20, self.layout.right.width)
    end
end
