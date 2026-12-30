-- Reusable Core World Map Tracking Hub UI & Non-Actor Pin Overlay.
--
-- Displays all pinned MapTracking entries separated into clean tabs:
--   ALL | COLONISTS | TRADERS | CONTACTS | SETTLEMENTS | PLACES | QUESTS
-- Kahlua2-safe Lua 5.1.

pcall(require, "ISUI/ISPanel")
pcall(require, "ISUI/ISButton")

local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local Tracking = require "PsychopatzCore/World/PsychopatzMapTracking"
local Navigator = require "PsychopatzCore/UI/Map/PsychopatzMapTrackingNavigator"
local Client = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.MapTrackingHub = PsychopatzCore.MapTrackingHub or {}
local Hub = PsychopatzCore.MapTrackingHub

Hub.MODDATA_KEY = "pcMapTrackingHub"
Hub._pinnedOpen = Hub._pinnedOpen == true
Hub._savedState = Hub._savedState or nil
Hub._hydratedPlayer = Hub._hydratedPlayer or nil

require "PsychopatzCore/UI/Map/PsychopatzMapTrackingHub_Model"

local I = Hub.Internal
local MAX_VISIBLE_ROWS = I.MAX_VISIBLE_ROWS
local ROW_HEIGHT = I.ROW_HEIGHT
local HEADER_HEIGHT = I.HEADER_HEIGHT
local FOOTER_HEIGHT = I.FOOTER_HEIGHT
local PORTRAIT_SIZE = I.PORTRAIT_SIZE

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
            I.tr("UI_PsychopatzMapTracking_ClearAll", "Clear Timed"),
            self, Window.onClearAll
        )
        self.clearAllButton:initialise()
        self.clearAllButton:instantiate()
        self:addChild(self.clearAllButton)

        self.closeButton = ISButton:new(
            self.width - 78, 0, 68, 26,
            I.tr("UI_PsychopatzMapTools_Close", "Close"),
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
    I.savePersistedState({ category = cat })
    self:refreshData(true)
    return true
end

function Window:onRowLocateClicked(button)
    local row = button and button._trackingRow or nil
    if not row or not Navigator or type(Navigator.ToggleNavigate) ~= "function" then return false end
    Navigator.ToggleNavigate(row.id)
    I.focusPinOnMap(self.map, row)
    self:refreshData(true)
    return true
end

function Window:onRowFocusClicked(button)
    local row = button and button._trackingRow or nil
    if not row then return false end
    I.focusPinOnMap(self.map, row)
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
    local now = I.nowMs()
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
        local c = I.normalizeTabCategory(allRows[i].category)
        allRows[i].tabCategory = c
        if c ~= "" and not catsMap[c] then
            catsMap[c] = true
            extras[#extras + 1] = c
        end
    end
    PCUtil.sort(extras, I.compareCategories)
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
    local PortraitPanel = I.resolvePortraitPanelClass()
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

    local fx = 10
    local fy = 34
    for i = 1, #(self.categories or {}) do
        local cat = self.categories[i]
        local btn = self.filterButtons[i]
        local label = I.CATEGORY_LABELS[cat] or string.upper(cat)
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
            I.focusPinOnMap(self.map, row)
            self:refreshData(true)
            return true
        end
    end
    if ISPanel and ISPanel.onMouseDown then return ISPanel.onMouseDown(self, x, y) end
    return false
end

function Window:onMouseUp(x, y)
    if ISPanel and ISPanel.onMouseUp then ISPanel.onMouseUp(self, x, y) end
    I.savePersistedState({ x = self.x, y = self.y })
end

function Window:prerender()
    if ISPanel and ISPanel.prerender then ISPanel.prerender(self) end
    self:refreshData(false)

    self:drawRect(0, 0, self.width, self.height, 0.95, 0.03, 0.04, 0.05)
    self:drawRectBorder(0, 0, self.width, self.height, 0.95, 0.28, 0.65, 0.92)
    local title = I.tr("UI_PsychopatzMapTracking_Title", "Tracked Targets")
        .. " (" .. tostring(self.allCount or 0) .. ")"
    self:drawText(title, 12, 10, 0.95, 0.97, 1.0, 1.0, UIFont.Medium)

    local badgeText, badgeCol = I.resolveRadioBadge()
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
            I.tr("UI_PsychopatzMapTracking_Empty", "No active tracks. Power on a radio or call a contact."),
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
            local tex = I.resolveCategoryIconTexture(row)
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
        local sub = I.buildSubtitleLine(row)
        if sub ~= "" then
            self:drawText(sub, 54, y + 26, 0.72, 0.80, 0.88, 1.0, UIFont.Small)
        end
        y = y + ROW_HEIGHT
    end
end

function Window:close()
    I.savePersistedState({ x = self.x, y = self.y })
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

require "PsychopatzCore/UI/Map/PsychopatzMapTrackingHub_MapOverlay"

return Hub
