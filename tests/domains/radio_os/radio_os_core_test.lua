-- Consolidated PsychopatzCore domain test suite: radio_os/radio_os_core (14 cases)
-- @allow-fault-injection: internal Core unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("radio_os.radio_os_core", function()
    T.test("custom_radio_client", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = "Contents/mods/PsychopatzCore/" .. T.runtime() .. "/media/lua/"
        local COMMON = T.layerRoot("common_shared")
        package.path = COMMON .. "?.lua;" .. ROOT .. "shared/?.lua;" .. ROOT .. "client/?.lua;"
            .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local tickCallback
        local originalReads = 0
        local clock = 5000
        Events = {
            OnTick = { Add = function(callback) tickCallback = callback end },
        }
        RWMChannel = {
            readFromObject = function() originalReads = originalReads + 1; return true end,
        }
        package.preload["RadioCom/RadioWindowModules/RWMChannel"] = function()
            return RWMChannel
        end
        getText = function(key)
            return key == "UI_TestScan" and "Scan for Frequencies" or key
        end
        getTimestampMs = function() return clock end

        local function list()
            local values = {}
            return {
                values = values,
                size = function(self) return #self.values end,
                get = function(self, index) return self.values[index + 1] end,
                add = function(self, value) self.values[#self.values + 1] = value end,
            }
        end

        PresetEntry = {
            new = function(name, frequency)
                return {
                    getName = function() return name end,
                    getFrequency = function() return frequency end,
                }
            end,
        }

        dofile(ROOT .. "shared/PsychopatzCore/00_PsychopatzCore_Init.lua")
        local Radio = PsychopatzCore.CustomRadio
        Radio.RegisterChannel({
            id = "test.scan", name = "Fallback", nameKey = "UI_TestScan",
            guid = "TEST-SCAN", frequency = 144200, autoPreset = true,
        })

        local presets = list()
        local transmissions = 0
        local volume = 0.1
        local mutedMicrophone = false
        local data = {
            getDevicePresets = function()
                return {
                    getPresets = function() return presets end,
                    getMaxPresets = function() return 10 end,
                }
            end,
            getMinChannelRange = function() return 75000 end,
            getMaxChannelRange = function() return 150000 end,
            transmitPresets = function() transmissions = transmissions + 1 end,
            getIsTurnedOn = function() return true end,
            getPower = function() return 1 end,
            getIsPortable = function() return true end,
            getIsTwoWay = function() return true end,
            getIsTelevision = function() return false end,
            getDeviceVolume = function() return volume end,
            getMicIsMuted = function() return mutedMicrophone end,
            getChannel = function() return 144200 end,
        }

        local item = { getDeviceData = function() return data end }
        instanceof = function(value, typeName)
            return value == item and typeName == "Radio"
        end
        local player = {
            isDead = function() return false end,
            getPrimaryHandItem = function() return nil end,
            getSecondaryHandItem = function() return nil end,
            getAttachedItems = function()
                return {
                    size = function() return 1 end,
                    get = function()
                        return { getItem = function() return item end }
                    end,
                }
            end,
        }
        getSpecificPlayer = function(playerNum)
            return playerNum == 0 and player or nil
        end

        dofile(ROOT .. "client/PsychopatzCore/Radio/PsychopatzCustomRadioClient.lua")
        local panel = setmetatable({}, { __index = RWMChannel })
        equal(panel:readFromObject(player, item, data, "InventoryItem"), true,
            "vanilla radio panel still runs")
        equal(originalReads, 1, "preset injection preserves vanilla read behavior")
        equal(presets:size(), 1, "custom channel appears as a vanilla preset")
        equal(presets:get(0):getName(), "Scan for Frequencies",
            "preset uses localized channel name")
        equal(transmissions, 1, "new preset synchronizes once")
        panel:readFromObject(player, item, data, "InventoryItem")
        equal(presets:size(), 1, "opening the radio never duplicates the preset")
        equal(transmissions, 1, "existing preset does not retransmit")

        local listened = 0
        Radio.RegisterListener("test.scan", "test", function(context)
            equal(context.deviceData, data, "listener receives native device data")
            listened = listened + 1
        end)
        tickCallback()
        equal(listened, 1, "belt-attached tuned radio activates channel listener")

        volume = 0
        clock = 10000
        tickCallback()
        equal(listened, 1, "muted speaker suppresses channel listener")

        volume = 0.1
        mutedMicrophone = true
        clock = 15000
        tickCallback()
        equal(listened, 1, "muted microphone suppresses channel listener")

        print("psychopatz_custom_radio_client_smoke: ok")
    end)

    T.test("custom_radio", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = "Contents/mods/PsychopatzCore/" .. T.runtime() .. "/media/lua/"
        local COMMON = T.layerRoot("common_shared")
        package.path = COMMON .. "?.lua;" .. ROOT .. "shared/?.lua;" .. ROOT .. "server/?.lua;"
            .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local loadCallback
        Events = {
            OnLoadRadioScripts = {
                Add = function(callback) loadCallback = callback end,
            },
        }
        ChannelCategory = {
            Radio = "Radio", Emergency = "Emergency", Television = "Television",
            Military = "Military", Amateur = "Amateur", Bandit = "Bandit",
            Other = "Other",
        }

        local createdNative
        DynamicRadioChannel = {
            new = function(name, frequency, category, guid)
                createdNative = {
                    name = name, frequency = frequency,
                    category = category, guid = guid,
                    setAirCounterMultiplier = function() end,
                    setAiringBroadcast = function(self, value)
                        self.broadcast = value
                    end,
                }
                return createdNative
            end,
        }
        RadioBroadCast = {
            new = function(id)
                return {
                    id = id,
                    lines = {},
                    AddRadioLine = function(self, line)
                        self.lines[#self.lines + 1] = line
                    end,
                }
            end,
        }
        RadioLine = {
            new = function(text, r, g, b, effects)
                return {
                    text = text, r = r, g = g, b = b, effects = effects,
                    setAirTime = function(self, value) self.airTime = value end,
                }
            end,
        }
        getTimestampMs = function() return 1234 end

        dofile(ROOT .. "shared/PsychopatzCore/00_PsychopatzCore_Init.lua")
        local Radio = PsychopatzCore.CustomRadio
        equal(Radio.RegisterChannel({
            id = "test.scan", name = "Scan", guid = "TEST-SCAN",
            frequency = 144200, category = "Amateur",
        }), true, "custom channel registers")

        Radio.RegisterMessagePack("test.generic", {
            channel = "test.scan", eventType = "discovery", priority = 0,
            messages = { { lines = { "Generic {location}" } } },
        })
        Radio.RegisterMessagePack("test.refugee", {
            channel = "test.scan", eventType = "discovery", priority = 100,
            matches = function(context) return context.kind == "refugee" end,
            messages = { { lines = { "Help near {location}", "<fzzt>" } } },
        })

        local selected = Radio.SelectMessage("test.scan", "discovery", {
            kind = "refugee", location = "grid 10, 20",
            random = function() return 1 end,
        })
        equal(selected.packID, "test.refugee",
            "highest-priority matching flavor pack wins")
        equal(selected.lines[1].text, "Help near grid 10, 20",
            "message tokens expand from event context")
        equal(selected.lines[1].displayText, nil,
            "radio selection keeps Markdown out of the received message")

        PsychopatzCore.Translation.RegisterProvider("TestRadio", {
            getKey = function(key, fallback)
                if key == "UI_TestRadio_Keyed" then
                    return "Keyed %1 {location}"
                end
                return fallback
            end,
        })
        Radio.RegisterMessagePack("test.keyed", {
            channel = "test.scan", eventType = "keyed", priority = 0,
            messages = { { lines = {
                {
                    textKey = "UI_TestRadio_Keyed",
                    textFallback = "Fallback %1 {location}",
                    textSource = "TestRadio",
                    textArgs = { "value" },
                },
            } } },
        })
        local keyed = Radio.SelectMessage("test.scan", "keyed", {
            location = "grid 10, 20", random = function() return 1 end,
        })
        equal(keyed.lines[1].text, "Keyed value grid 10, 20",
            "radio message keys resolve before context expansion")

        local manager = {
            getRadioChannel = function() return nil end,
            AddChannel = function(self, channel) self.added = channel end,
        }
        dofile(ROOT .. "server/PsychopatzCore/Radio/PsychopatzCustomRadioServer.lua")
        loadCallback(manager, true)
        equal(manager.added, createdNative, "channel uses native radio registration")
        local aired = Radio.AirEvent("test.scan", "discovery", {
            kind = "refugee", location = "grid 10, 20",
            random = function() return 1 end,
        })
        equal(aired, true, "native broadcast airs")
        equal(createdNative.broadcast.lines[1].text, "Help near grid 10, 20",
            "native broadcast receives selected custom text")

        Radio.RegisterMessagePack("test.markdown", {
            channel = "test.scan", eventType = "markdown", priority = 10,
            messages = { { lines = { "**Help** *chuckles*" } } },
        })
        local markdownSelected = Radio.SelectMessage("test.scan", "markdown", {
            random = function() return 1 end,
        })
        equal(markdownSelected.lines[1].text, "**Help** *chuckles*",
            "radio keeps canonical Markdown text for diagnostics")
        equal(markdownSelected.lines[1].displayText, nil,
            "radio does not derive display text during message selection")
        local markdownAired = Radio.AirEvent("test.scan", "markdown", {
            random = function() return 1 end,
        })
        equal(markdownAired, true, "Markdown radio broadcast airs")
        equal(createdNative.broadcast.lines[1].text, "Help chuckles",
            "native broadcast uses the Markdown display projection")

        local listens = 0
        Radio.RegisterListener("test.scan", "test.listener", function()
            listens = listens + 1
        end)
        equal(Radio.NotifyTuned("test.scan", {}), 1,
            "registered tune listeners are reusable across mods")
        equal(listens, 1, "tune listener runs")

        print("psychopatz_custom_radio_smoke: ok")
    end)

    T.test("radio_actions", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.path("runtime_client", "PsychopatzCore/")
        package.path = T.path("runtime_client", "?.lua;")
            .. package.path

        local function assertEqual(actual, expected, label)
            if actual ~= expected then
                error((label or "assertEqual") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        package.preload["ISUI/ISButton"] = function() return true end
        package.preload["ISUI/ISContextMenu"] = function() return true end
        package.preload["RadioCom/ISRadioWindow"] = function() return true end

        local function fakeButton(title)
            return {
                width = 118,
                height = 20,
                title = title or "",
                visible = true,
                initialise = function() end,
                instantiate = function() end,
                setVisible = function(self, value) self.visible = value end,
                setTitle = function(self, value) self.title = value end,
                getTitle = function(self) return self.title end,
                setX = function(self, value) self.x = value end,
                setY = function(self, value) self.y = value end,
                setWidth = function(self, value) self.width = value end,
                setHeight = function(self, value) self.height = value end,
                getWidth = function(self) return self.width end,
                getHeight = function(self) return self.height end,
            }
        end

        ISButton = {
            new = function(_, _, _, width, height, title, target, onclick)
                local button = fakeButton(title)
                button.width = width
                button.height = height
                button.target = target
                button.onclick = onclick
                return button
            end,
        }

        ISRadioWindow = {
            createChildren = function() end,
            prerender = function() end,
        }
        PsychopatzCore = {}
        dofile(T.layerRoot("common_shared")
            .. "PsychopatzCore/Radio/PC_RadioDeviceState.lua")

        dofile(ROOT .. "UI/Radio/PsychopatzRadioActions.lua")

        local Actions = PsychopatzCore.RadioActions
        local calls = {}
        assertEqual(Actions.Register({
            id = "smoke.second",
            label = "Second",
            order = 20,
            onClick = function() calls[#calls + 1] = "second" end,
        }), true, "register second")
        assertEqual(Actions.Register({
            id = "smoke.first",
            label = "First",
            order = 10,
            onClick = function() calls[#calls + 1] = "first" end,
        }), true, "register first")
        assertEqual(Actions.Register({ id = "invalid" }), false, "invalid registration")

        local registered = Actions.List()
        assertEqual(#registered, 2, "registered count")
        assertEqual(registered[1].id, "smoke.first", "sorted order")

        getSpecificPlayer = function() return { id = "player" } end
        local radio = {
            playerNum = 0,
            deviceData = {
                isTelevision = function() return false end,
                getIsTwoWay = function() return true end,
                getIsPortable = function() return true end,
                getIsTelevision = function() return false end,
                getIsTurnedOn = function() return true end,
                getPower = function() return 1 end,
                getDeviceVolume = function() return 0.1 end,
                getMicIsMuted = function() return false end,
            },
        }
        assertEqual(#Actions.GetAvailable(radio), 2, "two available actions")

        local boundButton = fakeButton("")
        Actions.BindButton(boundButton, registered[1], radio)
        assertEqual(boundButton.enable, true, "active radio enables actions")
        radio.deviceData.getDeviceVolume = function() return 0 end
        Actions.BindButton(boundButton, registered[1], radio)
        assertEqual(boundButton.enable, false, "muted speaker disables actions")
        radio.deviceData.getDeviceVolume = function() return 0.1 end
        radio.deviceData.getMicIsMuted = function() return true end
        Actions.BindButton(boundButton, registered[1], radio)
        assertEqual(boundButton.enable, false, "muted microphone disables actions")
        radio.deviceData.getMicIsMuted = function() return false end

        Actions.Register({
            id = "smoke.hidden",
            label = "Hidden",
            isAvailable = function() return false end,
            onClick = function() end,
        })
        assertEqual(#Actions.GetAvailable(radio), 2, "hidden action excluded")
        assertEqual(Actions.Unregister("smoke.second"), true, "unregister action")
        assertEqual(Actions.Unregister("smoke.second"), false, "unregister missing action")
        assertEqual(#Actions.List(), 2, "remaining actions")

        -- A host button supplied by another radio patch is reused, so the shared
        -- registry does not place a duplicate service control over the radio window.
        Actions.Unregister("smoke.first")
        Actions.Unregister("smoke.hidden")
        local hostedCalls = 0
        Actions.Register({
            id = "smoke.hosted",
            label = "Colony Management",
            shortLabel = "Colony",
            hostButton = "btnColonyManagement",
            hostRequired = true,
            onClick = function() hostedCalls = hostedCalls + 1 end,
        })
        assertEqual(Actions.HasHostRequest("btnColonyManagement"), true,
            "host request is discoverable by radio integrations")
        radio.width = 320
        radio.addChild = function(self, child) child.parent = self end
        radio.bringChildToFront = function() end
        radio.titleBarHeight = function() return 18 end
        radio.btnColonyManagement = fakeButton("Legacy Colony")
        Actions.Refresh(radio)
        assertEqual(radio.btnColonyManagement.title, "Colony", "host gets compact title")
        assertEqual(radio.btnColonyManagement.psychopatzRadioActionID,
            "smoke.hosted", "host bound to registered action")
        assertEqual(radio.psychopatzRadioActionsButton.visible, false,
            "duplicate shared button hidden")
        radio.btnColonyManagement.onclick(radio)
        assertEqual(hostedCalls, 1, "host invokes registered action")

        -- A host-required action must remain hidden until the owning integration
        -- creates its control; it must never fall back into the General header.
        radio.btnColonyManagement = nil
        Actions.Refresh(radio)
        assertEqual(radio.psychopatzRadioActionsButton.visible, false,
            "host-required action has no top-level fallback")

        Actions.Unregister("smoke.hosted")
        Actions.Register({
            id = "smoke.signal",
            label = "Separate Signal Action",
            placement = Actions.PLACEMENT_SIGNAL,
            onClick = function() hostedCalls = hostedCalls + 1 end,
        })
        local signalActions = Actions.GetAvailableForPlacement(
            radio,
            Actions.PLACEMENT_SIGNAL
        )
        assertEqual(#signalActions, 1, "signal placement returns its own actions")
        Actions.Refresh(radio)
        assertEqual(radio.psychopatzRadioActionsButton.visible, false,
            "placed action never creates a duplicate top-level control")
        local separateButton = fakeButton("")
        assertEqual(Actions.BindButton(
            separateButton,
            signalActions[1],
            radio,
            { title = "Hoomans Colony" }
        ), true, "modular signal button binds")
        assertEqual(separateButton.title, "Hoomans Colony",
            "modular signal button keeps its distinct label")
        separateButton.onclick(radio)
        assertEqual(hostedCalls, 2, "modular signal button invokes its action")

        -- The native Build 42 host owns Signal layout directly, so placed actions do
        -- not depend on DynamicTrading being installed or loaded.
        Actions.Register({
            id = "smoke.legacy_signal",
            label = "Legacy Placement",
            placement = Actions.LEGACY_PLACEMENT_SIGNAL,
            order = 200,
            onClick = function() hostedCalls = hostedCalls + 10 end,
        })
        local panel = {
            width = 320,
            height = 64,
            cacheHeight = 50,
            fontheight = 12,
            drawDistance = true,
            incomingSignal = false,
            deviceData = {
                getLastRecordedDistance = function() return -1 end,
            },
            sineWaveDisplay = {},
            children = {},
            addChild = function(self, child)
                child.parent = self
                self.children[#self.children + 1] = child
            end,
            removeChild = function(self, child) child.parent = nil end,
            setHeight = function(self, value) self.height = value end,
        }
        local signalElement = {
            subpanel = panel,
            calculateHeights = function(self)
                self.height = 18 + self.subpanel.height
            end,
        }
        radio.modules = { { element = signalElement } }
        radio.children = {}
        radio.addChild = function(self, child)
            child.parent = self
            self.children[#self.children + 1] = child
        end
        package.preload["PsychopatzCore/UI/Radio/PsychopatzRadioActions"] =
            function() return Actions end
        dofile(ROOT .. "UI/Radio/PsychopatzRadioSignalHost.lua")
        ISRadioWindow.createChildren(radio)
        ISRadioWindow.prerender(radio)
        local signalButton = radio.psychopatzSignalActionButtons["smoke.signal"]
        local legacySignalButton = radio.psychopatzSignalActionButtons[
            "smoke.legacy_signal"
        ]
        assertEqual(signalButton ~= nil, true,
            "native Signal host creates placed action without DynamicTrading")
        assertEqual(signalButton.parent, panel,
            "placed action is a child of the collapsible Signal panel")
        assertEqual(legacySignalButton.y > signalButton.y, true,
            "additional actions append in registry order")
        assertEqual(panel.height > 64, true,
            "Signal panel expands for its action stack")
        assertEqual(panel.drawDistance, false,
            "unmeasured native distance placeholder is suppressed")
        assertEqual(signalButton.y, panel.cacheHeight + 4,
            "first action does not reserve a placeholder distance row")

        panel.incomingSignal = true
        panel.deviceData.getLastRecordedDistance = function() return 125 end
        PsychopatzCore.RadioSignalHost.Refresh(radio)
        assertEqual(panel.drawDistance, true,
            "real received-signal distance remains visible")
        assertEqual(signalButton.y,
            panel.cacheHeight + panel.fontheight + 2 + 4,
            "actions flow below a real distance reading")
        signalButton.onclick(radio)
        legacySignalButton.onclick(radio)
        assertEqual(hostedCalls, 13,
            "native Signal buttons retain independent callbacks")

        print("psychopatz_radio_actions_smoke: ok")
    end)

    T.test("radio_broadcast_service", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = "Contents/mods/PsychopatzCore/" .. T.runtime() .. "/media/lua/"
        local COMMON = T.layerRoot("common_shared")
        package.path = COMMON .. "?.lua;" .. ROOT .. "shared/?.lua;" .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local callbackCount = 0
        local aired
        PsychopatzCore = {
            CustomRadio = {
                AirEvent = function(channelID, eventType, context)
                    aired = {
                        channelID = channelID,
                        eventType = eventType,
                        context = context,
                    }
                    return true, { lines = { { text = "broadcast" } } }
                end,
            },
        }

        dofile(ROOT .. "shared/PsychopatzCore/Radio/PsychopatzRadioBroadcasts.lua")
        local Broadcasts = PsychopatzCore.RadioBroadcasts
        equal(Broadcasts.RegisterProvider("test.provider", {
            channelID = "core.open_band",
            onAired = function(result)
                equal(result.channelID, "core.open_band",
                    "callback receives the resolved channel")
                callbackCount = callbackCount + 1
            end,
        }), true, "provider registers")

        local context = { eventType = "news" }
        local accepted, message, returnedContext = Broadcasts.Air("test.provider", {
            eventType = "news", context = context,
        })
        equal(accepted, true, "broadcast is accepted")
        equal(message.lines[1].text, "broadcast", "message is preserved")
        equal(returnedContext, context, "context is preserved")
        equal(aired.channelID, "core.open_band", "provider channel is used")
        equal(aired.eventType, "news", "event type is preserved")
        equal(callbackCount, 1, "post-air hook runs once")

        local rejected, reason = Broadcasts.Air("missing.provider", {})
        equal(rejected, false, "unknown provider is rejected")
        equal(reason, "broadcast_provider_unavailable",
            "unknown provider reports a stable reason")

        print("psychopatz_radio_broadcast_service_smoke: ok")
    end)

    T.test("radio_device_state", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        PsychopatzCore = {}
        dofile(ROOT .. "PsychopatzCore/Radio/PC_RadioDeviceState.lua")
        local State = PsychopatzCore.RadioDeviceState

        local volume = 0.1
        local mutedMicrophone = false
        local turnedOn = true
        local power = 1
        local data = {
            getIsPortable = function() return true end,
            getIsTwoWay = function() return true end,
            getIsTelevision = function() return false end,
            getIsTurnedOn = function() return turnedOn end,
            getPower = function() return power end,
            getDeviceVolume = function() return volume end,
            getMicIsMuted = function() return mutedMicrophone end,
        }
        local item = { getDeviceData = function() return data end }
        local player = {
            getPrimaryHandItem = function() return item end,
        }

        equal(State.FindPlayerDevice(player), item,
            "player device lookup accepts a present but inactive radio")
        equal(State.HasPlayerDevice(player), true,
            "player radio presence is separate from active radio state")

        equal(State.IsActive(data), true, "audible unmuted radio is active")
        equal(State.IsActive(item), true, "item device resolves to device data")

        volume = 0
        local active, reason = State.Validate(data)
        equal(active, false, "zero volume disables radio")
        equal(reason, "muted_volume", "zero volume reason")

        volume = 0.1
        mutedMicrophone = true
        active, reason = State.Validate(data)
        equal(active, false, "muted microphone disables radio")
        equal(reason, "muted_microphone", "muted microphone reason")

        mutedMicrophone = false
        turnedOn = false
        active, reason = State.Validate(data)
        equal(active, false, "turned off radio disables radio")
        equal(reason, "turned_off", "turned off reason")

        turnedOn = true
        power = 0
        active, reason = State.Validate(data)
        equal(active, false, "empty radio disables radio")
        equal(reason, "no_power", "empty radio reason")

        print("psychopatz_radio_device_state_smoke: ok")
    end)

    T.test("radio_frequencies", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = "Contents/mods/PsychopatzCore/" .. T.runtime() .. "/media/lua/"
        local COMMON = T.layerRoot("common_shared")
        package.path = COMMON .. "?.lua;" .. ROOT .. "shared/?.lua;" .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        dofile(ROOT .. "shared/PsychopatzCore/00_PsychopatzCore_Init.lua")

        local Frequencies = PsychopatzCore.RadioFrequencies
        local first = Frequencies.AllocateUnique(
            { "faction_a", "faction_b", "faction_c" },
            { namespace = "test", minimum = 90, maximum = 91, step = 0.1 }
        )
        equal(first.faction_a ~= first.faction_b, true,
            "different factions receive unique frequencies")
        equal(first.faction_b ~= first.faction_c, true,
            "allocator avoids collisions")

        local second = Frequencies.AllocateUnique(
            { "faction_a", "faction_b", "faction_c", "faction_d" },
            {
                namespace = "test",
                minimum = 90,
                maximum = 91,
                step = 0.1,
                existing = first,
            }
        )
        equal(second.faction_a, first.faction_a,
            "existing assignments remain stable as channels are added")
        equal(second.faction_b, first.faction_b,
            "stable assignment is independent of later registrations")

        Frequencies.RegisterProvider("test.provider", {
            listChannels = function()
                return {
                    { id = "a", frequency = first.faction_a, name = "Alpha" },
                    { id = "b", frequency = first.faction_b, name = "Bravo" },
                }
            end,
            pollEvents = function()
                return {
                    {
                        id = "event:a", frequency = first.faction_a,
                        channelName = "Alpha", text = "Test transmission",
                    },
                }
            end,
        })

        equal(#Frequencies.ListChannels({}), 2,
            "providers expose independently ordered channels")
        equal(Frequencies.PollEvents({})[1].text, "Test transmission",
            "broadcast events are additive provider payloads")

        print("psychopatz_radio_frequencies_smoke: ok")
    end)

    T.test("walkie_hotbar_guard", function()
        local root = "Contents/mods/PsychopatzCore/" .. T.runtime() .. "/media/lua/"
        local tickCallback

        package.preload["TimedActions/ISAttachItemHotbar"] = function()
            return true
        end

        Events = {
            OnTick = {
                Add = function(callback)
                    tickCallback = callback
                end,
                Remove = function(callback)
                    if tickCallback == callback then
                        tickCallback = nil
                    end
                end,
            },
        }

        local vanillaCalls = 0
        ISAttachItemHotbar = {
            animEvent = function()
                vanillaCalls = vanillaCalls + 1
            end,
        }
        local hotbarVanillaCalls = 0
        ISHotbar = {
            attachItem = function()
                hotbarVanillaCalls = hotbarVanillaCalls + 1
            end,
        }

        dofile(root
            .. "client/PsychopatzCore/Compatibility/"
            .. "PsychopatzWalkieHotbarGuard.lua")

        local handModelClears = 0
        local handRemovals = 0
        local completions = 0
        local action = {
            item = {
                getAttachmentType = function()
                    return "Walkie"
                end,
            },
            character = {
                isEquipped = function()
                    return true
                end,
                removeFromHands = function()
                    handRemovals = handRemovals + 1
                end,
            },
            maxTime = -1,
            setOverrideHandModels = function()
                handModelClears = handModelClears + 1
            end,
            forceComplete = function()
                completions = completions + 1
            end,
        }

        ISAttachItemHotbar.animEvent(action, "attachConnect", nil)
        ISAttachItemHotbar.animEvent(action, "attachConnect", nil)
        assert(vanillaCalls == 0, "walkie must bypass the broken vanilla anim event")
        assert(handModelClears == 2, "walkie hand model must be cleared")
        assert(handRemovals == 2, "equipped walkie must leave the hands")
        assert(completions == 0, "completion must not run inside the animation event")
        assert(type(tickCallback) == "function", "completion must be deferred")

        local hotbar = { chr = {} }
        local walkie = {
            attachedSlot = 2,
            attachedSlotType = "Walkie Belt Left",
            attachedToModel = "SmallBeltLeft",
            getAttachmentType = function()
                return "Walkie"
            end,
            setAttachedSlot = function(self, value)
                self.attachedSlot = value
            end,
            setAttachedSlotType = function(self, value)
                self.attachedSlotType = value
            end,
            setAttachedToModel = function(self, value)
                self.attachedToModel = value
            end,
        }
        ISHotbar.attachItem(hotbar, walkie, "SmallBeltLeft", 2,
            { type = "Walkie Belt Left" }, false)
        assert(hotbarVanillaCalls == 0,
            "stale walkie hotbar repair must not call vanilla attachItem")
        assert(walkie.attachedSlot == -1,
            "stale walkie slot metadata must be discarded")
        assert(walkie.attachedSlotType == nil,
            "stale walkie slot type metadata must be discarded")
        assert(walkie.attachedToModel == nil,
            "stale walkie model metadata must be discarded")

        tickCallback()
        assert(completions == 1, "duplicate events must schedule one completion")
        assert(hotbarVanillaCalls == 0,
            "deferred walkie completion must not restore stale hotbar metadata")
        assert(tickCallback == nil, "one-shot tick handler must remove itself")

        local ordinaryAction = {
            item = {
                getAttachmentType = function()
                    return "Hammer"
                end,
            },
        }
        ISAttachItemHotbar.animEvent(ordinaryAction, "attachConnect", nil)
        assert(vanillaCalls == 1, "non-walkie actions must remain vanilla")

        print("psychopatz_walkie_hotbar_guard_smoke: ok")
    end)

    T.test("radio_manifest", function()
        local CLIENT = "Contents/mods/PsychopatzCore/" .. T.runtime() .. "/media/lua/client/"
        local COMMON = "Contents/mods/PsychopatzCore/common/media/lua/shared/"
        package.path = CLIENT .. "?.lua;" .. COMMON .. "?.lua;" .. package.path

        getModFileReader = function(_, filename, _)
            local handle = assert(io.open("Contents/mods/PsychopatzCore/common/"
                .. filename, "r"))
            return {
                readLine = function() return handle:read("*l") end,
                close = function() handle:close() end,
            }
        end

        local Manifest = dofile(CLIENT
            .. "PsychopatzCore/UI/Radio/OS/PsychopatzRadioRuntimeManifest.lua")
        assert(Manifest.loaded and not Manifest.error, "runtime manifest failed to load")
        assert(#Manifest.devices == 10, "expected all ten canonical radio devices")

        local seen = {}
        for _, device in ipairs(Manifest.devices) do
            assert(not seen[device.fullType], "duplicate fullType: " .. device.fullType)
            seen[device.fullType] = true
            assert(device.chassis.pristine and device.chassis.worn,
                "missing chassis variants: " .. device.id)
            local isHam = string.sub(device.id, 1, 4) == "ham_"
            local expectedControls = isHam and 7 or 8
            assert(#device.interactiveComponents == expectedControls,
                "unexpected active control count: " .. device.id)
        end

        local w5 = assert(Manifest.GetDevice("Base.WalkieTalkie5"))
        assert(w5.id == "walkie_5")
        assert(w5.components[1].states ~= nil)
        print("psychopatz_radio_runtime_manifest_smoke: ok")
    end)

    T.test("radio_os_action", function()
        local CLIENT = "Contents/mods/PsychopatzCore/" .. T.runtime() .. "/media/lua/client/"
        local COMMON_CLIENT = "Contents/mods/PsychopatzCore/common/media/lua/client/"
        local COMMON = "Contents/mods/PsychopatzCore/common/media/lua/shared/"
        package.path = CLIENT .. "?.lua;" .. COMMON_CLIENT .. "?.lua;"
            .. COMMON .. "?.lua;" .. package.path

        getModFileReader = function(_, filename, _)
            local handle = assert(io.open("Contents/mods/PsychopatzCore/common/"
                .. filename, "r"))
            return {
                readLine = function() return handle:read("*l") end,
                close = function() handle:close() end,
            }
        end

        package.preload["ISUI/ISButton"] = function() return true end
        package.preload["ISUI/ISContextMenu"] = function() return true end
        package.preload["RadioCom/ISRadioWindow"] = function() return true end

        PsychopatzCore = {}
        dofile(COMMON .. "PsychopatzCore/Radio/PC_RadioDeviceState.lua")
        local player = { getPlayerNum = function() return 0 end }
        getSpecificPlayer = function() return player end

        local device = {
            fullType = "Base.WalkieTalkie5",
            getFullType = function(self) return self.fullType end,
            getIsPortable = function() return true end,
            getIsTwoWay = function() return true end,
            getIsTelevision = function() return false end,
            getIsTurnedOn = function() return true end,
            getPower = function() return 1 end,
            getDeviceVolume = function() return 1 end,
            getMicIsMuted = function() return false end,
        }

        local OS = dofile(CLIENT
            .. "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOS.lua")
        local Actions = PsychopatzCore.RadioActions
        local radio = { playerNum = 0, deviceData = device }
        local available = Actions.GetAvailableForPlacement(
            radio, Actions.PLACEMENT_SIGNAL)
        local action
        for _, candidate in ipairs(available) do
            if candidate.id == "psychopatzcore:radio_os" then
                action = candidate
                break
            end
        end
        assert(action, "Core Radio OS action is registered")

        local opened = false
        local originalOpen = OS.Open
        OS.Open = function(playerNum, selectedDevice, options)
            assert(playerNum == 0 and selectedDevice == device)
            assert(options.owner == "PsychopatzCore")
            opened = true
            return {}
        end
        assert(action.onClick(player, radio, action) == true)
        assert(opened)
        OS.Open = originalOpen

        -- Stationary Ham radios are valid two-way Radio OS devices even though the
        -- vanilla item definition deliberately reports IsPortable=false.
        local hamDevice = {
            fullType = "Base.HamRadio1",
            getFullType = function(self) return self.fullType end,
            getIsPortable = function() return false end,
            getIsTwoWay = function() return true end,
            getIsTelevision = function() return false end,
            getIsTurnedOn = function() return true end,
            getPower = function() return 1 end,
            getDeviceVolume = function() return 1 end,
            getMicIsMuted = function() return false end,
        }
        local hamRadio = { playerNum = 0, deviceData = hamDevice }
        local hamAvailable = Actions.GetAvailableForPlacement(
            hamRadio, Actions.PLACEMENT_SIGNAL)
        local hamAction
        for _, candidate in ipairs(hamAvailable) do
            if candidate.id == "psychopatzcore:radio_os" then
                hamAction = candidate
                break
            end
        end
        assert(hamAction, "stationary Ham radio exposes the Core Radio OS action")

        -- A placed IsoWaveSignal has no InventoryItem:getFullType(); its sprite's
        -- CustomItem is the engine-owned source identity used by the Java constructor.
        local properties = {
            get = function(_, key)
                return key == "CustomItem" and "Base.HamRadio1" or nil
            end,
        }
        local sprite = { getProperties = function() return properties end }
        local placedRadio = {
            getDeviceData = function() return hamDevice end,
            getSprite = function() return sprite end,
        }
        local placedContext = OS.GetDeviceContext(0, placedRadio)
        assert(placedContext and placedContext.fullType == "Base.HamRadio1",
            "placed Ham radio resolves its CustomItem identity")

        print("psychopatz_radio_os_action_smoke: ok")
    end)

    T.test("radio_os_diagnostics", function()
        local ROOT = "Contents/mods/PsychopatzCore/"
        local CLIENT = ROOT .. T.runtime() .. "/media/lua/client/"
        local COMMON = ROOT .. "common/media/lua/shared/"

        package.path = CLIENT .. "?.lua;" .. COMMON .. "?.lua;" .. package.path

        PsychopatzCore = nil
        local Backend = require "PsychopatzCore/Storage/PsychopatzStorageBackend"
        local MemoryBackend = require "PsychopatzCore/Storage/PsychopatzStorageMemoryBackend"
        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"
        local mem = MemoryBackend.new()
        Backend.setOverride(mem)
        local clock = 1000
        getTimeInMillis = function()
            clock = clock + 16
            return clock
        end
        getCore = function()
            return {
                getScreenWidth = function() return 1280 end,
                getScreenHeight = function() return 900 end,
            }
        end

        local Diagnostics = dofile(CLIENT
            .. "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSDiagnostics.lua")
        local Settings = PsychopatzCore.DebugSettings

        assert(Settings.GetDefinition(Diagnostics.PRESENTATION_SETTING),
            "presentation diagnostic setting was not registered")
        assert(Settings.GetDefinition(Diagnostics.PERFORMANCE_SETTING),
            "performance diagnostic setting was not registered")
        assert(Settings.GetDefinition(Diagnostics.LAYOUT_INSPECTOR_SETTING),
            "layout inspector setting was not registered")
        assert(Settings.GetDefinition(Diagnostics.COMPOSITOR_SETTING),
            "compositor overlay setting was not registered")
        assert(Settings.IsRuntimeMutable(Diagnostics.PRESENTATION_SETTING),
            "presentation diagnostic setting is not live-mutable")
        assert(Settings.IsRuntimeMutable(Diagnostics.LAYOUT_INSPECTOR_SETTING),
            "layout inspector setting is not live-mutable")
        assert(not Diagnostics.IsPresentationEnabled(),
            "presentation diagnostics must start disabled")
        assert(not Diagnostics.IsPerformanceEnabled(),
            "performance diagnostics must start disabled")
        assert(not Diagnostics.IsLayoutInspectorEnabled(),
            "layout inspector must start disabled")

        local window = {
            x = 400, y = 500, width = 300, height = 600,
            visible = true,
            playerNum = 0,
            owner = "auto",
            openSource = "equip",
            presentationMode = "immersive",
            presentationState = "docked",
            context = { fullType = "Base.WalkieTalkie5" },
            dockX = 0.5,
            dockBottomOffset = 12,
            presentationVisibleFraction = 0.75,
            _textures = { shell = true },
            _presentationVisibleHeight = 450,
            visibleBodyBottom = function() return 450 end,
            dockPosition = function() return 490, 500 end,
            hiddenPositionY = function() return 850 end,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getWidth = function(self) return self.width end,
            getHeight = function(self) return self.height end,
            getIsVisible = function(self) return self.visible end,
            setMaxDrawHeight = function() end,
        }

        local compositorState = false
        PsychopatzCore.RadioOS.SetCompositorDebug = function(enabled)
            compositorState = enabled == true
        end
        Settings.GetDefinition(Diagnostics.COMPOSITOR_SETTING).apply(false)
        assert(not compositorState, "compositor setting did not disable overlay")

        assert(Settings.Set(Diagnostics.PRESENTATION_SETTING, true, true),
            "presentation setting did not persist")
        local savedJson = mem.files["local/core/" .. Settings.CONFIG_FILE]
        assert(type(savedJson) == "string" and savedJson ~= "",
            "presentation setting was not written to ModStorage debug_settings.json")
        local parsed = Json.Decode(savedJson)
        assert(type(parsed) == "table" and type(parsed.settings) == "table"
            and parsed.settings[Diagnostics.PRESENTATION_SETTING] == true,
            "presentation setting was not persisted in ModStorage JSON settings")
        assert(Settings.ApplyConfigured(), "presentation setting did not apply")
        assert(Diagnostics.IsPresentationEnabled(),
            "applied presentation setting did not enable diagnostics")
        assert(Diagnostics.RecordWindow("window.open", window, {
            requestedAnimate = true,
        }), "presentation event was not recorded")
        assert(#Diagnostics.events == 1, "presentation event ring did not append")
        assert(Diagnostics.events[1].data.fullType == "Base.WalkieTalkie5",
            "window snapshot omitted device identity")
        local presentationSnapshot = Diagnostics.GetSnapshot(window)
        assert(presentationSnapshot.artSurfaceClipped == false,
            "diagnostics must prove the authored radio surface is not cropped")
        assert(presentationSnapshot.viewportVisibleHeight == 450,
            "diagnostics must report viewport visibility separately from art bounds")

        Diagnostics.SetPerformanceEnabled(true)
        for _ = 1, 20 do
            local token = Diagnostics.BeginFrame(window, "prerender")
            Diagnostics.EndFrame(window, token)
        end
        local performance = Diagnostics.GetPerformanceSnapshot(window)
        assert(performance.prerender_calls == 20,
            "performance call counter did not advance")
        assert(performance.prerender_samples > 0,
            "performance sampler did not capture a bounded sample")

        local before = #Diagnostics.events
        Diagnostics.SetPresentationEnabled(false)
        assert(not Diagnostics.RecordPresentation("should_not_record", window),
            "disabled presentation diagnostics allocated an event")
        assert(#Diagnostics.events == before,
            "disabled presentation diagnostics changed the event ring")

        print("psychopatz_radio_os_diagnostics_smoke: ok")
    end)

    T.test("radio_os_lifecycle", function()
        local CLIENT = "Contents/mods/PsychopatzCore/" .. T.runtime() .. "/media/lua/client/"
        local COMMON = "Contents/mods/PsychopatzCore/common/media/lua/shared/"
        package.path = CLIENT .. "?.lua;" .. COMMON .. "?.lua;" .. package.path

        PsychopatzCore = {}
        dofile(COMMON .. "PsychopatzCore/Radio/PC_RadioDeviceState.lua")

        local radio = {
            fullType = "Base.WalkieTalkie5",
            getFullType = function(self) return self.fullType end,
            getIsPortable = function() return true end,
            getIsTwoWay = function() return true end,
        }
        local attached = {
            getItem = function() return radio end,
            size = function() return 1 end,
            get = function() return attached end,
        }
        local player = {
            getPlayerNum = function() return 0 end,
            getPrimaryHandItem = function(self) return self.primary end,
            getSecondaryHandItem = function(self) return self.secondary end,
            getAttachedItems = function() return attached end,
            primary = radio,
        }
        getSpecificPlayer = function() return player end
        local ticks = 0
        getTimeInMillis = function() ticks = ticks + 250; return ticks end

        local window = {
            owner = "auto",
            putAway = function(self, reason) self.putAwayReason = reason end,
        }
        local opened
        local OS = {
            GetOpenWindow = function() return window end,
            GetDeviceContext = function(_, device)
                return { canOpen = device == radio }
            end,
            Open = function(_, device, options)
                opened = { device = device, options = options }
                return window
            end,
        }
        PsychopatzCore.RadioOS = OS

        local Lifecycle = dofile(CLIENT
            .. "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSLifecycle.lua")
        local openedWindow = assert(Lifecycle.HandleEquip(player, radio, "equip"))
        assert(opened and opened.device == radio,
            "handheld radio opens the immersive OS")
        assert(opened.options.owner == "auto" and opened.options.animate == true,
            "auto lifecycle owns and animates the opening")

        player.primary = nil
        Lifecycle.OnTick()
        assert(window.putAwayReason == "unequipped",
            "removing a handheld radio puts the automatic window away")

        player.getAttachedItems = function() return attached end
        assert(PsychopatzCore.RadioDeviceState.FindHandheldDevice(player) == nil,
            "attached radios do not trigger immersive auto-popup")

        print("psychopatz_radio_os_lifecycle_smoke: ok")
    end)

    T.test("radio_os_registry", function()
        local CLIENT = "Contents/mods/PsychopatzCore/" .. T.runtime() .. "/media/lua/client/"
        local COMMON = "Contents/mods/PsychopatzCore/common/media/lua/shared/"
        package.path = CLIENT .. "?.lua;" .. COMMON .. "?.lua;" .. package.path

        local function manifestReader(_, filename, _)
            local handle = assert(io.open("Contents/mods/PsychopatzCore/common/"
                .. filename, "r"))
            return {
                readLine = function() return handle:read("*l") end,
                close = function() handle:close() end,
            }
        end
        getModFileReader = manifestReader

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual), 2)
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy", 2) end
        end

        PsychopatzCore = {}
        dofile(COMMON .. "PsychopatzCore/Radio/PC_RadioDeviceState.lua")
        local Manifest = dofile(CLIENT
            .. "PsychopatzCore/UI/Radio/OS/PsychopatzRadioRuntimeManifest.lua")
        local OS = dofile(CLIENT
            .. "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSRegistry.lua")

        truthy(Manifest.loaded and not Manifest.error, "runtime manifest loaded")
        equal(Manifest.GetDevice("Base.WalkieTalkie5").id,
            "walkie_5", "manifest device")
        equal(Manifest.GetDevice("Base.HamRadio1").id,
            "ham_1", "all canonical devices loaded")

        local device = {
            fullType = "Base.WalkieTalkie5",
            getFullType = function(self) return self.fullType end,
            getIsPortable = function() return true end,
            getIsTwoWay = function() return true end,
            getIsTelevision = function() return false end,
            getIsTurnedOn = function() return true end,
            getPower = function() return 1 end,
            getDeviceVolume = function() return 1 end,
            getMicIsMuted = function() return false end,
        }
        local player = { getPlayerNum = function() return 0 end }
        getSpecificPlayer = function() return player end

        local context = assert(OS.GetDeviceContext(0, device))
        equal(context.active, true, "active device")
        equal(context.fullType, "Base.WalkieTalkie5", "device full type")
        equal(context.skin.id, "walkie_5", "device skin")

        local appID = "dummy:app"
        local callbackAppID = "dummy:callback"
        local providerID = "dummy:contacts"
        OS.UnregisterApp(appID)
        OS.UnregisterApp(callbackAppID)
        OS.UnregisterContactProvider(providerID)
        truthy(OS.RegisterApp({
            id = appID,
            ownerModID = "DummyPlugin",
            label = "Dummy",
            page = "custom",
            order = 1,
        }), "app registration")
        truthy(OS.RegisterApp({
            id = callbackAppID,
            ownerModID = "DummyPlugin",
            label = "Callback",
            open = function() return "custom" end,
        }), "callback app registration")
        truthy(OS.RegisterContactProvider({
            id = providerID,
            ownerModID = "DummyPlugin",
            list = function(_, page)
                equal(page.limit, 12, "bounded provider page")
                return {
                    contacts = {
                        { id = "b", title = "Bravo", status = "known",
                            actions = { "dummy:ping" } },
                        { id = "a", title = "Alpha", status = "ready",
                            actions = { { id = "dummy:ping", label = "Ping" } } },
                        { id = "a", title = "Duplicate" },
                    },
                    total = 3,
                    revision = 4,
                }
            end,
            invoke = function(_, contactID, actionID)
                equal(contactID, "a", "contact dispatch ID")
                equal(actionID, "dummy:ping", "contact dispatch action")
                return { ok = true, requestID = "bounded" }
            end,
        }), "provider registration")

        local listed, page = OS.ListContacts(providerID, context, { limit = 999 })
        truthy(listed, "provider listing")
        equal(#page.contacts, 2, "deduplicated contacts")
        equal(page.contacts[1].title, "Alpha", "deterministic contact sort")
        local invoked = OS.InvokeContact(providerID, context, "a", "dummy:ping",
            page.contacts[1])
        truthy(invoked, "provider action")
        local before = OS.GetRegistryRevision()
        truthy(OS.EmitContactRefresh(providerID), "refresh event")
        truthy(OS.GetRegistryRevision() > before, "refresh revision")
        truthy(OS.UnregisterContactProvider(providerID), "provider unload")
        truthy(OS.UnregisterApp(appID), "app unload")
        truthy(OS.UnregisterApp(callbackAppID), "callback app unload")

        print("psychopatz_radio_os_registry_smoke: ok")
    end)

    T.test("radio_os_vanilla_bridge", function()
        local CLIENT = "Contents/mods/PsychopatzCore/" .. T.runtime() .. "/media/lua/client/"
        local COMMON = "Contents/mods/PsychopatzCore/common/media/lua/shared/"
        package.path = CLIENT .. "?.lua;" .. COMMON .. "?.lua;" .. package.path

        package.preload["RadioCom/ISRadioWindow"] = function() return true end

        local function event()
            local value = { callbacks = {} }
            function value.Add(callback)
                value.callbacks[#value.callbacks + 1] = callback
            end
            function value.Remove(callback)
                for index = #value.callbacks, 1, -1 do
                    if value.callbacks[index] == callback then
                        table.remove(value.callbacks, index)
                    end
                end
            end
            return value
        end

        local primary = event()
        local secondary = event()
        Events = { OnEquipPrimary = primary, OnEquipSecondary = secondary }

        local vanillaEquipCalls = 0
        local nativeActivateCalls = 0
        local nativeCloseCalls = 0
        local opened
        local nativeWindow = { visible = true }
        local player = { getPlayerNum = function() return 0 end }
        local data = {
            getIsPortable = function() return true end,
        }
        local device = {
            getDeviceData = function() return data end,
        }
        local unsupported = {
            getDeviceData = function()
                return { getIsPortable = function() return false end }
            end,
        }

        ISRadioWindow = {
            onEquip = function()
                vanillaEquipCalls = vanillaEquipCalls + 1
            end,
            activate = function()
                nativeActivateCalls = nativeActivateCalls + 1
            end,
            closeIfActive = function() nativeCloseCalls = nativeCloseCalls + 1 end,
        }

        local lifecycle = {
            HandleEquip = function(selectedPlayer, selectedDevice, source)
                opened = {
                    player = selectedPlayer,
                    device = selectedDevice,
                    source = source,
                }
                return nativeWindow
            end,
        }

        local hamDevice = {
            fullType = "Base.HamRadio1",
            getDeviceData = function()
                return {
                    getIsPortable = function() return false end,
                    getIsTwoWay = function() return true end,
                }
            end,
        }

        PsychopatzCore = {
            RadioOS = {
                Lifecycle = lifecycle,
                GetDeviceContext = function(_, selectedDevice)
                    if selectedDevice == device or selectedDevice == hamDevice then
                        return { canOpen = true }
                    end
                    return nil
                end,
                Open = function(playerNum, selectedDevice, options)
                    opened = {
                        playerNum = playerNum,
                        device = selectedDevice,
                        source = options and options.source or "open",
                        owner = options and options.owner or "manual",
                    }
                    return nativeWindow
                end,
                GetOpenWindow = function() return nativeWindow end,
            },
            RadioDeviceState = {},
        }
        function nativeWindow:close(reason)
            self.closeReason = reason
            self.visible = false
        end

        local bridge = dofile(CLIENT
            .. "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSVanillaBridge.lua")
        assert(bridge._installed, "vanilla bridge installs")
        assert(#primary.callbacks == 1 and #secondary.callbacks == 1,
            "vanilla equip callbacks are replaced exactly once")

        primary.callbacks[1](player, device)
        assert(opened and opened.device == device and opened.source == "equip",
            "supported equip routes to Radio OS")
        assert(vanillaEquipCalls == 0, "supported equip bypasses vanilla auto-open")
        assert(nativeCloseCalls == 1, "native window is closed before Radio OS opens")

        -- Stationary HAM radio activation intercepts vanilla ISRadioWindow and opens Radio OS
        ISRadioWindow.activate(player, hamDevice)
        assert(nativeActivateCalls == 0, "supported HAM activation intercepts vanilla GUI")
        assert(opened and opened.device == hamDevice and opened.source == "activate",
            "supported HAM routes to Radio OS")

        -- Unsupported device activation still delegates to vanilla ISRadioWindow
        ISRadioWindow.activate(player, unsupported)
        assert(nativeActivateCalls == 1, "unsupported device activation delegates to vanilla")
        assert(nativeWindow.closeReason == "vanilla_device_options",
            "native Device Options arbitrates the custom surface")

        -- Explicit Vanilla Device Options fallback bypasses interception cleanly
        nativeWindow.closeReason = nil
        bridge.OpenVanillaDeviceOptions(player, hamDevice)
        assert(nativeActivateCalls == 2, "explicit vanilla fallback delegates cleanly")
        assert(nativeWindow.closeReason == "vanilla_device_options",
            "explicit vanilla fallback closes Radio OS first")

        primary.callbacks[1](player, unsupported)
        assert(vanillaEquipCalls == 1, "unsupported radios retain vanilla behavior")

        print("psychopatz_radio_os_vanilla_bridge_smoke: ok")
    end)

    T.test("radio_os_window", function()
        local CLIENT = "Contents/mods/PsychopatzCore/" .. T.runtime() .. "/media/lua/client/"
        local COMMON_CLIENT = "Contents/mods/PsychopatzCore/common/media/lua/client/"
        local COMMON = "Contents/mods/PsychopatzCore/common/media/lua/shared/"
        package.path = CLIENT .. "?.lua;" .. COMMON_CLIENT .. "?.lua;"
            .. COMMON .. "?.lua;" .. package.path

        getModFileReader = function(_, filename, _)
            local handle = assert(io.open("Contents/mods/PsychopatzCore/common/"
                .. filename, "r"))
            return {
                readLine = function() return handle:read("*l") end,
                close = function() handle:close() end,
            }
        end

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual), 2)
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy", 2) end
        end

        local function near(actual, expected, tolerance, label)
            if math.abs(actual - expected) > (tolerance or 0.01) then
                error((label or "near") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual), 2)
            end
        end

        local Base = {}
        Base.__index = Base
        function Base:derive(name)
            local class = setmetatable({ __name = name }, { __index = self })
            class.__index = class
            return class
        end
        function Base:new(x, y, width, height)
            return setmetatable({ x = x, y = y, width = width, height = height,
                visible = true, children = {}, events = {} }, self)
        end
        function Base:initialise() end
        function Base:createChildren() end
        function Base:instantiate() self:createChildren() end
        function Base:addChild(child)
            self.children[#self.children + 1] = child
            child.parent = self
        end
        function Base:setVisible(value) self.visible = value end
        function Base:getIsVisible() return self.visible end
        function Base:addToUIManager() self.added = true end
        function Base:removeFromUIManager() self.added = false end
        function Base:bringToTop() self.broughtToTop = true end
        function Base:setX(value) self.x = value end
        function Base:setY(value) self.y = value end
        function Base:setWidth(value) self.width = value end
        function Base:setHeight(value) self.height = value end
        function Base:setMaxDrawHeight(value) self.maxDrawHeight = value end
        function Base:clearMaxDrawHeight() self.maxDrawHeight = nil end
        function Base:getX() return self.x end
        function Base:getY() return self.y end
        function Base:getWidth() return self.width end
        function Base:getHeight() return self.height end
        function Base:setCapture(value) self.captured = value end
        function Base:drawSubTexture(texture, sx, sy, sw, sh, ...)
            self.draws = (self.draws or 0) + 1
            self.events[#self.events + 1] = {
                kind = "sprite", path = texture and texture.path,
                x = sx, y = sy, w = sw, h = sh,
            }
        end
        function Base:drawTextureScaled(texture, x, y, w, h, ...)
            self.draws = (self.draws or 0) + 1
            self.events[#self.events + 1] = {
                kind = "texture", path = texture and texture.path,
                x = x, y = y, w = w, h = h,
            }
        end
        function Base:drawText(...)
            self.textDraws = (self.textDraws or 0) + 1
            self.events[#self.events + 1] = { kind = "text" }
        end
        function Base:drawRect(...)
            self.events[#self.events + 1] = { kind = "matte" }
        end
        function Base:drawRectBorder(...)
            self.events[#self.events + 1] = { kind = "border" }
        end
        function Base:setStencilRect(...)
            self.stenciled = true
            self.events[#self.events + 1] = { kind = "stencil_on" }
        end
        function Base:clearStencilRect()
            self.stenciled = false
            self.events[#self.events + 1] = { kind = "stencil_off" }
        end
        function Base:prerender() end
        function Base:render() end

        package.preload["ISUI/ISPanel"] = function()
            _G.ISPanel = Base
            return Base
        end
        package.preload["ISUI/ISUI3DModel"] = function()
            error("portrait engine intentionally unavailable in this UI mock")
        end
        package.preload["ISUI/ISButton"] = function() return true end
        package.preload["ISUI/ISContextMenu"] = function() return true end
        package.preload["RadioCom/ISRadioWindow"] = function() return true end

        UIFont = { Tiny = 1, Small = 2 }
        local viewportWidth, viewportHeight = 1280, 900
        getTextManager = function()
            return {
                MeasureStringX = function(_, _, value) return #tostring(value) * 6 end,
                MeasureStringY = function() return 10 end,
            }
        end
        getCore = function()
            return {
                getScreenWidth = function() return viewportWidth end,
                getScreenHeight = function() return viewportHeight end,
            }
        end
        getTexture = function(path) return { path = path } end

        PsychopatzCore = {}
        dofile(COMMON .. "PsychopatzCore/Radio/PC_RadioDeviceState.lua")
        local player = {}
        getSpecificPlayer = function() return player end
        local device = {
            fullType = "Base.WalkieTalkie5",
            getFullType = function(self) return self.fullType end,
            getIsPortable = function() return true end,
            getIsTwoWay = function() return true end,
            getIsTelevision = function() return false end,
            powered = true,
            getIsTurnedOn = function(self) return self.powered end,
            setIsTurnedOn = function(self, value) self.powered = value end,
            getPower = function() return 1 end,
            getDeviceVolume = function() return 1 end,
            getMicIsMuted = function() return false end,
        }

        local OS = dofile(CLIENT
            .. "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOS.lua")

        -- The real layout inspector uses the vanilla ISTextEntryBox.  Keep this
        -- smoke test headless while still exercising the debug-only absolute pixel
        -- path when it is enabled below.
        local TestTextEntry = {}
        TestTextEntry.__index = TestTextEntry
        function TestTextEntry:new(text, x, y, width, height)
            return setmetatable({ text = tostring(text or ""), x = x, y = y,
                width = width, height = height, visible = true }, self)
        end
        function TestTextEntry:initialise() end
        function TestTextEntry:instantiate() end
        function TestTextEntry:setMaxTextLength(value) self.maxTextLength = value end
        function TestTextEntry:setVisible(value) self.visible = value end
        function TestTextEntry:getText() return self.text end
        function TestTextEntry:setText(value) self.text = tostring(value or "") end
        function TestTextEntry:isFocused() return false end
        package.preload["ISUI/ISTextEntryBox"] = function()
            _G.ISTextEntryBox = TestTextEntry
            return TestTextEntry
        end

        local customMoves = 0
        local customSelected = false
        local customScreenSelected = false
        truthy(OS.RegisterApp({
            id = "mock:custom",
            ownerModID = "MockPlugin",
            label = "Custom",
            order = 30,
            open = function() return "custom" end,
            onMove = function(_, _, delta) customMoves = customMoves + delta end,
            onSelect = function() customSelected = true; return true end,
            hitTest = function() return { row = 1 } end,
            onScreenClick = function(_, _, value)
                customScreenSelected = value and value.row == 1
                return customScreenSelected
            end,
        }), "custom app registration")
        local requested = 0
        local requestedAction
        truthy(OS.RegisterContactProvider({
            id = "mock:contacts",
            ownerModID = "MockPlugin",
            list = function()
                return { contacts = {
                    { id = "npc-1", title = "Riley", status = "known",
                        actions = { "mock:call", "mock:talk" } },
                } }
            end,
            invoke = function(_, _, actionID)
                requested = requested + 1
                requestedAction = actionID
                return true
            end,
        }), "window provider")
        local pagedCalls = {}
        truthy(OS.RegisterContactProvider({
            id = "mock:paged",
            ownerModID = "MockPlugin",
            list = function(_, page)
                pagedCalls[#pagedCalls + 1] = page.offset
                if page.offset == 0 then
                    return {
                        contacts = {
                            { id = "paged-1", title = "Yankee", status = "known",
                                actions = {} },
                        },
                        nextOffset = 1,
                    }
                end
                return {
                    contacts = {
                        { id = "paged-2", title = "Zulu", status = "unknown",
                            actions = {} },
                    },
                }
            end,
        }), "paged window provider")

        local window = assert(OS.Open(0, device, { scale = 0.3 }))
        truthy(window.keepOnScreen == false,
            "Radio OS root window must allow vanilla-style off-screen coordinates")
        local originalX, originalY = window:getX(), window:getY()
        window:setX(-64)
        window:setY(viewportHeight + 32)
        equal(window:getX(), -64, "root window x can move outside viewport")
        equal(window:getY(), viewportHeight + 32,
            "root window y can move below viewport")
        window:setX(originalX)
        window:setY(originalY)
        equal(window.page, "home", "initial page")
        truthy(window._presentationVisibleHeight
            and window._presentationVisibleHeight < window:getHeight(),
            "immersive presentation records viewport visibility without cropping art")
        equal(window.maxDrawHeight, nil,
            "immersive clip does not gate engine pointer release")
        truthy(window._radioOSEngineClipDisabled,
            "engine max-draw input gate is disabled")
        window:prerender()
        window:render()
        truthy((window.draws or 0) >= 5, "atlas rendering")
        truthy((window.textDraws or 0) >= 1, "screen text rendering")
        truthy(window.skin.chassis.pristine.image
            == "media/ui/Radio/WalkieTalkie/Base.WalkieTalkie5/Chassis/Pristine.png",
            "runtime chassis manifest is rendered")
        truthy(#window.skin.interactiveComponents == 8,
            "runtime interactive control manifest is loaded")
        local iconPath, iconRect = window:spriteDefinition("icon_contacts")
        truthy(iconPath == "media/ui/Radio/OS/Icons.png" and iconRect
            and iconRect.w == 64 and iconRect.h == 64,
            "Core UI icon atlas is loaded from the runtime manifest")
        local wrapped = window:wrapText(
            "A deliberately long radio status message that must stay inside the LCD",
            54, 2)
        truthy(#wrapped <= 2, "screen text wrapping is bounded")
        for _, line in ipairs(wrapped) do
            truthy(window:textWidth(line) <= 54,
                "wrapped screen text fits its LCD width")
        end
        local powerSwitch = {
            id = "power",
            kind = "switch",
            states = { off = {}, on = {}, pressed = {} },
        }
        window.context.powered = false
        equal(window:componentState(powerSwitch), "off",
            "power switch renders its off state")
        window.context.powered = true
        equal(window:componentState(powerSwitch), "on",
            "power switch preserves its on state")
        local powerRect = window:controlRect("power")
        window:onMouseDown(powerRect.x + 1, powerRect.y + 1)
        equal(device.powered, true, "power waits for pointer release")
        equal(window._pressedControl, "power", "power pressed state is captured")
        window:onMouseUp()
        equal(device.powered, false, "power toggles on pointer release")
        window:onMouseDown(powerRect.x + 1, powerRect.y + 1)
        window:onMouseUp()
        equal(device.powered, true, "power toggles back on")
        local function firstEvent(kind, start)
            for index = start or 1, #window.events do
                if window.events[index].kind == kind then return index end
            end
            return nil
        end
        truthy(firstEvent("texture") ~= nil, "authored modular layers are rendered")
        local staticShellEvent
        local glassEvent
        local firstTextEvent = firstEvent("text")
        for index = 1, #window.events do
            local event = window.events[index]
            if event.kind == "texture" and event.path
                and string.find(event.path, "/Shell/Pristine.png", 1, true)
            then
                staticShellEvent = index
                break
            end
            if event.kind == "texture" and event.path
                and string.find(event.path, "/LCD/Glass.png", 1, true)
            then
                glassEvent = index
            end
        end
        truthy((staticShellEvent or glassEvent) and firstTextEvent
            and (staticShellEvent or glassEvent) < firstTextEvent,
            "static shell/glass is composited below dynamic screen text")
        local stencilOn = firstEvent("stencil_on")
        local stencilOff = firstEvent("stencil_off")
        truthy(stencilOn and stencilOff and stencilOn < stencilOff,
            "screen stencil is reset")
        truthy(window:lcdBackdropRect().w >= window:screenRect().w,
            "LCD aperture contains content viewport")
        truthy(window:lcdBackdropRect().h >= window:screenRect().h,
            "LCD aperture height contains content viewport")
        local shellEvent
        for index = 1, stencilOff do
            local event = window.events[index]
                if (event.kind == "texture" or event.kind == "sprite")
                    and event.path
                    and (string.find(event.path, "Base.WalkieTalkie5/Chassis/Pristine.png", 1, true)
                        or string.find(event.path, "Base.WalkieTalkie5/Shell/Pristine.png", 1, true))
            then
                shellEvent = index
                break
            end
        end
        truthy(shellEvent and stencilOn and stencilOff
            and shellEvent < stencilOn and stencilOn < stencilOff,
            "full shell is composited before the LCD-only content stencil")
        local integerScreen = window:screenRect()
        truthy(integerScreen.x == math.floor(integerScreen.x)
            and integerScreen.y == math.floor(integerScreen.y)
            and integerScreen.w == math.floor(integerScreen.w)
            and integerScreen.h == math.floor(integerScreen.h),
            "screen transform is pixel snapped")

        local Geometry = require
            "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSGeometry"
        local minimum720, maximum720 = Geometry.GetScaleLimits(1280, 720, 1024, 1535)
        local minimum1080, maximum1080 = Geometry.GetScaleLimits(1920, 1080, 1024, 1535)
        local minimum1440, maximum1440 = Geometry.GetScaleLimits(2560, 1440, 1024, 1535)
        local minimum4K, maximum4K = Geometry.GetScaleLimits(3840, 2160, 1024, 1535)
        truthy(minimum720 <= maximum720 and maximum720 < maximum1080
            and maximum1080 < maximum1440 and maximum1440 < maximum4K,
            "scale limits follow available viewport")

        local settingsIndex
        for index, app in ipairs(OS.ListApps(window.context)) do
            if app.id == "psychopatzcore:settings" then
                settingsIndex = index
                break
            end
        end
        truthy(settingsIndex, "settings app is discoverable")
        window.homeIndex = settingsIndex
        truthy(window:openSelectedApp(), "settings app opens")
        equal(window.page, "settings", "settings page")
        local function settingsIndexFor(actionID)
            for idx, act in ipairs(window:settingsActions()) do
                if act.id == actionID then return idx end
            end
            return nil
        end
        local settingsScale = window.scale
        window.settingsIndex = settingsIndexFor("zoom_in")
        truthy(window:select(), "zoom in action")
        truthy(window.scale > settingsScale, "zoom in changes scale")
        window.settingsIndex = settingsIndexFor("zoom_out")
        truthy(window:select(), "zoom out action")
        near(window.scale, settingsScale, 0.001, "zoom out restores scale")
        window.settingsIndex = settingsIndexFor("fit")
        truthy(window:select(), "fit action")
        equal(window.scale, window.maxScale, "fit uses viewport maximum")
        window.settingsIndex = settingsIndexFor("reset")
        truthy(window:select(), "reset action")
        near(window.scale, Geometry.GetPreferredScale(1280, 900, 1024, 1535), 0.001,
            "reset uses responsive default")
        local savedXBeforeEditor, savedYBeforeEditor = window:getX(), window:getY()
        window.settingsIndex = settingsIndexFor("layout")
        truthy(window:select(), "layout editor action")
        truthy(window._layoutEditor and not window._layoutEditor.closed,
            "layout editor opens from radio settings")
        local editor = window._layoutEditor
        editor:prerender()
        local editorControls = editor:controlRects()
        truthy(editorControls.save and editorControls.cancel and editorControls.reset,
            "layout editor exposes save/cancel/reset controls")
        truthy(not editorControls.close,
            "runtime radio layout editor does not expose a misleading close X")
        truthy(not editorControls.applyXY,
            "absolute pixel inspector is debug-only")
        truthy((editor.textDraws or 0) >= 4,
            "layout editor renders conversation-style labels")

        local debugSettings = PsychopatzCore.DebugSettings
        truthy(debugSettings.Set(OS.Diagnostics.LAYOUT_INSPECTOR_SETTING, true, false),
            "layout inspector can be staged")
        truthy(debugSettings.ApplyConfigured(),
            "layout inspector can be applied live")
        editor:prerender()
        local inspectorControls = editor:controlRects()
        truthy(inspectorControls.applyXY and editor.inspectorEntries,
            "debug layout inspector exposes absolute pixel inputs")
        editor.inspectorEntries.x:setText("-42")
        editor.inspectorEntries.y:setText(tostring(viewportHeight + 36))
        truthy(editor:applyInspectorPosition(),
            "absolute pixel inspector applies coordinates")
        equal(window:getX(), -42, "absolute pixel inspector preserves negative x")
        equal(window:getY(), viewportHeight + 36,
            "absolute pixel inspector preserves below-viewport y")
        truthy(debugSettings.Set(OS.Diagnostics.LAYOUT_INSPECTOR_SETTING, false, false),
            "layout inspector can be disabled live")
        truthy(debugSettings.ApplyConfigured(),
            "disabled layout inspector can be applied live")
        editor:prerender()
        truthy(not editor:controlRects().applyXY,
            "layout inspector controls disappear when disabled")
        local frame = editor:frameRect()
        local originalX, originalY = window:getX(), window:getY()
        local maxEditorX, maxEditorY = window:layoutEditorBounds()
        truthy(maxEditorX == viewportWidth - window:getWidth()
            and maxEditorY == viewportHeight - window:layoutEditorGrip(),
            "layout editor keeps only a recoverable grip inside the viewport")
        editor:onMouseDown(frame.x + 20, frame.y + 20)
        editor:onMouseMove(18, 22)
        editor:onMouseUp()
        truthy(window:getX() ~= originalX or window:getY() ~= originalY,
            "layout editor drag moves the live radio surface")
        editor:perform("cancel")
        truthy(not window._layoutEditor and not window._layoutEditing,
            "layout editor cancel restores radio interaction")
        truthy(window:getX() == savedXBeforeEditor
            and window:getY() == savedYBeforeEditor,
            "layout editor cancel restores the saved docked radio position")
        truthy(window:openLayoutEditor(), "layout editor reopens for resize")
        editor = window._layoutEditor
        frame = editor:frameRect()
        local _, editorMaxY = window:layoutEditorBounds()
        editor:onMouseDown(frame.x + 20, frame.y + 20)
        editor:onMouseMove(0, editorMaxY - frame.y + 40)
        editor:onMouseUp()
        equal(window:getY(), editorMaxY,
            "layout editor permits the authored surface to cross the viewport edge")
        editor:perform("save")
        truthy(window.dockBottomOffset < 0,
            "layout editor persists a signed below-viewport dock offset")
        truthy(window:openLayoutEditor(), "layout editor reopens after off-screen crop")
        editor = window._layoutEditor
        frame = editor:frameRect()
        equal(window:getY(), editorMaxY,
            "off-screen chassis crop survives reopening the layout editor")
        editor:perform("cancel")
        truthy(window:openLayoutEditor(), "layout editor reopens for crop adjustment")
        editor = window._layoutEditor
        frame = editor:frameRect()
        local cropStartY = window:getY()
        editor:onMouseDown(frame.x + 20, frame.y + 20)
        editor:onMouseMove(0, -800)
        editor:onMouseUp()
        truthy(window:getY() < cropStartY,
            "layout editor vertical drag changes the visible chassis crop")
        local croppedY = window:getY()
        editor:perform("save")
        truthy(window:getY() == croppedY and window.dockBottomOffset > 0,
            "layout editor save persists the chosen chassis crop")
        truthy(window:openLayoutEditor(), "layout editor reopens after crop preview")
        editor = window._layoutEditor
        frame = editor:frameRect()
        local originalWidth = window:getWidth()
        local resizeHandle = editor:resizeHandleRect(frame)
        truthy(resizeHandle, "layout editor exposes visible resize handle")
        editor:onMouseDown(resizeHandle.x + 5, resizeHandle.y + 5)
        editor:onMouseMove(40, 20)
        editor:onMouseUp()
        truthy(window:getWidth() > originalWidth,
            "layout editor bright corner resizes the live radio surface")
        editor:perform("save")
        truthy(not window._layoutEditor and not window._layoutEditing,
            "layout editor save commits and closes the editor")
        window:triggerControl("back")
        equal(window.page, "home", "settings physical back control returns to home")
        window.homeIndex = 1
        OS.SetCompositorDebug(true)
        window:prerender()
        window:render()
        truthy(window.debugCompositor, "debug compositor can be enabled")
        OS.SetCompositorDebug(false)
        viewportWidth, viewportHeight = 1280, 720
        window:prerender()
        equal(window.maxScale, maximum720, "resolution change updates max scale")
        truthy(window:getY() + window:visibleBodyBottom() <= viewportHeight + 1
            and window:getY() + window:visibleBodyBottom()
                >= viewportHeight - window.dockBottomOffset - 1,
            "resolution change preserves immersive dock body anchor")
        viewportWidth, viewportHeight = 1920, 1080
        window:prerender()
        equal(window.maxScale, maximum1080, "larger resolution restores scale ceiling")

        -- 1993 radios disable LCD touchscreen clicks by default.
        local homeTab = window:homeFaceplateLayout().tabs[1]
        equal(window.touchscreen, false, "1993 radio disables touchscreen by default")
        equal(window:hitScreenAction(homeTab.x + 1, homeTab.y + 1), nil,
            "1993 radio ignores glass clicks when touchscreen is disabled")
        window:onMouseDown(homeTab.x + 1, homeTab.y + 1)
        equal(window.page, "home", "clicking radio glass does not navigate")

        -- Opt-in touchscreen mode (reserved for future PDA devices) remains functional.
        window.touchscreen = true
        truthy(window:homeRowAt(homeTab.x + 1, homeTab.y + 1),
            "home tab hit-test")
        window:onMouseDown(homeTab.x + 1, homeTab.y + 1)
        equal(window.page, "contacts", "home tab navigation")

        local contactRow = window:screenRowRect(
            window:screenListLayout(#window.contacts, 2, window.contactIndex,
                window:headerLayout(window.contactStatus or window:statusLine())), 0)
        truthy(window:contactRowAt(contactRow.x + 1, contactRow.y + 1),
            "contact row hit-test")
        window:onMouseDown(contactRow.x + 1, contactRow.y + 1)
        equal(window.page, "contact_detail", "contact row navigation")
        window:onMouseDown(window:screenRect().x + 2, window:screenRect().y + 40)
        equal(requested, 1, "direct contact action dispatch")
        equal(requestedAction, "mock:call", "first contact action remains default")
        window:moveSelection(1)
        window:select()
        equal(requested, 2, "contact action selection dispatch")
        equal(requestedAction, "mock:talk", "selected contact action is dispatched")

        local backRect = window:controlRect("back")
        window:onMouseDown(backRect.x + 1, backRect.y + 1)
        window:onMouseUp()
        equal(window.page, "contacts", "detail back navigation")
        window:back()
        equal(window.page, "home", "home back navigation")

        local callsBeforeRefresh = #pagedCalls
        window:ensureContacts(true)
        equal(#pagedCalls - callsBeforeRefresh, 2,
            "contact provider pagination is bounded and followed")
        truthy(window.contacts[1] and window.contacts[2]
            and window.contacts[3], "paged contacts are collected")
        equal(window.selectedContact and window.selectedContact.id, "npc-1",
            "selected contact survives provider refresh")

        local beforeX, beforeY = window:getX(), window:getY()
        window:onMouseDown(10, 200)
        window:onMouseMove(24, 13)
        window:onMouseUp()
        truthy(window:getX() ~= beforeX or window:getY() ~= beforeY,
            "shell drag moves the window")

        local beforeScale = window.scale
        truthy(window:beginLayoutEdit(), "layout editor mode starts")
        window:onMouseDown(window:getWidth() - 2, window:getHeight() - 2)
        window:onMouseMove(24, 24)
        window:onMouseUp()
        truthy(window.scale > beforeScale, "resize grip changes uniform scale")
        near(window:getWidth() / window:getHeight(), 1024 / 1535, 0.01,
            "resize preserves shell aspect ratio")
        truthy(window:commitLayoutEdit(), "layout editor mode commits")

        local dockX = window:getX()
        window:onMouseDown(10, 200)
        window:onMouseMove(24, 0)
        window:onMouseUp()
        truthy(window:getX() ~= dockX,
            "immersive drag moves horizontally while docked")

        window:onMouseDown(10, 200)
        window:onMouseMove(0, window:hiddenPositionY() - window:getY())
        window:onMouseUp()
        for _ = 1, 40 do window:stepPresentation() end
        truthy(window.presentationState == "hidden" and not window:getIsVisible(),
            "downward drag hides the radio")

        -- A release below the visual clip must still reach Lua.  Recreate the
        -- failure that previously left _dragging=true, then verify hover motion is
        -- harmless and the stale state is recovered rather than moving the window.
        window = assert(OS.Open(0, device))
        window.presentationState = "docked"
        window:applyDockPosition()
        local staleX, staleY = window:getX(), window:getY()
        window._dragging = true
        window._pointerDown = false
        window:onMouseMove(80, 80)
        equal(window:getX(), staleX, "hover cannot move a stale drag")
        equal(window:getY(), staleY, "hover cannot move a stale drag vertically")
        equal(window._dragging, false, "stale drag is recovered")
        local reopenedHidden = assert(OS.Open(0, device))
        truthy(reopenedHidden == window and reopenedHidden:getIsVisible(),
            "opening a hidden radio reuses and reveals it")
        truthy(reopenedHidden.chromeRect == nil,
            "device does not expose a close chrome")
        reopenedHidden:back()
        equal(OS.GetOpenWindow(0), reopenedHidden,
            "Back on home does not close the device")
        window = assert(OS.Open(0, device))
        local savedX, savedY, savedScale = window:getX(), window:getY(), window.scale
        window:close()
        equal(OS.GetOpenWindow(0), nil, "window cleanup")

        local restored = assert(OS.Open(0, device))
        equal(restored:getX(), savedX, "player-local position x persists")
        equal(restored:getY(), savedY, "player-local position y persists")
        equal(restored.scale, savedScale, "player-local scale persists")
        restored:close()

        local otherDevice = {}
        for key, value in pairs(device) do otherDevice[key] = value end
        otherDevice.fullType = "Base.WalkieTalkie1"
        local otherWindow = assert(OS.Open(0, otherDevice, { scale = 0.9 }))
        otherWindow:moveBy(17, 0)
        otherWindow:close()
        local firstSkinAgain = assert(OS.Open(0, device))
        equal(firstSkinAgain:getX(), savedX,
            "radio geometry is scoped by device skin")
        equal(firstSkinAgain.scale, savedScale,
            "radio scale is scoped by device skin")
        firstSkinAgain:close()

        local rubberBandDevice = {}
        for key, value in pairs(device) do rubberBandDevice[key] = value end
        rubberBandDevice.fullType = "Base.WalkieTalkie4"
        local rubberBand = assert(OS.Open(0, rubberBandDevice, {
            scale = 0.3, persistGeometry = false,
        }))
        rubberBand:showImmersive({ animate = false })
        local rubberDockY = rubberBand:getY()
        local rubberDockX = rubberBand:getX()
        rubberBand:beginPresentationDrag(40, rubberDockY + 20)
        rubberBand:trackPresentationDrag(0, -1000)
        truthy(rubberBand:getY() < rubberDockY,
            "upward drag temporarily pulls the radio above its dock")
        truthy(rubberBand:getY() >= rubberDockY
            - rubberBand.rubberBandMaxDistance,
            "upward drag is bounded by the rubber-band limit")
        truthy((rubberBand._dragOverscrollY or 0) > 0,
            "upward drag records temporary overscroll")
        equal(rubberBand._dragProgress, 0,
            "upward overscroll cannot trigger the put-away threshold")
        rubberBand:finishPresentationDrag()
        equal(rubberBand.presentationState, "showing",
            "releasing upward overscroll starts the return animation")
        local rubberSteps = 0
        while rubberBand.presentationState == "showing" and rubberSteps < 40 do
            rubberBand:stepPresentation()
            rubberSteps = rubberSteps + 1
        end
        equal(rubberBand.presentationState, "docked",
            "rubber-band return reaches the docked state")
        equal(rubberBand:getY(), rubberDockY,
            "rubber-band return lands on the saved dock anchor")
        equal(rubberBand:getX(), rubberDockX,
            "upward rubber-band feedback does not alter horizontal position")
        equal(rubberBand._dragOverscrollY, nil,
            "temporary overscroll state is cleared after return")
        rubberBand:close()

        local animated = assert(OS.Open(0, device, { scale = 0.3 }))
        animated:showImmersive({ animate = false })
        local animatedDockY = animated:getY()
        local animatedHeight = animated:getHeight()
        animated:beginPresentationDrag(40, animatedDockY + 20)
        animated:trackPresentationDrag(0, 100000)
        truthy(animated:getY() > animatedDockY,
            "swipe moves the complete radio surface toward the viewport bottom")
        animated:finishPresentationDrag()
        equal(animated.presentationState, "hiding",
            "downward swipe enters the hiding animation")
        local animationSteps = 0
        while animated.presentationState == "hiding" and animationSteps < 40 do
            animated:stepPresentation()
            animationSteps = animationSteps + 1
        end
        equal(animated.presentationState, "hidden",
            "hiding animation reaches the hidden state")
        truthy(not animated:getIsVisible(),
            "radio becomes invisible only after the slide-away animation")
        truthy(animated:getY() >= viewportHeight
            and animated:getHeight() == animatedHeight,
            "slide-away keeps the full art dimensions and ends below the viewport")
        animated:showImmersive({ animate = false })
        animated:close()

        local host = { visible = true }
        function host:setVisible(value) self.visible = value end
        function host:bringToTop() self.broughtToTop = true end
        local hosted = assert(OS.Open(0, device, { scale = 1, hostWindow = host }))
        equal(host.visible, false, "native host is hidden while OS is open")
        hosted:close()
        equal(host.visible, true, "native host is restored on close")

        OS.UnregisterContactProvider("mock:contacts")
        OS.UnregisterContactProvider("mock:paged")

        local customWindow = assert(OS.Open(0, device, { scale = 1 }))
        customWindow:triggerControl("right")
        customWindow:triggerControl("ok")
        equal(customWindow.page, "custom", "custom app navigation")
        customWindow:triggerControl("right")
        equal(customMoves, 1, "custom app movement")
        customWindow:triggerControl("ok")
        truthy(customSelected, "custom app selection")
        local customScreen = customWindow:screenRect()
        customWindow.touchscreen = true
        customWindow:onMouseDown(customScreen.x + 4, customScreen.y + 30)
        truthy(customScreenSelected, "custom app screen click")
        customWindow.page = "custom"
        customWindow.drawScreenContent = function()
            error("intentional compositor smoke failure")
        end
        customWindow:drawScreen()
        truthy(customWindow.stenciled == false,
            "stencil resets after screen render failure")
        customWindow:back()
        equal(customWindow.page, "home", "custom app back navigation")
        customWindow:close()
        OS.UnregisterApp("mock:custom")

        print("psychopatz_radio_os_window_smoke: ok")
    end)

    T.test("item_durability_and_scan_wear_and_ptt_pulse", function()
        T.addPackagePaths({ { "PsychopatzCore", "client" }, { "PsychopatzCore", "shared" } })
        local prevClient, prevServer, prevSandbox = isClient, isServer, SandboxVars
        local prevGetTime = getTimeInMillis
        isClient = function() return false end
        isServer = function() return false end
        SandboxVars = { PsychopatzCore = { RadioScanWearChance = 4.0 } }
        local nowMs = 1000
        getTimeInMillis = function() return nowMs end

        local Durability = require "PsychopatzCore/Inventory/PsychopatzItemDurability"
        local Signals = require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSSignals"

        -- 1. Inventory item mutation
        local item = {
            _c = 10, _m = 10, _broken = false,
            getID = function() return 42 end,
            getCondition = function(self) return self._c end,
            getConditionMax = function(self) return self._m end,
            setCondition = function(self, v) self._c = v end,
            setConditionNoSound = function(self, v) self._c = v end,
            isBroken = function(self) return self._broken end,
            setBroken = function(self, b) self._broken = b end,
        }
        local ok, status, res = Durability.Mutate(item, -2, { minCondition = 0 })
        assert(ok and status == "applied" and res.current == 8, "inventory item degraded to 8")

        -- 2. Ground world item unwrapping
        local worldItemObj = { getItem = function() return item end }
        local okW, stW, resW = Durability.Mutate(worldItemObj, -1, { minCondition = 0 })
        assert(okW and stW == "applied" and resW.current == 7, "world item degraded via wrapper")

        -- 3. Placed IsoObject / IsoWaveSignal via modData
        local transmitted = 0
        local placedRadio = {
            _md = {},
            getModData = function(self) return self._md end,
            transmitModData = function() transmitted = transmitted + 1 end,
        }
        local okO, stO, resO = Durability.Mutate(placedRadio, -1, { defaultMax = 10 })
        assert(okO and stO == "applied" and resO.current == 9 and transmitted == 1,
            "placed world object degraded and transmitted modData")

        -- 4. Sandbox base wear chance + Maintenance & Tracking reductions
        local eff0 = Signals.EffectiveScanWearChance(0, 0)
        local eff5 = Signals.EffectiveScanWearChance(5, 5)
        local eff10 = Signals.EffectiveScanWearChance(10, 10)
        assert(math.abs(eff0 - 4.0) < 0.001, "Lv 0/0 uses sandbox 4.0%")
        assert(eff5 < eff0 and eff10 < eff5, "Maintenance and Tracking reduce wear")
        assert(math.abs(eff10 - (4.0 * 0.50 * 0.80)) < 0.001, "Lv 10/10 exact formula")

        -- 5. ApplyScanWear hits durability primitive on roll inside threshold
        local worn, wStatus = Signals.ApplyScanWear({ device = item }, {
            trackingLevel = 0, maintenanceLevel = 0, rollFn = function() return 0.01 end,
        })
        assert(worn == true and wStatus == "applied" and item._c == 6, "scan wear reduced item to 6")
        local missed, mStatus = Signals.ApplyScanWear({ device = item }, {
            trackingLevel = 0, maintenanceLevel = 0, rollFn = function() return 0.99 end,
        })
        assert(missed == false and mStatus == "no_wear" and item._c == 6, "high roll skips wear")

        -- 6. Default roll path (without opts.rollFn) must call local kahluaRandFloat safely
        local okDefault = pcall(Signals.ApplyScanWear, { device = item }, {
            trackingLevel = 0, maintenanceLevel = 0,
        })
        assert(okDefault == true, "ApplyScanWear default roll path succeeds without nil call")

        isClient, isServer, SandboxVars, getTimeInMillis = prevClient, prevServer, prevSandbox, prevGetTime
    end)

    T.test("broken_radio_physical_controls", function()
        T.addPackagePaths({ { "PsychopatzCore", "client" }, { "PsychopatzCore", "shared" } })
        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end
        local prevGetTime = getTimeInMillis
        local nowMs = 5000
        getTimeInMillis = function() return nowMs end

        local prevPanelPreload = package.preload["ISUI/ISPanel"]
        local prevISPanel = _G.ISPanel
        local BasePanel = { derive = function(_, name) local cls = { Type = name }; cls.__index = cls; return cls end }
        package.preload["ISUI/ISPanel"] = function()
            _G.ISPanel = BasePanel
            return BasePanel
        end
        require "PsychopatzCore/Inventory/PsychopatzItemDurability"
        require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSWindow"
        require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSWindow_Navigation"
        require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSWindow_Renderer"
        package.preload["ISUI/ISPanel"] = prevPanelPreload
        _G.ISPanel = prevISPanel

        local brokenItem = {
            _c = 0, _m = 10, _broken = true,
            getCondition = function(self) return self._c end,
            getConditionMax = function(self) return self._m end,
            setCondition = function(self, v) self._c = v end,
            isBroken = function(self) return self._broken end,
            setBroken = function(self, b) self._broken = b end,
        }
        local data = {
            _on = false, _vol = 0.5,
            getIsTurnedOn = function(self) return self._on end,
            setIsTurnedOn = function(self, v) self._on = v == true end,
            getDeviceVolume = function(self) return self._vol end,
            setDeviceVolume = function(self, v) self._vol = v end,
        }
        local powerSwitch = { id = "power", kind = "switch", states = { off = {}, mid = {}, on = {} } }
        local pwrLed = { id = "led_pwr", kind = "led", states = { off = {}, on = {} } }
        local volKnob = {
            id = "volume", kind = "rotary", action = "volume", detents = 8,
            states = { detent_0 = {}, detent_1 = {}, detent_2 = {}, detent_3 = {}, detent_4 = {}, detent_5 = {}, detent_6 = {}, detent_7 = {} },
        }
        local win = setmetatable({
            context = { device = brokenItem, deviceData = data, powered = false },
            skin = { components = { powerSwitch, pwrLed, volKnob } },
            _knobDetents = {}, _knobAnim = {},
            showToast = function() end,
            emitRadioFlavor = function() end,
            cancelAutoScan = function() end,
        }, { __index = PsychopatzCore.RadioOS.Window })

        equal(win:componentState(powerSwitch), "off", "broken switch starts off")
        equal(win:togglePower(), false, "broken radio refuses to power on")
        equal(data._on, false, "deviceData stays off")
        equal(win.context.powered, false, "context stays unpowered")
        equal(win._powerAnim, nil, "no LCD power animation on broken toggle")
        equal(win:componentState(pwrLed), "off", "PWR LED stays dark")
        nowMs = 5050
        equal(win:componentState(powerSwitch), "mid", "broken switch passes through mid state")
        nowMs = 5200
        equal(win:componentState(powerSwitch), "on", "broken switch visually flips to on")
        equal(win:componentState(pwrLed), "off", "PWR LED stays dark with switch on")

        equal(win:togglePower(), false, "second toggle still refuses power")
        nowMs = 5400
        equal(win:componentState(powerSwitch), "off", "broken switch visually flips back to off")

        -- Break while powered ON keeps physical switch at ON while killing power/LED.
        brokenItem._c = 5
        brokenItem._broken = false
        data._on = true
        win:refreshPowerState(true)
        equal(win.context.powered, true, "healthy radio powers on")
        brokenItem._c = 0
        brokenItem._broken = true
        win:refreshPowerState(true)
        equal(win.context.powered, false, "breaking kills power")
        equal(win:componentState(powerSwitch), "on", "physical switch stays on where left")
        equal(win:componentState(pwrLed), "off", "LED dies immediately")

        -- Repair reconciles switch back to actual device power (off).
        brokenItem._c = 5
        brokenItem._broken = false
        win:refreshPowerState(true)
        equal(win:componentState(powerSwitch), "off", "repair reconciles physical switch to real power")

        -- Volume knob rotates freely visually when unpowered without changing device volume.
        win:turnRotaryControl("volume", 2)
        equal(data._vol, 0.5, "volume knob does not alter device volume while off")
        nowMs = 5700
        equal(win:componentState(volKnob), "detent_6", "volume knob updates visual detent while off")

        getTimeInMillis = prevGetTime
    end)

    T.test("live_condition_visual_refresh", function()
        T.addPackagePaths({ { "PsychopatzCore", "client" }, { "PsychopatzCore", "shared" } })
        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end
        local prevPanelPreload = package.preload["ISUI/ISPanel"]
        local prevISPanel = _G.ISPanel
        local BasePanel = { derive = function(_, name) local cls = { Type = name }; cls.__index = cls; return cls end }
        package.preload["ISUI/ISPanel"] = function()
            _G.ISPanel = BasePanel
            return BasePanel
        end
        require "PsychopatzCore/Inventory/PsychopatzItemDurability"
        require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSDevice"
        require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSWindow"
        require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSWindow_Navigation"
        require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSWindow_Renderer"
        package.preload["ISUI/ISPanel"] = prevPanelPreload
        _G.ISPanel = prevISPanel
        local OS = PsychopatzCore.RadioOS
        local skin = {
            id = "walkie_test",
            family = "walkie",
            shell = { pristine = { image = "p.png" }, worn = { image = "w.png" } },
            conditionOverlays = {
                lcd_crack_a = { image = "crack_a.png", layer = "lcd", slot = "glass" },
            },
            conditionTiers = {
                { id = "pristine", minRatio = 0.65, overlays = {}, variant = "pristine" },
                { id = "worn", minRatio = 0.0, overlays = {}, variant = "worn" },
            },
            components = {},
        }
        local item = {
            _c = 10, _m = 10, _broken = false,
            getID = function() return 77 end,
            getCondition = function(self) return self._c end,
            getConditionMax = function(self) return self._m end,
            setCondition = function(self, v) self._c = v end,
            isBroken = function(self) return self._broken end,
            setBroken = function(self, b) self._broken = b end,
        }
        local win = setmetatable({
            context = { device = item, deviceData = { getIsTurnedOn = function() return false end, setIsTurnedOn = function() end }, skin = skin, powered = false },
            skin = skin,
            variant = "pristine",
            conditionOverlays = {},
            wearState = nil,
            showToast = function() end,
            emitRadioFlavor = function() end,
            cancelAutoScan = function() end,
        }, { __index = OS.Window })

        -- 10/10 starts pristine with no overlays
        equal(OS.RefreshWindowCondition(win), true, "initial condition refresh runs")
        equal(win.variant, "pristine", "10/10 is pristine")
        equal(#win.conditionOverlays, 0, "10/10 has no overlays")
        equal(OS.RefreshWindowCondition(win), false, "unchanged condition hits cache")

        -- Drop to 0/10 -> worn + cracked glass immediately
        item._c = 0
        item._broken = true
        win:refreshPowerState(true)
        equal(win.variant, "worn", "0/10 updates live to worn")
        equal(win.wearState and win.wearState.slots and win.wearState.slots.glass, true, "0/10 marks glass worn")
        equal(#win.conditionOverlays > 0, true, "0/10 applies crack overlay")

        -- Repair back to 10/10 -> pristine + cracks cleared immediately
        item._c = 10
        item._broken = false
        win:refreshPowerState(true)
        equal(win.variant, "pristine", "repair back to 10/10 restores pristine")
        equal(#win.conditionOverlays, 0, "repair clears crack overlays")
        equal(win.wearState and win.wearState.slots and win.wearState.slots.glass, false, "repair clears glass wear slot")

        -- Placed world radio (modData.pcCondition) also refreshes live
        local placed = { _md = { pcCondition = 0, pcConditionMax = 10 }, getModData = function(self) return self._md end }
        win.context.device = placed
        win._lastConditionKey = nil
        equal(OS.RefreshWindowCondition(win), true, "placed radio refreshes condition")
        equal(win.variant, "worn", "placed radio at 0/10 renders worn")
        placed._md.pcCondition = 10
        equal(OS.RefreshWindowCondition(win), true, "placed radio detects modData repair")
        equal(win.variant, "pristine", "placed radio at 10/10 restores pristine")
    end)

    T.test("inline_radio_relative_docking", function()
        T.addPackagePaths({ { "PsychopatzCore", "client" }, { "PsychopatzCore", "shared" } })
        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end
        local prevCore = getCore
        getCore = function()
            return { getScreenWidth = function() return 1920 end, getScreenHeight = function() return 1080 end }
        end

        local prevPanelPreload = package.preload["ISUI/ISPanel"]
        local prevISPanel = _G.ISPanel
        local BasePanel = { derive = function(_, name) local cls = { Type = name }; cls.__index = cls; return cls end }
        package.preload["ISUI/ISPanel"] = function()
            _G.ISPanel = BasePanel
            return BasePanel
        end
        require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSDevice"
        require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSWindow"
        require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSWindow_Renderer"
        local Inline = require "PsychopatzCore/UI/Conversation/PsychopatzConversationInline"
        package.preload["ISUI/ISPanel"] = prevPanelPreload
        _G.ISPanel = prevISPanel

        local OS = PsychopatzCore.RadioOS
        local prevGetOpen = OS.GetOpenWindow
        local prevActive = Inline.active
        local prevOffsets = Inline._radioRelativeOffsets
        Inline._radioRelativeOffsets = {}

        -- HamRadioMakeShift has 230px left / 231px right / 150px top transparent padding.
        local win = setmetatable({
            x = -80, y = 200, width = 1328, height = 885, scale = 0.8645833333,
            _closed = false,
            skin = {
                id = "ham_makeshift",
                contentBounds = { x = 230, y = 150, w = 1075, h = 874 },
                lcd = { content = { x = 713, y = 378, w = 409, h = 128 } },
            },
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getWidth = function(self) return self.width end,
            getHeight = function(self) return self.height end,
        }, { __index = OS.Window })

        OS.GetOpenWindow = function() return win end
        local part = {
            x = 0, y = 0, width = 460, height = 140, userMoved = false,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getWidth = function(self) return self.width end,
            getHeight = function(self) return self.height end,
            setX = function(self, v) self.x = v end,
            setY = function(self, v) self.y = v end,
        }
        Inline.active = { isRadio = true, part = part, _lastRadioRect = nil }

        local body = win:visibleBodyRect()
        equal(Inline.SyncToRadio(win), true, "initial sync docks beside visible body")
        equal(part.x, body.x + body.w + 6, "docks 6px past visible crate, ignoring 200px PNG padding")
        local lcd = win:screenRect()
        equal(part.y, math.floor((win.y + lcd.y + lcd.h * 0.5) - part.height * 0.5),
            "aligns vertical center with LCD center")

        -- Moving the radio carries the chat box by the exact same delta.
        win.x = win.x + 120
        win.y = win.y - 40
        equal(Inline.SyncToRadio(win), true, "radio drag triggers sync")
        local body2 = win:visibleBodyRect()
        equal(part.x, body2.x + body2.w + 6, "chat box follows radio X delta")
        equal(part.y, math.floor((win.y + lcd.y + lcd.h * 0.5) - part.height * 0.5),
            "chat box follows radio Y delta")

        -- User custom relative offset persists and follows subsequent radio drags.
        Inline._radioRelativeOffsets["ham_makeshift"] = { dx = 50, dy = -150 }
        Inline.active._lastRadioRect = nil
        equal(Inline.SyncToRadio(win), true, "custom offset applies")
        equal(part.x, body2.x + 50, "custom X offset relative to body")
        equal(part.y, body2.y - 150, "custom Y offset relative to body")
        win.x = win.x - 60
        win.y = win.y + 30
        equal(Inline.SyncToRadio(win), true, "subsequent radio drag keeps custom offset")
        local body3 = win:visibleBodyRect()
        equal(part.x, body3.x + 50, "follows X with custom offset")
        equal(part.y, body3.y - 150, "follows Y with custom offset")

        -- Unchanged rect hits cache (no-op).
        equal(Inline.SyncToRadio(win), false, "unchanged rect skips reposition")

        OS.GetOpenWindow = prevGetOpen
        Inline.active = prevActive
        Inline._radioRelativeOffsets = prevOffsets
        getCore = prevCore
    end)
end)

return T.finish("radio_os.radio_os_core")
