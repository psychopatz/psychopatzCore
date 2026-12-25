require "ISUI/ISPanelJoypad"
require "PsychopatzCore/UI/Components/PsychopatzUIControls"

local GridRegion = require "PsychopatzCore/World/PC_GridRegion"
local Editor = require "PsychopatzCore/World/PC_GridRegionEditor"
local UI = PsychopatzCore.UI
local Theme = UI.Theme
local Layout = UI.Layout
local Translation = PsychopatzCore.Translation

local Selector = ISPanelJoypad:derive("PsychopatzGridRegionSelector")
PsychopatzCore.UI.GridRegionSelector = Selector

local function tr(key, fallback)
    if Translation and Translation.GetKey then return Translation.GetKey(key, fallback) end
    local value = getText and getText(key) or nil
    if not value or value == key then return fallback end
    return value
end

local function clone(region)
    return GridRegion.normalize(region or GridRegion.new())
end

local function validationText(reason)
    if reason == "EMPTY_REGION" then return tr("UI_PsychopatzRegion_Empty", "Select at least one tile") end
    if reason == "REGION_CAPACITY_EXCEEDED" then return tr("UI_PsychopatzRegion_CapacityExceeded", "Selection exceeds the tile cap") end
    if reason == "INVALID_TILE" then return tr("UI_PsychopatzRegion_InvalidTile", "Selection contains an invalid tile") end
    return tostring(reason or "")
end

local function invalidPlacementText(reason)
    local prefix = tr("UI_PsychopatzRegion_InvalidPlacement", "INVALID PLACEMENT")
    local detail = validationText(reason)
    if detail == "" or detail == "INVALID_TILE" then return prefix end
    return prefix .. " - " .. detail
end

local function nowMs()
    if getTimeInMillis then return tonumber(getTimeInMillis()) or 0 end
    if getTimestampMs then return tonumber(getTimestampMs()) or 0 end
    return 0
end

local function renderRegion(playerNum, region, color, forcedZ)
    for z, level in pairs(region and region.levels or {}) do
        local drawZ = forcedZ == nil and z or forcedZ
        for y, spans in pairs(level.rows) do
            for index = 1, #spans, 2 do
                addAreaHighlightForPlayer(playerNum, spans[index], y,
                    spans[index + 1] + 1, y + 1, drawZ, color.r, color.g, color.b, color.a)
            end
        end
    end
end

Selector.Internal = {
    tr = tr,
    clone = clone,
    validationText = validationText,
    invalidPlacementText = invalidPlacementText,
    nowMs = nowMs,
}

require "PsychopatzCore/UI/World/PsychopatzGridRegionSelector_Interaction"

function Selector:createChildren()
    local definitions = {
        { "replace", tr("UI_PsychopatzRegion_Replace", "REPLACE"), "selected" },
        { "add", tr("UI_PsychopatzRegion_Add", "ADD"), "quiet" },
        { "erase", tr("UI_PsychopatzRegion_Erase", "ERASE"), "quiet" },
        { "undo", tr("UI_PsychopatzRegion_Undo", "UNDO"), "quiet" },
        { "reset", tr("UI_PsychopatzRegion_Reset", "RESET"), "quiet" },
        { "confirm", tr("UI_PsychopatzRegion_Confirm", "CONFIRM"), "success" },
        { "cancel", tr("UI_PsychopatzRegion_Cancel", "CANCEL"), "danger" },
    }
    self.controls, self.toolButtons = {}, {}
    for _, definition in ipairs(definitions) do
        local button = UI.CreateButton(self, {
            id = definition[1], title = definition[2], target = self,
            onclick = Selector.onControl, variant = definition[3],
        })
        self.controls[#self.controls + 1] = button
        if definition[1] == "replace" or definition[1] == "add" or definition[1] == "erase" then
            self.toolButtons[definition[1]] = button
        end
    end
    if self.selectionKind == "point" then
        self.toolButtons.replace:setVisible(false)
        self.toolButtons.add:setVisible(false)
        self.toolButtons.erase:setVisible(false)
    end
    self:layoutControls()
end

function Selector:layoutControls()
    local x, y, gap, height = 12, self.height - 40, 6, 27
    local visible = {}
    for _, button in ipairs(self.controls or {}) do
        if button:getIsVisible() then visible[#visible + 1] = button end
    end
    local width = math.floor((self.width - 24 - gap * (#visible - 1)) / #visible)
    for _, button in ipairs(visible) do
        button:setX(x); button:setY(y); button:setWidth(width); button:setHeight(height)
        x = x + width + gap
    end
end

function Selector:prerender()
    ISPanelJoypad.prerender(self)
    self:drawRect(0, 0, self.width, self.height, Theme.colors.window.a,
        Theme.colors.window.r, Theme.colors.window.g, Theme.colors.window.b)
    self:drawRectBorder(0, 0, self.width, self.height, Theme.colors.borderStrong.a,
        Theme.colors.borderStrong.r, Theme.colors.borderStrong.g, Theme.colors.borderStrong.b)
    self:drawRect(0, 0, self.width, 2, 0.9, Theme.colors.accent.r, Theme.colors.accent.g, Theme.colors.accent.b)
    local stats = self.selectionStats or Editor.stats(self.region)
    local textWidth = math.max(40, self.width - 24)
    self:drawText(Layout.Ellipsize(self.titleText, UIFont.Medium, textWidth),
        12, 10, Theme.colors.text.r, Theme.colors.text.g, Theme.colors.text.b, 1, UIFont.Medium)
    self:drawText(Layout.Ellipsize(self.instructionText, UIFont.Small, textWidth),
        12, 34, Theme.colors.textMuted.r, Theme.colors.textMuted.g, Theme.colors.textMuted.b, 1, UIFont.Small)
    local metric = tostring(stats.tileCount or 0) .. " " .. tr("UI_PsychopatzRegion_Tiles", "tiles")
    if self.maxTiles then metric = metric .. " / " .. tostring(self.maxTiles) end
    if stats.width > 0 then
        metric = metric .. "   " .. tostring(stats.width) .. " x " .. tostring(stats.height)
            .. "   " .. tostring(stats.spanCount) .. " " .. tr("UI_PsychopatzRegion_Spans", "spans")
    end
    if stats.claimed and stats.capacity then
        metric = metric .. "   " .. tostring(stats.claimed) .. "/" .. tostring(stats.capacity)
            .. " " .. tr("UI_PsychopatzRegion_Claimed", "claimed")
    end
    self:drawText(Layout.Ellipsize(metric, UIFont.Small, textWidth), 12, 57,
        Theme.colors.accent.r, Theme.colors.accent.g, Theme.colors.accent.b, 1, UIFont.Small)
    local state = self.validationMessage ~= "" and self.validationMessage
        or tr("UI_PsychopatzRegion_Valid", "Selection ready")
    local color = self.validationMessage ~= "" and Theme.colors.danger or Theme.colors.success
    self:drawText(Layout.Ellipsize(state, UIFont.Small, textWidth), 12, 79,
        color.r, color.g, color.b, 1, UIFont.Small)

    for _, layer in ipairs(self.guideLayers or {}) do
        renderRegion(self.playerNum, layer.region, layer.color, layer.renderZ)
    end
    if self.guideRegion then
        renderRegion(self.playerNum, self.guideRegion, self.guideColor, self.guideRenderZ)
    end
    renderRegion(self.playerNum, self.region, self.highlightColor)
    if self.invalidRegion then renderRegion(self.playerNum, self.invalidRegion, self.invalidColor) end
    if self.preview then renderRegion(self.playerNum, self.preview, self.previewColor) end
    if self.previewInvalidRegion then
        renderRegion(self.playerNum, self.previewInvalidRegion, self.invalidColor)
    end
    if not self.dragging then
        local square, x, y, z = self:pickSquare(getMouseX(), getMouseY())
        if square then
            self:updateHoverValidation(square, x, y, z)
            local hoverColor = { r = 1, g = 1, b = 1, a = 0.45 }
            if self.requiredSquareRule or self.tileValidator then
                hoverColor = self.hoverValid
                    and { r = 0.2, g = 1, b = 0.35, a = 0.55 }
                    or { r = 1, g = 0.18, b = 0.12, a = 0.62 }
            end
            addAreaHighlightForPlayer(self.playerNum, x, y, x + 1, y + 1, z,
                hoverColor.r, hoverColor.g, hoverColor.b, hoverColor.a)
        else
            self:updateHoverValidation(nil)
        end
    end
    local tooltipMessage
    if self.dragging then tooltipMessage = self.previewInvalidReason
    elseif self.hoverValid == false then tooltipMessage = self.hoverReason
    elseif (tonumber(self.invalidTileCount) or 0) > 0 then tooltipMessage = self.invalidTileReason end
    if self.invalidFlashUntil and nowMs() < self.invalidFlashUntil and self.hoverSquare then
        local hs = self.hoverSquare
        addAreaHighlightForPlayer(self.playerNum, hs.x, hs.y, hs.x + 1, hs.y + 1, hs.z,
            self.invalidColor.r, self.invalidColor.g, self.invalidColor.b, 0.85)
    end
    if tooltipMessage then self:drawValidationTooltip(tooltipMessage) end
end

function Selector:restoreOwner()
    if self.ownerWindow then
        self.ownerWindow:addToUIManager()
        self.ownerWindow:setVisible(true)
        self.ownerWindow:bringToTop()
    end
end

function Selector:close(confirmed)
    if self.closed then return end
    self.closed = true
    ISWorldObjectContextMenu.disableWorldMenu = self.previousWorldMenuDisabled == true
    self:setVisible(false)
    self:removeFromUIManager()
    Selector.Internal.removeInputCapture()
    Selector.instance = nil
    self.validationTooltipDrawer = nil
    self:restoreOwner()
    if confirmed ~= true and self.onCancel then self.onCancel(self) end
end

function Selector:new(options)
    options = type(options) == "table" and options or {}
    local width, height = 610, 145
    local x = math.floor((getCore():getScreenWidth() - width) / 2)
    local object = ISPanelJoypad:new(x, 52, width, height)
    setmetatable(object, self); self.__index = self
    object.playerNum = math.floor(tonumber(options.playerNum) or 0)
    object.player = options.player or getSpecificPlayer(object.playerNum)
    object.titleText = tostring(options.title or tr("UI_PsychopatzRegion_Title", "SELECT WORLD AREA"))
    object.instructionText = tostring(options.instruction or tr("UI_PsychopatzRegion_Help",
        "Drag on the world; use Add or Erase for irregular shapes."))
    object.selectionKind = options.selectionKind == "point" and "point" or "region"
    object.tool = tostring(options.tool or "replace")
    object.initialRegion = clone(options.initialRegion)
    object.region = clone(options.initialRegion)
    object.guideRegion = options.guideRegion and clone(options.guideRegion) or nil
    object.guideLayers = {}
    for _, layer in ipairs(options.guideLayers or {}) do
        if type(layer) == "table" and layer.region then
            object.guideLayers[#object.guideLayers + 1] = {
                region = clone(layer.region), renderZ = layer.renderZ,
                color = layer.color or { r = 1, g = 0.62, b = 0.12, a = 0.30 },
            }
        end
    end
    object.guideRenderZ = options.guideRenderZ
    object.maxTiles = tonumber(options.maxTiles)
    object.requiredSquareRule = options.requiredSquareRule and tostring(options.requiredSquareRule) or nil
    object.squareRuleContext = options.squareRuleContext
    object.validate, object.tileValidator = options.validate, options.tileValidator
    object.suppressPersistentOverlays = options.suppressPersistentOverlays == true
    object.inputOwner = tostring(options.inputOwner or "PsychopatzCore.GridRegionSelector")
    object.onConfirm, object.onCancel, object.ownerWindow = options.onConfirm, options.onCancel, options.ownerWindow
    object.undo = {}
    object.highlightColor = options.highlightColor or { r = 0.15, g = 0.72, b = 1, a = 0.45 }
    object.previewColor = options.previewColor or { r = 0.35, g = 0.85, b = 1, a = 0.28 }
    object.guideColor = options.guideColor or { r = 0.25, g = 0.9, b = 0.3, a = 0.18 }
    object.invalidColor = options.invalidColor or { r = 1.0, g = 0.12, b = 0.08, a = 0.62 }
    object.invalidFlashUntil = 0
    object.background = false
    object.validationMessage = validationText("EMPTY_REGION")
    return object
end

function Selector.Open(options)
    if Selector.instance then Selector.instance:close(false) end
    local selector = Selector:new(options)
    if not selector.player then return nil, "PLAYER_UNAVAILABLE" end
    selector:initialise(); selector:instantiate(); selector:createChildren()
    selector.previousWorldMenuDisabled = ISWorldObjectContextMenu.disableWorldMenu
    ISWorldObjectContextMenu.disableWorldMenu = true
    if selector.ownerWindow then
        selector.ownerWindow:setVisible(false)
        selector.ownerWindow:removeFromUIManager()
    end
    selector:addToUIManager(); selector:bringToTop(); selector:validateSelection()
    Selector.instance = selector
    Selector.Internal.installInputCapture(selector)
    return selector
end

function Selector.IsWorldInputOwned() return Selector and Selector.instance ~= nil end
function Selector.WorldInputOwner() return Selector.instance and Selector.instance.inputOwner or nil end

return Selector
