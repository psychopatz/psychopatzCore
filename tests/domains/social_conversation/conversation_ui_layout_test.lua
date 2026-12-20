-- Consolidated PsychopatzCore domain test suite: social_conversation/conversation_ui_layout (10 cases)
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("social_conversation.conversation_ui_layout", function()
    T.test("conversation_content_opacity", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT =
            T.path("common_client", "PsychopatzCore/")
        package.path = T.path("common_client", "?.lua;")
            .. package.path

        local Part = {}
        Part.__index = Part
        local panelOpacity = 0
        local contentOpacity = 1
        local traceEntries = {}
        local DebugTrace = {
            IsEnabled = function() return true end,
            Record = function(definition)
                traceEntries[#traceEntries + 1] = definition
            end,
        }

        function Part:derive(name)
            local class = { Type = name }
            class.__index = class
            setmetatable(class, { __index = self })
            return class
        end

        function Part:new(x, y, width, height)
            return setmetatable({
                x = x,
                y = y,
                width = width,
                height = height,
                reveal = 1,
                headerHeight = 24,
                padding = 8,
                maximumScroll = 1,
                scrollOffset = 0,
                draws = {},
            }, self)
        end

        function Part:getBackgroundOpacity() return panelOpacity end
        function Part:getContentOpacity() return contentOpacity end
        function Part:getAccentColor()
            return { r = 0.9, g = 0.7, b = 0.1 }
        end
        function Part:setStencilRect() end
        function Part:clearStencilRect() end
        function Part:drawRect(x, y, width, height, alpha, red, green, blue)
            self.draws[#self.draws + 1] = {
                kind = "rect",
                x = x,
                y = y,
                width = width,
                height = height,
                alpha = alpha,
                red = red,
                green = green,
                blue = blue,
            }
        end
        function Part:drawRectBorder(_, _, _, _, alpha)
            self.draws[#self.draws + 1] = { kind = "border", alpha = alpha }
        end
        function Part:drawText(_, _, _, _, _, _, alpha)
            self.draws[#self.draws + 1] = { kind = "text", alpha = alpha }
        end
        function Part:drawTextCentre(_, _, _, _, _, _, alpha)
            self.draws[#self.draws + 1] = { kind = "text", alpha = alpha }
        end

        PsychopatzConversationPart = Part
        UIFont = { Small = {} }
        PsychopatzCore = {
            DebugTrace = DebugTrace,
            Conversation = {
                Text = {
                    Resolve = function(value, fallback)
                        if type(value) == "table" then
                            return value.payload or value.fallback or fallback or ""
                        end
                        return tostring(value or fallback or "")
                    end,
                },
                Typing = { GetText = function() return "..." end },
            },
            Markdown = {
                Wrap = function(value) return { tostring(value or "") } end,
            },
        }

        package.preload[
            "PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPart"
        ] = function() return Part end
        package.preload[
            "PsychopatzCore/UI/Conversation/PsychopatzConversationTyping"
        ] = function() return PsychopatzCore.Conversation.Typing end
        package.preload["PsychopatzCore/Text/PsychopatzMarkdown"] =
            function() return PsychopatzCore.Markdown end

        dofile(ROOT .. "UI/Conversation/Parts/PsychopatzConversationChat.lua")
        dofile(ROOT .. "UI/Conversation/Parts/PsychopatzConversationChoices.lua")

        local function assertAllVisible(draws, label)
            if #draws == 0 then error(label .. ": no draw calls", 2) end
            for index, draw in ipairs(draws) do
                if draw.alpha <= 0 then
                    error(label .. ": draw " .. tostring(index)
                        .. " was assigned zero content alpha", 2)
                end
            end
        end

        local function assertAllHidden(draws, label)
            if #draws == 0 then error(label .. ": no draw calls", 2) end
            for index, draw in ipairs(draws) do
                if draw.alpha > 0 then
                    error(label .. ": draw " .. tostring(index)
                        .. " remained visible at zero content alpha", 2)
                end
            end
        end

        local chat = PsychopatzConversationChat:new(0, 0, 320, 180)
        chat.messages = {}
        chat:setTyping("npc")
        chat:buildLayout()
        local generatedTyping = chat.messageLayout[#chat.messageLayout]
        if not generatedTyping or generatedTyping.typing ~= true then
            error("typing lifecycle: setTyping did not create a typing layout", 2)
        end
        if generatedTyping.y < chat.headerHeight + 2
            or generatedTyping.y + generatedTyping.height > chat.height - 3
        then
            error("typing lifecycle: generated row is outside the chat viewport", 2)
        end
        chat.draws = {}
        chat:render()
        if #chat.draws == 0 then error("typing lifecycle: no generated draw calls", 2) end
        for index, draw in ipairs(chat.draws) do
            if draw.kind ~= "text" or draw.alpha <= 0 then
                error("typing lifecycle: generated draw " .. tostring(index)
                    .. " was not visible content", 2)
            end
        end
        local traceEvents = {}
        for _, entry in ipairs(traceEntries) do
            traceEvents[entry.event] = true
        end
        if not traceEvents["conversation.typing_state"]
            or not traceEvents["conversation.typing_layout"]
            or not traceEvents["conversation.typing_render"]
        then
            error("typing lifecycle: runtime trace missed a lifecycle boundary", 2)
        end
        chat:setTyping(nil)
        chat.messageLayout = {
            {
                message = { speaker = "npc", speakerName = "NPC" },
                lines = { "Hello" },
                y = 32,
                height = 46,
                width = 220,
            },
        }
        chat.contentHeight = 300
        chat:render()
        assertAllVisible(chat.draws, "conversation rows")
        local railIndex
        local tailIndex
        for index, draw in ipairs(chat.draws) do
            if draw.kind == "rect" and draw.width == 3 then
                railIndex = index
            elseif draw.kind == "rect" and draw.width == 8 and draw.height == 6 then
                tailIndex = index
            end
        end
        if not railIndex or not tailIndex or tailIndex >= railIndex then
            error("conversation row: tail must be drawn before its green rail", 2)
        end

        chat.maximumScroll = 0
        chat.messageLayout = {
            {
                typing = true,
                speaker = "npc",
                lines = { "..." },
                y = 32,
                height = 39,
                width = 100,
            },
        }
        chat.draws = {}
        chat:render()
        if #chat.draws == 0 then error("typing row: no draw calls", 2) end
        for index, draw in ipairs(chat.draws) do
            if draw.kind ~= "text" then
                error("typing row: draw " .. tostring(index)
                    .. " retained non-text chrome", 2)
            end
            if draw.alpha <= 0 then
                error("typing row: draw " .. tostring(index)
                    .. " was assigned zero content alpha", 2)
            end
        end

        chat.messageLayout = {
            {
                message = { speaker = "npc", speakerName = "NPC" },
                lines = { "Hello" },
                y = 32,
                height = 46,
                width = 220,
            },
        }
        chat.maximumScroll = 1
        contentOpacity = 0
        chat.draws = {}
        chat:render()
        assertAllHidden(chat.draws, "conversation rows")

        contentOpacity = 1
        local choices = PsychopatzConversationChoices:new(0, 0, 320, 180)
        choices.owner = { isConversationInteractive = function() return true end }
        choices.choices = { { text = "Choose this" } }
        choices.choiceLayout = { { y = 32, height = 42, lines = { "Choose this" } } }
        choices.contentHeight = 300
        choices:render()
        assertAllVisible(choices.draws, "response controls")
        contentOpacity = 0
        choices.draws = {}
        choices:render()
        assertAllHidden(choices.draws, "response controls")

        print("psychopatz_conversation_content_opacity_smoke: ok")
    end)

    T.test("conversation_extension_part", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT =
            T.path("common_client", "PsychopatzCore/UI/Conversation/")

        local function assertEqual(actual, expected, label)
            if actual ~= expected then
                error((label or "assertEqual") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual), 2)
            end
        end

        local function part(kind)
            return {
                kind = kind,
                initialise = function(self) self.initialised = true end,
                instantiate = function(self) self.instantiated = true end,
                setVisible = function(self, value) self.visible = value end,
            }
        end

        local function class(kind)
            return {
                new = function() return part(kind) end,
            }
        end

        local capturedOptions
        local extension = part("extension")

        PsychopatzConversationView = {
            Internal = {
                Layout = {
                    Resolve = function(partID)
                        return {
                            x = partID == "headlessInput" and 10 or 0,
                            y = 20,
                            width = 300,
                            height = 80,
                        }
                    end,
                },
                screenVariantFor = function() return "clean" end,
            },
        }
        PsychopatzConversationPortrait = class("portrait")
        PsychopatzConversationChat = class("history")
        PsychopatzConversationChoices = class("choices")

        dofile(ROOT .. "PsychopatzConversationView_Parts.lua")

        local view = {
            width = 1000,
            height = 800,
            spec = {
                portrait = {},
                extensionParts = {
                    {
                        partID = "headlessInput",
                        visible = true,
                        factory = function(bounds, options)
                            assertEqual(bounds.x, 10, "extension layout bounds")
                            capturedOptions = options
                            return extension
                        end,
                    },
                },
            },
            addChild = function(self, child)
                self.children = self.children or {}
                self.children[#self.children + 1] = child
            end,
        }

        PsychopatzConversationView.Internal.buildParts(view)

        assertEqual(capturedOptions.partID, "headlessInput",
            "extension factory receives its stable part id")
        assertEqual(capturedOptions.owner, view,
            "extension factory receives the owning view")
        assertEqual(view.extensionParts.headlessInput, extension,
            "extension part is mounted under its stable id")
        assertEqual(extension.visible, true, "extension visibility is applied")

        print("psychopatz_conversation_extension_part_smoke: ok")
    end)

    T.test("conversation_layout_edit", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT =
            T.path("common_client", "PsychopatzCore/")
        package.path = T.path("common_client", "?.lua;")
            .. package.path

        local function assertEqual(actual, expected, label)
            if actual ~= expected then
                error((label or "assertEqual") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual), 2)
            end
        end

        local Panel = {}
        Panel.__index = Panel

        function Panel:derive(name)
            local class = { Type = name }
            class.__index = class
            setmetatable(class, { __index = self })
            return class
        end

        function Panel:new(x, y, width, height)
            return setmetatable({
                x = x,
                y = y,
                width = width,
                height = height,
                children = {},
                visible = true,
            }, self)
        end

        function Panel:initialise() end
        function Panel:createChildren() end
        function Panel:update() end
        function Panel:instantiate()
            if self.createChildren then self:createChildren() end
        end
        function Panel:addChild(child)
            child.parent = self
            self.children[#self.children + 1] = child
        end
        function Panel:setAnchorLeft() end
        function Panel:setAnchorRight() end
        function Panel:setVisible(value) self.visible = value end
        function Panel:setTitle(value) self.title = value end
        function Panel:setX(value) self.x = value end
        function Panel:setY(value) self.y = value end
        function Panel:setWidth(value) self.width = value end
        function Panel:setHeight(value) self.height = value end
        function Panel:getX() return self.x end
        function Panel:getY() return self.y end
        function Panel:getWidth() return self.width end
        function Panel:getHeight() return self.height end
        function Panel:setReveal(value) self.reveal = value end
        function Panel:setEditMode() end
        function Panel:onPartResize() end
        function Panel:addToUIManager() end

        ISPanel = Panel

        local Button = Panel:derive("TestButton")
        function Button:new(x, y, width, height, title, target, onclick)
            local o = Panel.new(self, x, y, width, height)
            o.title = title
            o.target = target
            o.onclick = onclick
            return o
        end
        ISButton = Button

        local Part = Panel:derive("TestConversationPart")
        function Part:new(x, y, width, height, options)
            local object = Panel.new(self, x, y, width, height)
            object.screenVariant = options and options.screenVariant or nil
            return object
        end
        function Part:setScreenVariant(value)
            self.screenVariant = value
        end
        function Part:setTemporaryScreenVariant(value)
            self.temporaryScreenVariant = value == "clean" and "subtle" or value
        end
        function Part:getScreenVariant()
            return self.temporaryScreenVariant
                or self.screenVariant
                or (values.crtEnabled and "crt" or "subtle")
        end
        local function registerPart(name)
            _G[name] = Part
            return Part
        end

        local debugAuthorized = false

        PsychopatzCore = {
            Debug = {
                CanUse = function() return debugAuthorized end,
            },
                Conversation = {
                Settings = {
                    Get = function(key, fallback)
                        if key == "showEditorButton" then return true end
                        if values[key] ~= nil then return values[key] end
                        return fallback
                    end,
                    Set = function(key, value)
                        values[key] = value
                        return value
                    end,
                },
                Text = {
                    Resolve = function(payload) return payload.fallback end,
                },
                Theme = {
                    Resolve = function() return { r = 0.1, g = 1, b = 0.4 } end,
                },
                Animator = {
                    New = function() return {} end,
                    SkipOpen = function() end,
                    Get = function()
                        return {
                            portrait = 1,
                            history = 1,
                            choices = 1,
                            interactive = true,
                            done = true,
                        }
                    end,
                },
                Lifecycle = {
                    Begin = function() return true end,
                    Update = function() return nil end,
                },
                Session = {
                    New = function()
                        return {
                            start = function() end,
                            update = function() end,
                        }
                    end,
                },
            },
        }

        values = {
            crtEnabled = false,
            layout_portrait_x = 0.30,
            layout_portrait_y = 0.31,
            layout_portrait_w = 0.32,
            layout_portrait_h = 0.33,
            layout_relationship_x = 0.34,
            layout_relationship_y = 0.35,
            layout_relationship_w = 0.36,
            layout_relationship_h = 0.37,
            layout_history_x = 0.38,
            layout_history_y = 0.39,
            layout_history_w = 0.40,
            layout_history_h = 0.41,
            layout_choices_x = 0.42,
            layout_choices_y = 0.43,
            layout_choices_w = 0.44,
            layout_choices_h = 0.45,
        }

        package.preload["ISUI/ISPanel"] = function() return ISPanel end
        package.preload["ISUI/ISButton"] = function() return ISButton end
        package.preload["PsychopatzCore/Debug/PsychopatzDebug"] =
            function() return PsychopatzCore.Debug end
        package.preload["PsychopatzCore/UI/Core/PsychopatzUILayout"] =
            function() return true end
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationSettings"] =
            function() return PsychopatzCore.Conversation.Settings end
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationLayout"] =
            function() return PsychopatzCore.Conversation.Layout end
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationAnimator"] =
            function() return PsychopatzCore.Conversation.Animator end
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationLifecycle"] =
            function() return PsychopatzCore.Conversation.Lifecycle end
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationSession"] =
            function() return {} end
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationTheme"] =
            function() return PsychopatzCore.Conversation.Theme end
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationText"] =
            function() return PsychopatzCore.Conversation.Text end
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationOpacity"] =
            function() return true end
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationOpacityControl"] =
            function() return true end
        package.preload["PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPortrait"] =
            function() return registerPart("PsychopatzConversationPortrait") end
        package.preload["PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationChat"] =
            function() return registerPart("PsychopatzConversationChat") end
        package.preload["PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationChoices"] =
            function() return registerPart("PsychopatzConversationChoices") end

        getCore = function()
            return {
                getScreenWidth = function() return 1000 end,
                getScreenHeight = function() return 800 end,
            }
        end

        dofile(ROOT .. "UI/Conversation/PsychopatzConversationLayout.lua")
        dofile(ROOT .. "UI/Conversation/PsychopatzConversationView.lua")

        local Conversation = PsychopatzCore.Conversation
        local Layout = Conversation.Layout
        local view = PsychopatzConversationView:new({
            animateOpening = false,
            runtimeDebug = true,
        })
        view:initialise()
        view:instantiate()
        Conversation.instance = view

        assertEqual(view.debugOverlay.owner, view,
            "conversation debug overlay is mounted on the live view")

        assertEqual(view:start(), true,
            "conversation start succeeds without the staged opening animation")
        assertEqual(view.animationInteractive, true,
            "conversation is interactive immediately after opening")
        assertEqual(view.portraitPart.reveal, 1,
            "portrait is revealed immediately after opening")
        assertEqual(view.historyPart.reveal, 1,
            "history is revealed immediately after opening")
        assertEqual(view.choicesPart.reveal, 1,
            "choices are revealed immediately after opening")
        view:update()
        assertEqual(view.historyPart.reveal, 1,
            "update does not collapse the modular history after opening")
        assertEqual(view.choicesPart.reveal, 1,
            "update does not collapse the modular choices after opening")
        local debugLines = table.concat(view.debugOverlay:buildLines(), "\n")
        assert(debugLines:find("part portrait", 1, true),
            "conversation debug overlay reports the portrait part")
        assert(debugLines:find("control close", 1, true),
            "conversation debug overlay reports the close control")

        assertEqual(view.layoutButton.x, 830, "save button stays at the right")
        assertEqual(view.resetLayoutButton.x, 680,
            "reset button sits beside save")
        assertEqual(view.resetLayoutButton.title, "RESET TO DEFAULT",
            "reset button title")
        assertEqual(view.resetLayoutButton.visible, false,
            "reset button starts hidden")
        assertEqual(view.crtDebugButton.visible, false,
            "CRT debug button stays hidden without authorization")
        assertEqual(view.crtDebugButton.title, "CRT DEBUG: OFF",
            "CRT debug button reflects the default subtle mode")

        view:toggleEditMode()
        assertEqual(view.resetLayoutButton.visible, true,
            "reset button appears in edit mode")
        assertEqual(view.crtDebugButton.visible, false,
            "CRT debug button stays hidden in edit mode without authorization")

        debugAuthorized = true
        view:refreshCRTDebugButton()
        assertEqual(view.crtDebugButton.visible, true,
            "CRT debug button appears for authorized users")
        view.crtDebugButton.onclick(view, view.crtDebugButton)
        assertEqual(view.crtDebugEnabled, true,
            "CRT debug toggle enables the temporary preview")
        assertEqual(view.portraitPart.temporaryScreenVariant, "crt",
            "CRT debug toggle forces the CRT variant")
        view.crtDebugButton.onclick(view, view.crtDebugButton)
        assertEqual(view.crtDebugEnabled, false,
            "CRT debug toggle can be disabled")
        assertEqual(view.portraitPart.temporaryScreenVariant, "subtle",
            "CRT debug toggle forces the clean variant")

        view:clearCRTDebug()
        values.crtEnabled = true
        view.spec.screenVariant = "crt"
        view.portraitPart:setScreenVariant("crt")
        view:refreshCRTDebugButton()
        assertEqual(view.crtDebugButton.title, "CRT DEBUG: OFF",
            "CRT debug button tracks only its temporary override")
        view.crtDebugButton.onclick(view, view.crtDebugButton)
        assertEqual(view.portraitPart.temporaryScreenVariant, "crt",
            "CRT debug toggle enables the temporary CRT override")
        view.crtDebugButton.onclick(view, view.crtDebugButton)
        assertEqual(view.portraitPart.temporaryScreenVariant, "subtle",
            "CRT debug toggle forces the temporary subtle override")
        view:clearCRTDebug()
        assertEqual(view.crtDebugButton.title, "CRT DEBUG: OFF",
            "CRT base mode does not masquerade as debug mode")

        debugAuthorized = false
        view:refreshCRTDebugButton()
        assertEqual(view.crtDebugButton.visible, false,
            "CRT debug button hides after authorization is revoked")
        assertEqual(view.portraitPart.temporaryScreenVariant, nil,
            "CRT debug override clears when authorization is revoked")

        view.resetLayoutButton.onclick(view, view.resetLayoutButton)
        assertEqual(values.layout_portrait_x, Layout.defaults.portrait.x,
            "portrait x resets to factory default")
        assertEqual(values.layout_relationship_w, Layout.defaults.relationship.w,
            "relationship width resets to factory default")
        assertEqual(values.layout_choices_h, Layout.defaults.choices.h,
            "choices height resets to factory default")
        assertEqual(view.portraitPart.x, math.floor(Layout.defaults.portrait.x * 1000),
            "portrait bounds apply immediately")
        assertEqual(view.historyPart.y, math.floor(Layout.defaults.history.y * 800),
            "history bounds apply immediately")

        view:toggleEditMode()
        assertEqual(view.resetLayoutButton.visible, false,
            "reset button hides after editing")

        print("psychopatz_conversation_layout_edit_smoke: ok")
    end)

    T.test("conversation_layout_persistence", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SETTINGS_ROOT =
            T.path("runtime_client", "PsychopatzCore/Settings/")
        local CONVERSATION_ROOT =
            T.path("common_client", "PsychopatzCore/UI/Conversation/")
        local SETTINGS_UI_FILE = CONVERSATION_ROOT .. "PsychopatzConversationSettings_UI.lua"

        local function assertEqual(actual, expected, label)
            if actual ~= expected then
                error((label or "assertEqual") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual), 2)
            end
        end

        local mem = T.installMemoryStorage()
        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"

        PsychopatzCore = { Conversation = {} }
        Events = nil
        getText = function(key) return key end

        dofile(SETTINGS_ROOT .. "PsychopatzSettings.lua")
        local Settings = PsychopatzCore.Settings

        package.preload["PsychopatzCore/Settings/PsychopatzSettings"] =
            function() return Settings end
        package.preload["PsychopatzCore/UI/PsychopatzDebugHubWindow"] =
            function() return true end
        package.preload["PsychopatzCore/UI/PsychopatzSettingsWindow"] =
            function() return true end
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationSettings_UI"] =
            function() return dofile(SETTINGS_UI_FILE) end
        package.preload["PsychopatzCore/UI/Core/PsychopatzUILayout"] =
            function() return true end

        dofile(CONVERSATION_ROOT .. "PsychopatzConversationSettings.lua")
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationSettings"] =
            function() return PsychopatzCore.Conversation.Settings end
        dofile(CONVERSATION_ROOT .. "PsychopatzConversationLayout.lua")

        local Conversation = PsychopatzCore.Conversation
        local Layout = Conversation.Layout
        local store = Conversation.Settings.store

        assertEqual(store.defaults.layout_portrait_x, Layout.defaults.portrait.x,
            "layout defaults are part of the client store")

        Layout.Save("portrait", {
            x = 150,
            y = 80,
            width = 300,
            height = 240,
        }, 1000, 800, true)
        local persistedText = mem.files["local/core/" .. store.storagePath]
        assert(type(persistedText) == "string" and persistedText ~= "",
            "portrait position is written to the client ModStorage JSON file")
        local decoded = assert(Json.Decode(persistedText))
        assertEqual(decoded.values.layout_portrait_x, 0.15,
            "portrait position x is persisted in JSON values")

        -- Reload the same store to model a fresh game session. The layout keys must
        -- survive Store:Reset and be accepted by Store:Load, just like other settings.
        store.loaded = false
        store:Load()
        local bounds = Layout.Resolve("portrait", 1000, 800)
        assertEqual(bounds.x, 150, "portrait x survives reload")
        assertEqual(bounds.y, 80, "portrait y survives reload")
        assertEqual(bounds.width, 300, "portrait width survives reload")
        assertEqual(bounds.height, 240, "portrait height survives reload")

        print("psychopatz_conversation_layout_persistence_smoke: ok")
    end)

    T.test("conversation_llm_input", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT =
            T.path("common_client", "PsychopatzCore/")

        package.path = table.concat({
            (T.layerRoot("runtime_client") .. "?.lua"),
            (T.layerRoot("common_client") .. "?.lua"),
            package.path,
        }, ";")

        local function assertEqual(actual, expected, label)
            if actual ~= expected then
                error((label or "assertEqual") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual), 2)
            end
        end

        local function assertTrue(value, label)
            if not value then error(label or "assertTrue", 2) end
        end

        local Panel = {}
        Panel.__index = Panel

        function Panel:derive(name)
            local class = { Type = name }
            class.__index = class
            setmetatable(class, { __index = self })
            return class
        end

        function Panel:new(x, y, width, height)
            return setmetatable({
                x = x,
                y = y,
                width = width,
                height = height,
                children = {},
            }, self)
        end

        function Panel:createChildren() end
        function Panel:addChild(child)
            self.children[#self.children + 1] = child
            child.parent = self
        end
        function Panel:setX(value) self.x = value end
        function Panel:setY(value) self.y = value end
        function Panel:setWidth(value) self.width = value end
        function Panel:setHeight(value) self.height = value end
        function Panel:setVisible(value) self.visible = value end
        function Panel:setTitle(value) self.title = value end
        function Panel:setEnable(value) self.enabled = value end
        function Panel:setEditable(value) self.editable = value end
        function Panel:getText() return self.text or "" end
        function Panel:setText(value) self.text = value end
        function Panel:getWidth() return self.width end
        function Panel:getHeight() return self.height end

        ISPanel = Panel

        local ConversationPart = Panel:derive("PsychopatzConversationPart")
        function ConversationPart:getBackgroundOpacity() return 0.9 end
        function ConversationPart:getContentOpacity() return 0.8 end
        function ConversationPart:onPartResize() end
        PsychopatzConversationPart = ConversationPart

        PsychopatzCore = {
            Conversation = {
                Text = { Resolve = function(_, value) return value end },
                Opacity = { GetSignature = function() return "test" end },
            },
            UI = {},
        }

        local Theme = {
            colors = {
                surface = { r = 0.1, g = 0.1, b = 0.1, a = 1 },
                border = { r = 0.2, g = 0.2, b = 0.2, a = 1 },
                surfaceRaised = { r = 0.2, g = 0.2, b = 0.2, a = 1 },
                borderStrong = { r = 0.4, g = 0.4, b = 0.4, a = 1 },
                text = { r = 1, g = 1, b = 1, a = 1 },
                textMuted = { r = 0.7, g = 0.7, b = 0.7, a = 1 },
                accent = { r = 0.2, g = 0.8, b = 0.8, a = 1 },
                accentDark = { r = 0.1, g = 0.3, b = 0.3, a = 1 },
            },
            GetRevision = function() return 1 end,
        }

        local UI = PsychopatzCore.UI
        local function makeControl(definition)
            local control = {
                id = definition and definition.id,
                text = definition and definition.text or "",
                backgroundColor = { a = 1 },
                borderColor = { a = 1 },
                textColor = { a = 1 },
            }
            setmetatable(control, { __index = Panel })
            control.onClick = definition and definition.onclick
            control:setTitle(definition and definition.title or "")
            return control
        end

        package.preload["ISUI/ISButton"] = function() return true end
        package.preload["PsychopatzCore/UI/Core/PsychopatzUITheme"] = function()
            UI.Theme = Theme
            return Theme
        end
        package.preload["PsychopatzCore/UI/Components/PsychopatzImageResolver"] =
            function()
                UI.ImageResolver = { Resolve = function(_, image) return image end }
                return UI.ImageResolver
            end
        package.preload["PsychopatzCore/UI/Components/PsychopatzUIControls"] =
            function()
                function UI.CreateButton(parent, definition)
                    local button = makeControl(definition)
                    if parent then parent:addChild(button) end
                    return button
                end
                function UI.SetButtonVariant(button, variant)
                    button.variant = variant
                    return button
                end
                function UI.RefreshTheme() return true end
                return UI
            end
        package.preload["PsychopatzCore/UI/Components/PsychopatzTextEntry"] =
            function()
                function UI.CreateTextEntry(parent, definition)
                    local entry = makeControl(definition)
                    entry.text = "hello"
                    entry.maxTextLength = definition.maxTextLength
                    function entry:setMultipleLine(value) self.multiline = value end
                    function entry:setMaxLines(value) self.maxLines = value end
                    function entry:setMaxTextLength(value) self.maxTextLength = value end
                    if parent then parent:addChild(entry) end
                    return entry
                end
                return UI
            end
        package.preload["PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPart"] =
            function() return ConversationPart end

        Keyboard = {
            KEY_LSHIFT = 1,
            KEY_RSHIFT = 2,
            isKeyDown = function() return false end,
        }

        dofile(ROOT .. "UI/Conversation/Parts/PsychopatzConversationHeadlessInput.lua")

        local submitted = 0
        local closed = 0
        local part = PsychopatzConversationHeadlessInput:new(0, 0, 320, 120, {
            modeButtons = {
                { mode = "chat", title = "CHAT", width = 50 },
            },
            toggleButton = {
                id = "stream",
                title = "STREAM",
                alternateTitle = "STOP",
                width = 50,
            },
            submit = function() submitted = submitted + 1; return true end,
            onClose = function() closed = closed + 1 end,
        })
        part.onPartResize = function() end
        part.updateModeButtonStyles = function() end
        part.updateToggleButton = function() end
        part.refreshOpacity = function() end
        part:createChildren()

        assertEqual(#part.modeButtons, 1, "mode button created")
        assertTrue(part.toggleButton ~= nil, "toggle button created")
        assertTrue(part.entry ~= nil, "text entry created")
        assertTrue(part.sendButton ~= nil, "send button created")
        assertTrue(part.closeButton ~= nil, "close button created")
        assertEqual(part.children[1].id, "chat", "mode button id preserved")
        assertEqual(part.children[2].id, "stream", "toggle button id preserved")
        assertEqual(part.children[3].maxTextLength, 4000,
            "text entry max length preserved")

        part:onSubmit()
        assertEqual(submitted, 1, "public submit callback preserved")
        part:onClosePressed()
        assertEqual(closed, 1, "public close callback preserved")

        print("psychopatz_conversation_llm_input_smoke: ok")
    end)

    T.test("conversation_opacity_control", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT =
            T.path("common_client", "PsychopatzCore/")

        local Panel = {}
        Panel.__index = Panel

        function Panel:derive(name)
            local class = { Type = name }
            class.__index = class
            setmetatable(class, { __index = self })
            return class
        end

        function Panel:new(x, y, width, height)
            return setmetatable({
                x = x, y = y, width = width, height = height, children = {},
            }, self)
        end

        function Panel:initialise() end
        function Panel:instantiate() end
        function Panel:addChild(child) child.parent = self end
        function Panel:setVisible(value) self.visible = value end
        function Panel:setX(value) self.x = value end
        function Panel:setY(value) self.y = value end
        function Panel:setWidth(value) self.width = value end
        function Panel:setHeight(value) self.height = value end
        function Panel:getAbsoluteX() return self.x end
        function Panel:bringToTop() end
        function Panel:drawRect() end
        function Panel:drawRectBorder() end
        function Panel:drawText() end
        function Panel:drawTextCentre() end
        function Panel:drawTextRight() end
        function Panel:render() end

        ISPanel = Panel

        local values = {
            conversationOpacityBase = 0.50,
            historySurfaceOpacityLift = 0,
            historyDetailOpacityLift = 0.18,
            portraitSurfaceOpacityLift = 0.10,
            portraitDetailOpacityLift = 0.18,
        }

        PsychopatzCore = {
            Conversation = {
                Settings = {
                    Get = function(key, fallback)
                        return values[key] == nil and fallback or values[key]
                    end,
                    Set = function(key, value)
                        values[key] = value
                        return value
                    end,
                },
                Text = {
                    Resolve = function(payload) return payload.fallback end,
                },
            },
        }

        package.preload["ISUI/ISPanel"] = function() return ISPanel end
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationOpacity"] =
            function()
                dofile(ROOT .. "UI/Conversation/PsychopatzConversationOpacity.lua")
                return PsychopatzCore.Conversation.Opacity
            end

        dofile(ROOT .. "UI/Conversation/PsychopatzConversationOpacityControl.lua")

        local Control = PsychopatzCore.Conversation.OpacityControl
        local owner = {
            getAccentColor = function()
                return { r = 0.2, g = 0.8, b = 0.6 }
            end,
        }
        local control = Control:new(0, 0, 220, 70, {
            owner = owner,
            partID = "history",
        })
        control:initialise()
        control:refresh(true)

        getMouseX = function() return 150 end
        control:onMouseDown(150, 20)
        control:onMouseUp(178, 20)
        assert(values.historySurfaceOpacityLift == 0.25,
            "surface slider writes only its module lift")

        control:refresh(true)
        getMouseX = function() return 178 end
        control:onMouseDown(178, 47)
        control:onMouseUp(178, 47)
        assert(values.historyDetailOpacityLift == 0.50,
            "content slider writes only its module lift")

        control:refresh(true)
        getMouseX = function() return 66 end
        control:onMouseDown(66, 20)
        control:onMouseUp(66, 20)
        control:refresh(true)
        assert(values.historySurfaceOpacityLift == -0.50,
            "surface slider can reach a fully transparent panel")
        assert(values.historyDetailOpacityLift == 0.50,
            "content slider remains independent from the panel layer")
        assert(PsychopatzCore.Conversation.Opacity.Get("history", "surface") == 0,
            "surface effective opacity reaches zero")
        assert(PsychopatzCore.Conversation.Opacity.Get("history", "detail") == 1,
            "content remains fully visible when the panel is transparent")

        control:onMouseDown(66, 47)
        control:onMouseUp(66, 47)
        control:onMouseDown(66, 47)
        control:onMouseUp(66, 47)
        assert(values.historyDetailOpacityLift == -0.50,
            "content slider can still reach a fully transparent content layer")
        assert(PsychopatzCore.Conversation.Opacity.Get("history", "detail") == 0,
            "content effective opacity reaches zero independently")

        local other = Control:new(0, 0, 220, 70, {
            owner = owner,
            partID = "portrait",
        })
        other:initialise()
        other:refresh(true)
        assert(other.rows[1].value ~= control.rows[1].value,
            "each part keeps an independent slider value")

        print("psychopatz_conversation_opacity_control_smoke: ok")
    end)

    T.test("conversation_opacity", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT =
            T.path("common_client", "PsychopatzCore/")

        local values = {
            conversationOpacityBase = 0.82,
            portraitSurfaceOpacityLift = 0.10,
            portraitDetailOpacityLift = 0.18,
            historySurfaceOpacityLift = 0,
            historyDetailOpacityLift = 0.18,
            relationshipSurfaceOpacityLift = 0.04,
            relationshipDetailOpacityLift = 0.08,
            choicesSurfaceOpacityLift = 0,
            choicesDetailOpacityLift = 0.18,
            headlessInputSurfaceOpacityLift = 0,
            headlessInputDetailOpacityLift = 0.18,
        }

        local function assertEqual(actual, expected, label)
            if actual ~= expected then
                error((label or "assertEqual") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual), 2)
            end
        end

        local function assertNear(actual, expected, label)
            if math.abs(actual - expected) > 0.0001 then
                error((label or "assertNear") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual), 2)
            end
        end

        PsychopatzCore = {
            Conversation = {
                Settings = {
                    Get = function(key, fallback)
                        return values[key] == nil and fallback or values[key]
                    end,
                },
            },
        }

        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationSettings"] =
            function() return PsychopatzCore.Conversation.Settings end

        dofile(ROOT .. "UI/Conversation/PsychopatzConversationOpacity.lua")

        local Opacity = PsychopatzCore.Conversation.Opacity
        assertNear(Opacity.Get("portrait", "surface"), 0.92,
            "portrait surface uses parent plus lift")
        assertNear(Opacity.Get("history", "detail"), 1,
            "history detail reaches readable opacity")
        assertNear(Opacity.Get("relationship", "surface"), 0.86,
            "relationship surface remains independently adjustable")
        assertNear(Opacity.Get("relationship", "detail"), 0.90,
            "relationship detail uses the shared base independently")

        values.relationshipSurfaceOpacityLift = -0.82
        assertNear(Opacity.Get("relationship", "surface"), 0,
            "relationship surface reaches zero without clamping content")
        assertNear(Opacity.Get("relationship", "detail"), 0.90,
            "relationship content remains visible when its panel is transparent")

        values.conversationOpacityBase = 0.70
        assertNear(Opacity.Get("choices", "detail"), 0.88,
            "base changes propagate without changing module lifts")
        assertEqual(Opacity.GetSignature() ~= "", true,
            "opacity signature is available for live control refresh")

        print("psychopatz_conversation_opacity_smoke: ok")
    end)

    T.test("conversation_portrait_edit", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT =
            T.path("common_client", "PsychopatzCore/")

        package.path = T.path("common_client", "?.lua;")
            .. package.path

        local function assertEqual(actual, expected, label)
            if actual ~= expected then
                error((label or "assertEqual") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual), 2)
            end
        end

        local function assertTrue(value, label)
            if not value then error(label or "assertTrue", 2) end
        end

        local Panel = {}
        Panel.__index = Panel

        function Panel:derive(name)
            local class = { Type = name }
            class.__index = class
            setmetatable(class, { __index = self })
            return class
        end

        function Panel:new(x, y, width, height)
            return setmetatable({
                x = x,
                y = y,
                width = width,
                height = height,
                children = {},
                visible = true,
            }, self)
        end

        function Panel:initialise() end
        function Panel:createChildren() end
        function Panel:instantiate()
            if self.createChildren then self:createChildren() end
        end
        function Panel:addChild(child)
            child.parent = self
            self.children[#self.children + 1] = child
        end
        function Panel:getParent() return self.parent end
        function Panel:getX() return self.x end
        function Panel:getY() return self.y end
        function Panel:getWidth() return self.width end
        function Panel:getHeight() return self.height end
        function Panel:setX(value) self.x = value end
        function Panel:setY(value) self.y = value end
        function Panel:setWidth(value) self.width = value end
        function Panel:setHeight(value) self.height = value end
        function Panel:setVisible(value) self.visible = value end
        function Panel:setCapture(value) self.nativeCapture = value end
        function Panel:setAnchorLeft() end
        function Panel:setAnchorRight() end
        function Panel:setAnchorTop() end
        function Panel:setAnchorBottom() end
        function Panel:drawRect() end

        ISPanel = Panel

        local Model = Panel:derive("TestPortraitModel")
        function Model:new(x, y, width, height)
            local o = Panel.new(self, x, y, width, height)
            o.originalMouseDownCount = 0
            return o
        end
        function Model:onMouseDown()
            self.originalMouseDownCount = self.originalMouseDownCount + 1
            return true
        end
        function Model:onMouseMove() return true end
        function Model:onMouseMoveOutside() return true end
        function Model:onMouseUp() return true end
        function Model:onMouseUpOutside() return true end

        local PortraitPanel = Panel:derive("TestPortraitPanel")
        function PortraitPanel:new(x, y, width, height)
            return Panel.new(self, x, y, width, height)
        end
        function PortraitPanel:instantiate()
            self.modelView = Model:new(0, 0, self.width, self.height)
            self:addChild(self.modelView)
        end
        function PortraitPanel:setTarget() end
        function PortraitPanel:setPortraitBounds(x, y, width, height)
            self:setX(x)
            self:setY(y)
            self:setWidth(width)
            self:setHeight(height)
            self.modelView:setWidth(width)
            self.modelView:setHeight(height)
        end

        PsychopatzCore = {
            Conversation = {
                Text = { Resolve = function(_, fallback) return fallback end },
                Theme = {
                    Resolve = function() return { r = 1, g = 1, b = 1 } end,
                    Brighten = function(_, color) return color end,
                },
                Settings = { Get = function(_, fallback) return fallback end },
                Backgrounds = { Get = function() return nil end },
            },
        }

        package.preload["ISUI/ISPanel"] = function() return true end
        package.preload["ISUI/ISUI3DModel"] = function() return true end
        package.preload["PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationPart"] =
            function()
                dofile(ROOT .. "UI/Conversation/Parts/PsychopatzConversationPart.lua")
                return PsychopatzConversationPart
            end
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationOpacity"] =
            function()
                local opacity = {
                    Get = function(_, role)
                        return role == "detail" and 1 or 0.82
                    end,
                }
                PsychopatzCore.Conversation.Opacity = opacity
                return opacity
            end
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationOpacityControl"] =
            function()
                local control = Panel:derive("TestOpacityControl")
                function control:new(x, y, width, height, options)
                    local object = Panel.new(self, x, y, width, height)
                    object.owner = options and options.owner
                    object.partID = options and options.partID
                    return object
                end
                function control:refresh() end
                function control:bringToTop() end
                PsychopatzCore.Conversation.OpacityControl = control
                return control
            end
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationLayout"] =
            function() return true end
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationText"] =
            function() return true end
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationTheme"] =
            function() return true end
        package.preload["PsychopatzCore/UI/Components/PsychopatzPortraitPanel"] =
            function()
                PsychopatzPortraitPanel = PortraitPanel
                return PortraitPanel
            end
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationBackgrounds"] =
            function() return true end

        getMouseX = function() return 100 end
        getMouseY = function() return 100 end

        dofile(ROOT .. "UI/Conversation/Parts/PsychopatzConversationPortrait.lua")

        assertTrue(type(PsychopatzConversationPortrait.render) == "function",
            "portrait modular renderer is wired to the native render callback")

        local part = PsychopatzConversationPortrait:new(10, 20, 200, 200, {
            owner = {
                spec = {},
                canUseDebug = function() return true end,
            },
        })
        part:initialise()
        part:createChildren()
        part.parent = {
            getWidth = function() return 800 end,
            getHeight = function() return 600 end,
        }

        local model = part.portrait.modelView
        assertEqual(model.originalMouseDownCount, 0,
            "model starts without pointer input")
        model:onMouseDown(10, 10)
        assertEqual(model.originalMouseDownCount, 1,
            "model keeps its normal pointer handler outside edit mode")

        part:setEditMode(true)
        assertEqual(part.resizeGrip.visible, true,
            "portrait resize grip becomes visible in edit mode")
        assertEqual(part.opacityControl.visible, true,
            "authorized opacity control becomes visible in edit mode")
        assertEqual(part.opacityControl.x, 8,
            "opacity control is centered horizontally")
        assertEqual(part.opacityControl.y, 65,
            "opacity control is centered vertically")
        assertEqual(part.children[#part.children], part.resizeGrip,
            "portrait resize grip is the topmost child")

        -- The nested model receives this click first.  Its edit-mode bridge must
        -- translate model-local coordinates through the portrait into part space.
        model:onMouseDown(185, 185)
        assertEqual(model.originalMouseDownCount, 1,
            "edit-mode model click bypasses portrait rotation")
        assertEqual(part.capture, true, "model click starts part capture")
        assertEqual(part.resizing, true, "model click reaches the resize corner")
        assertEqual(model.nativeCapture, true, "model keeps native capture for drag events")

        model:onMouseUp(185, 185)
        assertEqual(part.capture, false, "model mouse-up finishes part capture")
        assertEqual(model.nativeCapture, false, "model native capture is released")

        part:setWidth(240)
        part:setHeight(220)
        part:onPartResize()
        assertEqual(part.resizeGrip.x, 226, "resize grip follows width")
        assertEqual(part.resizeGrip.y, 206, "resize grip follows height")
        assertEqual(part.opacityControl.x, 8,
            "opacity control remains centered after resize")
        assertEqual(part.opacityControl.y, 75,
            "opacity control remains vertically centered after resize")

        part.resizeGrip:onMouseDown(1, 1)
        assertEqual(part.resizing, true, "topmost grip starts resizing")
        part.resizeGrip:onMouseUp(1, 1)
        assertEqual(part.capture, false, "topmost grip finishes resizing")

        -- The live conversation promotes opacity controls to the root so nested model
        -- and content renderers cannot paint over the editor affordance.
        local root = Panel:new(0, 0, 800, 600)
        root:addChild(part)
        part:attachOpacityControl(root)
        assertEqual(part.opacityControl.parent, root,
            "opacity control is hosted by the conversation root")
        assertEqual(root.children[#root.children], part.opacityControl,
            "root-hosted opacity control is the topmost editor child")
        assertEqual(part.opacityControl.x, 18,
            "root-hosted opacity control keeps horizontal centering")
        assertEqual(part.opacityControl.y, 95,
            "root-hosted opacity control keeps vertical centering")

        part:setEditMode(false)
        assertEqual(part.resizeGrip.visible, false,
            "portrait resize grip hides outside edit mode")

        print("psychopatz_conversation_portrait_edit_smoke: ok")
    end)

    T.test("conversation_settings_location", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local FILE =
            T.layerRoot("common_client")
            .. "PsychopatzCore/UI/Conversation/PsychopatzConversationSettings.lua"
        local UI_FILE =
            T.layerRoot("common_client")
            .. "PsychopatzCore/UI/Conversation/PsychopatzConversationSettings_UI.lua"

        local function assertEqual(actual, expected, label)
            if actual ~= expected then
                error((label or "assertEqual") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual), 2)
            end
        end

        local registeredSettings
        local registeredTool
        local toggledID
        local store = {
            loaded = true,
            Get = function(_, _, fallback) return fallback end,
            Set = function(_, _, value) return value end,
        }

        PsychopatzCore = {
            Conversation = {},
            Settings = {
                Open = function() return store end,
            },
            InGameSettings = {
                Register = function(definition)
                    registeredSettings = definition
                    return definition
                end,
                Open = function(id) return id end,
                Toggle = function(id)
                    toggledID = id
                    return id
                end,
            },
            DebugHub = {
                RegisterTool = function(definition)
                    registeredTool = definition
                    return definition
                end,
            },
        }

        package.preload["PsychopatzCore/Settings/PsychopatzSettings"] =
            function() return PsychopatzCore.Settings end
        package.preload["PsychopatzCore/UI/PsychopatzDebugHubWindow"] =
            function() return PsychopatzCore.DebugHub end
        package.preload["PsychopatzCore/UI/PsychopatzSettingsWindow"] =
            function() return PsychopatzCore.InGameSettings end
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationSettings_UI"] =
            function() return dofile(UI_FILE) end

        getText = function(key)
            local values = {
                UI_PsychopatzConversation_SettingsTitle = "Conversation UI Settings",
                UI_PsychopatzConversation_DebugToolTitle = "Conversation UI Settings",
                UI_PsychopatzConversation_DebugToolDescription = "Description",
            }
            return values[key] or key
        end

        dofile(FILE)

        assertEqual(registeredSettings.id, "PsychopatzConversation",
            "settings form registration")
        assertEqual(registeredTool.id, "psychopatz.conversationSettings",
            "conversation debug-hub tool")
        registeredTool.action()
        assertEqual(toggledID, "PsychopatzConversation",
            "debug-hub tool opens conversation settings")

        print("psychopatz_conversation_settings_location_smoke: ok")
    end)

    T.test("conversation", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.path("common_client", "PsychopatzCore/UI/Conversation/")
        local SHARED = T.layerRoot("common_shared")
        package.path = SHARED .. "?.lua;" .. package.path

        local function assertEqual(actual, expected, label)
            if actual ~= expected then
                error((label or "assertEqual") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual), 2)
            end
        end

        local values = {}
        local worldHours = 30
        local now = 1000
        local modData = {}

        PsychopatzCore = {
            Conversation = {
                Settings = {
                    Get = function(key, fallback)
                        local value = values[key]
                        if value == nil then return fallback end
                        return value
                    end,
                    Set = function(key, value)
                        values[key] = value
                        return value
                    end,
                },
            },
        }

        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationText"] =
            function() return PsychopatzCore.Conversation.Text end
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationSettings"] =
            function() return PsychopatzCore.Conversation.Settings end
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationHistory"] =
            function() return PsychopatzCore.Conversation.History end
        package.preload["PsychopatzCore/Conversation/PsychopatzConversationMessage"] =
            function() return PsychopatzCore.Conversation.Message end
        package.preload["PsychopatzCore/UI/Core/PsychopatzUILayout"] =
            function() return true end

        getText = function(key, value)
            if key == "UI_Test_Message" then return "Hello " .. tostring(value) end
            return key
        end
        getGameTime = function()
            return {
                getWorldAgeHours = function() return worldHours end,
            }
        end
        getTimeInMillis = function() return now end
        ModData = {
            getOrCreate = function(key)
                modData[key] = modData[key] or {}
                return modData[key]
            end,
        }

        dofile(ROOT .. "PsychopatzConversationText.lua")
        dofile(SHARED .. "PsychopatzCore/Events/PC_EventBus.lua")
        dofile(SHARED .. "PsychopatzCore/Conversation/PsychopatzConversationMessage.lua")
        dofile(ROOT .. "PsychopatzConversationTheme.lua")
        PsychopatzConversation_Text_TestDomain_EN = {
            PNC_Test_Domain = "Hello %1. Status: {status}.",
        }
        PsychopatzCore.Conversation.Text.RegisterDomain("TestDomain")
        dofile(ROOT .. "PsychopatzConversationHistory.lua")
        dofile(ROOT .. "PsychopatzConversationLayout.lua")
        dofile(ROOT .. "PsychopatzConversationAnimator.lua")
        dofile(ROOT .. "PsychopatzConversationSession.lua")
        dofile(ROOT .. "PsychopatzConversationLifecycle.lua")

        local Text = PsychopatzCore.Conversation.Text
        local Theme = PsychopatzCore.Conversation.Theme
        local History = PsychopatzCore.Conversation.History
        local Layout = PsychopatzCore.Conversation.Layout
        local Animator = PsychopatzCore.Conversation.Animator
        local Session = PsychopatzCore.Conversation.Session
        local Lifecycle = PsychopatzCore.Conversation.Lifecycle
        local Message = PsychopatzCore.Conversation.Message
        local Events = PsychopatzCore.Events

        assert(Layout.defaults.headlessInput ~= nil,
            "conversation layout provides a dedicated llm input region")

        local canonicalMessages = {}
        local publishedMessage
        Events.subscribe(Message.EVENT_TYPE, function(message)
            publishedMessage = message
        end, "conversation-smoke")
        local canonicalSession = Session.New({
            choicesPart = { setChoices = function() end },
            historyPart = {
                addMessage = function(_, message)
                    canonicalMessages[#canonicalMessages + 1] = message
                end,
                setTyping = function() end,
            },
        }, {
            namespace = "CanonicalTest",
            npcID = "npc-canonical",
            characterUUID = "player-canonical",
            context = {
                npcName = "Canonical NPC",
                playerName = "Canonical Player",
            },
            persistHistory = false,
            conversationID = "canonical-conversation",
            saveUUID = "canonical-save",
            participants = {
                { id = "player-canonical", kind = "player" },
                { id = "npc-canonical", kind = "npc" },
            },
        })
        canonicalSession:append("npc", { text = "A dated reply." })
        assertEqual(#canonicalMessages, 1, "canonical message reaches chat")
        assertEqual(canonicalMessages[1].messageID, "canonical-conversation:1",
            "canonical message ID")
        assertEqual(canonicalMessages[1].conversationID, "canonical-conversation",
            "canonical conversation ID")
        assertEqual(canonicalMessages[1].saveUUID, "canonical-save",
            "canonical save ID")
        assertEqual(canonicalMessages[1].speakerID, "npc-canonical",
            "canonical NPC ID")
        assertEqual(canonicalMessages[1].speakerName, "Canonical NPC",
            "canonical NPC name")
        assertEqual(canonicalMessages[1].playerUUID, "player-canonical",
            "canonical player scope")
        assertEqual(canonicalMessages[1].npcUUID, "npc-canonical",
            "canonical NPC scope")
        assertEqual(canonicalMessages[1].namespace, "CanonicalTest",
            "canonical namespace")
        assertEqual(canonicalMessages[1].gameDay, 1, "canonical game day")
        assertEqual(canonicalMessages[1].worldAgeHours, 30,
            "canonical world age")
        assertEqual(canonicalMessages[1].text, "A dated reply.",
            "canonical resolved text")
        assertEqual(canonicalMessages[1].presentationState.conversationUI, true,
            "canonical UI presentation state")
        assertEqual(publishedMessage, canonicalMessages[1],
            "canonical message publication")
        assertEqual(canonicalMessages[1].participants[2].id, "npc-canonical",
            "canonical participants")
        canonicalSession:append({
            kind = "npc",
            id = "npc-second",
            name = "Second NPC",
        }, { text = "A second speaker." })
        assertEqual(canonicalMessages[2].sequence, 2, "multi-NPC sequence")
        assertEqual(canonicalMessages[2].speakerID, "npc-second",
            "multi-NPC speaker ID")
        assertEqual(canonicalMessages[2].speakerName, "Second NPC",
            "multi-NPC speaker name")
        Events.clearOwner("conversation-smoke")

        local delayedMessages = {}
        local delayedTyping
        local delayedSession = Session.New({
            choicesPart = { setChoices = function() end },
            historyPart = {
                addMessage = function(_, message)
                    delayedMessages[#delayedMessages + 1] = message
                end,
                setTyping = function(_, speaker) delayedTyping = speaker end,
            },
        }, {
            namespace = "DelayTest",
            npcID = "npc-delay",
            persistHistory = false,
        })
        delayedSession:queueMessage("npc", { text = "Delayed reply.", delayMs = 500 })
        assertEqual(delayedTyping, "npc", "NPC queue enables typing state")
        assertEqual(delayedSession.queue[1].readyAt, 1500,
            "NPC queue preserves explicit typing delay")
        now = 1499
        delayedSession:update()
        assertEqual(#delayedMessages, 0, "NPC reply remains queued before delay")
        now = 1500
        delayedSession:update()
        assertEqual(#delayedMessages, 1, "NPC reply releases at delay boundary")
        assertEqual(delayedTyping, nil, "NPC queue clears typing after release")

        -- Multi-message pacing: 2+ consecutive NPC messages must include an inter-message
        -- pause and keep the session busy (and input controls refreshed) until the
        -- final queued message is released.
        now = 5000
        local multiMessages = {}
        local multiControlRefreshes = 0
        local multiSession = Session.New({
            choicesPart = { setChoices = function() end },
            historyPart = {
                addMessage = function(_, message)
                    multiMessages[#multiMessages + 1] = message
                end,
                setTyping = function() end,
            },
            extensionParts = {
                headlessInput = {
                    refreshControls = function()
                        multiControlRefreshes = multiControlRefreshes + 1
                    end,
                },
            },
        }, {
            namespace = "MultiDelayTest",
            npcID = "npc-multi",
            persistHistory = false,
        })
        multiSession:queueMessage("npc", { text = "I'm Carmela Jane." })
        multiSession:queueMessage("npc", { text = "What do you need?" })
        assertEqual(#multiSession.queue, 2,
            "multi-message queue stores both NPC messages")
        local firstReadyAt = multiSession.queue[1].readyAt
        local secondReadyAt = multiSession.queue[2].readyAt
        local expectedSecondDelay = multiSession:delayFor({ text = "What do you need?" })
        local expectedPause = multiSession:interMessagePauseMs()
        assertEqual(secondReadyAt, firstReadyAt + expectedPause + expectedSecondDelay,
            "second consecutive NPC message waits for inter-message pause plus typing delay")
        assertEqual(multiSession:hasPendingMessages(), true,
            "session reports pending messages while queue has entries")
        now = firstReadyAt
        multiSession:update()
        assertEqual(#multiMessages, 1,
            "first NPC message releases at its readyAt")
        assertEqual(multiSession.busy, true,
            "session stays busy while second NPC message is still pending")
        assertEqual(multiSession:hasPendingMessages(), true,
            "session still reports pending messages between first and second message")
        now = secondReadyAt - 1
        multiSession:update()
        assertEqual(#multiMessages, 1,
            "second NPC message does not release before inter-message delay elapses")
        assertEqual(multiSession:hasPendingMessages(), true,
            "session stays pending right before second message")
        now = secondReadyAt
        multiSession:update()
        assertEqual(#multiMessages, 2,
            "second NPC message releases after inter-message delay")
        assertEqual(multiSession.busy, false,
            "session clears busy after final queued message")
        assertEqual(multiSession:hasPendingMessages(), false,
            "session clears pending state after all queued messages finish")
        assertEqual(multiControlRefreshes >= 3, true,
            "session refreshes input controls on queue and completion")

        local playedPortraitAnimation
        local animatedSession = Session.New({
            choicesPart = { setChoices = function() end },
            historyPart = {
                addMessage = function() end,
                setTyping = function() end,
            },
            portraitPart = {
                portrait = {
                    pulseSpeech = function() end,
                    playAnimation = function(_, animationID)
                        playedPortraitAnimation = animationID
                    end,
                },
            },
        }, {
            namespace = "AnimatedTest",
            npcID = "npc-animated",
            characterUUID = "player-animated",
            persistHistory = false,
        })
        local animatedMessage = animatedSession:append(
            "npc",
            { text = "Hello." },
            { portraitAnimation = "greeting.wavehi" }
        )
        assertEqual(animatedMessage.portraitAnimation, "greeting.wavehi",
            "portrait animation metadata survives message creation")
        assertEqual(playedPortraitAnimation, "greeting.wavehi",
            "portrait animation metadata reaches the portrait renderer")
        local declinedMessage = animatedSession:append(
            "npc",
            { text = "No." },
            { portraitAnimation = "reaction.thumbsdown" }
        )
        assertEqual(declinedMessage.portraitAnimation, "reaction.thumbsdown",
            "decline animation metadata survives message creation")
        assertEqual(playedPortraitAnimation, "reaction.thumbsdown",
            "decline animation metadata reaches the portrait renderer")

        assertEqual(Text.Resolve({ key = "UI_Test_Message", args = { "Alex" } }),
            "Hello Alex", "translation payload")
        local hostileAccent = Theme.Resolve({
            theme = { accent = { r = 1, g = 0.25, b = 0.20 } },
        })
        assertEqual(hostileAccent.r, 1, "conversation theme red channel")
        assertEqual(hostileAccent.g, 0.25, "conversation theme green channel")
        assertEqual(Text.Resolve({
            key = "PNC_Test_Domain",
            domain = "TestDomain",
            args = { [1] = "Alex", status = "safe" },
        }), "Hello Alex. Status: safe.", "modular domain translation")

        local mappedChoices
        local choiceSession = Session.New({
            choicesPart = {
                setChoices = function(_, choices) mappedChoices = choices end,
            },
        }, { context = {} })
        local mappedHighlightCallback = function() end
        choiceSession:setChoices({
            {
                id = "hello",
                textKey = "UI_Test_Message",
                textArgs = { "Alex" },
                onHighlightChanged = mappedHighlightCallback,
            },
        })
        assertEqual(mappedChoices[1].text.key, "UI_Test_Message", "choice text key mapping")
        assertEqual(mappedChoices[1].text.args[1], "Alex", "choice text argument mapping")
        assertEqual(mappedChoices[1].onHighlightChanged, mappedHighlightCallback,
            "choice highlight callback survives session mapping")

        local presentedChoices
        local presenterCalls = 0
        local presentedSession = Session.New({
            choicesPart = {
                setChoices = function(_, choices) presentedChoices = choices end,
            },
            historyPart = {
                setTyping = function() end,
            },
            spec = {
                choicePresentation = function(view, authoredChoices, originalChoices,
                    session)
                    presenterCalls = presenterCalls + 1
                    assertEqual(view.spec.choicePresentation ~= nil, true,
                        "choice presenter receives its Core view")
                    assertEqual(#authoredChoices, 1,
                        "choice presenter receives normalized authored choices")
                    assertEqual(#originalChoices, 1,
                        "choice presenter receives original choices")
                    assertEqual(session.view, view,
                        "choice presenter receives its Core session")
                    return {
                        {
                            id = "semantic:hello",
                            text = { text = "Semantic hello" },
                            enabled = true,
                        },
                    }
                end,
            },
        }, { context = {} })
        presentedSession:setChoices({
            { id = "authored", text = { text = "Authored hello" } },
        })
        assertEqual(presenterCalls, 1,
            "choice presenter runs after Core choice normalization")
        assertEqual(presentedChoices[1].id, "semantic:hello",
            "choice presenter replaces the native choice payload")
        presentedSession.pendingChoices = {
            { id = "authored-after-reply", text = { text = "Authored after reply" } },
        }
        presentedSession:finishPending()
        assertEqual(presenterCalls, 2,
            "pending response completion uses the choice presenter")
        assertEqual(presentedChoices[1].id, "semantic:hello",
            "pending response completion does not restore authored choices")

        local fallbackChoices
        local fallbackSession = Session.New({
            choicesPart = {
                setChoices = function(_, choices) fallbackChoices = choices end,
            },
            spec = {
                choicePresentation = function()
                    error("presenter failure should be contained")
                end,
            },
        }, { context = {} })
        fallbackSession:setChoices({
            { id = "authored-fallback", text = { text = "Authored fallback" } },
        })
        assertEqual(fallbackChoices[1].id, "authored-fallback",
            "presenter failure preserves authored choices")

        local selectedActions = 0
        local sessionMessages = {}
        local navigationChoices
        local navigationSession = Session.New({
            choicesPart = {
                setChoices = function(_, choices) navigationChoices = choices end,
            },
            historyPart = {
                addMessage = function(_, message)
                    sessionMessages[#sessionMessages + 1] = message
                end,
                setTyping = function() end,
            },
        }, { namespace = "NavigationTest", npcID = "npc-navigation", context = {} })
        navigationSession:setChoices({
            {
                id = "topics",
                text = { text = "Ask about..." },
                log = false,
                action = function() selectedActions = selectedActions + 1 end,
            },
        })
        navigationSession:selectChoice(navigationChoices[1])
        assertEqual(selectedActions, 1, "navigation choice action runs")
        assertEqual(#sessionMessages, 0, "navigation choice is not added to log")

        local capturedCloseReason
        local closingChoices
        local closingSession = Session.New({
            choicesPart = {
                setChoices = function(_, choices) closingChoices = choices end,
            },
            historyPart = {
                addMessage = function() end,
                setTyping = function() end,
            },
            close = function(_, reason) capturedCloseReason = reason end,
        }, { context = {} })
        closingSession:setChoices({
            {
                id = "terminal",
                text = { text = "Leave" },
                log = false,
                close = true,
                closeReason = "authored_terminal:test",
            },
        })
        closingSession:selectChoice(closingChoices[1])
        assertEqual(capturedCloseReason, "authored_terminal:test",
            "authored close reason reaches the view")

        local sandboxMessages = {}
        local sandboxSession = Session.New({
            choicesPart = { setChoices = function() end },
            historyPart = {
                addMessage = function(_, message)
                    sandboxMessages[#sandboxMessages + 1] = message
                end,
                setMessages = function() end,
                setTyping = function() end,
            },
        }, {
            namespace = "SandboxTest",
            npcID = "debug-npc",
            persistHistory = false,
            nodes = {},
        })
        sandboxSession:append("npc", { fallback = "Sandbox only" })
        assertEqual(#sandboxMessages, 1, "sandbox still renders conversation messages")
        assertEqual(History.memoryRoot.threads["unbound:SandboxTest:debug-npc"], nil,
            "non-persistent sandbox does not create conversation history")

        History.Append("Test", "npc-1", "npc", {
            key = "PNC_Test_Domain",
            domain = "TestDomain",
            args = { [1] = "Alex", status = "safe" },
            fallback = "Duplicated resolved prose",
        })
        History.Append("Test", "npc-1", "player", {
            key = "UI_Test_Player",
            fallback = "Hi.",
        })
        local records = History.Get("Test", "npc-1")
        assertEqual(#records, 2, "same-day history")
        assertEqual(records[1].speaker, "npc", "NPC speaker")
        assertEqual(records[2].speaker, "player", "player speaker")
        local compact = History.memoryRoot.threads["unbound:Test:npc-1"][1]
        assertEqual(compact.k, "PNC_Test_Domain", "translation key serialized")
        assertEqual(compact.d, "TestDomain", "translation domain serialized")
        assertEqual(compact.a[1], "Alex", "translation argument serialized")
        assertEqual(compact.a.status, "safe", "named translation argument serialized")
        assertEqual(compact.text, nil, "resolved text is not serialized")
        assertEqual(compact.f, "Duplicated resolved prose",
            "keyed fallback prose remains available to history")
        Text.RegisterFallback("PNC_Legacy_Key", "Recovered legacy prose")
        assertEqual(Text.Resolve({ key = "PNC_Legacy_Key" }),
            "Recovered legacy prose", "registered fallback repairs old history")

        History.Append("Test", "canonical-history", "npc", { fallback = "Connected" },
            "char_canonical", canonicalMessages[1])
        local historical = History.Get("Test", "canonical-history", "char_canonical")[1]
        assertEqual(historical.messageID, canonicalMessages[1].messageID,
            "history preserves canonical message ID")
        assertEqual(historical.conversationID, canonicalMessages[1].conversationID,
            "history preserves canonical conversation ID")

        History.Append("Test", "npc-scoped", "npc", { fallback = "Alpha" },
            "char_alpha")
        History.Append("Test", "npc-scoped", "npc", { fallback = "Beta" },
            "char_beta")
        assertEqual(#History.Get("Test", "npc-scoped", "char_alpha"), 1,
            "history is scoped to first survivor")
        assertEqual(#History.Get("Test", "npc-scoped", "char_beta"), 1,
            "history is scoped to second survivor")
        assertEqual(
            PsychopatzCore.Conversation.Text.Resolve(
                History.Get("Test", "npc-scoped", "char_alpha")[1].payload
            ),
            "Alpha", "survivor histories do not cross"
        )

        worldHours = 49
        assertEqual(#History.Get("Test", "npc-1"), 0, "history clears on next day")

        Layout.Save("portrait", { x = 100, y = 80, width = 300, height = 240 },
            1000, 800, true)
        local bounds = Layout.Resolve("portrait", 2000, 1600)
        assertEqual(bounds.x, 200, "normalized layout x scales")
        assertEqual(bounds.width, 600, "normalized layout width scales")

        values.crtEnabled = true
        values.animationScale = 1
        local animation = Animator.New()
        now = animation.startedAt + Animator.OPEN_PORTRAIT
        local state = Animator.Get(animation)
        assert(state.portrait > 0.99, "portrait animation phase")
        assert(state.history < 0.01, "history waits for portrait")
        now = now + Animator.OPEN_HISTORY + Animator.OPEN_CHOICES
        state = Animator.Get(animation)
        assertEqual(state.done, true, "opening animation completes")
        Animator.StartClosing(animation)
        now = animation.startedAt + Animator.OPEN_CHOICES + Animator.OPEN_HISTORY
        state = Animator.Get(animation)
        assert(state.choices < 0.01 and state.history < 0.01,
            "reverse close hides choices and history first")

        local lifecycleEvents = {}
        local view = {
            spec = {
                lifecycle = {
                    begin = function()
                        lifecycleEvents[#lifecycleEvents + 1] = "begin"
                        return { marker = "active" }
                    end,
                    update = function(_, _, lifecycleState)
                        assertEqual(lifecycleState.marker, "active",
                            "lifecycle state passed to update")
                        lifecycleEvents[#lifecycleEvents + 1] = "update"
                        return "distance"
                    end,
                    finish = function(_, _, lifecycleState, reason)
                        assertEqual(lifecycleState.marker, "active",
                            "lifecycle state passed to finish")
                        lifecycleEvents[#lifecycleEvents + 1] = reason
                    end,
                },
            },
        }
        assertEqual(Lifecycle.Begin(view), true, "lifecycle begins")
        assertEqual(Lifecycle.Update(view), "distance", "lifecycle interrupts")
        assertEqual(Lifecycle.Finish(view, "distance"), true, "lifecycle finishes")
        assertEqual(Lifecycle.Finish(view, "duplicate"), false,
            "lifecycle finish is idempotent")
        assertEqual(table.concat(lifecycleEvents, ","), "begin,update,distance",
            "lifecycle callback order")

        -- Headless hosts do not have an ISPanel update loop, but integrations must be
        -- able to drive the same lifecycle heartbeat explicitly.
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationBackgrounds"] =
            function() return {} end
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationView"] =
            function() return true end
        package.preload["PsychopatzCore/UI/Conversation/PsychopatzConversationSession"] =
            function() return PsychopatzCore.Conversation.Session end
        dofile(ROOT .. "PsychopatzConversation.lua")
        local headlessEvents = {}
        local headless = PsychopatzCore.Conversation.CreateHeadless({
            namespace = "HeadlessTest",
            npcID = "headless-npc",
            characterUUID = "headless-player",
            persistHistory = false,
            context = {},
            start = "start",
            nodes = { start = { choices = {} } },
            lifecycle = {
                begin = function() return { marker = "headless-active" } end,
                update = function(_, _, state)
                    assertEqual(state.marker, "headless-active",
                        "headless lifecycle state")
                    headlessEvents[#headlessEvents + 1] = "update"
                end,
                finish = function(_, _, _, reason)
                    headlessEvents[#headlessEvents + 1] = reason
                end,
            },
        })
        assertEqual(headless.lifecycleError, nil, "headless lifecycle begins")
        assertEqual(headless:updateLifecycle(), nil, "headless lifecycle heartbeat")
        headless:close("headless_done")
        assertEqual(table.concat(headlessEvents, ","), "update,headless_done",
            "headless lifecycle callback order")

        -- Regression: selecting a choice with a response that stays on the same node
        -- (e.g. landing -> landing) must refresh choices without re-emitting node.npc.
        local loopMessages = {}
        local loopChoices = nil
        local loopSession = Session.New({
            choicesPart = { setChoices = function(_, c) loopChoices = c end },
            historyPart = {
                addMessage = function(_, m) loopMessages[#loopMessages + 1] = m end,
                setTyping = function() end,
            },
        }, {
            namespace = "LoopPromptTest",
            npcID = "npc-loop",
            persistHistory = false,
            start = "landing",
            nodes = {
                landing = {
                    npc = "What do you need?",
                    choices = {
                        { id = "news", text = "Any road news?", response = "Roads are quiet.", next = "landing" },
                    },
                },
            },
        })
        loopSession:enterNode("landing")
        now = now + 5000
        loopSession:update()
        assertEqual(#loopMessages, 1, "initial landing entry emits greeting once")
        loopSession:selectChoice(loopChoices[1])
        now = now + 5000
        loopSession:update()
        assertEqual(#loopMessages, 3,
            "same-node choice with response logs player + response without replaying greeting")
        assertEqual(loopMessages[3].text or (loopMessages[3].payload and loopMessages[3].payload.text),
            "Roads are quiet.", "last message is the choice response, not a repeated greeting")
        assertEqual(type(loopChoices) == "table" and #loopChoices == 1, true,
            "landing choices remain available after response")

        -- Regression: choice.text is the button label while choice.utterance is logged
        -- as the player's spoken line, and suppressNextPrompt prevents replaying the
        -- landing greeting when returning from a sub-node.
        local utterMessages = {}
        local utterChoices = nil
        local utterSession = Session.New({
            choicesPart = { setChoices = function(_, c) utterChoices = c end },
            historyPart = {
                addMessage = function(_, m) utterMessages[#utterMessages + 1] = m end,
                setTyping = function() end,
            },
        }, {
            namespace = "UtteranceLogTest",
            npcID = "npc-utter",
            persistHistory = false,
            start = "landing",
            nodes = {
                landing = {
                    npc = "What do you need?",
                    choices = {
                        { id = "ask", text = "What's your name?", next = "identity_exchange" },
                    },
                },
                identity_exchange = {
                    npc = "Tell me your name first.",
                    choices = {
                        {
                            id = "real_name",
                            text = "Say your real name (Patrick)",
                            utterance = "My name is Patrick.",
                            response = "Good to meet you, Patrick.",
                            next = "landing",
                            suppressNextPrompt = true,
                        },
                    },
                },
            },
        })
        utterSession:enterNode("landing")
        now = now + 5000
        utterSession:update()
        utterSession:selectChoice(utterChoices[1])
        now = now + 5000
        utterSession:update()
        assertEqual(utterChoices[1].text, "Say your real name (Patrick)",
            "button displays choice label")
        utterSession:selectChoice(utterChoices[1])
        now = now + 5000
        utterSession:update()
        local playerLogged = utterMessages[4].text
            or (utterMessages[4].payload and utterMessages[4].payload.text)
        assertEqual(playerLogged, "My name is Patrick.",
            "conversation log records spoken utterance instead of button label")
        assertEqual(#utterMessages, 5,
            "suppressNextPrompt prevents replaying landing greeting after sub-node return")

        print("psychopatz_conversation_smoke: ok")
    end)
end)

return T.finish("social_conversation.conversation_ui_layout")
