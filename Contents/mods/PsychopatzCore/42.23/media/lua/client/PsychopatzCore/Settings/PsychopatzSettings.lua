-- Client-side local settings framework backed by PsychopatzCore ModStorage JSON.
-- Stores each settings namespace under local/core/settings/<namespace>.json.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Settings = PsychopatzCore.Settings or {}

local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
local Backend = require "PsychopatzCore/Storage/PsychopatzStorageBackend"

local Settings = PsychopatzCore.Settings
Settings.SCHEMA_VERSION = 1
Settings.stores = Settings.stores or {}

local Store = Settings.Store or {}
Store.__index = Store
Settings.Store = Store

local function normalizeSlug(value)
    local slug = string.lower(tostring(value or "default"))
    slug = string.gsub(slug, "^psychopatzcore_", "")
    slug = string.gsub(slug, "%.txt$", "")
    slug = string.gsub(slug, "%.json$", "")
    slug = string.gsub(slug, "[^%w_%-]", "_")
    return slug ~= "" and slug or "default"
end

local function copyDefaults(defaults)
    local values = {}
    for key, value in pairs(defaults or {}) do
        values[key] = value
    end
    values.windows = {}
    return values
end

local function coerceValue(raw, defaultValue)
    if type(defaultValue) == "boolean" then
        if type(raw) == "boolean" then return raw end
        return raw == "true" or raw == 1
    end
    if type(defaultValue) == "number" then
        return tonumber(raw) or defaultValue
    end
    return tostring(raw or defaultValue)
end

local function sanitizeWindow(raw)
    if type(raw) ~= "table" then return nil end
    local x, y = tonumber(raw.x), tonumber(raw.y)
    local w, h = tonumber(raw.w), tonumber(raw.h)
    if not x or not y or not w or not h then return nil end
    local state = {
        x = math.floor(x),
        y = math.floor(y),
        w = math.floor(w),
        h = math.floor(h),
    }
    if type(raw.pin) == "boolean" then state.pin = raw.pin end
    if type(raw.collapsed) == "boolean" then state.collapsed = raw.collapsed end
    if type(raw.widgetDetached) == "boolean" then state.widgetDetached = raw.widgetDetached end
    return state
end

function Store:Reset(save)
    local defaults = copyDefaults(self.defaults)
    self.values = self.values or {}
    for key, _ in pairs(self.values) do self.values[key] = nil end
    for key, value in pairs(defaults) do self.values[key] = value end
    if save == true then self:Save() end
    return self.values
end

function Store:Get(key, fallback)
    if not self.values then return fallback end
    local value = self.values[key]
    if value == nil then return fallback end
    return value
end

function Store:Set(key, value, save)
    self.values[key] = value
    if save ~= false then self:Save() end
    return value
end

function Store:GetWindowState(key)
    return self.values.windows[tostring(key or "")]
end

function Store:SetWindowState(key, x, y, width, height, save, flags)
    key = tostring(key or "")
    if key == "" then return false end
    local state = {
        x = math.floor(tonumber(x) or 0),
        y = math.floor(tonumber(y) or 0),
        w = math.floor(tonumber(width) or 0),
        h = math.floor(tonumber(height) or 0),
    }
    if type(flags) == "table" then
        if flags.pin ~= nil then state.pin = flags.pin == true end
        if flags.collapsed ~= nil then state.collapsed = flags.collapsed == true end
        if flags.widgetDetached ~= nil then
            state.widgetDetached = flags.widgetDetached == true
        end
    end
    self.values.windows[key] = state
    if save ~= false then self:Save() end
    return true
end

function Store:ClearWindowState(key, save)
    self.values.windows[tostring(key or "")] = nil
    if save ~= false then self:Save() end
end

function Store:Save()
    if not Backend.isAvailable() then return false end
    local valuesOut = {}
    for key, value in pairs(self.values or {}) do
        if key ~= "windows" then valuesOut[key] = value end
    end
    local payload = {
        schemaVersion = Settings.SCHEMA_VERSION,
        values = valuesOut,
        windows = self.values.windows or {},
    }
    return StoreManager.saveLocalJson("core", self.storagePath, payload) == true
end

function Store:Load()
    self:Reset(false)
    if not Backend.isAvailable() then
        self.loaded = true
        return false
    end
    local payload = StoreManager.loadLocalJson("core", self.storagePath)
    if type(payload) ~= "table"
        or tonumber(payload.schemaVersion) ~= Settings.SCHEMA_VERSION
    then
        self.loaded = true
        self:Save()
        return false
    end
    if type(payload.values) == "table" then
        for key, defaultValue in pairs(self.defaults) do
            if payload.values[key] ~= nil then
                self.values[key] = coerceValue(payload.values[key], defaultValue)
            end
        end
    end
    if type(payload.windows) == "table" then
        for key, rawWindow in pairs(payload.windows) do
            local sanitized = sanitizeWindow(rawWindow)
            if sanitized then self.values.windows[tostring(key)] = sanitized end
        end
    end
    self.loaded = true
    return true
end

function Settings.Open(namespace, options)
    namespace = tostring(namespace or "default")
    options = options or {}
    local slug = normalizeSlug(options.fileName or namespace)
    local storagePath = "settings/" .. slug .. ".json"
    local store = Settings.stores[namespace]
    if store then
        for key, value in pairs(options.defaults or {}) do
            store.defaults[key] = value
            if store.values[key] == nil then store.values[key] = value end
        end
        if options.fileName ~= nil then
            store.fileName = storagePath
            store.storagePath = storagePath
        end
        if options.autoLoad ~= nil then store.autoLoad = options.autoLoad ~= false end
        return store
    end
    local defaults = {}
    for key, value in pairs(options.defaults or {}) do defaults[key] = value end
    store = setmetatable({
        namespace = namespace,
        fileName = storagePath,
        storagePath = storagePath,
        defaults = defaults,
        autoLoad = options.autoLoad ~= false,
        loaded = false,
    }, Store)
    store:Reset(false)
    Settings.stores[namespace] = store
    return store
end

function Settings.Get(namespace)
    return Settings.stores[tostring(namespace or "default")]
end

function Settings.LoadAll()
    for _, store in pairs(Settings.stores) do
        if store.autoLoad and not store.loaded then store:Load() end
    end
end

if Events and Events.OnGameBoot and not Settings.bootHookRegistered then
    Events.OnGameBoot.Add(Settings.LoadAll)
    Settings.bootHookRegistered = true
end

return Settings
