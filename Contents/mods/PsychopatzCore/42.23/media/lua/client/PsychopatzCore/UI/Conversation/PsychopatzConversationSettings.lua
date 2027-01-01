require "PsychopatzCore/Settings/PsychopatzSettings"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Conversation = PsychopatzCore.Conversation
local Settings = Conversation.Settings or {}
Conversation.Settings = Settings

Settings.defaults = Settings.defaults or {
    staticBackdropPerformanceMode = false,
    textRevealWordsPerSec = 18,
    textRevealCursor = true,
    crtEnabled = true,
    squad_crtEnabled = true,
    crtIntensity = 1.0,
    squad_crtIntensity = 1.0,
    animationScale = 1.0,
    typingCharactersPerSecond = 38,
    typingMinimumMs = 320,
    typingMaximumMs = 1800,
    typingInterMessagePauseMs = 650,
    conversationOpacitySchema = 4,
    conversationOpacityBase = 0.82,
    squad_conversationOpacityBase = 0.82,
    portraitSurfaceOpacityLift = 0.10,
    portraitDetailOpacityLift = 0.18,
    historySurfaceOpacityLift = 0.00,
    historyDetailOpacityLift = 0.18,
    relationshipSurfaceOpacityLift = 0.00,
    relationshipDetailOpacityLift = 0.18,
    choicesSurfaceOpacityLift = 0.00,
    choicesDetailOpacityLift = 0.18,
    msgInputSurfaceOpacityLift = 0.00,
    msgInputDetailOpacityLift = 0.18,
    squad_portraitSurfaceOpacityLift = 0.10,
    squad_portraitDetailOpacityLift = 0.18,
    squad_historySurfaceOpacityLift = 0.00,
    squad_historyDetailOpacityLift = 0.18,
    squad_choicesSurfaceOpacityLift = 0.00,
    squad_choicesDetailOpacityLift = 0.18,
    squad_msgInputSurfaceOpacityLift = 0.00,
    squad_msgInputDetailOpacityLift = 0.18,
    showEditorButton = true,
    showRuntimeDebug = false,
    layout_portrait_x = 0.08,
    layout_portrait_y = 0.12,
    layout_portrait_w = 0.24,
    layout_portrait_h = 0.37,
    layout_relationship_x = 0.08,
    layout_relationship_y = 0.51,
    layout_relationship_w = 0.16,
    layout_relationship_h = 0.35,
    layout_history_x = 0.40,
    layout_history_y = 0.13,
    layout_history_w = 0.50,
    layout_history_h = 0.41,
    layout_choices_x = 0.26,
    layout_choices_y = 0.64,
    layout_choices_w = 0.43,
    layout_choices_h = 0.27,
    historySafetyLimit = 512,
    closeConversationOnDanger = true,
    maximumConversationDistance = 5.5,
    conversationDangerRadius = 10.0,
    conversationDangerWarnSec = 3.0,
    conversationDangerPanicRadius = 3.5,
}

Settings.store = Settings.store or PsychopatzCore.Settings.Open("Conversation", {
    fileName = "PsychopatzCore_Conversation.txt",
    defaults = Settings.defaults,
})

function Settings.EnsureLoaded()
    if not Settings.store.loaded then Settings.store:Load() end
    return Settings.store
end

function Settings.Get(key, fallback)
    Settings.EnsureLoaded()
    local defaultValue = Settings.defaults[key]
    if defaultValue == nil then defaultValue = fallback end
    return Settings.store:Get(key, defaultValue)
end

function Settings.Set(key, value, save)
    Settings.EnsureLoaded()
    return Settings.store:Set(key, value, save ~= false)
end

function Settings.GetCRTKey(isSquad)
    return isSquad and "squad_crtEnabled" or "crtEnabled"
end

function Settings.IsCRTEnabled(isSquad)
    local key = Settings.GetCRTKey(isSquad == true)
    return Settings.Get(key, true) ~= false
end

function Settings.SetCRTEnabled(isSquad, enabled, save)
    local key = Settings.GetCRTKey(isSquad == true)
    return Settings.Set(key, enabled == true, save ~= false)
end

function Settings.GetCRTIntensity(isSquad)
    local key = isSquad and "squad_crtIntensity" or "crtIntensity"
    local val = tonumber(Settings.Get(key, 1.0)) or 1.0
    if val < 0.2 then return 0.2 end
    if val > 1.0 then return 1.0 end
    return val
end

function Settings.SetCRTIntensity(isSquad, value, save)
    local key = isSquad and "squad_crtIntensity" or "crtIntensity"
    local val = tonumber(value) or 1.0
    if val < 0.2 then val = 0.2 end
    if val > 1.0 then val = 1.0 end
    return Settings.Set(key, val, save ~= false)
end

function Settings.IsStaticBackdropMode()
    return Settings.Get("staticBackdropPerformanceMode", false) == true
end

function Settings.SetStaticBackdropMode(enabled, save)
    return Settings.Set("staticBackdropPerformanceMode", enabled == true, save ~= false)
end

require "PsychopatzCore/UI/Conversation/PsychopatzConversationSettings_UI"

return Settings
