-- Shared physical-radio drawing and frame lifecycle for the Radio OS window.
-- Page-specific presentation lives in PsychopatzRadioOSWindow_Pages.

PsychopatzCore = PsychopatzCore or {}
local OS = PsychopatzCore.RadioOS
local Manifest = require
    "PsychopatzCore/UI/Radio/OS/PsychopatzRadioRuntimeManifest"
local Text = require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSTranslation"
local Window = OS.Window
require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSWindow_Layout"

local function text(value, fallback)
    value = tostring(value or "")
    return value ~= "" and value or fallback
end

local function snap(value)
    return math.floor((tonumber(value) or 0) + 0.5)
end

local function scaledRect(source, scale)
    source = source or {}
    scale = tonumber(scale) or 1
    return {
        x = snap((tonumber(source.x) or 0) * scale),
        y = snap((tonumber(source.y) or 0) * scale),
        w = math.max(1, snap((tonumber(source.w) or 1) * scale)),
        h = math.max(1, snap((tonumber(source.h) or 1) * scale)),
    }
end

function Window:screenRect()
    local lcd = self.skin and self.skin.lcd or {}
    return scaledRect(lcd.content or lcd.backing or lcd.aperture, self.scale)
end

function Window:lcdBackdropRect()
    local lcd = self.skin and self.skin.lcd or {}
    return scaledRect(lcd.aperture or lcd.backing or lcd.content, self.scale)
end

function Window:visibleBodyRect()
    local wx = tonumber(self.getX and self:getX() or self.x) or 0
    local wy = tonumber(self.getY and self:getY() or self.y) or 0
    local ww = tonumber(self.getWidth and self:getWidth() or self.width) or 300
    local wh = tonumber(self.getHeight and self:getHeight() or self.height) or 420
    local cb = self.skin and self.skin.contentBounds or nil
    if type(cb) == "table" and tonumber(cb.w) and tonumber(cb.h) then
        local r = scaledRect(cb, self.scale)
        return { x = wx + r.x, y = wy + r.y, w = r.w, h = r.h }
    end
    return { x = wx, y = wy, w = ww, h = wh }
end

function Window:controlRect(name)
    for _, control in ipairs(self.skin and self.skin.interactiveComponents or {}) do
        if control.id == name then return scaledRect(control.hitbox, self.scale) end
    end
    return nil
end

function Window:isInside(rect, x, y)
    return rect and x >= rect.x and y >= rect.y
        and x <= rect.x + rect.w and y <= rect.y + rect.h
end

function Window:hitControl(x, y)
    for _, control in ipairs(self.skin and self.skin.interactiveComponents or {}) do
        if self:isInside(scaledRect(control.hitbox, self.scale), x, y) then
            return control.id
        end
    end
    return nil
end

local function isTextureReady(texture)
    if not texture then return false end
    if type(texture.isReady) == "function" then
        local ok, ready = pcall(texture.isReady, texture)
        if ok then return ready == true end
    end
    return true
end

function Window:atlasTexture(path)
    if not path or not getTexture then return nil end
    if self._textures[path] == nil then
        self._textures[path] = getTexture(path)
    end
    return self._textures[path]
end

function Window:preloadComponentTextures()
    local skin = self.skin
    if not skin or self._preloadedSkinID == skin.id then return end
    self._preloadedSkinID = skin.id
    for _, component in ipairs(skin.components or {}) do
        for _, state in pairs(component.states or {}) do
            if type(state) == "table" and type(state.image) == "string" then
                self:atlasTexture(state.image)
            end
        end
    end
end

function Window:spriteDefinition(id)
    local path, rect = Manifest.GetIcon(id)
    return path, rect, nil
end

function Window:drawSprite(id, x, y, width, height, alpha)
    local path, rect = self:spriteDefinition(id)
    local texture = path and self:atlasTexture(path) or nil
    if not texture or not rect or not self.drawSubTexture then return false end
    self:drawSubTexture(texture, rect.x, rect.y, rect.w, rect.h,
        snap(x), snap(y), math.max(1, snap(width)), math.max(1, snap(height)),
        tonumber(alpha) or 1, 1, 1, 1)
    return true
end

function Window:drawAsset(entry, alpha)
    if type(entry) ~= "table" or type(entry.image) ~= "string"
        or (not self.drawTextureScaled and not self.drawSubTexture)
    then
        return false
    end
    local texture = self:atlasTexture(entry.image)
    if not texture then return false end
    local scale = tonumber(self.scale) or 1
    local canvas = self.skin and self.skin.canvas or {}
    local sourceWidth = tonumber(canvas.width) or 1
    local sourceHeight = tonumber(canvas.height) or 1
    local textureWidth = texture.getWidth and texture:getWidth() or sourceWidth
    local textureHeight = texture.getHeight and texture:getHeight() or sourceHeight
    local x = snap((tonumber(entry.x) or 0) * scale)
    local y = snap((tonumber(entry.y) or 0) * scale)
    local width = snap(textureWidth * scale)
    local height = snap(textureHeight * scale)
    if textureWidth == sourceWidth and textureHeight == sourceHeight
        and x == 0 and y == 0
    then
        width = self.getWidth and self:getWidth() or snap(sourceWidth * scale)
        height = self.getHeight and self:getHeight() or snap(sourceHeight * scale)
    end
    if self.drawTextureScaled then
        self:drawTextureScaled(texture, x, y, math.max(1, width),
            math.max(1, height), tonumber(alpha) or 1, 1, 1, 1)
    else
        self:drawSubTexture(texture, 0, 0, textureWidth, textureHeight,
            x, y, math.max(1, width), math.max(1, height),
            tonumber(alpha) or 1, 1, 1, 1)
    end
    return true
end

function Window:isButtonAnimActive(id)
    local anim = self._buttonAnim
    if not anim or anim.id ~= id then return false end
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or nil
    if not now or now >= (tonumber(anim.untilMs) or 0) then
        self._buttonAnim = nil
        return false
    end
    return true
end

function Window:hasActiveAnimations()
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or nil
    if self._powerAnim or self._scanState then return true end
    if self._switchAnim then
        local started = tonumber(self._switchAnim.startMs) or 0
        local duration = math.max(1, tonumber(self._switchAnim.durationMs) or 130)
        if now and now < (started + duration) then
            return true
        end
        self._switchAnim = nil
    end
    if self.activeDiscoveryBanner and self:activeDiscoveryBanner() then return true end
    if self.activeToast and self:activeToast() then return true end
    if self._buttonAnim then
        if now and now < (tonumber(self._buttonAnim.untilMs) or 0) then
            return true
        end
        self._buttonAnim = nil
    end
    for id, anim in pairs(self._knobAnim or {}) do
        if now and now < (tonumber(anim.untilMs) or 0) then
            return true
        end
        self._knobAnim[id] = nil
    end
    return false
end

function Window:componentState(component)
    if type(component) ~= "table" then return "idle" end
    local states = component.states or {}
    local id = tostring(component.id or "")
    local kind = tostring(component.kind or "")
    if kind == "rotary" or kind == "knob" then
        local detents = math.max(1, tonumber(component.detents) or 8)
        local isVol = (id == "volume" or component.action == "volume")
        local pos
        local anim = (self._knobAnim or {})[id]
        local now = getTimeInMillis and tonumber(getTimeInMillis()) or nil
        if anim and now and anim.startMs and anim.durationMs and now < (tonumber(anim.untilMs) or 0) then
            local t = math.max(0, math.min(1, (now - anim.startMs) / math.max(1, anim.durationMs)))
            local ease = 1 - (1 - t) * (1 - t) * (1 - t)
            pos = (tonumber(anim.from) or 0) + ((tonumber(anim.to) or 0) - (tonumber(anim.from) or 0)) * ease
        elseif isVol and ((self.context and self.context.powered)
            or (self._knobDetents or {})[id] == nil)
        then
            local info = self.readRadioTelemetry and self:readRadioTelemetry() or nil
            local vol = math.max(0, math.min(1, tonumber(info and info.volume) or 0.5))
            pos = vol * (detents - 1)
        else
            pos = tonumber((self._knobDetents or {})[id]) or 0
        end
        local idx
        if isVol then
            idx = math.max(0, math.min(detents - 1, math.floor(pos + 0.5)))
        else
            idx = math.floor(pos + 0.5) % detents
            if idx < 0 then idx = idx + detents end
        end
        local detentKey = "detent_" .. tostring(idx)
        if states[detentKey] then return detentKey end
        if states.idle then return "idle" end
    end
    -- Switch art has an authored on/mid/off state. During the first 120ms of a
    -- power transition, smoothly pass through the mid-flip frame from A to B.
    if kind == "switch" or id == "power" then
        local pAnim = self._powerAnim or self._switchAnim
        local now = getTimeInMillis and tonumber(getTimeInMillis()) or nil
        if pAnim and now and states.mid then
            local started = tonumber(pAnim.startMs) or tonumber(pAnim.startedAt) or now
            local elapsed = now - started
            if elapsed >= 10 and elapsed <= 115 then
                return "mid"
            end
        end
        local switchOn = self._powerSwitchVisual
        if switchOn == nil then
            switchOn = self.context and self.context.powered == true
        end
        local stateName = switchOn and "on" or "off"
        if states[stateName] then return stateName end
    end
    if (self._pressedControl == id or self:isButtonAnimActive(id))
        and states.pressed
    then
        return "pressed"
    end
    if kind == "led" then
        local lower = string.lower(id)
        if string.find(lower, "pwr", 1, true)
            or string.find(lower, "power", 1, true)
        then
            return self.context and self.context.powered and "on" or "off"
        end
        if string.find(lower, "rx", 1, true) then
            if not (self.context and self.context.powered) then return "off" end
            if self._scanState then
                local rem = tonumber(self._scanState.burstRemaining or self._scanState.homingSteps) or 0
                return (rem % 2) == 0 and "on" or "off"
            end
            if self.activeDiscoveryBanner and self:activeDiscoveryBanner() then
                return "on"
            end
            local sig = self.cachedChannelSignal and self:cachedChannelSignal() or nil
            if sig and (tonumber(sig.bars) or 0) > 0 then return "on" end
            return self.context.audible and "on" or "off"
        end
        if string.find(lower, "tx", 1, true) then
            local txActive = (self.isTransmitActive and self:isTransmitActive()) or self._pttHeld
            return txActive and self.context and self.context.powered
                and "on" or "off"
        end
        return "off"
    end
    if kind == "hold" or kind == "ptt" then
        local txActive = (self.isTransmitActive and self:isTransmitActive()) or self._pttHeld
        return txActive and "held" or "idle"
    end
    if states.idle then return "idle" end
    for stateName, _ in pairs(states) do return stateName end
    return "idle"
end

function Window:resolveWornComponentState(component, baseState)
    local states = component and component.states or {}
    local slots = self.wearState and self.wearState.slots or nil
    if not slots then return baseState end
    local kind = tostring(component.kind or "")
    local slot = (kind == "rotary" or kind == "knob") and "knobs" or "buttons"
    if slots[slot] and states["worn_" .. tostring(baseState)] then
        return "worn_" .. tostring(baseState)
    end
    return baseState
end

function Window:drawComponents()
    self:preloadComponentTextures()
    self._lastReadyAsset = self._lastReadyAsset or {}
    for _, component in ipairs(self.skin and self.skin.components or {}) do
        if component.visible ~= false then
            local stateName = self:resolveWornComponentState(
                component, self:componentState(component))
            local state = (component.states or {})[stateName]
            if not state then
                for _, candidate in pairs(component.states or {}) do
                    state = candidate
                    break
                end
            end
            local compID = tostring(component.id or "")
            local tex = type(state) == "table" and state.image
                and self:atlasTexture(state.image) or nil
            if isTextureReady(tex) then
                self._lastReadyAsset[compID] = state
                self:drawAsset(state, 1)
            elseif self._lastReadyAsset[compID] then
                -- Keep showing the previous ready detent/switch frame while PZ
                -- finishes async-streaming the new PNG so the socket never flashes.
                self:drawAsset(self._lastReadyAsset[compID], 1)
            else
                self:drawAsset(state, 1)
            end
        end
    end
end

function Window:hasStaticShell()
    local skin = self.skin
    if not skin then return false end
    local variant = self.variant or skin.defaultVariant or "pristine"
    return type(skin.shell) == "table"
        and type(skin.shell[variant]) == "table"
        and type(skin.shell[variant].image) == "string"
end

function Window:drawConditionOverlays(layerFilter)
    for _, overlay in ipairs(self.conditionOverlays or {}) do
        local layer = overlay.layer or "shell"
        if layer == layerFilter then
            self:drawAsset(overlay, 1)
        end
    end
end

function Window:drawShell()
    local skin = self.skin
    if not skin then return end
    local variant = self.variant or skin.defaultVariant or "pristine"
    if self:hasStaticShell() then
        self:drawAsset(skin.shell[variant], 1)
    else
        self:drawAsset((skin.chassis or {})[variant], 1)
        self:drawAsset((skin.lcd_layers or {}).matte, 1)
    end
    self:drawComponents()
    self:drawConditionOverlays("shell")
end

function Window:drawLCDOverlays()
    if not self:hasStaticShell() then
        local layers = self.skin and self.skin.lcd_layers or {}
        self:drawAsset(layers.glass, 1)
        self:drawAsset(layers.bezel_overlay, 1)
    end
    self:drawConditionOverlays("lcd")
end

function Window:drawTextClipped(value, x, y, width, color, maxChars,
    maxLines)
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
        or { r = color.r * 0.68, g = color.g * 0.68,
            b = color.b * 0.68, a = 1 }
    if selected then
        if self.drawRect then
            self:drawRect(row.x, row.y, row.w, row.h, 0.24,
                color.r * 0.45, color.g * 0.55, color.b * 0.45)
            self:drawRect(row.x, row.y, 3, row.h, 0.95,
                color.r, color.g, color.b)
        end
        if self.drawRectBorder then
            self:drawRectBorder(row.x, row.y, row.w, row.h, 0.55,
                color.r, color.g, color.b)
        end
    elseif self.drawRect then
        self:drawRect(row.x, row.y, row.w, row.h, 0.10, 0.02, 0.06, 0.03)
    end
    local contentX = row.x + 6
    if icon then
        local iconSize = math.max(10, math.min(row.h - 4, 16))
        local iconY = row.y + math.floor((row.h - iconSize) / 2)
        self:drawSprite(icon, contentX, iconY, iconSize, iconSize,
            selected and 0.98 or 0.72)
        contentX = contentX + iconSize + 5
    end
    local chevronW = selected and 10 or 0
    local textY = row.y + math.floor((row.h - metrics.fontHeight) / 2)
    local textW = math.max(1, (row.x + row.w - 4 - chevronW) - contentX)
    self:drawTextClipped(label, contentX, textY, textW, rowColor)
    if selected then
        local chevronX = row.x + row.w - 9
        self:drawText(">", chevronX, textY, color.r, color.g, color.b, 0.9,
            self:screenFont())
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
        local muted = { r = color.r * 0.75, g = color.g * 0.75,
            b = color.b * 0.75, a = 1 }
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
    -- On the Radio Faceplate (home), the bottom strip is owned by the Mode Tab
    -- Bar unless a temporary toast is actively notifying the player.
    if self.page == "home" and not toast then return end
    local color = self:screenColors()
    local footerY = metrics.screen.y + metrics.screen.h - metrics.padY
        - metrics.footerHeight
    if self.drawRect then
        if self.page == "home" then
            self:drawRect(metrics.x, footerY, metrics.width,
                metrics.footerHeight, 0.92, 0.03, 0.09, 0.04)
        end
        self:drawRect(metrics.x, footerY, metrics.width, 1,
            0.35, color.r, color.g, color.b)
    end
    local muted = { r = color.r * 0.75, g = color.g * 0.75,
        b = color.b * 0.75, a = 1 }
    local textY = footerY + 3
    if toast then
        self:drawTextClipped(string.upper(toast), metrics.x, textY,
            metrics.width, color)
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
    if theme == "amber" then
        return { r = 0.10, g = 0.055, b = 0.015, a = 1 }
    elseif theme == "dark" then
        return { r = 0.015, g = 0.020, b = 0.020, a = 1 }
    end
    return { r = 0.015, g = 0.055, b = 0.025, a = 1 }
end

function Window:drawLCDMatte()
    if self.skin and self.skin.lcd_layers
        and self.skin.lcd_layers.matte
    then
        return
    end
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
        -- CRT/LCD vertical collapse into a bright horizontal scanline, then fade to dark glass.
        self:drawUnlitLCD(0.18 + 0.34 * t)
        if t < 0.55 then
            local collapse = 1 - (t / 0.55)
            local bandH = math.max(2, math.floor(screen.h * collapse))
            local bandY = midY - math.floor(bandH * 0.5)
            self:drawRect(screen.x, bandY, screen.w, bandH,
                0.22 + 0.35 * (1 - collapse), color.r, color.g, color.b)
            self:drawRect(screen.x, midY, screen.w, 2,
                0.85, color.r, color.g, color.b)
        else
            local fade = 1 - ((t - 0.55) / 0.45)
            local lineW = math.max(8, math.floor(screen.w * fade))
            local lineX = screen.x + math.floor((screen.w - lineW) * 0.5)
            self:drawRect(lineX, midY, lineW, 2,
                0.90 * fade, color.r, color.g, color.b)
        end
        return true
    end
    -- Power ON: bright horizontal phosphor flash expands vertically into live screen.
    local expand = math.min(1, t / 0.65)
    local bandH = math.max(2, math.floor(screen.h * expand))
    local bandY = midY - math.floor(bandH * 0.5)
    self:drawUnlitLCD(0.52 * (1 - t))
    self:drawRect(screen.x, bandY, screen.w, bandH,
        0.38 * (1 - t), color.r, color.g, color.b)
    if t < 0.35 then
        self:drawRect(screen.x, midY, screen.w, 2,
            0.90 * (1 - t / 0.35), color.r, color.g, color.b)
    end
    return t < 0.45
end

function Window:drawScreenContent()
    if self:drawPowerTransition() then
        return
    end
    if not (self.context and self.context.powered) then
        -- Dead, unlit 1993 LCD: no glowing text on a powered-off screen.
        self:drawUnlitLCD(0.52)
        return
    end
    if self.page == "home" then
        self:drawHome()
    elseif self.page == "contacts" then
        self:drawContacts()
    elseif self.page == "contact_detail" then
        self:drawContactDetail()
    elseif self.page == "settings" then
        self:drawSettings()
    elseif self.page == "logs" then
        self:drawLogs()
    else
        self:drawCustom()
    end
    self:drawStatusWidget()
end

function Window:drawScreen()
    local screen = self:screenRect()
    local aperture = self:lcdBackdropRect()
    local theme = self.skin and self.skin.theme or "green"

    -- The modular shell pass already draws the authored matte when present.
    -- Synthetic fill is retained only for a manifest that omits that layer.
    self:drawLCDMatte()
    if not (self.skin and self.skin.lcd_layers
        and self.skin.lcd_layers.matte) and self.drawRect
    then
        local content = self:screenRect()
        local color = self:lcdMatteColor()
        self:drawRect(content.x, content.y, content.w, content.h,
            color.a, color.r, color.g, color.b)
    end

    -- Powered-off LCD darkening covers the full aperture (outside content stencil)
    -- so no bright-green unlit rim leaks around the bezel gasket.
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
    if clipped and self.clearStencilRect then
        self:clearStencilRect()
    end
    if not ok then
        self.statusText = Text.Get("UI_PsychopatzCore_Radio_AppError",
            "APP ERROR")
        print("[PsychopatzCore][RadioOS] screen render failed: "
            .. tostring(result))
    end

    -- Scanline sprites belonged to the retired atlas.  The authored glass
    -- layer owns the physical LCD finish; dynamic text remains uncluttered.
end

function Window:drawControls()
    if self._hoverResize or self._resizing then
        local width = self.getWidth and self:getWidth() or self.width or 0
        local height = self.getHeight and self:getHeight() or self.height or 0
        local size = math.max(8, math.floor((self.resizeHandleSize or 14) * 0.6))
        self:drawRectBorder(width - size, height - size, size, size,
            0.9, 0.75, 1, 0.75)
    end
end

function Window:drawCompositorDebug()
    if self.debugCompositor ~= true or not self.drawRectBorder then return end
    local aperture = self:lcdBackdropRect()
    local screen = self:screenRect()
    local width = self.getWidth and self:getWidth() or self.width or 0
    local height = self.getHeight and self:getHeight() or self.height or 0
    -- Cyan = full authored surface, magenta = opaque LCD aperture,
    -- green = actual game viewport edge, yellow = physical hitboxes.
    self:drawRectBorder(0, 0, width, height, 0.95, 0.15, 0.85, 1)
    self:drawRectBorder(aperture.x, aperture.y, aperture.w, aperture.h,
        0.95, 1, 0.15, 0.85)
    self:drawRectBorder(screen.x, screen.y, screen.w, screen.h,
        0.95, 0.15, 1, 0.25)
    -- This is a viewport diagnostic, not a clipping rectangle.  The full
    -- radio surface remains drawable below it so the slide-away animation is
    -- visible and the authored sprite is never cut internally.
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
        self:drawRectBorder(0, snap(viewportHeight), width, 1,
            0.95, 0.25, 1, 0.70)
        self:drawText("GAME VIEWPORT EDGE", 2,
            snap(viewportHeight) + 2, 0.55, 0.85, 1, 1,
            self:screenFont())
    end
    for _, component in ipairs(self.skin and self.skin.interactiveComponents or {}) do
        local rect = scaledRect(component.hitbox, self.scale)
        if rect then
            self:drawRectBorder(rect.x, rect.y, rect.w, rect.h,
                0.95, 1, 0.85, 0.15)
        end
    end
    local debugText = Text.Format("UI_PsychopatzCore_Radio_DebugScale",
        "SCALE %.2f / MATTE 1.00", self:currentScale())
    self:drawText(debugText, 2, 2, 1, 1, 1, 1, self:screenFont())
end

function Window:statusLine()
    if self.statusText then return self.statusText end
    if self.context.active then
        return Text.Get("UI_PsychopatzCore_Radio_Ready", "RADIO READY")
    end
    return Text.Format("UI_PsychopatzCore_Radio_Status", "RADIO %s",
        string.upper(text(self.context.reason, "UNKNOWN")))
end

function Window:prerender()
    local diagnostics = OS.Diagnostics
    local performanceToken = diagnostics and diagnostics.BeginFrame
        and diagnostics.BeginFrame(self, "prerender") or nil
    if self.stepPresentation then self:stepPresentation() end
    if self.stepAutoScan then self:stepAutoScan() end
    if self.updateAmbientRadioFlavor then self:updateAmbientRadioFlavor() end
    if self.refreshPowerState then self:refreshPowerState(false) end
    if self.reconcileScreenGeometry then self:reconcileScreenGeometry() end
    if self.applyPresentationClip then self:applyPresentationClip() end
    ISPanel.prerender(self)
    if self._closed then
        if diagnostics and diagnostics.EndFrame then
            diagnostics.EndFrame(self, performanceToken)
        end
        return
    end
    -- Draw the entire authored shell.  Immersive placement is an anchor
    -- policy, not an image crop; the LCD content pass below remains clipped
    -- to its physical aperture.
    self:drawShell()
    if self.updateKnobHold then self:updateKnobHold() end
    -- Glass is an authored, mostly opaque LCD layer.  It must be composited
    -- before the dynamic OS content; drawing it after the child render hides
    -- every label and makes the native window look like a blank green panel.
    self:drawLCDOverlays()
    self:drawScreen()
    self:layoutPortrait()
    local convo = PsychopatzCore and PsychopatzCore.Conversation or nil
    local inline = convo and convo.Inline or nil
    if inline and type(inline.SyncToRadio) == "function" then
        inline.SyncToRadio(self)
    end
    if diagnostics and diagnostics.EndFrame then
        diagnostics.EndFrame(self, performanceToken)
    end
end

function Window:render()
    local diagnostics = OS.Diagnostics
    local performanceToken = diagnostics and diagnostics.BeginFrame
        and diagnostics.BeginFrame(self, "render") or nil
    if self._closed then
        if diagnostics and diagnostics.EndFrame then
            diagnostics.EndFrame(self, performanceToken)
        end
        return
    end
    -- PortraitPanel is a child of the radio window.  Keep the actual stencil
    -- active across ISPanel.render so it cannot escape the LCD safe viewport.
    local screen = self:screenRect()
    local clipped = false
    if self.setStencilRect then
        self:setStencilRect(screen.x, screen.y, screen.w, screen.h)
        clipped = true
    end
    local ok, result = pcall(ISPanel.render, self)
    if clipped and self.clearStencilRect then
        self:clearStencilRect()
    end
    if not ok then
        print("[PsychopatzCore][RadioOS] portrait render failed: "
            .. tostring(result))
    end
    self:drawControls()
    self:drawCompositorDebug()
    if diagnostics and diagnostics.EndFrame then
        diagnostics.EndFrame(self, performanceToken)
    end
end

require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSWindow_Pages"

return Window
