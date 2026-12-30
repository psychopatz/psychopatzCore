require "PsychopatzCore/Settings/PsychopatzSettings"
require "PsychopatzCore/UI/PsychopatzSettingsWindow"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Audio = rawget(PsychopatzCore, "Audio") or {}

local Audio = PsychopatzCore.Audio
local Settings = PsychopatzCore.Settings
local CoreTranslation = PsychopatzCore.Translation

Audio.defaults = Audio.defaults or {
    playerSpeechTTS = false,
    npcVoicesEnabled = true,
    portraitVoicesEnabled = true,
    radioSquelchEnabled = true,
    respectDeafTrait = true,
}

Audio.store = Audio.store or Settings.Open("Audio", {
    fileName = "PsychopatzCore_Audio.txt",
    defaults = Audio.defaults,
})

function Audio.EnsureSettingsLoaded()
    if not Audio.store.loaded then Audio.store:Load() end
    return Audio.store
end

function Audio.Get(key, fallback)
    Audio.EnsureSettingsLoaded()
    local defaultValue = Audio.defaults[key]
    if defaultValue == nil then defaultValue = fallback end
    return Audio.store:Get(key, defaultValue)
end

function Audio.Set(key, value, save)
    Audio.EnsureSettingsLoaded()
    return Audio.store:Set(key, value, save ~= false)
end

function Audio.IsPlayerSpeechEnabled()
    return Audio.Get("playerSpeechTTS", false) == true
end

function Audio.IsNPCVoicesEnabled()
    return Audio.Get("npcVoicesEnabled", true) == true
end

function Audio.IsPortraitVoicesEnabled()
    return Audio.Get("portraitVoicesEnabled", true) == true
end

function Audio.IsRadioSquelchEnabled()
    return Audio.Get("radioSquelchEnabled", true) == true
end

function Audio.ShouldRespectDeafTrait()
    return Audio.Get("respectDeafTrait", true) == true
end

local function tr(key, fallback)
    if CoreTranslation and CoreTranslation.GetKey then
        return CoreTranslation.GetKey(key, fallback)
    end
    local value = getText and getText(key) or nil
    if value and value ~= "" and value ~= key then return value end
    return fallback or key
end

if PsychopatzCore.InGameSettings and not Audio.settingsRegistered then
    PsychopatzCore.InGameSettings.Register({
        id = "PsychopatzAudio",
        title = tr("UI_PsychopatzCore_AudioSettingsTitle", "Sounds"),
        store = Audio.store,
        controls = {
            {
                id = "npcVoicesEnabled",
                key = "npcVoicesEnabled",
                type = "boolean",
                label = tr(
                    "UI_PsychopatzCore_SettingNPCVoices",
                    "Enable NPC voices"
                ),
            },
            {
                id = "portraitVoicesEnabled",
                key = "portraitVoicesEnabled",
                type = "boolean",
                label = tr(
                    "UI_PsychopatzCore_SettingPortraitVoices",
                    "Enable portrait & radio voices"
                ),
            },
            {
                id = "radioSquelchEnabled",
                key = "radioSquelchEnabled",
                type = "boolean",
                label = tr(
                    "UI_PsychopatzCore_SettingRadioSquelch",
                    "Play radio squelch on remote calls"
                ),
            },
            {
                id = "respectDeafTrait",
                key = "respectDeafTrait",
                type = "boolean",
                label = tr(
                    "UI_PsychopatzCore_SettingRespectDeafTrait",
                    "Mute NPC voices when player has Deaf trait"
                ),
            },
            {
                id = "playerSpeechTTS",
                key = "playerSpeechTTS",
                type = "boolean",
                label = tr(
                    "UI_PsychopatzCore_SettingPlayerSpeechTTS",
                    "Speak player dialogue with TTS"
                ),
            },
        },
        window = {
            width = 560,
            height = 250,
            minWidth = 440,
            minHeight = 220,
            maxWidth = 760,
            maxHeight = 360,
        },
    })
    Audio.settingsRegistered = true
end

function Audio.OpenSettings()
    return PsychopatzCore.InGameSettings
        and PsychopatzCore.InGameSettings.Open("PsychopatzAudio")
        or nil
end

function Audio.ToggleSettings()
    return PsychopatzCore.InGameSettings
        and PsychopatzCore.InGameSettings.Toggle("PsychopatzAudio")
        or nil
end

return Audio
