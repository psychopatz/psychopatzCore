-- Consolidated PsychopatzCore domain test suite: ui_preview_map/ui_widgets_theme (11 cases)
-- @allow-fault-injection: internal Core unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("ui_preview_map.ui_widgets_theme", function()
    T.test("audio_settings", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local CLIENT = T.layerRoot("runtime_client")
        local COMMON_CLIENT = T.layerRoot("client")
        package.path = CLIENT .. "?.lua;" .. COMMON_CLIENT .. "?.lua;" .. package.path

        local function truthy(value, message)
            assert(value, message)
        end

        local function falsy(value, message)
            assert(not value, message)
        end

        local function equal(actual, expected, message)
            assert(actual == expected,
                string.format("%s (expected %s, got %s)", message, tostring(expected), tostring(actual)))
        end

        local store = {
            loaded = true,
            values = { playerSpeechTTS = false },
            Get = function(self, key, fallback)
                local value = self.values[key]
                return value == nil and fallback or value
            end,
            Set = function(self, key, value)
                self.values[key] = value
                return value
            end,
        }
        PsychopatzCore = {
            Settings = {
                Open = function() return store end,
            },
            InGameSettings = {
                Register = function(definition)
                    PsychopatzCore.audioDefinition = definition
                    return definition
                end,
                Open = function(id) return id end,
                Toggle = function(id) return id end,
            },
            DebugHub = {
                RegisterTool = function(definition)
                    PsychopatzCore.audioTool = definition
                    return true
                end,
            },
        }

        package.preload["PsychopatzCore/Settings/PsychopatzSettings"] = function()
            return PsychopatzCore.Settings
        end
        package.preload["PsychopatzCore/UI/PsychopatzDebugHubWindow"] = function()
            return PsychopatzCore.DebugHub
        end
        package.preload["PsychopatzCore/UI/PsychopatzSettingsWindow"] = function()
            return PsychopatzCore.InGameSettings
        end

        dofile(COMMON_CLIENT .. "PsychopatzCore/UI/PsychopatzAudioSettings.lua")
        local Audio = PsychopatzCore.Audio
        falsy(Audio.IsPlayerSpeechEnabled(), "player speech defaults to disabled")
        truthy(PsychopatzCore.audioDefinition, "audio settings were registered")
        equal(PsychopatzCore.audioDefinition.id, "PsychopatzAudio", "audio settings use the Core registry")
        falsy(PsychopatzCore.audioTool, "audio settings remained in the debug hub")
        Audio.Set("playerSpeechTTS", true)
        truthy(Audio.IsPlayerSpeechEnabled(), "player speech setting persists in the Core store")

        print("psychopatz_audio_settings_smoke: ok")
    end)

    T.test("checkbox", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local CLIENT = T.layerRoot("runtime_client")
        package.path = CLIENT .. "?.lua;" .. package.path

        PsychopatzCore = { UI = {} }
        local UI = PsychopatzCore.UI

        local TickBox = {}
        TickBox.__index = TickBox
        function TickBox:new(_, _, width, height, _, target, callback)
            return setmetatable({ width = width, height = height,
                target = target, callback = callback, selected = false }, self)
        end
        function TickBox:initialise() end
        function TickBox:instantiate() end
        function TickBox:addOption(label) self.label = label end
        function TickBox:setSelected(_, value) self.selected = value == true end
        function TickBox:isSelected() return self.selected end
        function TickBox:setFont(font) self.font = font end
        function TickBox:setX(value) self.x = value end
        function TickBox:setY(value) self.y = value end

        ISTickBox = TickBox
        package.preload["ISUI/ISTickBox"] = function() return TickBox end

        dofile(CLIENT .. "PsychopatzCore/UI/Components/PsychopatzCheckbox.lua")

        local parent = {
            children = {},
            addChild = function(self, child) self.children[#self.children + 1] = child end,
        }
        local changes = {}
        local checkbox = UI.CreateCheckbox(parent, {
            id = "debug_access",
            label = "Debug Access",
            value = false,
            onChange = function(_, value) changes[#changes + 1] = value end,
        })

        assert(checkbox:getChecked() == false, "checkbox starts selected")
        assert(checkbox.label == "Debug Access", "checkbox label was not applied")
        checkbox:setSelected(1, true)
        assert(checkbox:getChecked() == true, "checkbox getter did not read state")
        assert(checkbox:setChecked(false) == false, "checkbox setter did not clear state")
        checkbox.callback(checkbox.target, checkbox, true)
        assert(changes[1] == true, "checkbox change callback did not receive state")

        print("psychopatz_checkbox_smoke: ok")
    end)

    T.test("debug_window", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local CLIENT = T.layerRoot("runtime_client")
        package.path = CLIENT .. "?.lua;" .. package.path

        local created = 0
        local commands = {}
        local now = 0
        local downKey = 0
        local tickCallbacks = {}
        local owner = true

        PsychopatzCore = {
            COMMAND_MODULE = "PsychopatzCore",
            Debug = {
                COMMAND = "SetDebugAccess",
                IsLocalOverrideEnabled = function() return false end,
                SetLocalOverride = function() end,
            },
            DebugHub = { Open = function() end },
            IsOwner = function() return owner end,
        }
        PsychopatzCore.UI = {
            CreateToggleButton = function(parent, definition)
                local button = {
                    parent = parent,
                    state = definition.value == true,
                }
                function button:setX(value) self.x = value end
                function button:setY(value) self.y = value end
                function button:setWidth(value) self.width = value end
                function button:setHeight(value) self.height = value end
                function button:getToggleState() return self.state end
                function button:setToggleState(value) self.state = value == true end
                function button:toggle()
                    self.state = not self.state
                    return self.state
                end
                return button
            end,
        }

        package.preload["ISUI/ISButton"] = function() return true end
        package.preload["ISUI/ISLabel"] = function() return true end
        package.preload["ISUI/ISTextEntryBox"] = function() return true end
        package.preload["ISUI/ISTickBox"] = function() return true end
        package.preload["PsychopatzCore/00_PsychopatzCore_Init"] = function()
            return PsychopatzCore
        end
        package.preload["PsychopatzCore/UI/PsychopatzUI"] = function()
            return PsychopatzCore.UI
        end
        package.preload["PsychopatzCore/UI/PsychopatzDebugHubWindow"] = function()
            return PsychopatzCore.DebugHub
        end
        package.preload["PsychopatzCore/Debug/PsychopatzDebugContextMenu"] = function() return true end
        package.preload["PsychopatzCore/UI/Inventory/PsychopatzItemTypeLedgerWindow"] = function()
            return true
        end

        ISCollapsableWindow = {
            derive = function(self)
                local child = {}
                child.__index = child
                setmetatable(child, { __index = self })
                return child
            end,
            new = function(self, x, y, width, height)
                created = created + 1
                return setmetatable({
                    x = x,
                    y = y,
                    width = width,
                    height = height,
                    visible = true,
                }, { __index = self })
            end,
            initialise = function(self)
                self.visible = true
            end,
            setResizable = function() end,
            setVisible = function(self, visible)
                self.visible = visible
            end,
            getIsVisible = function(self)
                return self.visible == true
            end,
            removeFromUIManager = function(self)
                self.removed = true
            end,
            addToUIManager = function(self)
                self.added = true
            end,
            bringToTop = function(self)
                self.broughtToTop = (self.broughtToTop or 0) + 1
            end,
            setX = function(self, x)
                self.x = x
            end,
            setY = function(self, y)
                self.y = y
            end,
            getWidth = function(self)
                return self.width
            end,
            getHeight = function(self)
                return self.height
            end,
        }
        package.preload["ISUI/ISCollapsableWindow"] = function()
            return ISCollapsableWindow
        end

        local savedGeometry = {}
        PsychopatzWindow = ISCollapsableWindow:derive("PsychopatzWindow")
        PsychopatzWindow.derive = function(self, name)
            local child = {}
            child.Type = name
            child.__index = child
            setmetatable(child, { __index = self })
            return child
        end
        PsychopatzWindow.new = function(self, x, y, width, height, options)
            created = created + 1
            options = options or {}
            local persistenceKey = tostring(options.persistenceNamespace or "")
                .. ":" .. tostring(options.persistenceKey or "")
            local state = savedGeometry[persistenceKey]
            local object = setmetatable({
                x = x,
                y = y,
                width = width,
                height = height,
                visible = true,
                persistenceKey = persistenceKey,
                psychopatzGeometryRestored = state ~= nil,
            }, self)
            if state then
                object.x = state.x
                object.y = state.y
            end
            return object
        end
        PsychopatzWindow.initialise = function(self)
            self.visible = true
        end
        PsychopatzWindow.createChildren = function() end
        PsychopatzWindow.saveGeometry = function(self)
            savedGeometry[self.persistenceKey] = { x = self.x, y = self.y }
            return true
        end
        PsychopatzWindow.removeFromUIManager = function(self)
            self:saveGeometry(true)
            self.removed = true
        end
        package.preload["PsychopatzCore/UI/PsychopatzWindow"] = function()
            return PsychopatzWindow
        end

        Events = {
            OnTick = {
                Add = function(handler)
                    tickCallbacks[#tickCallbacks + 1] = handler
                    Events.tick = function()
                        for _, callback in ipairs(tickCallbacks) do callback() end
                    end
                end,
            },
        }
        getTimeInMillis = function() return now end
        local pressedKey = 0
        Keyboard = {
            KEY_NUMPAD0 = 82,
            isKeyDown = function(key) return key == downKey end,
            isKeyPressed = function(key) return key == pressedKey end,
        }
        isKeyDown = function(key) return Keyboard.isKeyDown(key) end
        isKeyPressed = function(key) return Keyboard.isKeyPressed(key) end
        getPlayer = function() return { steamID = "76561198137190990" } end
        getCore = function()
            return {
                getScreenWidth = function() return 1920 end,
                getScreenHeight = function() return 1080 end,
            }
        end
        sendClientCommand = function(_, module, command, args)
            commands[#commands + 1] = { module = module, command = command, args = args }
        end

        dofile(CLIENT .. "PsychopatzCore/Debug/PsychopatzDebugClient.lua")

        assert(Events.tick, "debug keybind tick handler was not registered")
        assert(PsychopatzDebugWindow.instance == nil, "debug window existed before opening")

        local function tapDebugKey(startTime)
            downKey = 0
            pressedKey = 0
            now = startTime
            Events.tick()
            downKey = 82
            now = startTime + 1
            Events.tick()
            downKey = 0
            now = startTime + 2
            Events.tick()
        end

        local function longPressDebugKey(startTime)
            downKey = 0
            now = startTime
            Events.tick()
            downKey = 82
            now = startTime + 1
            Events.tick()
            now = startTime + 601
            Events.tick()
            downKey = 0
            now = startTime + 602
            Events.tick()
        end

        owner = false
        tapDebugKey(0)
        assert(PsychopatzDebugWindow.instance == nil,
            "non-owner opened the secret debug window")
        assert(#commands == 0, "non-owner triggered a debug command")

        owner = true
        tapDebugKey(100)
        assert(PsychopatzDebugWindow.instance == nil,
            "short press opened the debug window")
        assert(#commands == 0, "short press triggered a command while closed")

        longPressDebugKey(1000)
        local first = PsychopatzDebugWindow.instance
        assert(first ~= nil, "Numpad 0 did not open the debug window")
        assert(created == 1, "opening the debug window created the wrong number of instances")
        assert(first.added == true, "debug window was not added to the UI manager")

        local function selected(value)
            return { isSelected = function() return value end }
        end
        local function text(value)
            return { getText = function() return value end }
        end
        first.chkDebugAccess = selected(false)
        first.chkSpawn = selected(true)
        first.chkHeal = selected(true)
        first.chkStats = selected(true)
        first.chkMoney = selected(false)
        first.chkWalkie = selected(false)
        first.chkNight = selected(false)
        first.qtyMoney = text("100")
        first.qtyWalkie = text("1")
        first.itemEntry = text("Base.Katana")
        first.qtyEntry = text("1")

        tapDebugKey(2000)
        assert(created == 1, "pressing Numpad 0 on an open window created a duplicate")
        assert(PsychopatzDebugWindow.instance == first,
            "executing unexpectedly replaced the singleton")
        assert(first.visible == true and first.removed ~= true,
            "executing unexpectedly closed and removed the debug window")
        assert(#commands == 2 and commands[2].command == "GrantPowers",
            "Numpad 0 did not invoke the execute action")
        assert(commands[2].args.itemID == "Base.Katana" and commands[2].args.doSpawn == true,
            "execute action did not use the selected controls")

        longPressDebugKey(3000)
        assert(created == 1, "holding Numpad 0 on an open window created a duplicate")
        assert(#commands == 2, "holding Numpad 0 on an open window executed a command")

        tapDebugKey(4000)
        assert(PsychopatzDebugWindow.instance == first,
            "repeated access did not preserve the debug window")
        assert(#commands == 4 and commands[4].command == "GrantPowers",
            "repeated access did not trigger the command again")
        assert(commands[4].args.itemID == "Base.Katana",
            "repeated access did not preserve the form data")

        first:setX(321)
        first:setY(456)
        first:close()
        assert(PsychopatzDebugWindow.instance == nil,
            "manual close left a stale singleton instance")

        longPressDebugKey(5000)
        local second = PsychopatzDebugWindow.instance
        assert(second ~= nil and second ~= first, "closed debug window was not replaceable")
        assert(created == 2, "reopening the debug window created the wrong number of instances")
        assert(second.x == 321 and second.y == 456,
            "reopening the debug window did not restore its saved position")

        second:close()
        assert(PsychopatzDebugWindow.instance == nil, "manual close left a stale singleton instance")

        print("psychopatz_debug_window_smoke: ok")
    end)

    T.test("entity_ui_sprite_guard", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function assertEqual(actual, expected, label)
            if actual ~= expected then
                error((label or "assertEqual") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual), 2)
            end
        end

        local vanillaCalls = 0
        ISEntityUI = {
            CanOpenWindowFor = function(player, entity)
                vanillaCalls = vanillaCalls + 1
                -- Mirrors vanilla ISEntityUI.lua:342 dereferencing getSprite():getName()
                local name = entity:getSprite():getName()
                return player ~= nil and name == "crafted_workbench_01"
            end,
        }

        package.preload["Entity/ISEntityUI"] = function() return ISEntityUI end

        local Guard = dofile(
            T.path("runtime_client", "PsychopatzCore/Compatibility/PsychopatzEntityUISpriteGuard.lua")
        )

        assertEqual(Guard.installed, true, "guard installs immediately when ISEntityUI is present")

        local fireEntity = {
            getSprite = function() return nil end,
        }
        assertEqual(ISEntityUI.CanOpenWindowFor({}, fireEntity), false,
            "spriteless IsoFire-like entity safely returns false")
        assertEqual(vanillaCalls, 0,
            "vanilla CanOpenWindowFor is not called for spriteless entity")

        assertEqual(ISEntityUI.CanOpenWindowFor({}, nil), false,
            "nil entity safely returns false")
        assertEqual(vanillaCalls, 0,
            "vanilla CanOpenWindowFor is not called for nil entity")

        local workbenchEntity = {
            getSprite = function()
                return { getName = function() return "crafted_workbench_01" end }
            end,
        }
        assertEqual(ISEntityUI.CanOpenWindowFor({}, workbenchEntity), true,
            "valid sprite entity delegates to vanilla CanOpenWindowFor")
        assertEqual(vanillaCalls, 1,
            "vanilla CanOpenWindowFor runs once for valid entity")

        local wrappedRef = ISEntityUI.CanOpenWindowFor
        assertEqual(Guard.Install(), true, "re-installing guard is idempotent")
        assertEqual(ISEntityUI.CanOpenWindowFor, wrappedRef,
            "idempotent install does not double-wrap CanOpenWindowFor")

        print("psychopatz_entity_ui_sprite_guard_smoke: ok")
    end)

    T.test("form_row", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("runtime_client")
            .. "PsychopatzCore/UI/"

        local Base = {}
        Base.__index = Base
        function Base:derive(name)
            local class = { Type = name }
            class.__index = class
            setmetatable(class, { __index = self })
            return class
        end
        function Base:new(x, y, width, height)
            return setmetatable({ x = x, y = y, width = width, height = height }, self)
        end
        function Base:initialise() end
        function Base:instantiate() self.javaObject = self.javaObject or {} end
        function Base:addChild(child) child.parent = self end
        function Base:getX() return self.x end
        function Base:getY() return self.y end
        function Base:getWidth() return self.width end
        function Base:getHeight() return self.height end
        function Base:setX(value) self.x = value end
        function Base:setY(value) self.y = value end
        function Base:setWidth(value) self.width = value end
        function Base:setHeight(value) self.height = value end

        ISPanel = Base
        UIFont = { Small = 1 }
        ISLabel = {}
        function ISLabel:new(x, y, height, name)
            return setmetatable({ x = x, y = y, width = #tostring(name or ""),
                height = height, name = name }, { __index = Base })
        end

        PsychopatzCore = {
            UI = {
                Theme = {
                    colors = {
                        text = { r = 1, g = 1, b = 1, a = 1 },
                        textMuted = { r = 0.5, g = 0.5, b = 0.5, a = 1 },
                        transparent = { r = 0, g = 0, b = 0, a = 0 },
                    },
                    Color = function(_, name)
                        return PsychopatzCore.UI.Theme.colors[name]
                    end,
                    FontHeight = function() return 14 end,
                },
                Layout = {
                    Scale = function() return 1 end,
                    Pixels = function(value) return math.floor(value + 0.5) end,
                    SetBounds = function(element, x, y, width, height)
                        element:setX(x)
                        element:setY(y)
                        element:setWidth(width)
                        element:setHeight(height)
                    end,
                },
            },
        }
        local UI = PsychopatzCore.UI
        UI.SetLabelText = function(label, value) label.name = tostring(value) end
        package.preload["ISUI/ISPanel"] = function() return true end
        package.preload["ISUI/ISLabel"] = function() return true end
        package.preload["PsychopatzCore/UI/Core/PsychopatzUITheme"] =
            function() return UI.Theme end
        package.preload["PsychopatzCore/UI/Core/PsychopatzUILayout"] =
            function() return UI.Layout end
        package.preload["PsychopatzCore/UI/Components/PsychopatzUIControls"] =
            function() return UI end

        dofile(ROOT .. "Components/PsychopatzFormRow.lua")
        local parent = Base:new(0, 0, 400, 300)
        parent:instantiate()
        local row = UI.CreateFormRow(parent, {
            id = "test-row",
            label = "Opacity",
            valueLabel = true,
            valueText = "46%",
            createControl = function(container)
                local control = Base:new(0, 0, 1, 1)
                control:initialise()
                container:addChild(control)
                return control
            end,
        })
        row:place(0, 0, 300, 29, {
            scale = 1, labelWidth = 100, valueWidth = 48,
            gap = 8, controlHeight = 26,
        })
        assert(row.control.x == 108, "form control x changed")
        assert(row.valueLabel.x == 252, "form value label x changed")
        UI.SetLabelText(row.valueLabel, "100%")
        assert(row.valueLabel.x == 252,
            "dynamic form label escaped its assigned row bounds")

        row:place(0, 0, 300, 29, {
            scale = 1.25, labelWidth = 100, valueWidth = 48,
            gap = 8, controlHeight = 26,
        })
        assert(row.uiScale == 1.25, "form row scale update")
        assert(row.control.uiScale == 1.25, "form control scale propagation")

        UI.Theme.Font = function() return UIFont.Small end
        UI.Theme.TextWidth = function(_, value)
            return #tostring(value or "") * 7
        end
        UI.Layout.Ellipsize = function(value, _, width)
            if #tostring(value or "") * 7 <= width then return value end
            return "..."
        end
        local longRow = UI.CreateFormRow(parent, {
            id = "long-row",
            label = "Minimum reply delay (milliseconds)",
            createControl = function(container)
                local control = Base:new(0, 0, 1, 1)
                control:initialise()
                container:addChild(control)
                return control
            end,
        })
        longRow:place(0, 0, 300, 29, {
            scale = 1, labelWidth = 100, gap = 8, controlHeight = 26,
        })
        assert(longRow.lastLayout.labelWidth > 100,
            "long form label did not receive responsive width")
        assert(longRow.control.x > 108,
            "long form label still overlaps its control")

        print("psychopatz_form_row_smoke: ok")
    end)

    T.test("label_layout", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("runtime_client")
            .. "PsychopatzCore/UI/"

        PsychopatzCore = {
            UI = {
                Theme = { colors = {} },
                Layout = {
                    Scale = function() return 1 end,
                    Pixels = function(value) return value end,
                },
            },
        }
        package.preload["ISUI/ISButton"] = function() return true end
        package.preload["ISUI/ISPanel"] = function() return true end
        package.preload["ISUI/ISScrollingListBox"] = function() return true end
        package.preload["PsychopatzCore/UI/Core/PsychopatzUITheme"] =
            function() return PsychopatzCore.UI.Theme end
        package.preload["PsychopatzCore/UI/Core/PsychopatzUILayout"] =
            function() return PsychopatzCore.UI.Layout end
        package.preload["PsychopatzCore/UI/Components/PsychopatzVirtualizedList"] =
            function() return {} end
        package.preload["PsychopatzCore/UI/Components/PsychopatzScrollPanel"] =
            function() return {} end

        local UI = PsychopatzCore.UI
        dofile(ROOT .. "Components/PsychopatzUIControls.lua")

        local label = {
            x = 337, y = 5, width = 48, height = 18, name = "46%",
        }
        function label:getX() return self.x end
        function label:getY() return self.y end
        function label:getWidth() return self.width end
        function label:getHeight() return self.height end
        function label:setX(value) self.x = value end
        function label:setY(value) self.y = value end
        function label:setWidth(value) self.width = value end
        function label:setHeight(value) self.height = value end
        function label:setNameWithoutMoving(value)
            self.name = value
            self.width = #value
        end

        UI.SetLabelText(label, "55%")
        assert(label.name == "55%", "label text was not updated")
        assert(label.x == 337 and label.y == 5,
            "dynamic label moved outside its responsive row")
        assert(label.width == 48 and label.height == 18,
            "dynamic label changed its assigned layout bounds")

        print("psychopatz_label_layout_smoke: ok")
    end)

    T.test("slider", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("runtime_client")
            .. "PsychopatzCore/UI/"
        package.path = ROOT .. "?.lua;" .. package.path

        local Base = {}
        Base.__index = Base
        function Base:derive()
            local child = {}
            child.__index = child
            setmetatable(child, { __index = self })
            return child
        end
        function Base:new(x, y, width, height)
            return setmetatable({
                x = x, y = y, width = width, height = height,
            }, { __index = self })
        end
        function Base:initialise() end
        function Base:instantiate() end
        function Base:addChild(child) self.child = child end
        function Base:getAbsoluteX() return self.x end
        function Base:bringToTop() end
        function Base:setX(value) self.x = value end
        function Base:setY(value) self.y = value end
        function Base:setWidth(value) self.width = value end
        function Base:setHeight(value) self.height = value end
        function Base:drawRect() end
        function Base:drawRectBorder() end

        ISPanel = Base
        PsychopatzCore = { UI = {} }
        UIFont = { Small = 1 }
        PsychopatzCore.UI.Theme = {
            colors = {
                transparent = { r = 0, g = 0, b = 0, a = 0 },
                surfaceRaised = { r = 0.1, g = 0.1, b = 0.1, a = 1 },
                border = { r = 0.2, g = 0.2, b = 0.2, a = 1 },
                borderStrong = { r = 0.3, g = 0.3, b = 0.3, a = 1 },
                accent = { r = 0, g = 1, b = 1, a = 1 },
                textMuted = { r = 0.5, g = 0.5, b = 0.5, a = 1 },
            },
            Color = function(_, name)
                return PsychopatzCore.UI.Theme.colors[name]
            end,
        }
        PsychopatzCore.UI.Layout = {
            Scale = function() return 1 end,
            Pixels = function(value) return math.floor(value + 0.5) end,
        }

        package.preload["ISUI/ISPanel"] = function() return Base end
        package.preload["PsychopatzCore/UI/Core/PsychopatzUITheme"] =
            function() return PsychopatzCore.UI.Theme end
        package.preload["PsychopatzCore/UI/Core/PsychopatzUILayout"] =
            function() return PsychopatzCore.UI.Layout end

        local UI = PsychopatzCore.UI
        local changedValue
        local parent = { addChild = function(self, child) self.child = child end }
        dofile(ROOT .. "Components/PsychopatzSlider.lua")
        local slider = UI.CreateSlider(parent, {
            min = 20, max = 100, step = 1, value = 30,
            onChange = function(_, value) changedValue = value end,
        })

        assert(slider:getValue() == 30, "slider initial value")
        assert(slider:setValue(110) == 100, "slider maximum clamp")
        assert(changedValue == 100, "slider change callback")
        assert(slider:setValue(20) == 20, "slider minimum clamp")
        assert(slider:valueFromMouse(-10) == 20, "slider mouse minimum clamp")
        assert(slider:valueFromMouse(1000) == 100, "slider mouse maximum clamp")
        slider:setValue(55, true)
        assert(changedValue == 20, "silent slider update fired callback")
        assert(parent.child == slider, "slider parent attachment")

        print("psychopatz_slider_smoke: ok")
    end)

    T.test("translation_coverage_window_load", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local CLIENT = T.layerRoot("runtime_client")
        package.path = CLIENT .. "?.lua;" .. package.path

        local WindowBase = {}
        WindowBase.__index = WindowBase
        function WindowBase:derive(name)
            local class = { Type = name }
            class.__index = class
            setmetatable(class, { __index = self })
            return class
        end

        PsychopatzCore = {
            UI = {
                Layout = {},
                Theme = {},
                Window = WindowBase,
            },
            Debug = { CanUse = function() return false end },
            Translation = {
                GetKey = function(key, fallback) return fallback or key end,
                FormatKey = function(_, fallback) return fallback end,
            },
            TranslationDiagnostics = {},
        }
        CustomTranslationManager = { getLanguage = function() return "EN" end }

        package.preload["ISUI/ISTextEntryBox"] = function() return true end
        package.preload["ISUI/ISRichTextPanel"] = function() return true end
        package.preload["PsychopatzCore/UI/PsychopatzUI"] =
            function() return PsychopatzCore.UI end
        package.preload["PsychopatzCore/Translation/PsychopatzCoreTranslationDiagnostics"] =
            function() return PsychopatzCore.TranslationDiagnostics end

        dofile(CLIENT .. "PsychopatzCore/UI/PsychopatzTranslationCoverageWindow.lua")
        assert(type(PsychopatzTranslationCoverageWindow.Open) == "function",
            "coverage window public Open method was not installed")
        assert(PsychopatzTranslationCoverageWindow.Open() == nil,
            "unauthorized coverage window unexpectedly opened")

        print("psychopatz_translation_coverage_window_load_smoke: ok")
    end)

    T.test("ui_components", function()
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

        local variant
        PsychopatzCore = { UI = {
            CreateButton = function(_, definition)
                return {
                    title = definition.title,
                    setTitle = function(self, value) self.title = value end,
                }
            end,
            SetButtonVariant = function(button, value)
                variant = value
                button.variant = value
                return button
            end,
        } }
        package.preload["PsychopatzCore/UI/Components/PsychopatzUIControls"] =
            function() return PsychopatzCore.UI end

        dofile(ROOT .. "Components/PsychopatzToggleButton.lua")
        local toggle = PsychopatzCore.UI.CreateToggleButton(nil, {
            offTitle = "Assign", onTitle = "Remove",
            offVariant = "quiet", onVariant = "warning",
        })
        equal(toggle.title, "Assign", "toggle initial title")
        equal(toggle:getToggleState(), false, "toggle initial state")
        toggle:setToggleState(true)
        equal(toggle.title, "Remove", "toggle active title")
        equal(variant, "warning", "toggle active variant")
        equal(toggle:toggle(), false, "toggle reverses state")
        equal(toggle.title, "Assign", "toggle restored title")

        local Window = {}
        function Window:derive()
            local class = {}
            class.__index = class
            setmetatable(class, { __index = self })
            return class
        end
        PsychopatzCore.UI.Window = Window
        PsychopatzCore.UI.Layout = {}
        PsychopatzCore.UI.Theme = { colors = { text = {} } }
        package.preload["PsychopatzCore/UI/PsychopatzWindow"] = function() return Window end

        dofile(ROOT .. "PsychopatzNotificationWindow.lua")
        PsychopatzCore.Notifications.instance = {}
        local shown, reason = PsychopatzCore.Notifications.Show({
            id = "search:1", title = "Complete", details = { "Fridge: Beans" },
        })
        equal(shown, true, "notification queued")
        equal(#PsychopatzCore.Notifications.Queue, 1, "notification queue size")
        shown, reason = PsychopatzCore.Notifications.Show({ id = "search:1" })
        equal(shown, false, "duplicate notification rejected")
        equal(reason, "duplicate", "duplicate notification reason")

        print("psychopatz_ui_components_smoke: ok")
    end)

    T.test("ui_theme", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local CLIENT_ROOT = T.layerRoot("runtime_client")
        local ROOT = CLIENT_ROOT .. "PsychopatzCore/UI/Core/"
        package.path = CLIENT_ROOT .. "?.lua;" .. ROOT .. "?.lua;" .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        PsychopatzCore = { UI = {} }
        local coreBootstrapCalls = 0
        package.preload["PsychopatzCore/00_PsychopatzCore_Init"] = function()
            coreBootstrapCalls = coreBootstrapCalls + 1
            return true
        end
        local values = {}
        local themeStore = {
            loaded = true,
            Get = function(_, key, fallback) return values[key] or fallback end,
            Set = function(_, key, value) values[key] = value return value end,
        }
        PsychopatzCore.Settings = {
            Open = function() return themeStore end,
        }
        package.preload["PsychopatzCore/Settings/PsychopatzSettings"] = function()
            return PsychopatzCore.Settings
        end
        local Theme = dofile(ROOT .. "PsychopatzUITheme.lua")

        equal(coreBootstrapCalls, 0, "theme must not bootstrap shared Core")

        equal(Theme.GetPresetID(), "cyan", "default theme preset")
        local revision = Theme.GetRevision()
        equal(Theme.SetPreset("green"), "green", "theme preset selection")
        equal(Theme.GetPresetID(), "green", "selected theme preset")
        equal(Theme.GetRevision(), revision + 1, "theme revision increments")
        equal(Theme.colors.accent.g, 0.82, "selected theme accent")
        equal(values.themePreset, "green", "theme preset persisted")
        equal(Theme.SetPreset("not-a-preset"), "cyan", "invalid theme falls back")
        equal(Theme.GetPresetID(), "cyan", "fallback theme preset")
        Theme.Reset()
        equal(Theme.GetPresetID(), "cyan", "theme reset")

        print("psychopatz_ui_theme_smoke: ok")
    end)

    T.test("widget_window", function()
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

        local UI = {}
        PsychopatzCore = { UI = UI }
        UI.Theme = {
            Color = function(_, name, alpha)
                return { name = name, a = alpha == nil and 1 or alpha }
            end,
        }
        UI.SetButtonTheme = function(button, definition)
            button.psychopatzThemeOverride = definition
            return button
        end
        UI.ImageResolver = {
            Resolve = function(path) return path end,
        }
        package.preload[
            "PsychopatzCore/UI/Components/PsychopatzUIControls"] = function()
                return true
            end
        package.preload[
            "PsychopatzCore/UI/Components/PsychopatzWindowToolbar"] = function()
                return dofile(ROOT .. "Components/PsychopatzWindowToolbar.lua")
            end

        function UI.CreateButton(parent, definition)
            local button = {
                title = definition.title,
                target = definition.target,
                onclick = definition.onclick,
                width = 1,
                height = 1,
                visible = false,
            }
            function button:setTitle(value) self.title = value end
            function button:setDisplayBackground(value) self.displayBackground = value end
            function button:setImage(value) self.image = value end
            function button:forceImageSize(width, height)
                self.forcedWidthImage, self.forcedHeightImage = width, height
            end
            function button:setWidth(value) self.width = value end
            function button:setHeight(value) self.height = value end
            function button:setX(value) self.x = value end
            function button:setY(value) self.y = value end
            function button:setVisible(value) self.visible = value end
            function button:bringToTop() self.broughtToTop = true end
            parent:addChild(button)
            return button
        end

        local nativePin = { x = 100, y = 1, width = 16, height = 16 }
        function nativePin:getX() return self.x end
        function nativePin:getY() return self.y end
        function nativePin:getWidth() return self.width end
        function nativePin:getHeight() return self.height end
        function nativePin:setX(value) self.x = value end
        function nativePin:setWidth(value) self.width = value end
        function nativePin:setHeight(value) self.height = value end

        local window = {
            width = 140,
            children = {},
            psychopatzTitlebarPinButton = nativePin,
        }
        function window:addChild(child) self.children[#self.children + 1] = child end
        function window:titleBarHeight() return 18 end
        function window:getWidth() return self.width end
        function window:saveGeometry() self.saveCount = (self.saveCount or 0) + 1 end

        local changed
        local WidgetWindow = dofile(ROOT .. "Components/PsychopatzWidgetWindow.lua")
        local button = WidgetWindow.Install(window, {
            id = "smoke-widget",
            onDetachedChanged = function(_, value) changed = value end,
        })
        equal(button, window.psychopatzWidgetButton, "widget button installed")
        equal(button.image, WidgetWindow.ATTACHED_ICON, "attached lock icon")
        equal(button.visible, true, "widget button visible")
        equal(button.x, 83, "widget button beside native pin")
        equal(button.y, 1, "widget button title-bar y")
        equal(button.forcedWidthImage, 14, "widget icon size")
        equal(WidgetWindow.IsDetached(window), false, "default widget state")

        local toolbar = window.psychopatzWindowToolbar
        equal(toolbar ~= nil, true, "toolbar installed")
        local custom = toolbar:Add({
            id = "smoke-custom",
            image = "media/ui/MP/mp_ui_star.png",
            order = 200,
        })
        equal(custom ~= nil, true, "custom toolbar button installed")
        equal(custom.x, 66, "custom button follows widget button")
        equal(toolbar:Find("smoke-custom"), custom, "custom button find")
        equal(toolbar:SetVisible("smoke-custom", false), true,
            "custom button visibility update")
        equal(custom.visible, false, "custom button hidden")
        equal(button.x, 83, "widget reclaims hidden button space")
        equal(toolbar:SetVisible("smoke-custom", true), true,
            "custom button visibility restore")
        equal(custom.x, 66, "custom button visibility restore layout")
        equal(toolbar:SetEnabled("smoke-custom", false), true,
            "custom button enabled state update")
        equal(custom.enable, false, "custom button disabled")
        equal(toolbar:SetTooltip("smoke-custom", "Custom action"), true,
            "custom button tooltip update")
        equal(custom.tooltip, "Custom action", "custom button tooltip")

        equal(WidgetWindow.Toggle(window), true, "widget detaches")
        equal(WidgetWindow.IsDetached(window), true, "detached widget state")
        equal(button.image, WidgetWindow.DETACHED_ICON, "detached lock icon")
        equal(changed, true, "detach callback")
        equal(window.saveCount, 1, "detach state saved")

        window.width = 160
        WidgetWindow.Sync(window)
        equal(button.x, 103, "widget button follows resized title bar")
        equal(custom.x, 86, "custom button follows resized title bar")
        equal(nativePin.x, 120, "native title-bar control follows resized window")
        window.psychopatzTitlebarControlScale = 0.75
        WidgetWindow.Sync(window)
        equal(nativePin.width, 12, "native title-bar control scales down")
        equal(button.width, 12, "custom toolbar control scales down")
        equal(button.forcedWidthImage, 10, "custom toolbar icon scales down")
        window.psychopatzTitlebarControlScale = 1
        WidgetWindow.Sync(window)
        equal(nativePin.width, 16, "native title-bar control restores its size")
        equal(WidgetWindow.Toggle(window), false, "widget reattaches")
        equal(button.image, WidgetWindow.ATTACHED_ICON, "reattached lock icon")
        equal(changed, false, "attach callback")
        equal(window.saveCount, 2, "attach state saved")

        equal(toolbar:Remove("smoke-custom"), true, "custom button removed")
        equal(toolbar:Find("smoke-custom"), nil, "custom button no longer found")
        equal(button.x, 103, "widget reclaims removed button space")

        print("psychopatz_widget_window_smoke: ok")
    end)

    T.test("admin_debug_window_item_autocomplete_and_spawn_resolution", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
            { "PsychopatzCore", "server" },
        })

        local function equal(actual, expected, message)
            assert(actual == expected,
                string.format("%s (expected %s, got %s)", message, tostring(expected), tostring(actual)))
        end

        UIFont = { Small = "Small", Medium = "Medium", Large = "Large" }
        Keyboard = { KEY_ESCAPE = 1, KEY_TAB = 15, KEY_UP = 200, KEY_DOWN = 208 }

        local function makeWidget(x, y, w, h)
            return {
                x = x or 0, y = y or 0, width = w or 1, height = h or 1,
                visible = true, enable = true, children = {},
                initialise = function() end,
                instantiate = function() end,
                addChild = function(self, child) self.children[#self.children + 1] = child end,
                setX = function(self, v) self.x = v end,
                setY = function(self, v) self.y = v end,
                setWidth = function(self, v) self.width = v end,
                setHeight = function(self, v) self.height = v end,
                getX = function(self) return self.x end,
                getY = function(self) return self.y end,
                getWidth = function(self) return self.width end,
                getHeight = function(self) return self.height end,
                setVisible = function(self, v) self.visible = v == true end,
                getIsVisible = function(self) return self.visible == true end,
                setEnable = function(self, v) self.enable = v == true end,
                setResizable = function() end,
                titleBarHeight = function() return 18 end,
                removeFromUIManager = function(self) self.removed = true end,
            }
        end

        ISButton = {
            new = function(_, x, y, w, h, title, target, onclick)
                local b = makeWidget(x, y, w, h)
                b.title = title or ""
                b.target = target
                b.onclick = onclick
                b.textColor = { r = 0.9, g = 0.9, b = 0.9, a = 1 }
                b.setTitle = function(self, t) self.title = t end
                b.getTitle = function(self) return self.title end
                b.render = function() end
                b.drawTextureScaledAspect = function() end
                b.drawText = function() end
                return b
            end,
        }
        package.preload["ISUI/ISButton"] = function() return ISButton end

        ISLabel = {
            new = function(_, x, y, h, name)
                local l = makeWidget(x, y, 80, h)
                l.name = name
                return l
            end,
        }

        ISTextEntryBox = {
            new = function(_, text, x, y, w, h)
                local e = makeWidget(x, y, w, h)
                e.text = tostring(text or "")
                e.getText = function(self) return self.text end
                e.getInternalText = function(self) return self.text end
                e.setText = function(self, v) self.text = tostring(v or "") end
                e.setOnlyNumbers = function(self, v) self.onlyNumbers = v == true end
                e.setClearButton = function(self, v) self.hasClear = v == true end
                e.setCursorPos = function(self, p) self.cursorPos = p end
                return e
            end,
        }

        local function makeScriptItem(ft, dn, cat, modId)
            return {
                getFullName = function() return ft end,
                getDisplayName = function() return dn end,
                getDisplayCategory = function() return cat or "Item" end,
                getModID = function() return modId or "pz-vanilla" end,
                getObsolete = function() return false end,
            }
        end
        local scriptList = {
            makeScriptItem("Base.Katana", "Katana", "Weapon", "pz-vanilla"),
            makeScriptItem("Base.WalkieTalkie5", "Military Walkie Talkie", "Communications", "pz-vanilla"),
            makeScriptItem("Base.WalkieTalkie2", "ValuTech Walkie Talkie", "Communications", "pz-vanilla"),
            makeScriptItem("Brita.M4A1_Sopmod", "M4A1 SOPMOD Carbine", "Weapon", "Brita"),
        }
        local byFT = {}
        for i = 1, #scriptList do byFT[scriptList[i]:getFullName()] = scriptList[i] end

        getScriptManager = function()
            return {
                getAllItems = function()
                    return {
                        size = function() return #scriptList end,
                        get = function(_, idx) return scriptList[idx + 1] end,
                    }
                end,
                getItem = function(_, id) return byFT[id] end,
                FindItem = function(_, id) return byFT[id] end,
            }
        end
        local fakeTex = { getWidth = function() return 32 end, getHeight = function() return 32 end }
        getItemTex = function(ft) return byFT[ft] and fakeTex or nil end
        getPlayer = function() return { steamID = "owner" } end
        HaloTextHelper = nil

        local sentCommands = {}
        PsychopatzCore = {
            COMMAND_MODULE = "PsychopatzCore",
            IsOwner = function() return true end,
            Debug = {
                COMMAND = "SetDebugAccess",
                IsLocalOverrideEnabled = function() return false end,
                SetLocalOverride = function() end,
            },
            DebugHub = { Open = function() end },
            Transport = {
                SendToAuthority = function(mod, cmd, args)
                    sentCommands[#sentCommands + 1] = { module = mod, command = cmd, args = args }
                end,
            },
            UI = {
                StyleButton = function(btn, variant)
                    btn.psychopatzVariant = variant
                    return btn
                end,
                CreateButton = function(parent, def)
                    local b = ISButton:new(0, 0, def.width or 80, 20, def.title, def.target or parent, def.onclick)
                    b.internal = def.id
                    b.psychopatzVariant = def.variant or "default"
                    if parent and parent.addChild then parent:addChild(b) end
                    return b
                end,
                CreateCheckbox = function(parent, def)
                    local c = makeWidget(def.x or 0, def.y or 0, def.width or 200, 20)
                    c.checked = def.value == true
                    c.isSelected = function(self) return self.checked == true end
                    c.setSelected = function(self, _, v) self.checked = v == true end
                    c.setChecked = function(self, v) self.checked = v == true end
                    if parent and parent.addChild then parent:addChild(c) end
                    return c
                end,
                CreateToggleButton = function(parent, def)
                    local b = ISButton:new(0, 0, 230, 20, def.offTitle, def.target or parent, nil)
                    b.state = def.value == true
                    b.getToggleState = function(self) return self.state == true end
                    if parent and parent.addChild then parent:addChild(b) end
                    return b
                end,
            },
        }
        require "PsychopatzCore/UI/Components/PsychopatzImageResolver"
        require "PsychopatzCore/UI/Components/PsychopatzAutocompleteChip"
        require "PsychopatzCore/UI/Components/PsychopatzItemAutocompleteInput"

        PsychopatzWindow = {
            derive = function(self, name)
                local child = { Type = name }
                child.__index = child
                setmetatable(child, { __index = self })
                return child
            end,
            initialise = function() end,
            createChildren = function() end,
            render = function() end,
        }

        local ItemAC = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzItemAutocomplete"
        ItemAC.Invalidate()
        package.loaded["PsychopatzCore/Debug/PsychopatzDebugClient_Window"] = nil
        require "PsychopatzCore/Debug/PsychopatzDebugClient_Window"

        local win = setmetatable(makeWidget(0, 0, 250, 100), PsychopatzDebugWindow)
        win:initialise()
        win:createChildren()

        local baseHeight = win:getHeight()
        local baseExecY = win.executeBtn:getY()
        equal(win.chkSpawn:isSelected(1), false, "Spawn Item starts unchecked")

        -- 1. Clear button resets to empty string (no forced "Base.")
        win.itemEntry:clear()
        equal(win.itemEntry:getText(), "", "clear() resets Item ID to empty string")

        -- 2. Typing "walkie" opens inline icon-bearing suggestions and shifts bottom controls down
        win.itemEntry:setText("walkie")
        win.itemEntry:onTextChange()
        equal(win.itemAutocomplete.visibleCount, 2, "typing 'walkie' surfaces both walkie-talkie items")
        assert(win.executeBtn:getY() > baseExecY, "EXECUTE button shifts below visible suggestions")
        assert(win:getHeight() > baseHeight, "window expands while suggestions are visible")
        assert(win.itemAutocomplete.buttons[1]._autocompleteIconTex == fakeTex,
            "suggestion chip attaches resolved item icon texture")

        -- 3. Down arrow moves highlight, Tab selects canonical fullType, auto-checks Spawn Item, and restores height
        win.itemEntry:onOtherKey(Keyboard.KEY_DOWN)
        equal(win.itemAutocomplete.selectedIndex, 2, "Down key highlights second suggestion")
        local pickedFT = win.itemAutocomplete.items[2].fullType
        win.itemEntry:onOtherKey(Keyboard.KEY_TAB)
        equal(win.itemEntry:getText(), pickedFT, "Tab fills selected canonical fullType")
        equal(win.chkSpawn:isSelected(1), true, "picking a suggestion auto-checks Spawn Item")
        equal(win.itemAutocomplete.visibleCount, 0, "suggestions collapse after pick")
        equal(win.executeBtn:getY(), baseExecY, "EXECUTE button restores original Y")
        equal(win:getHeight(), baseHeight, "window height restores after pick")

        -- 4. Typing a plain name ("military walkie") and clicking EXECUTE directly resolves to Base.WalkieTalkie5
        win.itemEntry:setText("military walkie")
        win.itemEntry:onTextChange()
        win:onExecute()
        local lastCmd = sentCommands[#sentCommands]
        equal(lastCmd.command, "GrantPowers", "onExecute sends GrantPowers")
        equal(lastCmd.args.itemID, "Base.WalkieTalkie5", "bare display name resolves to Base.WalkieTalkie5 on EXECUTE")
        equal(win.itemEntry:getText(), "Base.WalkieTalkie5", "Item ID box normalizes to resolved fullType")
        equal(win.itemAutocomplete.visibleCount, 0, "suggestions close on EXECUTE")

        -- 5. Typing fullType directly ("Brita.M4A1_Sopmod") still works seamlessly + Enter executes immediately
        local beforeCount = #sentCommands
        win.itemEntry:setText("Brita.M4A1_Sopmod")
        win.itemEntry:onTextChange()
        equal(win.itemAutocomplete.visibleCount, 0, "exact sole fullType keeps dropdown closed")
        win.itemEntry:onCommandEntered()
        assert(#sentCommands > beforeCount, "Enter on exact fullType executes immediately")
        equal(sentCommands[#sentCommands].args.itemID, "Brita.M4A1_Sopmod", "exact modded fullType spawns cleanly")

        -- 6. Server-side PsychopatzDebugServer fallback also resolves bare name -> canonical script ID
        local given = {}
        PsychopatzCore._specialCommandHandlerInstalled = nil
        PsychopatzCore.RuntimeRole = { AllowsServerCode = function() return true end }
        PsychopatzCore.ItemTransfer = {
            GiveToPlayer = function(_, itemType, count)
                given[#given + 1] = { itemType = itemType, count = count }
                return true
            end,
        }
        PsychopatzCore.DebugSettings = { COMMAND = "DS", APPLY_COMMAND = "DSA" }
        local serverCmdHandler = nil
        Events = { OnClientCommand = { Add = function(fn) serverCmdHandler = fn end } }
        package.preload["PsychopatzCore/00_PsychopatzCore_Init"] = function() return PsychopatzCore end
        package.preload["PsychopatzCore/Runtime/PC_RuntimeRole"] = function() return PsychopatzCore.RuntimeRole end
        package.preload["PsychopatzCore/Inventory/PsychopatzItemTransfer"] = function() return PsychopatzCore.ItemTransfer end
        package.preload["PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldPresence"] = function() return { COMMAND = "SWP" } end
        package.preload["PsychopatzCore/Storage/PsychopatzStorage"] = function() return { WorldAnchor = { COMMAND_REQUEST = "WA" } } end
        package.preload["PsychopatzCore/Runtime/PC_Transport"] = function() return PsychopatzCore.Transport end
        package.preload["PsychopatzCore/Debug/PsychopatzWorldEventDebugTriggers"] = function()
            return { COMMAND = "WEC", SNAPSHOT_COMMAND = "WESC", CAPTURE_COMMAND = "WECC" }
        end
        package.loaded["PsychopatzCore/Debug/PsychopatzDebugServer"] = nil
        require "PsychopatzCore/Debug/PsychopatzDebugServer"
        assert(type(serverCmdHandler) == "function", "PsychopatzDebugServer registered OnClientCommand handler")
        serverCmdHandler("PsychopatzCore", "GrantPowers", { steamID = "owner" }, {
            doSpawn = true, itemID = "katana", quantity = 2,
        })
        equal(#given, 1, "server GrantPowers spawned resolved item")
        equal(given[1].itemType, "Base.Katana", "server fallback resolved 'katana' to Base.Katana")
        equal(given[1].count, 2, "server preserved requested spawn quantity")

        win:close()
        ItemAC.Invalidate()
    end)
end)

return T.finish("ui_preview_map.ui_widgets_theme")
