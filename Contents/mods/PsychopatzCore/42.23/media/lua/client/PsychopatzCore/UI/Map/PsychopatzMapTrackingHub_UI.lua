-- Reusable Core World Map Tracking Hub UI & Non-Actor Pin Overlay.
--
-- Displays all pinned MapTracking entries (traders, survivors, companions,
-- future quest/fetch objectives, waypoints) with strict knowledge-gated labels,
-- discovered radio frequencies, live bearing/distance, category filters,
-- pan-to-focus, and per-row untrack. Kahlua2-safe Lua 5.1.

pcall(require, "ISUI/ISPanel")
pcall(require, "ISUI/ISButton")

local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local Tracking = require "PsychopatzCore/World/PsychopatzMapTracking"
local Navigator = require "PsychopatzCore/UI/Map/PsychopatzMapTrackingNavigator"
local Client = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
local Host = require "PsychopatzCore/UI/Map/PsychopatzMapHost"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.MapTrackingHub = PsychopatzCore.MapTrackingHub or {}
local Hub = PsychopatzCore.MapTrackingHub

local DEFAULT_WIDTH = 388
local MAX_VISIBLE_ROWS = 7
local ROW_HEIGHT = 44
local HEADER_HEIGHT = 64
local FOOTER_HEIGHT = 46

local CATEGORY_LABELS = {
    all = "ALL",
    colonist = "COLONISTS",
    base = "BASE",
    trader = "TRADERS",
    survivor = "CONTACTS",
    companion = "SQUAD",
    quest = "QUESTS",
    objective = "OBJECTIVES",
    waypoint = "PINS",
}

local function tr(key, fallback)
    local translation = PsychopatzCore and PsychopatzCore.Translation
    if translation and type(translation.GetKey) == "function" then
        local ok, value = pcall(translation.GetKey, key, fallback)
        if ok and type(value) == "string" and value ~= "" then return value end
    end
    return fallback or key
end

local function nowMs()
    if type(getTimestampMs) == "function" then
        local v = tonumber(getTimestampMs())
        if v then return v end
    end
    if type(getTimeInMillis) == "function" then
        local v = tonumber(getTimeInMillis())
        if v then return v end
    end
    return 0
end

local function compareStringsAsc(a, b)
    return tostring(a) < tostring(b)
end

local function focusPinOnMap(map, row)
    if type(row) ~= "table" then return false end
    Tracking.SetFocus(row.id)
    if row.kind == "actor" and row.actorID and Client and type(Client.SetSelected) == "function" then
        Client.SetSelected(row.actorID)
    end
    if map and map.mapAPI and tonumber(row.x) ~= nil and tonumber(row.y) ~= nil then
        if type(map.mapAPI.centerOn) == "function" then
            pcall(map.mapAPI.centerOn, map.mapAPI, tonumber(row.x), tonumber(row.y))
        end
    end
    return true
end

local function formatFreqText(khz)
    local n = tonumber(khz)
    if not n or n <= 0 then return nil end
    return string.format("%.1f MHz", n / 1000.0)
end

local function formatRemainingText(row)
    if row.expiresAtHours == nil then
        if row.isAutoManaged == true and row.category == "colonist" then
            return "LIVE"
        end
        return nil
    end
    local rem = tonumber(row.remainingHours)
    if rem == nil then return nil end
    local totalMins = math.max(1, math.floor(rem * 60 + 0.5))
    local hrs = math.floor(totalMins / 60)
    local mins = totalMins % 60
    if hrs > 0 then
        return string.format("%dh %02dm", hrs, mins)
    end
    return string.format("%dm", mins)
end

local function buildSubtitleLine(row)
    local parts = {}
    if row.status and tostring(row.status) ~= "" then
        parts[#parts + 1] = string.upper(tostring(row.status))
    elseif row.category and tostring(row.category) ~= "" then
        parts[#parts + 1] = string.upper(tostring(row.category))
    end
    local freq = formatFreqText(row.frequencyKhz)
    if freq then parts[#parts + 1] = freq end
    if row.bearing and row.distBand then
        if row.bearing == "HERE" then
            parts[#parts + 1] = "NEARBY"
        else
            parts[#parts + 1] = tostring(row.bearing) .. " " .. tostring(row.distBand)
        end
    elseif row.subtitle and tostring(row.subtitle) ~= "" then
        parts[#parts + 1] = tostring(row.subtitle)
    end
    local remText = formatRemainingText(row)
    if remText then parts[#parts + 1] = remText end
    return table.concat(parts, " | ")
end

local BasePanel = ISPanel or {
    derive = function(_, name)
        local c = { Type = name }
        c.__index = c
        return c
    end,
}

PsychopatzMapTrackingHubWindow = BasePanel:derive("PsychopatzMapTrackingHubWindow")
local Window = PsychopatzMapTrackingHubWindow

function Window:initialise()
    if ISPanel and ISPanel.initialise then ISPanel.initialise(self) end
end

function Window:createChildren()
    if ISPanel and ISPanel.createChildren then ISPanel.createChildren(self) end
    self.filterButtons = {}
    self.rowLocateButtons = {}
    self.rowFocusButtons = {}
    self.rowRemoveButtons = {}

    if ISButton and type(ISButton.new) == "function" then
        self.clearAllButton = ISButton:new(
            10, 0, 108, 26,
            tr("UI_PsychopatzMapTracking_ClearAll", "Clear Timed"),
            self, Window.onClearAll
        )
        self.clearAllButton:initialise()
        self.clearAllButton:instantiate()
        self:addChild(self.clearAllButton)

        self.closeButton = ISButton:new(
            self.width - 78, 0, 68, 26,
            tr("UI_PsychopatzMapTools_Close", "Close"),
            self, Window.onClosePressed
        )
        self.closeButton:initialise()
        self.closeButton:instantiate()
        self:addChild(self.closeButton)
    end

    self:refreshData(true)
end

function Window:onClearAll()
    if self.activeCategory and self.activeCategory ~= "all" then
        Tracking.Clear({ category = self.activeCategory, preserveAuto = true })
    else
        Tracking.Clear({ preserveAuto = true })
    end
    if Navigator and type(Navigator.GetActivePinID) == "function" then
        local activeID = Navigator.GetActivePinID()
        if activeID and not Tracking.IsPinned(activeID) then
            Navigator.StopNavigation("cleared", true)
        end
    end
    self:refreshData(true)
    return true
end

function Window:onClosePressed()
    Hub.Close()
    return true
end

function Window:onFilterClicked(button)
    local cat = button and button._filterCategory or "all"
    self.activeCategory = cat
    self:refreshData(true)
    return true
end

function Window:onRowLocateClicked(button)
    local row = button and button._trackingRow or nil
    if not row or not Navigator or type(Navigator.ToggleNavigate) ~= "function" then return false end
    Navigator.ToggleNavigate(row.id)
    focusPinOnMap(self.map, row)
    self:refreshData(true)
    return true
end

function Window:onRowFocusClicked(button)
    local row = button and button._trackingRow or nil
    if not row then return false end
    focusPinOnMap(self.map, row)
    self:refreshData(true)
    return true
end

function Window:onRowRemoveClicked(button)
    local pinID = button and button._pinID or nil
    if not pinID then return false end
    if Navigator and type(Navigator.IsNavigating) == "function" and Navigator.IsNavigating(pinID) then
        Navigator.StopNavigation("removed", true)
    end
    if Client and type(Client.RemoveTracked) == "function" then
        Client.RemoveTracked(pinID)
    else
        Tracking.Unpin(pinID)
    end
    self:refreshData(true)
    return true
end

function Window:refreshData(force)
    local now = nowMs()
    local rev = Tracking.GetRevision()
    if not force and self._lastRev == rev and now > 0 and self._lastRefreshAt
        and (now - self._lastRefreshAt) < 500
    then
        return
    end
    self._lastRev = rev
    self._lastRefreshAt = now

    local debugAll = Client and Client.IsDebugPresentationEnabled and Client.IsDebugPresentationEnabled() == true
    local allRows = Tracking.ResolveAll(nil, { enforceRadio = not debugAll })
    local catsMap = { all = true }
    local cats = { "all" }
    local extras = {}
    for i = 1, #allRows do
        local c = tostring(allRows[i].category or "survivor")
        if c ~= "" and not catsMap[c] then
            catsMap[c] = true
            extras[#extras + 1] = c
        end
    end
    PCUtil.sort(extras, compareStringsAsc)
    for i = 1, #extras do cats[#cats + 1] = extras[i] end
    if not catsMap[self.activeCategory or "all"] then
        self.activeCategory = "all"
    end
    self.categories = cats

    local visibleRows = {}
    for i = 1, #allRows do
        if self.activeCategory == "all" or tostring(allRows[i].category or "") == self.activeCategory then
            visibleRows[#visibleRows + 1] = allRows[i]
        end
    end
    self.allCount = #allRows
    self.rows = visibleRows
    self:syncControls()
end

function Window:syncControls()
    if not ISButton or type(ISButton.new) ~= "function" then return end

    -- Category filter pills
    local fx = 10
    local fy = 34
    for i = 1, #(self.categories or {}) do
        local cat = self.categories[i]
        local btn = self.filterButtons[i]
        local label = CATEGORY_LABELS[cat] or string.upper(cat)
        local bw = math.max(54, #label * 7 + 16)
        if not btn then
            btn = ISButton:new(fx, fy, bw, 22, label, self, Window.onFilterClicked)
            btn:initialise()
            btn:instantiate()
            self:addChild(btn)
            self.filterButtons[i] = btn
        end
        btn._filterCategory = cat
        if btn.setTitle then btn:setTitle(label) else btn.title = label end
        if btn.setX then btn:setX(fx) else btn.x = fx end
        if btn.setY then btn:setY(fy) else btn.y = fy end
        if btn.setWidth then btn:setWidth(bw) else btn.width = bw end
        if cat == (self.activeCategory or "all") then
            btn.backgroundColor = { r = 0.14, g = 0.34, b = 0.44, a = 0.95 }
            btn.borderColor = { r = 0.36, g = 0.78, b = 0.96, a = 0.95 }
        else
            btn.backgroundColor = { r = 0.08, g = 0.10, b = 0.12, a = 0.90 }
            btn.borderColor = { r = 0.30, g = 0.36, b = 0.42, a = 0.75 }
        end
        if btn.setVisible then btn:setVisible(true) else btn.visible = true end
        fx = fx + bw + 5
    end
    for i = #(self.categories or {}) + 1, #(self.filterButtons or {}) do
        local btn = self.filterButtons[i]
        if btn then
            if btn.setVisible then btn:setVisible(false) else btn.visible = false end
        end
    end

    -- Per-row Locate (Arrow) + Focus + Untrack buttons
    local showCount = math.min(MAX_VISIBLE_ROWS, #(self.rows or {}))
    local y = HEADER_HEIGHT
    local clearableCount = 0
    for i = 1, showCount do
        local row = self.rows[i]
        if row.isAutoManaged ~= true then clearableCount = clearableCount + 1 end
        local isNav = Navigator and type(Navigator.IsNavigating) == "function" and Navigator.IsNavigating(row.id) == true
        local hasCoords = tonumber(row.x) ~= nil and tonumber(row.y) ~= nil

        local locBtn = self.rowLocateButtons[i]
        if not locBtn then
            locBtn = ISButton:new(self.width - 154, y + 9, 54, 24, "Locate", self, Window.onRowLocateClicked)
            locBtn:initialise()
            locBtn:instantiate()
            self:addChild(locBtn)
            self.rowLocateButtons[i] = locBtn
        end
        locBtn._trackingRow = row
        local locLabel = isNav and "Stop" or "Locate"
        if locBtn.setTitle then locBtn:setTitle(locLabel) else locBtn.title = locLabel end
        if locBtn.setX then locBtn:setX(self.width - 154) end
        if locBtn.setY then locBtn:setY(y + 9) end
        if locBtn.setEnable then locBtn:setEnable(hasCoords) end
        if isNav then
            locBtn.backgroundColor = { r = 0.14, g = 0.42, b = 0.24, a = 0.95 }
            locBtn.borderColor = { r = 0.40, g = 0.95, b = 0.56, a = 0.95 }
        else
            locBtn.backgroundColor = { r = 0.10, g = 0.14, b = 0.18, a = 0.92 }
            locBtn.borderColor = { r = 0.36, g = 0.65, b = 0.86, a = 0.85 }
        end
        if locBtn.setVisible then locBtn:setVisible(true) else locBtn.visible = true end

        local focusBtn = self.rowFocusButtons[i]
        if not focusBtn then
            focusBtn = ISButton:new(self.width - 94, y + 9, 54, 24, "Focus", self, Window.onRowFocusClicked)
            focusBtn:initialise()
            focusBtn:instantiate()
            self:addChild(focusBtn)
            self.rowFocusButtons[i] = focusBtn
        end
        focusBtn._trackingRow = row
        if focusBtn.setX then focusBtn:setX(self.width - 94) end
        if focusBtn.setY then focusBtn:setY(y + 9) end
        if focusBtn.setEnable then focusBtn:setEnable(hasCoords) end
        if focusBtn.setVisible then focusBtn:setVisible(true) else focusBtn.visible = true end

        local remBtn = self.rowRemoveButtons[i]
        if not remBtn then
            remBtn = ISButton:new(self.width - 34, y + 9, 24, 24, "X", self, Window.onRowRemoveClicked)
            remBtn:initialise()
            remBtn:instantiate()
            remBtn.backgroundColor = { r = 0.24, g = 0.06, b = 0.06, a = 0.90 }
            remBtn.backgroundColorMouseOver = { r = 0.45, g = 0.10, b = 0.10, a = 0.96 }
            remBtn.borderColor = { r = 0.85, g = 0.26, b = 0.26, a = 0.90 }
            self:addChild(remBtn)
            self.rowRemoveButtons[i] = remBtn
        end
        remBtn._pinID = row.id
        if remBtn.setX then remBtn:setX(self.width - 34) end
        if remBtn.setY then remBtn:setY(y + 9) end
        local showRem = row.isAutoManaged ~= true
        if remBtn.setVisible then remBtn:setVisible(showRem) else remBtn.visible = showRem end

        y = y + ROW_HEIGHT
    end
    for i = showCount + 1, #(self.rowFocusButtons or {}) do
        local lb = self.rowLocateButtons[i]
        local fb = self.rowFocusButtons[i]
        local rb = self.rowRemoveButtons[i]
        if lb then if lb.setVisible then lb:setVisible(false) else lb.visible = false end end
        if fb then if fb.setVisible then fb:setVisible(false) else fb.visible = false end end
        if rb then if rb.setVisible then rb:setVisible(false) else rb.visible = false end end
    end

    local bodyH = math.max(ROW_HEIGHT, showCount * ROW_HEIGHT)
    local totalH = HEADER_HEIGHT + bodyH + FOOTER_HEIGHT
    if self.setHeight then self:setHeight(totalH) else self.height = totalH end

    local footerY = totalH - 36
    if self.clearAllButton then
        if self.clearAllButton.setY then self.clearAllButton:setY(footerY) end
        if self.clearAllButton.setEnable then self.clearAllButton:setEnable(clearableCount > 0) end
    end
    if self.closeButton then
        if self.closeButton.setY then self.closeButton:setY(footerY) end
    end
end

function Window:onMouseDown(x, y)
    local showCount = math.min(MAX_VISIBLE_ROWS, #(self.rows or {}))
    if y >= HEADER_HEIGHT and y < (HEADER_HEIGHT + showCount * ROW_HEIGHT) and x < (self.width - 158) then
        local idx = math.floor((y - HEADER_HEIGHT) / ROW_HEIGHT) + 1
        local row = self.rows and self.rows[idx] or nil
        if row then
            focusPinOnMap(self.map, row)
            self:refreshData(true)
            return true
        end
    end
    if ISPanel and ISPanel.onMouseDown then return ISPanel.onMouseDown(self, x, y) end
    return false
end

function Window:prerender()
    if ISPanel and ISPanel.prerender then ISPanel.prerender(self) end
    self:refreshData(false)

    self:drawRect(0, 0, self.width, self.height, 0.95, 0.03, 0.04, 0.05)
    self:drawRectBorder(0, 0, self.width, self.height, 0.95, 0.28, 0.65, 0.92)
    local title = tr("UI_PsychopatzMapTracking_Title", "Tracked Targets")
        .. " (" .. tostring(self.allCount or 0) .. ")"
    self:drawText(title, 12, 10, 0.95, 0.97, 1.0, 1.0, UIFont.Medium)

    local showCount = math.min(MAX_VISIBLE_ROWS, #(self.rows or {}))
    local y = HEADER_HEIGHT
    if showCount == 0 then
        self:drawText(
            tr("UI_PsychopatzMapTracking_Empty", "No active tracks. Power on a radio or call a contact."),
            12, y + 12, 0.68, 0.74, 0.80, 1.0, UIFont.Small
        )
        return
    end

    for i = 1, showCount do
        local row = self.rows[i]
        local focused = row.focused == true
        local bgA = focused and 0.40 or 0.16
        local bgR = focused and 0.16 or 0.10
        local bgG = focused and 0.34 or 0.12
        local bgB = focused and 0.44 or 0.15
        self:drawRect(8, y + 2, self.width - 16, ROW_HEIGHT - 4, bgA, bgR, bgG, bgB)
        if focused then
            self:drawRectBorder(8, y + 2, self.width - 16, ROW_HEIGHT - 4, 0.85, 0.40, 0.86, 1.0)
        end
        local col = row.color or { r = 0.45, g = 1.0, b = 0.55 }
        self:drawRect(14, y + 14, 10, 10, 1.0, col.r, col.g, col.b)
        self:drawText(tostring(row.label or "Unknown"), 30, y + 6, 0.96, 0.98, 1.0, 1.0, UIFont.Small)
        local sub = buildSubtitleLine(row)
        if sub ~= "" then
            self:drawText(sub, 30, y + 22, 0.72, 0.80, 0.88, 1.0, UIFont.Small)
        end
        y = y + ROW_HEIGHT
    end
end

function Window:close()
    if self.setVisible then self:setVisible(false) end
    if self.removeFromUIManager then self:removeFromUIManager() end
    if Hub.instance == self then Hub.instance = nil end
end

function Window:new(x, y, width, height, map)
    local o = ISPanel and ISPanel.new and ISPanel:new(x, y, width, height)
        or { x = x, y = y, width = width, height = height }
    setmetatable(o, self)
    self.__index = self
    o.map = map
    o.activeCategory = "all"
    o.rows = {}
    o.categories = { "all" }
    o.allCount = 0
    o.moveWithMouse = true
    return o
end

function Hub.Open(map)
    if Hub.instance then
        Hub.instance.map = map or Hub.instance.map
        Hub.instance:refreshData(true)
        if Hub.instance.bringToTop then Hub.instance:bringToTop() end
        return Hub.instance
    end
    local core = type(getCore) == "function" and getCore() or nil
    local sh = core and type(core.getScreenHeight) == "function" and tonumber(core:getScreenHeight()) or 720
    local x = 18
    local y = math.max(90, math.floor(sh * 0.42))
    local modal = Window:new(x, y, DEFAULT_WIDTH, HEADER_HEIGHT + ROW_HEIGHT + FOOTER_HEIGHT, map)
    modal:initialise()
    modal:instantiate()
    if modal.addToUIManager then modal:addToUIManager() end
    if modal.setAlwaysOnTop then modal:setAlwaysOnTop(true) end
    if modal.bringToTop then modal:bringToTop() end
    Hub.instance = modal
    return modal
end

function Hub.Close()
    if Hub.instance and type(Hub.instance.close) == "function" then
        Hub.instance:close()
    end
    Hub.instance = nil
    return true
end

function Hub.Toggle(map)
    if Hub.instance then
        Hub.Close()
        return false
    end
    return Hub.Open(map) ~= nil
end

-- Core World Map overlay for non-actor pins (future quest/fetch objectives & waypoints).
local function renderNonActorPins(map)
    if not map or not map.mapAPI then return end
    local rows = Tracking.ResolveAll(nil, {})
    local t = nowMs()
    local pulse = 0.5 + 0.5 * math.sin((t % 2000) / 2000 * math.pi * 2)
    for i = 1, #rows do
        local row = rows[i]
        if row.kind ~= "actor" and tonumber(row.x) ~= nil and tonumber(row.y) ~= nil then
            local sx = map.mapAPI:worldToUIX(tonumber(row.x), tonumber(row.y))
            local sy = map.mapAPI:worldToUIY(tonumber(row.x), tonumber(row.y))
            local size = row.focused and 13 or 10
            local half = size / 2
            local col = row.color or { r = 0.98, g = 0.62, b = 0.20, a = 1.0 }
            if map.drawRect then
                map:drawRect(sx - half, sy - half, size, size, col.a or 1, col.r, col.g, col.b)
            end
            if map.drawRectBorder then
                map:drawRectBorder(sx - half - 1, sy - half - 1, size + 2, size + 2, 0.95, 0.05, 0.05, 0.05)
                if row.focused then
                    local ring = half + 4 + math.floor(pulse * 4)
                    map:drawRectBorder(sx - ring, sy - ring, ring * 2, ring * 2, 0.65 + 0.30 * pulse, col.r, col.g, col.b)
                end
            end
            if map.drawTextCentre then
                map:drawTextCentre(tostring(row.label or row.id), sx, sy + half + 3, 1, 1, 1, 1, UIFont.Small)
            end
        end
    end
end

if Host and Host.Overlays and type(Host.Overlays.Register) == "function" then
    Host.Overlays.Register("PsychopatzCore:MapTrackingPins", {
        order = 88,
        render = renderNonActorPins,
        enabled = function() return Tracking.Count() > 0 end,
    })
end

if Host and Host.Events and type(Host.Events.Register) == "function" then
    Host.Events.Register("PsychopatzCore:MapTrackingHub", {
        order = 90,
        onClose = function()
            Hub.Close()
            return false
        end,
    })
end

return Hub
