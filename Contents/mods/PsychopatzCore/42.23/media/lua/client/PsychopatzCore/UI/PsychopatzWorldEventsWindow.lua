-- Player-facing Unified World Events Window (PsychopatzCore).
-- Accessible via World Right-Click and Map Right-Click ("World Events (N)").
-- 3 Tabs: ACTIVE (category filter + detail + progress + Pin/Track), WORLD PULSE
-- (known settlement wealth/pressure/market health), and HISTORY.
-- Zero OnTick polling; refreshes only on open, click, or snapshot push.
-- Kahlua2-safe Lua 5.1.

pcall(require, "ISUI/ISScrollingListBox")
require "PsychopatzCore/UI/PsychopatzUI"

local Sync = require "PsychopatzCore/WorldEvents/PsychopatzWorldEventsSync"
local MapTracking = require "PsychopatzCore/World/PsychopatzMapTracking"

PsychopatzCore = PsychopatzCore or {}
local EventsUI = rawget(PsychopatzCore, "WorldEventsUI") or {}
PsychopatzCore.WorldEventsUI = EventsUI

EventsUI.RegisterDetailProvider = Sync.RegisterDetailProvider
EventsUI.RegisterSettlementPulseProvider = Sync.RegisterSettlementPulseProvider

local UI = PsychopatzCore.UI
if not UI or not rawget(_G, "PsychopatzWindow") then
    return EventsUI
end
local Theme = UI.Theme
local Layout = UI.Layout

local FILTERS = {
    { id = "all", label = "All" },
    { id = "resource", label = "Crisis" },
    { id = "economic", label = "Economy" },
    { id = "security", label = "Security" },
    { id = "weather", label = "Weather" },
}

local function drawMasterRow(list, y, entry, alternate)
    local item = entry.item or {}
    UI.DrawListSelection(list, y, list.itemheight, list.selected == entry.index, alternate)
    local w = list:getWidth() - 14
    list:drawText(
        Layout.Ellipsize(tostring(item.title or ""), UIFont.Small, w),
        7, y + 3, Theme.colors.text.r, Theme.colors.text.g, Theme.colors.text.b, Theme.colors.text.a, UIFont.Small
    )
    list:drawText(
        Layout.Ellipsize(tostring(item.subtitle or ""), UIFont.Small, w),
        7, y + 20, Theme.colors.textMuted.r, Theme.colors.textMuted.g, Theme.colors.textMuted.b, Theme.colors.textMuted.a, UIFont.Small
    )
    return y + list.itemheight
end

local function drawDetailLine(list, y, entry)
    local item = entry.item or {}
    local c = item.accent and Theme.colors.accent or (item.muted and Theme.colors.textMuted or Theme.colors.text)
    list:drawText(
        Layout.Ellipsize(tostring(item.text or ""), UIFont.Small, list:getWidth() - 14),
        7, y + 2, c.r, c.g, c.b, c.a, UIFont.Small
    )
    return y + list.itemheight
end

ISPsychopatzWorldEventsWindow = PsychopatzWindow:derive("ISPsychopatzWorldEventsWindow")

function ISPsychopatzWorldEventsWindow:initialise()
    PsychopatzWindow.initialise(self)
end

local function createList(parent, w, h, rowH, drawFn)
    local lb = ISScrollingListBox:new(0, 0, w, h)
    lb:initialise(); lb:instantiate()
    lb.itemheight = rowH; lb.doDrawItem = drawFn
    parent:addChild(lb)
    return lb
end

function ISPsychopatzWorldEventsWindow:createChildren()
    PsychopatzWindow.createChildren(self)
    self.activeTab, self.activeFilter, self.selectedItem = "active", "all", nil
    self.snapshot = { activeCount = 0, active = {}, settlements = {}, history = {} }

    self.tabButtons = {
        active = UI.CreateButton(self, { id = "we_tab_active", title = "ACTIVE", target = self, onclick = function() self:setTab("active") end, variant = "primary" }),
        pulse = UI.CreateButton(self, { id = "we_tab_pulse", title = "WORLD PULSE", target = self, onclick = function() self:setTab("pulse") end, variant = "quiet" }),
        history = UI.CreateButton(self, { id = "we_tab_history", title = "HISTORY", target = self, onclick = function() self:setTab("history") end, variant = "quiet" }),
    }
    self.refreshButton = UI.CreateButton(self, { id = "we_refresh", title = "Refresh", target = self, onclick = function() self:refreshFromSync() end, variant = "quiet" })
    self.filterButtons = {}
    for i = 1, #FILTERS do
        local f = FILTERS[i]
        self.filterButtons[i] = UI.CreateButton(self, {
            id = "we_filter_" .. f.id, title = f.label, target = self,
            onclick = function() self:setFilter(f.id) end, variant = f.id == "all" and "primary" or "quiet",
        })
    end
    self.masterList = createList(self, 260, 320, 40, drawMasterRow)
    self.masterList.onmousedown = function(_, item)
        self.selectedItem = item and item.raw or nil
        self:rebuildDetails()
    end
    self.detailList = createList(self, 380, 280, 20, drawDetailLine)
    self.pinButton = UI.CreateButton(self, { id = "we_pin", title = "Pin on Map", target = self, onclick = function() self:onPinSelected(false) end, variant = "quiet" })
    self.trackButton = UI.CreateButton(self, { id = "we_track", title = "Track", target = self, onclick = function() self:onPinSelected(true) end, variant = "primary" })
    self:requestResponsiveLayout(true)
end

function ISPsychopatzWorldEventsWindow:setTab(tab)
    self.activeTab = tab
    self.selectedItem = nil
    for k, btn in pairs(self.tabButtons) do
        if btn and btn.setVariant then btn:setVariant(k == tab and "primary" or "quiet") end
    end
    for i = 1, #self.filterButtons do
        self.filterButtons[i]:setVisible(tab == "active")
    end
    self:rebuildMasterList()
end

function ISPsychopatzWorldEventsWindow:setFilter(filterID)
    self.activeFilter = filterID
    for i = 1, #FILTERS do
        local btn = self.filterButtons[i]
        if btn and btn.setVariant then
            btn:setVariant(FILTERS[i].id == filterID and "primary" or "quiet")
        end
    end
    self:rebuildMasterList()
end

function ISPsychopatzWorldEventsWindow:applySnapshot(snap)
    self.snapshot = type(snap) == "table" and snap or { activeCount = 0, active = {}, settlements = {}, history = {} }
    self:rebuildMasterList()
end

function ISPsychopatzWorldEventsWindow:refreshFromSync()
    self:applySnapshot(Sync.RequestSnapshot())
end

function ISPsychopatzWorldEventsWindow:rebuildMasterList()
    self.masterList:clear()
    local rows = {}
    if self.activeTab == "active" then
        local list = self.snapshot.active or {}
        for i = 1, #list do
            local r = list[i]
            if self.activeFilter == "all" or r.category == self.activeFilter then
                local remTxt = r.remainingHours and (tostring(r.remainingHours) .. "h left") or "Ongoing"
                rows[#rows + 1] = {
                    title = r.headline,
                    subtitle = string.format("[%s] %s - %s", string.upper(r.category), r.stageLabel, remTxt),
                    raw = r,
                }
            end
        end
    elseif self.activeTab == "pulse" then
        local list = self.snapshot.settlements or {}
        for i = 1, #list do
            local s = list[i]
            local tags = #(s.pressureTags or {}) > 0 and table.concat(s.pressureTags, ", ") or "stable"
            rows[#rows + 1] = {
                title = string.format("%s (%s)", s.name, tostring(s.band)),
                subtitle = string.format("WP %d | Events: %d | %s", s.wealthPoints, s.activeEventCount, tags),
                raw = s,
            }
        end
    else
        local list = self.snapshot.history or {}
        for i = 1, #list do
            local r = list[i]
            rows[#rows + 1] = {
                title = r.headline,
                subtitle = string.format("%s - %s", r.scopeLabel, tostring(r.archiveReason or "ended")),
                raw = r,
            }
        end
    end

    for i = 1, #rows do
        self.masterList:addItem(rows[i].title, rows[i])
    end
    self.selectedItem = rows[1] and rows[1].raw or nil
    if #rows > 0 then self.masterList.selected = 1 end
    self:rebuildDetails()
end

function ISPsychopatzWorldEventsWindow:addDetail(text, opts)
    opts = opts or {}
    self.detailList:addItem(tostring(text or ""), {
        text = tostring(text or ""), accent = opts.accent == true, muted = opts.muted == true,
    })
end

function ISPsychopatzWorldEventsWindow:rebuildDetails()
    self.detailList:clear()
    local item = self.selectedItem
    local canPin = (self.activeTab == "active") and item ~= nil and item.hasCoords == true
    self.pinButton:setVisible(self.activeTab == "active")
    self.trackButton:setVisible(self.activeTab == "active")
    if self.pinButton.setEnable then self.pinButton:setEnable(canPin) end
    if self.trackButton.setEnable then self.trackButton:setEnable(canPin) end

    if not item then
        self:addDetail("No records in this view.", { muted = true })
        return
    end

    if self.activeTab == "pulse" then
        self:addDetail(tostring(item.name) .. " [" .. string.upper(tostring(item.band)) .. "]", { accent = true })
        self:addDetail("Wealth Points: " .. tostring(item.wealthPoints) .. " | Active Events: " .. tostring(item.activeEventCount))
        local tags = #(item.pressureTags or {}) > 0 and table.concat(item.pressureTags, ", ") or "None"
        self:addDetail("Pressure Signals: " .. tags, { muted = true })
        for i = 1, #(item.pulseLines or {}) do
            self:addDetail("- " .. tostring(item.pulseLines[i]))
        end
        return
    end

    self:addDetail(item.headline, { accent = true })
    self:addDetail(item.summary)
    local stInfo = string.format("Scope: %s (%s) | Stage %d/%d (%s)",
        tostring(item.scopeLabel), tostring(item.scope), item.stage or 1, item.maxStages or 1, tostring(item.stageLabel))
    self:addDetail(stInfo, { muted = true })
    if item.boundLabel then
        local mc = tonumber(item.boundMemberCount)
        local bLine = "Grounded Threat: " .. tostring(item.boundLabel)
            .. (mc and mc > 0 and (" (" .. tostring(mc) .. " active)") or "")
        self:addDetail(bLine, { accent = true })
    end

    if #(item.progress or {}) > 0 then
        self:addDetail("Resolution Goals:", { accent = true })
        for i = 1, #item.progress do
            local g = item.progress[i]
            self:addDetail(string.format("- %s: %d / %d (%d%%)", g.label, g.current, g.target, g.pct))
        end
    end
    if #(item.effectsLines or {}) > 0 then
        self:addDetail("World Effects:", { accent = true })
        for i = 1, #item.effectsLines do
            self:addDetail("- " .. tostring(item.effectsLines[i]))
        end
    end
    for s = 1, #(item.sections or {}) do
        local sec = item.sections[s]
        self:addDetail(sec.title .. ":", { accent = true })
        for l = 1, #(sec.lines or {}) do
            self:addDetail("- " .. tostring(sec.lines[l]))
        end
    end
end

function ISPsychopatzWorldEventsWindow:onPinSelected(startNav)
    local item = self.selectedItem
    if not item or not item.hasCoords then return end
    local pin = MapTracking.Pin({
        id = "we:" .. tostring(item.eventID),
        kind = "event",
        category = tostring(item.mapEventType or "event"),
        label = tostring(item.headline or item.archetypeID),
        x = item.x, y = item.y, z = 0,
        pinnedBy = "manual",
    })
    if startNav and pin and PsychopatzCore.MapTrackingNavigator
        and type(PsychopatzCore.MapTrackingNavigator.NavigateTo) == "function"
    then
        PsychopatzCore.MapTrackingNavigator.NavigateTo(pin.id)
    end
end

function ISPsychopatzWorldEventsWindow:onResponsiveLayout()
    local rect = self:getContentRect({ top = 36, bottom = 10 })
    local pad = Layout.Pixels(6, self.uiScale)
    local btnH = Layout.Pixels(24, self.uiScale)
    local tabW = Layout.Pixels(112, self.uiScale)

    Layout.SetBounds(self.tabButtons.active, rect.x, rect.y, tabW, btnH)
    Layout.SetBounds(self.tabButtons.pulse, rect.x + tabW + pad, rect.y, tabW, btnH)
    Layout.SetBounds(self.tabButtons.history, rect.x + (tabW + pad) * 2, rect.y, tabW, btnH)
    Layout.SetBounds(self.refreshButton, rect.x + rect.width - Layout.Pixels(82, self.uiScale), rect.y, Layout.Pixels(82, self.uiScale), btnH)

    local bodyY = rect.y + btnH + pad
    if self.activeTab == "active" then
        local fx = rect.x
        local fw = Layout.Pixels(76, self.uiScale)
        for i = 1, #self.filterButtons do
            Layout.SetBounds(self.filterButtons[i], fx, bodyY, fw, btnH)
            fx = fx + fw + pad
        end
        bodyY = bodyY + btnH + pad
    end

    local bodyH = math.max(120, (rect.y + rect.height) - bodyY)
    local leftW = math.floor(rect.width * 0.42)
    local rightX = rect.x + leftW + pad
    local rightW = math.max(160, rect.width - leftW - pad)
    Layout.SetBounds(self.masterList, rect.x, bodyY, leftW, bodyH)
    Layout.SetBounds(self.detailList, rightX, bodyY, rightW, bodyH - btnH - pad)
    local actY = bodyY + bodyH - btnH
    local actW = Layout.Pixels(108, self.uiScale)
    Layout.SetBounds(self.pinButton, rightX, actY, actW, btnH)
    Layout.SetBounds(self.trackButton, rightX + actW + pad, actY, actW, btnH)
end

function ISPsychopatzWorldEventsWindow:new(x, y, width, height, options)
    local o = PsychopatzWindow:new(x, y, width, height, options)
    setmetatable(o, self)
    self.__index = self
    return o
end

function EventsUI.Open()
    local win = EventsUI.instance
    if not win then
        win = UI.NewWindow(ISPsychopatzWorldEventsWindow, {
            title = "WORLD EVENTS",
            resizable = true,
            persistenceKey = "PsychopatzCore.WorldEventsBoard",
            responsiveSpec = { width = 780, height = 500, minWidth = 580, minHeight = 380, maxWidth = 1160, maxHeight = 820 },
        })
        win:initialise()
        win:instantiate()
        EventsUI.instance = win
    end
    win:addToUIManager()
    win:setVisible(true)
    win:bringToTop()
    win:refreshFromSync()
    return win
end

function EventsUI.Close()
    if EventsUI.instance and EventsUI.instance.close then EventsUI.instance:close() end
end
function EventsUI.IsOpen()
    return EventsUI.instance ~= nil and EventsUI.instance.getIsVisible and EventsUI.instance:getIsVisible() == true
end
function EventsUI.Toggle()
    if EventsUI.IsOpen() then EventsUI.Close(); return false end
    return EventsUI.Open() ~= nil
end
function EventsUI.ApplySnapshot(snap)
    if EventsUI.IsOpen() then EventsUI.instance:applySnapshot(snap) end
end
function EventsUI.Refresh()
    if EventsUI.IsOpen() then EventsUI.instance:refreshFromSync() end
end

EventsUI.RegisterDetailProvider = Sync.RegisterDetailProvider
EventsUI.RegisterSettlementPulseProvider = Sync.RegisterSettlementPulseProvider

return EventsUI
