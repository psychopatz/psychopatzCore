-- Home and extension-page rendering for the Core Radio OS window.

PsychopatzCore = PsychopatzCore or {}
local OS = PsychopatzCore.RadioOS
local Text = require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSTranslation"
local Window = OS.Window

local function clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
end

local function tr(key, fallback)
    return Text.Get(key, fallback)
end

local SETTINGS_ACTIONS = {
    { id = "logs", icon = "icon_logs",
        key = "UI_PsychopatzCore_Radio_Logs", fallback = "Signal Log" },
    { id = "mic", icon = "icon_mic",
        key = "UI_PsychopatzCore_Radio_Mic", fallback = "Mic" },
    { id = "layout", icon = "icon_settings",
        key = "UI_PsychopatzCore_Radio_ChangeLayout", fallback = "Move / Resize" },
    { id = "zoom_in", icon = "icon_plus",
        key = "UI_PsychopatzCore_Radio_ZoomIn", fallback = "Size +" },
    { id = "zoom_out", icon = "icon_minus",
        key = "UI_PsychopatzCore_Radio_ZoomOut", fallback = "Size -" },
    { id = "reset", icon = "icon_home",
        key = "UI_PsychopatzCore_Radio_ResetZoom", fallback = "Reset View" },
    { id = "fit", icon = "icon_settings",
        key = "UI_PsychopatzCore_Radio_FitScreen", fallback = "Fit Screen" },
    { id = "vanilla_ui", icon = "icon_settings",
        key = "UI_PsychopatzCore_Radio_VanillaUI", fallback = "Vanilla Menu" },
}

local function shortTabLabel(app, compact)
    local id = string.lower(tostring(app and app.id or ""))
    local raw = string.upper(tostring(app and (app.label or app.id) or ""))
    if string.find(id, "contacts", 1, true) or raw == "CONTACTS" then
        return compact and "LIST" or "CONTACTS"
    end
    if string.find(id, "settings", 1, true) or raw == "SETTINGS" or raw == "OPT" or raw == "OPTIONS" or raw == "MENU" then
        return "MENU"
    end
    if #raw > 8 then return string.sub(raw, 1, 8) end
    return raw
end

function Window:homeBottomButtons()
    local buttons = {}
    local info = self.readRadioTelemetry and self:readRadioTelemetry() or nil
    local ev = (self.context and self.context.powered)
        and self.cachedChannelSignal and self:cachedChannelSignal(info) or nil
    local sig = ev and ev.signal or nil
    local hasSignal = sig ~= nil
    if sig then
        if type(sig.onContact) == "function" then
            buttons[#buttons + 1] = { kind = "signal_call", label = "HAIL" }
        end
        local Signals = OS and OS.Signals
        if Signals and type(Signals.FindMemorySlot) == "function" then
            local existing = Signals.FindMemorySlot(self.context, sig.freqKhz)
            if existing then
                buttons[#buttons + 1] = { kind = "signal_del", label = "DEL", freqKhz = sig.freqKhz }
            elseif sig.canSave ~= false then
                buttons[#buttons + 1] = { kind = "signal_save", label = "SAVE" }
            end
        end
    end
    local apps = OS.ListApps(self.context)
    for index, app in ipairs(apps) do
        buttons[#buttons + 1] = {
            kind = "tab",
            index = index,
            app = app,
            label = shortTabLabel(app, hasSignal),
        }
    end
    return buttons
end

function Window:homeFaceplateLayout()
    local metrics = self:screenMetrics()
    local header = self:headerLayout(nil)
    local apps = OS.ListApps(self.context)
    local bottomButtons = self:homeBottomButtons()
    local tabH = math.max(metrics.fontHeight + (metrics.screen.h < 68 and 2 or 5), 13)
    local tabY = metrics.screen.y + metrics.screen.h - metrics.padY - tabH
    local bodyTop = header.contentY + 2
    local bodyH = math.max(0, tabY - bodyTop - 2)
    local compactInlineFreq = bodyH < (metrics.fontHeight + 2)
    local useMedium = UIFont and UIFont.Medium and metrics.width >= 150 and bodyH >= 48
    local freqLineH = useMedium and math.max(metrics.fontHeight + 4, 16) or metrics.fontHeight
    local freqY = bodyTop + math.max(0, math.floor(bodyH * 0.08))
    local freqH = math.max(freqLineH, math.floor(bodyH * 0.42))
    local volY = bodyTop + math.max(freqH + 8, math.floor(bodyH * 0.68))
    local volH = math.max(10, tabY - volY - 2)
    -- When compact (no room for vol bar), vertically center the frequency cleanly above tabY
    if not compactInlineFreq and (volY + metrics.fontHeight + 2) > tabY then
        freqY = bodyTop + math.max(0, math.floor((bodyH - freqLineH) / 2))
        if freqY + freqLineH > tabY - 1 then
            freqY = math.max(bodyTop, tabY - freqLineH - 1)
        end
    end
    local tabs = {}
    local signalButtons = {}
    local navButtons = {}
    for index, btn in ipairs(bottomButtons) do
        if btn.kind == "tab" then
            navButtons[#navButtons + 1] = { index = index, btn = btn }
        else
            signalButtons[#signalButtons + 1] = { index = index, btn = btn }
        end
    end
    local presetY = freqY + metrics.fontHeight + 2
    local signalRowH = math.max(metrics.fontHeight + 2, 13)
    local signalRowY = presetY + metrics.fontHeight + 4
    local splitSignalRow = (not compactInlineFreq)
        and #signalButtons > 0
        and #navButtons > 0
        and (signalRowY + signalRowH + 2) <= tabY
    if splitSignalRow then
        local gap = 3
        local sigW = math.max(24, math.floor((metrics.width - gap * (#signalButtons - 1)) / #signalButtons))
        for sIdx, entry in ipairs(signalButtons) do
            local sx = metrics.x + (sIdx - 1) * (sigW + gap)
            local w = sIdx == #signalButtons and (metrics.x + metrics.width - sx) or sigW
            local btn = entry.btn
            tabs[entry.index] = {
                index = entry.index,
                kind = btn.kind,
                app = btn.app,
                label = btn.label,
                freqKhz = btn.freqKhz,
                isSignalAction = true,
                x = sx,
                y = signalRowY,
                w = math.max(1, w),
                h = signalRowH,
            }
        end
        local navGap = 2
        local tabW = math.max(18, math.floor((metrics.width - navGap * (#navButtons - 1)) / #navButtons))
        for nIdx, entry in ipairs(navButtons) do
            local tx = metrics.x + (nIdx - 1) * (tabW + navGap)
            local w = nIdx == #navButtons and (metrics.x + metrics.width - tx) or tabW
            local btn = entry.btn
            tabs[entry.index] = {
                index = entry.index,
                kind = btn.kind,
                app = btn.app,
                label = btn.label,
                freqKhz = btn.freqKhz,
                x = tx,
                y = tabY,
                w = math.max(1, w),
                h = tabH,
            }
        end
    else
        local count = #bottomButtons
        if count > 0 then
            local gap = 2
            local tabW = math.max(18, math.floor((metrics.width - gap * (count - 1)) / count))
            for index = 1, count do
                local tx = metrics.x + (index - 1) * (tabW + gap)
                local w = index == count and (metrics.x + metrics.width - tx) or tabW
                local btn = bottomButtons[index]
                tabs[index] = {
                    index = index,
                    kind = btn.kind,
                    app = btn.app,
                    label = btn.label,
                    freqKhz = btn.freqKhz,
                    x = tx,
                    y = tabY,
                    w = math.max(1, w),
                    h = tabH,
                }
            end
        end
    end
    return {
        metrics = metrics,
        header = header,
        apps = apps,
        tabs = tabs,
        splitSignalRow = splitSignalRow,
        signalRowBottomY = splitSignalRow and (signalRowY + signalRowH) or nil,
        freqDownRect = { x = metrics.x, y = freqY, w = 22, h = freqH },
        freqUpRect = { x = metrics.x + metrics.width - 22, y = freqY, w = 22, h = freqH },
        freqY = freqY,
        freqH = freqH,
        volRect = { x = metrics.x, y = volY, w = math.floor(metrics.width * 0.66), h = volH },
        micRect = { x = metrics.x + math.floor(metrics.width * 0.68), y = volY,
            w = metrics.width - math.floor(metrics.width * 0.68), h = volH },
        tabY = tabY,
        tabH = tabH,
        compactInlineFreq = compactInlineFreq,
    }
end

function Window:drawHome()
    local fp = self:homeFaceplateLayout()
    local metrics = fp.metrics
    local color = self:screenColors()
    local muted = { r = color.r * 0.70, g = color.g * 0.70,
        b = color.b * 0.70, a = 1 }
    local info = self.readRadioTelemetry and self:readRadioTelemetry() or {
        freq = 88000, volume = 0.5, power = 1.0, micMuted = false,
    }
    local rawFreq = string.format("%.1f MHz", (tonumber(info.freq) or 88000) / 1000)
    local headerTitle = fp.compactInlineFreq and rawFreq or tr("UI_PsychopatzCore_Radio_Title", "RADIO")
    self:drawScreenHeader(headerTitle, nil)

    -- Center 1993 dot-matrix Frequency readout (highlights when focused / in Tune Edit Mode)
    local focused = self.currentFaceplateFocus and self:currentFaceplateFocus() or nil
    local freqFocused = focused and focused.kind == "freq"
    local freqEditing = self._faceplateEditing == "freq"
    local volFocused = focused and focused.kind == "vol"
    local volEditing = self._faceplateEditing == "vol"
    local micFocused = focused and focused.kind == "mic"
    local tabFocusedIdx = (focused and focused.kind == "tab") and focused.index or nil

    local freqFont = (UIFont and UIFont.Medium and metrics.width >= 150
        and (fp.tabY - fp.header.contentY - 4) >= 48)
        and UIFont.Medium or self:screenFont()
    local freqText = freqEditing and ("< " .. rawFreq .. " >") or rawFreq
    if not fp.compactInlineFreq then
        local freqW = self:textWidth(freqText)
        if freqFont == (UIFont and UIFont.Medium) and getTextManager then
            local ok, measured = pcall(function()
                return getTextManager():MeasureStringX(freqFont, freqText)
            end)
            if ok and tonumber(measured) then freqW = tonumber(measured) end
        end
        local freqX = metrics.x + math.max(4, math.floor((metrics.width - freqW) / 2))
        if freqFocused or freqEditing then
            local boxX = math.max(metrics.x, freqX - 6)
            local boxW = math.min(metrics.width, freqW + 12)
            local boxH = math.max(16, metrics.fontHeight + 6)
            if freqEditing and self.drawRect then
                self:drawRect(boxX, fp.freqY - 2, boxW, boxH, 0.28,
                    color.r * 0.5, color.g * 0.6, color.b * 0.5)
            end
            if self.drawRectBorder then
                self:drawRectBorder(boxX, fp.freqY - 2, boxW, boxH,
                    freqEditing and 0.95 or 0.65, color.r, color.g, color.b)
            end
        end
        self:drawText(freqText, freqX, fp.freqY, color.r, color.g, color.b, 1, freqFont)
    end

    -- Channel / Signal / Discovery banner underneath frequency (always visible when room permits)
    local Signals = OS and OS.Signals
    local sigInfo = self.cachedChannelSignal and self:cachedChannelSignal(info) or nil
    local banner = self.activeDiscoveryBanner and self:activeDiscoveryBanner() or nil
    local presetLabel
    local isBanner = false
    if banner then
        presetLabel = string.upper(banner)
        isBanner = true
    elseif self._scanState then
        presetLabel = "SCANNING..."
    elseif sigInfo and sigInfo.signal and Signals and Signals.PublicLabel then
        local pub = string.upper(Signals.PublicLabel(self.context and self.context.player, sigInfo.signal))
        if sigInfo.signal.bearing and sigInfo.signal.bearing ~= "HERE" and sigInfo.signal.distBand then
            presetLabel = pub .. " " .. tostring(sigInfo.signal.bearing) .. " " .. tostring(sigInfo.signal.distBand)
        else
            presetLabel = pub
        end
    elseif info.presetName and info.presetName ~= "" and string.lower(info.presetName) ~= "unknown" then
        presetLabel = string.upper(info.presetName)
    elseif Signals and type(Signals.FindNearbyCarrier) == "function"
        and Signals.FindNearbyCarrier(self.context, info.freq, 400) ~= nil
    then
        presetLabel = "WEAK CARRIER"
    else
        presetLabel = "STATIC"
    end
    local presetW = math.min(metrics.width, self:textWidth(presetLabel))
    local presetY = fp.freqY + metrics.fontHeight + 2
    local showPreset = (not fp.compactInlineFreq) and (presetY + metrics.fontHeight + 1) <= fp.tabY
    if showPreset then
        if isBanner and self.drawRect then
            self:drawRect(metrics.x, presetY - 1, metrics.width, metrics.fontHeight + 2,
                0.85, color.r, color.g, color.b)
            local inv = { r = 0.08, g = 0.14, b = 0.08, a = 1 }
            self:drawTextClipped(presetLabel,
                metrics.x + math.floor((metrics.width - presetW) / 2),
                presetY, metrics.width, inv)
        else
            self:drawTextClipped(presetLabel,
                metrics.x + math.floor((metrics.width - presetW) / 2),
                presetY, metrics.width, (sigInfo and sigInfo.signal) and color or muted)
        end
    end

    -- Compact Volume bar + Mic live/muted badge (only when cleanly below status/signal row and above tabs)
    local volY = fp.volRect.y
    local minVolY = fp.signalRowBottomY and (fp.signalRowBottomY + 4) or (presetY + metrics.fontHeight + 3)
    local showVol = (volY + metrics.fontHeight + 2) <= fp.tabY
        and volY >= minVolY
    if showVol then
        if volFocused or volEditing then
            if volEditing and self.drawRect then
                self:drawRect(fp.volRect.x - 2, volY - 2, fp.volRect.w + 2,
                    metrics.fontHeight + 4, 0.24, color.r * 0.5, color.g * 0.6, color.b * 0.5)
            end
            if self.drawRectBorder then
                self:drawRectBorder(fp.volRect.x - 2, volY - 2, fp.volRect.w + 2,
                    metrics.fontHeight + 4, volEditing and 0.95 or 0.65,
                    color.r, color.g, color.b)
            end
        end
        self:drawText("VOL", fp.volRect.x, volY,
            (volFocused or volEditing) and color.r or muted.r,
            (volFocused or volEditing) and color.g or muted.g,
            (volFocused or volEditing) and color.b or muted.b,
            0.9, self:screenFont())
        local barX = fp.volRect.x + 24
        local barW = math.max(16, fp.volRect.w - 28)
        local barH = 5
        local barY = volY + math.max(1, math.floor((metrics.fontHeight - barH) / 2))
        if self.drawRectBorder then
            self:drawRectBorder(barX, barY, barW, barH, 0.45,
                color.r, color.g, color.b)
        end
        local volFill = math.floor((barW - 2) * (tonumber(info.volume) or 0) + 0.5)
        if volFill > 0 and self.drawRect then
            self:drawRect(barX + 1, barY + 1, volFill, barH - 2, 0.88,
                color.r, color.g, color.b)
        end
        local micLabel = info.micMuted and "MIC:OFF" or "MIC:ON"
        local micW = self:textWidth(micLabel)
        local micX = fp.micRect.x + math.max(0, fp.micRect.w - micW)
        if micFocused and self.drawRectBorder then
            self:drawRectBorder(micX - 2, volY - 2, micW + 4,
                metrics.fontHeight + 4, 0.75, color.r, color.g, color.b)
        end
        self:drawText(micLabel, micX, volY,
            (micFocused or not info.micMuted) and color.r or muted.r,
            (micFocused or not info.micMuted) and color.g or muted.g,
            (micFocused or not info.micMuted) and color.b or muted.b,
            info.micMuted and not micFocused and 0.65 or 0.95, self:screenFont())
    end

    -- Bottom Mode / Action Strip (CALL / SAVE / DEL when on a live signal, plus SAVED / MENU)
    local _, focusIdx = self:currentFaceplateFocus()
    if #fp.tabs == 0 then return end
    for _, tab in ipairs(fp.tabs) do
        local selected = (focusIdx == tab.index)
        if selected then
            if self.drawRect then
                self:drawRect(tab.x, tab.y, tab.w, tab.h, 0.28,
                    color.r * 0.5, color.g * 0.6, color.b * 0.5)
            end
            if self.drawRectBorder then
                self:drawRectBorder(tab.x, tab.y, tab.w, tab.h, 0.80,
                    color.r, color.g, color.b)
            end
        elseif self.drawRectBorder then
            self:drawRectBorder(tab.x, tab.y, tab.w, tab.h, 0.25,
                color.r, color.g, color.b)
        end
        local label = tab.label or shortTabLabel(tab.app, false)
        if tab.w < 44 then
            if label == "CONTACTS" then label = "LIST" end
        end
        local icon = (tab.kind == "tab" and tab.app and tab.app.icon) or nil
        local drawIcon = icon and tab.w >= 46 and self.drawSprite
        if drawIcon then
            local iconSize = math.max(9, math.min(tab.h - 4, 12))
            local lw = math.min(tab.w - iconSize - 8, self:textWidth(label))
            local groupW = iconSize + 3 + lw
            local gx = tab.x + math.max(2, math.floor((tab.w - groupW) / 2))
            local iy = tab.y + math.floor((tab.h - iconSize) / 2)
            local ty = tab.y + math.floor((tab.h - metrics.fontHeight) / 2)
            local drew = self:drawSprite(icon, gx, iy, iconSize, iconSize, selected and 0.98 or 0.72)
            if drew then
                self:drawTextClipped(label, gx + iconSize + 3, ty,
                    math.max(1, tab.x + tab.w - (gx + iconSize + 3) - 2), selected and color or muted)
            else
                local flw = math.min(tab.w - 4, self:textWidth(label))
                self:drawTextClipped(label, tab.x + math.floor((tab.w - flw) / 2), ty,
                    math.max(1, tab.w - 4), selected and color or muted)
            end
        else
            local lw = math.min(tab.w - 4, self:textWidth(label))
            local tx = tab.x + math.floor((tab.w - lw) / 2)
            local ty = tab.y + math.floor((tab.h - metrics.fontHeight) / 2)
            self:drawTextClipped(label, tx, ty, math.max(1, tab.w - 4), selected and color or muted)
        end
    end
end

function Window:homeRowAt(x, y)
    local fp = self:homeFaceplateLayout()
    for _, tab in ipairs(fp.tabs) do
        if self:isInside(tab, x, y) then
            return { kind = "home", index = tab.index }
        end
    end
    if self:isInside(fp.freqDownRect, x, y) then
        return { kind = "freq_down" }
    end
    if self:isInside(fp.freqUpRect, x, y) then
        return { kind = "freq_up" }
    end
    if self:isInside(fp.volRect, x, y) then
        return { kind = "volume_step" }
    end
    if self:isInside(fp.micRect, x, y) then
        return { kind = "mic_toggle" }
    end
    return nil
end

function Window:drawSettings()
    local actions = self:settingsActions()
    local info = self.readRadioTelemetry and self:readRadioTelemetry() or {
        volume = 0.5, micMuted = false,
    }
    local header = self:drawScreenHeader(
        tr("UI_PsychopatzCore_Radio_Options", "OPTIONS"), nil)
    self.settingsIndex = clamp(self.settingsIndex or 1, 1, #actions)
    local layout = self:screenListLayout(#actions, 3,
        self.settingsIndex, header)
    for offset = 0, layout.visible - 1 do
        local index = layout.first + offset
        local action = actions[index]
        local row = self:screenRowRect(layout, offset)
        if not action or not row then break end
        local selected = index == self.settingsIndex
        local label = tr(action.key, action.fallback)
        if action.id == "volume" then
            label = string.format("VOL: %d%%", math.floor((info.volume or 0) * 100 + 0.5))
        elseif action.id == "mic" then
            label = info.micMuted and "MIC: MUTED" or "MIC: LIVE"
        end
        self:drawListRow(row, label, action.icon, selected, layout.metrics)
    end
end

function Window:settingsActions()
    local list = {}
    local player = self.context and self.context.player
    local Signals = OS and OS.Signals or nil
    local rds = PsychopatzCore and PsychopatzCore.RadioDeviceState or nil
    local isHam = Signals and type(Signals.IsHamContext) == "function" and Signals.IsHamContext(self.context) == true
    if isHam and type(OS.HasSquadCheckInHandler) == "function" and OS.HasSquadCheckInHandler() then
        list[#list + 1] = {
            id = "squad_checkin", icon = "icon_radio_call",
            key = "UI_PsychopatzCore_Radio_SquadCheckIn", fallback = "Squad Check-In",
        }
    end
    local canSync = false
    if player and rds then
        if isHam and type(rds.FindPlayerDevice) == "function" and rds.FindPlayerDevice(player) ~= nil then
            canSync = true
        elseif (not isHam) and type(rds.FindNearbyStationaryHam) == "function" and rds.FindNearbyStationaryHam(player) ~= nil then
            canSync = true
        end
    end
    if canSync then
        list[#list + 1] = {
            id = "sync_ham", icon = "icon_logs",
            key = "UI_PsychopatzCore_Radio_SyncHam", fallback = "Sync HAM Book",
        }
    end
    for i = 1, #SETTINGS_ACTIONS do
        list[#list + 1] = SETTINGS_ACTIONS[i]
    end
    return list
end

function Window:settingsRowAt(x, y)
    local actions = self:settingsActions()
    local header = self:headerLayout(nil)
    local layout = self:screenListLayout(#actions, 3,
        self.settingsIndex or 1, header)
    for offset = 0, layout.visible - 1 do
        local row = self:screenRowRect(layout, offset)
        if self:isInside(row, x, y) then
            return { kind = "settings", index = layout.first + offset,
                id = actions[layout.first + offset].id }
        end
    end
    return nil
end

function Window:drawLogs()
    local Signals = OS and OS.Signals
    local player = self.context and self.context.player
    local entries = (Signals and type(Signals.ListHeard) == "function")
        and Signals.ListHeard(player) or {}
    local header = self:drawScreenHeader(
        tr("UI_PsychopatzCore_Radio_Logs", "LOGS"), nil)
    if #entries == 0 then
        self:drawTextClipped(
            tr("UI_PsychopatzCore_Radio_NoLogs", "NO SIGNALS HEARD"),
            header.metrics.x, header.contentY, header.metrics.width,
            self:screenColors())
        return
    end
    self.logsIndex = clamp(self.logsIndex or 1, 1, #entries)
    local layout = self:screenListLayout(#entries, 3, self.logsIndex, header)
    for offset = 0, layout.visible - 1 do
        local index = layout.first + offset
        local entry = entries[index]
        local row = self:screenRowRect(layout, offset)
        if not entry or not row then break end
        local selected = (index == self.logsIndex)
        local mhz = (tonumber(entry.freqKhz) or 0) / 1000
        local tag = entry.bearing and (" " .. tostring(entry.bearing)) or ""
        local label = string.format("%.1f%s %s", mhz, tag, tostring(entry.title or ""))
        self:drawListRow(row, label, "icon_logs", selected, layout.metrics)
    end
end

function Window:logsRowAt(x, y)
    local Signals = OS and OS.Signals
    local player = self.context and self.context.player
    local entries = (Signals and type(Signals.ListHeard) == "function")
        and Signals.ListHeard(player) or {}
    if #entries == 0 then return nil end
    local header = self:headerLayout(nil)
    local layout = self:screenListLayout(#entries, 3, self.logsIndex or 1, header)
    for offset = 0, layout.visible - 1 do
        local row = self:screenRowRect(layout, offset)
        if self:isInside(row, x, y) then
            return { kind = "log_entry", index = layout.first + offset }
        end
    end
    return nil
end

function Window:drawCustom()
    local app = self.activeApp
    if app and type(app.render) == "function" then
        local screen = self:screenRect()
        local ok, result = pcall(app.render, self.context, self, screen, app)
        if not ok then
            self.statusText = tr("UI_PsychopatzCore_Radio_AppError", "APP ERROR")
            print("[PsychopatzCore][RadioOS] app render failed: "
                .. tostring(result))
        end
        return
    end
    local header = self:drawScreenHeader(app and app.label
        or tr("UI_PsychopatzCore_Radio_App", "APP"), self:statusLine())
    self:drawTextClipped(tr("UI_PsychopatzCore_Radio_NoScreen", "NO SCREEN"),
        header.metrics.x, header.contentY, header.metrics.width,
        self:screenColors())
end

require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSWindow_Contacts"

return Window
