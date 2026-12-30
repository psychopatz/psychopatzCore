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
    DTLive = {
        repo = dynamicRepo,
        modDir = dynamicRepo .. "/Contents/mods/DTLive",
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
    if layer == "common" then
        if modName == "ProjectHoomans" then
            return cfg.modDir .. "/common/media/"
        end
        return cfg.modDir .. "/common/media/lua/shared/"
    elseif layer == "common_shared" or layer == "common_lua" then
        return cfg.modDir .. "/common/media/lua/shared/"
    elseif layer == "common_client" then
        return cfg.modDir .. "/common/media/lua/client/"
    elseif layer == "common_server" then
        return cfg.modDir .. "/common/media/lua/server/"
    elseif layer == "common_media" then
        return cfg.modDir .. "/common/media/"
    elseif layer == "common_mod" then
        return cfg.modDir .. "/common/"
    elseif layer == "root" then
        return cfg.modDir .. "/" .. rt .. "/media/lua/"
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
            local runtimePath = Kernel.LayerRoot(modName, "runtime_shared") .. relative
            if fileExists(runtimePath) then return runtimePath end
            local commonPath = Kernel.LayerRoot(modName, "common_shared") .. relative
            if fileExists(commonPath) then return commonPath end
            return runtimePath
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
    mods = mods or { "PsychopatzCore", "ProjectHoomans", "DTCommon", "DTAbstract", "DTLive" }
    local layers = { "common_shared", "common_client", "common_server", "shared", "client", "server" }
    prependPathUnique(coreRepo .. "/?.lua")
    for i = 1, #mods do
        local entry = mods[i]
        if type(entry) == "table" then
            local modName, layer = entry[1], entry[2]
            if modName and Kernel.ModExists(modName) then
                if modName == "PsychopatzCore" and (layer == "shared" or layer == "common" or layer == "common_shared" or layer == "common_lua" or layer == nil) then
                    -- Prepend common first, then runtime so versioned 42.xx overrides common (matches PZ Build 42).
                    prependPathUnique(Kernel.LayerRoot(modName, "common_shared") .. "?.lua")
                    prependPathUnique(Kernel.LayerRoot(modName, "runtime_shared") .. "?.lua")
                elseif modName == "PsychopatzCore" and (layer == "client" or layer == "common_client") then
                    prependPathUnique(Kernel.LayerRoot(modName, "common_client") .. "?.lua")
                    prependPathUnique(Kernel.LayerRoot(modName, "runtime_client") .. "?.lua")
                elseif modName == "PsychopatzCore" and (layer == "server" or layer == "common_server") then
                    prependPathUnique(Kernel.LayerRoot(modName, "common_server") .. "?.lua")
                    prependPathUnique(Kernel.LayerRoot(modName, "runtime_server") .. "?.lua")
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
        javaTypeShimInstalled = false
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
    if type(eps) == "string" and label == nil then
        label = eps
        eps = 1e-6
    end
    eps = tonumber(eps) or 1e-6
    local a = tonumber(actual) or 0
    local e = tonumber(expected) or 0
    if math.abs(a - e) > eps then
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
    skipped = 0,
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

local function formatCapturedLogs(logBuf)
    if not logBuf or #logBuf == 0 then return nil end
    local maxLines = 30
    local startIdx = 1
    local out = {}
    if #logBuf > maxLines then
        out[#out + 1] = "... (" .. tostring(#logBuf - maxLines) .. " earlier log lines suppressed)"
        startIdx = #logBuf - maxLines + 1
    end
    for i = startIdx, #logBuf do
        out[#out + 1] = logBuf[i]
    end
    return table.concat(out, "\n")
end

function Kernel.test(name, fn, opts)
    opts = opts or {}
    local fullName = state.currentSuite and (state.currentSuite .. " :: " .. tostring(name)) or tostring(name)
    local caseFilter = os.getenv("PZ_TEST_CASE")
    if caseFilter and caseFilter ~= "" then
        local needle = string.lower(caseFilter)
        local hay = string.lower(fullName)
        if not string.find(hay, needle, 1, true) then
            state.skipped = state.skipped + 1
            return
        end
    end

    if opts.isolate ~= false then
        Kernel.Reset(opts)
    end

    local capturePrint = os.getenv("PZ_TEST_VERBOSE") ~= "1" and opts.capturePrint ~= false
    local prevPrint = rawget(_G, "print")
    local logBuf
    if capturePrint then
        logBuf = {}
        rawset(_G, "print", function(...)
            local n = select("#", ...)
            local parts = {}
            for i = 1, n do
                parts[i] = tostring(select(i, ...))
            end
            logBuf[#logBuf + 1] = table.concat(parts, "\t")
        end)
    end

    local ok, err = xpcall(fn, debug.traceback)
    if capturePrint then
        rawset(_G, "print", prevPrint)
    end

    if ok then
        state.passed = state.passed + 1
    else
        state.failed = state.failed + 1
        state.failures[#state.failures + 1] = {
            name = fullName,
            err = tostring(err),
            logs = formatCapturedLogs(logBuf),
        }
    end
end

function Kernel.forTopologies(profiles, fn, opts)
    local Topology = require("tools.test_kernel.lua.topology_driver")
    for i = 1, #profiles do
        local profile = profiles[i]
        local world = Topology.Boot(profile, opts)
        local ok, err = xpcall(function()
            return fn(world, profile)
        end, debug.traceback)
        world.teardown()
        if not ok then
            error("[topology=" .. tostring(profile) .. "] " .. tostring(err), 2)
        end
    end
end

function Kernel.finish(suiteName)
    local verbose = os.getenv("PZ_TEST_VERBOSE") == "1"
    if state.failed > 0 then
        for i = 1, #state.failures do
            local f = state.failures[i]
            io.stderr:write("FAIL [" .. f.name .. "]\n")
            io.stderr:write(f.err .. "\n")
            if f.logs and f.logs ~= "" then
                io.stderr:write("--- captured logs (" .. f.name .. ") ---\n" .. f.logs .. "\n")
            end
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
    if state.passed == 0 and state.skipped == 0 then
        error(
            string.format(
                "%s: 0 test cases executed (check T.suite/T.test registration)",
                tostring(suiteName or "suite")
            ),
            0
        )
    end
    if verbose then
        print(string.format("PASS %s (%d cases, %d skipped)", tostring(suiteName or "suite"), state.passed, state.skipped))
    end
    return true
end

local origRequire = require
local rawType = rawget(_G, "__pncRawType") or type
local javaTypeShimInstalled = false

local function installJavaObjectTypeShim()
    if javaTypeShimInstalled then return end
    javaTypeShimInstalled = true
    rawset(_G, "__pncRawType", rawType)
    _G.type = function(value)
        if rawType(value) == "table" then
            local mt = getmetatable(value)
            if rawType(mt) == "table" and mt.__pncJavaUserdata == true then
                return "userdata"
            end
        end
        return rawType(value)
    end
end

function Kernel.JavaObject(methods, label)
    installJavaObjectTypeShim()
    local className = tostring(label or "JavaObject")
    local members = rawType(methods) == "table" and methods or {}
    return setmetatable({}, {
        __pncJavaUserdata = true,
        __index = members,
        __newindex = function(_, key)
            error("attempted index of non-table (" .. className .. "." .. tostring(key) .. ")", 2)
        end,
        __pairs = function()
            error("bad argument #1 to 'pairs' (table expected, got userdata: " .. className .. ")", 2)
        end,
        __tostring = function()
            return className .. ":userdata"
        end,
    })
end

function Kernel.InstallModFileShims()
    if type(rawget(_G, "getModFileReader")) ~= "function" then
        rawset(_G, "getModFileReader", function(modID, relPath, _createIfNull)
            if type(relPath) ~= "string" or relPath == "" or string.find(relPath, "..", 1, true) then
                return nil
            end
            local cfg = MOD_CONFIG[modID]
            if not cfg then return nil end
            local rt = Kernel.Runtime(modID)
            local bases = { cfg.modDir .. "/" .. rt .. "/", cfg.modDir .. "/common/" }
            for i = 1, #bases do
                local handle = io.open(bases[i] .. relPath, "r")
                if handle then
                    return {
                        readLine = function() return handle:read("*l") end,
                        close = function() pcall(function() handle:close() end) end,
                    }
                end
            end
            return nil
        end)
    end
    if type(rawget(_G, "listFilesInModDirectory")) ~= "function" then
        rawset(_G, "listFilesInModDirectory", function(modID, relDir)
            if type(relDir) ~= "string" or relDir == "" or string.find(relDir, "..", 1, true) then
                return nil
            end
            local cfg = MOD_CONFIG[modID]
            if not cfg then return nil end
            local rt = Kernel.Runtime(modID)
            local bases = { cfg.modDir .. "/common/", cfg.modDir .. "/" .. rt .. "/" }
            local out, seen = {}, {}
            for i = 1, #bases do
                local dirPath = bases[i] .. relDir
                local cmd = 'ls -1 "' .. string.gsub(dirPath, '"', '\\"') .. '" 2>/dev/null'
                local pipe = io.popen(cmd)
                if pipe then
                    for name in pipe:lines() do
                        if name ~= "" and not seen[name] then
                            seen[name] = true
                            out[#out + 1] = name
                        end
                    end
                    pipe:close()
                end
            end
            return out
        end)
    end
end

function Kernel.InstallTranslationFallback()
    local existing = getmetatable(_G)
    if existing and existing.__pncTranslationFallback then return end
    local previousNewIndex = existing and existing.__newindex
    local previousIndex = existing and existing.__index
    local fallbackPNC = {}
    local metatable = {}
    if existing then
        for key, value in pairs(existing) do metatable[key] = value end
    end
    metatable.__pncTranslationFallback = true
    metatable.__index = function(tbl, key)
        if key == "PNC" and rawget(tbl, key) == nil then return fallbackPNC end
        if type(previousIndex) == "function" then return previousIndex(tbl, key) end
        if type(previousIndex) == "table" then return previousIndex[key] end
        return nil
    end
    metatable.__newindex = function(tbl, key, value)
        if key == "PNC" and type(value) == "table" then
            if value ~= fallbackPNC then
                for field in pairs(fallbackPNC) do
                    if field ~= "Translation" then fallbackPNC[field] = nil end
                end
                if not value.Translation then value.Translation = fallbackPNC.Translation end
                for field, fieldValue in pairs(value) do fallbackPNC[field] = fieldValue end
            end
            return
        end
        if type(previousNewIndex) == "function" then return previousNewIndex(tbl, key, value) end
        if type(previousNewIndex) == "table" then previousNewIndex[key] = value else rawset(tbl, key, value) end
    end
    setmetatable(_G, metatable)
    fallbackPNC.Translation = {
        GetKey = function(translationKey, fallback)
            if type(getText) == "function" then
                local ok, translated = pcall(getText, translationKey)
                if ok and type(translated) == "string"
                    and translated ~= ""
                    and translated ~= translationKey
                then
                    return translated
                end
            end
            return fallback or translationKey or ""
        end,
    }
    fallbackPNC.Translation.TrFormat = function(translationKey, fallback, ...)
        local direct
        if type(getText) == "function" then
            local args = { ... }
            local ok, translated = pcall(getText, translationKey,
                args[1], args[2], args[3], args[4])
            if ok and type(translated) == "string"
                and translated ~= "" and translated ~= translationKey
            then
                direct = translated
            end
        end
        local translated = fallbackPNC.Translation.GetKey(
            translationKey, fallback)
        if direct then translated = direct end
        local args = { ... }
        translated = string.gsub(translated, "%%(%d+)", function(index)
            local replacement = args[tonumber(index)]
            return replacement ~= nil and tostring(replacement)
                or "%%" .. index
        end)
        local ok, formatted = pcall(string.format, translated,
            args[1], args[2], args[3], args[4])
        return ok and formatted or translated
    end
    fallbackPNC.Translation.FormatKey = fallbackPNC.Translation.TrFormat
    local currentPNC = rawget(_G, "PNC")
    if type(currentPNC) == "table" then
        if currentPNC.Translation then
            fallbackPNC.Translation = currentPNC.Translation
        else
            currentPNC.Translation = fallbackPNC.Translation
        end
        for field, fieldValue in pairs(currentPNC) do
            fallbackPNC[field] = fieldValue
        end
        rawset(_G, "PNC", nil)
    end
end

function Kernel.StubClientUI()
    local ui = {
        Layout = { Pixels = function(_, value) return value end },
        Window = {},
        NewWindow = function() return nil end,
        SetLabelTheme = function() end,
        CreateTextEntry = function() return {} end,
    }
    function ui.Window:derive() return {} end
    local panel = {}
    panel.__index = panel
    function panel:derive(name)
        local derived = { Type = name }
        derived.__index = derived
        setmetatable(derived, { __index = self })
        return derived
    end
    function panel:new(x, y, width, height)
        local value = { x = x, y = y, width = width, height = height, children = {} }
        setmetatable(value, { __index = self })
        return value
    end
    function panel:initialise() end
    function panel:instantiate() end
    function panel:noBackground() end
    function panel:setWantMouseEvents() end
    function panel:addChild(child) self.children[#self.children + 1] = child end
    function panel:setX(v) self.x = v end
    function panel:setY(v) self.y = v end
    function panel:setWidth(v) self.width = v end
    function panel:setHeight(v) self.height = v end
    function panel:getWidth() return self.width or 0 end
    function panel:getHeight() return self.height or 0 end
    ISPanel = panel
    local image = panel:derive("ISImage")
    function image:new(x, y, width, height, texture)
        local value = panel.new(self, x, y, width, height)
        value.texture = texture
        return value
    end
    ISImage = image
    package.preload["ISUI/ISPanel"] = function() return ISPanel end
    package.preload["ISUI/ISImage"] = function() return ISImage end
    package.preload["PsychopatzCore/Settings/PsychopatzSettings"] = function()
        return {
            Open = function(_, _, options)
                local values = {}
                for k, v in pairs(options and options.defaults or {}) do values[k] = v end
                return {
                    loaded = true,
                    Load = function() end,
                    Get = function(_, k, fb) return values[k] == nil and fb or values[k] end,
                    Set = function(_, k, v) values[k] = v end,
                }
            end,
        }
    end
    package.preload["PsychopatzCore/UI/PsychopatzUI"] = function()
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.UI = ui
        return ui
    end
    package.preload["ISUI/ISComboBox"] = function() return {} end
    package.preload["ISUI/ISLabel"] = function() return {} end
end

function Kernel.InstallMemoryStorage(options)
    options = type(options) == "table" and options or {}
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
    if options.mount == true then
        local worldUuid = tostring(options.worldUuid or "11111111-1111-4111-8111-111111111111")
        if StoreManager.mountWorld then
            StoreManager.mountWorld(worldUuid, { saveName = options.saveName or "test_save" })
        end
    end
    if PNC and PNC.Persistence and PNC.Persistence.NPCShards and PNC.Persistence.NPCShards.ResetCache then
        PNC.Persistence.NPCShards.ResetCache()
    end
    return mem, StoreManager, Backend
end

function Kernel.EnsureMemoryStorage()
    if rawget(_G, "require") ~= origRequire then return nil end
    local ok, Backend = pcall(origRequire, "PsychopatzCore/Storage/PsychopatzStorageBackend")
    if not ok or type(Backend) ~= "table" then return nil end
    if Backend.isAvailable() then return nil end
    return Kernel.InstallMemoryStorage()
end

function Kernel.ok(message)
    if os.getenv("PZ_TEST_VERBOSE") == "1" then
        print(message or "OK")
    end
end

function Kernel.AutoLoadDir(modName, layer, relDir)
    relDir = cleanRelative(relDir or "")
    local root = Kernel.LayerRoot(modName, layer)
    local target = root .. relDir
    if not dirExists(target) then return {} end
    local cmd = string.format('find %q -type f -name "*.lua" | sort', target)
    local handle = io.popen(cmd, "r")
    if not handle then return {} end
    local loaded = {}
    local rootLen = #root
    for full in handle:lines() do
        local rel = full:sub(rootLen + 1)
        local modID = rel:gsub("%.lua$", "")
        require(modID)
        loaded[#loaded + 1] = modID
    end
    handle:close()
    return loaded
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
        if defaultModName == "ProjectHoomans" then
            Kernel.InstallTranslationFallback()
            Kernel.InstallModFileShims()
        end
        local n = select("#", ...)
        if n == 0 then
            Kernel.AddPackagePaths()
            if defaultModName == "ProjectHoomans" then
                Kernel.EnsureMemoryStorage()
            end
            return proxy
        end
        local first = select(1, ...)
        if type(first) == "table" then
            Kernel.AddPackagePaths(first)
            if defaultModName == "ProjectHoomans" then
                Kernel.EnsureMemoryStorage()
            end
            return proxy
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

    function proxy.installMemoryStorage(options)
        options = type(options) == "table" and options or {}
        if defaultModName == "ProjectHoomans" and options.mount == nil then
            options.mount = true
        end
        return Kernel.InstallMemoryStorage(options)
    end

    function proxy.ensureMemoryStorage()
        if rawget(_G, "require") ~= origRequire then return nil end
        local ok, Backend = pcall(origRequire, "PsychopatzCore/Storage/PsychopatzStorageBackend")
        if not ok or type(Backend) ~= "table" then return nil end
        if Backend.isAvailable() then return nil end
        return proxy.installMemoryStorage()
    end

    function proxy.load(a, b, c)
        if defaultModName == "ProjectHoomans" then
            Kernel.InstallTranslationFallback()
            Kernel.InstallModFileShims()
            Kernel.AddPackagePaths()
            proxy.ensureMemoryStorage()
        end
        if b == nil and c == nil then
            return Kernel.Load(a)
        elseif c == nil then
            return Kernel.Load(defaultModName, a, b)
        end
        return Kernel.Load(a, b, c)
    end

    function proxy.test(name, fn, opts)
        return Kernel.test(name, function()
            if defaultModName == "ProjectHoomans" then
                Kernel.InstallTranslationFallback()
                Kernel.InstallModFileShims()
            end
            return fn()
        end, opts)
    end

    proxy.autoLoadDir = function(a, b, c)
        if b == nil and c == nil then
            return Kernel.AutoLoadDir(defaultModName, "common_shared", a)
        elseif c == nil then
            return Kernel.AutoLoadDir(defaultModName, a, b)
        end
        return Kernel.AutoLoadDir(a, b, c)
    end
    proxy.stubClientUI = Kernel.StubClientUI
    proxy.javaObject = Kernel.JavaObject
    proxy.forTopologies = Kernel.forTopologies
    return proxy
end

-- Short aliases matching ergonomic test authoring
Kernel.path = Kernel.Path
Kernel.load = Kernel.Load
Kernel.autoLoadDir = Kernel.AutoLoadDir
Kernel.read = Kernel.Read
Kernel.runtime = Kernel.Runtime
Kernel.repository = Kernel.Repo
Kernel.layerRoot = Kernel.LayerRoot
Kernel.addPackagePaths = Kernel.AddPackagePaths
Kernel.installMemoryStorage = Kernel.InstallMemoryStorage
Kernel.ensureMemoryStorage = Kernel.EnsureMemoryStorage
Kernel.stubClientUI = Kernel.StubClientUI
Kernel.javaObject = Kernel.JavaObject
Kernel.forMod = Kernel.ForMod

return Kernel
