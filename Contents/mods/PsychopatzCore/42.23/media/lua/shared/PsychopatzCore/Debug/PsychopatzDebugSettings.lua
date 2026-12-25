-- Persisted registry for optional diagnostics owned by any mod.
-- The configured value is intentionally separate from the active value:
-- only an explicit ApplyConfigured call may change runtime-mutable settings.
local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local function compareSettingsDefinitions(left, right)
    if left.source ~= right.source then return tostring(left.source) < tostring(right.source) end
    if left.order ~= right.order then return (left.order or 0) < (right.order or 0) end
    if left.title ~= right.title then return tostring(left.title) < tostring(right.title) end
    return tostring(left.id) < tostring(right.id)
end
local function _sortAsc(a, b) return a < b end
PsychopatzCore = PsychopatzCore or {}

local Core = PsychopatzCore
local Settings = Core.DebugSettings or {}
Core.DebugSettings = Settings

local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
local Backend = require "PsychopatzCore/Storage/PsychopatzStorageBackend"

Settings.CONFIG_FILE = "debug_settings.json"
Settings.COMMAND = Settings.COMMAND or "SetDebugSetting"
Settings.APPLY_COMMAND = Settings.APPLY_COMMAND or "ApplyDebugSettings"
Settings.VERSION = 1
Settings.definitions = Settings.definitions or {}
Settings.configured = Settings.configured or {}
Settings.active = Settings.active or {}
Settings.loaded = Settings.loaded == true

local function trim(value)
    return string.match(tostring(value or ""), "^%s*(.-)%s*$") or ""
end

local function parseBoolean(value)
    value = string.lower(trim(value))
    return value == "true" or value == "1" or value == "yes"
        or value == "on"
end

local function validID(id)
    return id ~= "" and string.match(id, "^[%w_.%-]+$") ~= nil
end

local function defaultValue(definition)
    return definition.defaultEnabled == true or definition.default == true
end

local function sortedIDs(values)
    local ids = {}
    for id, _ in pairs(values or {}) do ids[#ids + 1] = tostring(id) end
    PC_Util.sort(ids, _sortAsc)
    return ids
end

local function invokeApply(definition, enabled, previous)
    if not definition.apply then return true end
    local ok, result = pcall(definition.apply, enabled, previous, definition)
    if not ok then return false, tostring(result) end
    if result == false then return false, "apply_rejected" end
    return true
end

local function readConfigured()
    local values = {}
    if not Backend.isAvailable() then return values, "storage_unavailable" end
    local payload, err = StoreManager.loadLocalJson("core", Settings.CONFIG_FILE)
    if type(payload) ~= "table" then
        return values, err or "file_not_found"
    end
    if tonumber(payload.schemaVersion) ~= Settings.VERSION
        or type(payload.settings) ~= "table"
    then
        return values, "schema_version_mismatch"
    end
    for id, raw in pairs(payload.settings) do
        local cleanId = trim(id)
        if validID(cleanId) then
            values[cleanId] = type(raw) == "boolean" and raw or parseBoolean(raw)
        end
    end
    return values
end

function Settings.Load()
    if Settings.loaded then return true end
    local values = readConfigured()
    Settings.configured = values or {}
    Settings.active = {}
    for id, value in pairs(Settings.configured) do
        Settings.active[id] = value == true
    end
    Settings.loaded = true
    return true
end

-- Explicitly re-read the file without touching active values. The UI can then
-- call ApplyConfigured to make runtime-mutable settings take effect once.
function Settings.Reload()
    Settings.Load()
    local values, reason = readConfigured()
    if reason == "storage_unavailable" then return false, reason end
    values = values or {}
    for id, definition in pairs(Settings.definitions) do
        if values[id] == nil then values[id] = definition.defaultEnabled == true end
    end
    Settings.configured = values
    return true, reason
end

function Settings.Register(definition)
    if type(definition) ~= "table" then return false, "definition_required" end
    local id = trim(definition.id)
    if not validID(id) then return false, "invalid_id" end

    Settings.Load()
    local registered = {
        id = id,
        source = trim(definition.source) ~= ""
            and trim(definition.source) or "PsychopatzCore",
        title = trim(definition.title) ~= ""
            and trim(definition.title) or id,
        description = trim(definition.description),
        order = tonumber(definition.order) or 1000,
        defaultEnabled = defaultValue(definition),
        runtimeMutable = definition.runtimeMutable == true,
        apply = type(definition.apply) == "function" and definition.apply or nil,
    }
    Settings.definitions[id] = registered
    if Settings.configured[id] == nil then
        Settings.configured[id] = registered.defaultEnabled
    end
    if Settings.active[id] == nil then
        Settings.active[id] = Settings.configured[id] == true
    end
    local applied, reason = invokeApply(registered, Settings.active[id], nil)
    if not applied and print then
        print("[PsychopatzCore.DebugSettings] initial_apply_failed setting="
            .. id .. " reason=" .. tostring(reason))
    end
    return registered
end

function Settings.GetDefinition(id)
    return Settings.definitions[trim(id)]
end

function Settings.GetDefinitions()
    local output = {}
    for _, id in ipairs(sortedIDs(Settings.definitions)) do
        output[#output + 1] = Settings.definitions[id]
    end
    PC_Util.sort(output, compareSettingsDefinitions)
    return output
end

function Settings.IsEnabled(id)
    id = trim(id)
    return Settings.definitions[id] ~= nil and Settings.active[id] == true
end

function Settings.IsRuntimeMutable(id)
    local definition = Settings.definitions[trim(id)]
    return definition and definition.runtimeMutable == true or false
end

function Settings.GetConfigured(id)
    id = trim(id)
    local value = Settings.configured[id]
    if value ~= nil then return value == true end
    local definition = Settings.definitions[id]
    return definition and definition.defaultEnabled == true or false
end

function Settings.IsPendingRestart(id)
    id = trim(id)
    return not Settings.IsRuntimeMutable(id)
        and Settings.GetConfigured(id) ~= Settings.IsEnabled(id)
end

function Settings.IsPendingApply(id)
    id = trim(id)
    return Settings.IsRuntimeMutable(id)
        and Settings.GetConfigured(id) ~= Settings.IsEnabled(id)
end

function Settings.Save()
    if not Backend.isAvailable() then return false, "storage_unavailable" end
    local serialized = {}
    for _, id in ipairs(sortedIDs(Settings.configured)) do
        serialized[id] = Settings.configured[id] == true
    end
    local ok, reason = StoreManager.saveLocalJson("core", Settings.CONFIG_FILE, {
        schemaVersion = Settings.VERSION,
        settings = serialized,
    })
    if not ok then return false, tostring(reason or "write_failed") end
    return true
end

-- Applies only settings explicitly marked runtimeMutable. Non-mutable settings
-- stay active until restart, which keeps lifecycle-heavy instrumentation safe.
function Settings.ApplyConfigured()
    Settings.Load()
    local changes, report = {}, {
        applied = {}, pendingRestart = {}, failed = {},
    }
    for _, definition in ipairs(Settings.GetDefinitions()) do
        local desired = Settings.GetConfigured(definition.id)
        local current = Settings.IsEnabled(definition.id)
        if definition.runtimeMutable then
            if desired ~= current then
                changes[#changes + 1] = {
                    definition = definition,
                    desired = desired,
                    previous = current,
                }
            end
        elseif desired ~= current then
            report.pendingRestart[#report.pendingRestart + 1] = definition.id
        end
    end

    local applied = {}
    for index = 1, #changes do
        local change = changes[index]
        Settings.active[change.definition.id] = change.desired
        local ok, reason = invokeApply(
            change.definition, change.desired, change.previous)
        if not ok then
            Settings.active[change.definition.id] = change.previous
            invokeApply(change.definition, change.previous, change.desired)
            for rollback = #applied, 1, -1 do
                local prior = applied[rollback]
                Settings.active[prior.definition.id] = prior.previous
                invokeApply(prior.definition, prior.previous, prior.desired)
            end
            report.failed[#report.failed + 1] = {
                id = change.definition.id, reason = reason,
            }
            return false, report
        end
        applied[#applied + 1] = change
        report.applied[#report.applied + 1] = change.definition.id
    end
    return true, report
end

function Settings.Set(id, enabled, save)
    id = trim(id)
    if not Settings.definitions[id] then return false, "unknown_setting" end
    local previous = Settings.configured[id]
    Settings.configured[id] = enabled == true
    if save ~= false then
        local ok, reason = Settings.Save()
        if not ok then
            Settings.configured[id] = previous
            return false, reason
        end
    end
    return true, Settings.configured[id]
end

function Settings.Reset(save)
    Settings.Load()
    for id, definition in pairs(Settings.definitions) do
        Settings.configured[id] = definition.defaultEnabled == true
    end
    if save ~= false then return Settings.Save() end
    return true
end

function Settings.GetStatus()
    local enabled, pendingApply, pendingRestart = 0, 0, 0
    local definitions = Settings.GetDefinitions()
    for _, definition in ipairs(definitions) do
        if Settings.IsEnabled(definition.id) then enabled = enabled + 1 end
        if Settings.IsPendingApply(definition.id) then pendingApply = pendingApply + 1 end
        if Settings.IsPendingRestart(definition.id) then pendingRestart = pendingRestart + 1 end
    end
    return {
        registered = #definitions,
        enabled = enabled,
        pendingApply = pendingApply,
        pendingRestart = pendingRestart,
    }
end

Settings.Load()

return Settings
