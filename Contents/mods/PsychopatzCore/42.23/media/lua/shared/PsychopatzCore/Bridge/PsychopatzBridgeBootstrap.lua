-- The only bridge module loaded while bridge_enabled=false. Keep startup gating here.
PsychopatzCore = PsychopatzCore or {}
local Bootstrap = PsychopatzCore.BridgeBootstrap or {}
PsychopatzCore.BridgeBootstrap = Bootstrap

local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
local Backend = require "PsychopatzCore/Storage/PsychopatzStorageBackend"

Bootstrap.CONFIG_FILE = "bridge_config.json"
Bootstrap.enabled = false
Bootstrap.ACTIVATION_SAMPLER = "PsychopatzCore.bridgeActivation"

local function truthy(value)
    if type(value) == "boolean" then return value end
    value = string.lower(tostring(value or "false"))
    return value == "true" or value == "1" or value == "yes" or value == "on"
end

local function readConfig()
    if not Backend.isAvailable() then
        return { enabled = false, transport = "file", pollIntervalMs = 250 }
    end
    local values = StoreManager.loadLocalJson("core", Bootstrap.CONFIG_FILE)
    if type(values) ~= "table" then
        return { enabled = false, transport = "file", pollIntervalMs = 250 }
    end
    local rawInterval = values.poll_interval_ms or values.bridge_poll_interval_ms
    local interval = math.max(100, math.min(5000,
        math.floor(tonumber(rawInterval) or 250)))
    local rawEnabled = values.enabled
    if rawEnabled == nil then rawEnabled = values.bridge_enabled end
    local enabled = truthy(rawEnabled)
    return {
        version = 1,
        enabled = enabled,
        transport = "file",
        pollIntervalMs = interval,
        fingerprint = table.concat({ "v1", tostring(enabled), "file", tostring(interval) }, "|"),
    }
end

-- The file bridge is a local client integration point, not a gameplay
-- authority. Dedicated servers must not start it, while a pure MP client and
-- the client half of a listen server must be able to host it locally.
local function bridgeRuntime()
    local server = isServer and isServer() or false
    local client = isClient and isClient() or false
    if server and not client then return false, "dedicated_server" end
    if client then return true, "multiplayer_client" end
    return true, "singleplayer"
end

function Bootstrap.IsEnabled() return Bootstrap.enabled == true end
function Bootstrap.GetConfig() return Bootstrap.config or readConfig() end

local function activate(config)
    if Bootstrap.enabled then return true end
    Bootstrap.config = config or readConfig()
    if not Bootstrap.config.enabled then return false end
    local allowed, authority = bridgeRuntime()
    if not allowed then
        if print then
            print("[PsychopatzBridge] bridge_not_started reason=" .. tostring(authority))
        end
        return false
    end
    local Runtime = require "PsychopatzCore/Profiler/PsychopatzProfilerBootstrap"
    local runtime = Runtime.GetRuntimeMetadata()
    local Transport = require "PsychopatzCore/Bridge/PsychopatzBridgeFileTransport"
    local Bridge = require "PsychopatzCore/Bridge/PsychopatzBridge"
    Bootstrap.enabled = Bridge.Initialize({ runtimeID = runtime.id,
        startedAt = getTimeInMillis and getTimeInMillis() or 0,
        configFingerprint = Bootstrap.config.fingerprint,
        pollIntervalMs = Bootstrap.config.pollIntervalMs,
        transport = Transport, authority = authority }) == true
    if Bootstrap.enabled then
        local Profiler = PsychopatzCore and PsychopatzCore.Profiler
        if Profiler and Profiler.UnregisterSampler then
            Profiler.UnregisterSampler(Bootstrap.ACTIVATION_SAMPLER)
        end
        -- Inlined from PsychopatzProfilerBridge.lua
local ProfilerBridge = (function()
local Integration = {}

function Integration.Register()
    local Bridge = PsychopatzCore and PsychopatzCore.Bridge
    local Bootstrap = PsychopatzCore and PsychopatzCore.ProfilerBootstrap
    if not Bridge or not Bridge.RegisterCommand or not Bootstrap then return false end
    return Bridge.RegisterCommand("psychopatzcore.profiler", "configure", {
        readOnly = false, category = "MUTATION",
        handler = function(_, arguments)
            if type(arguments) ~= "table" then
                return nil, "INVALID_ARGUMENTS", "Profiler configuration must be an object."
            end
            local result, reason = Bootstrap.ApplyCaptureConfig(arguments)
            if not result then return nil, "INVALID_ARGUMENTS", reason end
            return result
        end,
    })
end

return Integration
end)()ProfilerBridge.Register()
        print("[PsychopatzBridge] runtime=" .. runtime.id
            .. " config=" .. Bootstrap.config.fingerprint .. " authority=" .. authority)
    end
    return Bootstrap.enabled
end

function Bootstrap.TryActivate()
    if Bootstrap.enabled then return true end
    return activate(readConfig())
end

local function installActivationProbe()
    local allowed = bridgeRuntime()
    if not allowed then return false end
    local Profiler = PsychopatzCore and PsychopatzCore.Profiler
    if not Profiler or not Profiler.IsRunning or not Profiler.IsRunning() then return false end
    local section = nil
    for _, candidate in ipairs({ "performance", "moddata", "npc" }) do
        if Profiler.IsSectionEnabled(candidate) then section = candidate break end
    end
    if not section then return false end
    return Profiler.RegisterSampler(Bootstrap.ACTIVATION_SAMPLER, function()
        Bootstrap.TryActivate()
    end, { section = section })
end

function Bootstrap.Initialize()
    if Bootstrap.initialized then return Bootstrap.IsEnabled() end
    Bootstrap.initialized = true
    Bootstrap.config = readConfig()
    if activate(Bootstrap.config) then return true end
    installActivationProbe()
    return false
end

Bootstrap.ReadConfig = readConfig
Bootstrap.InstallActivationProbe = installActivationProbe
return Bootstrap
