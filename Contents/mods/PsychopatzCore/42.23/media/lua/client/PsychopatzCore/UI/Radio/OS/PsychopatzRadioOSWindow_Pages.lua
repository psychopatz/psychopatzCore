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
    { id = "layout", icon = "icon_settings",
        key = "UI_PsychopatzCore_Radio_ChangeLayout", fallback = "CHANGE LAYOUT" },
    { id = "zoom_in", icon = "icon_plus",
        key = "UI_PsychopatzCore_Radio_ZoomIn", fallback = "ZOOM +" },
    { id = "zoom_out", icon = "icon_minus",
        key = "UI_PsychopatzCore_Radio_ZoomOut", fallback = "ZOOM -" },
    { id = "reset", icon = "icon_home",
        key = "UI_PsychopatzCore_Radio_ResetZoom", fallback = "RESET ZOOM" },
    { id = "fit", icon = "icon_settings",
        key = "UI_PsychopatzCore_Radio_FitScreen", fallback = "FIT SCREEN" },
    { id = "show_more", icon = "icon_plus",
        key = "UI_PsychopatzCore_Radio_ShowMore", fallback = "SHOW MORE BODY" },
    { id = "show_less", icon = "icon_minus",
        key = "UI_PsychopatzCore_Radio_ShowLess", fallback = "HIDE MORE BODY" },
}

function Window:drawHome()
    local apps = OS.ListApps(self.context)
    local color = self:screenColors()
    local header = self:drawScreenHeader(
        tr("UI_PsychopatzCore_Radio_Home", "HOME"), self:statusLine())
    if #apps == 0 then
        self:drawTextClipped(tr("UI_PsychopatzCore_Radio_NoApps", "NO APPS"),
            header.metrics.x, header.contentY, header.metrics.width, color)
        return
    end
    self.homeIndex = clamp(self.homeIndex, 1, #apps)
    local layout = self:screenListLayout(#apps, 3, self.homeIndex, header)
    local first = layout.first
    for offset = 0, layout.visible - 1 do
        local row = self:screenRowRect(layout, offset)
        local index = first + offset
        local app = apps[index]
        if not app or not row then break end
        local selected = index == self.homeIndex
        self:drawListRow(row, string.upper(tostring(app.label or app.id)),
            app.icon, selected, layout.metrics)
    end
end

function Window:homeRowAt(x, y)
    local apps = OS.ListApps(self.context)
    if #apps == 0 then return nil end
    self.homeIndex = clamp(self.homeIndex, 1, #apps)
    local header = self:headerLayout(self:statusLine())
    local layout = self:screenListLayout(#apps, 3, self.homeIndex, header)
    for offset = 0, layout.visible - 1 do
        local row = self:screenRowRect(layout, offset)
        if self:isInside(row, x, y) then
            return { kind = "home", index = layout.first + offset }
        end
    end
    return nil
end

function Window:drawSettings()
    local color = self:screenColors()
    local actions = self:settingsActions()
    local header = self:drawScreenHeader(
        tr("UI_PsychopatzCore_Radio_Settings", "SETTINGS"),
        Text.Format("UI_PsychopatzCore_Radio_Scale", "SCALE %.1f",
            self.scale))
    self.settingsIndex = clamp(self.settingsIndex or 1, 1, #actions)
    local layout = self:screenListLayout(#actions, 3,
        self.settingsIndex, header)
    for offset = 0, layout.visible - 1 do
        local index = layout.first + offset
        local action = actions[index]
        local row = self:screenRowRect(layout, offset)
        if not action or not row then break end
        local selected = index == self.settingsIndex
        self:drawListRow(row, tr(action.key, action.fallback),
            action.icon, selected, layout.metrics)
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
