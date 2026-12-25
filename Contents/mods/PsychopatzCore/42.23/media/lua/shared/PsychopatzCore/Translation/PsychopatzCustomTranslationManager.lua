-- Reusable Build 42 custom translation catalog manager.
-- Keeps custom catalogs outside PZ native translation domains while reading
-- packaged mod data safely via getModFileReader.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Json = require "PsychopatzCore/Serialization/PsychopatzJson"
local Manifest = require "PsychopatzCore/Translation/PsychopatzCustomTranslationManifest"

PsychopatzCore = PsychopatzCore or {}
local Core = PsychopatzCore
local Manager = type(CustomTranslationManager) == "table" and CustomTranslationManager or {}

CustomTranslationManager = Manager
Core.CustomTranslationManager = Manager

Manager.Data = type(Manager.Data) == "table" and Manager.Data or {}
Manager.Systems = type(Manager.Systems) == "table" and Manager.Systems or {}
Manager.Diagnostics = type(Manager.Diagnostics) == "table" and Manager.Diagnostics or {}
Manager.TranslationAuditEnabled = Manager.TranslationAuditEnabled == true
Manager.LookupDiagnostics = type(Manager.LookupDiagnostics) == "table" and Manager.LookupDiagnostics or {}
Manager.LookupDiagnostics.warnings = type(Manager.LookupDiagnostics.warnings) == "table" and Manager.LookupDiagnostics.warnings or {}
Manager.LookupDiagnostics.warningEntries = type(Manager.LookupDiagnostics.warningEntries) == "table" and Manager.LookupDiagnostics.warningEntries or {}
Manager.LookupDiagnostics.counts = type(Manager.LookupDiagnostics.counts) == "table" and Manager.LookupDiagnostics.counts or {}
Manager.LookupDiagnostics.lookupCount = tonumber(Manager.LookupDiagnostics.lookupCount) or 0
Manager.LookupDiagnostics.warningCount = tonumber(Manager.LookupDiagnostics.warningCount) or 0
Manager.LookupDiagnostics.revision = tonumber(Manager.LookupDiagnostics.revision) or 0
Manager.CoverageRevision = tonumber(Manager.CoverageRevision) or 0
Manager._handles = type(Manager._handles) == "table" and Manager._handles or {}
Manager._languageOverride = Manager._languageOverride
Manager._initialized = Manager._initialized == true
Manager._bootBound = Manager._bootBound == true

local ENGLISH = "EN"
Manager.Internal = Manager.Internal or {}
local I = Manager.Internal
I.PC_Util = PC_Util
I.Json = Json
I.Manifest = Manifest
I.ENGLISH = ENGLISH
I.MAX_FILE_BYTES = 1048576
I.MAX_ENTRIES = 4096
I.MAX_KEY_LENGTH = 160
I.MAX_COVERAGE_ENTRIES = 65536

function I.log(level, message)
    if print then
        print("[PsychopatzCore][CustomTranslationManager][" .. tostring(level) .. "] " .. tostring(message))
    end
end

function I.likelyUntranslatedProse(englishValue, localizedValue)
    return type(englishValue) == "string" and englishValue ~= ""
        and englishValue == localizedValue and string.find(englishValue, "%s") ~= nil
end

local function validIdentifier(value)
    return type(value) == "string" and #value > 0 and #value <= 96
        and string.match(value, "^[%w_%-%.]+$") ~= nil
end

local function validBasePath(value)
    if type(value) ~= "string" or #value == 0 or #value > 192 then return false end
    if string.sub(value, 1, 1) == "/" or string.find(value, "..", 1, true)
        or string.find(value, "//", 1, true)
    then
        return false
    end
    return string.match(value, "^[%w_%-%./]+$") ~= nil
end

local function trimTrailingSlash(value)
    while #value > 0 and string.sub(value, -1) == "/" do
        value = string.sub(value, 1, -2)
    end
    return value
end

function I.normalizeLanguage(value)
    value = string.upper(tostring(value or ""))
    if value == "" or string.find(value, "..", 1, true)
        or string.match(value, "^[%w_%-]+$") == nil
    then
        return ENGLISH
    end
    return value
end

function I.activeLanguage()
    if Manager._languageOverride then return Manager._languageOverride end
    if not Translator or not Translator.getLanguage then return ENGLISH end
    local ok, value = pcall(function()
        local language = Translator.getLanguage()
        return language and language:toString() or nil
    end)
    if not ok then return ENGLISH end
    return I.normalizeLanguage(value)
end

function I.resetLookupDiagnostics()
    local diagnostics = Manager.LookupDiagnostics
    diagnostics.warnings, diagnostics.warningEntries, diagnostics.counts = {}, {}, {}
    diagnostics.lookupCount, diagnostics.warningCount = 0, 0
    diagnostics.language = I.activeLanguage()
    diagnostics.revision = diagnostics.revision + 1
    Manager.CoverageRevision = Manager.CoverageRevision + 1
end

local function invalidateLoadedCatalogs()
    Manager.Data, Manager.Diagnostics = {}, {}
    I.resetLookupDiagnostics()
    for _, systems in pairs(Manager.Systems) do
        for _, source in pairs(systems) do
            source._state, source._language = nil, nil
        end
    end
end

function I.systemKey(modID, systemName)
    return modID .. ":" .. systemName
end

function I.dataFor(modID)
    local data = Manager.Data[modID]
    if not data then data = {}; Manager.Data[modID] = data end
    return data
end

function I.setDiagnostic(source, values)
    Manager.Diagnostics[I.systemKey(source.modID, source.systemName)] = values
end

local function registrationFrom(first, second, third)
    local source = first
    if type(first) ~= "table" then
        source = { modID = first, systemName = second, basePath = third }
    end
    if type(source) ~= "table" or not validIdentifier(source.modID)
        or not validIdentifier(source.systemName) or not validBasePath(source.basePath)
        or (source.manifestPath ~= nil and not Manifest.IsSafePath(source.manifestPath))
    then
        return nil, "invalid_registration"
    end
    return {
        modID = source.modID, systemName = source.systemName,
        basePath = trimTrailingSlash(source.basePath), manifestPath = source.manifestPath,
    }
end

local function makeHandle(source)
    local key = I.systemKey(source.modID, source.systemName)
    if Manager._handles[key] then return Manager._handles[key] end
    local handle = { modID = source.modID, systemName = source.systemName }
    function handle:get(keyName, fallback)
        return Manager.get(self.modID, self.systemName, keyName, fallback)
    end
    function handle:load()
        return Manager.load(self.modID, self.systemName)
    end
    Manager._handles[key] = handle
    return handle
end

do local _m = require "PsychopatzCore/Translation/PsychopatzCustomTranslationManager_IO"; _m.attach(Manager) end
do local _m = require "PsychopatzCore/Translation/PsychopatzCustomTranslationManager_Coverage"; _m.attach(Manager) end

function Manager.getLanguage()
    return I.activeLanguage()
end

function Manager.setLanguageOverride(language)
    local previousLanguage = I.activeLanguage()
    if language == nil or tostring(language) == "" then
        Manager._languageOverride = nil
    else
        Manager._languageOverride = I.normalizeLanguage(language)
    end
    local currentLanguage = I.activeLanguage()
    if previousLanguage ~= currentLanguage then invalidateLoadedCatalogs()
    else I.resetLookupDiagnostics() end
    return currentLanguage
end

function Manager.clearLanguageOverride()
    return Manager.setLanguageOverride(nil)
end

function Manager.getLanguageOverride()
    return Manager._languageOverride
end

function Manager.registerSystem(first, second, third)
    local source, reason = registrationFrom(first, second, third)
    if not source then
        I.log("ERROR", "Registration rejected: " .. tostring(reason))
        return nil, reason
    end
    local systems = Manager.Systems[source.modID]
    if not systems then systems = {}; Manager.Systems[source.modID] = systems end
    local existing = systems[source.systemName]
    if existing then
        if existing.basePath ~= source.basePath or existing.manifestPath ~= source.manifestPath then
            I.log("ERROR", "Conflicting registration for " .. I.systemKey(source.modID, source.systemName))
            return nil, "conflicting_registration"
        end
        return makeHandle(existing)
    end
    systems[source.systemName] = source
    Manager.CoverageRevision = Manager.CoverageRevision + 1
    return makeHandle(source)
end

function Manager.forMod(modID)
    if not validIdentifier(modID) then
        I.log("ERROR", "Invalid mod scope: " .. tostring(modID))
        return nil, "invalid_mod_id"
    end
    local scope = { modID = modID }
    function scope.registerSystem(systemName, basePath, manifestPath)
        return Manager.registerSystem({
            modID = modID, systemName = systemName,
            basePath = basePath, manifestPath = manifestPath,
        })
    end
    function scope.get(systemName, keyName, fallback)
        return Manager.get(modID, systemName, keyName, fallback)
    end
    function scope.load(systemName)
        return Manager.load(modID, systemName)
    end
    return scope
end

function Manager.load(modID, systemName)
    local systems = Manager.Systems[modID]
    local source = systems and systems[systemName] or nil
    if not source then return nil, "system_not_registered" end
    return I.loadSystem(source)
end

function Manager.get(modID, systemName, keyName, fallback)
    if type(keyName) ~= "string" or keyName == "" then return fallback or "" end
    local systems = Manager.Systems[modID]
    local source = systems and systems[systemName] or nil
    if source and (not source._state or (source._state == "loaded" and source._language ~= I.activeLanguage())) then
        I.loadSystem(source)
    end
    local data = Manager.Data[modID]
    local catalog = data and data[systemName] or nil
    local value = catalog and catalog[keyName] or nil
    if type(value) == "string" and value ~= "" then
        if source and source._language ~= ENGLISH then
            local reason
            if source._untranslatedKeys and source._untranslatedKeys[keyName] then
                reason = "english_value_fallback"
            elseif not (source._localizedKeys and source._localizedKeys[keyName]) then
                reason = source._localizedAvailable and "english_key_fallback" or "english_catalog_fallback"
            end
            if reason then I.recordLookup(source, keyName, reason) end
        end
        return value
    end
    if source then
        local reason = source._state == "error" and "missing_english_catalog" or "missing_translation_key"
        I.recordLookup(source, keyName, reason)
    end
    return fallback or keyName
end

function Manager.Initialize()
    if Manager._initialized then return true end
    Manager._initialized = true
    return true
end

if not Manager._bootBound and Events and Events.OnGameBoot and Events.OnGameBoot.Add then
    Events.OnGameBoot.Add(function() Manager.Initialize() end)
    Manager._bootBound = true
end

return Manager
