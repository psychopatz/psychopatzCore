PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Keybinds = rawget(PsychopatzCore, "Keybinds") or {}

local Keybinds = PsychopatzCore.Keybinds
local Translation = PsychopatzCore.Translation

local function tr(key, fallback)
    return Translation and Translation.GetKey
        and Translation.GetKey(key, fallback)
        or fallback or key
end

Keybinds.TYPE_PRESS = Keybinds.TYPE_PRESS or "press"
Keybinds.TYPE_LONG_PRESS = Keybinds.TYPE_LONG_PRESS or "longpress"
Keybinds.TYPE_TAP_LONG_PRESS = Keybinds.TYPE_TAP_LONG_PRESS
    or "tap_longpress"
Keybinds.DEFAULT_LONG_PRESS_MS = Keybinds.DEFAULT_LONG_PRESS_MS or 500
Keybinds.bindings = Keybinds.bindings or {}

-- PZAPI owns the native Options > Mods presentation and persistence.
pcall(require, "PZAPI/ModOptions")

local OPTIONS_ID = "PsychopatzCore"

local function resolveKeyCode(value)
    if type(value) == "number" then
        return math.floor(value)
    end
    if type(value) == "string" and getKeyCode then
        return tonumber(getKeyCode(value)) or 0
    end
    return 0
end

local function settingsOptions()
    local modOptions = PZAPI and PZAPI.ModOptions
    if not modOptions then return nil end

    local options = modOptions.getOptions
        and modOptions:getOptions(OPTIONS_ID)
        or nil
    if not options and modOptions.create then
        options = modOptions:create(OPTIONS_ID,
            tr("UI_PsychopatzCore_SettingsTitle", "Psychopatz Core"))
    end
    if not options then return nil end

    if not options._psychopatzCoreKeybindTitleAdded
        and options.addTitle then
        options:addTitle(tr("UI_PsychopatzCore_KeybindingsSection", "Key Bindings"))
        options._psychopatzCoreKeybindTitleAdded = true
    end
    return options
end

local function createOption(definition)
    if definition.exposeInOptions == false then return nil end

    local options = settingsOptions()
    if not options then return nil end

    local option = options.getOption
        and options:getOption(definition.id)
        or nil
    if option then return option end
    if not options.addKeyBind then return nil end

    return options:addKeyBind(
        definition.id,
        definition.label or definition.id,
        definition.defaultKey,
        definition.tooltip
    )
end

local function bindingFrom(value)
    if type(value) == "table" then return value end
    return Keybinds.bindings[tostring(value or "")]
end

local function migrateDeprecatedBinding(binding, shouldSave)
    if type(binding) ~= "table" or not binding.option then return false end
    local deprecatedCode = tonumber(binding.deprecatedDefaultKey) or 0
    local defaultCode = tonumber(binding.defaultKey) or 0
    if deprecatedCode <= 0 or defaultCode <= 0 or defaultCode == deprecatedCode then
        return false
    end
    if type(binding.option.getValue) ~= "function" then return false end
    local okGet, savedVal = pcall(binding.option.getValue, binding.option)
    if not okGet or tonumber(savedVal) ~= deprecatedCode then return false end
    if type(binding.option.setValue) == "function" then
        pcall(binding.option.setValue, binding.option, defaultCode)
    end
    if binding.option.defaultkey ~= nil then
        binding.option.defaultkey = defaultCode
    end
    if shouldSave ~= false and PZAPI and PZAPI.ModOptions
        and type(PZAPI.ModOptions.save) == "function"
    then
        pcall(PZAPI.ModOptions.save, PZAPI.ModOptions)
    end
    return true
end

local function migrateAllDeprecatedBindings()
    local migratedAny = false
    for _, binding in pairs(Keybinds.bindings) do
        if migrateDeprecatedBinding(binding, false) then
            migratedAny = true
        end
    end
    if migratedAny and PZAPI and PZAPI.ModOptions
        and type(PZAPI.ModOptions.save) == "function"
    then
        pcall(PZAPI.ModOptions.save, PZAPI.ModOptions)
    end
    return migratedAny
end

local function keyCodeFor(binding)
    if not binding then return 0 end
    if binding.option and binding.option.getValue then
        local value = tonumber(binding.option:getValue()) or 0
        if value > 0 and value == (tonumber(binding.deprecatedDefaultKey) or 0)
            and (tonumber(binding.defaultKey) or 0) > 0
            and value ~= tonumber(binding.defaultKey)
        then
            migrateDeprecatedBinding(binding, true)
            value = tonumber(binding.option:getValue()) or tonumber(binding.defaultKey) or 0
        end
        return value
    end
    return tonumber(binding.defaultKey) or 0
end

local function readNumericKeyState(functionName, key)
    if key <= 0 then return false end

    -- Build 42 exposes numeric overloads for the global helpers.  Prefer
    -- those because they retain GameKeyboard's text-entry/UI suppression.
    local globalFunction = rawget(_G, functionName)
    if type(globalFunction) == "function" then
        local ok, value = pcall(globalFunction, key)
        -- Multiplayer's chat/text layer can deliberately make the global
        -- helper report false while the physical key is still down.  Let the
        -- raw Keyboard API below confirm that state instead of treating a
        -- successful false result as final.
        if ok and value == true then return true end
    end

    -- Keep a raw Keyboard fallback for runtimes where the global overload is
    -- unavailable.  This is also the API used by the vanilla UI code for
    -- numeric modifier/key checks.
    local keyboard = rawget(_G, "Keyboard")
    local keyboardFunction = keyboard and keyboard[functionName]
    if type(keyboardFunction) ~= "function" then return false end
    local ok, value = pcall(keyboardFunction, key)
    return ok and value == true
end

local function isKeyDown(key)
    return readNumericKeyState("isKeyDown", key)
end

local function isKeyPressed(key)
    return readNumericKeyState("isKeyPressed", key)
end

local function nowMs()
    if getTimeInMillis then
        return tonumber(getTimeInMillis()) or 0
    end
    return 0
end

local function isEnabled(binding)
    if type(binding.isEnabled) ~= "function" then return true end
    local ok, enabled = pcall(binding.isEnabled, binding)
    return ok and enabled == true
end

local function invokeCallback(binding, callbackName)
    local callback = binding[callbackName]
    if type(callback) ~= "function" then return end
    local ok, reason = pcall(callback, binding)
    if not ok and print then
        print("[PsychopatzCore.Keybinds] " .. tostring(binding.id)
            .. " " .. tostring(callbackName) .. " failed: " .. tostring(reason))
    end
end

local function invoke(binding)
    invokeCallback(binding, "onTrigger")
end

local function resetLongPressState(binding, key)
    local state = binding.state or {}
    binding.state = state
    state.key = key
    state.startedAt = nil
    state.triggered = false
    return state
end

local function processLongPress(binding, key)
    local state = binding.state
    if not state or state.key ~= key then
        state = resetLongPressState(binding, key)
    end

    if key <= 0 or not isKeyDown(key) then
        state.startedAt = nil
        state.triggered = false
        return
    end

    if not state.startedAt then
        state.startedAt = nowMs()
    end

    local threshold = math.max(
        1,
        tonumber(binding.longPressMs) or Keybinds.DEFAULT_LONG_PRESS_MS
    )
    if not state.triggered and nowMs() - state.startedAt >= threshold then
        state.triggered = true
        invoke(binding)
    end
end

local function processTapLongPress(binding, key)
    local state = binding.state
    if not state or state.key ~= key then
        state = resetLongPressState(binding, key)
    end

    if key <= 0 then
        state.startedAt = nil
        state.triggered = false
        return
    end

    if isKeyDown(key) then
        if not state.startedAt then
            state.startedAt = nowMs()
        end

        local threshold = math.max(
            1,
            tonumber(binding.longPressMs) or Keybinds.DEFAULT_LONG_PRESS_MS
        )
        if not state.triggered and nowMs() - state.startedAt >= threshold then
            state.triggered = true
            invokeCallback(binding, "onLongPress")
        end
        return
    end

    if state.startedAt and not state.triggered then
        invokeCallback(binding, "onTap")
    end
    state.startedAt = nil
    state.triggered = false
end

function Keybinds.Register(definition)
    if type(definition) ~= "table" then return false end

    local id = tostring(definition.id or "")
    if id == "" then return false end
    local tapLongPress = definition.type == Keybinds.TYPE_TAP_LONG_PRESS
    if definition.type ~= Keybinds.TYPE_PRESS
        and definition.type ~= Keybinds.TYPE_LONG_PRESS
        and not tapLongPress then
        return false
    end
    if tapLongPress then
        if type(definition.onTap) ~= "function"
            or type(definition.onLongPress) ~= "function"
        then
            return false
        end
    elseif type(definition.onTrigger) ~= "function" then
        return false
    end

    definition.id = id
    definition.defaultKey = resolveKeyCode(
        definition.defaultKey or definition.key
    )
    definition.deprecatedDefaultKey = definition.deprecatedDefaultKey ~= nil
        and resolveKeyCode(definition.deprecatedDefaultKey) or 0
    definition.longPressMs = math.max(
        1,
        tonumber(definition.longPressMs) or Keybinds.DEFAULT_LONG_PRESS_MS
    )
    definition.option = createOption(definition)
    -- Migrate retired default keybinds persisted in ModOptions.ini
    -- (e.g. V=47 -> SLASH=53) so existing saves don't stay stuck on
    -- a retired default key.
    migrateDeprecatedBinding(definition, true)

    local existing = Keybinds.bindings[id]
    if existing then
        existing.type = definition.type
        existing.label = definition.label or existing.label or id
        existing.tooltip = definition.tooltip or existing.tooltip
        existing.defaultKey = definition.defaultKey
        existing.deprecatedDefaultKey = definition.deprecatedDefaultKey
        existing.longPressMs = definition.longPressMs
        existing.onTrigger = definition.onTrigger
        existing.onTap = definition.onTap
        existing.onLongPress = definition.onLongPress
        existing.isEnabled = definition.isEnabled
        existing.exposeInOptions = definition.exposeInOptions
        existing.option = definition.exposeInOptions == false
            and nil or definition.option or existing.option
        migrateDeprecatedBinding(existing, true)
        return existing
    end

    definition.state = {}
    Keybinds.bindings[id] = definition
    return definition
end

function Keybinds.RegisterPress(definition)
    if type(definition) ~= "table" then return false end
    local copy = {}
    for key, value in pairs(definition) do copy[key] = value end
    copy.type = Keybinds.TYPE_PRESS
    return Keybinds.Register(copy)
end

function Keybinds.RegisterLongPress(definition)
    if type(definition) ~= "table" then return false end
    local copy = {}
    for key, value in pairs(definition) do copy[key] = value end
    copy.type = Keybinds.TYPE_LONG_PRESS
    return Keybinds.Register(copy)
end

function Keybinds.RegisterTapLongPress(definition)
    if type(definition) ~= "table" then return false end
    local copy = {}
    for key, value in pairs(definition) do copy[key] = value end
    copy.type = Keybinds.TYPE_TAP_LONG_PRESS
    return Keybinds.Register(copy)
end

function Keybinds.Unregister(id)
    id = tostring(id or "")
    if not Keybinds.bindings[id] then return false end
    Keybinds.bindings[id] = nil
    return true
end

function Keybinds.Get(id)
    return bindingFrom(id)
end

function Keybinds.GetKeyCode(value)
    return keyCodeFor(bindingFrom(value))
end

function Keybinds.IsDown(value)
    return isKeyDown(Keybinds.GetKeyCode(value))
end

function Keybinds.IsPressed(value)
    return isKeyPressed(Keybinds.GetKeyCode(value))
end

function Keybinds.OnTick()
    for _, binding in pairs(Keybinds.bindings) do
        local key = keyCodeFor(binding)
        if not isEnabled(binding) then
            if binding.type == Keybinds.TYPE_LONG_PRESS
                or binding.type == Keybinds.TYPE_TAP_LONG_PRESS
            then
                resetLongPressState(binding, key)
            end
        elseif binding.type == Keybinds.TYPE_PRESS then
            if isKeyPressed(key) then invoke(binding) end
        elseif binding.type == Keybinds.TYPE_LONG_PRESS then
            processLongPress(binding, key)
        elseif binding.type == Keybinds.TYPE_TAP_LONG_PRESS then
            processTapLongPress(binding, key)
        end
    end
end

local function ensureModOptionsLoadHook()
    local modOptions = PZAPI and PZAPI.ModOptions
    if not modOptions or type(modOptions.load) ~= "function" then return end
    if modOptions._psychopatzKeybindsLoadWrapped then return end
    local originalLoad = modOptions.load
    modOptions.load = function(self, ...)
        local res = originalLoad(self, ...)
        migrateAllDeprecatedBindings()
        return res
    end
    modOptions._psychopatzKeybindsLoadWrapped = true
end

local function loadOptions()
    ensureModOptionsLoadHook()
    if Keybinds._optionsLoaded then
        migrateAllDeprecatedBindings()
        return
    end
    local modOptions = PZAPI and PZAPI.ModOptions
    if modOptions and modOptions.load then
        pcall(function() modOptions:load() end)
    end
    migrateAllDeprecatedBindings()
    Keybinds._optionsLoaded = true
end

function Keybinds.Install()
    ensureModOptionsLoadHook()
    if not Keybinds._tickHookRegistered then
        local tickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
        if not tickBus then
            local mod = require "PsychopatzCore/Events/PC_TickBus"
            tickBus = (PsychopatzCore and PsychopatzCore.TickBus) or (type(mod) == "table" and mod.TickBus) or nil
        end
        if tickBus and type(tickBus.Subscribe) == "function" then
            tickBus.Subscribe("pc.keybinds", Keybinds.OnTick, { priority = 20 })
            Keybinds._tickHookRegistered = true
        end
    end
    if Events and Events.OnGameBoot and not Keybinds._optionsLoadHookRegistered then
        Events.OnGameBoot.Add(loadOptions)
        Keybinds._optionsLoadHookRegistered = true
    end
end

function Keybinds.Uninstall()
    if Keybinds._tickHookRegistered then
        local tickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
        if not tickBus then
            local mod = require "PsychopatzCore/Events/PC_TickBus"
            tickBus = (PsychopatzCore and PsychopatzCore.TickBus) or (type(mod) == "table" and mod.TickBus) or nil
        end
        if tickBus and type(tickBus.Unsubscribe) == "function"
            and tickBus.Has and tickBus.Has("pc.keybinds")
        then
            tickBus.Unsubscribe("pc.keybinds")
        end
        Keybinds._tickHookRegistered = false
    end
    if Events and Events.OnGameBoot and Keybinds._optionsLoadHookRegistered then
        if Events.OnGameBoot.Remove then
            Events.OnGameBoot.Remove(loadOptions)
        end
        Keybinds._optionsLoadHookRegistered = false
    end
end

Keybinds.Install()

return Keybinds
