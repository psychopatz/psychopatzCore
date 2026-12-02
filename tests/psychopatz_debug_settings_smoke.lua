local T = require "tests/support/test"
T.addPackagePaths()

local function truthy(value, label)
    assert(value, label or "expected truthy")
    return value
end

local function falsy(value, label)
    assert(not value, label or "expected falsy")
end

local function equal(actual, expected, label)
    assert(actual == expected,
        (label or "equal") .. ": expected=" .. tostring(expected)
            .. " actual=" .. tostring(actual))
end

local function contains(value, fragment, label)
    assert(string.find(tostring(value or ""), fragment, 1, true),
        (label or "contains") .. ": missing=" .. tostring(fragment))
end

PsychopatzCore = nil
local mem = T.installMemoryStorage()
local Json = require "PsychopatzCore/Serialization/PsychopatzJson"

local Settings = dofile(
    T.layerRoot("common_shared")
        .. "PsychopatzCore/Debug/PsychopatzDebugSettings.lua"
)

local liveState = false
Settings.Register({
    id = "Test.Live",
    title = "Live setting",
    runtimeMutable = true,
    apply = function(enabled) liveState = enabled == true end,
})
Settings.Register({
    id = "Test.Restart",
    title = "Restart setting",
    runtimeMutable = false,
})

falsy(liveState, "live setting starts disabled")
truthy(Settings.Set("Test.Live", true, false), "stage live setting")
falsy(Settings.IsEnabled("Test.Live"), "staged value is not active")
truthy(Settings.IsPendingApply("Test.Live"), "live apply pending")

local applied, report = Settings.ApplyConfigured()
truthy(applied, "apply live setting")
truthy(liveState, "live callback applied")
equal(#report.applied, 1, "one live setting applied")

truthy(Settings.Set("Test.Restart", true, false), "stage restart setting")
local appliedAgain, reportAgain = Settings.ApplyConfigured()
truthy(appliedAgain, "apply with restart setting pending")
equal(#reportAgain.pendingRestart, 1, "restart setting remains pending")
falsy(Settings.IsEnabled("Test.Restart"), "restart value waits")
truthy(Settings.Save(), "save settings")
local savedText = mem.files["local/core/debug_settings.json"]
truthy(type(savedText) == "string" and savedText ~= "", "saved JSON file exists")
local decoded = assert(Json.Decode(savedText))
equal(decoded.settings["Test.Live"], true, "saved live value")
equal(decoded.settings["Test.Restart"], true, "saved restart value")

mem.files["local/core/debug_settings.json"] = assert(Json.Encode({
    config_version = 1,
    settings = {
        ["Test.Live"] = false,
        ["Test.Restart"] = true,
    },
}))

truthy(Settings.Reload(), "reload file")
truthy(Settings.IsEnabled("Test.Live"), "reload does not live apply")
truthy(Settings.IsPendingApply("Test.Live"), "reloaded live value pending")
local reloadedApplied = Settings.ApplyConfigured()
truthy(reloadedApplied, "apply reloaded value")
falsy(liveState, "reloaded live callback applied")
print("psychopatz debug settings smoke: ok")
