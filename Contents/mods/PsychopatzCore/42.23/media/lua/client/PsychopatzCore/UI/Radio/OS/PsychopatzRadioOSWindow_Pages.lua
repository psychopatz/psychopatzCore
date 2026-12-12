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
    { id = "volume", icon = "icon_speaker",
        key = "UI_PsychopatzCore_Radio_Volume", fallback = "VOLUME" },
    { id = "mic", icon = "icon_mic",
        key = "UI_PsychopatzCore_Radio_Mic", fallback = "MIC MUTE" },
    { id = "preset", icon = "icon_scan",
        key = "UI_PsychopatzCore_Radio_NextPreset", fallback = "NEXT PRESET" },
    { id = "layout", icon = "icon_settings",
        key = "UI_PsychopatzCore_Radio_ChangeLayout", fallback = "UI: LAYOUT" },
    { id = "zoom_in", icon = "icon_plus",
        key = "UI_PsychopatzCore_Radio_ZoomIn", fallback = "UI: ZOOM +" },
    { id = "zoom_out", icon = "icon_minus",
        key = "UI_PsychopatzCore_Radio_ZoomOut", fallback = "UI: ZOOM -" },
    { id = "reset", icon = "icon_home",
        key = "UI_PsychopatzCore_Radio_ResetZoom", fallback = "UI: RESET" },
    { id = "fit", icon = "icon_settings",
        key = "UI_PsychopatzCore_Radio_FitScreen", fallback = "UI: FIT" },
    { id = "show_more", icon = "icon_plus",
        key = "UI_PsychopatzCore_Radio_ShowMore", fallback = "UI: BODY +" },
    { id = "show_less", icon = "icon_minus",
        key = "UI_PsychopatzCore_Radio_ShowLess", fallback = "UI: BODY -" },
}

local function shortTabLabel(app)
    local raw = string.upper(tostring(app and (app.label or app.id) or ""))
    if raw == "SETTINGS" then return "OPT" end
    if #raw > 8 then return string.sub(raw, 1, 8) end
    return raw
end

function Window:homeFaceplateLayout()
    local metrics = self:screenMetrics()
    local header = self:headerLayout(nil)
    local apps = OS.ListApps(self.context)
    local tabH = math.max(metrics.fontHeight + 5, 15)
    local tabY = metrics.screen.y + metrics.screen.h - metrics.padY - tabH
    local bodyTop = header.contentY + 2
    local bodyH = math.max(24, tabY - bodyTop - 3)
    local freqY = bodyTop + math.max(1, math.floor(bodyH * 0.08))
    local freqH = math.max(16, math.floor(bodyH * 0.42))
    local volY = bodyTop + math.max(freqH + 10, math.floor(bodyH * 0.68))
    local volH = math.max(10, tabY - volY - 3)
    local tabs = {}
    local count = #apps
    if count > 0 then
        local gap = 3
        local tabW = math.max(20, math.floor((metrics.width - gap * (count - 1)) / count))
        for index = 1, count do
            local tx = metrics.x + (index - 1) * (tabW + gap)
            local w = index == count and (metrics.x + metrics.width - tx) or tabW
            tabs[index] = {
                index = index,
                app = apps[index],
                x = tx,
                y = tabY,
                w = math.max(1, w),
                h = tabH,
            }
        end
    end
    return {
        metrics = metrics,
        header = header,
        apps = apps,
        tabs = tabs,
        freqDownRect = { x = metrics.x, y = freqY, w = 22, h = freqH },
        freqUpRect = { x = metrics.x + metrics.width - 22, y = freqY, w = 22, h = freqH },
        freqY = freqY,
        freqH = freqH,
        volRect = { x = metrics.x, y = volY, w = math.floor(metrics.width * 0.66), h = volH },
        micRect = { x = metrics.x + math.floor(metrics.width * 0.68), y = volY,
            w = metrics.width - math.floor(metrics.width * 0.68), h = volH },
        tabY = tabY,
        tabH = tabH,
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
    self:drawScreenHeader(tr("UI_PsychopatzCore_Radio_Title", "RADIO"), nil)

    -- Center 1993 dot-matrix Frequency readout (highlights when focused / in Tune Edit Mode)
    local focused = self.currentFaceplateFocus and self:currentFaceplateFocus() or nil
    local freqFocused = focused and focused.kind == "freq"
    local freqEditing = self._faceplateEditing == "freq"
    local volFocused = focused and focused.kind == "vol"
    local volEditing = self._faceplateEditing == "vol"
    local micFocused = focused and focused.kind == "mic"
    local tabFocusedIdx = (focused and focused.kind == "tab") and focused.index or nil

    local freqFont = (UIFont and UIFont.Medium and metrics.width >= 150)
        and UIFont.Medium or self:screenFont()
    local rawFreq = string.format("%.1f MHz", (tonumber(info.freq) or 88000) / 1000)
    local freqText = freqEditing and ("< " .. rawFreq .. " >") or rawFreq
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

    -- Channel / Preset label centered underneath frequency
    local presetLabel = info.presetName and info.presetName ~= ""
        and string.upper(info.presetName) or "MANUAL CH"
    local presetW = math.min(metrics.width, self:textWidth(presetLabel))
    local presetY = fp.freqY + math.max(metrics.fontHeight + 4, fp.freqH - metrics.fontHeight)
    self:drawTextClipped(presetLabel,
        metrics.x + math.floor((metrics.width - presetW) / 2),
        presetY, metrics.width, muted)

    -- Compact Volume bar + Mic live/muted badge (with Focus Ring / Edit highlight)
    local volY = fp.volRect.y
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

    -- Bottom Mode Strip (tabs for Contacts / Traders / Opt)
    local apps = fp.apps
    if #apps == 0 then return end
    self.homeIndex = clamp(self.homeIndex, 1, #apps)
    for _, tab in ipairs(fp.tabs) do
        local selected = (tabFocusedIdx ~= nil and tab.index == tabFocusedIdx)
            or (tabFocusedIdx == nil and false)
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
        local label = shortTabLabel(tab.app)
        local lw = math.min(tab.w - 4, self:textWidth(label))
        local tx = tab.x + math.floor((tab.w - lw) / 2)
        local ty = tab.y + math.floor((tab.h - metrics.fontHeight) / 2)
        local tc = selected and color or muted
        self:drawTextClipped(label, tx, ty, math.max(1, tab.w - 4), tc)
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
    return SETTINGS_ACTIONS
end

function Window:settingsRowAt(x, y)
    local actions = self:settingsActions()
    local header = self:headerLayout(Text.Format(
        "UI_PsychopatzCore_Radio_Scale", "SCALE %.1f", self.scale))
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
