require "PsychopatzCore/Settings/PsychopatzSettings"

PsychopatzCore.UI = PsychopatzCore.UI or {}

local Theme = PsychopatzCore.UI.Theme or {}
PsychopatzCore.UI.Theme = Theme
local Translation = PsychopatzCore.Translation
local ThemeStore = PsychopatzCore.Settings.Open("UI", {
    fileName = "PsychopatzCore_UI.txt",
    defaults = { themePreset = "cyan", uiScale = 1.0 },
})
-- Inlined from PsychopatzUITheme_Palette.lua
local Palette = (function()
local Palette = {}

function Palette.Create()
    return {
        defaultPreset = "cyan",
        presets = {
            { id = "cyan", title = "Cyan",
                titleKey = "UI_PsychopatzCore_Theme_Cyan",
                color = { r = 0.2, g = 0.72, b = 0.82 } },
            { id = "green", title = "Green",
                titleKey = "UI_PsychopatzCore_Theme_Green",
                color = { r = 0.28, g = 0.82, b = 0.48 } },
            { id = "amber", title = "Amber",
                titleKey = "UI_PsychopatzCore_Theme_Amber",
                color = { r = 0.95, g = 0.68, b = 0.22 } },
            { id = "purple", title = "Purple",
                titleKey = "UI_PsychopatzCore_Theme_Purple",
                color = { r = 0.68, g = 0.48, b = 0.95 } },
            { id = "red", title = "Red",
                titleKey = "UI_PsychopatzCore_Theme_Red",
                color = { r = 0.95, g = 0.38, b = 0.36 } },
        },
        colors = {
            window = { r = 0.035, g = 0.043, b = 0.052, a = 0.97 },
            surface = { r = 0.065, g = 0.078, b = 0.092, a = 0.98 },
            surfaceRaised = { r = 0.09, g = 0.108, b = 0.125, a = 0.98 },
            surfaceHover = { r = 0.12, g = 0.145, b = 0.17, a = 1 },
            border = { r = 0.23, g = 0.28, b = 0.32, a = 0.9 },
            borderStrong = { r = 0.38, g = 0.47, b = 0.54, a = 1 },
            text = { r = 0.91, g = 0.94, b = 0.96, a = 1 },
            textMuted = { r = 0.58, g = 0.65, b = 0.7, a = 1 },
            accent = { r = 0.2, g = 0.72, b = 0.82, a = 1 },
            accentDark = { r = 0.08, g = 0.31, b = 0.38, a = 1 },
            success = { r = 0.39, g = 0.78, b = 0.48, a = 1 },
            warning = { r = 0.94, g = 0.7, b = 0.27, a = 1 },
            danger = { r = 0.94, g = 0.36, b = 0.31, a = 1 },
            transparent = { r = 0, g = 0, b = 0, a = 0 },
        },
        metrics = {
            baselineWidth = 1920,
            baselineHeight = 1080,
            minimumScale = 0.78,
            maximumScale = 2.0,
            screenMargin = 18,
            spacing = 8,
            padding = 12,
            controlHeight = 26,
            compactBreakpoint = 760,
        },
    }
end

return Palette
end)()-- Inlined from PsychopatzUITheme_State.lua
local State = (function()
local State = {}

function State.EnsureLoaded(store)
    if store.loaded then return end
    store:Load()
end

local function presetFor(theme, id)
    id = tostring(id or ""):lower()
    for _, preset in ipairs(theme.presets) do
        if preset.id == id then return preset end
    end
    return nil
end

function State.ApplyPreset(theme, id, notify)
    local preset = presetFor(theme, id) or presetFor(theme, theme.DefaultPreset)
    if not preset then return false end
    local accent = preset.color
    theme.colors.accent.r = accent.r
    theme.colors.accent.g = accent.g
    theme.colors.accent.b = accent.b
    theme.colors.accent.a = 1
    theme.colors.accentDark.r = accent.r * 0.42
    theme.colors.accentDark.g = accent.g * 0.43
    theme.colors.accentDark.b = accent.b * 0.46
    theme.colors.accentDark.a = 1
    theme.activePreset = preset.id
    if notify then theme.revision = theme.revision + 1 end
    return preset.id
end

function State.Install(theme, store, translation)
    function theme.GetPresetID()
        State.EnsureLoaded(store)
        local stored = tostring(store:Get(
            "themePreset", theme.DefaultPreset
        ) or theme.DefaultPreset):lower()
        return presetFor(theme, stored) and stored or theme.DefaultPreset
    end

    function theme.GetPresetLabel(id)
        local preset = presetFor(theme, id or theme.GetPresetID())
        if not preset then preset = presetFor(theme, theme.DefaultPreset) end
        local translated = preset.titleKey and translation
            and translation.GetKey(preset.titleKey, nil) or nil
        if not translated and preset.titleKey and getText then
            translated = getText(preset.titleKey)
        end
        if translated and translated ~= "" and translated ~= preset.titleKey then
            return translated
        end
        return preset.title
    end

    function theme.GetPresetIDs()
        local ids = {}
        for _, preset in ipairs(theme.presets) do ids[#ids + 1] = preset.id end
        return ids
    end

    function theme.SetPreset(id, persist)
        State.EnsureLoaded(store)
        local preset = presetFor(theme, id)
            or presetFor(theme, theme.DefaultPreset)
        if not preset then return nil end
        store:Set("themePreset", preset.id, persist ~= false)
        if theme.activePreset ~= preset.id then
            State.ApplyPreset(theme, preset.id, true)
        end
        return preset.id
    end

    function theme.GetRevision()
        return theme.revision or 0
    end

    function theme.GetUserScale()
        State.EnsureLoaded(store)
        local raw = tonumber(store:Get("uiScale", 1.0)) or 1.0
        if raw < 0.85 then raw = 0.85 elseif raw > 1.75 then raw = 1.75 end
        return math.floor(raw * 20 + 0.5) / 20
    end

    function theme.SetUserScale(value, persist)
        State.EnsureLoaded(store)
        local nextVal = tonumber(value) or 1.0
        if nextVal < 0.85 then nextVal = 0.85 elseif nextVal > 1.75 then nextVal = 1.75 end
        nextVal = math.floor(nextVal * 20 + 0.5) / 20
        store:Set("uiScale", nextVal, persist ~= false)
        theme.revision = (theme.revision or 0) + 1
        return nextVal
    end

    function theme.Reset()
        return theme.SetPreset(theme.DefaultPreset)
    end
end

return State
end)()-- Inlined from PsychopatzUITheme_Typography.lua
local Typography = (function()
local Typography = {}

local function copyColor(theme, color, alpha)
    color = color or theme.colors.text
    return {
        r = color.r or 1,
        g = color.g or 1,
        b = color.b or 1,
        a = alpha == nil and (color.a or 1) or alpha,
    }
end

function Typography.Install(theme)
    function theme.CopyColor(color, alpha)
        return copyColor(theme, color, alpha)
    end

    function theme.Color(name, alpha)
        return copyColor(theme, theme.colors[name] or theme.colors.text, alpha)
    end

    function theme.Font(scale, emphasis)
        scale = tonumber(scale) or 1
        local fLarge = UIFont and UIFont.Large or nil
        local fMed = UIFont and UIFont.Medium or nil
        local fSmall = UIFont and UIFont.Small or nil
        if emphasis == "title" then
            return scale >= 1.25 and fLarge or fMed
        end
        if emphasis == "body" and scale >= 1.28 then
            return fMed
        end
        if emphasis == "sub" and scale >= 1.60 then
            return fMed
        end
        return fSmall
    end

    function theme.FontHeight(font)
        if getTextManager and getTextManager()
            and getTextManager().getFontHeight
        then
            return getTextManager():getFontHeight(font or UIFont.Small)
        end
        return 14
    end

    function theme.TextWidth(font, value)
        if getTextManager and getTextManager()
            and getTextManager().MeasureStringX
        then
            return getTextManager():MeasureStringX(
                font or UIFont.Small, tostring(value or ""))
        end
        return #tostring(value or "") * 7
    end
end

return Typography
end)()local palette = Palette.Create()
Theme.DefaultPreset = palette.defaultPreset
Theme.presets = palette.presets
Theme.colors = palette.colors
Theme.metrics = palette.metrics
Theme.revision = Theme.revision or 0

State.Install(Theme, ThemeStore, Translation)
Typography.Install(Theme)

State.EnsureLoaded(ThemeStore)
State.ApplyPreset(Theme, Theme.GetPresetID(), false)

return Theme
