require "PsychopatzCore/UI/Core/PsychopatzUILayout"
require "PsychopatzCore/UI/Conversation/PsychopatzConversationSettings"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Conversation = PsychopatzCore.Conversation
local Settings = Conversation.Settings
local Layout = Conversation.Layout or {}
Conversation.Layout = Layout

Layout.defaults = Layout.defaults or {
    portrait = { x = 0.08, y = 0.12, w = 0.24, h = 0.37 },
    relationship = { x = 0.08, y = 0.51, w = 0.16, h = 0.35 },
    history = { x = 0.40, y = 0.13, w = 0.50, h = 0.41 },
    choices = { x = 0.26, y = 0.64, w = 0.43, h = 0.27 },
    msgInput = { x = 0.26, y = 0.918, w = 0.43, h = 0.085 },
    squad_portrait = { x = 0.06, y = 0.055, w = 0.88, h = 0.45 },
    squad_history = { x = 0.06, y = 0.52, w = 0.88, h = 0.345 },
    squad_choices = { x = 0.51, y = 0.52, w = 0.43, h = 0.345 },
    squad_msgInput = { x = 0.14, y = 0.885, w = 0.72, h = 0.085 },
}

local function key(part, field)
    return "layout_" .. tostring(part) .. "_" .. tostring(field)
end

local function clamp(value, minimum, maximum)
    if value < minimum then return minimum end
    if value > maximum then return maximum end
    return value
end

local function rounded(value)
    return math.floor((tonumber(value) or 0) * 10000 + 0.5) / 10000
end

function Layout.GetNormalized(part)
    local defaults = Layout.defaults[part] or Layout.defaults.history
    return {
        x = tonumber(Settings.Get(key(part, "x"), defaults.x)) or defaults.x,
        y = tonumber(Settings.Get(key(part, "y"), defaults.y)) or defaults.y,
        w = tonumber(Settings.Get(key(part, "w"), defaults.w)) or defaults.w,
        h = tonumber(Settings.Get(key(part, "h"), defaults.h)) or defaults.h,
    }
end

function Layout.Resolve(part, screenWidth, screenHeight)
    local state = Layout.GetNormalized(part)
    screenWidth = math.max(1, tonumber(screenWidth) or 1)
    screenHeight = math.max(1, tonumber(screenHeight) or 1)
    return {
        x = math.floor(state.x * screenWidth),
        y = math.floor(state.y * screenHeight),
        width = math.floor(state.w * screenWidth),
        height = math.floor(state.h * screenHeight),
    }
end

function Layout.Save(part, bounds, screenWidth, screenHeight, save)
    screenWidth = math.max(1, tonumber(screenWidth) or 1)
    screenHeight = math.max(1, tonumber(screenHeight) or 1)
    local minimumW = 120 / screenWidth
    local minimumH = 90 / screenHeight
    local state = {
        x = clamp((tonumber(bounds.x) or 0) / screenWidth, 0, 0.95),
        y = clamp((tonumber(bounds.y) or 0) / screenHeight, 0, 0.95),
        w = clamp((tonumber(bounds.width or bounds.w) or 1) / screenWidth, minimumW, 1),
        h = clamp((tonumber(bounds.height or bounds.h) or 1) / screenHeight, minimumH, 1),
    }
    if state.x + state.w > 1 then state.x = math.max(0, 1 - state.w) end
    if state.y + state.h > 1 then state.y = math.max(0, 1 - state.h) end
    Settings.Set(key(part, "x"), rounded(state.x), false)
    Settings.Set(key(part, "y"), rounded(state.y), false)
    Settings.Set(key(part, "w"), rounded(state.w), false)
    Settings.Set(key(part, "h"), rounded(state.h), save ~= false)
    return state
end

function Layout.Reset(part, save)
    local defaults = Layout.defaults[part]
    if not defaults then return false end
    Settings.Set(key(part, "x"), defaults.x, false)
    Settings.Set(key(part, "y"), defaults.y, false)
    Settings.Set(key(part, "w"), defaults.w, false)
    Settings.Set(key(part, "h"), defaults.h, save ~= false)
    return true
end

function Layout.ResetAll(save)
    local view = Conversation.instance
    local isSquad = view and view.spec and view.spec.sceneMode == "squad"
    if isSquad then
        Layout.Reset("squad_portrait", false)
        Layout.Reset("squad_history", false)
        Layout.Reset("squad_choices", false)
        Layout.Reset("squad_msgInput", false)
        Settings.Set("squad_crtEnabled", true, false)
        Settings.Set("squad_crtIntensity", 1.0, false)
        Settings.Set("squad_conversationOpacityBase", 0.82, false)
        Settings.Set("squad_portraitSurfaceOpacityLift", 0.10, false)
        Settings.Set("squad_portraitDetailOpacityLift", 0.18, false)
        Settings.Set("squad_historySurfaceOpacityLift", 0.00, false)
        Settings.Set("squad_historyDetailOpacityLift", 0.18, false)
        Settings.Set("squad_choicesSurfaceOpacityLift", 0.00, false)
        Settings.Set("squad_choicesDetailOpacityLift", 0.18, false)
        Settings.Set("squad_msgInputSurfaceOpacityLift", 0.00, false)
        Settings.Set("squad_msgInputDetailOpacityLift", 0.18, save ~= false)
    else
        Layout.Reset("portrait", false)
        Layout.Reset("relationship", false)
        Layout.Reset("history", false)
        Layout.Reset("choices", false)
        Settings.Set("crtEnabled", true, false)
        Settings.Set("crtIntensity", 1.0, false)
        Settings.Set("conversationOpacityBase", 0.82, false)
        Settings.Set("portraitSurfaceOpacityLift", 0.10, false)
        Settings.Set("portraitDetailOpacityLift", 0.18, false)
        Settings.Set("historySurfaceOpacityLift", 0.00, false)
        Settings.Set("historyDetailOpacityLift", 0.18, false)
        Settings.Set("relationshipSurfaceOpacityLift", 0.00, false)
        Settings.Set("relationshipDetailOpacityLift", 0.18, false)
        Settings.Set("choicesSurfaceOpacityLift", 0.00, false)
        Settings.Set("choicesDetailOpacityLift", 0.18, false)
        Settings.Set("msgInputSurfaceOpacityLift", 0.00, false)
        Settings.Set("msgInputDetailOpacityLift", 0.18, save ~= false)
    end
    if view then
        if view.applySavedLayout then view:applySavedLayout() end
        if view.refreshCRTDebugButton then view:refreshCRTDebugButton() end
    end
end

return Layout
