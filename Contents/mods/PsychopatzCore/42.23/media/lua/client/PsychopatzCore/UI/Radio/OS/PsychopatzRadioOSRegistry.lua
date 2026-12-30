-- Namespaced app/contact-provider registry for the reusable Core Radio OS.
-- Device skins and window lifetime live in PsychopatzRadioOSDevice so that
-- extensions cannot accidentally acquire ownership of physical radio state.

local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.RadioOS = PsychopatzCore.RadioOS or {}

local OS = PsychopatzCore.RadioOS
local Model = OS.Model or require
    "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSModel"
OS.Model = Model

local function sortByOrder(left, right)
    local leftOrder = tonumber(left.order) or 1000
    local rightOrder = tonumber(right.order) or 1000
    if leftOrder == rightOrder then return left.id < right.id end
    return leftOrder < rightOrder
end

local appStore = PC_Registry.GetOrCreate("core.radio_os.apps", {
    onDuplicate = "replace",
    orderBy = sortByOrder,
})
local providerStore = PC_Registry.GetOrCreate("core.radio_os.contact_providers", {
    onDuplicate = "replace",
    orderBy = sortByOrder,
})

local registry = OS._registry or {}
registry.appStore = appStore
registry.providerStore = providerStore
registry.apps = appStore._entries
registry.appOrder = appStore:Ids()
registry.providers = providerStore._entries
registry.providerOrder = providerStore:Ids()
registry.skins = registry.skins or {}
registry.skinsByFullType = registry.skinsByFullType or {}
registry.windows = registry.windows or {}
registry.revision = tonumber(registry.revision) or 0
OS._registry = registry

local function log(message)
    print("[PsychopatzCore][RadioOS] " .. tostring(message))
end

local function validID(value)
    return type(value) == "string" and value ~= ""
end

local function shallowDefinition(definition)
    local result = {}
    for key, value in pairs(definition) do result[key] = value end
    return result
end

local function safePredicate(predicate, ...)
    if type(predicate) ~= "function" then return true end
    local ok, accepted = pcall(predicate, ...)
    return ok and accepted ~= false
end

function OS.RegisterApp(definition)
    if type(definition) ~= "table" or not validID(definition.id)
        or not validID(definition.ownerModID)
        or (not validID(definition.page)
            and type(definition.open) ~= "function")
    then
        log("ignored invalid app registration")
        return false, "invalid_definition"
    end
    appStore:Register(definition.id, shallowDefinition(definition), {
        owner = definition.ownerModID,
        replace = true,
    })
    registry.appOrder = appStore:Ids()
    registry.revision = registry.revision + 1
    return true
end

function OS.UnregisterApp(id)
    if not appStore:Unregister(id) then return false end
    registry.appOrder = appStore:Ids()
    registry.revision = registry.revision + 1
    return true
end

function OS.GetApp(id)
    return appStore:Get(id)
end

function OS.ListApps(context)
    local result = {}
    local list = appStore:List()
    for i = 1, #list do
        local app = list[i]
        if app and safePredicate(app.isAvailable, context) then
            result[#result + 1] = app
        end
    end
    return result
end

function OS.RegisterContactProvider(definition)
    if type(definition) ~= "table" or not validID(definition.id)
        or not validID(definition.ownerModID) or type(definition.list) ~= "function"
    then
        log("ignored invalid contact-provider registration")
        return false, "invalid_definition"
    end
    providerStore:Register(definition.id, shallowDefinition(definition), {
        owner = definition.ownerModID,
        replace = true,
    })
    registry.providerOrder = providerStore:Ids()
    registry.revision = registry.revision + 1
    return true
end

function OS.UnregisterContactProvider(id)
    if not providerStore:Unregister(id) then return false end
    registry.providerOrder = providerStore:Ids()
    registry.revision = registry.revision + 1
    return true
end

function OS.GetContactProvider(id)
    return providerStore:Get(id)
end

function OS.ListContactProviders(context)
    local result = {}
    local list = providerStore:List()
    for i = 1, #list do
        local provider = list[i]
        if provider and safePredicate(provider.isAvailable, context) then
            result[#result + 1] = provider
        end
    end
    return result
end

function OS.EmitContactRefresh(providerID)
    local provider = registry.providers[providerID]
    if not provider then return false, "provider_not_found" end
    registry.revision = registry.revision + 1
    if type(provider.onRefresh) == "function" then
        local ok, result = pcall(provider.onRefresh, provider, registry.revision)
        if not ok then
            log("contact-provider refresh callback failed: " .. tostring(providerID))
            return false, "refresh_failed"
        end
        return result ~= false
    end
    return true
end

function OS.GetRegistryRevision()
    return registry.revision
end

function OS.ListContacts(providerID, context, page)
    local provider = registry.providers[providerID]
    if not provider then return nil, "provider_not_found" end
    if not safePredicate(provider.isAvailable, context) then
        return nil, "provider_unavailable"
    end
    page = type(page) == "table" and page or {}
    page.limit = math.max(1, math.min(Model.MAX_PAGE_SIZE,
        math.floor(tonumber(page.limit) or Model.MAX_PAGE_SIZE)))
    page.offset = math.max(0, math.floor(tonumber(page.offset) or 0))
    -- The page is the stable second argument for providers. Context follows
    -- it so simple providers can remain unaware of player/device internals.
    local ok, payload = pcall(provider.list, provider, page, context)
    if not ok then
        log("contact-provider list failed: " .. tostring(providerID))
        return nil, "provider_failed"
    end
    local normalized = Model.NormalizePage(providerID, payload, page)
    normalized.providerID = providerID
    return true, normalized
end

function OS.InvokeContact(providerID, context, contactID, actionID, snapshot)
    local provider = registry.providers[providerID]
    if not provider then return nil, "provider_not_found" end
    if not safePredicate(provider.isAvailable, context) then
        return nil, "provider_unavailable"
    end
    if type(provider.invoke) ~= "function" then
        return nil, "action_unsupported"
    end
    local id = tostring(contactID or "")
    local action = tostring(actionID or "")
    if id == "" or action == "" then return nil, "invalid_action" end
    local ok, result, reason = pcall(provider.invoke, provider, id, action,
        snapshot, context)
    if not ok then
        log("contact-provider invoke failed: " .. tostring(providerID))
        return nil, "provider_failed"
    end
    return result, reason
end

-- Load device/window ownership after the neutral registry exists. The require
-- is intentionally last so that the device module can reuse this table.
require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSDevice"
require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSSignals"
require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSActorBridge"
local EphemeralSignals = require "PsychopatzCore/Radio/PsychopatzRadioEphemeralSignals"
if EphemeralSignals and type(EphemeralSignals.RegisterRadioOSSignalProvider) == "function" then
    EphemeralSignals.RegisterRadioOSSignalProvider()
end

return OS
