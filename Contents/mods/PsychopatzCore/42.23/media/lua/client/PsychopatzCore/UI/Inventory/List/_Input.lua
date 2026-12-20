require "ISUI/ISScrollingListBox"
ISPsychopatzInventoryList = ISPsychopatzInventoryList or ISScrollingListBox:derive("ISPsychopatzInventoryList")

function ISPsychopatzInventoryList:resolveMouse(x, y)
    if type(self.getMouseX) == "function"
        and type(self.getMouseY) == "function"
    then
        local mouseX = tonumber(self:getMouseX())
        local mouseY = tonumber(self:getMouseY())
        if mouseX and mouseY then
            return mouseX, mouseY
        end
    end
    return tonumber(x) or 0, tonumber(y) or 0
end

function ISPsychopatzInventoryList:hoveredRowIndex()
    if not self.isMouseOver or not self:isMouseOver() then return -1 end
    if self.isMouseOverScrollBar and self:isMouseOverScrollBar() then
        return -1
    end
    local inputX, inputY = self:resolveMouse(
        self.getMouseX and self:getMouseX() or 0,
        self.getMouseY and self:getMouseY() or 0
    )
    return self:rowAt(inputX, inputY)
end

function ISPsychopatzInventoryList:onMouseMove(dx, dy)
    if ISScrollingListBox.onMouseMove then
        ISScrollingListBox.onMouseMove(self, dx, dy)
    end
    if self.ownerWindow and self.ownerWindow.onInventoryHover then
        self.ownerWindow:onInventoryHover(self)
    end
end

function ISPsychopatzInventoryList:onMouseMoveOutside(x, y)
    if ISScrollingListBox.onMouseMoveOutside then
        ISScrollingListBox.onMouseMoveOutside(self, x, y)
    end
    if self.ownerWindow and self.ownerWindow.onInventoryHoverOutside then
        self.ownerWindow:onInventoryHoverOutside(self)
    end
end

function ISPsychopatzInventoryList:onMouseDown(x, y)
    local inputX, inputY = self:resolveMouse(x, y)
    if ISScrollingListBox.onMouseDown then
        ISScrollingListBox.onMouseDown(self, inputX, inputY)
    end
    local row = self:selectedRow()
    if row and self.ownerWindow then
        if row.groupHeader
            and self.ownerWindow.toggleInventoryGroup
        then
            self.ownerWindow:toggleInventoryGroup(self.role, row.groupKey)
        elseif type(self.catalogColumns) == "table"
            and type(row.catalogCells) == "table" and row.catalogHeader ~= true
            and (self.onCatalogCell or self.onCatalogControl)
        then
            local index
            for index = #self.catalogColumns, 1, -1 do
                local column = self.catalogColumns[index]
                local left, right
                if self.catalogColumnBounds then
                    left, right = self:catalogColumnBounds(index)
                else
                    local contentWidth = self.catalogContentWidth
                        and self:catalogContentWidth() or self.width
                    left = math.floor(contentWidth
                        * (tonumber(column.x) or 0))
                    local nextColumn = self.catalogColumns[index + 1]
                    right = nextColumn and math.floor(contentWidth
                        * (tonumber(nextColumn.x) or 1)) or contentWidth
                end
                if inputX >= left and inputX < right then
                    local cellControls = row.catalogControls
                        and row.catalogControls[column.key]
                    if self.onCatalogCell and type(cellControls) ~= "table" then
                        self.onCatalogCell(self.ownerWindow, row, column.key,
                            inputX - left, math.max(1, right - left))
                    end
                    -- Catalog columns own their hit area. A blank gap beside
                    -- a child button must not fall through to row transfer or
                    -- any feature's legacy whole-cell action.
                    return true
                end
            end
        elseif self.ownerWindow.onInventoryRowClick then
            self.ownerWindow:onInventoryRowClick(self.role, row)
        elseif self.selectOnly ~= true and row.restricted ~= true
            and self.ownerWindow.beginInventoryDrag
        then
            self.ownerWindow:beginInventoryDrag(self.role, row)
        end
    end
    return true
end

function ISPsychopatzInventoryList:onMouseUp(x, y)
    local dispatchSerial = tonumber(self.catalogControlDispatchSerial) or 0
    if ISScrollingListBox.onMouseUp then
        ISScrollingListBox.onMouseUp(self, x, y)
    end
    -- Native child buttons normally dispatch before this list callback.  If
    -- the event was delivered only to the list during a UI-tree rebuild,
    -- resolve the visible control here so trade quantity buttons cannot be
    -- rendered but inert.  A serial changed by the native path suppresses
    -- this fallback and prevents double increments.
    if dispatchSerial == (tonumber(self.catalogControlDispatchSerial) or 0)
        and self.catalogControlAt
        and self.dispatchCatalogControlDefinition
    then
        local inputX, inputY = self:resolveMouse(x, y)
        local row, columnKey, control = self:catalogControlAt(inputX, inputY)
        -- UIElement normally supplies coordinates local to this list.  Keep
        -- the live-cursor path above for resized/scrolling parents, but try
        -- the event-local pair too when a parent delivered a stale cursor
        -- projection.  This is especially important for the player pane,
        -- whose list can have a different scroll state from the trader pane.
        if not row and tonumber(x) and tonumber(y)
            and (inputX ~= tonumber(x) or inputY ~= tonumber(y))
        then
            row, columnKey, control = self:catalogControlAt(
                tonumber(x), tonumber(y)
            )
        end
        if row and columnKey and control then
            self:dispatchCatalogControlDefinition(row, columnKey, control)
        end
    end
    if self.ownerWindow and self.ownerWindow.completeInventoryDrop then
        self.ownerWindow:completeInventoryDrop(self.role)
    end
    return true
end

function ISPsychopatzInventoryList:onMouseUpOutside(x, y)
    if ISScrollingListBox.onMouseUpOutside then
        ISScrollingListBox.onMouseUpOutside(self, x, y)
    end
    if self.ownerWindow and self.ownerWindow.completeInventoryDropAtMouse then
        self.ownerWindow:completeInventoryDropAtMouse()
    end
    return true
end

function ISPsychopatzInventoryList:onRightMouseUp(x, y)
    local inputX, inputY = self:resolveMouse(x, y)
    if ISScrollingListBox.onMouseDown then
        ISScrollingListBox.onMouseDown(self, inputX, inputY)
    end
    local row = self:selectedRow()
    if row and self.ownerWindow and self.ownerWindow.showItemContext then
        self.ownerWindow:showItemContext(self.role, row)
        return true
    end
    return false
end

return ISPsychopatzInventoryList
