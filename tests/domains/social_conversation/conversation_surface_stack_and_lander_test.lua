local kernel = require "tools.test_kernel.lua.kernel"
local T = kernel.forMod("PsychopatzCore")

T.addPackagePaths()

local function stubMinimalEnv()
    getTimeInMillis = function() return 1000 end
    getSpecificPlayer = function()
        return { getUsername = function() return "Psycho" end }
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
    for _, name in ipairs({
        "ISPanel", "ISButton", "ISTextEntryBox", "ISCollapsableWindow",
        "ISUIElement", "ISScrollingListBox", "ISComboBox", "ISTickBox",
        "ISToolTip", "ISModalDialog", "ISLabel", "ISSliderPanel",
        "ISRichTextPanel", "ISPanelJoypad", "ISTabPanel",
        "ISResizeableButton", "ISResizeWidget", "ISImage",
        "ISProgressBar", "ISUI3DModel",
    }) do
        package.preload["ISUI/" .. name] = function()
            _G[name] = _G[name] or ISPanel:derive(name)
            return _G[name]
        end
    end
    ISResizableButton = ISResizableButton or ISPanel:derive("ISResizableButton")
end

stubMinimalEnv()

local Session = require "PsychopatzCore/UI/Conversation/PsychopatzConversationSession"
local TopicRegistry = require "PsychopatzCore/ConvoEngine/TopicRegistry"
local DialogueStories = require "PsychopatzCore/ConvoEngine/DialogueStories"
local RepeatHistory = require "PsychopatzCore/Conversation/PsychopatzConversationRepeatHistory"

local function makeMockViewAndSession(specOverrides)
    local presented = {}
    local logged = {}
    local closedReason = nil
    local rootOverlayCalled = 0

    local spec = {
        namespace = "TestMod",
        npcID = "npc_rodolfo",
        characterUUID = "player_1",
        persistHistory = false,
        start = "greeting",
        context = {},
        choicePresentation = function(_view, authored)
            rootOverlayCalled = rootOverlayCalled + 1
            local out = {}
            for i = 1, #authored do out[#out + 1] = authored[i] end
            out[#out + 1] = { id = "overlay_whats_up", text = "What's up?", surface = "root" }
            out[#out + 1] = { id = "overlay_orders", text = "I need you to do something...", surface = "root" }
            return out
        end,
        nodes = {
            greeting = {
                npc = "Hey there.",
                choices = {
                    { id = "story_bond_checkin", text = "How are you holding up, really?", surface = "root" },
                    { id = "disband", text = "I think it's time we went our separate ways.", surface = "root" },
                    { id = "goodbye", text = "Stay safe until next time.", surface = "root" },
                },
            },
            menu = {
                choices = {
                    { id = "story_bond_checkin", text = "How are you holding up, really?", surface = "root" },
                    { id = "disband", text = "I think it's time we went our separate ways.", surface = "root" },
                    { id = "goodbye", text = "Stay safe until next time.", surface = "root" },
                },
            },
        },
    }
    for k, v in pairs(specOverrides or {}) do spec[k] = v end

    local view = {
        spec = spec,
        historyPart = {
            messages = logged,
            setMessages = function() end,
            addMessage = function(_, msg) logged[#logged + 1] = msg end,
            append = function(_, msg) logged[#logged + 1] = msg end,
            setTyping = function() end,
        },
        choicesPart = {
            setChoices = function(_, rows) presented = rows end,
        },
        close = function(_, reason) closedReason = reason end,
    }
    local session = Session.New(view, spec)
    view.session = session
    session:enterNode("greeting", true)

    return {
        view = view,
        session = session,
        getPresented = function() return presented end,
        getLogged = function() return logged end,
        getClosedReason = function() return closedReason end,
        getOverlayCalls = function() return rootOverlayCalled end,
    }
end

local function assertNoRootBleed(rows, label)
    for i = 1, #rows do
        local r = rows[i]
        local src = type(r.source) == "table" and r.source or nil
        local isRoot = r.surface == "root"
            or (src and src.surface == "root")
            or r.id == "overlay_whats_up"
            or r.id == "overlay_orders"
            or r.id == "story_bond_checkin"
            or r.id == "goodbye"
        T.equal(isRoot, false, tostring(label) .. ": root choice leaked into branch (" .. tostring(r.id) .. ")")
    end
end

T.suite("social_conversation.surface_stack_and_lander", function()
    T.test("openConfirmBranch_isolates_banish_with_zero_bleed", function()
        local env = makeMockViewAndSession()
        local session = env.session

        T.equal(session:getSurfaceSummary().mode, "root", "starts on root lander")
        T.equal(#env.getPresented(), 5, "root lander includes 3 authored + 2 overlay choices")

        local confirmed = false
        local exitedReason = nil
        session:openConfirmBranch({
            id = "departure_confirm",
            owner = "ProjectHoomans",
            returnNode = "menu",
            confirm = {
                id = "disband_confirm",
                text = "I'm sure. Pack your things and go.",
                utterance = "I'm sure. Pack your things and go.",
                aliases = { "pack your things", "leave" },
                variant = "danger",
                action = function() confirmed = true end,
            },
            cancelID = "disband_cancel",
            cancelLabel = "Forget I said that. Stay with us.",
            cancelLog = true,
            onExit = function(_, reason) exitedReason = reason end,
        })

        local rows = env.getPresented()
        T.equal(session:getSurfaceSummary().mode, "branch", "confirm enters branch mode")
        T.equal(session:getSurfaceSummary().depth, 1, "surface depth is 1")
        T.equal(#rows, 2, "Banish confirm branch shows ONLY confirm + cancel")
        T.equal(rows[1].id, "disband_confirm", "row 1 is confirm")
        T.equal(rows[2].id, "disband_cancel", "row 2 is cancel")
        T.equal(rows[2].isBackout, true, "cancel button is canonical backout")
        T.equal(rows[2].log, true, "custom cancelLog logs spoken cancel line")
        assertNoRootBleed(rows, "departure_confirm")

        session:selectChoice(rows[2])
        T.equal(confirmed, false, "cancel does not confirm")
        T.equal(exitedReason, "backout", "onExit fired with backout")
        T.equal(session:getSurfaceSummary().mode, "root", "returns to root lander")
        T.equal(session:getSurfaceSummary().depth, 0, "surface stack empty")
        T.equal(#env.getPresented(), 5, "root lander choices restored")
    end)

    T.test("mandatory_crossroads_no_backout_and_abandon_failsafe", function()
        local env = makeMockViewAndSession()
        local session = env.session

        local refuseCount = 0
        local payCount = 0
        local abandonMeta = nil

        session:pushBranch({
            id = "looter_toll",
            kind = "crossroads",
            mandatory = true,
            allowBack = false,
            defaultChoiceID = "refuse",
            choices = {
                {
                    id = "pay",
                    text = "Fine, take the supplies.",
                    action = function() payCount = payCount + 1 end,
                },
                {
                    id = "refuse",
                    text = "Not a chance.",
                    action = function(_, _, _, meta)
                        refuseCount = refuseCount + 1
                        abandonMeta = meta
                    end,
                },
            },
        })

        local rows = env.getPresented()
        T.equal(#rows, 2, "crossroads must NOT append a Back to topics button")
        for i = 1, #rows do
            T.equal(rows[i].isBackout == true, false, "crossroads has zero backout buttons")
        end
        assertNoRootBleed(rows, "looter_toll")

        local fired = session:resolveAbandon("escape")
        T.equal(fired, true, "resolveAbandon fires defaultChoiceID once")
        T.equal(refuseCount, 1, "default refuse executed")
        T.equal(payCount, 0, "pay not executed")
        T.equal(type(abandonMeta) == "table" and abandonMeta.abandoned == true, true, "abandon metadata passed")
        T.equal(abandonMeta and abandonMeta.reason, "escape", "abandon reason passed")

        T.equal(session:resolveAbandon("close"), false, "resolveAbandon does not double-fire")
        T.equal(refuseCount, 1, "refuse count unchanged")

        session:pushBranch({
            id = "looter_toll_2",
            kind = "crossroads",
            mandatory = true,
            allowBack = false,
            defaultChoiceID = "refuse",
            choices = {
                {
                    id = "pay",
                    text = "Fine, take the supplies.",
                    action = function() payCount = payCount + 1 end,
                },
                {
                    id = "refuse",
                    text = "Not a chance.",
                    action = function() refuseCount = refuseCount + 1 end,
                },
            },
        })
        session:selectChoice(env.getPresented()[1])
        T.equal(payCount, 1, "normal pay executed")
        T.equal(session:resolveAbandon("close"), false, "resolved branch never fires abandon failsafe")
        T.equal(refuseCount, 1, "refuse did not fire after normal choice")
    end)

    T.test("jumpBranch_replaces_active_branch_with_zero_bleed", function()
        local env = makeMockViewAndSession()
        local session = env.session
        local branchAExited = false

        session:pushBranch({
            id = "branch_a",
            onExit = function() branchAExited = true end,
            choices = {
                {
                    id = "escalate",
                    text = "Let's settle this another way.",
                    jumpBranch = {
                        id = "branch_b",
                        choices = {
                            { id = "duel", text = "Draw your weapon." },
                        },
                    },
                },
            },
        })

        session:selectChoice(env.getPresented()[1])
        T.equal(branchAExited, true, "Branch A onExit fired on jump")
        local summary = session:getSurfaceSummary()
        T.equal(summary.mode, "branch", "remains in branch mode")
        T.equal(summary.branchID, "branch_b", "jumped to branch_b")
        T.equal(summary.depth, 1, "replaceBranch keeps depth at 1")
        local rows = env.getPresented()
        T.equal(#rows, 2, "Branch B has its choice + canonical Back to topics")
        T.equal(rows[1].id, "duel", "row 1 is duel")
        T.equal(rows[2].isBackout, true, "row 2 is backout")
        T.equal(rows[2].text, "Back to topics", "canonical back label")
        assertNoRootBleed(rows, "branch_b")
    end)

    T.test("matchPresentedInput_matches_typed_inputbox_text_to_active_branch", function()
        local env = makeMockViewAndSession()
        local session = env.session

        session:openConfirmBranch({
            id = "departure_confirm",
            confirm = {
                id = "disband_confirm",
                text = "I'm sure. Pack your things and go.",
                utterance = "I'm sure. Pack your things and go.",
                aliases = { "pack your things", "get out" },
            },
            cancelID = "disband_cancel",
            cancelLabel = "Forget I said that. Stay with us.",
            cancelLog = true,
        })

        local m1 = session:matchPresentedInput("pack your things")
        T.equal(m1 and m1.id, "disband_confirm", "matches confirm alias from InputBox")

        local m2 = session:matchPresentedInput("Forget I said that")
        T.equal(m2 and m2.id, "disband_cancel", "matches custom cancel button from InputBox")
    end)

    T.test("topic_registry_roles_excludeRoles_and_modes_lander_schema", function()
        local owner = "TestSurfaceLander"
        TopicRegistry.UnregisterByOwner(owner)

        TopicRegistry.Register({
            id = "test.lander.colonist_in_person",
            owner = owner,
            roles = { "colonist", "companion" },
            excludeRoles = { "hostile" },
            modes = { "in_person" },
            choice = { id = "disband", label = "Separate ways", order = 10, noDefaultResponse = true },
        })
        TopicRegistry.Register({
            id = "test.lander.social_both",
            owner = owner,
            excludeRoles = { "hostile", "trader" },
            modes = { "in_person", "radio" },
            choice = { id = "road_news", label = "Road news", order = 20, noDefaultResponse = true },
        })
        TopicRegistry.Register({
            id = "test.lander.hostile_only",
            owner = owner,
            roles = { "hostile" },
            modes = { "in_person", "radio" },
            choice = { id = "ceasefire", label = "Hold fire", order = 5, noDefaultResponse = true },
        })

        local colonistInPerson = TopicRegistry.BuildChoices(owner, { recruited = true, mode = "in_person" })
        T.equal(#colonistInPerson, 2, "colonist in_person sees disband + road_news")
        T.equal(colonistInPerson[1].id, "disband", "first choice is disband")
        T.equal(colonistInPerson[1].surface, "root", "tagged as root surface")
        T.equal(colonistInPerson[2].id, "road_news", "second choice is road_news")

        local colonistRadio = TopicRegistry.BuildChoices(owner, { recruited = true, isRadio = true })
        T.equal(#colonistRadio, 1, "in_person-only choice excluded on radio")
        T.equal(colonistRadio[1].id, "road_news", "radio keeps radio-enabled choice")

        local traderInPerson = TopicRegistry.BuildChoices(owner, { isTrader = true, mode = "in_person" })
        T.equal(#traderInPerson, 0, "trader excludes non-trader specs")

        local hostileRadio = TopicRegistry.BuildChoices(owner, { hostile = true, mode = "radio" })
        T.equal(#hostileRadio, 1, "hostile radio sees ceasefire")
        T.equal(hostileRadio[1].id, "ceasefire", "ceasefire shown for hostile")

        TopicRegistry.UnregisterByOwner(owner)
    end)

    T.test("dialogue_stories_open_in_session_isolated_from_choicePresentation", function()
        local env = makeMockViewAndSession()
        local session = env.session

        DialogueStories.Define({
            id = "test.surface.isolated_story",
            topic = "bond_checkin",
            opening = { { text = "How are we holding up?" } },
            choices = {
                {
                    id = "warm",
                    label = "We're doing alright.",
                    say = "We're doing alright.",
                    replies = { { id = "warm_reply", text = "Good to hear.", done = true } },
                },
            },
        })
        local ok = DialogueStories.OpenInSession(session, "test.surface.isolated_story", {
            actorID = "npc_rodolfo",
            approval = 25,
            familiarity = 30,
        }, {
            returnNode = "menu",
            allowBackout = true,
        })
        T.equal(ok, true, "story opened")
        local rows = env.getPresented()
        T.equal(session:getSurfaceSummary().mode, "branch", "story enters exclusive branch")
        T.equal(#rows, 2, "Story branch has story choice + Back to topics")
        T.equal(rows[#rows].isBackout, true, "backout appended last by Core")
        T.equal(rows[#rows].text, "Back to topics", "canonical back label")
        assertNoRootBleed(rows, "DialogueStories")
    end)

    T.test("repeatPolicy_auto_commits_on_selectChoice_and_marks_lander_dirty", function()
        T.addPackagePaths()
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Conversation = PsychopatzCore.Conversation or {}
        PsychopatzCore.Conversation.RepeatHistory = RepeatHistory
        RepeatHistory.Reset()

        local refreshCount = 0
        local env = makeMockViewAndSession({
            onRefreshLander = function()
                refreshCount = refreshCount + 1
            end,
        })
        local session = env.session
        session.context = {
            npcID = "npc_rodolfo",
            characterUUID = "player_1",
            worldAgeHours = 100,
        }

        local policy = { scope = "pair", oncePerDay = true, subjectID = "test:weather_check" }
        T.equal(RepeatHistory.Check(policy.subjectID, policy, session.context), true, "allowed before asking")

        session:setChoices({
            {
                id = "ask_weather",
                text = "How's the weather looking?",
                repeatPolicy = policy,
                next = "menu",
            },
        })
        session:selectChoice(env.getPresented()[1])

        T.equal(RepeatHistory.Check(policy.subjectID, policy, session.context), false, "auto-committed repeatPolicy hides choice for rest of day")
        T.equal(refreshCount >= 1, true, "_landerDirty triggered onRefreshLander on root re-entry")
        RepeatHistory.Reset()
    end)

    T.test("topic_registry_band_ordering_and_explain_choices_diagnostics", function()
        local owner = "TestBandExplain"
        TopicRegistry.UnregisterByOwner(owner)

        TopicRegistry.Register({
            id = "test.band.farewell",
            owner = owner,
            band = "farewell",
            modes = { "in_person", "radio" },
            choice = { id = "bye", label = "Bye", order = 1, noDefaultResponse = true },
        })
        TopicRegistry.Register({
            id = "test.band.urgent",
            owner = owner,
            band = "urgent",
            modes = { "in_person", "radio" },
            choice = { id = "ceasefire", label = "Hold fire", order = 90, noDefaultResponse = true },
        })
        TopicRegistry.Register({
            id = "test.band.radio_only",
            owner = owner,
            band = "action",
            modes = { "radio" },
            choice = { id = "radio_ping", label = "Radio ping", order = 10, noDefaultResponse = true },
        })

        local grouped = TopicRegistry.BuildChoices(owner, { mode = "in_person" }, { groupByBand = true })
        T.equal(#grouped, 2, "in_person sees urgent + farewell")
        T.equal(grouped[1].id, "ceasefire", "urgent band sorted before farewell regardless of order")
        T.equal(grouped[2].id, "bye", "farewell band pinned last")

        local diag = TopicRegistry.ExplainChoices(owner, { mode = "in_person" })
        local byID = {}
        for i = 1, #diag do byID[diag[i].id] = diag[i] end
        T.equal(byID.ceasefire.visible, true, "ceasefire visible")
        T.equal(byID.ceasefire.reason, "visible", "ceasefire reason visible")
        T.equal(byID.radio_ping.visible, false, "radio_ping hidden in_person")
        T.equal(byID.radio_ping.reason, "mode_blocked", "exact mode_blocked reason reported")

        TopicRegistry.UnregisterByOwner(owner)
    end)
end)

return T.finish("social_conversation.surface_stack_and_lander")
