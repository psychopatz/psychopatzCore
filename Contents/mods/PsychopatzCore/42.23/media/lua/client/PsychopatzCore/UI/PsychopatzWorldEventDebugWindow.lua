-- Dedicated World Event & Signal Debug Lab (PsychopatzCore Debug Hub).
--
-- Features:
--   * Tab 1 (NATIVE TRIGGERS): 1-click native Project Zomboid Build 42 engine
--     triggers (House Alarm on nearest building, Helicopter Start/Stop, Gunfire,
--     Thunder, dynamically discovered vanilla + modded WeatherPeriod stages,
--     Power/Water grid toggles, and any mod-registered debug triggers).
--   * Tab 2 (DETECTED PIPELINE): Dynamically discovers and lists every active
--     PC_EngineSignals type & mod subscriber, PZ/Mod Events.On* world hooks,
--     active ScopedWorldEvents, and self-registered Core Gossip topics.
--   * Tab 3 (LIVE SIGNAL FEED): Observer-gated real-time feed of signals flowing
--     through Events.On* -> PC_EngineSignals (automatically stops capturing on
--     window close -> zero cost when Debug GUI is closed).
--
-- Strictly gated by PsychopatzCore.Debug.CanUse(player). Kahlua2-safe Lua 5.1.

require "PsychopatzCore/UI/PsychopatzUI"

local Triggers = require "PsychopatzCore/Debug/PsychopatzWorldEventDebugTriggers"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.WorldEventDebugUI = PsychopatzCore.WorldEventDebugUI or {}

local DebugUI = PsychopatzCore.WorldEventDebugUI
local UI = PsychopatzCore.UI
local Theme = UI.Theme
local Layout = UI.Layout

local function currentPlayer()
    if type(getSpecificPlayer) == "function" then
        local p = getSpecificPlayer(0)
        if p then return p end
    end
    if type(getPlayer) == "function" then return getPlayer() end
    return nil
end

local function canUseDebug()
    local dbg = PsychopatzCore and PsychopatzCore.Debug or nil
    if not dbg or type(dbg.CanUse) ~= "function" then return false end
    local p = currentPlayer()
    return p ~= nil and dbg.CanUse(p) == true
end

local function playerCoords()
    local p = currentPlayer()
    if not p then return 0, 0, 0 end
    local px = type(p.getX) == "function" and tonumber(p:getX()) or 0
    local py = type(p.getY) == "function" and tonumber(p:getY()) or 0
    local pz = type(p.getZ) == "function" and tonumber(p:getZ()) or 0
    return math.floor(px), math.floor(py), math.floor(pz)
end

local function drawTwoLineRow(list, y, entry, alternate)
    local item = entry.item or {}
    UI.DrawListSelection(list, y, list.itemheight, list.selected == entry.index, alternate)
    list:drawText(
        Layout.Ellipsize(tostring(item.label or ""), UIFont.Small, list:getWidth() - 14),
        7, y + 3,
        Theme.colors.text.r, Theme.colors.text.g,
        Theme.colors.text.b, Theme.colors.text.a, UIFont.Small
    )
    list:drawText(
        Layout.Ellipsize(tostring(item.detail or ""), UIFont.Small, list:getWidth() - 14),
        7, y + 20,
        Theme.colors.textMuted.r, Theme.colors.textMuted.g,
        Theme.colors.textMuted.b, Theme.colors.textMuted.a, UIFont.Small
    )
    return y + list.itemheight
end

ISPsychopatzWorldEventDebugWindow = PsychopatzWindow:derive("ISPsychopatzWorldEventDebugWindow")

function ISPsychopatzWorldEventDebugWindow:initialise()
    PsychopatzWindow.initialise(self)
end

function ISPsychopatzWorldEventDebugWindow:resolveTargetCoords()
    if type(self.targetCoords) == "table"
        and tonumber(self.targetCoords.x) ~= nil
        and tonumber(self.targetCoords.y) ~= nil
    then
        return math.floor(tonumber(self.targetCoords.x)),
            math.floor(tonumber(self.targetCoords.y)),
            math.floor(tonumber(self.targetCoords.z) or 0)
    end
    return playerCoords()
end

function ISPsychopatzWorldEventDebugWindow:createChildren()
    PsychopatzWindow.createChildren(self)
    self.activeTab = "triggers"
    self.snapshot = Triggers.BuildDiscoverySnapshot()
    self.statusText = "Ready - triggers drive real Build 42 PZ engine APIs (zero synthetic signal fakes)."
    self.sectionButtons = {}
    self.sectionHeaders = {}

    -- Top tab & action bar
    self.tabButtons = {
        triggers = UI.CreateButton(self, {
            id = "tab_triggers",
            title = "NATIVE TRIGGERS",
            target = self,
            onclick = function() self:setTab("triggers") end,
            variant = "primary",
        }),
        pipeline = UI.CreateButton(self, {
            id = "tab_pipeline",
            title = "DETECTED PIPELINE",
            target = self,
            onclick = function() self:setTab("pipeline") end,
            variant = "quiet",
        }),
        feed = UI.CreateButton(self, {
            id = "tab_feed",
            title = "LIVE SIGNAL FEED",
            target = self,
            onclick = function() self:setTab("feed") end,
            variant = "quiet",
        }),
    }
    self.topControls = {
        self.tabButtons.triggers,
        self.tabButtons.pipeline,
        self.tabButtons.feed,
        UI.CreateButton(self, {
            id = "use_player_pos",
            title = "TARGET: PLAYER",
            tooltip = "Reset target coordinates to current player location.",
            target = self,
            onclick = ISPsychopatzWorldEventDebugWindow.onTopAction,
            variant = "quiet",
        }),
        UI.CreateButton(self, {
            id = "refresh_snapshot",
            title = "REFRESH",
            tooltip = "Re-scan native & modded WeatherPeriod stages, EngineSignals subscribers, Events hooks, and live feed.",
            target = self,
            onclick = ISPsychopatzWorldEventDebugWindow.onTopAction,
            variant = "quiet",
        }),
        UI.CreateButton(self, {
            id = "clear_feed",
            title = "CLEAR FEED",
            tooltip = "Clear captured live signal feed.",
            target = self,
            onclick = ISPsychopatzWorldEventDebugWindow.onTopAction,
            variant = "danger",
        }),
    }

    -- Tab 1: Dynamically built categorized trigger buttons
    self:rebuildTriggerButtons()

    -- Tab 2: Detected Pipeline (search + signals/subscribers + PZ/mod Events hooks + ScopedWorldEvents & Gossip)
    self.pipelineSearch = UI.CreateTextEntry(self, {
        x = 0, y = 0, width = 260, height = 24,
        tooltip = "Filter detected signals, subscribers, Events.On* hooks, and gossip topics...",
    })
    self.pipelineSearch.onTextChange = function() self:refreshPipelineLists() end
    self.signalsList = UI.CreateList(self, {
        itemHeight = 38,
        doDrawItem = drawTwoLineRow,
    })
    self.hooksAndModsList = UI.CreateList(self, {
        itemHeight = 38,
        doDrawItem = drawTwoLineRow,
    })

    -- Tab 3: Live Signal Feed (real signals observed on EngineSignals while window is open)
    self.liveFeedList = UI.CreateList(self, {
        itemHeight = 38,
        doDrawItem = drawTwoLineRow,
    })

    self:applyTabVisibility()
    self:refreshPipelineLists()
    self:refreshLiveFeed()
    self:requestResponsiveLayout(true)
end

function ISPsychopatzWorldEventDebugWindow:clearTriggerButtons()
    for i = 1, #(self.sectionButtons or {}) do
        local sec = self.sectionButtons[i]
        for j = 1, #(sec.buttons or {}) do
            local btn = sec.buttons[j]
            if btn and self.removeChild then
                self:removeChild(btn)
            end
        end
    end
    self.sectionButtons = {}
end

function ISPsychopatzWorldEventDebugWindow:rebuildTriggerButtons()
    self:clearTriggerButtons()
    Triggers.SyncDynamicWeatherTriggers()

    local snapTriggers = type(self.snapshot) == "table" and type(self.snapshot.triggers) == "table"
        and self.snapshot.triggers or nil
    local byCat = {}
    if snapTriggers and #snapTriggers > 0 then
        for i = 1, #snapTriggers do
            local tr = snapTriggers[i]
            local cat = tostring(tr.category or "modded")
            byCat[cat] = byCat[cat] or {}
            byCat[cat][#byCat[cat] + 1] = tr
        end
    else
        local categories = Triggers.CATEGORIES or {}
        for i = 1, #categories do
            local cat = categories[i]
            byCat[cat.id] = Triggers.List(cat.id)
        end
    end

    local categories = Triggers.CATEGORIES or {}
    for cIdx = 1, #categories do
        local cat = categories[cIdx]
        local items = byCat[cat.id] or {}
        if #items > 0 then
            local btns = {}
            for i = 1, #items do
                local trig = items[i]
                local btn = UI.CreateButton(self, {
                    id = trig.id,
                    title = trig.label,
                    tooltip = (trig.sourceMod and ("[" .. tostring(trig.sourceMod) .. "] ") or "")
                        .. tostring(trig.description or ""),
                    target = self,
                    onclick = ISPsychopatzWorldEventDebugWindow.onTriggerClick,
                    variant = trig.variant or "quiet",
                })
                btns[#btns + 1] = btn
            end
            self.sectionButtons[#self.sectionButtons + 1] = {
                id = cat.id,
                label = string.upper(tostring(cat.label or cat.id)),
                buttons = btns,
            }
        end
    end
end

function ISPsychopatzWorldEventDebugWindow:setTab(tab)
    if tab == "pipeline" or tab == "feed" then
        self.activeTab = tab
    else
        self.activeTab = "triggers"
    end
    for k, btn in pairs(self.tabButtons or {}) do
        if btn then
            btn.variant = (k == self.activeTab) and "primary" or "quiet"
        end
    end
    self:applyTabVisibility()
    if self.activeTab == "pipeline" then
        self:refreshPipelineLists()
    elseif self.activeTab == "feed" then
        self:refreshLiveFeed()
    end
    self:requestResponsiveLayout(true)
end

function ISPsychopatzWorldEventDebugWindow:applyTabVisibility()
    local isTriggers = self.activeTab == "triggers"
    local isPipeline = self.activeTab == "pipeline"
    local isFeed = self.activeTab == "feed"

    for i = 1, #(self.sectionButtons or {}) do
        local btns = self.sectionButtons[i].buttons or {}
        for j = 1, #btns do
            if btns[j] and btns[j].setVisible then
                btns[j]:setVisible(isTriggers)
            end
        end
    end
    for _, w in ipairs({ self.pipelineSearch, self.signalsList, self.hooksAndModsList }) do
        if w and w.setVisible then w:setVisible(isPipeline) end
    end
    if self.liveFeedList and self.liveFeedList.setVisible then
        self.liveFeedList:setVisible(isFeed)
    end
end

function ISPsychopatzWorldEventDebugWindow:onTopAction(button)
    local id = button and button.internal or ""
    if id == "use_player_pos" then
        self.targetCoords = nil
        local px, py, pz = playerCoords()
        self.statusText = "Target reset to Player (" .. tostring(px) .. ", " .. tostring(py) .. ", z=" .. tostring(pz) .. ")"
    elseif id == "refresh_snapshot" then
        Triggers.RequestSnapshot()
        self.statusText = "Refreshing dynamic pipeline discovery & live feed..."
    elseif id == "clear_feed" then
        Triggers.RequestLiveCapture(true, true)
        self.statusText = "Live signal feed cleared."
    end
end

function ISPsychopatzWorldEventDebugWindow:onTriggerClick(button)
    local id = button and button.internal or ""
    if id == "" then return end
    local x, y, z = self:resolveTargetCoords()
    local ok = Triggers.RequestFromClient(id, x, y, z)
    local trig = Triggers.Get(id)
    self.statusText = (ok ~= false and "Dispatched native trigger: " or "Failed to dispatch: ")
        .. tostring(trig and trig.label or id)
        .. " @ (" .. tostring(x) .. ", " .. tostring(y) .. ")"
end

function ISPsychopatzWorldEventDebugWindow:applySnapshot(snapshot)
    if type(snapshot) ~= "table" then return end
    local prevCount = type(self.snapshot) == "table" and type(self.snapshot.triggers) == "table"
        and #self.snapshot.triggers or 0
    self.snapshot = snapshot
    local nextCount = type(snapshot.triggers) == "table" and #snapshot.triggers or 0
    if nextCount ~= prevCount then
        self:rebuildTriggerButtons()
        self:applyTabVisibility()
        self:requestResponsiveLayout(true)
    end
    self:refreshPipelineLists()
    self:refreshLiveFeed()
end

function ISPsychopatzWorldEventDebugWindow:applyTriggerResult(result)
    if type(result) ~= "table" then return end
    local tag = result.ok == true and "OK" or "FAILED"
    self.statusText = "[" .. tag .. "] " .. tostring(result.eventID or "?")
        .. " -> " .. tostring(result.reason or "-")
        .. (result.x and result.y and (" @ (" .. tostring(result.x) .. ", " .. tostring(result.y) .. ")") or "")
    if type(result.snapshot) == "table" then
        self:applySnapshot(result.snapshot)
    else
        Triggers.RequestSnapshot()
    end
end

function ISPsychopatzWorldEventDebugWindow:refreshPipelineLists()
    if not self.signalsList or not self.hooksAndModsList then return end
    local snap = self.snapshot or {}
    local needle = string.lower(tostring(self.pipelineSearch and self.pipelineSearch:getText() or ""))
    local function matches(a, b)
        if needle == "" then return true end
        return string.find(string.lower(tostring(a or "")), needle, 1, true) ~= nil
            or string.find(string.lower(tostring(b or "")), needle, 1, true) ~= nil
    end

    self.signalsList:clear()
    for i = 1, #(snap.signals or {}) do
        local s = snap.signals[i]
        local label = tostring(s.signalType)
            .. (s.isCustomModded and " [MODDED SIGNAL]" or " [CORE SIGNAL]")
            .. " (" .. tostring(s.subscriberCount or 0) .. " subs)"
        local detail = (#(s.subscribers or {}) > 0)
            and table.concat(s.subscribers, ", ")
            or "No active subscribers"
        if matches(label, detail) then
            self.signalsList:addItem(tostring(s.signalType), { label = label, detail = detail })
        end
    end
    for i = 1, #(snap.weatherStages or {}) do
        local st = snap.weatherStages[i]
        local label = "WeatherPeriod." .. tostring(st.constName) .. " = " .. tostring(st.stageID)
        local detail = tostring(st.label) .. " | source=" .. tostring(st.source or "Base PZ")
        if matches(label, detail) then
            self.signalsList:addItem("wx:" .. tostring(st.stageID), { label = label, detail = detail })
        end
    end

    self.hooksAndModsList:clear()
    for i = 1, #(snap.scopedWorldEvents or {}) do
        local ev = snap.scopedWorldEvents[i]
        local label = "[ScopedEvent] " .. tostring(ev.kind) .. " (" .. tostring(ev.source) .. ")"
        local detail = "id=" .. tostring(ev.id) .. " | scope=" .. tostring(ev.scope)
        if matches(label, detail) then
            self.hooksAndModsList:addItem("swe:" .. tostring(i), { label = label, detail = detail })
        end
    end
    for i = 1, #(snap.gossipTopics or {}) do
        local gt = snap.gossipTopics[i]
        local label = "[GossipTopic] " .. tostring(gt.id) .. " (" .. tostring(gt.domain) .. ")"
        local detail = tostring(gt.label)
        if matches(label, detail) then
            self.hooksAndModsList:addItem("gossip:" .. tostring(gt.id), { label = label, detail = detail })
        end
    end
    for i = 1, #(snap.engineHooks or {}) do
        local hk = snap.engineHooks[i]
        local label = "[Events." .. tostring(hk.name) .. "]"
        local detail = hk.observedByCore and "Observed by PsychopatzCore.EngineSignals" or "Detected in PZ Events table"
        if matches(label, detail) then
            self.hooksAndModsList:addItem("ev:" .. tostring(hk.name), { label = label, detail = detail })
        end
    end
end

function ISPsychopatzWorldEventDebugWindow:refreshLiveFeed()
    if not self.liveFeedList then return end
    local snap = self.snapshot or {}
    local feed = type(snap.liveFeed) == "table" and snap.liveFeed or {}
    self.liveFeedList:clear()
    if #feed == 0 then
        self.liveFeedList:addItem("empty", {
            label = "Live signal capture is " .. (snap.liveCaptureEnabled and "ACTIVE" or "PENDING"),
            detail = "Fire any native trigger on Tab 1 (or let a real game/mod event occur) and click REFRESH to see it flow through PC_EngineSignals.",
        })
        return
    end
    for i = 1, #feed do
        local row = feed[i]
        self.liveFeedList:addItem(tostring(row.seq or i), {
            label = "#" .. tostring(row.seq or i) .. "  " .. tostring(row.signalType or "?")
                .. "  (h=" .. string.format("%.2f", tonumber(row.worldAgeHours) or 0) .. ")",
            detail = tostring(row.detail or ""),
        })
    end
end

function ISPsychopatzWorldEventDebugWindow:onResponsiveLayout()
    local rect = self:getContentRect({ top = 28, bottom = 30 })
    local topFlow = Layout.Flow(
        self.topControls,
        { x = rect.x, y = rect.y, width = rect.width },
        { scale = self.uiScale, minWidth = 104 }
    )
    local contentTop = topFlow.bottom + 14
    local contentH = math.max(160, (rect.y + rect.height) - contentTop)

    -- Tab 1 layout
    local y = contentTop
    self.sectionHeaders = {}
    for i = 1, #(self.sectionButtons or {}) do
        local sec = self.sectionButtons[i]
        self.sectionHeaders[#self.sectionHeaders + 1] = {
            label = sec.label,
            x = rect.x,
            y = y,
            width = rect.width,
        }
        y = y + 20
        local flow = Layout.Flow(
            sec.buttons,
            { x = rect.x, y = y, width = rect.width },
            { scale = self.uiScale, minWidth = 172 }
        )
        y = flow.bottom + 12
    end

    -- Tab 2 layout
    local gap = 8
    local leftW = math.max(260, math.floor((rect.width - gap) * 0.50))
    local rightW = math.max(220, rect.width - leftW - gap)
    Layout.SetBounds(self.pipelineSearch, rect.x, contentTop, rect.width, 24)
    local listTop = contentTop + 50
    local listH = math.max(100, (rect.y + rect.height) - listTop)
    Layout.SetBounds(self.signalsList, rect.x, listTop, leftW, listH)
    Layout.SetBounds(self.hooksAndModsList, rect.x + leftW + gap, listTop, rightW, listH)
    self.pipelineLayout = {
        leftX = rect.x, leftW = leftW,
        rightX = rect.x + leftW + gap, rightW = rightW,
        headerY = contentTop + 28,
    }

    -- Tab 3 layout
    Layout.SetBounds(self.liveFeedList, rect.x, contentTop + 22, rect.width, math.max(120, contentH - 22))
    self.feedHeaderY = contentTop
    self.statusX = rect.x
    self.statusY = rect.y + rect.height + 6
end

function ISPsychopatzWorldEventDebugWindow:render()
    PsychopatzWindow.render(self)
    if self.activeTab == "triggers" then
        for i = 1, #(self.sectionHeaders or {}) do
            local h = self.sectionHeaders[i]
            UI.DrawSectionTitle(self, h.label, h.x, h.y, h.width)
        end
    elseif self.activeTab == "pipeline" and self.pipelineLayout then
        local pl = self.pipelineLayout
        UI.DrawSectionTitle(self, "ENGINESIGNALS & WEATHER STAGES", pl.leftX, pl.headerY, pl.leftW)
        UI.DrawSectionTitle(self, "EVENTS.* HOOKS, SCOPED EVENTS & GOSSIP", pl.rightX, pl.headerY, pl.rightW)
    elseif self.activeTab == "feed" and self.feedHeaderY then
        UI.DrawSectionTitle(self, "LIVE PIPELINE SIGNAL FEED (OBSERVER-GATED)",
            self.statusX or 12, self.feedHeaderY, (self:getWidth() - 24))
    end
    if self.statusText and self.statusY then
        local tx, ty = self:resolveTargetCoords()
        local line = tostring(self.statusText) .. "  |  Target=(" .. tostring(tx) .. "," .. tostring(ty) .. ")"
        self:drawText(
            Layout.Ellipsize(line, UIFont.Small, self:getWidth() - 24),
            self.statusX or 12,
            self.statusY,
            0.78, 0.90, 0.96, 0.95,
            UIFont.Small
        )
    end
end

function ISPsychopatzWorldEventDebugWindow:close()
    -- Observer-gated teardown: immediately disable live signal capture on close!
    Triggers.RequestLiveCapture(false, false)
    self:setVisible(false)
    self:removeFromUIManager()
    DebugUI.instance = nil
end

function ISPsychopatzWorldEventDebugWindow:new(x, y, width, height, options)
    local o = PsychopatzWindow:new(x, y, width, height, options)
    setmetatable(o, self)
    self.__index = self
    return o
end

local function onServerCommand(module, command, args)
    local modID = (PsychopatzCore and PsychopatzCore.COMMAND_MODULE) or "PsychopatzCore"
    if module ~= modID then return end
    local win = DebugUI.instance
    if not win then return end
    if command == Triggers.SNAPSHOT_EVENT then
        win:applySnapshot(args)
    elseif command == Triggers.RESULT_EVENT then
        win:applyTriggerResult(args)
    end
end

if not DebugUI._serverHookInstalled then
    if Events and Events.OnServerCommand and type(Events.OnServerCommand.Add) == "function" then
        Events.OnServerCommand.Add(onServerCommand)
    end
    local transport = PsychopatzCore and PsychopatzCore.Transport or nil
    if transport and type(transport.RegisterClientHandler) == "function" then
        local modID = (PsychopatzCore and PsychopatzCore.COMMAND_MODULE) or "PsychopatzCore"
        transport.RegisterClientHandler(modID, Triggers.SNAPSHOT_EVENT, function(args)
            onServerCommand(modID, Triggers.SNAPSHOT_EVENT, args)
        end)
        transport.RegisterClientHandler(modID, Triggers.RESULT_EVENT, function(args)
            onServerCommand(modID, Triggers.RESULT_EVENT, args)
        end)
    end
    DebugUI._serverHookInstalled = true
end

function DebugUI.Open(options)
    if not canUseDebug() then return nil end
    options = type(options) == "table" and options or {}
    local win = DebugUI.instance
    if not win then
        win = UI.NewWindow(ISPsychopatzWorldEventDebugWindow, {
            title = "WORLD EVENT & SIGNAL DEBUG LAB",
            resizable = true,
            persistenceKey = "PsychopatzCore.WorldEventDebug",
            responsiveSpec = {
                width = 860,
                height = 580,
                minWidth = 620,
                minHeight = 420,
                maxWidth = 1280,
                maxHeight = 900,
            },
        })
        win:initialise()
        win:instantiate()
        DebugUI.instance = win
    end
    if tonumber(options.x) ~= nil and tonumber(options.y) ~= nil then
        win.targetCoords = {
            x = math.floor(tonumber(options.x)),
            y = math.floor(tonumber(options.y)),
            z = math.floor(tonumber(options.z) or 0),
        }
    end
    win:addToUIManager()
    win:setVisible(true)
    win:bringToTop()
    -- Enable observer-gated live signal capture while window is open.
    Triggers.RequestLiveCapture(true, false)
    return win
end

function DebugUI.Toggle(options)
    if DebugUI.instance and DebugUI.instance.getIsVisible and DebugUI.instance:getIsVisible() == true then
        DebugUI.instance:close()
        return false
    end
    return DebugUI.Open(options) ~= nil
end

return DebugUI
