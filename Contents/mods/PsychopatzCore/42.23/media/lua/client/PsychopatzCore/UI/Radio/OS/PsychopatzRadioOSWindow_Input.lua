-- Mouse, keyboard and joypad input for the Radio OS window.

PsychopatzCore = PsychopatzCore or {}
local Window = PsychopatzCore.RadioOS.Window
local Text = require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSTranslation"

local function diagnostics()
    return PsychopatzCore.RadioOS.Diagnostics
end

local function numeric(value)
    return tonumber(value) or 0
end

local function setCapture(window, value)
    if window and window.setCapture then window:setCapture(value == true) end
end

local function isCaptured(window)
    if not window or type(window.isCapture) ~= "function" then return nil end
    local ok, value = pcall(window.isCapture, window)
    if not ok then return nil end
    return value == true
end

local function mousePosition(window, fallbackX, fallbackY)
    if getMouseX and getMouseY and window.getAbsoluteX
        and window.getAbsoluteY
    then
        return getMouseX() - window:getAbsoluteX(),
            getMouseY() - window:getAbsoluteY()
    end
    return fallbackX, fallbackY
end

function Window:isResizeHandle(x, y)
    local width = numeric(self.getWidth and self:getWidth() or self.width)
    local height = numeric(self.getHeight and self:getHeight() or self.height)
    local size = tonumber(self.resizeHandleSize) or 16
    return x >= width - size and y >= height - size
end

function Window:isNearAnyControl(x, y, margin)
    local pad = tonumber(margin) or 14
    for _, control in ipairs(self.skin and self.skin.interactiveComponents or {}) do
        local rect = self.controlRect and self:controlRect(control.id) or nil
        if rect then
            if x >= rect.x - pad and x <= rect.x + rect.w + pad
                and y >= rect.y - pad and y <= rect.y + rect.h + pad
            then
                return true
            end
        end
    end
    return false
end

function Window:isDragRegion(x, y)
    local width = numeric(self.getWidth and self:getWidth() or self.width)
    local height = numeric(self.getHeight and self:getHeight() or self.height)
    if x < 0 or y < 0 or x > width or y > height then return false end
    if self:isInside(self:screenRect(), x, y) then return false end
    if self:hitControl(x, y) then return false end
    -- Protective 14px buffer around knobs/buttons so a slight miss never drags the radio.
    if self:isNearAnyControl(x, y, 14) then return false end
    return true
end

function Window:finishPointer()
    local wasDragging = self._dragging
    local wasResizing = self._resizing
    local wasMoving = wasDragging or wasResizing
    self._pointerDown = false
    self._dragging = false
    self._resizing = false
    setCapture(self, false)
    if wasDragging and self.presentationMode == "immersive"
        and not self._layoutEditing and self.finishPresentationDrag
    then
        self:finishPresentationDrag()
    elseif wasMoving then
        self:saveGeometry(true)
    end
    local knobDrag = self._knobDrag
    self._knobDrag = nil
    local control = self._pointerControl
    self._pointerControl = nil
    if knobDrag then
        if not knobDrag.moved and not self._pointerCancelled and self.turnRotaryControl then
            local rect = self.controlRect and self:controlRect(knobDrag.control) or nil
            local step = 1
            if rect and knobDrag.startX < (rect.x + rect.w * 0.5) then
                step = -1
            end
            self:turnRotaryControl(knobDrag.control, step)
        end
        self._pressedControl = nil
        self._pttHeld = false
    elseif control and not wasMoving and not self._pointerCancelled then
        self:releaseControl(control)
    else
        self._pressedControl = nil
        self._pttHeld = false
    end
    self._pointerCancelled = false
end

function Window:recoverStalePointer(reason)
    if not self._dragging and not self._resizing
        and not self._pointerControl and not self._knobDrag
    then
        self._pointerDown = false
        return false
    end
    local activeDiagnostics = diagnostics()
    if activeDiagnostics and activeDiagnostics.RecordPointer then
        activeDiagnostics.RecordPointer(self, "recovered", {
            reason = reason or "stale_pointer",
        })
    end
    self._pointerCancelled = true
    self:finishPointer()
    return true
end

function Window:onMouseWheel(del)
    if self._closed then return false end
    local x, y = mousePosition(self, 0, 0)
    local control = self:hitControl(x, y)
    if control and self.componentByID then
        local comp = self:componentByID(control)
        if comp and (comp.kind == "rotary" or comp.kind == "knob") then
            local dir = (tonumber(del) or 0) > 0 and -1 or 1
            local mult = (isShiftKeyDown and isShiftKeyDown() and control == "tune") and 5 or 1
            self:turnRotaryControl(control, dir * mult)
            return true
        end
    end
    return false
end

function Window:onMouseMove(dx, dy)
    if self._knobDrag then
        if self._pointerDown ~= true then
            self:recoverStalePointer("knob_drag_without_pointer_down")
            return true
        end
        -- True bidirectional knob drag: RIGHT or UP turns clockwise (+1),
        -- LEFT or DOWN turns counter-clockwise (-1).
        local rawDx = numeric(dx)
        local rawDy = numeric(dy)
        local delta = math.abs(rawDx) >= math.abs(rawDy) and rawDx or -rawDy
        self._knobDrag.accum = self._knobDrag.accum + delta
        local pixelsPerStep = 8
        local steps = 0
        while self._knobDrag.accum >= pixelsPerStep do
            self._knobDrag.accum = self._knobDrag.accum - pixelsPerStep
            steps = steps + 1
        end
        while self._knobDrag.accum <= -pixelsPerStep do
            self._knobDrag.accum = self._knobDrag.accum + pixelsPerStep
            steps = steps - 1
        end
        if steps ~= 0 and self.turnRotaryControl then
            self._knobDrag.moved = true
            self:turnRotaryControl(self._knobDrag.control, steps)
        end
        return true
    end
    if self._dragging then
        -- A stale drag must never turn ordinary hover motion into window
        -- motion.  This also protects against an engine callback being
        -- skipped while the panel is outside a max-draw boundary.
        if self._pointerDown ~= true then
            self:recoverStalePointer("drag_without_pointer_down")
            return true
        end
        local captured = isCaptured(self)
        if captured == false then
            self:recoverStalePointer("capture_lost")
            return true
        end
        local deltaX = numeric(dx)
        local deltaY = numeric(dy)
        if self.presentationMode == "immersive"
            and not self._layoutEditing and self.trackPresentationDrag
        then
            self:trackPresentationDrag(deltaX, deltaY)
        else
            self:moveBy(deltaX, deltaY)
        end
        return true
    end
    if self._resizing then
        if self._pointerDown ~= true then
            self:recoverStalePointer("resize_without_pointer_down")
            return true
        end
        self:resizeBy(numeric(dx), numeric(dy))
        return true
    end
    local x, y = mousePosition(self, dx, dy)
    self._hoverControl = self:hitControl(x, y)
    self._hoverScreenAction = self.hitScreenAction
        and self:hitScreenAction(x, y) or nil
    self._hoverResize = self._layoutEditing and self:isResizeHandle(x, y)
    return true
end

function Window:onMouseMoveOutside(dx, dy)
    if self._knobDrag then
        if self._pointerDown ~= true then
            self:recoverStalePointer("outside_knob_drag_without_pointer_down")
            return true
        end
        return self:onMouseMove(dx, dy)
    end
    if self._dragging then
        if self._pointerDown ~= true then
            self:recoverStalePointer("outside_drag_without_pointer_down")
            return true
        end
        return self:onMouseMove(dx, dy)
    end
    if self._resizing then
        if self._pointerDown ~= true then
            self:recoverStalePointer("outside_resize_without_pointer_down")
            return true
        end
        self:resizeBy(numeric(dx), numeric(dy))
        return true
    end
    self._hoverControl = nil
    self._hoverScreenAction = nil
    self._hoverResize = false
    return true
end

function Window:onMouseDown(x, y)
    local activeDiagnostics = diagnostics()
    if self._pointerDown == true or self._dragging or self._resizing
        or self._pointerControl
    then
        if activeDiagnostics and activeDiagnostics.RecordPointer then
            activeDiagnostics.RecordPointer(self, "ignored", {
                reason = "duplicate_down",
                localX = x, localY = y,
            })
        end
        return true
    end
    if self._closed then
        if activeDiagnostics and activeDiagnostics.RecordPointer then
            activeDiagnostics.RecordPointer(self, "ignored", {
                reason = "closed", localX = x, localY = y,
            })
        end
        return true
    end
    if self.presentationState == "opening"
        or self.presentationState == "showing"
        or self.presentationState == "hiding"
    then
        if activeDiagnostics and activeDiagnostics.RecordPointer then
            activeDiagnostics.RecordPointer(self, "ignored", {
                reason = "animation", state = self.presentationState,
                localX = x, localY = y,
            })
        end
        return true
    end
    local control = self:hitControl(x, y)
    if control then
        if activeDiagnostics and activeDiagnostics.RecordPointer then
            activeDiagnostics.RecordPointer(self, "down", {
                branch = "control", control = control,
                localX = x, localY = y,
            })
        end
        self._pointerControl = control
        self._pointerDown = true
        self._pointerCancelled = false
        local comp = self.componentByID and self:componentByID(control) or nil
        if comp and (comp.kind == "rotary" or comp.kind == "knob") then
            self._knobDrag = {
                control = control,
                accum = 0,
                moved = false,
                startX = x,
                startY = y,
            }
            self._pressedControl = control
            setCapture(self, true)
            return true
        end
        return self:pressControl(control)
    end

    local action = self.hitScreenAction and self:hitScreenAction(x, y)
    if action and self.activateScreenAction then
        if activeDiagnostics and activeDiagnostics.RecordPointer then
            activeDiagnostics.RecordPointer(self, "down", {
                branch = "screen_action", action = action,
                localX = x, localY = y,
            })
        end
        -- Screen rows are intentional commands.  Consume the event in the
        -- window so a click can never fall through to the game world.
        self:activateScreenAction(action)
        return true
    end

    if self._layoutEditing and self:isResizeHandle(x, y) then
        if activeDiagnostics and activeDiagnostics.RecordPointer then
            activeDiagnostics.RecordPointer(self, "down", {
                branch = "resize", localX = x, localY = y,
            })
        end
        self._resizing = true
        self._pointerDown = true
        self._hoverResize = true
        setCapture(self, true)
        if self.bringToTop then self:bringToTop() end
        return true
    end

    if self:isDragRegion(x, y) then
        if self.presentationMode == "immersive"
            and self.presentationState == "docked"
            and self.applyDockPosition
        then
            -- Repair a legacy/full-body saved y before starting a gesture.
            -- The immersive surface always begins from its dock anchor.
            self:applyDockPosition()
        end
        self._pointerDown = true
        self._dragging = true
        self._dragDistanceY = 0
        self._dragOverscrollY = 0
        if self.beginPresentationDrag
            and self.presentationMode == "immersive"
            and not self._layoutEditing
        then
            self:beginPresentationDrag(x, y)
        end
        setCapture(self, true)
        if self.bringToTop then self:bringToTop() end
    elseif activeDiagnostics and activeDiagnostics.RecordPointer then
        activeDiagnostics.RecordPointer(self, "ignored", {
            reason = "no_drag_region", localX = x, localY = y,
        })
    end
    return true
end

function Window:onMouseUp()
    self:finishPointer()
    return true
end

function Window:onMouseUpOutside()
    self._pointerCancelled = true
    self:finishPointer()
    return true
end

function Window:onRightMouseUp(x, y)
    if self._closed then return false end
    local control = self:hitControl(x, y)
    if not control then return false end
    local comp = self.componentByID and self:componentByID(control) or nil
    local action = string.lower(tostring(comp and (comp.action or comp.id) or control))
    if control == "tune" or action == "channel" or action == "tune" or action == "freq" then
        if ISContextMenu and type(ISContextMenu.get) == "function" then
            local playerNum = tonumber(self.playerNum)
                or (self.context and tonumber(self.context.playerNum)) or 0
            local mx = getMouseX and getMouseX() or (self:getAbsoluteX() + numeric(x))
            local my = getMouseY and getMouseY() or (self:getAbsoluteY() + numeric(y))
            local menu = ISContextMenu.get(playerNum, mx, my)
            if menu and type(menu.addOption) == "function" then
                if self._scanState then
                    menu:addOption(
                        Text.Get("UI_PsychopatzCore_Radio_CancelScan", "Cancel Auto Scan"),
                        self,
                        function(win)
                            win:cancelAutoScan("SCAN CANCELLED")
                        end
                    )
                else
                    local opt = menu:addOption(
                        Text.Get("UI_PsychopatzCore_Radio_AutoScan", "Auto Scan"),
                        self,
                        function(win)
                            win:startAutoScan()
                        end
                    )
                    if opt and not (self.context and self.context.powered) then
                        opt.notAvailable = true
                    end
                end
                local sigDebug = PsychopatzCore.RadioOS
                    and PsychopatzCore.RadioOS.SignalDebug
                local player = self.context and self.context.player
                if sigDebug and type(sigDebug.CanOpen) == "function"
                    and sigDebug.CanOpen(player) and type(sigDebug.Open) == "function"
                then
                    menu:addOption(
                        Text.Get("UI_PsychopatzCore_Radio_SignalDebug", "Signal Debug"),
                        self,
                        function(win)
                            sigDebug.Open(win)
                        end
                    )
                end
                return true
            end
        end
        -- Offline harness / fallback without ISContextMenu: toggle auto scan directly
        if self._scanState then
            self:cancelAutoScan("SCAN CANCELLED")
        else
            self:startAutoScan()
        end
        return true
    end
    return false
end

function Window:onKeyPress(key)
    if Keyboard then
        if key == Keyboard.KEY_ESCAPE or key == Keyboard.KEY_BACK then
            self:back()
            return true
elseif key == Keyboard.KEY_LEFT then
            self:triggerControl("left")
            return true
        elseif key == Keyboard.KEY_RIGHT then
            self:triggerControl("right")
            return true
        elseif key == Keyboard.KEY_UP then
            self:triggerControl("up")
            return true
        elseif key == Keyboard.KEY_DOWN then
            self:triggerControl("down")
            return true
        elseif key == Keyboard.KEY_RETURN or key == Keyboard.KEY_SPACE then
            self:triggerControl("ok")
            return true
        end
    end
    return false
end

function Window:onJoypadDown(button)
    if Joypad and button == Joypad.AButton then
        return self:triggerControl("ok")
    elseif Joypad and button == Joypad.BButton then
        self:back()
        return true
    elseif Joypad and button == Joypad.LBumper then
        return self:triggerControl("left")
    elseif Joypad and button == Joypad.RBumper then
        return self:triggerControl("right")
    end
    return false
end

return Window
