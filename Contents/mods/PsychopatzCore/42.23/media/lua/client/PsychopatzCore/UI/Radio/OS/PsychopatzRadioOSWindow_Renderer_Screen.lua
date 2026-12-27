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

function Window:incomingCallButtonRects(header)
    local metrics = header and header.metrics or self:screenMetrics()
    local screen = metrics.screen
    local footerY = header and header.footerY or (screen.y + screen.h - metrics.padY - metrics.footerHeight)
    local btnH = math.max(metrics.fontHeight + 4, 15)
    local btnY = math.max(header and (header.contentY + metrics.lineHeight + 4) or (metrics.y + 20),
        footerY - btnH - 6)
    local gap = 4
    local totalW = math.max(40, metrics.width - 4)
    local halfW = math.max(18, math.floor((totalW - gap) * 0.5))
    local leftX = metrics.x + 2
    local rightX = leftX + halfW + gap
    local rightW = math.max(18, totalW - halfW - gap)
    return {
        answer = { x = leftX, y = btnY, w = halfW, h = btnH },
        ignore = { x = rightX, y = btnY, w = rightW, h = btnH },
    }
end

function Window:drawIncomingCallScreen(call)
    local header = self:drawScreenHeader("INCOMING CALL", nil)
    local metrics = header.metrics
    local color = self:screenColors()
    local muted = { r = color.r * 0.72, g = color.g * 0.72, b = color.b * 0.72, a = 1 }
    local t = (getTimeInMillis and tonumber(getTimeInMillis())) or 0
    local pulse = 0.5 + 0.5 * math.sin((t % 700) / 700 * math.pi * 2)
    local y = header.contentY + 1
    local freqStr = (tonumber(call.freqKhz) or 0) > 0
        and string.format("%.1f MHz", tonumber(call.freqKhz) / 1000) or "RADIO"

    local buttons = self:incomingCallButtonRects(header)
    self._incomingButtons = buttons
    local sel = (tonumber(self._incomingActionIndex) or 1) == 2 and 2 or 1
    self._incomingActionIndex = sel

    -- Caller name + frequency / subtitle cleanly above the ANSWER / IGNORE pills
    self:drawTextClipped(string.upper(tostring(call.callerLabel or "UNKNOWN")),
        metrics.x + 2, y, math.max(1, metrics.width - 4), color, nil, 1)
    local subY = y + metrics.lineHeight
    if (subY + metrics.fontHeight) <= (buttons.answer.y - 2) then
        local infoLine = freqStr .. (call.subtitle and ("  " .. tostring(call.subtitle)) or "")
        self:drawTextClipped(string.upper(infoLine), metrics.x + 2, subY, math.max(1, metrics.width - 4), muted, nil, 1)
    end

    -- Interactive clickable + hardware-selectable [ ANSWER ] and [ IGNORE ] pills on the Radio LCD
    local hoverKind = type(self._hoverScreenAction) == "table" and self._hoverScreenAction.kind or nil
    local ansRect, ignRect = buttons.answer, buttons.ignore
    local ansActive = (sel == 1) or (hoverKind == "incoming_answer")
    local ignActive = (sel == 2) or (hoverKind == "incoming_ignore")

    if self.drawRect then
        self:drawRect(ansRect.x, ansRect.y, ansRect.w, ansRect.h,
            ansActive and (0.36 + 0.16 * pulse) or 0.14, color.r * 0.45, color.g * 0.85, color.b * 0.45)
        self:drawRect(ignRect.x, ignRect.y, ignRect.w, ignRect.h,
            ignActive and 0.36 or 0.12, color.r * 0.50, color.g * 0.25, color.b * 0.25)
    end
    if self.drawRectBorder then
        self:drawRectBorder(ansRect.x, ansRect.y, ansRect.w, ansRect.h,
            ansActive and (0.65 + 0.35 * pulse) or 0.45, color.r, color.g, color.b)
        self:drawRectBorder(ignRect.x, ignRect.y, ignRect.w, ignRect.h,
            ignActive and 0.92 or 0.35, color.r, color.g, color.b)
    end
    local ansLabel = ansRect.w >= 56 and "ANSWER" or "ANS"
    local ignLabel = ignRect.w >= 56 and "IGNORE" or "IGN"
    local ansW = math.min(ansRect.w - 4, self:textWidth(ansLabel))
    local ignW = math.min(ignRect.w - 4, self:textWidth(ignLabel))
    local ansTy = ansRect.y + math.max(0, math.floor((ansRect.h - metrics.fontHeight) / 2))
    local ignTy = ignRect.y + math.max(0, math.floor((ignRect.h - metrics.fontHeight) / 2))
    self:drawTextClipped(ansLabel, ansRect.x + math.floor((ansRect.w - ansW) / 2), ansTy,
        math.max(1, ansRect.w - 4), ansActive and color or muted)
    self:drawTextClipped(ignLabel, ignRect.x + math.floor((ignRect.w - ignW) / 2), ignTy,
        math.max(1, ignRect.w - 4), ignActive and color or muted)

    -- Countdown progress bar directly beneath the pills
    local incoming = PsychopatzCore and PsychopatzCore.RadioIncomingCall or nil
    local frac = incoming and type(incoming.GetRemainingFraction) == "function"
        and incoming.GetRemainingFraction(t) or 0.5
    local barY = ansRect.y + ansRect.h + 2
    if self.drawRect and (barY + 2) <= header.footerY then
        self:drawRect(metrics.x + 2, barY, math.max(1, metrics.width - 4), 2, 0.25, color.r, color.g, color.b)
        self:drawRect(metrics.x + 2, barY, math.max(1, math.floor((metrics.width - 4) * frac)), 2, 0.95, color.r, color.g, color.b)
    end

    local footerY = metrics.screen.y + metrics.screen.h - metrics.padY - metrics.footerHeight
    if metrics.footerHeight > 0 then
        if self.drawRect then
            self:drawRect(metrics.x, footerY, metrics.width, 1, 0.45, color.r, color.g, color.b)
        end
        local leftHint = (sel == 2) and "OK: IGNORE" or "OK: ANSWER"
        local rightHint = "CLR: IGNORE"
        local rw = self:textWidth(rightHint)
        self:drawTextClipped(leftHint, metrics.x, footerY + 3, math.max(1, metrics.width - rw - 6), color)
        self:drawText(rightHint, metrics.x + metrics.width - rw, footerY + 3, color.r * 0.75, color.g * 0.75, color.b * 0.75, 0.9, self:screenFont())
    end
end

function Window:drawScreenContent()
    if self:drawPowerTransition() then return end
    if not (self.context and self.context.powered) then
        self:drawUnlitLCD(0.52)
        return
    end
    local incoming = PsychopatzCore and PsychopatzCore.RadioIncomingCall or nil
    local ringingCall = incoming and type(incoming.GetActive) == "function" and incoming.GetActive() or nil
    if ringingCall then
        self:drawIncomingCallScreen(ringingCall)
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
