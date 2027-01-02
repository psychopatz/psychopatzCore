-- Consolidated PsychopatzCore domain test suite: ui_preview_map/map_and_preview (8 cases)
-- @allow-fault-injection: internal Core unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("ui_preview_map.map_and_preview", function()
    T.test("character_creation_extension", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT =
            T.path("runtime_client", "PsychopatzCore/")

        local function assertEqual(actual, expected, label)
            if actual ~= expected then
                error((label or "assertEqual") .. ": expected="
                    .. tostring(expected) .. " actual=" .. tostring(actual))
            end
        end

        local function assertTrue(value, label)
            if not value then error(label or "expected true") end
        end

        local function traitDefinition(id)
            return {
                getType = function()
                    return { getName = function() return id end }
                end,
            }
        end

        CharacterCreationProfession = {
            populateTraitList = function(self, list)
                self.populationCalls = (self.populationCalls or 0) + 1
                list.items = {}
                return "populated"
            end,
            create = function(self)
                self.created = true
                return "created"
            end,
            repopulateTraitLists = function(self)
                self.repopulateCalls = (self.repopulateCalls or 0) + 1
                return "repopulated"
            end,
            onSelectProf = function(self, profession)
                self.profession = profession
                return "profession"
            end,
            setVisible = function(self, visible)
                self.visible = visible
                return "visible"
            end,
            loadBuild = function(self)
                self.loaded = true
                return "loaded"
            end,
            resetBuild = function(self)
                self.reset = "build"
                return "reset-build"
            end,
            resetTraits = function(self)
                self.reset = "traits"
                return "reset-traits"
            end,
            randomizeTraits = function(self)
                self.randomized = true
                return "randomized"
            end,
        }
        package.preload["OptionScreens/CharacterCreationProfession"] =
            function() return CharacterCreationProfession end

        PsychopatzCore = { Traits = {} }
        PsychopatzCore.Traits.GetDefinitions = function() return {} end
        PsychopatzCore.Traits.EngineTraits = {}
        rawset(_G, "T", nil)

        dofile(ROOT .. "Traits/PsychopatzTraitCharacterCreation.lua")
        local Extension = PsychopatzCore.CharacterCreationExtension
        assertTrue(Extension ~= nil, "extension registry exists")
        assertEqual(Extension.VERSION, 1, "extension version")

        local events = {}
        local provider = {
            onEvent = function(screen, payload)
                events[#events + 1] = {
                    kind = payload.event,
                    reason = payload.reason,
                    screen = screen,
                    selected = payload.selectedTraitIDs,
                }
            end,
        }
        local ok, reason = Extension.Register("test.provider", provider)
        assertTrue(ok, "provider registered: " .. tostring(reason))
        local sameOK, sameReason = Extension.Register("test.provider", provider)
        assertTrue(sameOK, "provider registration idempotent: " .. tostring(sameReason))
        local rejected = Extension.Register("test.provider", { onEvent = function() end })
        assertEqual(rejected, false, "provider ID collision rejected")

        local screen = setmetatable({
            listboxTraitSelected = {
                items = {
                    { item = traitDefinition("pnc:pnc_hasbrother") },
                    { item = traitDefinition("pnc:pnc_hasbrother") },
                    { item = traitDefinition("pnc:pnc_hasfriend") },
                },
            },
        }, { __index = CharacterCreationProfession })

        local selected = Extension.ReadSelectedTraitIDs(screen)
        assertEqual(#selected, 2, "selected trait IDs are deduplicated")
        assertEqual(selected[1], "pnc:pnc_hasbrother", "first selected trait")
        assertEqual(selected[2], "pnc:pnc_hasfriend", "second selected trait")

        assertEqual(screen:repopulateTraitLists(), "repopulated",
            "normal screen uses extension wrapper")
        assertEqual(screen:onSelectProf("occupation"), "profession",
            "profession change uses extension wrapper")
        assertEqual(screen:create(), "created", "screen creation uses extension wrapper")
        assertEqual(screen:setVisible(true), "visible", "show uses extension wrapper")
        assertEqual(screen:setVisible(false), "visible", "hide uses extension wrapper")
        assertEqual(CharacterCreationProfession.loadBuild(screen, {}), "loaded",
            "build load uses extension wrapper")
        assertEqual(screen:resetBuild(), "reset-build", "build reset uses wrapper")
        assertEqual(screen:resetTraits(), "reset-traits", "trait reset uses wrapper")
        assertEqual(screen:randomizeTraits(), "randomized",
            "randomize uses extension wrapper")

        local CoopCharacterCreationProfession = setmetatable({
            __index = CharacterCreationProfession,
        }, { __index = CharacterCreationProfession })
        local coopScreen = setmetatable({
            listboxTraitSelected = { items = {
                { item = traitDefinition("pnc:pnc_hassister") },
            } },
        }, { __index = CoopCharacterCreationProfession })
        local beforeCoop = #events
        coopScreen:repopulateTraitLists()
        assertEqual(#events, beforeCoop + 1,
            "co-op inherited screen uses the same extension path")
        assertEqual(events[#events].screen, coopScreen,
            "co-op event carries the co-op screen")
        assertEqual(events[#events].selected[1], "pnc:pnc_hassister",
            "co-op event reads actual selected traits")

        local kinds = {}
        for index = 1, #events do kinds[events[index].kind] = true end
        assertTrue(kinds[Extension.EVENT_TRAIT_SET_CHANGED],
            "trait-set event emitted")
        assertTrue(kinds[Extension.EVENT_SCREEN_CREATED],
            "created event emitted")
        assertTrue(kinds[Extension.EVENT_SCREEN_SHOWN],
            "shown event emitted")
        assertTrue(kinds[Extension.EVENT_SCREEN_HIDDEN],
            "hidden event emitted")
        assertTrue(kinds[Extension.EVENT_BUILD_LOADED],
            "load event emitted")
        assertTrue(kinds[Extension.EVENT_BUILD_RESET],
            "reset event emitted")
        assertTrue(kinds[Extension.EVENT_RANDOMIZED],
            "randomize event emitted")

        print("psychopatz_character_creation_extension_smoke: ok")
    end)

    T.test("map_debug_menu", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local CLIENT = T.layerRoot("runtime_client")
        package.path = CLIENT .. "?.lua;" .. package.path

        PsychopatzCore = {
            Translation = {
                GetKey = function(key, fallback) return fallback or key end,
            },
        }

        ISPanel = {}
        function ISPanel:derive()
            local child = {}
            setmetatable(child, { __index = self })
            child.__index = child
            return child
        end
        function ISPanel:new(x, y, width, height)
            local panel = {
                x = x, y = y, width = width, height = height,
                children = {}, visible = true,
            }
            setmetatable(panel, { __index = self })
            return panel
        end
        function ISPanel:initialise() end
        function ISPanel:createChildren() end
        function ISPanel:instantiate() self:createChildren() end
        function ISPanel:addChild(child) self.children[#self.children + 1] = child end
        function ISPanel:addToUIManager() end
        function ISPanel:removeFromUIManager() end
        function ISPanel:bringToTop() end
        function ISPanel:setAlwaysOnTop() end
        function ISPanel:setCapture() end
        function ISPanel:setVisible(value) self.visible = value end
        function ISPanel:setHeight(value) self.height = value end

        ISButton = {}
        function ISButton:new(x, y, width, height, title, target, onclick)
            local button = {
                x = x, y = y, width = width, height = height,
                title = title, target = target, onclick = onclick,
                visible = true, enable = true,
            }
            setmetatable(button, { __index = self })
            return button
        end
        function ISButton:initialise() end
        function ISButton:instantiate() end
        function ISButton:setY(value) self.y = value end
        function ISButton:setTitle(value) self.title = value end
        function ISButton:setEnable(value) self.enable = value end
        function ISButton:setVisible(value) self.visible = value end

        package.preload["ISUI/ISPanel"] = function() return ISPanel end
        package.preload["ISUI/ISButton"] = function() return ISButton end

        getCore = function()
            return {
                getScreenWidth = function() return 1280 end,
                getScreenHeight = function() return 720 end,
            }
        end

        local Hub = require "PsychopatzCore/UI/PsychopatzDebugHubRegistry"
        local enabled = false
        Hub.RegisterTool({
            id = "map.toggle",
            surface = "map",
            source = "Map Tools",
            title = "Toggle",
            menuTitle = function()
                return enabled and "TEST DEBUG: ON" or "TEST DEBUG: OFF"
            end,
            description = "Toggle test state.",
            action = function()
                enabled = not enabled
                return true
            end,
        })
        Hub.RegisterTool({
            id = "global.tool",
            title = "Global Tool",
            action = function() return true end,
        })

        local Menu = require "PsychopatzCore/UI/Map/PsychopatzMapDebugMenu"
        local modal = Menu.Open()
        local toggle = assert(modal.entryButtons["map.toggle"],
            "map toggle was not rendered")
        assert(not modal.entryButtons["global.tool"],
            "global Debug Hub tool leaked into the map debug menu")
        assert(toggle.title == "TEST DEBUG: OFF",
            "map toggle did not render its OFF state")
        assert(modal:onButton(toggle), "map toggle did not activate")
        assert(enabled and toggle.title == "TEST DEBUG: ON",
            "map toggle did not refresh its ON state")
        Menu.Close()
        assert(Menu.instance == nil, "map debug menu did not close")
        assert(PsychopatzMapDebugWindow.instance == nil,
            "map debug window singleton survived close")
        local reopened = Menu.Open()
        assert(reopened ~= modal, "map debug menu reused a closed window")
        Menu.Close()
        assert(PsychopatzMapDebugWindow.instance == nil,
            "reopened map debug window did not close")

        print("psychopatz_map_debug_menu_smoke: PASS")
    end)

    T.test("map_debug_tools", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local CLIENT = T.layerRoot("runtime_client")
        package.path = CLIENT .. "?.lua;" .. package.path

        local toolbar = {}
        local debugTools = {}
        local actions = {}
        local requests = 0
        local inspection = false
        local authorized = true
        local debugMenuOpens = 0
        local debugMenuMap = nil
        local mapMenuEntries = {}
        local mapMenuCloses = 0

        local Host = {
            Tools = {
                Register = function(id, definition)
                    toolbar[id] = definition
                    return true
                end,
            },
        }
        package.preload["PsychopatzCore/UI/Map/PsychopatzMapHost"] =
            function() return Host end

        local MapMenu = {
            Register = function(id, definition)
                mapMenuEntries[id] = definition
                return true
            end,
            Close = function()
                mapMenuCloses = mapMenuCloses + 1
            end,
        }
        package.preload["PsychopatzCore/UI/Map/PsychopatzMapToolsMenu"] =
            function() return MapMenu end

        local DebugMenu = {
            Open = function(map)
                debugMenuOpens = debugMenuOpens + 1
                debugMenuMap = map
                return true
            end,
            Close = function() end,
        }
        package.preload["PsychopatzCore/UI/Map/PsychopatzMapDebugMenu"] =
            function() return DebugMenu end

        local Hub = {
            RegisterTool = function(definition)
                debugTools[definition.id] = definition
                return true
            end,
        }
        package.preload["PsychopatzCore/UI/PsychopatzDebugHubRegistry"] =
            function() return Hub end

        local Client = {
            IsDebugPresentationEnabled = function() return inspection end,
            SetDebugPresentationEnabled = function(value)
                inspection = value
                return true
            end,
            Selection = { selectedActorID = "actor:selected", trackedActorID = nil },
        }
        function Client.RequestDiscovery()
            requests = requests + 1
            return true, "requested"
        end
        function Client.DiscoveryAction(action, args)
            actions[#actions + 1] = { action = action, args = args }
            return true, "sent"
        end
        function Client.SetTracked(actorID)
            Client.Selection.trackedActorID = actorID
            return Client.Selection
        end
        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
        ] = function() return Client end
        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldPresence"
        ] = function()
            return { IsOverrideEnabled = function() return false end }
        end

        PsychopatzCore = {
            Debug = { CanUse = function() return authorized end },
            DebugHub = {},
        }
        getSpecificPlayer = function() return {} end

        local loaded = dofile(
            CLIENT .. "PsychopatzCore/UI/Map/PsychopatzMapDebugTools.lua"
        )
        assert(loaded == Hub, "Core map debug tools did not return the Debug Hub")

        local function debug(id)
            return assert(debugTools["psychopatz.map." .. id],
                "missing Debug Hub tool: " .. id)
        end

        debug("discovery_refresh")
        assert(debugTools["psychopatz.map.discovery_all_signals"] == nil,
            "redundant partial signal reveal button should be removed")
        debug("discovery_all")
        assert(debugTools["psychopatz.map.discovery_all_groups"] == nil,
            "redundant partial group reveal button should be removed")
        assert(debugTools["psychopatz.map.discovery_all_communities"] == nil,
            "redundant partial community reveal button should be removed")
        debug("discovery_reset")
        debug("actor_debug_presentation")
        debug("corridor_graph")
        local presenceOverride = debug("actor_presence_override")
        assert(not presenceOverride.available(),
            "presence override must stay gated when its Core setting is disabled")
        debug("marker_diagnostics")
        assert(toolbar["PsychopatzCore:tracking_hub"],
            "Core Tracked Targets hub was not registered as a toolbar tool")
        assert(toolbar["PsychopatzCore:track_selected"] == nil,
            "legacy manual 'Track selected survivor' button must be removed from toolbar")
        assert(not toolbar["PsychopatzCore:debug"],
            "Core Debug button still leaked into the map toolbar")
        local debugMenu = assert(mapMenuEntries["PsychopatzCore:map_debug"],
            "Core Debug entry was not registered inside Map Tools")
        assert(debugMenu.visible() and debugMenu.enabled(),
            "authorized map Debug entry was not available")

        debug("discovery_refresh").action()
        debug("discovery_all").action()
        debug("discovery_reset").action()
        assert(requests == 1, "Core discovery refresh did not use Core transport")
        assert(#actions == 2, "Core discovery debug actions did not use Core transport")
        assert(actions[1].action == "debug_discover_all"
            and actions[1].args.scope == "all",
            "Core all-discovery scope changed")
        assert(actions[2].action == "debug_reset",
            "Core discovery reset action changed")

        local hubTool = toolbar["PsychopatzCore:tracking_hub"]
        assert(type(hubTool.title) == "function",
            "Core tracking hub button must expose dynamic title")

        local inspectionTool = debug("actor_debug_presentation")
        assert(inspectionTool.available(), "authorized Debug Hub tool hidden")
        assert(inspectionTool.menuTitle() == "BYPASS KNOWLEDGE (REVEAL ALL): OFF",
            "map debug toggle did not expose its OFF state")
        assert(inspectionTool.action() and inspection,
            "Debug Hub inspection tool did not enable inspection")
        assert(inspectionTool.menuTitle() == "BYPASS KNOWLEDGE (REVEAL ALL): ON",
            "map debug toggle did not expose its ON state")
        assert(inspectionTool.action() and not inspection,
            "Debug Hub inspection tool did not disable inspection")

        authorized = false
        assert(not inspectionTool.available(),
            "Debug Hub tool remained available without permission")
        assert(debugMenu.visible() == false and debugMenu.enabled() == false,
            "map Debug entry remained available without permission")
        authorized = true
        assert(debugMenu.onActivate(),
            "Map Tools Debug entry did not open the map debug menu")
        assert(debugMenuOpens == 1, "map Debug opened the wrong surface")
        assert(debugMenuMap == nil,
            "map Debug passed an unexpected map object in the isolated smoke")
        assert(mapMenuCloses == 0,
            "map Debug used the broad menu close lifecycle instead of closing its window")
        print("psychopatz_map_debug_tools_smoke: PASS")
    end)

    T.test("map_host", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local CLIENT = T.layerRoot("runtime_client")
        package.path = CLIENT .. "?.lua;" .. package.path

        local calls = {}

        ISButton = {}
        function ISButton:new(x, y, width, height, title, target, onclick)
            local button = {
                x = x, y = y, width = width, height = height,
                title = title, target = target, onclick = onclick,
                visible = true, enable = true,
            }
            setmetatable(button, { __index = self })
            return button
        end
        function ISButton:initialise() end
        function ISButton:instantiate() end
        function ISButton:setX(v) self.x = v end
        function ISButton:setY(v) self.y = v end
        function ISButton:setHeight(v) self.height = v end
        function ISButton:setVisible(v) self.visible = v end
        function ISButton:setEnable(v) self.enable = v end
        function ISButton:setTitle(v) self.title = v end

        ISContextMenu = {}
        function ISContextMenu.get()
            local context = { options = {} }
            function context:addOption(title)
                self.options[#self.options + 1] = title
            end
            return context
        end

        ISWorldMap = {
            createChildren = function(self)
                calls[#calls + 1] = "vanilla_create"
                self.buttonPanel = { x = 300, y = 400, height = 32 }
            end,
            prerender = function() calls[#calls + 1] = "vanilla_pre" end,
            render = function() calls[#calls + 1] = "vanilla_render" end,
            onRightMouseUp = function(self, x, y)
                local context = ISContextMenu.get(self.playerNum or 0, x, y)
                context:addOption("vanilla")
                self.lastContext = context
                return false
            end,
            close = function() calls[#calls + 1] = "vanilla_close" return "closed" end,
        }

        package.preload["ISUI/Maps/ISWorldMap"] = function() return ISWorldMap end
        package.preload["ISUI/ISButton"] = function() return ISButton end
        package.preload["ISUI/ISContextMenu"] = function() return ISContextMenu end

        PsychopatzCore = {}
        local Host = require "PsychopatzCore/UI/Map/PsychopatzMapHost"

        assert(ISWorldMap._psychopatzCoreMapHostPatched == true,
            "Core map host did not install")
        local patchedRender = ISWorldMap.render

        assert(Host.Overlays.Register("late", {
            order = 20,
            render = function() calls[#calls + 1] = "late" end,
        }))
        assert(Host.Overlays.Register("early", {
            order = 10,
            render = function() calls[#calls + 1] = "early" end,
        }))
        assert(Host.Overlays.Register("broken", {
            order = 15,
            render = function() error("fixture") end,
        }))

        local contextAugmented = 0
        assert(Host.Contexts.Register("context", {
            order = 10,
            available = function() return true end,
            augment = function(_, context)
                context:addOption("extension")
                contextAugmented = contextAugmented + 1
                return true
            end,
        }))

        local activated = 0
        assert(Host.Tools.Register("tool", {
            order = 10,
            field = "testToolButton",
            title = "Tool",
            width = 80,
            onActivate = function() activated = activated + 1 return true end,
        }))

        local map = {
            children = {},
            playerNum = 0,
            addChild = function(self, child) self.children[#self.children + 1] = child end,
            getAbsoluteX = function() return 0 end,
            getAbsoluteY = function() return 0 end,
        }
        setmetatable(map, { __index = ISWorldMap })

        map:createChildren()
        assert(map.testToolButton, "registered Core map tool was not attached")
        map.testToolButton.onclick()
        assert(activated == 1, "map tool action was not called")
        map:render()
        map:onRightMouseUp(20, 30)
        assert(contextAugmented == 1, "map context provider did not run")
        assert(map.lastContext and #map.lastContext.options == 2,
            "vanilla and Core context options did not coexist")
        assert(map.lastContext.options[1] == "vanilla"
            and map.lastContext.options[2] == "extension",
            "map context extension order changed")

        local captured = 0
        assert(Host.Input.Register("test.capture", {
            order = 1000,
            onMouseDown = function(_, x, y)
                captured = x + y
                return true
            end,
        }), "map input capture registration failed")
        assert(map:onMouseDown(20, 30) == true,
            "active map input capture did not consume world input")
        assert(captured == 50, "map input capture did not receive world coordinates")
        assert(Host.Input.Unregister("test.capture"),
            "map input capture unregistration failed")
        assert(map:onMouseDown(20, 30) == false,
            "map input capture leaked after unregistration")

        local renderIndex = {}
        for i, value in ipairs(calls) do renderIndex[value] = i end
        assert(renderIndex.vanilla_render
            and renderIndex.early > renderIndex.vanilla_render
            and renderIndex.late > renderIndex.early,
            "Core overlays did not render after vanilla in stable order")

        -- Reloading must not stack a second map patch.
        package.loaded["PsychopatzCore/UI/Map/PsychopatzMapHost"] = nil
        local reloaded = require "PsychopatzCore/UI/Map/PsychopatzMapHost"
        assert(reloaded.Overlays == Host.Overlays, "registry identity changed on reload")
        assert(ISWorldMap.render == patchedRender, "Core map host patched twice")

        assert(Host.Overlays.Unregister("broken"), "overlay unregister failed")
        assert(Host.Tools.Unregister("tool"), "tool unregister failed")
        assert(Host.Contexts.Unregister("context"), "context unregister failed")

        print("psychopatz_map_host_smoke: PASS")
    end)

    T.test("map_marker_diagnostics", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local CLIENT = T.layerRoot("runtime_client")
        package.path = CLIENT .. "?.lua;" .. package.path

        PsychopatzCore = {}
        local Diagnostics = require
            "PsychopatzCore/UI/Map/PsychopatzMapMarkerDiagnostics"

        assert(Diagnostics.RegisterSource("test:marker", {
            kind = "actor",
            priority = 10,
            list = function()
                return {
                    {
                        actorID = "actor:materialized",
                        provider = "DTLive",
                        providerState = "materialized",
                        bodyID = "body:1",
                        position = { x = 10, y = 20, z = 0 },
                    },
                    {
                        id = "actor:abstract",
                        provider = "DTAbstract",
                        providerState = "abstract",
                        position = { x = 30, y = 40, z = 0 },
                    },
                }
            end,
        }), "marker diagnostic source registration failed")

        assert(Diagnostics.SetEnabled(true), "marker diagnostics did not enable")
        local rows = Diagnostics.List()
        assert(#rows == 2, "marker diagnostics did not aggregate provider rows")
        assert(rows[1].source == "test:marker", "marker source was not normalized")
        local summary = Diagnostics.Summarize(rows)
        assert(summary.total == 2, "marker diagnostic summary count changed")
        assert(summary.byKind.actor == 2, "marker diagnostic kind count changed")
        assert(summary.byPresence.materialized == 1,
            "materialized marker presence was not retained")
        assert(summary.byPresence.abstract == 1,
            "abstract marker presence was not retained")
        assert(Diagnostics.UnregisterSource("test:marker"),
            "marker diagnostic source did not unregister")

        print("psychopatz_map_marker_diagnostics_smoke: PASS")
    end)

    T.test("map_place_debug_context", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED = T.layerRoot("shared")
        local CLIENT = T.layerRoot("runtime_client")
        package.path = SHARED .. "?.lua;" .. CLIENT .. "?.lua;" .. package.path

        local authorized = true
        local baseAllowsMapContext = true
        local printed = {}
        local contexts = {}
        local squareCalls = 0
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

        local function newMenu()
            local menu = { options = {} }
            function menu:addOption(name, target, callback)
                local option = {
                    name = name,
                    target = target,
                    callback = callback,
                }
                self.options[#self.options + 1] = option
                return option
            end
            return menu
        end

        ISContextMenu = {
            get = function(playerNum, x, y)
                local context = newMenu()
                context.playerNum = playerNum
                context.x = x
                context.y = y
                contexts[#contexts + 1] = context
                return context
            end,
        }
        package.preload["ISUI/ISContextMenu"] = function()
            return ISContextMenu
        end

        local townZone = {
            getName = function() return "Muldraugh" end,
            getOriginalName = function() return "Muldraugh" end,
            getType = function() return "TownZone" end,
            getZ = function() return 0 end,
            getWidth = function() return 100 end,
            getHeight = function() return 100 end,
        }
        local moddedZone = {
            getName = function() return "Custom Valley" end,
            getType = function() return "ModdedRegion" end,
        }
        local zombiesZone = {
            getName = function() return "Office" end,
            getOriginalName = function() return "Office" end,
            getType = function() return "ZombiesType" end,
            getZ = function() return 0 end,
            getWidth = function() return 12 end,
            getHeight = function() return 9 end,
        }
        local foragingZone = {
            getName = function() return "Forest Forage" end,
            getType = function() return "ForagingNav" end,
            getZ = function() return 0 end,
            getWidth = function() return 50 end,
            getHeight = function() return 50 end,
        }
        local roomDef = {
            getName = function() return "warehouse" end,
        }
        local metaGrid = {
            getZonesAt = function()
                return {
                    size = function() return 4 end,
                    get = function(_, index)
                        if index == 0 then return townZone end
                        if index == 1 then return moddedZone end
                        if index == 2 then return zombiesZone end
                        return foragingZone
                    end,
                }
            end,
            getRoomAt = function() return roomDef end,
        }
        getWorld = function()
            return { getMetaGrid = function() return metaGrid end }
        end
        getZone = function() return townZone end
        getSquare = function()
            squareCalls = squareCalls + 1
            return nil
        end

        local player = {
            getZ = function() return 2 end,
        }
        getSpecificPlayer = function() return player end

        ISWorldMap = {
            onRightMouseUp = function(self, x, y)
                if not baseAllowsMapContext then
                    return false
                end
                local context = ISContextMenu.get(
                    self.playerNum,
                    x + self:getAbsoluteX(),
                    y + self:getAbsoluteY()
                )
                context:addOption("Vanilla Map Option", self, function() end)
                return true
            end,
        }
        package.preload["ISUI/Maps/ISWorldMap"] = function()
            return ISWorldMap
        end

        local MapContext = require
            "PsychopatzCore/Debug/PsychopatzPlaceDebugMapContext"
        assert(MapContext.Installed, "map place context was not installed")

        local map = {
            playerNum = 0,
            mapAPI = {
                uiToWorldX = function(_, x) return x + 500.75 end,
                uiToWorldY = function(_, _, y) return y + 600.25 end,
            },
            getAbsoluteX = function() return 100 end,
            getAbsoluteY = function() return 200 end,
        }
        setmetatable(map, { __index = ISWorldMap })

        local firstResult = map:onRightMouseUp(10, 20)
        assert(firstResult == true, "map right click did not preserve the vanilla result")
        assert(#contexts == 1, "vanilla map context was not captured")
        assert(#contexts[1].options == 3,
            "map debug options were not appended to the vanilla context")
        assert(contexts[1].options[1].name == "Vanilla Map Option",
            "vanilla map option was not preserved")
        assert(contexts[1].options[2].name == "[Debug] Inspect Map Place",
            "map place option label was incorrect")
        assert(contexts[1].options[3].name == "[Debug] Inspect Zombie Population",
            "map zombie population option label was incorrect")
        contexts[1].options[2].callback()
        assert(#printed == 1, "map place option did not print a record")
        assert(string.find(printed[1], "source=map", 1, true),
            "map inspection did not identify its source")
        assert(string.find(printed[1], "coords=510,620,2", 1, true),
            "map world coordinates were not converted or normalized")
        assert(string.find(printed[1], "town=Muldraugh", 1, true),
            "map TownZone name was missing")
        assert(string.find(printed[1], "zones=Muldraugh:TownZone,Custom Valley:ModdedRegion,Office:ZombiesType,Forest Forage:ForagingNav",
            1, true), "map metadata zones were missing")
        assert(string.find(printed[1], "type=ZombiesType", 1, true),
            "map ZombiesType metadata was missing")
        assert(string.find(printed[1], "type=ForagingNav", 1, true),
            "map ForagingNav metadata was missing")
        assert(string.find(printed[1], "room=warehouse", 1, true),
            "map metadata room was missing")
        contexts[1].options[3].callback()
        assert(#printed == 2, "map zombie population option did not print a record")
        assert(string.find(printed[2], "Inspect Zombie Population", 1, true),
            "map zombie population output label was missing")
        assert(string.find(printed[2], "source=map", 1, true),
            "map zombie population output source was missing")
        assert(squareCalls == 0, "map inspection required a loaded square")

        authorized = false
        contexts[1].options[2].callback()
        assert(#printed == 2, "stale map option bypassed debug access")

        authorized = true
        baseAllowsMapContext = false
        local fallbackResult = map:onRightMouseUp(30, 40)
        assert(fallbackResult == true,
            "Core debug access did not create a map context when vanilla declined")
        assert(#contexts == 2 and #contexts[2].options == 2,
            "fallback map context did not contain the debug option")

        print = oldPrint
        print("psychopatz_map_place_debug_context_smoke: ok")
    end)

    T.test("map_tools_menu", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local CLIENT = T.layerRoot("runtime_client")
        package.path = CLIENT .. "?.lua;" .. package.path

        local activated = 0

        ISButton = {}
        function ISButton:new(x, y, width, height, title, target, onclick)
            return setmetatable({
                x = x,
                y = y,
                width = width,
                height = height,
                title = title,
                target = target,
                onclick = onclick,
                visible = true,
                enable = true,
            }, { __index = self })
        end
        function ISButton:initialise() end
        function ISButton:instantiate() end
        function ISButton:setX(value) self.x = value end
        function ISButton:setY(value) self.y = value end
        function ISButton:setHeight(value) self.height = value end
        function ISButton:setVisible(value) self.visible = value end
        function ISButton:setEnable(value) self.enable = value end
        function ISButton:setTitle(value) self.title = value end

        ISPanel = {}
        function ISPanel:derive()
            local child = {}
            setmetatable(child, { __index = self })
            child.__index = child
            return child
        end
        function ISPanel:new(x, y, width, height)
            return setmetatable({
                x = x,
                y = y,
                width = width,
                height = height,
                children = {},
                visible = true,
            }, { __index = self })
        end
        function ISPanel:initialise() end
        function ISPanel:createChildren() end
        function ISPanel:instantiate() self:createChildren() end
        function ISPanel:addChild(child) self.children[#self.children + 1] = child end
        function ISPanel:addToUIManager() end
        function ISPanel:removeFromUIManager() end
        function ISPanel:bringToTop() end
        function ISPanel:setAlwaysOnTop() end
        function ISPanel:setCapture() end
        function ISPanel:setVisible(value) self.visible = value end
        function ISPanel:setHeight(value) self.height = value end
        function ISPanel:drawRect() end
        function ISPanel:drawRectBorder() end
        function ISPanel:drawTextCentre() end

        ISContextMenu = {}
        function ISContextMenu.get()
            return { addOption = function() end }
        end

        ISWorldMap = {
            createChildren = function(self)
                self.buttonPanel = { x = 300, y = 400, height = 32 }
            end,
            prerender = function() end,
            render = function() end,
            close = function(self) self.closed = true end,
            onMouseDown = function() end,
            onMouseMove = function() end,
            onMouseMoveOutside = function() end,
            onMouseUp = function() end,
            onMouseUpOutside = function() end,
            onRightMouseDown = function() end,
            onRightMouseUp = function() end,
        }

        package.preload["ISUI/Maps/ISWorldMap"] = function() return ISWorldMap end
        package.preload["ISUI/ISButton"] = function() return ISButton end
        package.preload["ISUI/ISPanel"] = function() return ISPanel end
        package.preload["ISUI/ISContextMenu"] = function() return ISContextMenu end

        getTexture = function(path) return path end
        getText = function(key) return key end
        getCore = function()
            return {
                getScreenWidth = function() return 1280 end,
                getScreenHeight = function() return 720 end,
            }
        end

        PsychopatzCore = {
            Translation = { GetKey = function(_, key, fallback) return fallback or key end },
            Debug = { CanUse = function() return true end },
        }

        local Menu = require "PsychopatzCore/UI/Map/PsychopatzMapToolsMenu"
        local entryID = "test.map_tools_entry"
        Menu.Unregister(entryID)
        assert(Menu.Register(entryID, {
            order = 10,
            title = "Test tool",
            tooltip = "Test tooltip",
            onActivate = function()
                activated = activated + 1
                return true
            end,
        }), "Core map menu rejected a valid entry")

        local map = { children = {}, addChild = ISPanel.addChild }
        setmetatable(map, { __index = ISWorldMap })
        map:createChildren()

        assert(map.psychopatzMapToolsButton, "Core map tools button was not attached")
        assert(map.psychopatzMapToolsButton.title == "Map Tools",
            "Core map tools button has the wrong title")
        assert(map.psychopatzMapToolsButton.onclick() == true,
            "Core map tools button did not open the shared menu")

        local modal = Menu.instance
        assert(modal and modal.entryButtons[entryID],
            "registered Core map entry did not appear in shared menu")
        assert(modal:onButton(modal.entryButtons[entryID]) == true,
            "shared map entry did not activate")
        assert(activated == 1, "shared map entry callback was not called")

        Menu.Unregister(entryID)
        map:close()
        assert(Menu.instance == nil, "map close did not close the shared map menu")

        print("psychopatz_map_tools_menu_smoke: PASS")
    end)

    T.test("portrait", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT =
            T.path("runtime_client", "PsychopatzCore/")
        package.path = T.path("runtime_client", "?.lua;") .. package.path

        local portraitAnimationAssets = {
            {
                path = "Contents/mods/PsychopatzCore/common/media/AnimSets/zombie/idle/PNC_PortraitIdle.xml",
                animation = "Bob_Idle",
                state = "idle",
            },
            {
                path = "Contents/mods/PsychopatzCore/common/media/AnimSets/zombie/idle/PNC_PortraitSpeech.xml",
                animation = "PC_CalmExplain",
                state = "speech",
            },
            {
                path = "Contents/mods/PsychopatzCore/common/media/AnimSets/zombie/idle/PNC_PortraitGreetingWaveHi.xml",
                animation = "Bob_EmoteWaveHi",
                state = "wavehi",
            },
            {
                path = "Contents/mods/PsychopatzCore/common/media/AnimSets/zombie/idle/PNC_PortraitDeclineThumbsDown.xml",
                animation = "Bob_EmoteThumbsDown",
                state = "thumbsdown",
            },
        }
        for _, asset in ipairs(portraitAnimationAssets) do
            local file = io.open(asset.path, "r")
            if not file then
                error("Core is missing the shared portrait animation asset: " .. asset.path)
            end
            local xml = file:read("*a")
            file:close()
            if not string.find(xml, asset.animation, 1, true)
                or not string.find(xml, "PNCPortraitState", 1, true)
                or not string.find(xml, asset.state, 1, true)
            then
                error("Core portrait animation asset is not bound to the shared portrait state: " .. asset.path)
            end
        end

        local function assertEqual(actual, expected, label)
            if actual ~= expected then
                error((label or "assertEqual") .. ": expected=" .. tostring(expected) .. " actual=" .. tostring(actual))
            end
        end

        package.preload["ISUI/ISPanel"] = function() return true end
        package.preload["ISUI/ISUI3DModel"] = function() return true end
        package.preload["PsychopatzCore/UI/Core/PsychopatzUILayout"] = function() return true end

        local Panel = {}
        Panel.__index = Panel
        function Panel:derive(name)
            local class = { Type = name }
            class.__index = class
            setmetatable(class, { __index = self })
            return class
        end
        function Panel:new(x, y, width, height)
            return setmetatable({ x = x, y = y, width = width, height = height, children = {} }, self)
        end
        function Panel:initialise() end
        function Panel:createChildren() end
        local panelRenderCount = 0
        function Panel:prerender() end
        function Panel:render() panelRenderCount = panelRenderCount + 1 end
        function Panel:addChild(child) self.children[#self.children + 1] = child end
        function Panel:setX(value) self.x = value end
        function Panel:setY(value) self.y = value end
        function Panel:setWidth(value) self.width = value end
        function Panel:setHeight(value) self.height = value end
        ISPanel = Panel

        local lastModel
        ISUI3DModel = Panel:derive("ISUI3DModel")
        function ISUI3DModel:new(x, y, width, height)
            local model = Panel:new(x, y, width, height)
            model.variables = {}
            model.javaObject = {
                clearVariables = function() end,
                setAnimate = function(self, value) self.animated = value end,
            }
            function model:setVisible(value) self.visible = value end
            function model:instantiate() end
            function model:setAnchorLeft() end
            function model:setAnchorRight() end
            function model:setAnchorTop() end
            function model:setAnchorBottom() end
            function model:setAnimSetName(value) self.animSet = value end
            function model:setState(value) self.state = value end
            function model:setDirection(value) self.direction = value end
            function model:setIsometric(value) self.isometric = value end
            function model:setDoRandomExtAnimations() end
            function model:setZoom(value) self.zoom = value end
            function model:setXOffset(value) self.xOffset = value end
            function model:setYOffset(value) self.yOffset = value end
            function model:setVariable(name, value)
                self.variables[name] = value
            end
            function model:setCharacter(value) self.character = value end
            function model:setSurvivorDesc(value) self.descriptor = value end
            lastModel = model
            setmetatable(model, self)
            self.__index = self
            return model
        end
        function ISUI3DModel:prerender()
            self.javaObject:setAnimate(true)
        end

        PsychopatzCore = {
            UI = {
                Layout = {
                    SetBounds = function(element, x, y, width, height)
                        element:setX(x)
                        element:setY(y)
                        element:setWidth(width)
                        element:setHeight(height)
                    end,
                },
            },
        }

        IsoDirections = { S = "south", N = "north" }
        getTexture = function() return nil end
        ImmutableColor = { new = function(r, g, b, a) return { r = r, g = g, b = b, a = a } end }

        local bodyLocations = {}
        ResourceLocation = {
            of = function(value)
                return { id = tostring(value) }
            end,
        }
        ItemBodyLocation = {
            get = function(resource)
                local id = resource and resource.id or ""
                -- Compact actor records use these aliases; Build 42 does not expose
                -- them as native ItemBodyLocation values.
                if id == "Torso_Upper" or id == "Legs" then return nil end
                bodyLocations[id] = bodyLocations[id] or setmetatable({ id = id }, {
                    __tostring = function(value) return value.id end,
                })
                return bodyLocations[id]
            end,
        }

        local worn = { values = {} }
        function worn:clear() self.values = {} end
        function worn:setItem(location, item)
            assert(type(location) ~= "string", "Build 42 portrait requires typed ItemBodyLocation")
            self.values[tostring(location)] = item
        end

        local visual = {}
        function visual:setSkinTextureName(value) self.skin = value end
        function visual:setSkinTextureIndex(value) self.skinIndex = value end
        function visual:setSkinColor(value) self.skinColor = value end
        function visual:setHairModel(value) self.hair = value end
        function visual:setBeardModel(value) self.beard = value end
        function visual:setHairColor(value) self.hairColor = value end
        function visual:setBeardColor(value) self.beardColor = value end
        function visual:removeBlood() end
        function visual:removeDirt() end
        function visual:addBodyVisualFromItemType(item) self.bodyVisuals[item] = true end

        local descriptor = {}
        function descriptor:setFemale(value) self.female = value end
        function descriptor:getHumanVisual() return visual end
        function descriptor:getWornItems() return worn end
        function descriptor:resetModel() self.reset = true end

        SurvivorType = { Neutral = "neutral" }
        SurvivorFactory = { CreateSurvivor = function() return descriptor end }
        instanceItem = function(fullType)
            local nativeLocations = {
                ["Base.Shirt"] = "Shirt",
                ["Base.Jacket"] = "Jacket",
                ["Base.Trousers_Suit"] = "Pants",
            }
            return {
                fullType = fullType,
                getBodyLocation = function()
                    return nativeLocations[fullType] or "Shirt"
                end,
            }
        end

        dofile(ROOT .. "UI/Components/PsychopatzPortraitPanel.lua")

        local panel = PsychopatzCore.UI.PortraitPanel:new(0, 0, 130, 260)
        panel:initialise()
        panel:createChildren()
        assertEqual(lastModel.zoom, nil, "unbound portrait skips pre-target zoom")

        assert(panel:setTarget(nil, {
            id = "npc_portrait",
            identitySeed = 10,
            isFemale = true,
            appearance = { hairModel = "Long", outfitItems = { "Base.Shirt" } },
            equipment = { worn = { Jacket = "Base.Jacket" } },
        }), "descriptor target failed")
        assertEqual(lastModel.zoom, 14, "portrait zoom")
        assertEqual(lastModel.state, "idle", "portrait state")
        assertEqual(lastModel.direction, "south", "portrait direction")
        assertEqual(lastModel.descriptor, descriptor, "descriptor applied")
        assertEqual(descriptor.female, true, "descriptor gender")
        assertEqual(visual.hair, "Long", "descriptor hair")
        assertEqual(worn.values.Jacket.fullType, "Base.Jacket", "equipment clothing applied")
        visual.skinColor = { r = .2, g = .1, b = .1 }
        assert(panel:setTarget(nil, { id = "native_tone", appearance = { skinTexture = "FemaleBody02" }, isFemale = true }), "native tone target failed")
        assertEqual(visual.skinIndex, 1, "native skin index follows the selected tone")
        assertEqual(visual.skinColor.r, 1, "native tone removes random factory tint")
        assert(panel:setTarget(nil, { id = "legacy_tint", appearance = { skinTexture = "FemaleBody02", skinColor = { r = .4, g = .3, b = .2 } }, isFemale = true }), "custom tint target failed")
        assertEqual(visual.skinColor.r, .4, "explicit inherited/custom tint remains respected")

        assert(panel:setTarget(nil, {
            id = "npc_native_slot_migration",
            identitySeed = 13,
            preferDescriptor = true,
            appearance = { outfitItems = { "Base.Shirt" } },
            equipment = {
                -- Existing actor records use these compact aliases.  The descriptor
                -- portrait must still render the complete body from them.
                worn = {
                    Torso_Upper = "Base.Shirt",
                    Legs = "Base.Trousers_Suit",
                },
            },
        }), "legacy actor clothing target failed")
        assertEqual(worn.values.Shirt.fullType, "Base.Shirt",
            "legacy torso alias normalized to native shirt slot")
        assertEqual(worn.values.Pants.fullType, "Base.Trousers_Suit",
            "legacy legs alias normalized to native pants slot")

        local character = { getHumanVisual = function() return visual end }
        assert(panel:setTarget(character, { id = "npc_live", key = "live" }), "live target failed")
        assertEqual(lastModel.character, character, "live character applied")

        local uprightPanel = PsychopatzCore.UI.PortraitPanel:new(0, 0, 130, 260, {
            zoom = -3,
            yOffset = 0,
            animSetName = false,
        })
        uprightPanel:initialise()
        uprightPanel:createChildren()
        assertEqual(lastModel.animSet, nil, "vanilla human anim set remains untouched")
        assert(uprightPanel:setTarget(character, {
            id = "npc_upright",
            key = "upright",
            preferDescriptor = true,
            appearance = { hairModel = "Long" },
            equipment = { worn = {} },
        }), "descriptor-first target failed")
        assertEqual(lastModel.zoom, -3, "full-body portrait zoom")
        assertEqual(lastModel.yOffset, 0, "full-body portrait vertical offset")
        assertEqual(uprightPanel.targetMode, "descriptor", "descriptor-first target mode")
        assertEqual(lastModel.character, nil, "live IsoZombie is not used by descriptor-first portrait")
        assertEqual(lastModel.descriptor, descriptor, "upright descriptor applied")

        local facePanel = PsychopatzCore.UI.PortraitPanel:new(0, 0, 84, 84, {
            zoom = 16,
            yOffset = -1,
            animSetName = false,
            animate = false,
            portraitAnimation = true,
            faceOnly = true,
            showBackground = false,
            showBorder = false,
            padding = 0,
        })
        facePanel:initialise()
        facePanel:createChildren()
        assertEqual(facePanel.avatarBackground, nil,
            "transparent portrait loaded a background texture")
        assertEqual(facePanel.background, false,
            "transparent portrait retained the stock ISPanel border")
        assertEqual(facePanel.modelView.x, 0,
            "transparent portrait retained background padding")
        facePanel.modelView:prerender()
        assertEqual(facePanel.modelView.javaObject.animated, false,
            "static portrait animation was re-enabled during prerender")
        facePanel:setContentOpacity(0.4)
        assertEqual(facePanel.contentOpacity, 0.4,
            "portrait stores content opacity")
        assertEqual(facePanel.modelView.visible, true,
            "partially transparent portrait keeps its model visible")
        facePanel:setContentOpacity(0)
        assertEqual(facePanel.modelView.visible, false,
            "fully transparent portrait hides its 3D model")
        panelRenderCount = 0
        facePanel:render()
        assertEqual(panelRenderCount, 0,
            "fully transparent portrait skips its viewport renderer")
        facePanel:setContentOpacity(1)
        assertEqual(facePanel.modelView.visible, true,
            "opaque portrait restores its 3D model")
        facePanel:render()
        assertEqual(panelRenderCount, 1,
            "opaque portrait renders its viewport")
        assert(facePanel:setTarget(nil, {
            id = "npc_face",
            identitySeed = 11,
            isFemale = false,
            faceOnly = true,
            appearance = {
                hairModel = "Long",
                outfitItems = { "Base.Shirt" },
            },
            equipment = {
                worn = {
                    Hat = "Base.Hat_HardHat",
                    Jacket = "Base.Jacket",
                },
            },
        }), "face-only descriptor target failed")
        assertEqual(worn.values.Hat.fullType, "Base.Hat_HardHat",
            "face-only portrait omitted head equipment")
        assertEqual(worn.values.Jacket, nil,
            "face-only portrait retained torso equipment")
        assertEqual(worn.values.Shirt, nil,
            "face-only portrait retained outfit clothing")

        assert(facePanel:setTarget(nil, {
            id = "npc_current_clothing",
            identitySeed = 12,
            faceOnly = true,
            includeCurrentClothing = true,
            appearance = { outfitItems = { "Base.Shirt" } },
            equipment = {
                worn = {
                    Hat = "Base.Hat_HardHat",
                    Jacket = "Base.Jacket",
                },
            },
        }), "current-clothing descriptor target failed")
        assertEqual(worn.values.Jacket.fullType, "Base.Jacket",
            "current-clothing portrait lost torso equipment")
        assertEqual(worn.values.Shirt, nil,
            "current-clothing portrait added stale fallback outfit")
        assert(facePanel:playAnimation("greeting.wavehi"),
            "portrait greeting animation was rejected")
        assertEqual(lastModel.variables.PNCPortraitState, "wavehi",
            "portrait greeting animation did not select its state")
        assert(facePanel:playAnimation("reaction.thumbsdown"),
            "portrait decline animation was rejected")
        assertEqual(lastModel.variables.PNCPortraitState, "thumbsdown",
            "portrait decline animation did not select its state")

        for index = 1, 70 do
            assert(facePanel:setTarget(nil, {
                id = "npc_cache_" .. tostring(index),
                identitySeed = index,
                faceOnly = true,
                appearance = { hairModel = "Long" },
                equipment = { worn = {} },
            }), "bounded portrait cache target failed")
        end
        assert(PsychopatzCore.UI.GetPortraitDescriptorCacheSize() <= 64,
            "portrait descriptor cache exceeded its hard limit")

        -- Regression: cloned actor projections containing table-valued
        -- appearance.outfit / appearance.outfitItems must yield identical
        -- descriptor keys (never ephemeral "table: 0x..." pointers) and must
        -- never rebuild descriptors or randomize garment colors on refresh.
        local DescriptorMod = require "PsychopatzCore/UI/Components/PsychopatzPortraitPanel_Descriptor"
        local prevCreateItem = instanceItem
        local prevCreateSurvivor = SurvivorFactory.CreateSurvivor
        local createdDescriptorCount = 0
        local lastItemVisuals = {}
        SurvivorFactory.CreateSurvivor = function(...)
            createdDescriptorCount = createdDescriptorCount + 1
            return prevCreateSurvivor(...)
        end
        instanceItem = function(fullType)
            local itemVisual = {
                baseTexture = -1,
                textureChoice = -1,
                hue = 0,
                tint = nil,
                setBaseTexture = function(self, idx) self.baseTexture = idx end,
                setTextureChoice = function(self, idx) self.textureChoice = idx end,
                setHue = function(self, h) self.hue = h end,
                setTint = function(self, c) self.tint = c end,
            }
            local clothingItem = {
                getBaseTextures = function() return { size = function() return 4 end } end,
                getTextureChoices = function() return { size = function() return 5 end } end,
                getAllowRandomHue = function() return true end,
                getAllowRandomTint = function() return true end,
            }
            local it = {
                fullType = fullType,
                getFullType = function() return fullType end,
                getBodyLocation = function() return nativeLocations[fullType] or "Jacket" end,
                getVisual = function() return itemVisual end,
                getClothingItem = function() return clothingItem end,
            }
            lastItemVisuals[fullType] = itemVisual
            return it
        end
        local function clonedAbstractSpec(faceOnlyFlag)
            return {
                id = "pnc:core:jeanine_ross",
                actorID = "pnc:core:jeanine_ross",
                identitySeed = "jeanine_seed",
                isFemale = true,
                preferDescriptor = true,
                faceOnly = faceOnlyFlag,
                includeCurrentClothing = true,
                clothingMode = "current",
                appearance = {
                    outfitMode = "random",
                    outfit = { mode = "random" },
                    outfitItems = {
                        { fullType = "Base.Jacket", type = "Base.Jacket", wornSlot = "Jacket" },
                        { fullType = "Base.Hat_HardHat", type = "Base.Hat_HardHat", wornSlot = "Hat" },
                    },
                    outfitItemSpecs = {
                        { fullType = "Base.Jacket", type = "Base.Jacket", wornSlot = "Jacket" },
                        { fullType = "Base.Hat_HardHat", type = "Base.Hat_HardHat", wornSlot = "Hat" },
                    },
                },
                equipment = {
                    worn = {
                        Jacket = "Base.Jacket",
                        Hat = "Base.Hat_HardHat",
                    },
                },
            }
        end
        local keyA = DescriptorMod.Key(clonedAbstractSpec(true))
        local keyB = DescriptorMod.Key(clonedAbstractSpec(true))
        assertEqual(keyA, keyB, "cloned spec with table outfit/outfitItems must have identical key")
        assert(not string.find(keyA, "table:", 1, true),
            "descriptor key must never contain raw table pointer addresses")

        createdDescriptorCount = 0
        assert(facePanel:setTarget(nil, clonedAbstractSpec(true), false), "initial abstract spec failed")
        assertEqual(createdDescriptorCount, 1, "first abstract render builds descriptor once")
        local firstJacketVisual = lastItemVisuals["Base.Jacket"]
        assert(firstJacketVisual and firstJacketVisual.tint ~= nil,
            "deterministic clothing fallback must lock tint when wornVisuals is absent")

        -- Simulated 500ms/1s map hover refresh with freshly cloned tables:
        assert(facePanel:setTarget(nil, clonedAbstractSpec(true), false), "refresh abstract spec failed")
        assertEqual(createdDescriptorCount, 1, "cloned refresh must hit targetKey cache without rebuild")

        -- Cross-surface rebuild (faceOnly=false character window) must produce
        -- the exact same deterministic garment tint/hue/texture indices.
        assert(panel:setTarget(nil, clonedAbstractSpec(false), false), "full-body abstract spec failed")
        local secondJacketVisual = lastItemVisuals["Base.Jacket"]
        assertEqual(secondJacketVisual.baseTexture, firstJacketVisual.baseTexture,
            "deterministic baseTexture must match across UI surfaces")
        assertEqual(secondJacketVisual.textureChoice, firstJacketVisual.textureChoice,
            "deterministic textureChoice must match across UI surfaces")
        assertEqual(secondJacketVisual.hue, firstJacketVisual.hue,
            "deterministic hue must match across UI surfaces")
        assertEqual(secondJacketVisual.tint.r, firstJacketVisual.tint.r,
            "deterministic tint.r must match across UI surfaces")
        assertEqual(secondJacketVisual.tint.g, firstJacketVisual.tint.g,
            "deterministic tint.g must match across UI surfaces")
        assertEqual(secondJacketVisual.tint.b, firstJacketVisual.tint.b,
            "deterministic tint.b must match across UI surfaces")

        -- Explicit wornVisuals must still be honored even without ProjectHoomans (PNC == nil).
        local prevPNC = PNC
        PNC = nil
        local explicitSpec = clonedAbstractSpec(false)
        explicitSpec.id = "pnc:core:jeanine_explicit"
        explicitSpec.actorID = explicitSpec.id
        explicitSpec.equipment.wornVisuals = {
            Jacket = {
                fullType = "Base.Jacket",
                baseTexture = 2,
                textureChoice = 3,
                hue = 0.25,
                tint = { r = 0.11, g = 0.22, b = 0.33 },
            },
        }
        assert(panel:setTarget(nil, explicitSpec, false), "explicit wornVisuals spec failed")
        local explicitJacketVisual = lastItemVisuals["Base.Jacket"]
        assertEqual(explicitJacketVisual.baseTexture, 2, "explicit baseTexture honored without PNC")
        assertEqual(explicitJacketVisual.textureChoice, 3, "explicit textureChoice honored without PNC")
        assertEqual(explicitJacketVisual.hue, 0.25, "explicit hue honored without PNC")
        assertEqual(explicitJacketVisual.tint.r, 0.11, "explicit tint.r honored without PNC")
        PNC = prevPNC
        instanceItem = prevCreateItem
        SurvivorFactory.CreateSurvivor = prevCreateSurvivor

        panel:setPortraitBounds(3, 4, 150, 300)
        assertEqual(panel.width, 150, "responsive portrait width")
        assertEqual(panel.modelView.width, 146, "responsive model width")

        local originalSpec = uprightPanel.targetSpec
        local originalDescriptor = uprightPanel.modelView.descriptor
        local cacheSize = PsychopatzCore.UI.GetPortraitDescriptorCacheSize()
        assertEqual(uprightPanel:getViewRegion(), nil, 'existing consumers have no forced region view')
        uprightPanel.modelView.variables.PNCPortraitState = 'speech'
        assert(uprightPanel:setViewRegion('head'), 'named head framing rejected')
        assertEqual(uprightPanel.modelView.variables.PNCPortraitState, 'speech', 'camera changes do not reset ongoing portrait animation variables')
        assertEqual(uprightPanel.modelView.zoom, 14, 'head framing reaches the reusable native model')
        assertEqual(uprightPanel.modelView.yOffset, -.85, 'head camera targets the face')
        uprightPanel.zoom = 12
        uprightPanel:applyViewState()
        assert(uprightPanel:setViewRegion('legs'))
        assertEqual(uprightPanel.modelView.yOffset, -.24, 'leg framing targets the lower body')
        assert(uprightPanel:setViewRegion('head'))
        assertEqual(uprightPanel.modelView.zoom, 12, 'each region remembers user zoom independently')
        assert(uprightPanel:setViewRegion('head', true))
        assertEqual(uprightPanel.modelView.zoom, 14, 'reset restores the named default camera')
        assert(uprightPanel:setViewRegion('left_arm'))
        local leftOffset = uprightPanel.modelView.xOffset
        assert(uprightPanel:setViewRegion('right_arm'))
        assert(leftOffset ~= uprightPanel.modelView.xOffset, 'left and right arm targets have distinct horizontal framing')
        assert(uprightPanel:setViewRegion('back'))
        assertEqual(uprightPanel.modelView.direction, 'north', 'back view turns toward the backpack')
        assertEqual(uprightPanel:setViewRegion('missing_region'), false, 'unknown regions fail without altering the current camera')
        assertEqual(uprightPanel:getViewRegion(), 'back', 'invalid region preserves the active frame')
        assert(uprightPanel:clearViewRegion())
        assertEqual(uprightPanel.modelView.zoom, -3, 'clear restores the original consumer camera')
        assertEqual(uprightPanel.modelView.direction, 'south', 'clear restores the original consumer direction')
        assertEqual(uprightPanel.targetSpec, originalSpec, 'camera framing never replaces or edits the portrait target')
        assertEqual(uprightPanel.modelView.descriptor, originalDescriptor, 'camera framing never rebuilds clothing/identity')
        assertEqual(PsychopatzCore.UI.GetPortraitDescriptorCacheSize(), cacheSize, 'changing regions never expands the descriptor cache')
        local regionPanel = PsychopatzCore.UI.PortraitPanel:new(0, 0, 100, 200, { viewRegion = 'feet' })
        regionPanel:initialise(); regionPanel:createChildren()
        assertEqual(regionPanel:getViewRegion(), 'feet', 'constructor supports reusable named views')
        assertEqual(regionPanel.modelView.yOffset, nil, 'unbound region panel skips pre-target camera push')
        assert(regionPanel:setTarget(character, { id = "npc_region", key = "region" }), 'region target failed')
        assertEqual(regionPanel.modelView.yOffset, -.06, 'constructor region applies once target is bound')

        local now = 1000
        uprightPanel.showBackground, uprightPanel.showBorder = false, false
        getTimeInMillis = function() return now end
        assert(uprightPanel:setViewRegion('body', true))
        assert(uprightPanel:setViewRegion('legs', false, true))
        assertEqual(uprightPanel.modelView.yOffset, -.5, 'animation begins at the engine full-body offset')
        assertEqual(uprightPanel.modelView.zoom, -3, 'zoom starts at the displayed body view')
        now = 1125
        uprightPanel:prerender()
        local midY = uprightPanel.modelView.yOffset
        assert(midY > -.5 and midY < -.24, 'prerender pans between body and legs')
        assertEqual(uprightPanel.modelView.zoom, 0, 'zoom eases along with pan')
        assert(uprightPanel:setViewRegion('left_arm', false, true))
        assertEqual(uprightPanel.modelView.yOffset, midY, 'retargeting starts at the displayed intermediate frame')
        now = 1250
        uprightPanel:prerender()
        assert(uprightPanel.modelView.xOffset > 0 and uprightPanel.modelView.xOffset < .15, 'lateral pan eases toward the arm')
        now = 1375
        uprightPanel:prerender()
        assertEqual(uprightPanel.modelView.xOffset, .15, 'pan finishes at the requested lateral offset')
        assertEqual(uprightPanel.cameraTransition, nil, 'completed transition stops updating the model')
        assert(uprightPanel:setViewRegion('body', true, true))
        now = 1625
        uprightPanel:prerender()
        assertEqual(uprightPanel.modelView.yOffset, 0, 'return to body restores the native offset sentinel')
        assertEqual(uprightPanel.modelView.zoom, -3, 'return to body restores the default zoom')

        visual.bodyVisuals = {}
        assert(uprightPanel:setTarget(nil, {
            id = "stubble", isFemale = false, faceOnly = true,
            appearance = { hairStubble = true, beardStubble = true },
        }))
        assertEqual(visual.bodyVisuals["Base.M_Hair_Stubble"], true, "male face includes vanilla scalp stubble")
        assertEqual(visual.bodyVisuals["Base.M_Beard_Stubble"], true, "male face includes vanilla beard stubble")
        visual.bodyVisuals = {}
        assert(uprightPanel:setTarget(nil, {
            id = "stubble", isFemale = true, faceOnly = true,
            appearance = { hairStubble = true, beardStubble = true },
        }))
        assertEqual(visual.bodyVisuals["Base.F_Hair_Stubble"], true, "female face uses female scalp stubble")
        assertEqual(visual.bodyVisuals["Base.M_Beard_Stubble"], nil, "female face skips beard stubble")

        assert(uprightPanel:setTarget(nil, {
            id = "chest-hair", appearance = { skinTexture = "MaleBody04", chestHair = true },
        }))
        assertEqual(visual.skin, "MaleBody04a", "portrait applies chest hair to the selected skin tone")
        assert(uprightPanel:setTarget(nil, {
            id = "chest-hair", appearance = { skinTexture = "MaleBody04", chestHair = false },
        }))
        assertEqual(visual.skin, "MaleBody04", "chest hair alters the descriptor cache key")

        local actors = 0
        local group = { getOrCreateLocation = function(self, slot)
            return { setAttachmentName = function(_, bone) self[slot] = bone end }
        end }
        AttachedLocationGroup = { new = function() return group end }
        AttachedLocations = { getGroup = function()
            return { getLocation = function(_, slot)
                if slot == "Back" then return { getAttachmentName = function() return "back" end } end
            end }
        end }
        AttachedItems = { new = function(locations)
            return { group = locations, setItem = function(self, slot, item) self[slot] = item end }
        end }
        local fixtureBody = {
            setFemale = function(self, value) self.female = value end,
            getHumanVisual = function() return { copyFrom = function(_, from) assertEqual(from, visual) end } end,
            getItemVisuals = function() return {} end,
            setAttachedItems = function(self, items) self.attachments = items end,
        }
        IsoZombie = { new = function(cell) assertEqual(cell, nil); actors = actors + 1; return fixtureBody end }
        function worn:getItemVisuals() end
        local testWeapon = { type = "Base.Axe" }
        assert(uprightPanel:setTarget(nil, { key = "held", previewHandItems = { primary = testWeapon } }))
        assertEqual(uprightPanel.modelView.character, fixtureBody, "held preview binds the detached actor")
        assertEqual(fixtureBody.attachments.primary, testWeapon, "primary preview uses the captured native item")
        assertEqual(fixtureBody.attachments.group.primary, "Bip01_Prop1")
        assertEqual(fixtureBody.attachments.group.secondary, "Bip01_Prop2")
        assert(uprightPanel:setTarget(nil, {
            key = "weapon_pose", previewHandItems = { secondary = testWeapon }, previewWeaponPose = "handgun",
        }))
        assertEqual(uprightPanel.modelView.animSet, "zombie", "weapon stance runs on unified zombie/idle AnimSet")
        assertEqual(uprightPanel.modelView.state, "idle", "unified portrait stays in zombie idle state")
        assertEqual(uprightPanel.modelView.variables.PNCPortraitWeapon, "handgun", "weapon pose variable set")
        assertEqual(uprightPanel.modelView.variables.PNCPortraitState, "weapon_aim", "held weapon renders in aiming state")
        assertEqual(fixtureBody.attachments.primary, testWeapon, "weapon follows the aiming hand")
        assert(uprightPanel:setWeaponPreviewAttacking(true))
        assertEqual(uprightPanel.modelView.variables.PNCPortraitState, "weapon_attack", "handgun triggers weapon_attack")
        uprightPanel:refreshAnimationState(5000)
        assertEqual(uprightPanel.modelView.variables.PNCPortraitState, "weapon_attack", "generic portrait idle cannot interrupt an attack")
        assert(uprightPanel:setWeaponPreviewAttacking(false))
        assertEqual(uprightPanel.modelView.variables.PNCPortraitState, "weapon_aim", "the attack returns to ready stance")
        local stowedItem = { type = "Base.Hammer" }
        assert(uprightPanel:setTarget(nil, {
            key = "melee_pose", previewHandItems = { primary = testWeapon },
            previewStowedItems = { Back = stowedItem }, previewWeaponPose = "2handed",
        }))
        assertEqual(fixtureBody.attachments["stowed:Back"], stowedItem, "stowed gear remains visible while holding the weapon")
        assertEqual(fixtureBody.attachments.group["stowed:Back"], "back", "stowed gear keeps its native bone")
        assert(uprightPanel:setWeaponPreviewAttacking(true))
        assertEqual(uprightPanel.modelView.variables.PNCPortraitWeapon, "2handed")
        assertEqual(uprightPanel.modelView.variables.PNCPortraitState, "weapon_attack", "axe triggers 2handed weapon_attack")
        assert(uprightPanel:setTarget(nil, { key = "stowed", previewStowedItems = { Back = testWeapon } }))
        assertEqual(fixtureBody.attachments.primary, nil, "stowed preview clears the hand")
        assertEqual(fixtureBody.attachments.Back, testWeapon)
        assertEqual(actors, 1, "switching equipment views reuses the detached actor")
        assert(uprightPanel:setTarget(nil, { key = "regular" }))
        assertEqual(uprightPanel.modelView.character, nil, "ordinary static portrait returns to descriptor rendering")

        -- Unified dynamic-prop & shared-body contract for animated portraits (unarmed + armed)
        local animPanel = PsychopatzCore.UI.PortraitPanel:new(0, 0, 140, 280, { portraitAnimation = true })
        animPanel:initialise()
        animPanel:createChildren()
        local beansItem = { fullType = "Base.TinnedBeans" }
        local origInstance = instanceItem
        instanceItem = function(ft)
            if ft == "Base.TinnedBeans" then return beansItem end
            return origInstance(ft)
        end
        -- Unarmed animated portrait still builds shared equipmentPreviewBody
        assert(animPanel:setTarget(nil, { key = "unarmed_anim", isFemale = false }))
        assertEqual(animPanel.targetMode, "equipment_preview", "animated unarmed portrait shares equipmentPreviewBody")
        assertEqual(animPanel.modelView.character, fixtureBody, "unarmed animated portrait binds detached body")
        assert(animPanel:setTemporaryProp("Base.TinnedBeans", { hand = "secondary", stowWeapon = true, facialActivity = "eat" }))
        assertEqual(fixtureBody.attachments.secondary, beansItem, "food prop attaches to secondary Bip01_Prop2")
        assertEqual(animPanel.modelView.animSet, "zombie", "temp prop keeps zombie AnimSet without switching")
        assert(animPanel:clearTemporaryProp())
        assertEqual(fixtureBody.attachments.secondary, nil, "clearTemporaryProp removes temporary prop")

        -- Armed guard stows weapon on Back during meal prop, then restores weapon cleanly
        assert(animPanel:setTarget(nil, {
            key = "armed_guard_meal", previewHandItems = { primary = testWeapon },
            previewWeaponPose = "firearm", previewWeaponStance = "idle",
        }))
        assertEqual(animPanel.modelView.variables.PNCPortraitWeapon, "firearm")
        assertEqual(fixtureBody.attachments.primary, testWeapon)
        assert(animPanel:setTemporaryProp("Base.TinnedBeans", { hand = "secondary", stowWeapon = true, facialActivity = "eat" }))
        assertEqual(animPanel.modelView.variables.PNCPortraitWeapon, "unarmed", "stowed weapon flips PNCPortraitWeapon to unarmed")
        assertEqual(fixtureBody.attachments.primary, nil, "primary weapon cleared from hand while eating")
        assertEqual(fixtureBody.attachments["stowed:Back"], testWeapon, "held weapon stows onto Back while eating")
        assertEqual(fixtureBody.attachments.secondary, beansItem, "food attaches to secondary hand while weapon stowed")
        assert(animPanel:clearTemporaryProp())
        assertEqual(animPanel.modelView.variables.PNCPortraitWeapon, "firearm", "weapon pose restores on clearTemporaryProp")
        assertEqual(fixtureBody.attachments.primary, testWeapon, "held weapon restores to primary hand")
        instanceItem = origInstance

        print("psychopatz_portrait_smoke: ok")
    end)
end)

return T.finish("ui_preview_map.map_and_preview")
