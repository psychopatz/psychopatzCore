local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

local function installMinimalUIStubs(nowBox)
    getCore = function()
        return {
            getScreenWidth = function() return 1280 end,
            getScreenHeight = function() return 720 end,
            getOptionUIFont = function() return nil end,
        }
    end
    getTimeInMillis = function()
        return nowBox.t
    end
    getSpecificPlayer = function()
        return {
            getUsername = function() return "Psycho" end,
            Say = function() end,
        }
    end
    getPlayer = getSpecificPlayer
    Events = Events or {
        OnTick = { Add = function() end, Remove = function() end },
        OnServerCommand = { Add = function() end, Remove = function() end },
    }
    ISPanel = ISPanel or {}
    function ISPanel:derive(name)
        local cls = { _name = name }
        setmetatable(cls, { __index = self })
        return cls
    end
    function ISPanel:new(x, y, w, h)
        local o = { x = x, y = y, width = w, height = h, children = {} }
        setmetatable(o, { __index = self })
        return o
    end
    function ISPanel:initialise() end
    function ISPanel:instantiate() end
    function ISPanel:addToUIManager() end
    function ISPanel:removeFromUIManager() end
    function ISPanel:setVisible(v) self._visible = v end
    function ISPanel:setX(v) self.x = v end
    function ISPanel:setY(v) self.y = v end
    function ISPanel:setWidth(v) self.width = v end
    function ISPanel:setHeight(v) self.height = v end
    function ISPanel:getX() return self.x end
    function ISPanel:getY() return self.y end
    function ISPanel:getWidth() return self.width end
    function ISPanel:getHeight() return self.height end
    function ISPanel:setAlwaysOnTop() end
    function ISPanel:bringToTop() end
    function ISPanel:addChild(c) self.children[#self.children + 1] = c end
    function ISPanel:update() end
    function ISPanel:prerender() end
    function ISPanel:drawRect() end
    function ISPanel:drawTextCentre() end
    function ISPanel:onKeyRelease() return false end

    package.preload["ISUI/ISPanel"] = function() return ISPanel end
    package.preload["ISUI/ISButton"] = function()
        ISButton = ISButton or ISPanel:derive("ISButton")
        return ISButton
    end
    package.preload["ISUI/ISTextEntryBox"] = function()
        ISTextEntryBox = ISTextEntryBox or ISPanel:derive("ISTextEntryBox")
        return ISTextEntryBox
    end
    package.preload["ISUI/ISCollapsableWindow"] = function()
        ISCollapsableWindow = ISCollapsableWindow or ISPanel:derive("ISCollapsableWindow")
        return ISCollapsableWindow
    end
    package.preload["ISUI/ISUIElement"] = function()
        ISUIElement = ISUIElement or ISPanel:derive("ISUIElement")
        return ISUIElement
    end
    package.preload["ISUI/ISScrollingListBox"] = function()
        ISScrollingListBox = ISScrollingListBox or ISPanel:derive("ISScrollingListBox")
        return ISScrollingListBox
    end
    package.preload["ISUI/ISComboBox"] = function()
        ISComboBox = ISComboBox or ISPanel:derive("ISComboBox")
        return ISComboBox
    end
    package.preload["ISUI/ISTickBox"] = function()
        ISTickBox = ISTickBox or ISPanel:derive("ISTickBox")
        return ISTickBox
    end
    package.preload["ISUI/ISToolTip"] = function()
        ISToolTip = ISToolTip or ISPanel:derive("ISToolTip")
        return ISToolTip
    end
    package.preload["ISUI/ISModalDialog"] = function()
        ISModalDialog = ISModalDialog or ISPanel:derive("ISModalDialog")
        return ISModalDialog
    end
    package.preload["ISUI/ISLabel"] = function()
        ISLabel = ISLabel or ISPanel:derive("ISLabel")
        return ISLabel
    end
    package.preload["ISUI/ISSliderPanel"] = function()
        ISSliderPanel = ISSliderPanel or ISPanel:derive("ISSliderPanel")
        return ISSliderPanel
    end
    package.preload["ISUI/ISRichTextPanel"] = function()
        ISRichTextPanel = ISRichTextPanel or ISPanel:derive("ISRichTextPanel")
        return ISRichTextPanel
    end
    package.preload["ISUI/ISPanelJoypad"] = function()
        ISPanelJoypad = ISPanelJoypad or ISPanel:derive("ISPanelJoypad")
        return ISPanelJoypad
    end
    package.preload["ISUI/ISTabPanel"] = function()
        ISTabPanel = ISTabPanel or ISPanel:derive("ISTabPanel")
        return ISTabPanel
    end
    package.preload["ISUI/ISResizeableButton"] = function()
        ISResizableButton = ISResizableButton or ISPanel:derive("ISResizableButton")
        ISResizeableButton = ISResizableButton
        return ISResizableButton
    end
    package.preload["ISUI/ISResizeWidget"] = function()
        ISResizeWidget = ISResizeWidget or ISPanel:derive("ISResizeWidget")
        return ISResizeWidget
    end
    package.preload["ISUI/ISImage"] = function()
        ISImage = ISImage or ISPanel:derive("ISImage")
        return ISImage
    end
    package.preload["ISUI/ISProgressBar"] = function()
        ISProgressBar = ISProgressBar or ISPanel:derive("ISProgressBar")
        return ISProgressBar
    end
    package.preload["ISUI/ISUI3DModel"] = function()
        ISUI3DModel = ISUI3DModel or ISPanel:derive("ISUI3DModel")
        return ISUI3DModel
    end

    PsychopatzConversationMsgInput = {
        new = function(_, x, y, w, h, opts)
            local part = {
                x = x, y = y, width = w, height = h,
                opts = opts, title = opts.title,
                entry = { focus = function() end, unfocus = function() end },
                _refreshCount = 0,
            }
            function part:initialise() end
            function part:instantiate() end
            function part:addToUIManager() end
            function part:removeFromUIManager() end
            function part:setReveal() end
            function part:setAlwaysOnTop() end
            function part:bringToTop() end
            function part:setVisible(v) self._visible = v end
            function part:setX(v) self.x = v end
            function part:setY(v) self.y = v end
            function part:getX() return self.x end
            function part:getY() return self.y end
            function part:getWidth() return self.width end
            function part:getHeight() return self.height end
            function part:refreshControls()
                self._refreshCount = self._refreshCount + 1
                self._lastState = self.opts.getState(self.opts.owner)
            end
            function part:blurInput() end
            return part
        end,
    }
end

local function choiceIDsOf(list)
    local out = {}
    for i = 1, #(list or {}) do
        local c = list[i]
        out[#out + 1] = tostring(c.id or "")
    end
    return out
end

local function contains(list, target)
    for i = 1, #(list or {}) do
        if list[i] == target then return true end
    end
    return false
end

T.suite("social_conversation.unified_conversation_host_and_channel", function()
    T.test("channel_descriptor_and_standalone_convo_dsl_medium_selection", function()
        T.addPackagePaths()
        local Channel = require("PsychopatzCore/Conversation/PsychopatzConversationChannel")
        local ConvoDSL = require("PsychopatzCore/ConvoEngine/ConvoDSL/ConvoDSL")
        local Schema = require("PsychopatzCore/ConvoEngine/ConvoDSL/ConvoDSL_Schema")

        local radio = Channel.Resolve({
            mode = "radio",
            channelFreqKhz = 101.0,
            signalInfo = { quality = "WEAK", bars = 1 },
        })
        T.equal(radio.medium, "radio", "radio medium normalized")
        T.equal(radio.isRemote, true, "radio isRemote true")
        T.equal(radio.signalQuality, "weak", "signal quality normalized lowercase")
        T.equal(radio.freqKhz, 101000, "MHz converted to kHz")
        T.equal(radio.callsign, "CH 101.0", "callsign formatted")
        T.equal(Channel.HasCapability(radio, "physicalTrade"), false, "radio blocks physical trade")
        T.equal(Channel.HasCapability(radio, "remoteSummon"), true, "radio allows remote summon")

        local live = Channel.Resolve({ mode = "in_person", sceneMode = "squad", squadMembers = { { actorID = "a1" } } })
        T.equal(live.medium, "in_person", "in_person normalized")
        T.equal(live.isRemote, false, "in_person isRemote false")
        T.equal(live.signalQuality, nil, "in_person has nil signalQuality")
        T.equal(Channel.HasCapability(live, "physicalTrade"), true, "in_person allows physical trade")
        T.equal(Channel.HasCapability(live, "squadSwitch"), true, "squad enables squadSwitch")

        -- Extension registration propagates into ConvoDSL_Schema
        local ok = Channel.RegisterMedium("telephone", {
            isRemote = true,
            capabilities = { remoteIntel = true, physicalTrade = false },
        })
        T.equal(ok, true, "custom medium registered")
        local luaKey, val, err = Schema.ResolvePredicate("channel.medium=telephone", "test.convo", 1)
        T.equal(err, nil, "schema accepts registered custom medium")
        T.equal(luaKey, "channelMedium", "channel.medium maps to channelMedium")
        T.equal(val, "telephone", "resolved predicate value")

        -- Standalone default catalog evaluates full [when] specificity
        local catalog = PsychopatzCore.ConvoEngine.ResponseCatalog
        catalog.Register("test.medium.greeting", {
            variants = {
                { id = "fallback", fallback = "Generic greeting." },
                { id = "in_person", when = { channelMedium = "in_person" }, fallback = "Face to face." },
                { id = "radio_any", when = { channelMedium = "radio", channelRemote = true }, fallback = "Over the air." },
                { id = "radio_weak", when = { channelMedium = "radio", channelSignalQuality = "weak" }, fallback = "Breaking up... who is there?" },
            },
        })
        catalog.ResetSelections()
        local ctxWeak = Channel.ToDSLContext(radio, { npcID = "hattie" })
        local pickedWeak = catalog.Select("test.medium.greeting", ctxWeak, "seed1")
        T.equal(pickedWeak and pickedWeak.id, "radio_weak", "selects most specific weak radio variant")

        local clearRadio = Channel.Resolve({ mode = "radio", signalQuality = "clear" })
        local ctxClear = Channel.ToDSLContext(clearRadio, { npcID = "hattie" })
        local pickedClear = catalog.Select("test.medium.greeting", ctxClear, "seed1")
        T.equal(pickedClear and pickedClear.id, "radio_any", "selects clear radio variant")

        local ctxLive = Channel.ToDSLContext(live, { npcID = "hattie" })
        local pickedLive = catalog.Select("test.medium.greeting", ctxLive, "seed1")
        T.equal(pickedLive and pickedLive.id, "in_person", "selects in_person variant")
    end)

    T.test("radio_busy_identity_reveal_updates_pending_choices_and_persists_on_landing", function()
        T.addPackagePaths()
        local nowBox = { t = 1000 }
        installMinimalUIStubs(nowBox)

        local Landing = require("PsychopatzCore/Conversation/PsychopatzActorConversationLanding")
        local KnowledgeClient = require("PsychopatzCore/Actors/PsychopatzActorKnowledgeClient")
        local Conversation = require("PsychopatzCore/UI/Conversation/PsychopatzConversation")

        -- Load real RadioOS window seam and keep a visible radio window during test
        require("PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSDevice")
        require("PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSWindow")
        local OS = PsychopatzCore.RadioOS
        local prevGetOpen = OS.GetOpenWindow
        OS.GetOpenWindow = function()
            return {
                _closed = false,
                presentationState = "visible",
                context = { powered = true },
                isVisible = function() return true end,
                visibleBodyRect = function() return { x = 100, y = 100, w = 220, h = 360 } end,
                pulseTransmit = function() end,
            }
        end

        local knownState = { nameKnown = false, knownName = nil, revision = 1 }
        local function buildTraderSpec()
            local ctx = {
                npcID = "trader_hattie",
                identityNameKnown = knownState.nameKnown,
                knownName = knownState.knownName,
                knowledge = {
                    actorID = "trader_hattie",
                    nameKnown = knownState.nameKnown,
                    knownName = knownState.knownName,
                    revision = knownState.revision,
                },
            }
            local landing = Landing.Build({
                context = ctx,
                mode = "radio",
                landingID = "landing",
                greetingFallback = "Who's on this frequency?",
                choices = function(liveCtx)
                    local list = {}
                    if liveCtx.identityNameKnown ~= true then
                        list[#list + 1] = {
                            id = "ask_name",
                            text = "What's your name?",
                            order = 10,
                            next = "landing",
                        }
                    else
                        list[#list + 1] = {
                            id = "ask_about",
                            text = "Tell me about yourself.",
                            order = 10,
                            next = "landing",
                        }
                    end
                    list[#list + 1] = {
                        id = "trade_here",
                        text = "Open trade",
                        when = { capability = "physicalTrade" },
                        order = 20,
                        next = "landing",
                    }
                    list[#list + 1] = {
                        id = "summon",
                        text = "Where are you?",
                        when = { capability = "remoteSummon" },
                        order = 30,
                        next = "landing",
                    }
                    list[#list + 1] = {
                        id = "goodbye",
                        text = "Out.",
                        close = true,
                        order = 99,
                    }
                    return list
                end,
            })
            return {
                npcID = "trader_hattie",
                mode = "radio",
                channelFreqKhz = 101.0,
                persistHistory = false,
                start = landing.start,
                nodes = landing.nodes,
                context = ctx,
                knowledge = ctx.knowledge,
                rebuildOnDirty = function()
                    return buildTraderSpec()
                end,
            }
        end

        KnowledgeClient.Store = {}
        local host = Conversation.OpenInline(buildTraderSpec())
        T.truthy(host ~= nil, "inline radio host opened")
        T.equal(Conversation.GetActiveHost("trader_hattie"), host, "GetActiveHost resolves inline radio host")
        T.equal(host:resolveSpeakerLabel(), "Stranger", "initial speaker label is Stranger")

        -- Finish initial greeting typing delay so landing choices appear
        nowBox.t = 1800
        host:tick(nowBox.t)
        local initialIDs = choiceIDsOf(host.choicesPart.choices)
        T.equal(contains(initialIDs, "ask_name"), true, "ask_name present before reveal")
        T.equal(contains(initialIDs, "trade_here"), false, "physicalTrade gated out on radio")
        T.equal(contains(initialIDs, "summon"), true, "remoteSummon allowed on radio")

        -- Server delivers async identity reply while setting session.busy = true
        host.session:queueMessage("npc", { text = "Okay Psycho, nice to meet you. I'm Hattie.", delayMs = 500 })
        T.equal(host.session.busy, true, "session is busy typing Hattie's reply")

        knownState.nameKnown = true
        knownState.knownName = "Hattie"
        knownState.revision = 2
        KnowledgeClient.ApplySnapshot({
            actorID = "trader_hattie",
            knowledge = {
                actorID = "trader_hattie",
                nameKnown = true,
                knownName = "Hattie",
                revision = 2,
            },
        })

        -- Host tick flushes dirty spec into pendingChoices without dropping them!
        host:tick(nowBox.t)
        T.equal(host:resolveSpeakerLabel(), "Hattie", "speaker label updated to Hattie")
        T.equal(host.session.busy, true, "still busy before typing delay expires")
        T.truthy(host.session.pendingChoices ~= nil, "pendingChoices queued while busy")

        -- Advance past typing delay: finishPending applies pendingChoices immediately
        nowBox.t = 2800
        host:tick(nowBox.t)
        T.equal(host.session.busy, false, "session no longer busy")
        local afterRevealIDs = choiceIDsOf(host.choicesPart.choices)
        T.equal(contains(afterRevealIDs, "ask_name"), false, "ask_name removed right after reveal")
        T.equal(contains(afterRevealIDs, "ask_about"), true, "ask_about replaced ask_name")

        -- Simulate clicking another choice returning to landing: stale choice must NEVER resurrect
        host.session:enterNode("landing", true)
        local reenterIDs = choiceIDsOf(host.choicesPart.choices)
        T.equal(contains(reenterIDs, "ask_name"), false, "ask_name stays gone on re-entering landing")
        T.equal(contains(reenterIDs, "ask_about"), true, "ask_about persists on re-entering landing")

        -- Diagnostics snapshot reports clean state
        local diag = host:getDiagnostics()
        T.equal(diag.surface, "inline_radio", "diag surface")
        T.equal(diag.medium, "radio", "diag medium")
        T.equal(diag.isRemote, true, "diag isRemote")
        T.equal(diag.knowledgeRevision, 2, "diag knowledgeRevision")
        T.equal(contains(diag.activeChoiceIDs, "ask_about"), true, "diag activeChoiceIDs")
        T.equal(contains(diag.activeChoiceIDs, "ask_name"), false, "diag omits ask_name")

        Conversation.CloseInline("test_done")
        OS.GetOpenWindow = prevGetOpen
        T.equal(Conversation.GetActiveHost("trader_hattie"), nil, "host unregistered on close")
    end)

    T.test("core_host_has_no_hardcoded_role_labels_and_unifies_full_and_world_inline", function()
        T.addPackagePaths()
        local nowBox = { t = 5000 }
        installMinimalUIStubs(nowBox)
        local Conversation = require("PsychopatzCore/UI/Conversation/PsychopatzConversation")
        local KnowledgeClient = require("PsychopatzCore/Actors/PsychopatzActorKnowledgeClient")

        -- Without formatSpeakerLabel, unknown name stays "Stranger" even with role="guard"
        local worldHost = Conversation.OpenInline({
            npcID = "guard_01",
            role = "guard",
            mode = "in_person",
            persistHistory = false,
            knowledge = { actorID = "guard_01", nameKnown = false, roleKnown = true },
            context = { role = "guard", roleKnown = true },
            start = "landing",
            nodes = { landing = { choices = { { id = "hi", text = "Hi" } } } },
        })
        T.equal(worldHost.surface, "inline_world", "world inline surface profile")
        T.equal(worldHost:resolveSpeakerLabel(), "Stranger", "no hardcoded guard role label in Core")
        T.equal(Conversation.GetActiveHost("guard_01"), worldHost, "GetActiveHost resolves world inline")

        -- Domain callback supplies formatted label when provided
        worldHost.spec.formatSpeakerLabel = function(_, know)
            if know and know.nameKnown == true and know.knownName then
                return know.knownName
            end
            return know and know.roleKnown and "Stranger | Sentry" or "Stranger"
        end
        T.equal(worldHost:resolveSpeakerLabel(), "Stranger | Sentry", "domain formatSpeakerLabel respected")

        -- Group actor lookup matches secondary member IDs
        worldHost.spec.groupActorIDs = { guard_02 = true }
        T.equal(Conversation.GetActiveHost("guard_02"), worldHost, "groupActorIDs resolves active host")

        -- ApplySnapshot marks matching host dirty
        KnowledgeClient.ApplySnapshot({
            actorID = "guard_01",
            knowledge = { actorID = "guard_01", nameKnown = true, knownName = "Marco", revision = 3 },
        })
        T.equal(worldHost._dirty, true, "ApplySnapshot marks host dirty")
        T.equal(worldHost:resolveSpeakerLabel(), "Marco", "knownName updates label")

        Conversation.CloseInline("test_done")
    end)
end)

return T.finish("social_conversation.unified_conversation_host_and_channel")
