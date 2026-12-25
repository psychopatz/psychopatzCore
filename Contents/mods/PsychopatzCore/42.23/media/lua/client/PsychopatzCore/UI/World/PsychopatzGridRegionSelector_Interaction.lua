-- Tile validation, undo/control handling, and world input capture for GridRegionSelector.

local GridRegion = require "PsychopatzCore/World/PC_GridRegion"
local Editor = require "PsychopatzCore/World/PC_GridRegionEditor"
local SquareRules = require "PsychopatzCore/World/PsychopatzSquareRules"
local MapHost = require "PsychopatzCore/UI/Map/PsychopatzMapHost"
local UI = PsychopatzCore.UI
local Selector = UI.GridRegionSelector
local I = Selector.Internal
local tr, clone, validationText, invalidPlacementText, nowMs =
    I.tr, I.clone, I.validationText, I.invalidPlacementText, I.nowMs

local INPUT_CAPTURE_ID = "PsychopatzCore.GridRegionSelector"

local function mapAbsolute(map, axis, fallback)
    if map and type(map[axis]) == "function" then
        return tonumber(map[axis](map)) or fallback
    end
    return fallback
end

function Selector:pickSquare(screenX, screenY)
    local z = math.floor(self.player:getZ())
    local x = math.floor(screenToIsoX(self.playerNum, screenX, screenY, z))
    local y = math.floor(screenToIsoY(self.playerNum, screenX, screenY, z))
    return getCell():getGridSquare(x, y, z), x, y, z
end

function Selector:validateTileAt(square, x, y, z)
    if self.requiredSquareRule and square then
        local valid = SquareRules.MatchSquare(square, self.requiredSquareRule, self.squareRuleContext)
        if not valid then return false, "INVALID_TILE" end
    end
    if type(self.tileValidator) == "function" then
        local ok, valid, reason, details = pcall(self.tileValidator, x, y, z, square, self)
        if not ok then return false, "INVALID_TILE" end
        if valid == false then return false, reason or "INVALID_TILE", details end
    end
    return true, nil
end

function Selector:collectInvalidTiles(region)
    local invalid = GridRegion.new()
    local invalidCount, firstReason = 0, nil
    local cell = type(getCell) == "function" and getCell() or nil
    for z, level in pairs(region and region.levels or {}) do
        for y, spans in pairs(level.rows or {}) do
            local invalidSpans, runStart, runEnd = {}, nil, nil
            local function closeRun()
                if runStart ~= nil then
                    invalidSpans[#invalidSpans + 1] = runStart
                    invalidSpans[#invalidSpans + 1] = runEnd
                    runStart, runEnd = nil, nil
                end
            end
            for index = 1, #spans, 2 do
                local first, last = spans[index], spans[index + 1]
                for x = first, last do
                    local square = cell and cell.getGridSquare and cell:getGridSquare(x, y, z) or nil
                    local valid, reason = self:validateTileAt(square, x, y, z)
                    if not valid then
                        invalidCount = invalidCount + 1
                        firstReason = firstReason or reason
                        if runStart == nil then
                            runStart, runEnd = x, x
                        elseif x == runEnd + 1 then
                            runEnd = x
                        else
                            closeRun()
                            runStart, runEnd = x, x
                        end
                    else
                        closeRun()
                    end
                end
            end
            closeRun()
            if #invalidSpans > 0 then
                invalid.levels[z] = invalid.levels[z] or { rows = {} }
                invalid.levels[z].rows[y] = invalidSpans
            end
        end
    end
    return invalid, invalidCount, firstReason
end

function Selector:refreshTileValidation(region, target)
    if type(self.tileValidator) ~= "function" and not self.requiredSquareRule then
        if target == "preview" then
            self.previewInvalidRegion, self.previewInvalidCount, self.previewInvalidReason = nil, 0, nil
        else
            self.invalidRegion, self.invalidTileCount, self.invalidTileReason = nil, 0, nil
        end
        return
    end
    local invalid, count, reason = self:collectInvalidTiles(region)
    if target == "preview" then
        self.previewInvalidRegion, self.previewInvalidCount, self.previewInvalidReason = invalid, count, reason
    else
        self.invalidRegion, self.invalidTileCount, self.invalidTileReason = invalid, count, reason
    end
end

function Selector:updateHoverValidation(square, x, y, z)
    if not square then
        self.hoverSquare, self.hoverValid, self.hoverReason = nil, nil, nil
        return
    end
    self.hoverSquare = { x = x, y = y, z = z }
    self.hoverValid, self.hoverReason = self:validateTileAt(square, x, y, z)
end

function Selector:pushUndo()
    self.undo[#self.undo + 1] = clone(self.region)
    if #self.undo > 20 then table.remove(self.undo, 1) end
end

function Selector:validateSelection()
    local stats = Editor.stats(self.region)
    local ok, reason = stats.tileCount > 0, "EMPTY_REGION"
    if ok and self.maxTiles and stats.tileCount > self.maxTiles then
        ok, reason = false, "REGION_CAPACITY_EXCEEDED"
    end
    if ok and self.requiredSquareRule then
        local valid, ruleReason, details = SquareRules.ValidateRegion(
            stats.region, self.requiredSquareRule, self.squareRuleContext)
        ok, reason = valid == true, ruleReason
        if type(details) == "table" then
            stats.ruleChecked = details.checked
            stats.invalidX, stats.invalidY, stats.invalidZ = details.x, details.y, details.z
        end
    end
    if ok and self.validate then
        local valid, validationReason, extra = self.validate(stats.region, stats, self)
        ok, reason = valid == true, validationReason
        if type(extra) == "table" then
            for key, value in pairs(extra) do stats[key] = value end
        end
    end
    self:refreshTileValidation(self.region)
    if ok and (tonumber(self.invalidTileCount) or 0) > 0 then
        ok, reason = false, self.invalidTileReason or "INVALID_TILE"
    end
    self.selectionStats = stats
    self.validationMessage = ok and "" or validationText(reason or "INVALID_REGION")
    return ok, stats
end

function Selector:applyPatch(patch)
    self:pushUndo()
    self.region = Editor.apply(self.region, patch,
        self.selectionKind == "point" and "replace" or self.tool)
    local valid = self:validateSelection()
    local stamp = nowMs()
    if not valid and stamp > 0 then self.invalidFlashUntil = stamp + 450 end
end

function Selector:onControl(button)
    local action = button and button.internal
    if action == "replace" or action == "add" or action == "erase" then
        self.tool = action
        for id, control in pairs(self.toolButtons) do
            UI.SetButtonVariant(control, id == action and "selected" or "quiet")
        end
        return
    end
    if action == "undo" then
        local previous = table.remove(self.undo)
        if previous then self.region = previous; self:validateSelection() end
        return
    end
    if action == "reset" then
        self:pushUndo()
        self.region = clone(self.initialRegion)
        self:validateSelection()
        return
    end
    if action == "cancel" then self:close(false); return end
    if action == "confirm" then
        local ok, stats = self:validateSelection()
        if not ok then return end
        local region, callback = clone(self.region), self.onConfirm
        self:close(true)
        if callback then callback(region, stats, self) end
    end
end

function Selector:beginWorldSelection(screenX, screenY)
    local square, worldX, worldY, z = self:pickSquare(screenX, screenY)
    if not square then return end
    self.dragging = true
    self.dragX, self.dragY, self.dragZ = worldX, worldY, z
    self.preview = Editor.point(worldX, worldY, z)
    self:refreshTileValidation(self.preview, "preview")
    return true
end

function Selector:updateWorldSelection(screenX, screenY)
    if not self.dragging then return end
    local square, x, y, z = self:pickSquare(screenX, screenY)
    if square then
        self.preview = Editor.rectangle(self.dragX, self.dragY, x, y, z)
        self:refreshTileValidation(self.preview, "preview")
    end
    return true
end

function Selector:finishWorldSelection()
    if not self.dragging then return end
    self.dragging = false
    if self.preview then self:applyPatch(self.preview) end
    self.preview, self.previewInvalidRegion, self.previewInvalidCount, self.previewInvalidReason = nil, nil, 0, nil
    return true
end

function Selector:onMouseDownOutside(x, y)
    return self:beginWorldSelection(x + self:getAbsoluteX(), y + self:getAbsoluteY())
end

function Selector:onMouseMoveOutside() return self:updateWorldSelection(getMouseX(), getMouseY()) end
function Selector:onMouseUpOutside() return self:finishWorldSelection() end

function Selector:onWorldMouseDown(map, x, y)
    return self:beginWorldSelection(mapAbsolute(map, "getAbsoluteX", 0) + x, mapAbsolute(map, "getAbsoluteY", 0) + y)
end

function Selector:onWorldMouseMove() return self:updateWorldSelection(getMouseX(), getMouseY()) end
function Selector:onWorldMouseUp() return self:finishWorldSelection() end

function I.installInputCapture(selector)
    local input = MapHost and MapHost.Input
    if not input or type(input.Register) ~= "function" then return false end
    input.Register(INPUT_CAPTURE_ID, {
        order = 1000, owner = selector.inputOwner,
        onMouseDown = function(map, x, y) return selector:onWorldMouseDown(map, x, y) end,
        onMouseMove = function(map, x, y) return selector:onWorldMouseMove(map, x, y) end,
        onMouseMoveOutside = function(map, x, y) return selector:onWorldMouseMove(map, x, y) end,
        onMouseUp = function(map, x, y) return selector:onWorldMouseUp(map, x, y) end,
        onMouseUpOutside = function(map, x, y) return selector:onWorldMouseUp(map, x, y) end,
        onRightMouseDown = function() return true end,
        onRightMouseUp = function() return true end,
    })
    return true
end

function I.removeInputCapture()
    local input = MapHost and MapHost.Input
    if not input or type(input.Unregister) ~= "function" then return false end
    return input.Unregister(INPUT_CAPTURE_ID)
end

function Selector:tooltipDrawer()
    if not ISUIElement or not ISUIElement.new then return nil end
    local left = getPlayerScreenLeft and getPlayerScreenLeft(self.playerNum) or 0
    local top = getPlayerScreenTop and getPlayerScreenTop(self.playerNum) or 0
    local width = getPlayerScreenWidth and getPlayerScreenWidth(self.playerNum) or getCore():getScreenWidth()
    local height = getPlayerScreenHeight and getPlayerScreenHeight(self.playerNum) or getCore():getScreenHeight()
    local drawer = self.validationTooltipDrawer
    if not drawer then
        drawer = ISUIElement:new(left, top, width, height)
        if drawer.initialise then drawer:initialise() end
        if drawer.setCapture then drawer:setCapture(false) end
        self.validationTooltipDrawer = drawer
    else
        drawer:setX(left); drawer:setY(top)
        drawer:setWidth(width); drawer:setHeight(height)
    end
    return drawer
end

function Selector:drawValidationTooltip(message)
    if not message or message == "" or type(getMouseX) ~= "function" or type(getMouseY) ~= "function" then return end
    local drawer = self:tooltipDrawer()
    if not drawer or not drawer.drawText then return end
    local x = getMouseX() - (tonumber(drawer.x) or 0) + 16
    local y = getMouseY() - (tonumber(drawer.y) or 0) + 18
    local text = invalidPlacementText(message)
    local width, height = math.max(190, #text * 7 + 24), 30
    if x + width > drawer.width then x = drawer.width - width - 4 end
    if y + height > drawer.height then y = drawer.height - height - 4 end
    x, y = math.max(4, x), math.max(4, y)
    if drawer.drawRect then drawer:drawRect(x, y, width, height, 0.92, 0.10, 0.015, 0.015) end
    if drawer.drawRectBorder then drawer:drawRectBorder(x, y, width, height, 1.0, 1.0, 0.22, 0.16) end
    drawer:drawText(text, x + 10, y + 7, 1, 0.92, 0.92, 1, UIFont and UIFont.Small)
end
