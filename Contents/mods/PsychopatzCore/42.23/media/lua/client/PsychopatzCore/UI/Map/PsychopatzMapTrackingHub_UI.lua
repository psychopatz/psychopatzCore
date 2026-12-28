-- Reusable Core World Map Tracking Hub UI & Non-Actor Pin Overlay.
--
-- Displays all pinned MapTracking entries separated into clean tabs:
--   ALL | COLONISTS | TRADERS | CONTACTS | SETTLEMENTS | PLACES | QUESTS
-- Features:
--   * Entity rows render the live 3D face portrait (PsychopatzPortraitPanel)
--   * Settlements & Places render crisp icon badges (tent.png / roadblock.png)
--   * Toggleable & sticky open state: reopening the World Map restores the hub
--     at its last position & category tab when toggled ON (persisted to player ModData)
--   * Per-row [ Locate / Stop ] (drives Core EventMarkers arrow), [ Focus ], [ X ]
-- Kahlua2-safe Lua 5.1.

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

Hub.MODDATA_KEY = "pcMapTrackingHub"
Hub._pinnedOpen = Hub._pinnedOpen == true
Hub._savedState = Hub._savedState or nil
Hub._hydratedPlayer = Hub._hydratedPlayer or nil

local DEFAULT_WIDTH = 420
local MAX_VISIBLE_ROWS = 7
local ROW_HEIGHT = 50
local HEADER_HEIGHT = 64
local FOOTER_HEIGHT = 46
local PORTRAIT_SIZE = 36

local CATEGORY_LABELS = {
    all = "ALL",
    colonist = "COLONISTS",
    trader = "TRADERS",
    survivor = "CONTACTS",
    settlement = "SETTLEMENTS",
    base = "SETTLEMENTS",
    place = "PLACES",
    waypoint = "PLACES",
    event = "EVENTS",
    ambush = "EVENTS",
    trap = "EVENTS",
    sos = "EVENTS",
    distress = "EVENTS",
    signal = "EVENTS",
    companion = "SQUAD",
    quest = "QUESTS",
    objective = "QUESTS",
}

local CATEGORY_ORDER = {
    all = 1,
    colonist = 2,
    trader = 3,
    survivor = 4,
    settlement = 5,
    place = 6,
    event = 7,
    quest = 8,
    companion = 9,
}

local CATEGORY_ICON_FILES = {
    settlement = "tent.png",
    base = "tent.png",
    place = "roadblock.png",
    waypoint = "roadblock.png",
    event = "raid.png",
    ambush = "raid.png",
    trap = "thief.png",
    sos = "defend.png",
    distress = "defend.png",
    signal = "raid.png",
    colonist = "crew.png",
    companion = "crew.png",
    trader = "loot.png",
    survivor = "friend.png",
    quest = "defend.png",
    objective = "defend.png",
}

local function normalizeTabCategory(cat)
    local c = string.lower(tostring(cat or "place"))
    if c == "base" then return "settlement" end
    if c == "waypoint" then return "place" end
    if c == "objective" then return "quest" end
    if c == "event" then return "event" end
    local evtReg = PsychopatzCore and PsychopatzCore.MapEventTypes or nil
    if evtReg and type(evtReg.Has) == "function" and evtReg.Has(c) then
        return "event"
    end
    if c == "ambush" or c == "trap" or c == "sos" or c == "distress" or c == "signal" then
        return "event"
    end
    if c == "" then return "place" end
    return c
end

local function compareCategories(a, b)
    local oa = CATEGORY_ORDER[a] or 50
    local ob = CATEGORY_ORDER[b] or 50
    if oa ~= ob then return oa < ob end
    return tostring(a) < tostring(b)
end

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

local function currentPlayer()
    if type(getSpecificPlayer) == "function" then
        local p = getSpecificPlayer(0)
        if p then return p end
    end
    if type(getPlayer) == "function" then return getPlayer() end
    return nil
end

local function readPersistedState(player)
    local p = player or currentPlayer()
    if not p then return Hub._savedState end
    if Hub._hydratedPlayer == p and type(Hub._savedState) == "table" then
        return Hub._savedState
    end
    Hub._hydratedPlayer = p
    if type(p.getModData) == "function" then
        local ok, md = pcall(p.getModData, p)
        if ok and type(md) == "table" and type(md[Hub.MODDATA_KEY]) == "table" then
            local saved = md[Hub.MODDATA_KEY]
            Hub._savedState = {
                open = saved.open == true,
                x = tonumber(saved.x),
                y = tonumber(saved.y),
                category = type(saved.category) == "string" and saved.category or "all",
            }
            Hub._pinnedOpen = Hub._savedState.open == true
            return Hub._savedState
        end
    end
    Hub._savedState = { open = Hub._pinnedOpen == true, category = "all" }
    return Hub._savedState
end

local function savePersistedState(patch, player)
    local st = readPersistedState(player) or { open = false, category = "all" }
    if type(patch) == "table" then
        if patch.open ~= nil then st.open = patch.open == true end
        if tonumber(patch.x) ~= nil then st.x = math.floor(tonumber(patch.x)) end
        if tonumber(patch.y) ~= nil then st.y = math.floor(tonumber(patch.y)) end
        if type(patch.category) == "string" and patch.category ~= "" then
            st.category = patch.category
        end
    end
    Hub._savedState = st
    Hub._pinnedOpen = st.open == true
    local p = player or currentPlayer()
    if p and type(p.getModData) == "function" then
        local ok, md = pcall(p.getModData, p)
        if ok and type(md) == "table" then
            md[Hub.MODDATA_KEY] = {
                open = st.open == true,
                x = st.x,
                y = st.y,
                category = st.category,
            }
        end
    end
    return st
end

function Hub.IsPinnedOpen(player)
    local st = readPersistedState(player)
    return (st and st.open == true) or Hub._pinnedOpen == true
end

function Hub.SetPinnedOpen(open, player)
    savePersistedState({ open = open == true }, player)
    return Hub._pinnedOpen
end

local function resolvePortraitPanelClass()
    local ui = PsychopatzCore and PsychopatzCore.UI or nil
    if ui and type(ui.PortraitPanel) == "table" and type(ui.PortraitPanel.new) == "function" then
        return ui.PortraitPanel
    end
    local ok, loaded = pcall(require, "PsychopatzCore/UI/Components/PsychopatzPortraitPanel")
    if ok and type(loaded) == "table" and type(loaded.new) == "function" then
        return loaded
    end
    return nil
end

local function resolveCategoryIconTexture(row)
    if type(getTexture) ~= "function" then return nil end
    local meta = type(row.meta) == "table" and row.meta or nil
    local iconName = meta and meta.markerIcon or nil
    if not iconName then
        local evtReg = PsychopatzCore and PsychopatzCore.MapEventTypes or nil
        if evtReg and type(evtReg.Get) == "function" then
            local def = (meta and meta.eventType and evtReg.Get(meta.eventType))
                or evtReg.Get(row.category)
            if def and def.markerIcon then
                iconName = def.markerIcon
            end
        end
    end
    iconName = iconName
        or CATEGORY_ICON_FILES[tostring(row.category or "place")]
        or CATEGORY_ICON_FILES[normalizeTabCategory(row.category)]
        or "roadblock.png"
    return getTexture("media/ui/EventMarkers/" .. tostring(iconName))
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
    self.rowPortraits = {}
    self.rowPortraitActive = {}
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
    Hub.SetPinnedOpen(false)
    Hub.Close(false)
    return true
end

function Window:onFilterClicked(button)
    local cat = button and button._filterCategory or "all"
    self.activeCategory = cat
    savePersistedState({ category = cat })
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
        local c = normalizeTabCategory(allRows[i].category)
        allRows[i].tabCategory = c
        if c ~= "" and not catsMap[c] then
            catsMap[c] = true
            extras[#extras + 1] = c
        end
    end
    PCUtil.sort(extras, compareCategories)
    for i = 1, #extras do cats[#cats + 1] = extras[i] end
    if not catsMap[self.activeCategory or "all"] then
        self.activeCategory = "all"
    end
    self.categories = cats

    local visibleRows = {}
    for i = 1, #allRows do
        if self.activeCategory == "all" or allRows[i].tabCategory == self.activeCategory then
            visibleRows[#visibleRows + 1] = allRows[i]
        end
    end
    self.allCount = #allRows
    self.rows = visibleRows
    self:syncControls()
end

function Window:syncRowPortrait(index, row, y)
    local portraitSpec = (type(Tracking.ResolvePortraitSpec) == "function")
        and Tracking.ResolvePortraitSpec(nil, row) or nil
    local panel = self.rowPortraits[index]
    if type(portraitSpec) ~= "table" then
        self.rowPortraitActive[index] = false
        if panel then
            if type(panel.setVisible) == "function" then panel:setVisible(false) else panel.visible = false end
        end
        return false
    end
    local PortraitPanel = resolvePortraitPanelClass()
    if not PortraitPanel then
        self.rowPortraitActive[index] = false
        return false
    end
    local px = 12
    local py = y + math.floor((ROW_HEIGHT - PORTRAIT_SIZE) / 2)
    if not panel then
        panel = PortraitPanel:new(px, py, PORTRAIT_SIZE, PORTRAIT_SIZE, {
            zoom = 18,
            xOffset = 0,
            yOffset = -0.85,
            direction = IsoDirections and IsoDirections.S,
            animSetName = false,
            stateName = "idle",
            animate = false,
            faceOnly = true,
            includeCurrentClothing = true,
            clothingMode = "current",
            showBackground = false,
            showBorder = false,
            padding = 0,
        })
        panel.bConsumeMouseEvents = false
        if panel.initialise then panel:initialise() end
        if panel.instantiate then panel:instantiate() end
        if panel.modelView then panel.modelView.bConsumeMouseEvents = false end
        if self.addChild then self:addChild(panel) end
        self.rowPortraits[index] = panel
    end
    if panel.setX then panel:setX(px) else panel.x = px end
    if panel.setY then panel:setY(py) else panel.y = py end
    local sig = tostring(row.actorID or row.id) .. ":" .. tostring(row.actorEntry and row.actorEntry.revision or 0)
    if panel._boundSig ~= sig and type(panel.setTarget) == "function" then
        local ok = pcall(panel.setTarget, panel, nil, portraitSpec, true)
        if ok then panel._boundSig = sig end
    end
    local active = panel._boundSig ~= nil
    self.rowPortraitActive[index] = active
    if type(panel.setVisible) == "function" then panel:setVisible(active) else panel.visible = active end
    return active
end

function Window:syncControls()
    if not ISButton or type(ISButton.new) ~= "function" then return end

    -- Category filter pills (auto-wrap if many tabs exist)
    local fx = 10
    local fy = 34
    for i = 1, #(self.categories or {}) do
        local cat = self.categories[i]
        local btn = self.filterButtons[i]
        local label = CATEGORY_LABELS[cat] or string.upper(cat)
        local bw = math.max(48, #label * 7 + 14)
        if (fx + bw) > (self.width - 10) and fx > 10 then
            fx = 10
            fy = fy + 25
        end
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
        fx = fx + bw + 4
    end
    for i = #(self.categories or {}) + 1, #(self.filterButtons or {}) do
        local btn = self.filterButtons[i]
        if btn then
            if btn.setVisible then btn:setVisible(false) else btn.visible = false end
        end
    end

    self._bodyTop = fy + 28
    local showCount = math.min(MAX_VISIBLE_ROWS, #(self.rows or {}))
    local y = self._bodyTop
    local clearableCount = 0
    for i = 1, showCount do
        local row = self.rows[i]
        if row.isAutoManaged ~= true then clearableCount = clearableCount + 1 end
        local isNav = Navigator and type(Navigator.IsNavigating) == "function" and Navigator.IsNavigating(row.id) == true
        local hasCoords = tonumber(row.x) ~= nil and tonumber(row.y) ~= nil

        self:syncRowPortrait(i, row, y)

        local btnY = y + math.floor((ROW_HEIGHT - 24) / 2)
        local locBtn = self.rowLocateButtons[i]
        if not locBtn then
            locBtn = ISButton:new(self.width - 154, btnY, 54, 24, "Locate", self, Window.onRowLocateClicked)
            locBtn:initialise()
            locBtn:instantiate()
            self:addChild(locBtn)
            self.rowLocateButtons[i] = locBtn
        end
        locBtn._trackingRow = row
        local locLabel = isNav and "Stop" or "Locate"
        if locBtn.setTitle then locBtn:setTitle(locLabel) else locBtn.title = locLabel end
        if locBtn.setX then locBtn:setX(self.width - 154) end
        if locBtn.setY then locBtn:setY(btnY) end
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
            focusBtn = ISButton:new(self.width - 94, btnY, 54, 24, "Focus", self, Window.onRowFocusClicked)
            focusBtn:initialise()
            focusBtn:instantiate()
            self:addChild(focusBtn)
            self.rowFocusButtons[i] = focusBtn
        end
        focusBtn._trackingRow = row
        if focusBtn.setX then focusBtn:setX(self.width - 94) end
        if focusBtn.setY then focusBtn:setY(btnY) end
        if focusBtn.setEnable then focusBtn:setEnable(hasCoords) end
        if focusBtn.setVisible then focusBtn:setVisible(true) else focusBtn.visible = true end

        local remBtn = self.rowRemoveButtons[i]
        if not remBtn then
            remBtn = ISButton:new(self.width - 34, btnY, 24, 24, "X", self, Window.onRowRemoveClicked)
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
        if remBtn.setY then remBtn:setY(btnY) end
        local showRem = row.isAutoManaged ~= true
        if remBtn.setVisible then remBtn:setVisible(showRem) else remBtn.visible = showRem end

        y = y + ROW_HEIGHT
    end
    for i = showCount + 1, MAX_VISIBLE_ROWS do
        local pt = self.rowPortraits[i]
        local lb = self.rowLocateButtons[i]
        local fb = self.rowFocusButtons[i]
        local rb = self.rowRemoveButtons[i]
        self.rowPortraitActive[i] = false
        if pt then if pt.setVisible then pt:setVisible(false) else pt.visible = false end end
        if lb then if lb.setVisible then lb:setVisible(false) else lb.visible = false end end
        if fb then if fb.setVisible then fb:setVisible(false) else fb.visible = false end end
        if rb then if rb.setVisible then rb:setVisible(false) else rb.visible = false end end
    end

    local bodyH = math.max(ROW_HEIGHT, showCount * ROW_HEIGHT)
    local totalH = self._bodyTop + bodyH + FOOTER_HEIGHT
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
    local top = self._bodyTop or HEADER_HEIGHT
    local showCount = math.min(MAX_VISIBLE_ROWS, #(self.rows or {}))
    if y >= top and y < (top + showCount * ROW_HEIGHT) and x < (self.width - 158) then
        local idx = math.floor((y - top) / ROW_HEIGHT) + 1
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

function Window:onMouseUp(x, y)
    if ISPanel and ISPanel.onMouseUp then ISPanel.onMouseUp(self, x, y) end
    savePersistedState({ x = self.x, y = self.y })
end

local function resolveRadioBadge()
    local rds = PsychopatzCore and PsychopatzCore.RadioDeviceState or nil
    local p = currentPlayer()
    if not rds or not p or type(rds.FindActivePlayerDevice) ~= "function" then
        return nil, nil
    end
    local dev = rds.FindActivePlayerDevice(p)
    if not dev then
        return "RADIO: OFF", { r = 0.92, g = 0.36, b = 0.34 }
    end
    if type(rds.IsStationaryHam) == "function" and rds.IsStationaryHam(dev) then
        return "HAM: ON", { r = 0.22, g = 0.90, b = 1.00 }
    end
    if type(rds.GetActiveBaseRepeater) == "function" and rds.GetActiveBaseRepeater(p) ~= nil then
        return "HAM RELAY", { r = 0.22, g = 0.90, b = 1.00 }
    end
    return "RADIO: ON", { r = 0.32, g = 0.94, b = 0.56 }
end

function Window:prerender()
    if ISPanel and ISPanel.prerender then ISPanel.prerender(self) end
    self:refreshData(false)

    self:drawRect(0, 0, self.width, self.height, 0.95, 0.03, 0.04, 0.05)
    self:drawRectBorder(0, 0, self.width, self.height, 0.95, 0.28, 0.65, 0.92)
    local title = tr("UI_PsychopatzMapTracking_Title", "Tracked Targets")
        .. " (" .. tostring(self.allCount or 0) .. ")"
    self:drawText(title, 12, 10, 0.95, 0.97, 1.0, 1.0, UIFont.Medium)

    local badgeText, badgeCol = resolveRadioBadge()
    if badgeText and badgeCol then
        local bw = math.max(76, #badgeText * 7 + 14)
        local bx = self.width - bw - 10
        local by = 9
        self:drawRect(bx, by, bw, 18, 0.85, 0.06, 0.08, 0.11)
        self:drawRectBorder(bx, by, bw, 18, 0.92, badgeCol.r, badgeCol.g, badgeCol.b)
        if self.drawTextCentre then
            self:drawTextCentre(badgeText, bx + bw / 2, by + 2, badgeCol.r, badgeCol.g, badgeCol.b, 1.0, UIFont.Small)
        end
    end

    local showCount = math.min(MAX_VISIBLE_ROWS, #(self.rows or {}))
    local y = self._bodyTop or HEADER_HEIGHT
    if showCount == 0 then
        self:drawText(
            tr("UI_PsychopatzMapTracking_Empty", "No active tracks. Power on a radio or call a contact."),
            12, y + 14, 0.68, 0.74, 0.80, 1.0, UIFont.Small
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
        local avatarX = 12
        local avatarY = y + math.floor((ROW_HEIGHT - PORTRAIT_SIZE) / 2)
        self:drawRect(avatarX, avatarY, PORTRAIT_SIZE, PORTRAIT_SIZE, 0.75, 0.06, 0.08, 0.10)
        self:drawRectBorder(avatarX, avatarY, PORTRAIT_SIZE, PORTRAIT_SIZE, 0.90, col.r, col.g, col.b)

        if self.rowPortraitActive[i] ~= true then
            local tex = resolveCategoryIconTexture(row)
            if tex and self.drawTextureScaledAspect then
                local pad = 4
                self:drawTextureScaledAspect(tex, avatarX + pad, avatarY + pad,
                    PORTRAIT_SIZE - pad * 2, PORTRAIT_SIZE - pad * 2, 1.0, col.r, col.g, col.b)
            else
                self:drawRect(avatarX + 10, avatarY + 10, PORTRAIT_SIZE - 20, PORTRAIT_SIZE - 20,
                    1.0, col.r, col.g, col.b)
            end
        end

        self:drawText(tostring(row.label or "Unknown"), 54, y + 8, 0.96, 0.98, 1.0, 1.0, UIFont.Small)
        local sub = buildSubtitleLine(row)
        if sub ~= "" then
            self:drawText(sub, 54, y + 26, 0.72, 0.80, 0.88, 1.0, UIFont.Small)
        end
        y = y + ROW_HEIGHT
    end
end

function Window:close()
    savePersistedState({ x = self.x, y = self.y })
    if self.setVisible then self:setVisible(false) end
    if self.removeFromUIManager then self:removeFromUIManager() end
    if Hub.instance == self then Hub.instance = nil end
end

function Window:new(x, y, width, height, map, activeCategory)
    local o = ISPanel and ISPanel.new and ISPanel:new(x, y, width, height)
        or { x = x, y = y, width = width, height = height }
    setmetatable(o, self)
    self.__index = self
    o.map = map
    o.activeCategory = activeCategory or "all"
    o.rows = {}
    o.categories = { "all" }
    o.allCount = 0
    o.moveWithMouse = true
    return o
end

function Hub.Open(map, opts)
    opts = type(opts) == "table" and opts or {}
    if opts.persist ~= false then
        Hub.SetPinnedOpen(true)
    end
    if Hub.instance then
        Hub.instance.map = map or Hub.instance.map
        Hub.instance:refreshData(true)
        if Hub.instance.bringToTop then Hub.instance:bringToTop() end
        return Hub.instance
    end
    local st = readPersistedState() or {}
    local core = type(getCore) == "function" and getCore() or nil
    local sw = core and type(core.getScreenWidth) == "function" and tonumber(core:getScreenWidth()) or 1280
    local sh = core and type(core.getScreenHeight) == "function" and tonumber(core:getScreenHeight()) or 720
    local x = tonumber(st.x) or 18
    local y = tonumber(st.y) or math.max(90, math.floor(sh * 0.42))
    x = math.max(8, math.min(sw - DEFAULT_WIDTH - 8, x))
    y = math.max(48, math.min(sh - 160, y))
    local modal = Window:new(x, y, DEFAULT_WIDTH, HEADER_HEIGHT + ROW_HEIGHT + FOOTER_HEIGHT, map, st.category or "all")
    if modal.initialise then modal:initialise() end
    if modal.instantiate then modal:instantiate() end
    if modal.addToUIManager then modal:addToUIManager() end
    if modal.setAlwaysOnTop then modal:setAlwaysOnTop(true) end
    if modal.bringToTop then modal:bringToTop() end
    Hub.instance = modal
    return modal
end

function Hub.Close(preservePinned)
    if preservePinned ~= true then
        Hub.SetPinnedOpen(false)
    end
    if Hub.instance and type(Hub.instance.close) == "function" then
        Hub.instance:close()
    end
    Hub.instance = nil
    return true
end

function Hub.HideForMapClose()
    return Hub.Close(true)
end

function Hub.OnMapOpen(map)
    if Hub.IsPinnedOpen() then
        return Hub.Open(map, { persist = false })
    end
    return nil
end

function Hub.Toggle(map)
    if Hub.instance then
        Hub.Close(false)
        return false
    end
    return Hub.Open(map, { persist = true }) ~= nil
end

local PIN_DOT_TEXTURE = getTexture and getTexture("media/ui/circle.png") or nil

local function drawPinCircleRing(map, cx, cy, radius, r, g, b, a)
    if map.javaObject and map.javaObject.DrawLine then
        local segments = 24
        local step = (math.pi * 2) / segments
        local prevX = cx + radius
        local prevY = cy
        for i = 1, segments do
            local ang = step * i
            local nx = cx + math.cos(ang) * radius
            local ny = cy + math.sin(ang) * radius
            map.javaObject:DrawLine(nil, prevX, prevY, nx, ny, 2, r, g, b, a)
            prevX, prevY = nx, ny
        end
        return true
    end
    return false
end

-- Core World Map overlay for non-actor pins (settlements, places, quests/objectives).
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
            local col = row.color or { r = 0.98, g = 0.62, b = 0.20, a = 1.0 }
            local searchRadius = type(row.meta) == "table" and tonumber(row.meta.radius) or nil
            if searchRadius and searchRadius > 0 then
                local edgeX = map.mapAPI:worldToUIX(tonumber(row.x) + searchRadius, tonumber(row.y))
                local uiRadius = math.max(12, math.abs(edgeX - sx))
                if PIN_DOT_TEXTURE and map.drawTextureScaledAspect then
                    map:drawTextureScaledAspect(
                        PIN_DOT_TEXTURE,
                        sx - uiRadius, sy - uiRadius, uiRadius * 2, uiRadius * 2,
                        0.12 + 0.05 * pulse, col.r, col.g, col.b
                    )
                end
                drawPinCircleRing(map, sx, sy, uiRadius, col.r, col.g, col.b, 0.55 + 0.20 * pulse)
            end
            local isIconPin = (row.kind == "event")
                or (type(row.meta) == "table" and type(row.meta.markerIcon) == "string" and row.meta.markerIcon ~= "")
            local iconTex = isIconPin and resolveCategoryIconTexture(row) or nil
            local size = iconTex and (row.focused and 24 or 20) or (row.focused and 13 or 10)
            local half = size / 2
            if row.focused then
                local ring = half + 4 + math.floor(pulse * 4)
                local ringAlpha = 0.65 + 0.30 * pulse
                if PIN_DOT_TEXTURE and map.drawTextureScaledAspect then
                    map:drawTextureScaledAspect(PIN_DOT_TEXTURE, sx - ring, sy - ring, ring * 2, ring * 2,
                        0.15 + 0.10 * pulse, col.r, col.g, col.b)
                end
                if not drawPinCircleRing(map, sx, sy, ring, col.r, col.g, col.b, ringAlpha)
                    and map.drawRectBorder
                then
                    map:drawRectBorder(sx - ring, sy - ring, ring * 2, ring * 2, ringAlpha, col.r, col.g, col.b)
                end
            end
            if iconTex and map.drawTextureScaledAspect then
                local bgPad = 3
                if PIN_DOT_TEXTURE then
                    map:drawTextureScaledAspect(PIN_DOT_TEXTURE,
                        sx - half - bgPad, sy - half - bgPad,
                        size + bgPad * 2, size + bgPad * 2,
                        0.88, 0.05, 0.06, 0.08)
                end
                drawPinCircleRing(map, sx, sy, half + bgPad, col.r, col.g, col.b, 0.90)
                map:drawTextureScaledAspect(iconTex, sx - half, sy - half, size, size,
                    col.a or 1, 1, 1, 1)
            elseif PIN_DOT_TEXTURE and map.drawTextureScaledAspect then
                local pad = 1.5
                map:drawTextureScaledAspect(PIN_DOT_TEXTURE, sx - half - pad, sy - half - pad,
                    size + pad * 2, size + pad * 2, 0.95, 0.05, 0.05, 0.05)
                map:drawTextureScaledAspect(PIN_DOT_TEXTURE, sx - half, sy - half, size, size,
                    col.a or 1, col.r, col.g, col.b)
            else
                if map.drawRect then
                    map:drawRect(sx - half, sy - half, size, size, col.a or 1, col.r, col.g, col.b)
                end
                if map.drawRectBorder then
                    map:drawRectBorder(sx - half - 1, sy - half - 1, size + 2, size + 2, 0.95, 0.05, 0.05, 0.05)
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
        onOpen = function(map)
            Hub.OnMapOpen(map)
            return false
        end,
        onClose = function()
            Hub.HideForMapClose()
            return false
        end,
    })
end

local function resetSession()
    if Hub.instance and type(Hub.instance.close) == "function" then
        Hub.instance:close()
    end
    Hub.instance = nil
    Hub._pinnedOpen = false
    Hub._savedState = nil
    Hub._hydratedPlayer = nil
end

if Events and not Hub._resetHooksInstalled then
    Hub._resetHooksInstalled = true
    if Events.OnMainMenuEnter and type(Events.OnMainMenuEnter.Add) == "function" then
        Events.OnMainMenuEnter.Add(resetSession)
    end
    if Events.OnResetLua and type(Events.OnResetLua.Add) == "function" then
        Events.OnResetLua.Add(resetSession)
    end
end

return Hub
