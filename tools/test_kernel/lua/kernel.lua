-- Canonical Lua 5.1 test kernel shared by psychopatzCore, ProjectHoomans, and DynamicTrading.
-- Provides dynamic 42.xx layer discovery, deduplicated package.path management,
-- package.loaded isolation, structured suite/test execution, and assertions.

local Guard = require("tools.test_kernel.lua.kahlua51_guard")
Guard.Install()

local Kernel = {}
Kernel.Guard = Guard

local function trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function dirExists(path)
    local cmd = string.format('test -d %q && echo 1 || echo 0', path)
    local handle = io.popen(cmd, "r")
    if not handle then return false end
    local out = trim(handle:read("*a"))
    handle:close()
    return out == "1"
end

local function discoverNewestRuntime(modDir)
    local cmd = string.format('ls -1 %q 2>/dev/null', modDir)
    local handle = io.popen(cmd, "r")
    if not handle then return "42.23" end
    local bestMajor, bestMinor, bestName = -1, -1, nil
    for line in handle:lines() do
        local maj, min = line:match("^(%d+)%.(%d+)$")
        if maj and min then
            local m1, m2 = tonumber(maj), tonumber(min)
            if m1 > bestMajor or (m1 == bestMajor and m2 > bestMinor) then
                bestMajor, bestMinor, bestName = m1, m2, line
            end
        end
    end
    handle:close()
    return bestName or "42.23"
end

-- Locate sibling repositories dynamically from env vars or script path.
local function inferCoreRepo()
    local env = os.getenv("PZ_TEST_CORE_REPOSITORY")
    if env and env ~= "" then return env end
    local info = debug.getinfo(1, "S")
    local src = info and info.source or ""
    if src:sub(1, 1) == "@" then
        local resolved = src:sub(2):gsub("/tools/test_kernel/lua/kernel%.lua$", "")
        if resolved ~= src:sub(2) and resolved ~= "" then
            return resolved
        end
    end
    if dirExists("Contents/mods/PsychopatzCore") then return "." end
    if dirExists("../psychopatzCore/Contents/mods/PsychopatzCore") then return "../psychopatzCore" end
    return "."
end

local coreRepo = inferCoreRepo()
local workshopRoot = coreRepo:gsub("/psychopatzCore$", "")
if workshopRoot == coreRepo then
    workshopRoot = coreRepo .. "/.."
end

local hoomansRepo = os.getenv("PZ_TEST_HOOMANS_REPOSITORY")
if not hoomansRepo or hoomansRepo == "" then
    if dirExists("Contents/mods/ProjectHoomans") then
        hoomansRepo = "."
    else
        hoomansRepo = workshopRoot .. "/ProjectHoomans"
    end
end

local dynamicRepo = os.getenv("PZ_TEST_DYNAMIC_REPOSITORY")
if not dynamicRepo or dynamicRepo == "" then
    if dirExists("Contents/mods/DTCommon") then
        dynamicRepo = "."
    else
        dynamicRepo = workshopRoot .. "/DynamicTrading"
    end
end

local runtimeCache = {}
local function getRuntime(modKey, envVar, modDir)
    if runtimeCache[modKey] then return runtimeCache[modKey] end
    local env = os.getenv(envVar)
    if env and env ~= "" then
        runtimeCache[modKey] = env
        return env
    end
    local discovered = discoverNewestRuntime(modDir)
    runtimeCache[modKey] = discovered
    return discovered
end

local MOD_CONFIG = {
    PsychopatzCore = {
        repo = coreRepo,
        modDir = coreRepo .. "/Contents/mods/PsychopatzCore",
        envVar = "PZ_TEST_CORE_RUNTIME",
    },
    ProjectHoomans = {
        repo = hoomansRepo,
        modDir = hoomansRepo .. "/Contents/mods/ProjectHoomans",
        envVar = "PZ_TEST_HOOMANS_RUNTIME",
    },
    DTCommon = {
        repo = dynamicRepo,
        modDir = dynamicRepo .. "/Contents/mods/DTCommon",
        envVar = "PZ_TEST_DYNAMIC_RUNTIME",
    },
    DTAbstract = {
        repo = dynamicRepo,
        modDir = dynamicRepo .. "/Contents/mods/DTAbstract",
        envVar = "PZ_TEST_DYNAMIC_RUNTIME",
    },
    DTHoomans = {
        repo = dynamicRepo,
        modDir = dynamicRepo .. "/Contents/mods/DTHoomans",
        envVar = "PZ_TEST_DYNAMIC_RUNTIME",
    },
}

function Kernel.Runtime(modName)
    local cfg = MOD_CONFIG[modName or "PsychopatzCore"]
    if not cfg then
        error("unknown mod for Kernel.Runtime: " .. tostring(modName), 2)
    end
    return getRuntime(modName or "PsychopatzCore", cfg.envVar, cfg.modDir)
end

function Kernel.Repo(modName)
    local cfg = MOD_CONFIG[modName or "PsychopatzCore"]
    if not cfg then
        error("unknown mod for Kernel.Repo: " .. tostring(modName), 2)
    end
    return cfg.repo
end

function Kernel.ModExists(modName)
    local cfg = MOD_CONFIG[modName]
    return cfg ~= nil and dirExists(cfg.modDir)
end

local function cleanRelative(rel)
    rel = tostring(rel or "")
    if rel:sub(1, 1) == "/" then
        error("test relative path must not be absolute: " .. rel, 3)
    end
    if rel:find("..", 1, true) then
        error("test relative path must not traverse parents: " .. rel, 3)
    end
    return rel
end

function Kernel.LayerRoot(modName, layer)
    local cfg = MOD_CONFIG[modName]
    if not cfg then
        error("unknown mod for Kernel.LayerRoot: " .. tostring(modName), 2)
    end
    local rt = Kernel.Runtime(modName)
    layer = layer or "shared"
    if layer == "common" or layer == "common_shared" then
        return cfg.modDir .. "/common/media/lua/shared/"
    elseif layer == "common_client" then
        return cfg.modDir .. "/common/media/lua/client/"
    elseif layer == "common_server" then
        return cfg.modDir .. "/common/media/lua/server/"
    elseif layer == "common_media" then
        return cfg.modDir .. "/common/media/"
    elseif layer == "common_mod" then
        return cfg.modDir .. "/common/"
    elseif layer == "runtime_shared" or layer == "shared" then
        return cfg.modDir .. "/" .. rt .. "/media/lua/shared/"
    elseif layer == "runtime_client" or layer == "client" then
        return cfg.modDir .. "/" .. rt .. "/media/lua/client/"
    elseif layer == "runtime_server" or layer == "server" then
        return cfg.modDir .. "/" .. rt .. "/media/lua/server/"
    elseif layer == "runtime_media" then
        return cfg.modDir .. "/" .. rt .. "/media/"
    elseif layer == "mod" then
        return cfg.modDir .. "/" .. rt .. "/"
    end
    error("unknown layer '" .. tostring(layer) .. "' for mod " .. tostring(modName), 2)
end

local function fileExists(path)
    local handle = io.open(path, "rb")
    if handle then
        handle:close()
        return true
    end
    return false
end

function Kernel.Path(modName, layer, relative)
    relative = cleanRelative(relative)
    if relative ~= "" and modName == "PsychopatzCore" and (layer == "shared" or layer == "client") then
        if layer == "shared" then
            local commonPath = Kernel.LayerRoot(modName, "common_shared") .. relative
            if fileExists(commonPath) then return commonPath end
            local runtimePath = Kernel.LayerRoot(modName, "runtime_shared") .. relative
            if fileExists(runtimePath) then return runtimePath end
            return commonPath
        elseif layer == "client" then
            local runtimePath = Kernel.LayerRoot(modName, "runtime_client") .. relative
            if fileExists(runtimePath) then return runtimePath end
            local commonPath = Kernel.LayerRoot(modName, "common_client") .. relative
            if fileExists(commonPath) then return commonPath end
            return runtimePath
        end
    end
    return Kernel.LayerRoot(modName, layer) .. relative
end

-- Deduplicated package.path management (prevents repeated prepend bloat).
local addedPaths = {}

local function prependPathUnique(entry)
    if addedPaths[entry] then return end
    addedPaths[entry] = true
    package.path = entry .. ";" .. package.path
end

function Kernel.AddPackagePaths(mods)
    mods = mods or { "PsychopatzCore", "ProjectHoomans", "DTCommon", "DTAbstract", "DTHoomans" }
    local layers = { "common_shared", "common_client", "common_server", "shared", "client", "server" }
    prependPathUnique(coreRepo .. "/?.lua")
    for i = 1, #mods do
        local entry = mods[i]
        if type(entry) == "table" then
            local modName, layer = entry[1], entry[2]
            if modName and Kernel.ModExists(modName) then
                if modName == "PsychopatzCore" and layer == "shared" then
                    prependPathUnique(Kernel.LayerRoot(modName, "common_shared") .. "?.lua")
                    prependPathUnique(Kernel.LayerRoot(modName, "runtime_shared") .. "?.lua")
                elseif modName == "PsychopatzCore" and layer == "client" then
                    prependPathUnique(Kernel.LayerRoot(modName, "runtime_client") .. "?.lua")
                    prependPathUnique(Kernel.LayerRoot(modName, "common_client") .. "?.lua")
                else
                    prependPathUnique(Kernel.LayerRoot(modName, layer or "shared") .. "?.lua")
                end
            end
        elseif type(entry) == "string" and Kernel.ModExists(entry) then
            for j = 1, #layers do
                local root = Kernel.LayerRoot(entry, layers[j])
                prependPathUnique(root .. "?.lua")
            end
        end
    end
    return Kernel
end

function Kernel.Load(modName, layer, relative)
    Kernel.AddPackagePaths()
    if layer == nil and relative == nil then
        return dofile(modName)
    end
    return dofile(Kernel.Path(modName, layer, relative))
end

function Kernel.Read(modName, layer, relative)
    local target = (layer == nil and relative == nil) and modName or Kernel.Path(modName, layer, relative)
    local handle, err = io.open(target, "rb")
    if not handle then
        error("unable to read " .. tostring(target) .. ": " .. tostring(err), 2)
    end
    local content = handle:read("*a")
    handle:close()
    return content
end

-- Module & global isolation snapshot/reset for clean per-test execution.
local BASE_LOADED = {}
local BASE_PRELOAD = {}
local BASE_GLOBAL_VALUES = {}
local BASE_PACKAGE_PATH = package.path
local BASE_G_META = getmetatable(_G)

local function captureBaseState()
    for k in pairs(package.loaded) do
        BASE_LOADED[k] = true
    end
    for k, v in pairs(package.preload) do
        BASE_PRELOAD[k] = v
    end
    for k, v in pairs(_G) do
        BASE_GLOBAL_VALUES[k] = v
    end
end
captureBaseState()

function Kernel.Reset(opts)
    opts = opts or {}
    local preserveLoaded = opts.preserveLoaded or {}
    for k in pairs(package.loaded) do
        local isKernelMod = type(k) == "string" and (
            k:match("^tools%.test_kernel%.") or k:match("^tools/test_kernel/")
        )
        if not BASE_LOADED[k] and not isKernelMod and not preserveLoaded[k] then
            package.loaded[k] = nil
        end
    end

    for k in pairs(package.preload) do
        if BASE_PRELOAD[k] == nil then
            package.preload[k] = nil
        else
            package.preload[k] = BASE_PRELOAD[k]
        end
    end

    if opts.resetPackagePath ~= false then
        package.path = BASE_PACKAGE_PATH
        for k in pairs(addedPaths) do
            addedPaths[k] = nil
        end
    end

    if opts.resetGlobals ~= false then
        setmetatable(_G, BASE_G_META)
        local preserveGlobals = opts.preserveGlobals or {}
        for k in pairs(_G) do
            if BASE_GLOBAL_VALUES[k] == nil and not preserveGlobals[k] then
                rawset(_G, k, nil)
            end
        end
        for k, v in pairs(BASE_GLOBAL_VALUES) do
            if not preserveGlobals[k] and rawget(_G, k) ~= v then
                rawset(_G, k, v)
            end
        end
    end
end

-- Assertions
function Kernel.equal(actual, expected, label)
    if actual ~= expected then
        error(
            (label or "equal")
                .. ": expected=" .. tostring(expected)
                .. " actual=" .. tostring(actual),
            2
        )
    end
    return actual
end

function Kernel.notEqual(actual, unexpected, label)
    if actual == unexpected then
        error(
            (label or "notEqual")
                .. ": did not expect " .. tostring(unexpected),
            2
        )
    end
    return actual
end

function Kernel.truthy(value, label)
    if not value then
        error((label or "truthy") .. ": expected truthy value, got " .. tostring(value), 2)
    end
    return value
end

function Kernel.falsy(value, label)
    if value then
        error((label or "falsy") .. ": expected falsy value, got " .. tostring(value), 2)
    end
    return value
end

function Kernel.near(actual, expected, eps, label)
    eps = eps or 1e-6
    if type(actual) ~= "number" or type(expected) ~= "number" or math.abs(actual - expected) > eps then
        error(
            (label or "near")
                .. ": expected=" .. tostring(expected)
                .. " (+/- " .. tostring(eps) .. ") actual=" .. tostring(actual),
            2
        )
    end
    return actual
end

function Kernel.contains(haystack, needle, label)
    local text = tostring(haystack or "")
    local target = tostring(needle or "")
    if not text:find(target, 1, true) then
        error((label or "contains") .. ": missing=" .. target, 2)
    end
    return text
end

function Kernel.throws(fn, expectedPattern, label)
    local ok, err = pcall(fn)
    if ok then
        error((label or "throws") .. ": expected error, but call succeeded", 2)
    end
    if expectedPattern and not tostring(err):find(expectedPattern, 1, true) then
        error(
            (label or "throws")
                .. ": error '" .. tostring(err)
                .. "' did not contain '" .. tostring(expectedPattern) .. "'",
            2
        )
    end
    return err
end

local function deepEq(a, b, seen)
    if a == b then return true end
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    seen = seen or {}
    if seen[a] and seen[a] == b then return true end
    seen[a] = b
    for k, v in pairs(a) do
        if not deepEq(v, b[k], seen) then return false end
    end
    for k in pairs(b) do
        if a[k] == nil then return false end
    end
    return true
end

function Kernel.deepEqual(actual, expected, label)
    if not deepEq(actual, expected) then
        error((label or "deepEqual") .. ": tables differ", 2)
    end
    return actual
end

-- Structured suite & case runner (zero-assertion-loss domain merging)
local state = {
    currentSuite = nil,
    passed = 0,
    failed = 0,
    failures = {},
}

function Kernel.suite(name, fn)
    local prev = state.currentSuite
    state.currentSuite = tostring(name)
    local ok, err = xpcall(fn, debug.traceback)
    state.currentSuite = prev
    if not ok then
        state.failed = state.failed + 1
        state.failures[#state.failures + 1] = {
            name = tostring(name) .. " (suite setup)",
            err = tostring(err),
        }
    end
end

function Kernel.test(name, fn, opts)
    opts = opts or {}
    local fullName = state.currentSuite and (state.currentSuite .. " :: " .. tostring(name)) or tostring(name)
    if opts.isolate ~= false then
        Kernel.Reset(opts)
    end
    local ok, err = xpcall(fn, debug.traceback)
    if ok then
        state.passed = state.passed + 1
    else
        state.failed = state.failed + 1
        state.failures[#state.failures + 1] = {
            name = fullName,
            err = tostring(err),
        }
    end
end

function Kernel.finish(suiteName)
    local verbose = os.getenv("PZ_TEST_VERBOSE") == "1"
    if state.failed > 0 then
        for i = 1, #state.failures do
            local f = state.failures[i]
            io.stderr:write("FAIL [" .. f.name .. "]\n" .. f.err .. "\n")
        end
        error(
            string.format(
                "%s: %d/%d test cases failed",
                tostring(suiteName or "suite"),
                state.failed,
                state.passed + state.failed
            ),
            0
        )
    end
    if verbose then
        print(string.format("PASS %s (%d cases)", tostring(suiteName or "suite"), state.passed))
    end
    return true
end

function Kernel.InstallMemoryStorage()
    Kernel.AddPackagePaths({ "PsychopatzCore" })
    local Backend = require("PsychopatzCore/Storage/PsychopatzStorageBackend")
    local MemoryBackend = require("PsychopatzCore/Storage/PsychopatzStorageMemoryBackend")
    local StoreManager = require("PsychopatzCore/Storage/PsychopatzStoreManager")
    local WorldAnchor = require("PsychopatzCore/Storage/PsychopatzWorldAnchor")
    local mem = MemoryBackend.new()
    StoreManager.reset()
    WorldAnchor._activeUuid = nil
    WorldAnchor._clientUuid = nil
    Backend.setOverride(mem)
    return mem
end

function Kernel.ok(message)
    if os.getenv("PZ_TEST_VERBOSE") == "1" then
        print(message or "OK")
    end
end

function Kernel.ForMod(defaultModName)
    local proxy = {}
    setmetatable(proxy, { __index = Kernel })

    -- Dual callable + table-indexable runtime handle:
    -- supports T.runtime(), T.runtime("DTCommon"), and T.runtime.DynamicTrading
    proxy.runtime = setmetatable({}, {
        __call = function(_, modName)
            return Kernel.Runtime(modName or defaultModName)
        end,
        __index = function(_, key)
            if key == "DynamicTrading" then return Kernel.Runtime("DTCommon") end
            if MOD_CONFIG[key] then return Kernel.Runtime(key) end
            return nil
        end,
        __tostring = function()
            return Kernel.Runtime(defaultModName)
        end,
        __concat = function(a, b)
            return tostring(a) .. tostring(b)
        end,
    })

    -- Dual callable + string-concatenable repository handle:
    -- supports T.repository(), T.repository("PsychopatzCore"), and T.repository .. "/path"
    proxy.repository = setmetatable({}, {
        __call = function(_, modName)
            return Kernel.Repo(modName or defaultModName)
        end,
        __tostring = function()
            return Kernel.Repo(defaultModName)
        end,
        __concat = function(a, b)
            return tostring(a) .. tostring(b)
        end,
    })

    function proxy.modRoot(modName)
        local cfg = MOD_CONFIG[modName or defaultModName]
        return cfg and (cfg.modDir .. "/") or ""
    end

    function proxy.layerRoot(a, b)
        if b == nil then
            return Kernel.LayerRoot(defaultModName, a)
        end
        return Kernel.LayerRoot(a, b)
    end

    function proxy.path(a, b, c)
        if c == nil then
            return Kernel.Path(defaultModName, a, b)
        end
        return Kernel.Path(a, b, c)
    end

    function proxy.load(a, b, c)
        if b == nil and c == nil then
            return Kernel.Load(a)
        elseif c == nil then
            return Kernel.Load(defaultModName, a, b)
        end
        return Kernel.Load(a, b, c)
    end

    function proxy.read(a, b, c)
        if b == nil and c == nil then
            return Kernel.Read(a)
        elseif c == nil then
            return Kernel.Read(defaultModName, a, b)
        end
        return Kernel.Read(a, b, c)
    end

    function proxy.addPackagePaths(...)
        local n = select("#", ...)
        if n == 0 then
            return Kernel.AddPackagePaths()
        end
        local first = select(1, ...)
        if type(first) == "table" then
            return Kernel.AddPackagePaths(first)
        end
        -- Legacy layer-name list call (e.g. T.addPackagePaths("shared", "client"))
        local layers = { ... }
        for i = 1, #layers do
            local layer = layers[i]
            if defaultModName == "PsychopatzCore" and layer == "shared" then
                prependPathUnique(Kernel.LayerRoot(defaultModName, "common_shared") .. "?.lua")
                prependPathUnique(Kernel.LayerRoot(defaultModName, "runtime_shared") .. "?.lua")
            elseif defaultModName == "PsychopatzCore" and layer == "client" then
                prependPathUnique(Kernel.LayerRoot(defaultModName, "runtime_client") .. "?.lua")
                prependPathUnique(Kernel.LayerRoot(defaultModName, "common_client") .. "?.lua")
            else
                prependPathUnique(Kernel.LayerRoot(defaultModName, layer) .. "?.lua")
            end
        end
        return proxy
    end

    proxy.installMemoryStorage = Kernel.InstallMemoryStorage
    return proxy
end

-- Short aliases matching ergonomic test authoring
Kernel.path = Kernel.Path
Kernel.load = Kernel.Load
Kernel.read = Kernel.Read
Kernel.runtime = Kernel.Runtime
Kernel.repository = Kernel.Repo
Kernel.layerRoot = Kernel.LayerRoot
Kernel.addPackagePaths = Kernel.AddPackagePaths
Kernel.installMemoryStorage = Kernel.InstallMemoryStorage
Kernel.forMod = Kernel.ForMod

return Kernel
