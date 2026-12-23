-- Minimal Core-only semantic harness worker.
--
-- This direct worker is an infrastructure diagnostic. Product compositions
-- are selected through Core's manifest manager and loaded by the same worker
-- path with live provider bootstraps.

local coreRepository = arg[1]
    or os.getenv("SEMANTIC_HARNESS_CORE_REPOSITORY")
    or "."
local repository = os.getenv("SEMANTIC_HARNESS_REPOSITORY") or coreRepository
local coreRuntime = os.getenv("PZ_TEST_CORE_RUNTIME")

local function path(root, relative)
    return root .. "/" .. relative
end

local packagePaths = {}
if coreRuntime and coreRuntime ~= "" then
    packagePaths[#packagePaths + 1] = path(
        coreRepository,
        "Contents/mods/PsychopatzCore/" .. coreRuntime
            .. "/media/lua/shared/?.lua"
    )
else
    -- Fallback to newest runtime directory if caller did not export PZ_TEST_CORE_RUNTIME.
    local findCmd = string.format(
        'ls -1 %q 2>/dev/null | grep -E "^[0-9]+\\.[0-9]+$" | sort -V | tail -n 1',
        path(coreRepository, "Contents/mods/PsychopatzCore")
    )
    local h = io.popen(findCmd, "r")
    if h then
        local detected = (h:read("*l") or ""):gsub("%s+", "")
        h:close()
        if detected ~= "" then
            packagePaths[#packagePaths + 1] = path(
                coreRepository,
                "Contents/mods/PsychopatzCore/" .. detected .. "/media/lua/shared/?.lua"
            )
        end
    end
end
packagePaths[#packagePaths + 1] = path(coreRepository, "Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua")
packagePaths[#packagePaths + 1] = path(coreRepository, "tools/semantic_harness/lua/?.lua")
package.path = table.concat(packagePaths, ";") .. ";" .. package.path

local Protocol = require "Protocol"
local LaunchMetadata = require "worker/LaunchMetadata"
local RuntimeState = require "worker/RuntimeState"
local Values = require "worker/Values"
local SessionEnvelope = require "worker/SessionEnvelope"
local WorkingWorld = require "worker/WorkingWorld"
local Router = require "worker/Router"
local WorkerLoop = require "worker/WorkerLoop"
local SemanticExecution = require "worker/SemanticExecution"
local ProviderLoader = require "worker/ProviderLoader"
local Semantics = require "PsychopatzCore/Semantics/PsychopatzSemantic"

local providerLaunch = ProviderLoader.readConfiguration()
ProviderLoader.extendPackagePaths(packagePaths, providerLaunch.modulePaths)
package.path = table.concat(packagePaths, ";") .. ";" .. package.path

local launch = LaunchMetadata.read({
    profile = "core",
    providers = { "PsychopatzCore" },
    materializationMode = "none",
})
local profileID = launch.profile
local selectedProviders = launch.providers
local materializationMode = launch.materializationMode

ProviderLoader.installActivationGlobals(selectedProviders)
local bootstrapLogs = {}
print = function(...)
    bootstrapLogs[#bootstrapLogs + 1] = table.concat({ ... }, " ")
end
-- Core is infrastructure for every composition.  Load its shared
-- composition before any manifest-selected adopter bootstrap so capability
-- packs such as DTCommon can resolve through the real Core kernel.
require "PsychopatzCore/Composition/PC_SharedComposition"
ProviderLoader.extendRuntimePackagePaths(
    packagePaths,
    providerLaunch.runtimeBootstraps
)
package.path = table.concat(packagePaths, ";") .. ";" .. package.path
local runtimeLoad, runtimeLoadReason = ProviderLoader.loadRuntime(providerLaunch)
if not runtimeLoad then
    error(runtimeLoadReason)
end
local ConvoProbe = require "worker/ConvoProbe"

local Runtime = RuntimeState.new()
local Context = {
    repository = repository,
    coreRepository = coreRepository,
    Runtime = Runtime,
    profile = profileID,
    providers = selectedProviders,
    materializationMode = materializationMode,
    activeProviders = selectedProviders,
    runtimeBootstraps = runtimeLoad,
}
Runtime.launchProfile = profileID
Runtime.launchProviders = selectedProviders
Runtime.launchMaterializationMode = materializationMode
Runtime.loadedRuntimeBootstraps = runtimeLoad
Runtime.providerBootstrapLogs = bootstrapLogs

local function callbackContext(context)
    return {
        profile = context.profile,
        providers = context.providers,
        materializationMode = context.materializationMode,
    }
end

local callbacks = {
    buildContext = function(context)
        return callbackContext(context)
    end,
    submitText = function(context, text)
        return {
            accepted = false,
            reason = "provider_callback_unconfigured",
            profile = context.profile,
            text = text,
        }
    end,
    previewText = function(context, text)
        return {
            accepted = false,
            reason = "provider_callback_unconfigured",
            profile = context.profile,
            text = text,
        }
    end,
    submitFrame = function(context, frame)
        return {
            accepted = false,
            reason = "provider_callback_unconfigured",
            profile = context.profile,
            frame = frame,
        }
    end,
    snapshot = function(context)
        return callbackContext(context)
    end,
    interaction = function(context, operation, payload)
        return {
            accepted = false,
            reason = "provider_callback_unconfigured",
            profile = context.profile,
            operation = operation,
            payload = payload,
        }
    end,
}

local providerRuntime, providerLoadReason = ProviderLoader.load(
    SemanticExecution,
    providerLaunch,
    Context,
    callbacks,
    selectedProviders
)
if not providerRuntime then
    error(providerLoadReason)
end

local function hello()
    return {
        ok = true,
        type = "hello",
        profile = profileID,
        providers = selectedProviders,
        materializationMode = materializationMode,
        capabilities = {
            "semantic.parse",
            "semantic.ir",
            "semantic.conversation",
            "semantic.convo_probe",
            "harness.runtime_state",
            "harness.value_projection",
            "harness.session_envelope",
            "harness.working_world",
            "harness.router",
            "harness.semantic_execution",
            "harness.provider_loader",
            "semantic.provider_execution",
        },
        sessionEnvelope = {
            schema = SessionEnvelope.SCHEMA,
            schemaVersion = SessionEnvelope.SCHEMA_VERSION,
        },
        workingWorld = {
            maxPatches = WorkingWorld.MAX_PATCHES,
        },
        router = {
            dispatch = type(Router.dispatch) == "function",
        },
        semanticExecution = {
            schema = SemanticExecution.SCHEMA,
            schemaVersion = SemanticExecution.SCHEMA_VERSION,
            materializationMode = materializationMode,
        },
        providerAdapters = providerRuntime.descriptions,
        runtimeBootstraps = runtimeLoad,
        providerBootstrapLogs = bootstrapLogs,
        executionProviderID = providerRuntime.executionProviderID,
        routes = providerRuntime.routes,
        activationPlan = providerRuntime.activationPlan,
    }
end

local function capabilities()
    local result = hello()
    result.type = "capabilities"
    return result
end

local function dispatch(request)
    local command = string.upper(request.command)
    local payload = type(request.payload) == "table" and request.payload or {}
    if command == "PING" then
        return { ok = true, type = "pong", profile = profileID }, nil, false
    end
    if command == "CAPABILITIES" then
        return capabilities(), nil, false
    end
    if command == "PARSE" then
        if type(payload.text) ~= "string" or payload.text == "" then
            return nil, "parse_text_required", false
        end
        local result = Semantics.Parse(payload.text, payload.options)
        return {
            ok = true,
            type = "semantic_parse",
            result = result,
        }, nil, false
    end
    if command == "SEMANTIC_PROVIDER" then
        local operation = tostring(payload.operation or "")
        local capability = payload.capability
        if capability == nil then
            if operation == "interaction" then
                capability = "semantic.interaction"
            else
                capability = "semantic.conversation"
            end
        end
        local providerID = payload.providerID
            or providerRuntime.routes[capability]
            or providerRuntime.executionProviderID
        local execution = providerID and providerRuntime.executions[providerID]
        if not execution then
            return nil, "provider_execution_unavailable", false
        end
        local ok, result, reason = pcall(function()
            if operation == "buildContext" then
                return execution:buildContext()
            end
            if operation == "submitText" then
                return execution:submitText(payload.text)
            end
            if operation == "previewText" then
                return execution:previewText(payload.text)
            end
            if operation == "submitFrame" then
                return execution:submitFrame(payload.frame)
            end
            if operation == "snapshot" then
                return execution:snapshot()
            end
            if operation == "interaction" then
                return execution:interaction(
                    payload.interaction,
                    payload.value
                )
            end
            return nil, "provider_operation_unknown:" .. operation
        end)
        if not ok then
            return nil, "provider_callback_failed:" .. tostring(result), false
        end
        if result == nil and reason ~= nil then
            return nil, tostring(reason), false
        end
        return {
            ok = true,
            type = "semantic_provider",
            providerID = providerID,
            operation = operation,
            result = result,
        }, nil, false
    end
    if command == "CONVO_PROBE" then
        local result, failure, shouldQuit = ConvoProbe.handle(Context, command, payload)
        if failure then
            return nil, failure, shouldQuit
        end
        return result, nil, shouldQuit
    end
    if command == "QUIT" then
        return { ok = true, type = "goodbye", profile = profileID }, nil, true
    end
    return nil, "unknown_command:" .. tostring(request.command), false
end

WorkerLoop.run(Protocol, dispatch, { hello = hello })
