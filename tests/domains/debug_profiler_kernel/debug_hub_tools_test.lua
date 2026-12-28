-- Consolidated PsychopatzCore domain test suite: debug_profiler_kernel/debug_hub_tools (11 cases)
-- @allow-fault-injection: internal Core unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("debug_profiler_kernel.debug_hub_tools", function()
    T.test("command_hub_callback", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("runtime_client")
            .. "PsychopatzCore/UI/"

        PsychopatzCore = { UI = {} }
        local UI = PsychopatzCore.UI

        package.preload["ISUI/ISButton"] = function() return true end
        package.preload["ISUI/ISPanel"] = function() return true end
        package.preload["ISUI/ISScrollingListBox"] = function() return true end
        package.preload[
            "PsychopatzCore/UI/Core/PsychopatzUILayout"] = function() return true end
        package.preload[
            "PsychopatzCore/UI/Components/PsychopatzVirtualizedList"] = function()
                return {}
            end
        package.preload[
            "PsychopatzCore/UI/Components/PsychopatzScrollPanel"] = function()
                return {}
            end

        dofile(ROOT .. "Components/PsychopatzUIControls.lua")

        local expectedTarget = {}
        local expectedButton = {}
        local receivedTarget
        local receivedButton
        local receivedArgument

        local callback = UI.ButtonCallback(function(button, target, argument)
            receivedButton = button
            receivedTarget = target
            receivedArgument = argument
        end)

        callback(expectedTarget, expectedButton, "argument")

        if receivedTarget ~= expectedTarget then
            error("button callback target was not preserved")
        end
        if receivedButton ~= expectedButton then
            error("button callback did not receive the actual button")
        end
        if receivedArgument ~= "argument" then
            error("button callback varargs were not preserved")
        end

        print("psychopatz_command_hub_callback_smoke: ok")
    end)

    T.test("command_hub_registry", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("runtime_client")
            .. "PsychopatzCore/UI/"

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        PsychopatzCore = { UI = {} }
        local Registry = dofile(ROOT .. "PsychopatzCommandHubRegistry.lua")

        local clicked
        Registry.RegisterButton({
            id = "Example.dashboard",
            source = "ExampleMod",
            order = 20,
            titleFallback = "Dashboard",
        })
        Registry.RegisterButton({
            id = "Example.tools",
            source = "ExampleMod",
            order = 10,
            titleFallback = "Tools",
        })
        Registry.RegisterButton({
            id = "Example.tools.lumber",
            source = "ExampleMod",
            parentID = "Example.tools",
            order = 20,
            titleFallback = "Lumber",
            onClick = function() clicked = true end,
        })
        Registry.RegisterButton({
            id = "Example.tools.fishing",
            source = "ExampleMod",
            parentID = "Example.tools",
            order = 10,
            titleFallback = "Fishing",
        })

        Registry.SetOrder({ "Example.tools", "Example.dashboard" })
        equal(Registry.All()[1].id, "Example.tools", "manual root order")
        equal(Registry.All()[2].id, "Example.dashboard", "manual root order")
        equal(Registry.GetChildren("Example.tools")[1].id,
            "Example.tools.fishing", "child order")
        equal(Registry.GetChildren("Example.tools")[2].id,
            "Example.tools.lumber", "child order")
        equal(Registry.GetAction("Example.tools", "Example.tools.lumber").onClick ~= nil,
            true, "child action lookup")
        equal(Registry.UnregisterSource("ExampleMod"), 4,
            "source cleanup removes roots and descendants")
        equal(Registry.Get("Example.tools"), nil, "source cleanup")

        Registry.RegisterButton({ id = "Mixed.parent", source = "Owner" })
        Registry.RegisterButton({
            id = "Mixed.child", source = "Other", parentID = "Mixed.parent",
        })
        equal(Registry.UnregisterSource("Owner"), 1,
            "owner cleanup count")
        equal(Registry.Get("Mixed.child").parentID, nil,
            "foreign child was not promoted during owner cleanup")

        print("psychopatz_command_hub_registry_smoke: ok")
    end)

    T.test("debug_access", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local engineDebug = false
        isDebugEnabled = function() return engineDebug end
        getCore = function()
            return { getDebug = function() return engineDebug end }
        end

        PsychopatzCore = {
            OWNER_STEAM_ID = "76561198137190990",
            OWNER_SP_NAME = "Psychopatz",
        }
        function PsychopatzCore.GetSafeSteamID(player)
            return tostring(player and player.steamID or "0")
        end
        function PsychopatzCore.IsOwner(player)
            return player and PsychopatzCore.GetSafeSteamID(player)
                == PsychopatzCore.OWNER_STEAM_ID
        end

        local Debug = require "PsychopatzCore/Debug/PsychopatzDebug"
        local owner = {
            steamID = PsychopatzCore.OWNER_STEAM_ID,
            getAccessLevel = function() return "none" end,
            getUsername = function() return "Psychopatz" end,
        }
        local guest = {
            steamID = "76561198000000000",
            getAccessLevel = function() return "none" end,
            getUsername = function() return "Guest" end,
        }
        local admin = {
            steamID = guest.steamID,
            getAccessLevel = function() return "admin" end,
            getUsername = function() return "Admin" end,
        }

        Debug.localOverride = false
        Debug.serverOverrides = {}
        assert(not Debug.CanUse(owner), "disabled debug unexpectedly authorized owner")
        assert(Debug.SetLocalOverride(true, owner), "owner override did not enable")
        assert(Debug.CanUse(owner), "local owner override was not accepted")
        assert(not Debug.CanUse(guest), "owner override leaked to another player")

        Debug.localOverride = false
        assert(Debug.CanUse(admin), "real multiplayer admin was rejected")
        assert(Debug.SetServerOverride(owner, true), "server owner override did not enable")
        assert(Debug.CanUse(owner), "server owner override was not accepted")
        assert(not Debug.SetServerOverride(guest, true),
            "non-owner enabled the server override")

        Debug.serverOverrides = {}
        engineDebug = true
        assert(Debug.CanUse(guest), "engine debug flag was rejected")

        local opened = 0
        PsychopatzCore.DebugHub = {
            Open = function() opened = opened + 1 end,
        }
        package.preload["PsychopatzCore/00_PsychopatzCore_Init"] = function()
            return PsychopatzCore
        end
        package.preload["PsychopatzCore/UI/PsychopatzDebugHubWindow"] = function()
            return PsychopatzCore.DebugHub
        end
        package.path = T.path("runtime_client", "?.lua;")
            .. package.path

        local contextHandler
        Events = {
            OnFillWorldObjectContextMenu = {
                Add = function(handler) contextHandler = handler end,
            },
        }
        getText = function(key) return key end
        local currentPlayer = guest
        getSpecificPlayer = function() return currentPlayer end
        local printed = {}
        local oldPrint = print
        print = function(message)
            printed[#printed + 1] = tostring(message)
        end
        local function newMenu()
            local menu = { options = {} }
            function menu:addOption(label, target, callback)
                local option = { name = label, target = target, callback = callback }
                self.options[#self.options + 1] = option
                return option
            end
            return menu
        end
        local square = {
            getX = function() return 101 end,
            getY = function() return 202 end,
            getZ = function() return 0 end,
        }
        local object = {
            getObjectName = function() return "IsoObject" end,
            getName = function() return nil end,
            getSpriteName = function() return "trash_01_22" end,
            getProperties = function()
                return {
                    get = function(_, key)
                        return key == "CustomName" and "Trash" or nil
                    end,
                }
            end,
            getSquare = function() return square end,
        }

        require "PsychopatzCore/Debug/PsychopatzDebugContextMenu"
        local menu = newMenu()
        engineDebug = false
        currentPlayer = guest
        contextHandler(0, menu, {}, false)
        assert(#menu.options == 0, "unauthorized context option was visible")

        currentPlayer = admin
        contextHandler(0, menu, { object }, false)
        assert(#menu.options == 3, "admin context options were missing")
        assert(menu.options[1].name == "[Debug] Grab Object Name",
            "object-name context option was missing")
        assert(menu.options[2].name == "[Debug] Inspect Current Place",
            "place context option was missing")
        assert(menu.options[3].name == "[Debug] Access Psychopatz Mod Controls",
            "context option label was incorrect")
        menu.options[1].callback()
        assert(#printed == 1, "object-name context option did not print")
        assert(string.find(printed[1], "resolvedName=Trash", 1, true),
            "object-name context option did not resolve CustomName")
        menu.options[3].callback()
        assert(opened == 1, "admin context option did not open the debug hub")

        currentPlayer = guest
        engineDebug = true
        contextHandler(0, menu, { object }, false)
        assert(#menu.options == 6, "single-player debug context options were missing")
        menu.options[6].callback()
        assert(opened == 2, "single-player debug context option did not open the debug hub")

        print = oldPrint
        print("psychopatz_debug_access_smoke: ok")
    end)

    T.test("debug_client_tools", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local CLIENT = T.layerRoot("runtime_client")
        package.path = CLIENT .. "?.lua;" .. package.path

        local definitions = {}
        PsychopatzCore = {
            Debug = {
                CanUse = function() return true end,
            },
            DebugHub = {
                RegisterTool = function(definition)
                    definitions[definition.id] = definition
                    return true
                end,
            },
            Translation = {
                GetKey = function(_, key, fallback) return fallback or key end,
            },
        }

        package.preload["PsychopatzCore/Preview/PC_Preview"] = function()
            return {
                ListProviders = function()
                    return { "sample" }
                end,
            }
        end

        getPlayer = function() return {} end
        dofile(CLIENT .. "PsychopatzCore/Debug/PsychopatzDebugClient_Tools.lua")

        local expected = {
            ["psychopatz.preview"] = 25,
            ["psychopatz.worldMetadata"] = 30,
            ["psychopatz.runtimeTrace"] = 5,
            ["psychopatz.debugSettings"] = 10,
            ["psychopatz.translationCoverage"] = 20,
        }
        local count = 0
        for id, order in pairs(expected) do
            assert(definitions[id], "missing debug tool: " .. id)
            assert(definitions[id].order == order, "debug tool order changed: " .. id)
            count = count + 1
        end
        assert(count == 5, "unexpected debug tool registration count")

        print("psychopatz_debug_client_tools_smoke: ok")
    end)

    T.test("debug_hub_groups", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local CLIENT = T.layerRoot("runtime_client")
        package.path = CLIENT .. "?.lua;" .. package.path

        PsychopatzCore = {
            UI = {
                Theme = { colors = {} },
                Layout = {},
            },
            DebugHub = {},
        }

        package.preload["PsychopatzCore/UI/PsychopatzUI"] = function()
            return PsychopatzCore.UI
        end

        PsychopatzWindow = {
            derive = function(self)
                local child = {}
                child.__index = child
                setmetatable(child, { __index = self })
                return child
            end,
        }

        dofile(CLIENT .. "PsychopatzCore/UI/PsychopatzDebugHubWindow.lua")
        local Hub = PsychopatzCore.DebugHub
        local launched = {}

        Hub.RegisterTool({
            id = "core.one",
            source = "Psychopatz Core",
            order = 10,
            title = "Core One",
            action = function() launched.coreOne = (launched.coreOne or 0) + 1 end,
        })
        Hub.RegisterTool({
            id = "hoomans.one",
            source = "Project Hoomans",
            order = 20,
            title = "Hoomans One",
            action = function() launched.hoomansOne = (launched.hoomansOne or 0) + 1 end,
        })
        Hub.RegisterTool({
            id = "hoomans.two",
            source = "Project Hoomans",
            order = 30,
            title = "Hoomans Two",
            action = function() launched.hoomansTwo = (launched.hoomansTwo or 0) + 1 end,
        })

        local groups = Hub.GetToolGroups()
        assert(#groups == 2, "debug tools were not grouped by source")
        assert(groups[1].source == "Psychopatz Core", "core group order was incorrect")
        assert(groups[2].source == "Project Hoomans", "Hoomans group was missing")
        assert(groups[1].expanded == false, "core group should be unexpanded by default")
        assert(groups[2].expanded == false, "Hoomans group should be unexpanded by default")
        assert(#groups[2].tools == 2, "Hoomans tools were split into multiple groups")

        local filteredGroups = Hub.GetToolGroups({ query = "hoomans" })
        assert(#filteredGroups == 1 and filteredGroups[1].source == "Project Hoomans",
            "search query did not filter groups")
        assert(filteredGroups[1].expanded == true,
            "matching search group did not auto-expand")

        Hub.SetGroupExpanded("Psychopatz Core", true)
        Hub.SetGroupExpanded("Project Hoomans", true)
        groups = Hub.GetToolGroups()
        assert(groups[1].expanded == true and groups[2].expanded == true,
            "groups did not expand when toggled")

        Hub.SetGroupExpanded("Project Hoomans", false)
        groups = Hub.GetToolGroups()
        assert(groups[2].expanded == false, "Hoomans group did not collapse")
        assert(groups[1].expanded == true, "collapsing Hoomans changed the core group")

        Hub.SetGroupExpanded("Project Hoomans", true)
        assert(Hub.GetToolGroups()[2].expanded == true,
            "Hoomans group did not expand again")

        local list = { items = {}, selected = 0 }
        function list:clear()
            self.items = {}
            self.selected = 0
        end
        function list:addItem(label, item)
            self.items[#self.items + 1] = {
                text = label,
                item = item,
                index = #self.items + 1,
            }
        end
        function list:getItem()
            return self.items[self.selected]
        end
        ISScrollingListBox = {
            onMouseDown = function(target)
                target.selected = target.clickedRow
            end,
            onMouseDoubleClick = function(target)
                target.selected = target.clickedRow
            end,
        }
        local window = {
            toolList = list,
            launchButton = { setEnable = function(self, enabled) self.enabled = enabled end },
            rebuildCards = Hub.Window.rebuildCards,
            refreshAvailability = Hub.Window.refreshAvailability,
            onToolListMouseDown = Hub.Window.onToolListMouseDown,
            onToolListMouseDoubleClick = Hub.Window.onToolListMouseDoubleClick,
            onLaunchSelected = Hub.Window.onLaunchSelected,
            onLauncherClick = Hub.Window.onLauncherClick,
        }
        Hub.Window.instance = window
        Hub.Window.rebuildCards(window)
        assert(#list.items == 5, "expanded group rows were not rendered")
        list.clickedRow = 3
        window:onToolListMouseDown(list, 0, 0)
        assert(#list.items == 3, "collapsed group tools remained visible")
        assert(list.items[3].item.kind == "group"
            and list.items[3].item.source == "Project Hoomans",
            "collapsed group header was not retained")
        assert(Hub.IsGroupExpanded("Project Hoomans") == false,
            "clicking a group header did not collapse the group")
        list.clickedRow = 3
        window:onToolListMouseDown(list, 0, 0)
        assert(#list.items == 5, "collapsed group tools did not return on second click")
        assert(Hub.IsGroupExpanded("Project Hoomans") == true,
            "clicking a collapsed group header did not expand the group")

        list.clickedRow = 2
        window:onToolListMouseDoubleClick(list, 0, 0)
        assert(launched.coreOne == 1,
            "double-clicking a tool row did not launch the selected tool")

        list.clickedRow = 1
        window:onToolListMouseDoubleClick(list, 0, 0)
        assert(launched.coreOne == 1,
            "double-clicking a group header launched a tool")

        Hub.RegisterTool({
            id = "map.one",
            surface = "map",
            source = "Map Tools",
            order = 5,
            title = "Map One",
            action = function() launched.mapOne = (launched.mapOne or 0) + 1 end,
        })
        window:rebuildCards()
        assert(#window.definitions == 3,
            "global debug hub leaked map-surface tools")
        for _, definition in ipairs(window.definitions) do
            assert(definition.surface ~= "map",
                "global debug hub rendered a map-surface definition")
        end
        window.surface = "map"
        window:rebuildCards()
        assert(#window.definitions == 1 and window.definitions[1].id == "map.one",
            "map debug window retained non-map tools")
        assert(#list.items == 1 and list.items[1].item.kind == "group"
            and list.items[1].item.expanded == false,
            "map debug group should start unexpanded by default")
        Hub.SetGroupExpanded("Map Tools", true)
        assert(#list.items == 2 and list.items[1].item.kind == "group"
            and list.items[2].item.id == "map.one",
            "map debug window rendered the wrong scoped rows")
        Hub.UnregisterTool("map.one")

        Hub.Window.instance = nil

        print("psychopatz_debug_hub_groups_smoke: ok")
    end)

    T.test("debug_hub_registry", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local CLIENT = T.layerRoot("runtime_client")
        package.path = CLIENT .. "?.lua;" .. package.path

        PsychopatzCore = { DebugHub = {} }
        dofile(CLIENT .. "PsychopatzCore/UI/PsychopatzDebugHubRegistry.lua")

        local Hub = PsychopatzCore.DebugHub
        local launched = 0

        assert(Hub.RegisterTool({
            id = "registry.first",
            source = "Registry",
            order = 20,
            title = "First",
            action = function() launched = launched + 1 end,
        }), "valid tool was rejected")
        assert(Hub.RegisterTool({
            id = "registry.second",
            source = "Registry",
            order = 10,
            title = "Second",
            action = function() launched = launched + 1 end,
        }), "second valid tool was rejected")
        assert(Hub.RegisterTool({
            id = "registry.map",
            surface = "map",
            source = "Map Tools",
            order = 5,
            title = "Map Tool",
            action = function() launched = launched + 1 end,
        }), "scoped map tool was rejected")
        assert(not Hub.RegisterTool({ id = "missing-action", title = "Invalid" }),
            "tool without an action was accepted")

        local tools = Hub.GetTools()
        assert(#tools == 3 and tools[1].id == "registry.map",
            "registry ordering changed")
        assert(tools[1].description == "" and tools[1].available(),
            "registry defaults were not applied")

        local mapTools = Hub.GetTools("map")
        assert(#mapTools == 1 and mapTools[1].id == "registry.map",
            "surface filtering did not isolate map tools")
        local mapGroups = Hub.GetToolGroups({ surface = "map" })
        assert(#mapGroups == 1 and mapGroups[1].source == "Map Tools",
            "surface filtering did not isolate map groups")

        local groups = Hub.GetToolGroups()
        assert(#groups == 2 and groups[1].source == "Map Tools"
            and #groups[1].tools == 1 and groups[2].source == "Registry"
            and #groups[2].tools == 2,
            "registry grouping changed")
        assert(groups[1].expanded == false and groups[2].expanded == false,
            "groups should be unexpanded by default")
        Hub.SetGroupExpanded("Registry", true)
        assert(Hub.GetToolGroups()[2].expanded == true,
            "group expansion state was not persisted")
        Hub.SetGroupExpanded("Registry", false)
        assert(Hub.GetToolGroups()[2].expanded == false,
            "group collapse state was not persisted")

        Hub.tools["registry.second"].action()
        assert(launched == 1, "registered action was not retained")

        print("psychopatz_debug_hub_registry_smoke: ok")
    end)

    T.test("debug_settings", function()
        -- uses shared kernel T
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
            T.layerRoot("shared")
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
    end)

    T.test("debug_trace", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("shared")
        package.path = ROOT .. "?.lua;" .. package.path

        PsychopatzCore = {}
        local timestamp = 100
        getTimeInMillis = function() return timestamp end

        local Trace = require "PsychopatzCore/Debug/PsychopatzDebugTrace"
        assert(Trace.IsEnabled() == false, "trace capture was enabled by default")
        assert(Trace.Record({
            source = "test", event = "disabled", data = { secret = "not copied" },
        }) == false, "disabled trace did work")
        assert(#Trace.GetEntries() == 0, "disabled trace retained an entry")

        Trace.SetEnabled(true)
        assert(Trace.Record({
            source = "test", event = "enabled", requestID = "request-1",
            data = { nested = { value = "visible" } },
        }) == true, "enabled trace was rejected")
        assert(#Trace.GetEntries() == 1, "enabled trace was not retained")
        assert(Trace.GetEntries()[1].data.nested.value == "visible",
            "trace payload was not copied")

        Trace.SetMaxEntries(2)
        Trace.Record({ source = "test", event = "second", data = {} })
        Trace.Record({ source = "test", event = "third", data = {} })
        assert(#Trace.GetEntries() == 2, "trace ring buffer exceeded its limit")
        assert(Trace.GetEntries()[1].event == "second", "oldest trace was not evicted")

        Trace.SetEnabled(false)
        assert(#Trace.GetEntries() == 0, "disabling trace did not clear retained payloads")
        print("psychopatz_debug_trace_smoke: ok")
    end)

    T.test("object_name_debug_context", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED = T.layerRoot("shared")
        local CLIENT = T.layerRoot("runtime_client")
        package.path = SHARED .. "?.lua;" .. CLIENT .. "?.lua;" .. package.path

        local authorized = false
        local printed = {}
        local oldPrint = print

        PsychopatzCore = {
            Debug = {
                CanUse = function() return authorized end,
            },
        }
        package.preload["PsychopatzCore/00_PsychopatzCore_Init"] = function()
            return PsychopatzCore
        end

        ISContextMenu = {}
        print = function(message)
            printed[#printed + 1] = tostring(message)
        end

        local Context = require "PsychopatzCore/Debug/PsychopatzObjectNameDebugContext"

        local function newMenu()
            local menu = { options = {} }
            function menu:addOption(name, target, callback)
                local option = { name = name, target = target, callback = callback }
                self.options[#self.options + 1] = option
                return option
            end
            return menu
        end

        local square = {
            getX = function() return 101 end,
            getY = function() return 202 end,
            getZ = function() return 0 end,
        }
        local object = {
            getObjectName = function() return "IsoObject" end,
            getName = function() return nil end,
            getSpriteName = function() return "trash_01_22" end,
            getProperties = function()
                return {
                    get = function(_, key)
                        return key == "CustomName" and "Trash" or nil
                    end,
                }
            end,
            getSquare = function() return square end,
        }
        local player = {}
        local menu = newMenu()

        assert(Context.Add(menu, { object }, player) == nil,
            "object-name option was visible without debug access")
        assert(#menu.options == 0, "unauthorized object-name menu was not empty")

        authorized = true
        local option = Context.Add(menu, { object }, player)
        assert(option and option.name == "[Debug] Grab Object Name",
            "object-name option label was incorrect")
        option.callback()
        assert(#printed == 1, "object-name option did not print a record")
        assert(string.find(printed[1], "resolvedName=Trash", 1, true),
            "resolved tile name was missing")
        assert(string.find(printed[1], "customName=Trash", 1, true),
            "custom tile name was missing")
        assert(string.find(printed[1], "spriteName=trash_01_22", 1, true),
            "sprite name was missing")

        authorized = false
        option.callback()
        assert(#printed == 1, "stale object-name option bypassed debug access")

        print = oldPrint
        print("psychopatz_object_name_debug_context_smoke: ok")
    end)

    T.test("place_debug_context", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED = T.layerRoot("shared")
        local CLIENT = T.layerRoot("runtime_client")
        package.path = SHARED .. "?.lua;" .. CLIENT .. "?.lua;" .. package.path

        local authorized = false
        local printed = {}
        local oldPrint = print

        PsychopatzCore = {
            Debug = {
                CanUse = function() return authorized end,
            },
        }
        package.preload["PsychopatzCore/00_PsychopatzCore_Init"] = function()
            return PsychopatzCore
        end

        print = function(message)
            printed[#printed + 1] = tostring(message)
        end

        local function newMenu()
            local menu = { options = {} }
            function menu:addOption(name, target, callback)
                local option = { name = name, target = target, callback = callback }
                self.options[#self.options + 1] = option
                return option
            end
            return menu
        end

        local function javaList(entries)
            return {
                size = function() return #entries end,
                get = function(_, index) return entries[index + 1] end,
            }
        end

        local townZone = {
            getName = function() return "Rosewood" end,
            getOriginalName = function() return "Rosewood" end,
            getType = function() return "TownZone" end,
            getZ = function() return 0 end,
            getWidth = function() return 40 end,
            getHeight = function() return 40 end,
            getTotalArea = function() return 1600 end,
        }
        local forestZone = {
            getName = function() return "Rosewood Forest" end,
            getOriginalName = function() return "Rosewood Forest" end,
            getType = function() return "Forest" end,
            getZ = function() return 0 end,
            getWidth = function() return 20 end,
            getHeight = function() return 20 end,
        }
        local zombiesZone = {
            getName = function() return "Restaurant" end,
            getOriginalName = function() return "Restaurant" end,
            getType = function() return "ZombiesType" end,
            getZ = function() return 0 end,
            getWidth = function() return 10 end,
            getHeight = function() return 8 end,
            zombiesTypeToSpawn = "Restaurant",
        }
        local foragingZone = {
            getName = function() return "Rosewood Forage" end,
            getOriginalName = function() return "Rosewood Forage" end,
            getType = function() return "ForagingNav" end,
            getZ = function() return 0 end,
            getWidth = function() return 30 end,
            getHeight = function() return 30 end,
        }
        local roomDef = {
            getName = function() return "kitchen" end,
        }
        local square = {
            getX = function() return 101 end,
            getY = function() return 202 end,
            getZ = function() return 0 end,
            getZoneType = function() return "TownZone" end,
            getSquareZombiesType = function() return "Restaurant" end,
            getLootZone = function() return "RestaurantLoot" end,
            getRoomDef = function() return roomDef end,
        }
        local player = {
            getCurrentSquare = function() return square end,
        }
        local metaGrid = {
            getZonesAt = function()
                return javaList({ townZone, forestZone, zombiesZone, foragingZone })
            end,
        }
        local world = {
            getMetaGrid = function() return metaGrid end,
        }
        getWorld = function() return world end
        getZone = function() return forestZone end

        local Context = require "PsychopatzCore/Debug/PsychopatzPlaceDebugContext"
        local menu = newMenu()

        assert(Context.Add(menu, player) == nil,
            "place option was visible without debug access")
        assert(#menu.options == 0, "unauthorized place menu was not empty")

        authorized = true
        local option = Context.Add(menu, player)
        assert(option and option.name == "[Debug] Inspect Current Place",
            "place option label was incorrect")
        option.callback()
        assert(#printed == 1, "place option did not print a record")
        assert(string.find(printed[1], "coords=101,202,0", 1, true),
            "coordinates were missing")
        assert(string.find(printed[1], "town=Rosewood", 1, true),
            "TownZone name was missing")
        assert(string.find(printed[1], "preferredZone=Rosewood Forest:Forest", 1, true),
            "preferred zone was missing")
        assert(string.find(printed[1], "zones=Rosewood:TownZone,Rosewood Forest:Forest,Restaurant:ZombiesType,Rosewood Forage:ForagingNav",
            1, true), "overlapping zones were missing")
        assert(string.find(printed[1], "zoneMetadata=", 1, true),
            "zone metadata section was missing")
        assert(string.find(printed[1], "type=ZombiesType", 1, true),
            "ZombiesType metadata was missing")
        assert(string.find(printed[1], "zombiesTypeToSpawn=Restaurant", 1, true),
            "ZombiesType spawn metadata was missing")
        assert(string.find(printed[1], "type=ForagingNav", 1, true),
            "ForagingNav metadata was missing")
        assert(string.find(printed[1], "size=10x8", 1, true),
            "zone dimensions were missing")
        assert(string.find(printed[1], "squareZoneType=TownZone", 1, true),
            "loaded square zone type was missing")
        assert(string.find(printed[1], "squareZombiesType=Restaurant", 1, true),
            "loaded square ZombiesType was missing")
        assert(string.find(printed[1], "squareLootZone=RestaurantLoot", 1, true),
            "loaded square loot zone was missing")
        assert(string.find(printed[1], "room=kitchen", 1, true),
            "room name was missing")

        authorized = false
        option.callback()
        assert(#printed == 1, "stale place option bypassed debug access")

        print = oldPrint
        print("psychopatz_place_debug_context_smoke: ok")
    end)

    T.test("zombie_population_debug_context", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED = T.layerRoot("shared")
        local CLIENT = T.layerRoot("runtime_client")
        package.path = SHARED .. "?.lua;" .. CLIENT .. "?.lua;" .. package.path

        local authorized = true
        local chunkLoaded = false
        local printed = {}
        local oldPrint = print

        PsychopatzCore = {
            Debug = {
                CanUse = function() return authorized end,
            },
            Translation = {
                GetKey = function(_, fallback) return fallback end,
            },
        }
        package.preload["PsychopatzCore/00_PsychopatzCore_Init"] = function()
            return PsychopatzCore
        end

        print = function(message)
            printed[#printed + 1] = tostring(message)
        end

        local metaChunk = {
            getUnadjustedZombieIntensity = function() return 128 end,
            getZombieIntensity = function(_, deterministic)
                assert(deterministic == false,
                    "population debug must request deterministic intensity")
                return 6.5
            end,
        }

        local zombieType = {
            getName = function() return "Office" end,
            getType = function() return "ZombiesType" end,
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getWidth = function() return 8 end,
            getHeight = function() return 8 end,
        }

        local metaGrid = {
            getChunkDataFromTile = function(_, x, y)
                assert(x == -1 and y == 80, "map coordinates were not normalized")
                return metaChunk
            end,
            isChunkLoaded = function(_, physicalX, physicalY)
                assert(physicalX == -1 and physicalY == 8,
                    "loaded check did not use physical chunk coordinates")
                return chunkLoaded
            end,
            getZonesAt = function()
                return {
                    size = function() return 1 end,
                    get = function() return zombieType end,
                }
            end,
        }

        getWorld = function()
            return {
                getMetaGrid = function() return metaGrid end,
                getCell = function()
                    if not chunkLoaded then
                        error("unloaded population inspection must not access the cell")
                    end
                    return {
                        getZombieList = function()
                            local zombies = {
                                { getX = function() return -5 end, getY = function() return 85 end },
                                { getX = function() return -1 end, getY = function() return 89 end },
                                { getX = function() return 5 end, getY = function() return 85 end },
                            }
                            return {
                                size = function() return #zombies end,
                                get = function(_, index) return zombies[index + 1] end,
                            }
                        end,
                    }
                end,
            }
        end

        local Context = require
            "PsychopatzCore/Debug/PsychopatzZombiePopulationDebugContext"
        assert(Context.InspectCoordinates({}, -0.25, 80.75, 0, "map"),
            "population inspection did not complete")
        assert(#printed == 1, "population inspection did not print one record")
        assert(string.find(printed[1], "metaChunk=-1,10", 1, true),
            "meta chunk coordinates were incorrect")
        assert(string.find(printed[1], "physicalChunk=-1,8", 1, true),
            "physical chunk coordinates were incorrect")
        assert(string.find(printed[1], "loaded=false", 1, true),
            "unloaded state was missing")
        assert(string.find(printed[1], "exactCount=<nil>", 1, true),
            "unloaded inspection reported an exact count")
        assert(string.find(printed[1], "estimatedCount=7", 1, true),
            "deterministic estimate was missing")
        assert(string.find(printed[1], "rawIntensity=128", 1, true),
            "raw intensity was missing")
        assert(string.find(printed[1], "zombiesType=Office", 1, true),
            "zombie type was missing")

        chunkLoaded = true
        assert(Context.InspectCoordinates({}, -0.25, 80.75, 0, "map"),
            "loaded population inspection did not complete")
        assert(string.find(printed[2], "loaded=true", 1, true),
            "loaded state was missing")
        assert(string.find(printed[2], "exactCount=2", 1, true),
            "loaded exact count was incorrect")
        assert(string.find(printed[2], "confidence=exact-loaded-chunk", 1, true),
            "loaded confidence was incorrect")

        authorized = false
        assert(not Context.InspectCoordinates({}, 1, 1, 0, "map"),
            "population inspection bypassed debug access")
        assert(#printed == 2, "unauthorized population inspection printed output")

        print = oldPrint
        print("psychopatz_zombie_population_debug_context_smoke: ok")
    end)

    T.test("registry_audit_window_snapshot", function()
        T.addPackagePaths({ { "PsychopatzCore", "shared" }, { "PsychopatzCore", "client" } })
        local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"
        local PC_Util = require "PsychopatzCore/Collections/PC_Util"
        PC_Util.ResetBoundariesForTests()

        local reg = PC_Registry.New("Test.DebugAudit", {
            validate = function(e) return type(e.run) == "function", "run_required" end,
        })
        reg:Register("ok_entry", { run = function() return 1 end }, { owner = "BaseMod" })
        reg:Register("bad_entry", {}, { owner = "BrokenAddon" })
        reg:Register("boom_entry", { run = function() error("kaboom") end }, { owner = "BoomAddon" })
        reg:Extend("future_entry", { x = 1 }, { owner = "EarlyAddon" })
        reg:CallSafe("boom_entry", "run")

        local AuditWindow = require "PsychopatzCore/UI/PsychopatzRegistryAuditWindow"
        local snap = AuditWindow.BuildSnapshot("DebugAudit")
        T.equal(#snap.rows, 1, "filter isolates Test.DebugAudit")
        local row = snap.rows[1]
        T.equal(row.status, "DEGRADED", "degraded callback elevates status to DEGRADED")
        T.equal(row.rejectedCount, 1, "rejected addon registration counted")
        T.equal(row.pendingCount, 1, "queued early Extend counted")
        T.equal(row.degradedCount, 1, "degraded boundary callback counted")

        local details = AuditWindow.BuildDetailLines(row)
        T.truthy(#details >= 6, "detail lines include owners, degraded, rejected, and pending sections")
        reg:ResetForTests()
    end)
end)

return T.finish("debug_profiler_kernel.debug_hub_tools")
