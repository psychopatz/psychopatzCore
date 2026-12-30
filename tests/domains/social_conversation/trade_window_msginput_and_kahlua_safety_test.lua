-- Regression tests for Kahlua2 pattern safety (zero %1..%9 backrefs in patterns),
-- TradeWindow MsgInput + Autocomplete + Enter/Tab/SEND error recovery, and
-- PsychopatzSocialInquiry natural Knox Country prose + Core follow-up provider.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("social_conversation.trade_window_msginput_and_kahlua_safety", function()
    T.test("kahlua2_elongation_and_nlu_pipeline_safety", function()
        T.addPackagePaths()
        local NLP = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticEnglishNLP")
        local Normalizer = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticNormalizer")
        local PragmaticRoles = require("PsychopatzCore/ConvoEngine/NLU/Social/PragmaticRoles")
        local Reranker = require("PsychopatzCore/ConvoEngine/NLU/DialogueStateReranker")

        -- 1. Pure byte-loop HasElongation & CollapseElongation
        T.equal(NLP.HasElongation("heyyyyy"), true, "detects 3+ repeated alpha run")
        T.equal(NLP.HasElongation("fooollow"), true, "detects middle repeated alpha run")
        T.equal(NLP.HasElongation("good"), false, "double letters are not elongation")
        T.equal(NLP.HasElongation("1111"), false, "digits are not alpha elongation")
        T.equal(NLP.HasElongation("hi"), false, "short words are not elongation")

        local c1, ch1 = NLP.CollapseElongation("heyyyyy")
        T.equal(c1, "hey", "heyyyyy collapses to hey")
        T.equal(ch1, true, "heyyyyy marked collapsed")

        local c2, ch2 = NLP.CollapseElongation("fooollow")
        T.equal(c2, "follow", "fooollow preserves double-l -> follow")
        T.equal(ch2, true, "fooollow marked collapsed")

        local c3, ch3 = NLP.CollapseElongation("baaad")
        T.equal(c3, "bad", "baaad collapses to bad")
        T.equal(ch3, true, "baaad marked collapsed")

        local c4, ch4 = NLP.CollapseElongation("need")
        T.equal(c4, "need", "valid double-letter word preserved")
        T.equal(ch4, false, "valid double-letter word unchanged")

        -- 2. End-to-end Normalizer, PragmaticRoles, and Reranker with elongated input
        local norm = Normalizer.Normalize("heyyyyy whaaats your name plssss", {})
        T.truthy(type(norm) == "table" and type(norm.normalizedText) == "string",
            "Normalizer handles elongated sentence cleanly")
        T.contains(norm.normalizedText, "hey", "Normalizer collapses heyyyyy")

        local roles = PragmaticRoles.Analyze("heyyyyy, plsssss don't shoot me")
        T.truthy(type(roles) == "table", "PragmaticRoles handles elongated input cleanly")

        local reranked = Reranker.Rerank({
            { ir = { intent = "GREET", confidence = 0.7 }, score = 0.7 },
        }, "heyyyyy, fooollow me", {})
        T.truthy(type(reranked) == "table", "DialogueStateReranker handles elongated input cleanly")
    end)

    T.test("trade_window_msginput_autocomplete_enter_tab_and_pending_recovery", function()
        T.addPackagePaths()
        local function makeDerivableBase()
            local cls = {}
            cls.__index = cls
            function cls:derive(name)
                local sub = { Type = name }
                sub.__index = sub
                setmetatable(sub, { __index = self })
                return sub
            end
            function cls:new(x, y, w, h)
                local o = { x = x or 0, y = y or 0, width = w or 100, height = h or 24, children = {} }
                setmetatable(o, { __index = self })
                return o
            end
            function cls:initialise() end
            function cls:instantiate() end
            function cls:addChild(c) self.children[#self.children + 1] = c end
            function cls:setVisible(v) self.visible = v end
            function cls:getIsVisible() return self.visible ~= false end
            return cls
        end
        _G.ISUIElement = _G.ISUIElement or makeDerivableBase()
        _G.ISPanel = _G.ISPanel or _G.ISUIElement:derive("ISPanel")
        _G.ISButton = _G.ISButton or _G.ISUIElement:derive("ISButton")
        _G.ISTextEntryBox = _G.ISTextEntryBox or _G.ISUIElement:derive("ISTextEntryBox")
        _G.ISCollapsableWindow = _G.ISCollapsableWindow or _G.ISUIElement:derive("ISCollapsableWindow")
        _G.ISScrollingListBox = _G.ISScrollingListBox or _G.ISUIElement:derive("ISScrollingListBox")
        _G.ISLabel = _G.ISLabel or _G.ISUIElement:derive("ISLabel")
        _G.ISComboBox = _G.ISComboBox or _G.ISUIElement:derive("ISComboBox")
        _G.ISTickBox = _G.ISTickBox or _G.ISUIElement:derive("ISTickBox")
        _G.ISModalDialog = _G.ISModalDialog or _G.ISUIElement:derive("ISModalDialog")
        _G.ISImage = _G.ISImage or _G.ISUIElement:derive("ISImage")
        _G.ISPanelJoypad = _G.ISPanelJoypad or _G.ISUIElement:derive("ISPanelJoypad")
        _G.ISResizableButton = _G.ISResizableButton or _G.ISUIElement:derive("ISResizableButton")
        _G.ISResizeableButton = _G.ISResizableButton
        _G.UIFont = _G.UIFont or { Small = 1, Medium = 2, Large = 3 }
        package.loaded["ISUI/ISUIElement"] = _G.ISUIElement
        package.loaded["ISUI/ISButton"] = _G.ISButton
        package.loaded["ISUI/ISTextEntryBox"] = _G.ISTextEntryBox
        package.loaded["ISUI/ISPanel"] = _G.ISPanel
        package.loaded["ISUI/ISPanelJoypad"] = _G.ISPanelJoypad
        package.loaded["ISUI/ISCollapsableWindow"] = _G.ISCollapsableWindow
        package.loaded["ISUI/ISScrollingListBox"] = _G.ISScrollingListBox
        package.loaded["ISUI/ISLabel"] = _G.ISLabel
        package.loaded["ISUI/ISComboBox"] = _G.ISComboBox
        package.loaded["ISUI/ISTickBox"] = _G.ISTickBox
        package.loaded["ISUI/ISModalDialog"] = _G.ISModalDialog
        package.loaded["ISUI/ISImage"] = _G.ISImage
        -- Provide a clean PZ vanilla ISUI/* loader strictly for engine UI base classes
        local prevLoadersLen = #package.loaders
        package.loaders[prevLoadersLen + 1] = function(modName)
            if type(modName) == "string" and string.sub(modName, 1, 5) == "ISUI/" then
                return function()
                    local short = string.sub(modName, 6)
                    local cls = _G[short] or _G.ISUIElement:derive(short)
                    _G[short] = cls
                    return cls
                end
            end
            return nil
        end
        require("PsychopatzCore/Settings/PsychopatzSettings")
        local Autocomplete = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticAutocomplete")
        local SocialNLU = require("PsychopatzCore/ConvoEngine/NLU/Social/PsychopatzSocialNLU")
        require("PsychopatzCore/UI/Conversation/PsychopatzConversationText")
        local ActorInput = require("PsychopatzCore/UI/Conversation/PsychopatzActorConversationInput")
        if type(SocialNLU.Register) == "function" then SocialNLU.Register() end

        -- 1. ActorConversationInput MUST reset actorConversationPending even when service:Submit throws!
        local rejectReasons = {}
        local shouldThrow = true
        local submittedTexts = {}
        local mockService = {
            Submit = function(_, value)
                if shouldThrow then
                    error("simulated_parser_crash")
                end
                submittedTexts[#submittedTexts + 1] = value
                return {
                    accepted = true,
                    responses = { { text = "Got plenty of canned goods today." } },
                }
            end,
        }
        local appended = {}
        local queued = {}
        local view = {
            closed = false,
            closing = false,
            session = {
                busy = false,
                append = function(_, speaker, payload)
                    appended[#appended + 1] = { speaker = speaker, payload = payload }
                    return true
                end,
                queueMessage = function(_, speaker, payload)
                    queued[#queued + 1] = { speaker = speaker, payload = payload }
                    return true
                end,
            },
            spec = {
                context = { npcName = "Dale" },
                actorConversation = {
                    createService = function() return mockService end,
                    onRejected = function(_, _val, reason)
                        rejectReasons[#rejectReasons + 1] = tostring(reason or "")
                    end,
                },
            },
        }

        local ok1, err1 = ActorInput.Submit(view, "heyyyyy what do you sell")
        T.equal(ok1, false, "simulated service error returns false instead of propagating crash")
        T.contains(tostring(err1), "simulated_parser_crash", "error reason surfaced cleanly")
        T.equal(view.session.actorConversationPending, nil,
            "actorConversationPending MUST reset to nil after exception so SEND never deadlocks")
        T.equal(#rejectReasons, 1, "onRejected invoked on service error")

        shouldThrow = false
        local ok2 = ActorInput.Submit(view, "what do you sell")
        T.equal(ok2, true, "subsequent submit succeeds immediately after recovery")
        T.equal(view.session.actorConversationPending, nil, "pending cleared on success")
        T.equal(#submittedTexts, 1, "recovered utterance reached service")
        T.equal(#queued, 1, "NPC reply queued cleanly")

        -- 2. Autocomplete handles elongated inputs with 0 errors
        for _, probe in ipairs({ "heyyyyy", "whaaats your name", "plssss" }) do
            local items = Autocomplete.Suggest(probe, { limit = 4 })
            T.truthy(type(items) == "table", "Autocomplete.Suggest returns table for: " .. probe)
        end

        -- 3. Headless Sidebar.TickHost + MsgInput refreshControls busy/pending recovery + Tab accept
        local prevKeyboard = _G.Keyboard
        _G.Keyboard = { KEY_TAB = 15, KEY_ESCAPE = 1, isKeyDown = function() return false end }

        local function makeWidget()
            local w = { visible = true, enabled = true, text = "", title = "", editable = true, width = 260, height = 26 }
            function w:setVisible(v) self.visible = v end
            function w:getIsVisible() return self.visible end
            function w:setEnable(v) self.enabled = v end
            function w:setEditable(v) self.editable = v end
            function w:setText(t) self.text = tostring(t or "") end
            function w:getText() return self.text end
            function w:getInternalText() return self.text end
            function w:setTitle(t) self.title = tostring(t or "") end
            function w:setTooltip(t) self.tooltip = t end
            function w:setCursorPos(p) self.cursorPos = p end
            function w:focus() self.focused = true end
            function w:unfocus() self.focused = false end
            function w:getWidth() return self.width end
            function w:getHeight() return self.height end
            function w:setWidth(v) self.width = v end
            function w:setHeight(v) self.height = v end
            function w:setX(v) self.x = v end
            function w:setY(v) self.y = v end
            return w
        end

        local UI = PsychopatzCore.UI or {}
        PsychopatzCore.UI = UI
        UI.TradeWindow = UI.TradeWindow or { Internal = {} }
        UI.Layout = UI.Layout or { SetBounds = function() end, Ellipsize = function(s) return s end }
        local prevCreateBtn = UI.CreateButton
        local prevCreateEntry = UI.CreateTextEntry
        UI.CreateButton = function(_, opts)
            local b = makeWidget()
            b.id = opts and opts.id
            b.title = opts and opts.title or ""
            b.onclick = opts and opts.onclick
            b.target = opts and opts.target
            return b
        end
        UI.CreateTextEntry = function(_, opts)
            local e = makeWidget()
            e.tooltip = opts and opts.tooltip
            return e
        end

        -- Stub minimal MsgInput part wired through real Autocomplete + Controls + Interaction + Sidebar.TickHost
        local origMsgPart = _G.PsychopatzConversationPart
        _G.PsychopatzConversationPart = _G.PsychopatzConversationPart or {
            derive = function(_, _name) return {} end,
            new = function(_, x, y, w, h, opts) return { x = x, y = y, width = w, height = h, options = opts or {} } end,
        }
        local MsgInput = require("PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationMsgInput")
        require("PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationMsgInput_Controls")
        require("PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationMsgInput_Interaction")
        require("PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationMsgInput_Autocomplete")
        local Sidebar = require("PsychopatzCore/UI/Trading/PsychopatzTradeWindow_Sidebar")

        local submittedViaInput = {}
        local host = {
            closed = false,
            spec = { npcID = "tr_1", npcName = "Dale", context = { npcName = "Dale" } },
            session = { busy = false, actorConversationPending = nil, update = function() end },
            historyPart = { messages = {}, typingSpeaker = nil },
            submitText = function(_, txt)
                submittedViaInput[#submittedViaInput + 1] = txt
                return true
            end,
        }
        local win = {
            npcId = "tr_1",
            npcDisplayName = "Dale",
            conversationHost = host,
            onTradeChatSubmit = function(selfWin, rawText)
                return selfWin.conversationHost:submitText(rawText)
            end,
        }
        local part = makeWidget()
        setmetatable(part, { __index = MsgInput })
        part.options = { enableAutocomplete = true, sendTitle = "SEND" }
        part.submitOnEnter = true
        part.multiline = false
        part.owner = {
            spec = host.spec,
            session = host.session,
            isConversationInteractive = function()
                if win._socialCloseAtMs ~= nil then return false end
                if host.closed == true then return false end
                if host.session.busy == true or host.session.actorConversationPending == true then return false end
                return true
            end,
        }
        part.getStateCallback = function()
            local inter = part.owner.isConversationInteractive()
            return {
                enabled = inter,
                visible = true,
                quickReplies = {},
                statusText = inter and "" or (win._socialCloseAtMs and "Trader cut you off - closing..." or "Trader is replying..."),
            }
        end
        part.submit = function(_, txt)
            return win:onTradeChatSubmit(txt)
        end
        part.refreshTheme = function() return false end
        part.updateModeButtonStyles = function() end
        part.updateToggleButton = function() end
        part.refreshOpacity = function() end
        part.onPartResize = function() end
        part.resizeForText = function() end
        part.onTextChanged = function(selfPart) selfPart:refreshAutocomplete() end

        MsgInput.Internal.createTextEntry(part, part.options)
        MsgInput.Internal.createActionButtons(part, part.options)
        win.msgInputPart = part

        -- Verify broken ac.Suggest does NOT crash onTextChange / refreshAutocomplete
        local origSuggest = Autocomplete.Suggest
        Autocomplete.Suggest = function() error("simulated_autocomplete_boom") end
        part.entry:setText("heyyyyy")
        local okTyping = pcall(part.entry.onTextChange)
        T.equal(okTyping, true, "refreshAutocomplete catches errors via pcall without breaking typing")
        Autocomplete.Suggest = origSuggest

        -- Verify Tab accept via entry.onOtherKey accepts top autocomplete chip
        part._autocompleteItems = { { label = "What do you sell?", replacement = "What do you sell?" } }
        part.entry.onOtherKey(15)
        T.equal(part.entry:getText(), "What do you sell?", "KEY_TAB on entry accepts top autocomplete chip")

        -- Verify Enter submits and clears input
        part.entry.onCommandEntered()
        T.equal(#submittedViaInput, 1, "Enter submits trade chat message")
        T.equal(submittedViaInput[1], "What do you sell?", "submitted text matches accepted chip")
        T.equal(part.entry:getText(), "", "entry cleared after Enter submit")

        -- Verify Sidebar.TickHost tracks busy -> idle transitions and re-enables SEND!
        host.session.busy = true
        Sidebar.TickHost(win)
        T.equal(part.sendButton.enabled, false, "SEND disabled while trader is busy")
        T.equal(part.statusText, "Trader is replying...", "busy status hint surfaced cleanly")

        host.session.busy = false
        Sidebar.TickHost(win)
        T.equal(part.sendButton.enabled, true, "SEND immediately re-enabled when trader reply finishes")
        T.equal(part.statusText, "", "status hint cleared once interactive again")

        -- Cleanup globals
        table.remove(package.loaders, prevLoadersLen + 1)
        _G.Keyboard = prevKeyboard
        _G.PsychopatzConversationPart = origMsgPart
        UI.CreateButton = prevCreateBtn
        UI.CreateTextEntry = prevCreateEntry
    end)

    T.test("social_inquiry_natural_prose_group_checkin_and_core_followup_provider", function()
        T.addPackagePaths()
        local Inquiry = require("PsychopatzCore/Actors/PsychopatzSocialInquiry")
        local CoreSocialInquiry = require("PsychopatzCore/ConvoEngine/Topics/CoreSocialInquiry")
        local TopicRegistry = require("PsychopatzCore/ConvoEngine/TopicRegistry")

        CoreSocialInquiry.Register()
        local prov = TopicRegistry.ShortcutProviders:Get("core.social_inquiry.followups")
        T.truthy(prov ~= nil,
            "CoreSocialInquiry registers core.social_inquiry.followups shortcut provider")

        local speaker = {
            actorId = "npc_sp",
            displayName = "Sarah Cole",
            social = {
                relationships = {
                    npc_p1 = { approval = 40, respect = 30, familiarity = 60, state = "friend" },
                    npc_p2 = { approval = -30, respect = -10, familiarity = 40, state = "rival" },
                },
            },
        }
        local roster = {
            { actorId = "npc_p1", displayName = "Dale Mercer", roleID = "guard", roleLabel = "Companion" },
            { actorId = "npc_p2", displayName = "Marge Bell", roleID = "medic", roleLabel = "Companion" },
            { actorId = "npc_p3", displayName = "Hal Vance", roleID = "scout", roleLabel = "Companion" },
            { actorId = "npc_p4", displayName = "Otis Grant", roleID = "scavenger", roleLabel = "Companion" },
        }

        local res = Inquiry.Evaluate(speaker, {
            aspect = "roster",
            roster = roster,
            relationship = { familiarity = 50, approval = 30, stance = "warm" },
        })
        T.truthy(type(res.responseText) == "string" and #res.responseText > 10, "roster returns natural text")
        T.falsy(string.find(res.responseText, "(companion)", 1, true),
            "roster must never emit robotic '(companion)' parentheticals")
        T.falsy(string.find(res.responseText, "plus 1 more", 1, true),
            "roster must never emit robotic 'plus N more'")
        T.contains(res.responseText, "Dale", "roster names peer naturally")

        local chk = Inquiry.Evaluate(speaker, {
            aspect = "group_checkin",
            roster = roster,
            relationship = { familiarity = 50, approval = 30, stance = "warm" },
        })
        T.truthy(type(chk.responseText) == "string" and #chk.responseText > 10, "group_checkin returns bond-grounded text")
        T.contains(chk.responseText, "Dale", "group_checkin highlights close bond")
        T.contains(chk.responseText, "Marge", "group_checkin highlights friction bond")

        -- Follow-up provider emits 1st-person chips + ui_utility backout
        local ctx = { discoveredPeers = res.peers }
        T.equal(prov.matches(ctx), true, "follow-up provider activates once peers discovered")
        local chips = prov.collect(ctx)
        T.truthy(#chips >= 1, "follow-up provider returns peer chips")
        T.contains(chips[1].label, "Tell me about ", "peer chip uses 1st-person label")

        ctx.activeInquiryPeer = res.peers[1]
        local detailChips = prov.collect(ctx)
        local sawBackUtility = false
        for i = 1, #detailChips do
            if detailChips[i].id == "core.social_inquiry.back" and detailChips[i].kind == "ui_utility" then
                sawBackUtility = true
            end
        end
        T.equal(sawBackUtility, true, "active peer follow-ups include ui_utility Back to topics")
    end)
end)

T.finish("social_conversation.trade_window_msginput_and_kahlua_safety")
