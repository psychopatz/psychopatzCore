-- LCD screen widgets, power transition animation, and debug overlays for Radio OS.

PsychopatzCore = PsychopatzCore or {}
local OS = PsychopatzCore.RadioOS
local Text = require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSTranslation"
local Window = OS.Window
local R = Window.RenderInternal
local text = R.text
local snap = R.snap
local scaledRect = R.scaledRect

function Window:drawTextClipped(value, x, y, width, color, maxChars, maxLines)
    local font = self:screenFont()
    color = color or { r = 0.75, g = 1, b = 0.75, a = 1 }
    local lines = self:wrapText(value, width, maxLines or 1)
    local lineHeight = self:screenMetrics().lineHeight
    for index, line in ipairs(lines) do
        self:drawText(line, x, y + (index - 1) * lineHeight,
            color.r, color.g, color.b, color.a, font)
    end
    return #lines
end

function Window:screenColors()
    local theme = self.skin and self.skin.theme or "green"
    if theme == "amber" then
        return { r = 1, g = 0.78, b = 0.32, a = 1 }
    end
    return { r = 0.65, g = 1, b = 0.65, a = 1 }
end

function Window:drawBatteryMeter(rightX, topY, maxH, color)
    if not self.drawRect then return 0 end
    local info = self.readRadioTelemetry and self:readRadioTelemetry() or {}
    local power = math.max(0, math.min(1, tonumber(info.power) or 1))
    local bodyW = 14
    local capW = 2
    local h = math.max(6, math.min(maxH, 8))
    local by = topY + math.max(0, math.floor((maxH - h) / 2))
    local bx = rightX - bodyW - capW
    if self.drawRectBorder then
        self:drawRectBorder(bx, by, bodyW, h, 0.78, color.r, color.g, color.b)
    end
    self:drawRect(bx + bodyW, by + 2, capW, math.max(2, h - 4), 0.78,
        color.r, color.g, color.b)
    local fillW = math.floor((bodyW - 4) * power + 0.5)
    if fillW > 0 then
        self:drawRect(bx + 2, by + 2, fillW, math.max(1, h - 4), 0.92,
            color.r, color.g, color.b)
    end
    return bodyW + capW + 5
end

function Window:drawSignalBars(rightX, topY, maxH, color)
    if not self.drawRect then return 0 end
    local context = self.context or {}
    local bars = 4
    local barW = 2
    local barGap = 2
    local totalW = bars * barW + (bars - 1) * barGap
    local startX = rightX - totalW
    local lit = 0
    if context.powered then
        if self._scanState then
            local scan = self._scanState
            if scan.phase == "homing" then
                local rem = tonumber(scan.homingSteps) or 0
                lit = math.max(1, math.min(4, 4 - rem))
            else
                local rem = tonumber(scan.burstRemaining) or 0
                lit = (rem % 2) == 0 and 1 or 0
            end
        else
            local sig = self.cachedChannelSignal and self:cachedChannelSignal() or nil
            if sig and sig.persistence ~= "none" then
                lit = math.max(0, math.min(4, tonumber(sig.bars) or 0))
            elseif sig and sig.persistence == "none" then
                local info = self.readRadioTelemetry and self:readRadioTelemetry() or nil
                local Signals = OS and OS.Signals
                if info and Signals and type(Signals.FindNearbyCarrier) == "function"
                    and Signals.FindNearbyCarrier(self.context, info.freq, 400) ~= nil
                then
                    lit = 1
                else
                    lit = 0
                end
            elseif context.active and context.audible then
                lit = 4
            elseif context.active then
                lit = 3
            else
                lit = 1
            end
        end
    end
    for index = 1, bars do
        local h = math.max(2, math.floor(maxH * (0.30 + 0.70 * (index / bars))))
        local bx = startX + (index - 1) * (barW + barGap)
        local by = topY + maxH - h
        local alpha = index <= lit and 0.92 or 0.22
        self:drawRect(bx, by, barW, h, alpha, color.r, color.g, color.b)
    end
    return totalW + 4
end

function Window:drawListRow(row, label, icon, selected, metrics)
    if not row then return end
    metrics = metrics or self:screenMetrics()
    local color = self:screenColors()
    local rowColor = selected and color
        or { r = color.r * 0.68, g = color.g * 0.68, b = color.b * 0.68, a = 1 }
    if selected then
        if self.drawRect then
            self:drawRect(row.x, row.y, row.w, row.h, 0.24,
                color.r * 0.45, color.g * 0.55, color.b * 0.45)
            self:drawRect(row.x, row.y, 3, row.h, 0.95, color.r, color.g, color.b)
        end
        if self.drawRectBorder then
            self:drawRectBorder(row.x, row.y, row.w, row.h, 0.55, color.r, color.g, color.b)
        end
    elseif self.drawRect then
        self:drawRect(row.x, row.y, row.w, row.h, 0.10, 0.02, 0.06, 0.03)
    end
    local contentX = row.x + 6
    if icon then
        local iconSize = math.max(10, math.min(row.h - 4, 16))
        local iconY = row.y + math.floor((row.h - iconSize) / 2)
        self:drawSprite(icon, contentX, iconY, iconSize, iconSize, selected and 0.98 or 0.72)
        contentX = contentX + iconSize + 5
    end
    local chevronW = selected and 10 or 0
    local textY = row.y + math.floor((row.h - metrics.fontHeight) / 2)
    local textW = math.max(1, (row.x + row.w - 4 - chevronW) - contentX)
    self:drawTextClipped(label, contentX, textY, textW, rowColor)
    if selected then
        local chevronX = row.x + row.w - 9
        self:drawText(">", chevronX, textY, color.r, color.g, color.b, 0.9, self:screenFont())
    end
end

function Window:drawScreenHeader(title, subtitle, options)
    options = options or {}
    local metrics = self:screenMetrics()
    local color = self:screenColors()
    local header = self:headerLayout(subtitle, options)
    local y = metrics.y
    local iconH = math.max(6, metrics.fontHeight - 1)
    local rightEdge = metrics.x + metrics.width
    local batW = self:drawBatteryMeter(rightEdge, y + 1, iconH, color)
    local signalW = self:drawSignalBars(rightEdge - batW, y + 1, iconH, color)
    self:drawTextClipped(string.upper(text(title, "RADIO")), metrics.x,
        y, math.max(1, metrics.width - batW - signalW), color)
    if self.drawRect then
        self:drawRect(metrics.x, header.headerBottomY, metrics.width, 1,
            0.35, color.r, color.g, color.b)
    end
    if header.lines > 1 and subtitle then
        local muted = { r = color.r * 0.75, g = color.g * 0.75, b = color.b * 0.75, a = 1 }
        self:drawTextClipped(subtitle, metrics.x,
            y + metrics.fontHeight + 5, metrics.width, muted, nil, 1)
    end
    self._headerLayout = header
    return self._headerLayout
end

function Window:drawStatusWidget()
    local metrics = self:screenMetrics()
    if metrics.footerHeight <= 0 then return end
    local toast = self.activeToast and self:activeToast() or nil
    if self.page == "home" and not toast then return end
    local color = self:screenColors()
    local footerY = metrics.screen.y + metrics.screen.h - metrics.padY - metrics.footerHeight
    if self.drawRect then
        if self.page == "home" then
            self:drawRect(metrics.x, footerY, metrics.width,
                metrics.footerHeight, 0.92, 0.03, 0.09, 0.04)
        end
        self:drawRect(metrics.x, footerY, metrics.width, 1, 0.35, color.r, color.g, color.b)
    end
    local muted = { r = color.r * 0.75, g = color.g * 0.75, b = color.b * 0.75, a = 1 }
    local textY = footerY + 3
    if toast then
        self:drawTextClipped(string.upper(toast), metrics.x, textY, metrics.width, color)
        return
    end
    local leftHint = "OK: SELECT"
    if self.page == "contact_detail" and self.selectedContact then
        local actions = self.contactDetailActions and self:contactDetailActions(self.selectedContact)
            or (self.selectedContact.actions or {})
        local idx = math.max(1, math.min(#actions, tonumber(self.contactActionIndex) or 1))
        local act = actions[idx]
        leftHint = act and ("OK: " .. string.upper(tostring(act.label or "HAIL"))) or "OK: HAIL"
    elseif self.page == "contacts" then
        leftHint = "OK: OPEN"
    end
    local rightHint = "CLR: BACK"
    local rightW = self:textWidth(rightHint)
    self:drawTextClipped(leftHint, metrics.x, textY,
        math.max(1, metrics.width - rightW - 6), muted)
    self:drawText(rightHint, metrics.x + metrics.width - rightW, textY,
        muted.r, muted.g, muted.b, 0.85, self:screenFont())
end

function Window:lcdMatteColor()
    local theme = self.skin and self.skin.theme or "green"
    if theme == "amber" then return { r = 0.10, g = 0.055, b = 0.015, a = 1 } end
    if theme == "dark" then return { r = 0.015, g = 0.020, b = 0.020, a = 1 } end
    return { r = 0.015, g = 0.055, b = 0.025, a = 1 }
end

function Window:drawLCDMatte()
    if self.skin and self.skin.lcd_layers and self.skin.lcd_layers.matte then return end
    if not self.drawRect then return end
    local aperture = self:lcdBackdropRect()
    local color = self:lcdMatteColor()
    self:drawRect(aperture.x, aperture.y, aperture.w, aperture.h,
        color.a, color.r, color.g, color.b)
end

function Window:drawUnlitLCD(alpha)
    if not self.drawRect then return end
    local aperture = self:lcdBackdropRect()
    self:drawRect(aperture.x, aperture.y, aperture.w, aperture.h,
        tonumber(alpha) or 0.52, 0.01, 0.03, 0.015)
end

function Window:drawPowerTransition()
    local anim = self._powerAnim
    if not anim then return false end
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or nil
    if not now then
        self._powerAnim = nil
        return false
    end
    local elapsed = math.max(0, now - (tonumber(anim.startMs) or now))
    local duration = math.max(1, tonumber(anim.durationMs) or 220)
    local t = elapsed / duration
    if t >= 1 then
        self._powerAnim = nil
        return false
    end
    local screen = self:screenRect()
    local color = self:screenColors()
    local midY = screen.y + math.floor(screen.h * 0.5)
    if anim.mode == "off" then
        self:drawUnlitLCD(0.18 + 0.34 * t)
        if t < 0.55 then
            local collapse = 1 - (t / 0.55)
            local bandH = math.max(2, math.floor(screen.h * collapse))
            local bandY = midY - math.floor(bandH * 0.5)
            self:drawRect(screen.x, bandY, screen.w, bandH,
                0.22 + 0.35 * (1 - collapse), color.r, color.g, color.b)
            self:drawRect(screen.x, midY, screen.w, 2, 0.85, color.r, color.g, color.b)
        else
            local fade = 1 - ((t - 0.55) / 0.45)
            local lineW = math.max(8, math.floor(screen.w * fade))
            local lineX = screen.x + math.floor((screen.w - lineW) * 0.5)
            self:drawRect(lineX, midY, lineW, 2, 0.90 * fade, color.r, color.g, color.b)
        end
        return true
    end
    local expand = math.min(1, t / 0.65)
    local bandH = math.max(2, math.floor(screen.h * expand))
    local bandY = midY - math.floor(bandH * 0.5)
    self:drawUnlitLCD(0.52 * (1 - t))
    self:drawRect(screen.x, bandY, screen.w, bandH, 0.38 * (1 - t), color.r, color.g, color.b)
    if t < 0.35 then
        self:drawRect(screen.x, midY, screen.w, 2, 0.90 * (1 - t / 0.35), color.r, color.g, color.b)
    end
    return t < 0.45
end

function Window:drawScreenContent()
    if self:drawPowerTransition() then return end
    if not (self.context and self.context.powered) then
        self:drawUnlitLCD(0.52)
        return
    end
    if self.page == "home" then self:drawHome()
    elseif self.page == "contacts" then self:drawContacts()
    elseif self.page == "contact_detail" then self:drawContactDetail()
    elseif self.page == "settings" then self:drawSettings()
    elseif self.page == "logs" then self:drawLogs()
    else self:drawCustom() end
    self:drawStatusWidget()
end

function Window:drawScreen()
    local screen = self:screenRect()
    self:drawLCDMatte()
    if not (self.skin and self.skin.lcd_layers and self.skin.lcd_layers.matte) and self.drawRect then
        local color = self:lcdMatteColor()
        self:drawRect(screen.x, screen.y, screen.w, screen.h, color.a, color.r, color.g, color.b)
    end
    if not (self.context and self.context.powered) and not self._powerAnim then
        self:drawUnlitLCD(0.54)
        return
    end
    local clipped = false
    if self.setStencilRect then
        self:setStencilRect(screen.x, screen.y, screen.w, screen.h)
        clipped = true
    end
    local ok, result = pcall(self.drawScreenContent, self)
    if clipped and self.clearStencilRect then self:clearStencilRect() end
    if not ok then
        self.statusText = Text.Get("UI_PsychopatzCore_Radio_AppError", "APP ERROR")
        print("[PsychopatzCore][RadioOS] screen render failed: " .. tostring(result))
    end
end

function Window:drawControls()
    if self._hoverResize or self._resizing then
        local width = self.getWidth and self:getWidth() or self.width or 0
        local height = self.getHeight and self:getHeight() or self.height or 0
        local size = math.max(8, math.floor((self.resizeHandleSize or 14) * 0.6))
        self:drawRectBorder(width - size, height - size, size, size, 0.9, 0.75, 1, 0.75)
    end
end

function Window:drawCompositorDebug()
    if self.debugCompositor ~= true or not self.drawRectBorder then return end
    local aperture = self:lcdBackdropRect()
    local screen = self:screenRect()
    local width = self.getWidth and self:getWidth() or self.width or 0
    local height = self.getHeight and self:getHeight() or self.height or 0
    self:drawRectBorder(0, 0, width, height, 0.95, 0.15, 0.85, 1)
    self:drawRectBorder(aperture.x, aperture.y, aperture.w, aperture.h, 0.95, 1, 0.15, 0.85)
    self:drawRectBorder(screen.x, screen.y, screen.w, screen.h, 0.95, 0.15, 1, 0.25)
    local viewportHeight
    if type(getCore) == "function" then
        local ok, core = pcall(getCore)
        if ok and core and type(core.getScreenHeight) == "function" then
            local okHeight, screenHeight = pcall(core.getScreenHeight, core)
            if okHeight and screenHeight ~= nil then
                local windowY = self.getY and self:getY() or self.y or 0
                viewportHeight = tonumber(screenHeight) - tonumber(windowY)
            end
        end
    end
    if viewportHeight and viewportHeight > 0 and viewportHeight < height then
        self:drawRectBorder(0, snap(viewportHeight), width, 1, 0.95, 0.25, 1, 0.70)
        self:drawText("GAME VIEWPORT EDGE", 2, snap(viewportHeight) + 2,
            0.55, 0.85, 1, 1, self:screenFont())
    end
    for _, component in ipairs(self.skin and self.skin.interactiveComponents or {}) do
        local rect = scaledRect(component.hitbox, self.scale)
        if rect then
            self:drawRectBorder(rect.x, rect.y, rect.w, rect.h, 0.95, 1, 0.85, 0.15)
        end
    end
    local debugText = Text.Format("UI_PsychopatzCore_Radio_DebugScale",
        "SCALE %.2f / MATTE 1.00", self:currentScale())
    self:drawText(debugText, 2, 2, 1, 1, 1, 1, self:screenFont())
end
