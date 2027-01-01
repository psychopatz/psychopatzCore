-- Single canonical client settings authority for PsychopatzCore Animated Faces.
-- Persists via PsychopatzCore.Settings ("Facial") and exposes one unified set of
-- toggles in native Build 42 Game Options -> Mods -> Psychopatz Core -> Animated Faces
-- as well as PsychopatzCore.InGameSettings ("PsychopatzFacial") & DebugHub.
-- 100% pure Lua / Kahlua2-safe (zero split stores, headless-test safe).

require "PsychopatzCore/Settings/PsychopatzSettings"
pcall(require, "PZAPI/ModOptions")

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.FacialSettings = rawget(PsychopatzCore, "FacialSettings") or {}

local FacialSettings = PsychopatzCore.FacialSettings
local Settings = PsychopatzCore.Settings
local CoreTranslation = PsychopatzCore.Translation

FacialSettings.VERSION = 1
FacialSettings.MOD_OPTIONS_ID = "PsychopatzCore"

FacialSettings.defaults = FacialSettings.defaults or {
    enabled = true,
    portraitFaces = true,
    worldNpcFaces = true,
    playerFace = true,
}

FacialSettings.store = FacialSettings.store or Settings.Open("Facial", {
    fileName = "PsychopatzCore_Facial.txt",
    defaults = FacialSettings.defaults,
})

local OPTION_DEFS = {
    {
        key = "enabled",
        modOptionId = "PC_FacialEnabled",
        labelKey = "UI_PsychopatzCore_Facial_EnableMaster",
        labelFallback = "Enable Animated Faces (Master)",
        tooltipKey = "UI_PsychopatzCore_Facial_EnableMasterTooltip",
        tooltipFallback = "Master switch for all PsychopatzCore animated facial expressions, blinking, and lip-sync.",
    },
    {
        key = "portraitFaces",
        modOptionId = "PC_FacialPortraits",
        labelKey = "UI_PsychopatzCore_Facial_EnablePortraits",
        labelFallback = "Animated Portrait & Squad Faces",
        tooltipKey = "UI_PsychopatzCore_Facial_EnablePortraitsTooltip",
        tooltipFallback = "Animate blinking, feelings, reflexes, and lip-sync on Conversation, Trade, and Squad portraits.",
    },
    {
        key = "worldNpcFaces",
        modOptionId = "PC_FacialWorldNPCs",
        labelKey = "UI_PsychopatzCore_Facial_EnableWorldNPCs",
        labelFallback = "Animated Mod NPC 3D Faces",
        tooltipKey = "UI_PsychopatzCore_Facial_EnableWorldNPCsTooltip",
        tooltipFallback = "Animate 3D world faces strictly on registered Psychopatz mod NPCs (never affects vanilla zombies or third-party NPC mods).",
    },
    {
        key = "playerFace",
        modOptionId = "PC_FacialPlayer",
        labelKey = "UI_PsychopatzCore_Facial_EnablePlayer",
        labelFallback = "Animated Local Player 3D Face",
        tooltipKey = "UI_PsychopatzCore_Facial_EnablePlayerTooltip",
        tooltipFallback = "Animate your player character's 3D world face (automatically yields if SpongieAnimatedFaces is active).",
    },
}

local function tr(key, fallback)
    if CoreTranslation and type(CoreTranslation.GetKey) == "function" then
        local val = CoreTranslation.GetKey(key, fallback)
        if val and val ~= "" and val ~= key then return val end
    end
    local value = type(getText) == "function" and getText(key) or nil
    if value and value ~= "" and value ~= key then return value end
    return fallback or key
end

local function notifyFacialRuntime()
    local perf = PsychopatzCore and PsychopatzCore.Performance or nil
    local facial = perf and perf.Facial or nil
    if facial and type(facial.ReconcileSettings) == "function" then
        pcall(facial.ReconcileSettings)
    end
end

function FacialSettings.EnsureLoaded()
    if not FacialSettings.store.loaded then
        FacialSettings.store:Load()
    end
    return FacialSettings.store
end

function FacialSettings.Get(key, fallback)
    FacialSettings.EnsureLoaded()
    local defaultValue = FacialSettings.defaults[key]
    if defaultValue == nil then defaultValue = fallback end
    return FacialSettings.store:Get(key, defaultValue)
end

local function syncModOptionValue(key, value)
    local modOptions = PZAPI and PZAPI.ModOptions or nil
    local options = modOptions and type(modOptions.getOptions) == "function"
        and modOptions:getOptions(FacialSettings.MOD_OPTIONS_ID) or nil
    if not options or type(options.getOption) ~= "function" then return end
    for i = 1, #OPTION_DEFS do
        local def = OPTION_DEFS[i]
        if def.key == key then
            local opt = options:getOption(def.modOptionId)
            if opt and type(opt.setValue) == "function" and opt:getValue() ~= (value == true) then
                pcall(opt.setValue, opt, value == true)
            end
            return
        end
    end
end

function FacialSettings.Set(key, value, save)
    FacialSettings.EnsureLoaded()
    local boolVal = value == true
    FacialSettings.store:Set(key, boolVal, save ~= false)
    syncModOptionValue(key, boolVal)
    notifyFacialRuntime()
    return boolVal
end

function FacialSettings.IsEnabled()
    return FacialSettings.Get("enabled", true) == true
end

function FacialSettings.IsPortraitFacesEnabled()
    return FacialSettings.IsEnabled() and FacialSettings.Get("portraitFaces", true) == true
end

function FacialSettings.IsWorldNPCFacesEnabled()
    return FacialSettings.IsEnabled() and FacialSettings.Get("worldNpcFaces", true) == true
end

function FacialSettings.IsPlayerFaceEnabled()
    return FacialSettings.IsEnabled() and FacialSettings.Get("playerFace", true) == true
end

function FacialSettings.GetSummary()
    return {
        enabled = FacialSettings.IsEnabled(),
        portraitFaces = FacialSettings.Get("portraitFaces", true) == true,
        worldNpcFaces = FacialSettings.Get("worldNpcFaces", true) == true,
        playerFace = FacialSettings.Get("playerFace", true) == true,
    }
end

local function applyOptionFromNative(def, value)
    FacialSettings.EnsureLoaded()
    FacialSettings.store:Set(def.key, value == true, true)
    notifyFacialRuntime()
end

local function makeNativeChangeHandler(def)
    return function(_, value)
        applyOptionFromNative(def, value)
    end
end

-- Attach cleanly to Game Options -> Mods -> Psychopatz Core -> Animated Faces.
function FacialSettings.RegisterNativeModOptions()
    local modOptions = PZAPI and PZAPI.ModOptions or nil
    if not modOptions then return false end
    local options = type(modOptions.getOptions) == "function"
        and modOptions:getOptions(FacialSettings.MOD_OPTIONS_ID) or nil
    if not options and type(modOptions.create) == "function" then
        options = modOptions:create(
            FacialSettings.MOD_OPTIONS_ID,
            tr("UI_PsychopatzCore_SettingsTitle", "Psychopatz Core")
        )
    end
    if not options or options._psychopatzFacialRegistered then
        return options ~= nil
    end

    if type(options.addSeparator) == "function" and options._psychopatzCoreKeybindTitleAdded then
        options:addSeparator()
    end
    if type(options.addTitle) == "function" then
        options:addTitle(tr("UI_PsychopatzCore_Facial_SectionTitle", "Animated Faces"))
    end

    FacialSettings.EnsureLoaded()
    for i = 1, #OPTION_DEFS do
        local def = OPTION_DEFS[i]
        local existing = type(options.getOption) == "function" and options:getOption(def.modOptionId) or nil
        if not existing and type(options.addTickBox) == "function" then
            local opt = options:addTickBox(
                def.modOptionId,
                tr(def.labelKey, def.labelFallback),
                FacialSettings.Get(def.key, true) == true,
                tr(def.tooltipKey, def.tooltipFallback)
            )
            if opt then
                opt.onChangeApply = makeNativeChangeHandler(def)
            end
        end
    end

    local inheritedApply = options.apply
    function options:apply()
        if type(inheritedApply) == "function" then
            inheritedApply(self)
        end
        for i = 1, #OPTION_DEFS do
            local def = OPTION_DEFS[i]
            local opt = type(self.getOption) == "function" and self:getOption(def.modOptionId) or nil
            if opt and type(opt.getValue) == "function" then
                FacialSettings.store:Set(def.key, opt:getValue() == true, true)
            end
        end
        notifyFacialRuntime()
    end

    options._psychopatzFacialRegistered = true
    FacialSettings.Options = options
    return true
end

FacialSettings.RegisterNativeModOptions()

-- Optional In-Game Settings & DebugHub registration (safe no-op in headless tests).
local function ensureInGameSettings()
    if FacialSettings.inGameRegistered then return true end
    local igs = PsychopatzCore and PsychopatzCore.InGameSettings or nil
    if not igs or type(igs.Register) ~= "function" then return false end
    local controls = {}
    for i = 1, #OPTION_DEFS do
        local def = OPTION_DEFS[i]
        controls[#controls + 1] = {
            id = def.key,
            key = def.key,
            type = "boolean",
            label = tr(def.labelKey, def.labelFallback),
            description = tr(def.tooltipKey, def.tooltipFallback),
            get = function() return FacialSettings.Get(def.key, true) == true end,
            set = function(val) FacialSettings.Set(def.key, val == true, true) end,
        }
    end
    igs.Register({
        id = "PsychopatzFacial",
        title = tr("UI_PsychopatzCore_Facial_SettingsTitle", "Animated Faces"),
        store = FacialSettings.store,
        controls = controls,
        window = {
            scrollableSections = true,
            width = 560,
            height = 310,
            minWidth = 440,
            minHeight = 250,
            maxWidth = 760,
            maxHeight = 460,
        },
    })
    FacialSettings.inGameRegistered = true
    return true
end

ensureInGameSettings()

function FacialSettings.Open()
    ensureInGameSettings()
    return PsychopatzCore.InGameSettings
        and PsychopatzCore.InGameSettings.Open("PsychopatzFacial")
        or nil
end

function FacialSettings.Toggle()
    ensureInGameSettings()
    return PsychopatzCore.InGameSettings
        and PsychopatzCore.InGameSettings.Toggle("PsychopatzFacial")
        or nil
end

if PsychopatzCore.DebugHub and not FacialSettings.debugHubRegistered then
    PsychopatzCore.DebugHub.RegisterTool({
        id = "psychopatz.facialSettings",
        source = "Psychopatz Core",
        order = 122,
        title = tr("UI_PsychopatzCore_Facial_SettingsTitle", "Animated Faces"),
        description = tr(
            "UI_PsychopatzCore_Facial_SettingsDescription",
            "Configure animated facial expressions for Portraits, Mod NPCs, and Local Player."
        ),
        available = function() return FacialSettings.Toggle ~= nil end,
        action = function() FacialSettings.Toggle() end,
    })
    FacialSettings.debugHubRegistered = true
end

return FacialSettings
