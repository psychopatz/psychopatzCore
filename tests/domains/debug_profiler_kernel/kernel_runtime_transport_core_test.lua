-- Consolidated PsychopatzCore domain test suite: debug_profiler_kernel/kernel_runtime_transport_core (23 cases)
-- @allow-fault-injection: internal Core unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("debug_profiler_kernel.kernel_runtime_transport_core", function()
    T.test("animation_player", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT =
            T.path("runtime_client", "PsychopatzCore/Animation/")

        local function assertEqual(actual, expected, label)
            if actual ~= expected then
                error((label or "assertEqual") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function assertTruthy(value, label)
            if not value then error(label or "expected truthy value") end
        end

        local function newClass(parent)
            local class = {}
            setmetatable(class, { __index = parent })
            class.__index = class
            function class:derive()
                return newClass(self)
            end
            return class
        end

        local state = {
            variables = {},
            actionName = nil,
            event = nil,
            emote = nil,
            emotePlaying = false,
            cancelPressed = false,
        }
        local queue = { queue = {}, current = nil }

        ISBaseTimedAction = newClass({})

        function ISBaseTimedAction.new(self, character)
            return setmetatable({ character = character, maxTime = -1 }, self)
        end

        function ISBaseTimedAction:forceStop()
            self.action.forceStop = true
        end

        function ISBaseTimedAction:setActionAnim(name)
            self.action:setActionAnim(name)
        end

        function ISBaseTimedAction:setAnimVariable(name, value)
            self.action:setAnimVariable(name, value)
        end

        function ISBaseTimedAction:setOverrideHandModels(primary, secondary)
            self.action:setOverrideHandModels(primary, secondary)
        end

        function ISBaseTimedAction:getDuration()
            return self.maxTime
        end

        function ISBaseTimedAction:beginAddingActions()
            self._isAddingActions = true
            self._numAddedActions = 0
        end

        function ISBaseTimedAction:endAddingActions()
            self._isAddingActions = nil
            self._numAddedActions = nil
        end

        function ISBaseTimedAction:begin()
            local owner = self
            self.action = {
                forceStop = false,
                getCurrentTime = function() return 0 end,
                setActionAnim = function(_, name)
                    state.actionName = name
                    state.variables.PerformingAction = name
                    owner.animVariables = owner.animVariables or {}
                    owner.animVariables[#owner.animVariables + 1] = "PerformingAction"
                end,
                setAnimVariable = function(_, name, value)
                    state.variables[name] = value
                    owner.animVariables = owner.animVariables or {}
                    owner.animVariables[#owner.animVariables + 1] = name
                end,
                setOverrideHandModels = function() end,
                stop = function() owner:stop() end,
            }
            self:start()
        end

        function ISBaseTimedAction:stop()
            for _, name in ipairs(self.animVariables or {}) do
                state.variables[name] = nil
            end
            queue.queue = {}
            queue.current = nil
        end

        function ISBaseTimedAction:perform()
            table.remove(queue.queue, 1)
            queue.current = queue.queue[1]
            if queue.current then queue.current:begin() end
        end

        ISTimedActionQueue = {
            getTimedActionQueue = function() return queue end,
            add = function(action)
                local current = queue.queue[1]
                if current and current._isAddingActions then
                    table.insert(queue.queue, 2 + (current._numAddedActions or 0), action)
                    current._numAddedActions = (current._numAddedActions or 0) + 1
                else
                    queue.queue[#queue.queue + 1] = action
                    if not queue.current then
                        queue.current = action
                        action:begin()
                    end
                end
                return queue
            end,
        }

        local player = {
            isLocalPlayer = function() return true end,
            isDead = function() return false end,
            isSeatedInVehicle = function() return false end,
            getUsername = function() return "CoreTestPlayer" end,
            reportEvent = function(_, event) state.event = event end,
            playEmote = function(_, emote)
                state.emote = emote
                state.emotePlaying = true
            end,
            setVariable = function(_, name, value)
                state.variables[name] = value
                if name == "EmotePlaying" then state.emotePlaying = value end
            end,
            getVariableString = function(_, name)
                return name == "emote" and state.emote or ""
            end,
            getVariableBoolean = function(_, name)
                return name == "EmotePlaying" and state.emotePlaying or false
            end,
            pressedCancelAction = function() return state.cancelPressed end,
        }

        function getSpecificPlayer(index)
            return index == 0 and player or nil
        end

        PsychopatzCore = {}
        Events = nil
        function require() return true end
        local Player = dofile(ROOT .. "PsychopatzPlayerAnimationController.lua")

        local actionEntry = {
            state = "Loot",
            node = "LootHigh",
            anim = "Bob_IdleLooting_High",
            action = "Loot",
            looped = false,
            playable = true,
            variables = {
                { name = "LootPosition", kind = "STRING", value = "High" },
            },
        }

        Player.SetLoopEnabled(false)
        local ok, reason, handle = Player.Play(player, actionEntry, {
            owner = "core-test",
            actionEvents = { Loot = "EventLootItem" },
        })
        assertTruthy(ok and reason == "player_action_started",
            "core action did not start")
        assertTruthy(handle, "core action did not return an ownership handle")
        assertEqual(state.actionName, "Loot", "core action selector")
        assertEqual(state.variables.LootPosition, "High", "core action variable")
        assertEqual(state.event, "EventLootItem", "core action event")
        assertEqual(Player.Runtime().owner, "core-test", "core owner tracking")

        ok, reason = Player.Play(player, actionEntry, { owner = "other-mod" })
        assertEqual(ok, false, "foreign owner replaced active animation")
        assertEqual(reason, "player_action_busy",
            "busy action was not refused before ownership replacement")

        ok, reason = Player.Stop(nil, "unsafe_stop")
        assertEqual(ok, false, "active animation accepted a missing handle")
        assertEqual(reason, "animation_handle_required",
            "missing stop handle did not fail closed")

        ok, reason = Player.Stop(handle, "test_stop")
        assertTruthy(ok and reason == "test_stop", "core action did not stop")
        assertEqual(state.variables.PerformingAction, nil,
            "core action selector survived stop")
        assertEqual(state.variables.LootPosition, nil,
            "core action variable survived stop")

        local emoteEntry = {
            state = "Emote",
            mode = "emote",
            node = "clap",
            anim = "Bob_EmoteClap",
            emote = "core_test_emote",
            looped = true,
            playable = true,
        }

        Player.SetLoopEnabled(true)
        ok, reason, handle = Player.Play(player, emoteEntry, { owner = "core-test" })
        assertTruthy(ok and reason == "player_emote_started",
            "core emote did not start")
        assertEqual(state.emote, "core_test_emote", "core emote selector")

        ok, reason = Player.Play(player, emoteEntry, { owner = "other-mod" })
        assertEqual(ok, false, "foreign owner replaced active emote")
        assertEqual(reason, "animation_owned_by_other",
            "foreign emote owner was not refused")

        state.emotePlaying = false
        Player.Maintain()
        assertTruthy(state.emotePlaying, "core emote did not loop")
        assertEqual(Player.Runtime().loopCount, 1, "core emote loop count")

        state.cancelPressed = true
        state.emotePlaying = false
        Player.Maintain()
        assertEqual(Player.GetActiveRecord(), nil,
            "core emote ignored native cancellation")
        assertEqual(Player.Runtime().result.reason, "player_emote_cancelled",
            "core emote cancellation result")
        state.cancelPressed = false

        Player.SetLoopEnabled(false)
        assertEqual(Player.HoldCurrentFrame(), false,
            "unsafe frame hold was exposed")
        assertEqual(Player.GetActiveRecord(), nil,
            "core emote remained active after cancellation")

        print("PASS psychopatz_animation_player_smoke")
    end)

    T.test("baseline", function()
        -- Smoke test for baseline instrumentation and contract reproducibility
        local harness = dofile("tools/refactor_baseline/baseline_harness.lua")

        -- Since baseline_harness.lua runs the bootstrap for arg[1], let's also test via subprocess or direct require
        local res = os.execute("lua tools/refactor_baseline/baseline_harness.lua shared > /tmp/baseline_shared.log 2>&1")
        assert(res == 0 or res == true, "baseline_harness shared failed to execute")

        local res_server = os.execute("lua tools/refactor_baseline/baseline_harness.lua server > /tmp/baseline_server.log 2>&1")
        assert(res_server == 0 or res_server == true, "baseline_harness server failed to execute")

        print("psychopatz baseline smoke: ok")
    end)

    T.test("boundary_isolation", function()
        -- uses shared kernel T
        T.addPackagePaths()

        -- Boundary and Capability Isolation Smoke Test (P5)
        -- Verifies:
        -- 1. PsychopatzCore does not depend on or require Project Hoomans or Dynamic Trading.
        -- 2. Semantic Pack Action Provider capability gating strictly isolates DT-only vs Hoomans-only actions.
        -- 3. Unknown capabilities or malicious calls fail closed.

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local function falsy(value, label)
            if value then error(label or "expected falsy") end
        end

        local Semantics = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        local PackRegistry = Semantics.PackRegistry
        PackRegistry.Reset()

        -- Register dummy DT provider
        PackRegistry.RegisterActionProvider({
            id = "DT.trade",
            capabilityRequired = "DT.trade",
            order = 10,
            collect = function(ctx)
                return {
                    { id = "dt_action_trade", label = "Trade" },
                    { id = "dt_action_rumor", label = "Rumor" },
                }
            end,
        })

        -- Register dummy Hoomans companion provider
        PackRegistry.RegisterActionProvider({
            id = "hoomans.companion",
            capabilityRequired = "hoomans.companion",
            order = 20,
            collect = function(ctx)
                return {
                    { id = "hoomans_action_follow", label = "Follow Me" },
                    { id = "hoomans_action_camp", label = "Make Camp" },
                }
            end,
        })

        -- Register dummy Hoomans command provider with choice-level gating
        PackRegistry.RegisterActionProvider({
            id = "hoomans.command",
            order = 30,
            collect = function(ctx)
                return {
                    { id = "hoomans_action_attack", label = "Attack", capabilityRequired = "hoomans.command" },
                }
            end,
        })

        -- Case 1: Pure DT Trader (capabilities: only DT.trade)
        local dtContext = {
            actorID = "pure_dt_trader",
            capabilities = {
                ["DT.trade"] = true,
            },
        }
        local dtActions = PackRegistry.CollectActions(dtContext)
        equal(#dtActions, 2, "DT actor gets exactly 2 DT actions")
        for _, act in ipairs(dtActions) do
            truthy(string.sub(act.id, 1, 3) == "dt_", "Only DT actions returned for DT trader: " .. act.id)
            falsy(string.find(act.id, "hoomans", 1, true), "No hoomans actions on DT trader")
        end

        -- Case 2: Pure Hoomans Companion (capabilities: hoomans.companion)
        local hoomansContext = {
            actorID = "pure_hoomans_npc",
            capabilities = {
                ["hoomans.companion"] = true,
            },
        }
        local hoomansActions = PackRegistry.CollectActions(hoomansContext)
        equal(#hoomansActions, 2, "Hoomans companion gets exactly 2 companion actions")
        for _, act in ipairs(hoomansActions) do
            truthy(string.sub(act.id, 1, 8) == "hoomans_", "Only Hoomans actions returned: " .. act.id)
            falsy(string.find(act.id, "dt_", 1, true), "No DT actions on Hoomans NPC")
        end

        -- Case 3: Empty capabilities (no actions allowed under strict gating)
        local emptyContext = {
            actorID = "blank_actor",
            capabilities = {},
        }
        local emptyActions = PackRegistry.CollectActions(emptyContext)
        equal(#emptyActions, 0, "No actions collected when actor has no matching capabilities")

        -- Case 4: Nil capabilities with strictCapabilities = true
        local strictActions = PackRegistry.CollectActions({ actorID = "unprivileged" }, { strictCapabilities = true })
        equal(#strictActions, 0, "Strict capabilities mode blocks ungated capability providers")

        -- Case 5: Hybrid actor (both capabilities present)
        local hybridContext = {
            actorID = "hybrid_trader_companion",
            capabilities = {
                ["DT.trade"] = true,
                ["hoomans.companion"] = true,
                ["hoomans.command"] = true,
            },
        }
        local hybridActions = PackRegistry.CollectActions(hybridContext)
        equal(#hybridActions, 5, "Hybrid actor receives all 5 actions from both providers")

        -- Case 6: Faulty provider fails gracefully without crashing CollectActions
        PackRegistry.RegisterActionProvider({
            id = "faulty.provider",
            capabilityRequired = "faulty.cap",
            collect = function()
                error("Simulated provider crash")
            end,
        })
        local faultyContext = {
            actorID = "faulty_test",
            capabilities = {
                ["DT.trade"] = true,
                ["faulty.cap"] = true,
            },
        }
        local resilientActions = PackRegistry.CollectActions(faultyContext)
        equal(#resilientActions, 2, "CollectActions handles throwing provider gracefully")

        print("psychopatz_boundary_isolation_smoke: PASS")
    end)

    T.test("capability_contract", function()
        -- uses shared kernel T
        T.addPackagePaths()

        -- Smoke test for capability contract and built-in catalog validation

        package.path = table.concat({
            (T.layerRoot("common_shared") .. "?.lua"),
            (T.layerRoot("runtime_shared") .. "?.lua"),
            package.path,
        }, ";")

        local Contract = require "PsychopatzCore/Kernel/PC_CapabilityContract"
        local Catalog = require "PsychopatzCore/Kernel/PC_CapabilityCatalog"

        local function assertEqual(actual, expected, msg)
            if actual ~= expected then
                error((msg or "mismatch") .. ": expected=" .. tostring(expected) .. " actual=" .. tostring(actual))
            end
        end

        -- 1. Validation tests
        assertEqual(Contract.ValidateDescriptor(nil), false, "nil descriptor should fail")
        assertEqual(Contract.ValidateDescriptor({}), false, "empty descriptor should fail")
        assertEqual(Contract.ValidateDescriptor({ id = "   " }), false, "whitespace id should fail")
        assertEqual(Contract.ValidateDescriptor({ id = "test", roles = { invalid_role = true } }), false, "invalid role should fail")
        assertEqual(Contract.ValidateDescriptor({ id = "test", roles = { shared = true }, depends = { 123 } }), false, "non-string dependency should fail")

        local ok, err = Contract.ValidateDescriptor({
            id = "test.valid",
            domain = "Test",
            roles = { shared = true, client = true },
            depends = { "other.dep" },
            load = function() return true end,
        })
        assertEqual(ok, true, "valid descriptor failed: " .. tostring(err))

        -- 2. Pack validation
        assertEqual(Contract.ValidatePack({}), false, "empty pack should fail")
        assertEqual(Contract.ValidatePack({ id = "test.pack", capabilities = {} }), false, "pack without capabilities should fail")

        -- 3. Catalog integrity
        local descCount = 0
        for id, desc in pairs(Catalog.descriptors) do
            descCount = descCount + 1
            assertEqual(desc.id, id, "descriptor key matches id")
            local v_ok, v_err = Contract.ValidateDescriptor(desc)
            assertEqual(v_ok, true, "catalog descriptor '" .. id .. "' failed validation: " .. tostring(v_err))

            -- Check that all declared dependencies exist in the catalog
            if desc.depends then
                for _, depId in ipairs(desc.depends) do
                    assert(Catalog.descriptors[depId] ~= nil, "catalog descriptor '" .. id .. "' depends on unknown capability '" .. depId .. "'")
                end
            end
        end
        assert(descCount >= 25, "expected at least 25 descriptors in catalog, got " .. tostring(descCount))

        local packCount = 0
        for packId, pack in pairs(Catalog.packs) do
            packCount = packCount + 1
            assertEqual(pack.id, packId, "pack key matches id")
            local p_ok, p_err = Contract.ValidatePack(pack)
            assertEqual(p_ok, true, "catalog pack '" .. packId .. "' failed validation: " .. tostring(p_err))

            for _, capId in ipairs(pack.capabilities) do
                assert(Catalog.descriptors[capId] ~= nil, "pack '" .. packId .. "' references unknown capability '" .. capId .. "'")
            end
        end
        assert(packCount >= 3, "expected at least 3 packs in catalog, got " .. tostring(packCount))

        print("psychopatz capability contract smoke: ok")
    end)

    T.test("categorized_list", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local CLIENT = T.layerRoot("runtime_client")
        package.path = CLIENT .. "?.lua;" .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local UI = {
            Theme = {
                colors = {
                    surfaceRaised = { r = 0, g = 0, b = 0, a = 1 },
                    accent = { r = 1, g = 1, b = 1, a = 1 },
                    text = { r = 1, g = 1, b = 1, a = 1 },
                    textMuted = { r = 1, g = 1, b = 1, a = 1 },
                },
                Font = function() return UIFont.Small end,
                TextWidth = function() return 1 end,
            },
            Layout = {
                Pixels = function(value) return value end,
                Scale = function() return 1 end,
                Ellipsize = function(value) return value end,
            },
        }
        PsychopatzCore = { UI = UI }
        UIFont = { Small = 1 }

        package.preload["ISUI/ISScrollingListBox"] = function()
            ISScrollingListBox = {}
            return ISScrollingListBox
        end
        package.preload["PsychopatzCore/UI/Components/PsychopatzUIControls"] = function()
            return UI
        end

        function UI.CreateList(_, options)
            local list = {
                items = {}, count = 0, selected = 1, width = 400, height = 100,
                javaObject = {},
                itemheight = options and options.itemHeight or 28,
                backgroundColor = { r = 0, g = 0, b = 0, a = 1 },
                borderColor = { r = 1, g = 1, b = 1, a = 1 },
                columns = {}, useStencilForChildren = false,
            }
            function list:addItem(text, item)
                local row = { text = text, item = item, height = 1 }
                self.items[#self.items + 1] = row
                self.count = #self.items
                return row
            end
            function list:clear()
                self.items = {}
                self.count = 0
                self.selected = 1
            end
            function list:insertItem(index, text, item)
                local row = { text = text, item = item, height = self.itemheight }
                table.insert(self.items, math.max(1, math.min(index, #self.items + 1)), row)
                self.count = #self.items
                return row
            end
            function list:removeItemByIndex(index)
                if index < 1 or index > #self.items then return nil end
                local row = table.remove(self.items, index)
                self.count = #self.items
                return row
            end
            function list:removeItem(text)
                for index, row in ipairs(self.items) do
                    if row.text == text then return self:removeItemByIndex(index) end
                end
                return nil
            end
            function list:removeFirst()
                return self:removeItemByIndex(1)
            end
            function list:rowAt(_, y)
                local offset = 0
                for index, row in ipairs(self.items) do
                    if y >= offset and y < offset + row.height then return index end
                    offset = offset + row.height
                end
                return -1
            end
            function list:topOfItem(index)
                local offset = 0
                for current, row in ipairs(self.items) do
                    if current == index then return offset end
                    offset = offset + row.height
                end
                return -1
            end
            function list:ensureVisible() end
            function list:prerender() end
            function list:getItem()
                return self.items[self.selected]
            end
            function list:getWidth() return 400 end
            function list:getHeight() return self.height end
            function list:getYScroll() return self.yScroll or 0 end
            function list:getScrollHeight() return self.scrollHeight or 0 end
            function list:isVScrollBarVisible() return false end
            function list:parentsHaveScrollChildren() return false end
            function list:getMouseY() return 0 end
            function list:isMouseOver() return false end
            function list:drawRect() end
            function list:drawText() end
            function list:setStencilRect() end
            function list:clearStencilRect() end
            function list:updateSmoothScrolling() end
            function list:updateTooltip() end
            function list:setScrollHeight(value)
                self.scrollHeight = value
                self.scrollHeightUpdates = (self.scrollHeightUpdates or 0) + 1
            end
            function list:updateScrollbars()
                self.scrollbarRefreshes = (self.scrollbarRefreshes or 0) + 1
            end
            if options and options.doDrawItem then
                list.doDrawItem = options.doDrawItem
            end
            if options and options.virtualized ~= false then
                local virtualized = require
                    "PsychopatzCore/UI/Components/PsychopatzVirtualizedList"
                virtualized.Install(list)
            end
            return list
        end

        UI.DrawListSelection = function() end
        UI.TextWidth = function() return 1 end

        local categorized = dofile(CLIENT
            .. "PsychopatzCore/UI/Components/PsychopatzCategorizedList.lua")

        equal(categorized.PathLabel({ "Weapon", "Ranged", "Ammo" }),
            "Weapon/Ranged/Ammo", "category path label")
        local list = UI.CreateCategorizedList(nil, {
            categoryOrder = { Weapon = 1, Food = 2 },
            getCategoryPath = function(item) return item.path end,
            getItemKey = function(item) return item.id end,
            getItemText = function(item) return item.name end,
        })

        list:setItems({
            { id = "Base.Shell", name = "12g Round", path = { "Weapon", "Ranged", "Ammo" } },
            { id = "Base.Magnum", name = ".44 Magnum Round", path = { "Weapon", "Ranged", "Ammo" } },
            { id = "Base.Rifle", name = "L94 Rifle", path = { "Weapon", "Ranged", "Firearm" } },
        })

        equal(#list.psychopatzGroups, 2, "category count")
        equal(#list.items, 5, "expanded row count")
        equal(list.items[1].item.label, "Weapon/Ranged/Ammo", "category order")
        equal(list.psychopatzVisibleItemCount, 3, "expanded item count")
        equal(list:doDrawItem(0, list.items[1], false), 38,
            "default category renderer uses the PZ row payload")

        list:collapseAll()
        equal(#list.items, 2, "collapsed row count")
        equal(list.psychopatzVisibleItemCount, 0, "collapsed item count")

        list:expandAll()
        equal(#list.items, 5, "expand all row count")
        list:setCategoryExpanded(categorized.PathKey({ "Weapon", "Ranged", "Ammo" }), false)
        equal(#list.items, 3, "single category collapse")
        equal(list.psychopatzVisibleItemCount, 1, "single category visible item count")

        local virtual = UI.CreateCategorizedList(nil, {
            categoryOrder = { Weapon = 1, Food = 2 },
            itemsAlreadySorted = true,
            virtualized = true,
            getCategoryPath = function(item) return item.path end,
            getItemKey = function(item) return item.id end,
            getItemText = function(item) return item.name end,
        })
        virtual:setItems({
            { id = "Base.Shell", name = "12g Round", path = { "Weapon", "Ranged", "Ammo" } },
            { id = "Base.Magnum", name = ".44 Magnum Round", path = { "Weapon", "Ranged", "Ammo" } },
        })
        equal(virtual:rowAt(0, 0), 1, "virtual category hit test")
        equal(virtual:rowAt(0, 38), 2, "virtual item hit test")
        equal(virtual:topOfItem(2), 38, "virtual row offset")
        virtual:prerender()
        equal(virtual.listHeight, 122, "virtual total height")

        local genericDraws = 0
        local generic = UI.CreateList(nil, {
            itemHeight = 10,
            doDrawItem = function(list, y, entry)
                genericDraws = genericDraws + 1
                return y + list.itemheight
            end,
        })
        for index = 1, 100 do
            generic:addItem(tostring(index), { id = index })
        end
        equal(generic.scrollHeightUpdates or 0, 0,
            "generic addItem does not recalculate scroll height per row")
        equal(generic:topOfItem(51), 500, "generic virtual row offset")
        equal(generic:rowAt(0, 505), 51, "generic virtual hit test")
        equal(generic.scrollHeightUpdates, 1,
            "generic metrics rebuild recalculates scroll height once")
        generic:prerender()
        equal(generic.listHeight, 1000, "generic virtual total height")
        equal(genericDraws, 10, "generic virtual visible draw count")
        equal(generic.scrollbarRefreshes, 1,
            "generic first frame refreshes native scrollbar state")

        local variable = UI.CreateList(nil, {
            itemHeight = 10,
            doDrawItem = function(_, y) return y + 20 end,
        })
        variable:addItem("variable", {})
        variable:prerender()
        equal(variable.psychopatzVirtualized, false,
            "variable-height renderer falls back to native list")

        print("psychopatz_categorized_list_smoke: PASS")
    end)

    T.test("core_composition", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED_ROOT = T.layerRoot("common_shared")
        local VERSIONED_ROOT = T.layerRoot("runtime_shared")
        package.path = VERSIONED_ROOT .. "?.lua;" .. SHARED_ROOT .. "?.lua;" .. package.path

        local loadOrder = {}
        local function stub(name, value)
            package.preload[name] = function()
                loadOrder[#loadOrder + 1] = name
                return value or true
            end
        end

        -- Stub heavy feature modules to observe whether they are eagerly loaded
        local features = {
            "PsychopatzCore/ZombieKillDetector/PsychopatzZombieKillDetector",
            "PsychopatzCore/Debug/PsychopatzDebug",
            "PsychopatzCore/Radio/RadioFrequencies/PsychopatzRadioFrequencies",
            "PsychopatzCore/Radio/CustomChannels/PsychopatzCustomRadio",
            "PsychopatzCore/Traits/PsychopatzTraitRegistry",
            "PsychopatzCore/Traits/PsychopatzTraitRecovery",
        }
        for _, name in ipairs(features) do stub(name) end

        PsychopatzCore = {}
        local Core = require "PsychopatzCore/00_PsychopatzCore_Init"

        assert(Core == PsychopatzCore, "shared init returned a different Core table")
        assert(Core.VERSION == "0.5.0", "core version was not initialized")
        assert(Core.COMMAND_MODULE == "PsychopatzCore", "command module was not initialized")
        assert(Core.Capabilities ~= nil, "capabilities kernel was not initialized")

        local numericPlayer = {
            getSteamID = function() return 1234 end,
            getUsername = function() return "Other" end,
        }
        assert(Core.GetSafeSteamID(numericPlayer) == "1234", "numeric Steam ID normalization changed")
        local owner = {
            getSteamID = function() return Core.OWNER_STEAM_ID end,
            getUsername = function() return "Other" end,
        }
        assert(Core.IsOwner(owner), "owner authorization changed")

        -- Inverted composition check: unrequested features must NOT have been loaded on boot
        for _, featureMod in ipairs(features) do
            for _, loadedName in ipairs(loadOrder) do
                assert(loadedName ~= featureMod, "feature '" .. featureMod .. "' was eagerly loaded at boot!")
            end
        end

        -- PZ can load this shared file before the Actors capability. A namespace
        -- write during that load must not invoke the lazy Actors capability loader.
        local gc = require "PsychopatzCore/Actors/PsychopatzActorGC"
        local playerIdentity = require "PsychopatzCore/Actors/PsychopatzPlayerIdentity"
        local actorNamespace = rawget(Core, "Actors")
        assert(actorNamespace and actorNamespace.PlayerIdentity == playerIdentity,
            "player identity did not publish its compatibility alias")
        assert(actorNamespace.DefaultRegistry == nil,
            "loading ActorGC triggered recursive activation of the Actors capability")
        local actorsReady = Core.Require("core.actors", "CompositionSmokeTest")
        assert(actorsReady and Core.Actors.DefaultRegistry and Core.Actors.GC == gc,
            "Actors capability did not finish initialization after ActorGC loaded first")

        -- Demand-driven activation check: retired legacy full loader is absent, pack requests activate capabilities
        assert(Core.RequireLegacySharedFull == nil, "RequireLegacySharedFull retired")
        local ok = Core.RequirePack("pack.trading_common", "CompositionSmokeTest")
        assert(ok == true, "RequirePack pack.trading_common failed")

        print("psychopatz core composition: ok")
    end)

    T.test("core", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.path("runtime_client", "PsychopatzCore/")
        package.path = T.path("runtime_client", "?.lua;") .. package.path

        local function assertEqual(actual, expected, label)
            if actual ~= expected then
                error((label or "assertEqual") .. ": expected=" .. tostring(expected) .. " actual=" .. tostring(actual))
            end
        end

        Events = {
            OnGameBoot = { Add = function(callback) Events.boot = callback end },
        }
        T.installMemoryStorage()

        PsychopatzCore = {}
        dofile(ROOT .. "Settings/PsychopatzSettings.lua")
        local store = PsychopatzCore.Settings.Open("Smoke", {
            fileName = "Smoke.txt",
            defaults = { enabled = true, volume = 0.5, label = "default" },
            autoLoad = false,
        })
        local stableValues = store.values
        store:Set("enabled", false, false)
        store:Set("volume", 0.75, false)
        store:Set("label", "saved", false)
        store:SetWindowState("Main", 40, 50, 640, 480, false, {
            pin = false, collapsed = true, widgetDetached = true,
        })
        assertEqual(store:Save(), true, "settings save")
        store:Set("enabled", true, false)
        store:ClearWindowState("Main", false)
        assertEqual(store:Load(), true, "settings load")
        assertEqual(store.values, stableValues, "settings table identity")
        assertEqual(store:Get("enabled"), false, "boolean round trip")
        assertEqual(store:Get("volume"), 0.75, "number round trip")
        assertEqual(store:Get("label"), "saved", "string round trip")
        assertEqual(store:GetWindowState("Main").w, 640, "window state round trip")
        assertEqual(store:GetWindowState("Main").pin, false,
            "window pin state round trip")
        assertEqual(store:GetWindowState("Main").collapsed, true,
            "window collapsed state round trip")
        assertEqual(store:GetWindowState("Main").widgetDetached, true,
            "window widget state round trip")
        local reopened = PsychopatzCore.Settings.Open("Smoke", {
            defaults = { enabled = true, newSetting = "added" },
            autoLoad = false,
        })
        assertEqual(reopened, store, "settings store reused")
        assertEqual(reopened:Get("enabled"), false, "existing value preserved on reopen")
        assertEqual(reopened:Get("newSetting"), "added", "new default merged on reopen")

        package.preload["PsychopatzCore/UI/Core/PsychopatzUITheme"] = function() return true end
        PsychopatzCore.UI = {
            Theme = {
                metrics = {
                    baselineWidth = 1920,
                    baselineHeight = 1080,
                    minimumScale = 1,
                    maximumScale = 1,
                    screenMargin = 10,
                    padding = 10,
                    spacing = 6,
                    controlHeight = 24,
                    compactBreakpoint = 700,
                },
                colors = { accent = { r = 1, g = 1, b = 1 } },
                Color = function() return {} end,
                TextWidth = function(_, value) return #tostring(value or "") end,
            },
        }
        getCore = function()
            return { getScreenWidth = function() return 1000 end, getScreenHeight = function() return 800 end }
        end
        dofile(ROOT .. "UI/Core/PsychopatzUILayout.lua")
        local Layout = PsychopatzCore.UI.Layout
        UIFont = { Small = 1, Medium = 2 }
        assertEqual(Layout.Ellipsize("abcdefgh", UIFont.Small, 6), "abc...",
            "ellipsize keeps text within width")
        assertEqual(Layout.Ellipsize("abcdefgh", UIFont.Small, 2), "",
            "ellipsize avoids an overflowing suffix")
        assertEqual(Layout.Ellipsize("abc", UIFont.Small, 3), "abc",
            "ellipsize preserves short text")
        local x, y = Layout.ResolveAnchor("center", 200, 100, { margin = 10 })
        assertEqual(x, 400, "center anchor x")
        assertEqual(y, 350, "center anchor y")
        x, y = Layout.ResolveAnchor("top-left", 200, 100, { margin = 10 })
        assertEqual(x, 10, "top-left anchor x")
        assertEqual(y, 10, "top-left anchor y")
        x, y = Layout.ResolveAnchor("bottom right", 200, 100, { margin = 10 })
        assertEqual(x, 790, "bottom-right anchor x")
        assertEqual(y, 690, "bottom-right anchor y")
        local scrollbar = { x = -1, y = -1, width = 13, height = -1 }
        function scrollbar:getWidth() return self.width end
        function scrollbar:setX(value) self.x = value end
        function scrollbar:setY(value) self.y = value end
        function scrollbar:setHeight(value) self.height = value end
        local scrollingControl = { x = 0, y = 0, width = 1, height = 1,
            vscroll = scrollbar, javaObject = {} }
        function scrollingControl:getWidth() return self.width end
        function scrollingControl:getHeight() return self.height end
        function scrollingControl:setX(value) self.x = value end
        function scrollingControl:setY(value) self.y = value end
        function scrollingControl:setWidth(value) self.width = value end
        function scrollingControl:setHeight(value) self.height = value end
        function scrollingControl:updateScrollbars()
            self.scrollbarRefreshes = (self.scrollbarRefreshes or 0) + 1
        end
        Layout.SetBounds(scrollingControl, 5, 6, 240, 180)
        assertEqual(scrollbar.x, 227, "responsive vertical scrollbar x")
        assertEqual(scrollbar.y, 0, "responsive vertical scrollbar y")
        assertEqual(scrollbar.height, 180, "responsive vertical scrollbar height")
        assertEqual(scrollingControl.scrollbarRefreshes, 1,
            "responsive bounds refresh native scrollbar state")

        local gridControls = {}
        for index = 1, 5 do
            gridControls[index] = {
                setX = function(self, value) self.x = value end,
                setY = function(self, value) self.y = value end,
                setWidth = function(self, value) self.width = value end,
                setHeight = function(self, value) self.height = value end,
            }
        end
        local grid = Layout.Grid(gridControls,
            { x = 10, y = 20, width = 460, height = 140 },
            { columns = 2, gap = 8, rowGap = 8, height = 34, stretchLastRow = true })
        assertEqual(grid.columns, 2, "responsive grid column count")
        assertEqual(grid.rows, 3, "responsive grid row count")
        assertEqual(grid.height, 118, "responsive grid height")
        assertEqual(gridControls[1].width, 226, "responsive grid cell width")
        assertEqual(gridControls[2].x, 244, "responsive grid second column x")
        assertEqual(gridControls[3].y, 62, "responsive grid second row y")
        assertEqual(gridControls[5].width, 460, "responsive grid stretches final row")

        package.preload["PsychopatzCore/Settings/PsychopatzSettings"] =
            function() return PsychopatzCore.Settings end
        package.preload["PsychopatzCore/UI/Core/PsychopatzUILayout"] =
            function() return Layout end
        local Options = dofile(ROOT .. "UI/PsychopatzCommandHubOptions.lua")
        Options.Reset()
        assertEqual(Options.GetSurfaceOpacityLift(), 0.08,
            "surface opacity lift default")
        assertEqual(Options.GetDetailOpacityLift(), 0.04,
            "detail opacity lift default")
        assertEqual(Options.GetTitlebarControlScale(), 1.0,
            "title-bar control scale default")
        Options.SetTitlebarControlScale(0.65, false)
        assertEqual(Options.GetTitlebarControlScale(), 0.65,
            "title-bar control scale setter")
        Options.Reset()
        assertEqual(Options.GetOpacityLift("detail"), 0.04,
            "detail opacity role")
        assertEqual(Options.GetOpacityLift("surface"), 0.08,
            "surface opacity role")
        local styledWindow = { backgroundColor = { r = 0, g = 0, b = 0, a = 1 } }
        Options.SetOpacity(0.5, false)
        Options.ApplySurfaceOpacity(styledWindow, "detail")
        assertEqual(styledWindow.backgroundColor.a, 0.54,
            "detail opacity application")
        local firstSignature = Options.GetContentOpacitySignature()
        Options.SetDetailOpacityLift(0.12, false)
        assertEqual(Options.GetContentOpacitySignature() ~= firstSignature, true,
            "content opacity signature tracks detail lift")

        package.preload["ISUI/ISCollapsableWindow"] = function() return true end
        package.preload["PsychopatzCore/UI/Components/PsychopatzUIControls"] = function() return true end
        package.preload["PsychopatzCore/UI/Core/PsychopatzUILayout"] =
            function() return Layout end
        package.preload["PsychopatzCore/UI/Components/PsychopatzLayoutHost"] = function()
            return dofile(ROOT .. "UI/Components/PsychopatzLayoutHost.lua")
        end
        package.preload["PsychopatzCore/UI/Components/PsychopatzWindowToolbar"] = function()
            return dofile(ROOT .. "UI/Components/PsychopatzWindowToolbar.lua")
        end
        package.preload["PsychopatzCore/Settings/PsychopatzSettings"] = function() return PsychopatzCore.Settings end
        local BaseWindow = {}
        BaseWindow.__index = BaseWindow
        function BaseWindow:derive(name)
            local class = { Type = name }
            class.__index = class
            setmetatable(class, { __index = self })
            return class
        end
        function BaseWindow:new(x0, y0, width, height)
            return setmetatable({ x = x0, y = y0, width = width, height = height,
                pin = true, clearStentil = false, isCollapsed = false }, self)
        end
        function BaseWindow:initialise() end
        function BaseWindow:createChildren()
            local function button()
                return {
                    x = 0, y = 1, width = 16, height = 16,
                    visible = false,
                    setVisible = function(self, value) self.visible = value end,
                    getIsVisible = function(self) return self.visible end,
                    bringToTop = function(self) self.onTop = true end,
                    getX = function(self) return self.x end,
                    getY = function(self) return self.y end,
                    getWidth = function(self) return self.width end,
                    getHeight = function(self) return self.height end,
                    setX = function(self, value) self.x = value end,
                    setY = function(self, value) self.y = value end,
                }
            end
            local function resizeWidget()
                local widget = button()
                widget.x, widget.y, widget.width, widget.height = 0, 0, 1, 1
                widget.setX = function(self, value) self.x = value end
                widget.setY = function(self, value) self.y = value end
                widget.setWidth = function(self, value) self.width = value end
                widget.setHeight = function(self, value) self.height = value end
                widget.getX = function(self) return self.x end
                widget.getY = function(self) return self.y end
                widget.getWidth = function(self) return self.width end
                widget.getHeight = function(self) return self.height end
                return widget
            end
            self.collapseButton = button()
            self.pinButton = button()
            self.resizeWidget = resizeWidget()
            self.resizeWidget2 = resizeWidget()
            self.collapseButton:setVisible(true)
        end
        function BaseWindow:instantiate()
            if self.javaObject ~= nil then return end
            self.javaObject = {}
            self:createChildren()
        end
        function BaseWindow:prerender()
            if self.clearStentil then
                self:setStencilRect(0, 0, self.width,
                    self.isCollapsed and self:titleBarHeight() or self.height)
            end
        end
        function BaseWindow:render()
            if self.clearStentil then self:clearStencilRect() end
        end
        function BaseWindow:setStencilRect(x0, y0, width, height)
            self.stencilRect = { x = x0, y = y0, width = width, height = height }
            self.stencilSetCount = (self.stencilSetCount or 0) + 1
        end
        function BaseWindow:clearStencilRect()
            self.stencilClearCount = (self.stencilClearCount or 0) + 1
        end
        function BaseWindow:titleBarHeight() return 18 end
        function BaseWindow:drawRect() end
        function BaseWindow:close() self.visible = false end
        function BaseWindow:removeFromUIManager() self.removed = true end
        function BaseWindow:onMouseUp() end
        function BaseWindow:onMouseUpOutside() end
        function BaseWindow:getX() self:instantiate() return self.x end
        function BaseWindow:getY() self:instantiate() return self.y end
        function BaseWindow:getWidth() self:instantiate() return self.width end
        function BaseWindow:getHeight() self:instantiate() return self.height end
        function BaseWindow:setX(value) self.x = value end
        function BaseWindow:setY(value) self.y = value end
        function BaseWindow:setWidth(value) self.width = value end
        function BaseWindow:setHeight(value) self.height = value end
        ISCollapsableWindow = BaseWindow
        getTimeInMillis = function() return 1000 end
        dofile(ROOT .. "UI/PsychopatzWindow.lua")
        package.preload["PsychopatzCore/UI/PsychopatzWindow"] = function()
            return PsychopatzWindow
        end
        dofile(ROOT .. "UI/PsychopatzFixedWindow.lua")
        package.preload["PsychopatzCore/UI/PsychopatzFixedWindow"] = function()
            return PsychopatzFixedWindow
        end
        dofile(ROOT .. "UI/PsychopatzAttachedWindow.lua")

        local TestWindow = PsychopatzWindow:derive("SmokeWindow")
        local defaultUnpinned = PsychopatzWindow:new(0, 0, 200, 100, {
            persistGeometry = false,
        })
        defaultUnpinned:instantiate()
        assertEqual(defaultUnpinned.pin, false, "window keeps reusable unpinned default")
        assertEqual(defaultUnpinned.collapseButton.visible, false,
            "unpinned window initially hides collapse control")
        assertEqual(defaultUnpinned.pinButton.visible, true,
            "unpinned window initially shows pin control")
        defaultUnpinned.pin = true
        defaultUnpinned:prerender()
        assertEqual(defaultUnpinned.collapseButton.visible, true,
            "pin state restores collapse control")
        assertEqual(defaultUnpinned.pinButton.visible, false,
            "pin state hides pin control")
        defaultUnpinned.pin = false
        defaultUnpinned:prerender()
        assertEqual(defaultUnpinned.collapseButton.visible, false,
            "unpin state restores pin control")
        assertEqual(defaultUnpinned.pinButton.visible, true,
            "unpin state shows pin control")
        defaultUnpinned:prerender()
        assertEqual(defaultUnpinned.clearStentil, true,
            "window enables child clipping")
        assertEqual(defaultUnpinned.stencilRect.height, 100,
            "expanded window clips to its full bounds")
        defaultUnpinned:setWidth(260)
        defaultUnpinned:prerender()
        assertEqual(defaultUnpinned.pinButton.x, 243,
            "native pin control follows resized window")
        defaultUnpinned:render()
        assertEqual(defaultUnpinned.stencilClearCount, 1,
            "expanded window clears its child clip")
        local initialPinned = PsychopatzWindow:new(0, 0, 200, 100, {
            persistGeometry = false, pin = true,
        })
        initialPinned:instantiate()
        assertEqual(initialPinned.pin, true, "explicit pinned state retained")
        assertEqual(initialPinned.collapseButton.visible, true,
            "pinned window initially shows collapse control")
        assertEqual(initialPinned.pinButton.visible, false,
            "pinned window initially hides pin control")

        local fixed = PsychopatzFixedWindow:new(0, 0, 200, 100, {
            persistGeometry = false,
        })
        fixed:instantiate()
        assertEqual(fixed.collapsible, false, "fixed window is not collapsible")
        assertEqual(fixed.pin, true, "fixed window remains pinned internally")
        assertEqual(fixed.isCollapsed, false, "fixed window starts expanded")
        assertEqual(fixed.collapseButton.visible, false,
            "fixed window hides the collapse control")
        assertEqual(fixed.pinButton.visible, false,
            "fixed window hides the pin control")
        fixed:applyResize(260, 140)
        assertEqual(fixed.resizeWidget.yonly, false,
            "corner resize handle allows width and height")
        assertEqual(fixed.resizeWidget.x, 248,
            "corner resize handle follows the right edge")
        assertEqual(fixed.resizeWidget.y, 128,
            "corner resize handle follows the bottom edge")
        assertEqual(fixed.resizeWidget2.yonly, true,
            "bottom resize handle only changes height")
        assertEqual(fixed.resizeWidget2.width, 248,
            "bottom resize handle leaves the corner hitbox free")
        assertEqual(fixed.resizeWidget.onTop, true,
            "corner resize handle remains above content controls")
        assertEqual(fixed.resizeWidget2.onTop, true,
            "bottom resize handle remains above content controls")

        local attached = PsychopatzAttachedWindow:new(0, 0, 200, 100, {
            persistGeometry = false,
        })
        attached:initialise()
        attached:instantiate()
        assertEqual(attached.drawFrame, false,
            "attached window uses the frameless panel presentation")
        assertEqual(attached.background, true,
            "attached window keeps a panel background")

        local CollidingWindow = PsychopatzWindow:derive("CollidingWindow")
        function CollidingWindow:createChildren()
            PsychopatzWindow.createChildren(self)
            -- Simulate a derived window's toolbar using the old reserved field name.
            self.collapseButton = {
                visible = true,
                setVisible = function(button, value) button.visible = value end,
                bringToTop = function(button) button.onTop = true end,
            }
        end
        local colliding = CollidingWindow:new(0, 0, 200, 100, {
            persistGeometry = false,
        })
        colliding:instantiate()
        colliding.pin = true
        colliding:prerender()
        assertEqual(colliding.psychopatzTitlebarCollapseButton.visible, true,
            "pinning survives a derived collapseButton name collision")
        assertEqual(colliding.psychopatzTitlebarPinButton.visible, false,
            "pinning hides only the native title-bar pin control")
        assertEqual(colliding.collapseButton.visible, true,
            "derived toolbar collapse control is not mutated by pin sync")

        local CustomRenderWindow = PsychopatzWindow:derive("CustomRenderWindow")
        function CustomRenderWindow:initialise()
            PsychopatzWindow.initialise(self)
        end
        function CustomRenderWindow:createChildren()
            PsychopatzWindow.createChildren(self)
        end
        function CustomRenderWindow:render()
            PsychopatzWindow.render(self)
            self.customContentRendered = true
        end
        local custom = CustomRenderWindow:new(0, 0, 200, 100, {
            persistGeometry = false,
        })
        custom:initialise()
        custom:instantiate()
        custom.isCollapsed = true
        custom:prerender()
        assertEqual(custom.stencilRect.height, 18,
            "collapsed window clips to its title bar")
        custom:render()
        assertEqual(custom.customContentRendered, true,
            "custom render still runs")
        assertEqual(custom.stencilClearCount, 1,
            "custom render clears its child clip after subclass drawing")

        local LifecycleWindow = PsychopatzWindow:derive("LifecycleWindow")
        function LifecycleWindow:createChildren()
            assertEqual(self.requiredState, "ready",
                "derived state initialized before createChildren")
        end
        function LifecycleWindow:new(x0, y0, width, height, options)
            local window = PsychopatzWindow.new(self, x0, y0, width, height, options)
            window.requiredState = "ready"
            return window
        end
        local lifecycle = PsychopatzCore.UI.NewWindow(LifecycleWindow, {
            persistGeometry = false,
            responsiveSpec = { width = 200, height = 100, minWidth = 100, minHeight = 80 },
        })
        assertEqual(lifecycle.javaObject, nil, "constructor does not instantiate derived window")
        assertEqual(lifecycle:getX(), 400, "derived window instantiates after construction")
        local derivedKey
        PsychopatzCore.UI.NewWindow(TestWindow, {
            geometryAdapter = {
                load = function(key) derivedKey = key return nil end,
                save = function() return true end,
            },
            responsiveSpec = { width = 200, height = 100, minWidth = 100, minHeight = 80 },
        })
        assertEqual(derivedKey, "SmokeWindow", "derived default persistence key")
        local disabledLoads = 0
        local disabledSaves = 0
        local disabled = PsychopatzCore.UI.NewWindow(TestWindow, {
            persistGeometry = false,
            geometryAdapter = {
                load = function() disabledLoads = disabledLoads + 1 end,
                save = function() disabledSaves = disabledSaves + 1 end,
            },
            anchor = "top_right",
            responsiveSpec = { width = 200, height = 100, minWidth = 100, minHeight = 80 },
        })
        assertEqual(disabled:getX(), 790, "window anchor x")
        assertEqual(disabled:getY(), 10, "window anchor y")
        disabled:close()
        assertEqual(disabledLoads, 0, "disabled persistence does not load")
        assertEqual(disabledSaves, 0, "disabled persistence does not save")

        local saved
        local adapter = {
            load = function(key)
                assertEqual(key, "Smoke:Main", "custom adapter key")
                return { x = 45, y = 55, w = 420, h = 310,
                    pin = false, collapsed = true }
            end,
            save = function(_, state) saved = state return true end,
        }
        local persistent = PsychopatzCore.UI.NewWindow(TestWindow, {
            persistenceNamespace = "Smoke",
            persistenceKey = "Main",
            geometryAdapter = adapter,
            responsiveSpec = { width = 500, height = 400, minWidth = 300, minHeight = 200, maxWidth = 700, maxHeight = 600 },
        })
        assertEqual(persistent:getX(), 45, "restored x")
        assertEqual(persistent:getY(), 55, "restored y")
        assertEqual(persistent:getWidth(), 420, "restored width")
        assertEqual(persistent:getHeight(), 310, "restored height")
        assertEqual(persistent.psychopatzUserResized, true,
            "restored geometry is treated as an explicit user size")
        assertEqual(persistent.pin, false, "restored pin state")
        assertEqual(persistent.isCollapsed, true, "restored collapsed state")
        persistent:close()
        assertEqual(saved.w, 420, "saved width")
        assertEqual(saved.h, 310, "saved height")
        assertEqual(saved.pin, false, "saved pin state")
        assertEqual(saved.collapsed, true, "saved collapsed state")
        persistent.pinButton.onclick(persistent)
        assertEqual(saved.pin, true, "pin toggle saves immediately")
        persistent.collapseButton.onclick(persistent)
        assertEqual(saved.pin, false, "unpin toggle saves immediately")

        local saveAttempts = 0
        local retryWindow = PsychopatzCore.UI.NewWindow(TestWindow, {
            persistenceKey = "Retry",
            geometryAdapter = {
                load = function() return nil end,
                save = function()
                    saveAttempts = saveAttempts + 1
                    return saveAttempts > 1
                end,
            },
            responsiveSpec = { width = 200, height = 100, minWidth = 100, minHeight = 80 },
        })
        assertEqual(retryWindow:saveGeometry(false), false, "failed geometry save reported")
        assertEqual(retryWindow:saveGeometry(false), true, "failed geometry save retried")
        assertEqual(saveAttempts, 2, "geometry save retry count")

        print("psychopatz_core_smoke: ok")
    end)

    T.test("currency_category", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED_ROOT = T.layerRoot("common_shared")
        package.path = SHARED_ROOT .. "?.lua;" .. package.path

        local function assertEqual(actual, expected, message)
            assert(actual == expected, message .. " (expected " .. tostring(expected)
                .. ", got " .. tostring(actual) .. ")")
        end

        local function makeEvent()
            local event = { listeners = {} }
            function event.Add(callback)
                event.listeners[#event.listeners + 1] = callback
            end
            function event.Remove(callback)
                for index = #event.listeners, 1, -1 do
                    if event.listeners[index] == callback then
                        table.remove(event.listeners, index)
                    end
                end
            end
            return event
        end

        local boot = makeEvent()
        local start = makeEvent()
        local createPlayer = makeEvent()
        Events = {
            OnGameBoot = boot,
            OnGameStart = start,
            OnCreatePlayer = createPlayer,
        }

        local scriptItems = {
            ["Base.Money"] = { displayCategory = "Junk" },
            ["Base.MoneyBundle"] = { displayCategory = "Junk" },
            ["Base.OtherModMoney"] = { displayCategory = "OtherModCategory" },
        }
        for _, item in pairs(scriptItems) do
            function item:getDisplayCategory() return self.displayCategory end
            function item:DoParam(value)
                local category = string.match(value, "^DisplayCategory=(.+)$")
                if category then self.displayCategory = category end
            end
        end

        local manager = {}
        function manager:getItem(fullType)
            return scriptItems[fullType]
        end
        function getScriptManager()
            return manager
        end

        local function physical(fullType, category)
            local item = { fullType = fullType, displayCategory = category }
            function item:getFullType() return self.fullType end
            function item:getDisplayCategory() return self.displayCategory end
            function item:setDisplayCategory(value) self.displayCategory = value end
            return item
        end

        PsychopatzCore = {}
        local Category = require "PsychopatzCore/Compatibility/PsychopatzCurrencyCategory"

        assertEqual(scriptItems["Base.Money"].displayCategory, "Currency",
            "money script category")
        assertEqual(scriptItems["Base.MoneyBundle"].displayCategory, "Currency",
            "bundle script category")
        assertEqual(#boot.listeners, 1, "category boot binding")
        assertEqual(#start.listeners, 1, "category start binding")
        assertEqual(#createPlayer.listeners, 1, "category player binding")

        local money = physical("Base.Money", "Junk")
        local bundle = physical("Base.MoneyBundle", "Junk")
        local custom = physical("Base.Money", "OtherModCategory")
        assertEqual(Category.PatchItem(money), true, "money instance category")
        assertEqual(Category.PatchItem(bundle), true, "bundle instance category")
        assertEqual(Category.PatchItem(custom), false, "custom category preserved")
        assertEqual(money.displayCategory, "Currency", "money instance readback")
        assertEqual(bundle.displayCategory, "Currency", "bundle instance readback")
        assertEqual(custom.displayCategory, "OtherModCategory",
            "other mod category preserved")

        local inventory = { items = { money } }
        function inventory:getItems() return self.items end
        local player = {}
        function player:getInventory() return inventory end
        function getPlayer() return player end
        assertEqual(Category.Apply("instance_scan"), true,
            "instance scan without nested-container methods")

        scriptItems["Base.MoneyBundle"].displayCategory = "OtherModCategory"
        Category.Apply("compatibility_test")
        assertEqual(scriptItems["Base.MoneyBundle"].displayCategory,
            "OtherModCategory", "script conflict preserved")
        assertEqual(Category.GetStatus().conflicts["Base.MoneyBundle"],
            "OtherModCategory", "script conflict reported")

        print("psychopatz currency category smoke: ok")
    end)

    T.test("currency_server", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED_ROOT = T.layerRoot("common_shared")
        local SERVER_ROOT = T.layerRoot("runtime_server")
        package.path = SHARED_ROOT .. "?.lua;" .. SERVER_ROOT .. "?.lua;"
            .. package.path

        local function assertEqual(actual, expected, message)
            assert(actual == expected, message .. " (expected " .. tostring(expected)
                .. ", got " .. tostring(actual) .. ")")
        end

        local function javaList(values)
            local list = { values = values }
            function list:size()
                return #self.values
            end
            function list:get(index)
                return self.values[index + 1]
            end
            return list
        end

        local function makeContainer()
            local container = { items = {} }
            function container:getItems()
                return javaList(self.items)
            end
            function container:AddItem(fullType)
                if type(fullType) == "table" then
                    fullType.container = self
                    self.items[#self.items + 1] = fullType
                    return fullType
                end
                local item = {
                    fullType = fullType,
                    count = 1,
                    container = self,
                }
                function item:getFullType() return self.fullType end
                function item:getCount() return self.count end
            function item:setCount(value) self.count = value end
            function item:getContainer() return self.container end
            function item:syncItemFields() end
            self.items[#self.items + 1] = item
            return item
        end
        function container:AddItems(fullType, quantity)
            local result = {}
            for _ = 1, quantity do
                result[#result + 1] = self:AddItem(fullType)
            end
            return javaList(result)
        end
            function container:DoRemoveItem(item)
                for index = #self.items, 1, -1 do
                    if self.items[index] == item then
                        table.remove(self.items, index)
                        item.container = nil
                        return
                    end
                end
            end
            return container
        end

        PsychopatzCore = {}
        local Currency = require "PsychopatzCore/Economy/PsychopatzCurrency"
        assertEqual(PsychopatzCore.CurrencyDiagnostics.SETTING_ID,
            "PsychopatzCore.CurrencyAudit", "currency audit setting registration")
        assertEqual(PsychopatzCore.CurrencyDiagnostics.IsEnabled(), false,
            "currency audit is disabled by default")
        local addPackets = 0
        local batchPackets = 0
        local removePackets = 0
        local statPackets = 0
        isServer = function() return true end
        sendAddItemToContainer = function() addPackets = addPackets + 1 end
        sendAddItemsToContainer = function() batchPackets = batchPackets + 1 end
        sendRemoveItemFromContainer = function() removePackets = removePackets + 1 end
        sendItemStats = function() statPackets = statPackets + 1 end
        package.preload["PsychopatzCore/00_PsychopatzCore_Init"] = function()
            return PsychopatzCore
        end
        package.preload["PsychopatzCore/Economy/PsychopatzCurrency"] = function()
            return Currency
        end

        local ServerCurrency = require
            "PsychopatzCore/Economy/PsychopatzCurrencyServer"
        assertEqual(ServerCurrency, Currency, "server currency service binding")

        local container = makeContainer()
        container:AddItems(Currency.MONEY_TYPE, 250)
        local bundled, bundleReason = Currency.BundleLoose(container)
        assertEqual(bundled, true, "bundle operation")
        assertEqual(bundleReason, "bundled", "bundle operation reason")
        local bundledSnapshot = Currency.Snapshot(container, { recursive = true })
        assertEqual(bundledSnapshot.units, 250, "bundling preserves value")
        assertEqual(bundledSnapshot.loose, 50, "bundling keeps remainder")
        assertEqual(bundledSnapshot.bundles, 2, "bundling creates counted bundles")
        assertEqual(bundledSnapshot.itemCount, 52, "bundling keeps physical records")

        local unbundled, unbundleReason = Currency.Unbundle(container)
        assertEqual(unbundled, true, "unbundle operation")
        assertEqual(unbundleReason, "unbundled", "unbundle operation reason")
        local unbundledSnapshot = Currency.Snapshot(container, { recursive = true })
        assertEqual(unbundledSnapshot.units, 250, "unbundling preserves value")
        assertEqual(unbundledSnapshot.loose, 250, "unbundling creates counted money")
        assertEqual(unbundledSnapshot.bundles, 0, "unbundling removes bundles")
        assertEqual(unbundledSnapshot.itemCount, 250, "unbundling keeps physical records")

        local remainderContainer = makeContainer()
        remainderContainer:AddItems(Currency.BUNDLE_TYPE, 2)
        local removed, removeReason = Currency.RemoveUnits(
            remainderContainer, 50, { recursive = false })
        assertEqual(removed, true, "partial bundle removal")
        assertEqual(removeReason, "removed", "partial bundle removal reason")
        local remainderSnapshot = Currency.Snapshot(
            remainderContainer, { recursive = false })
        assertEqual(remainderSnapshot.units, 150, "partial bundle preserves value")
        assertEqual(remainderSnapshot.loose, 50, "partial bundle creates change")
        assertEqual(remainderSnapshot.bundles, 1, "partial bundle keeps remainder")
        assertEqual(addPackets + batchPackets > 0, true,
            "multiplayer add synchronization")
        assertEqual(removePackets > 0, true, "multiplayer remove synchronization")

        -- A replacement-add failure must not destroy the source currency. This is
        -- the failure mode that matters most for live MP inventories: remove first
        -- is acceptable only when the original counted item can be restored.
        local sourceContainer = makeContainer()
        sourceContainer:AddItems(Currency.MONEY_TYPE, 100)
        local failedDestination = { items = {} }
        function failedDestination:getItems()
            return javaList(self.items)
        end
        function failedDestination:AddItem(value)
            if type(value) == "string" then return nil end
            value.container = self
            self.items[#self.items + 1] = value
            return value
        end
        local failedBundle, failedReason = Currency.BundleLoose(
            sourceContainer, failedDestination)
        assertEqual(failedBundle, false, "failed bundle operation")
        assertEqual(failedReason, "physical_add_failed",
            "failed bundle operation reason")
        local restoredSnapshot = Currency.Snapshot(sourceContainer, {
            recursive = false,
        })
        assertEqual(restoredSnapshot.units, 100,
            "failed bundling restores the original value")
        assertEqual(restoredSnapshot.loose, 100,
            "failed bundling restores loose money")
        assertEqual(restoredSnapshot.bundles, 0,
            "failed bundling creates no replacement bundle")

        print("psychopatz currency server smoke: ok")
    end)

    T.test("currency", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED_ROOT = T.layerRoot("common_shared")
        package.path = SHARED_ROOT .. "?.lua;" .. package.path

        local function assertEqual(actual, expected, message)
            assert(actual == expected, message .. " (expected " .. tostring(expected)
                .. ", got " .. tostring(actual) .. ")")
        end

        local function javaList(values)
            local list = { values = values }
            function list:size()
                return #self.values
            end
            function list:get(index)
                return self.values[index + 1]
            end
            return list
        end

        local function item(fullType, count, nested)
            return {
                getFullType = function() return fullType end,
                getCount = function() return count end,
                getItemContainer = function() return nested end,
            }
        end

        local nested = {
            getItems = function()
                return javaList({ item("Base.Money", 7) })
            end,
        }
        local root = {
            getItems = function()
                return javaList({
                    item("Base.Money", 2),
                    item("Base.MoneyBundle", 3),
                    item("Base.Bag", 1, nested),
                })
            end,
        }

        PsychopatzCore = {}
        local Currency = require "PsychopatzCore/Economy/PsychopatzCurrency"

        local direct = Currency.Snapshot(root, { recursive = false })
        assertEqual(direct.units, 302, "direct currency value")
        assertEqual(direct.loose, 2, "direct loose currency count")
        assertEqual(direct.bundles, 3, "direct bundle count")
        assertEqual(direct.itemCount, 2, "direct currency item count")

        local recursive = Currency.Snapshot(root, { recursive = true })
        assertEqual(recursive.units, 309, "recursive currency value")
        assertEqual(recursive.loose, 9, "recursive loose currency count")
        assertEqual(recursive.bundles, 3, "recursive bundle count")
        assertEqual(recursive.itemCount, 3, "recursive currency item count")

        local bundles, loose = Currency.NormalizeUnits(250)
        assertEqual(bundles, 2, "currency normalization bundles")
        assertEqual(loose, 50, "currency normalization loose remainder")
        local specs, specBundles, specLoose = Currency.CanonicalSpecs(10050, "root")
        assertEqual(specBundles, 100, "canonical bundle count")
        assertEqual(specLoose, 50, "canonical loose count")
        assertEqual(#specs, 2, "canonical physical spec count")
        assertEqual(specs[1].type, Currency.BUNDLE_TYPE, "canonical bundle type")
        assertEqual(specs[1].stack, 100, "canonical bundle stack")
        assertEqual(specs[1].container, "root", "canonical bundle container")
        assertEqual(specs[2].type, Currency.MONEY_TYPE, "canonical money type")
        assertEqual(specs[2].stack, 50, "canonical money stack")
        assertEqual(Currency.ValueFor("Base.MoneyBundle", 4), 400,
            "bundle value conversion")

        local formatted = Currency.FormatSnapshot(recursive)
        assertEqual(formatted.units, 309, "formatted currency value")
        assertEqual(formatted.bundles, 3, "formatted bundle count")
        assertEqual(formatted.loose, 9, "formatted loose remainder")
        assertEqual(formatted.physicalLoose, 9, "formatted physical loose count")
        assertEqual(formatted.physicalBundles, 3,
            "formatted physical bundle count")

        print("psychopatz currency smoke: ok")
    end)

    T.test("custom_core_translation", function()
        local ROOT = "Contents/mods/PsychopatzCore/"
        local SHARED = ROOT .. "common/media/lua/shared/"
        package.path = SHARED .. "?.lua;" .. package.path

        PsychopatzCore = {}
        CustomTranslationManager = nil
        local language = "TL"
        local readersClosed = 0

        Translator = {
            getLanguage = function()
                return { toString = function() return language end }
            end,
        }

        Events = {
            OnGameBoot = {
                Add = function(callback) Events.boot = callback end,
            },
        }

        getText = function(key) return key end

        getModFileReader = function(modID, path)
            if modID ~= "PsychopatzCore" then return nil end
            local file = io.open(ROOT .. "common/" .. path, "r")
            if not file then return nil end
            return {
                readLine = function() return file:read("*l") end,
                close = function()
                    if file then file:close(); file = nil; readersClosed = readersClosed + 1 end
                end,
            }
        end

        local Translation = require "PsychopatzCore/Translation/PsychopatzCoreTranslation"
        local Manager = CustomTranslationManager
        assert(require "CustomTranslationManager" == Manager,
            "short compatibility entry point returns the same manager")

        assert(Manager.Data.PsychopatzCore == nil,
            "catalogs are lazy before the first lookup")
        assert(Events.boot, "boot initializes the manager")
        Events.boot()
        assert(Manager._initialized == true, "boot callback initializes the manager")

        assert(Manager.getLanguage() == "TL",
            "the manager follows the native language selector")
        assert(Translation.Get("Conversation",
            "UI_PsychopatzConversation_Debugger_Title")
            == "INSPEKTOR NG CONVERSATION GRAPH",
            "Core-owned conversation debugger title resolves in Tagalog")
        assert(Translation.Get("Conversation",
            "UI_PsychopatzConversation_Debugger_Button_Audience")
            == "Target na tagapakinig: {audience}",
            "Core-owned conversation debugger formatting text resolves in Tagalog")
        local conversationDiagnostics = Manager.Diagnostics["PsychopatzCore:Conversation"]
        assert(conversationDiagnostics
            and conversationDiagnostics.englishPath
                == "media/translation/manifests/Conversation.json",
            "Core uses the Conversation translation manifest")
        assert(conversationDiagnostics.localizedPath
            == "media/translation/manifests/Conversation.json",
            "Core uses the Conversation translation manifest for Tagalog")
        assert(Translation.Get("Core", "UI_PsychopatzCore_SettingsTitle")
            == "Psychopatz Core", "Core catalog resolves shared settings text")
        assert(Translation.Get("Debug", "UI_PsychopatzDebugHub_Profiler_Title")
            == "Runtime Profiler", "Core profiler hub title resolves from the Debug catalog")
        assert(Translation.Get("Debug",
            "UI_PsychopatzDebugHub_ItemTypeLedger_Description")
            == "Suriin ang numeric item ID, availability ng script, rebisyon, nawawalang type, at mga puwang sa ledger.",
            "Core ledger hub description resolves from the Debug catalog")
        assert(Translation.Get("Debug",
            "UI_PsychopatzDebug_TranslationCoverage_Title")
            == "Saklaw ng Pagsasalin",
            "translation coverage window title resolves from the Debug catalog")
        local coverage = Manager.GetTranslationCoverageSnapshot()
        assert(coverage.language == "TL",
            "Core coverage snapshot follows the active language")
        assert(coverage.counts.missing_key == 0
            and coverage.counts.missing_catalog == 0,
            "Core catalogs have no missing Tagalog keys or catalogs")
        assert(coverage.counts.total > 0,
            "Core coverage snapshot counts every modular catalog key")

        language = "FR"
        -- PZ recreates Lua state after changing the native language. In this isolated
        -- test, clear the cache to model that reset while keeping the native selector
        -- as the source of truth.
        Manager.clearLanguageOverride()
        assert(Manager.getLanguage() == "FR",
            "the manager follows a different native language selection")
        assert(Translation.Get("Conversation",
            "UI_PsychopatzConversation_Debugger_Title")
            == "CONVERSATION GRAPH INSPECTOR",
            "unsupported language falls back to English")
        assert(Translation.Get("Conversation", "missing.key", "Visible fallback")
            == "Visible fallback", "caller fallback remains available")
        assert(Manager.Data.PsychopatzCore.Conversation ~= nil,
            "only the requested system is loaded")
        assert(Manager.Data.PsychopatzCore.Profiler == nil,
            "unused systems stay unloaded")
        assert(readersClosed >= 3,
            "catalog readers close after each English/localized read")

        local scoped = Manager.forMod("PsychopatzCore")
        assert(scoped, "mod-scoped facade is available")
        local scopedConversation = scoped.registerSystem(
            "Conversation", "media/translation", "manifests/Conversation.json")
        assert(scopedConversation:get("UI_PsychopatzConversation_Debugger_Title")
            == "CONVERSATION GRAPH INSPECTOR",
            "scoped facade keeps manifest registration clean")

        print("psychopatz_custom_core_translation_smoke: ok")
    end)

    T.test("custom_translation_manifest", function()
        local ROOT = "Contents/mods/PsychopatzCore/"
        local SHARED = ROOT .. "common/media/lua/shared/"
        package.path = SHARED .. "?.lua;" .. package.path

        PsychopatzCore = {}
        CustomTranslationManager = nil

        local language = "TL"
        local reads = 0
        local readersClosed = 0
        local files = {
            ["media/translation/manifests/Test.json"] =
                '{"version":1,"languages":{"EN":["EN/Test/A.json","EN/Test/B.json"],"TL":["TL/Test/A.json","TL/Test/B.json"]}}',
            ["media/translation/EN/Test/A.json"] =
                '{"hello":"Hello","shared":"Shared","missing":"English fallback"}',
            ["media/translation/EN/Test/B.json"] =
                '{"bye":"Goodbye"}',
            ["media/translation/TL/Test/A.json"] =
                '{"hello":"Kumusta","shared":"Pareho"}',
            ["media/translation/TL/Test/B.json"] =
                '{"bye":"Paalam"}',
            ["media/translation/manifests/Duplicate.json"] =
                '{"version":1,"languages":{"EN":["EN/Test/A.json","EN/Test/Duplicate.json"]}}',
            ["media/translation/EN/Test/Duplicate.json"] =
                '{"hello":"Another hello"}',
            ["media/translation/manifests/Traversal.json"] =
                '{"version":1,"languages":{"EN":["../escape.json"]}}',
            ["media/translation/manifests/Missing.json"] =
                '{"version":1,"languages":{"EN":["EN/Test/Absent.json"]}}',
            ["media/translation/manifests/Malformed.json"] =
                '{"languages":{"EN":["EN/Test/A.json"]}}',
        }

        Translator = {
            getLanguage = function()
                return { toString = function() return language end }
            end,
        }

        getModFileReader = function(modID, path)
            if modID ~= "ManifestMod" then return nil end
            local text = files[path]
            if not text then return nil end
            reads = reads + 1
            local index = 0
            local closed = false
            return {
                readLine = function()
                    index = index + 1
                    local line = string.match(text, "([^\n]*)\n?", 1)
                    local start = 1
                    local current = 1
                    while current < index and start <= #text do
                        local nextStart = string.find(text, "\n", start, true)
                        if not nextStart then return nil end
                        start = nextStart + 1
                        current = current + 1
                    end
                    if start > #text then return nil end
                    line = string.match(string.sub(text, start), "^([^\n]*)")
                    return line
                end,
                close = function()
                    if not closed then
                        closed = true
                        readersClosed = readersClosed + 1
                    end
                end,
            }
        end

        local Manager = require
            "PsychopatzCore/Translation/PsychopatzCustomTranslationManager"

        local handle, reason = Manager.registerSystem({
            modID = "ManifestMod",
            systemName = "Conversation",
            basePath = "media/translation",
            manifestPath = "manifests/Test.json",
        })
        assert(handle and not reason, "explicit manifest registration succeeds")
        assert(Manager.Data.ManifestMod == nil, "manifest catalog stays lazy")
        Manager.setLanguageOverride("TL")

        assert(Manager.get("ManifestMod", "Conversation", "hello") == "Kumusta",
            "manifest shards merge in Tagalog")
        local warmedReads = reads
        assert(Manager.get("ManifestMod", "Conversation", "hello") == "Kumusta"
            and reads == warmedReads,
            "warmed manifest lookup performs no extra reader IO")
        local diagnostics = Manager.Diagnostics["ManifestMod:Conversation"]
        assert(diagnostics.manifestPath == "media/translation/manifests/Test.json"
            and diagnostics.shardCount == 2,
            "manifest diagnostics expose the explicit source and shard count")

        Manager.SetTranslationAuditEnabled(true)
        assert(Manager.get("ManifestMod", "Conversation", "missing")
            == "English fallback", "missing Tagalog keys use English fallback")
        local audit = Manager.GetTranslationAuditSnapshot()
        assert((audit.counts.english_key_fallback or 0) == 1,
            "missing localized key is audited as an English fallback")
        local coverage = Manager.GetTranslationCoverageSnapshot("TL")
        assert(coverage.counts.missing_key == 1
            and coverage.counts.extra_key == 0,
            "manifest coverage detects the missing localized key")

        language = "EN"
        Manager.setLanguageOverride("EN")
        assert(Manager.get("ManifestMod", "Conversation", "hello") == "Hello",
            "language change invalidates the active shard cache")
        assert(readersClosed > 0, "all manifest readers close after decoding")

        local conflicting = Manager.registerSystem({
            modID = "ManifestMod",
            systemName = "Conversation",
            basePath = "media/translation",
            manifestPath = "manifests/Other.json",
        })
        assert(conflicting == nil, "conflicting manifest registration is rejected")

        local function expectLoadFailure(systemName, manifestPath, expected)
            local registered = Manager.registerSystem({
                modID = "ManifestMod",
                systemName = systemName,
                basePath = "media/translation",
                manifestPath = manifestPath,
            })
            assert(registered, "failure fixture registration: " .. systemName)
            local loaded, loadReason = Manager.load("ManifestMod", systemName)
            assert(loaded == false and loadReason == expected,
                systemName .. " reports " .. expected .. " (got " .. tostring(loadReason) .. ")")
        end

        expectLoadFailure(
            "Malformed",
            "manifests/Malformed.json",
            "manifest_requires_version_1"
        )
        expectLoadFailure(
            "Traversal",
            "manifests/Traversal.json",
            "manifest_path_invalid:../escape.json"
        )
        expectLoadFailure(
            "Missing",
            "manifests/Missing.json",
            "file_missing:media/translation/EN/Test/Absent.json"
        )
        expectLoadFailure("Duplicate", "manifests/Duplicate.json", "duplicate_key:hello")

        print("psychopatz_custom_translation_manifest_smoke: ok")
    end)

    T.test("deterministic_content", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local Content = require
            "PsychopatzCore/Content/PsychopatzDeterministicContent"

        local catalog = {
            femaleFirst = { "Ada", "Bea" },
            maleFirst = { "Cal", "Dan" },
            surnames = { "North", "South" },
        }
        local first = Content.GenerateName({
            saveSeed = "save-a",
            identitySeed = "npc-a",
            gender = "female",
            namespace = "test.names",
        }, catalog)
        equal(first, Content.GenerateName({
            saveSeed = "save-a",
            identitySeed = "npc-a",
            gender = "female",
            namespace = "test.names",
        }, catalog), "same inputs remain stable")
        truthy(first == "Ada North" or first == "Bea North"
            or first == "Ada South" or first == "Bea South",
            "generated name uses the supplied catalog")
        local firstPart = string.match(first, "^(%S+)")
        local surnamePart = string.match(first, "%s+(%S+)%s*$")
        equal(Content.GenerateName({
            saveSeed = "save-a",
            identitySeed = "npc-a",
            gender = "female",
            namespace = "test.names",
            surname = "Shared",
        }, catalog), firstPart .. " Shared",
            "surname override keeps deterministic first name")
        equal(Content.GenerateName({
            saveSeed = "save-a",
            identitySeed = "npc-a",
            gender = "female",
            namespace = "test.names",
            firstName = "Relative",
        }, catalog), "Relative " .. surnamePart,
            "first-name override keeps deterministic surname")
        equal(Content.GenerateName({
            saveSeed = "save-a",
            identitySeed = "npc-a",
            gender = "female",
            namespace = "test.names",
            forename = "Relative",
            lastName = "Shared",
        }, catalog), "Relative Shared",
            "SurvivorDesc override aliases are supported")
        local changedSave = Content.GenerateName({
            saveSeed = "save-b",
            identitySeed = "npc-a",
            gender = "female",
            namespace = "test.names",
        }, catalog)
        truthy(changedSave ~= nil, "changed save seed still generates content")
        equal(Content.ResolveSaveSeed({ world = { seedString = "world-a" } }),
            "world-a", "scenario world seed is accepted")
        equal(Content.ResolveSaveSeed({ saveSeed = "explicit-a" }),
            "explicit-a", "explicit save seed takes precedence")
        equal(Content.ResolveIdentitySeed({ identity = { seed = 42 } }),
            "42", "numeric actor identity seeds remain usable")

        local previousWorldGenParams = rawget(_G, "WorldGenParams")
        WorldGenParams = {
            INSTANCE = {
                getSeedString = function()
                    return "native-save-seed"
                end,
            },
        }
        equal(Content.ResolveSaveSeed({}), "native-save-seed",
            "native WorldGenParams seed is used when no scenario seed is supplied")
        WorldGenParams = previousWorldGenParams

        local weightedValues = {
            { id = "light", weight = 1 },
            { id = "heavy", weight = 4 },
        }
        local weighted = Content.ChooseWeighted(
            weightedValues,
            { saveSeed = "save-a", identitySeed = "npc-a" },
            "test.weighted",
            "backstory"
        )
        equal(weighted.id, Content.ChooseWeighted(
            weightedValues,
            { saveSeed = "save-a", identitySeed = "npc-a" },
            "test.weighted",
            "backstory"
        ).id, "weighted projections remain stable")
        local changedProjection = false
        for index = 1, 32 do
            local value = Content.ChooseWeighted(
                weightedValues,
                {
                    saveSeed = "save-projection-" .. tostring(index),
                    identitySeed = "npc-a",
                },
                "test.weighted",
                "backstory"
            )
            if value.id ~= weighted.id then
                changedProjection = true
                break
            end
        end
        truthy(changedProjection,
            "save seed participates in weighted content projections")

        local factoryCalls = 0
        SurvivorFactory = {
            FemaleForenames = { "CoreNativeAda" },
            MaleForenames = { "CoreNativeCal" },
            Surnames = { "CoreNativeNorth" },
            CreateSurvivor = function()
                factoryCalls = factoryCalls + 1
                error("deterministic content must not create a native survivor")
            end,
        }
        local nativeCatalog = Content.NativeNameCatalog()
        equal(nativeCatalog.source, "project_zomboid_survivor_factory",
            "native catalog is reported")
        local nativeName = Content.GenerateName({
            saveSeed = "save-a",
            identitySeed = "native-a",
            gender = "female",
            namespace = "test.native_names",
        })
        truthy(string.find(nativeName, "CoreNative", 1, true) ~= nil,
            "native catalog is used by the Core generator")
        equal(factoryCalls, 0, "native catalog selection never creates a survivor")

        print("psychopatz_deterministic_content_smoke: PASS")
    end)

    T.test("diagnostics", function()
        -- uses shared kernel T
        T.addPackagePaths()

        -- Smoke test for P8 Diagnostics and Mechanical Assertions

        package.path = table.concat({
            (T.layerRoot("common_shared") .. "?.lua"),
            (T.layerRoot("runtime_shared") .. "?.lua"),
            package.path,
        }, ";")

        -- Mock globals
        Events = setmetatable({}, {
            __index = function(t, k)
                local h = { Add = function() end, Remove = function() end }
                rawset(t, k, h)
                return h
            end
        })
        isClient = function() return false end
        isServer = function() return false end
        getText = function(s) return s end

        local Core = require "PsychopatzCore/00_PsychopatzCore_Init"
        local Kernel = Core.Capabilities
        local Diagnostics = Kernel.Diagnostics

        assert(Diagnostics ~= nil, "Diagnostics module missing")

        -- 1. Report before activation
        local report = Kernel.Report()
        assert(report["core.inventory"] ~= nil, "core.inventory missing in report")
        assert(report["core.traits"] ~= nil, "core.traits missing in report")
        assert(report["core.traits"].state == "REGISTERED", "core.traits should be REGISTERED initially")

        -- 2. Explain on unrequested capability
        local explanationUnrequested = Kernel.Explain("core.traits")
        assert(string.find(explanationUnrequested, "REGISTERED", 1, true) ~= nil, "Explain should mention REGISTERED: " .. explanationUnrequested)
        assert(string.find(explanationUnrequested, "0 consumers", 1, true) ~= nil, "Explain should mention 0 consumers: " .. explanationUnrequested)

        -- 3. AssertRegistered helper
        assert(Diagnostics.AssertRegistered("core.zombie_kill_detector") == true, "AssertRegistered should succeed for unrequested capability")

        -- 4. Activate capability and inspect explanation & assertion
        local ok, facade = Kernel.Require("core.inventory", "DT_SmokeConsumer")
        assert(ok == true, "Require core.inventory failed")

        local explanationActive = Kernel.Explain("core.inventory")
        assert(string.find(explanationActive, "ACTIVE", 1, true) ~= nil, "Explain should report ACTIVE: " .. explanationActive)
        assert(string.find(explanationActive, "DT_SmokeConsumer", 1, true) ~= nil, "Explain should mention requesting consumer: " .. explanationActive)

        -- 5. AssertActive helper
        assert(Diagnostics.AssertActive("core.inventory", "DT_SmokeConsumer") == true, "AssertActive should succeed for active consumer")

        print("psychopatz diagnostics smoke: ok")
    end)

    T.test("food_state", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local Inventory = require "PsychopatzCore/Inventory/PsychopatzInventory"
        local Portable = Inventory.PortableItemState
        local Types = Inventory.ItemTypeRegistry
        local C = require "PsychopatzCore/Inventory/PsychopatzInventoryConstants"
        local Util = require "PsychopatzCore/Inventory/PsychopatzInventoryUtil"

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(value, label)
            if not value then error(label or "expected truthy") end
        end

        local function makeFood(fullType)
            local item = {
                fullType = fullType, age = 1.25, cooked = true, burnt = false,
                frozen = false, freezingTime = 12, hungChange = -0.2,
                thirstChange = -0.1, dangerousUncooked = true, poison = true,
                poisonDetectionLevel = 3, poisonLevelForRecipe = 2,
                poisonPower = 5, rottenTime = 0.25, cookedInMicrowave = true,
                tainted = true, fertilized = true, fertilizedTime = 4,
                heat = 2, lastCookMinute = 12, cookingTime = 9,
                foodLastAgedHours = 42, foodCreatedAtHours = 41,
                calories = 720, carbohydrates = 72, proteins = 18, lipids = 36,
                weight = 0.5,
            }
            function item:getFullType() return self.fullType end
            function item:getActualWeight() return self.weight end
            function item:getWeight() return self.weight end
            function item:getModData() return {} end
            function item:getAge() return self.age end
            function item:setAge(value) self.age = value end
            function item:isCooked() return self.cooked end
            function item:setCooked(value) self.cooked = value end
            function item:isBurnt() return self.burnt end
            function item:setBurnt(value) self.burnt = value end
            function item:isFrozen() return self.frozen end
            function item:setFrozen(value) self.frozen = value end
            function item:getFreezingTime() return self.freezingTime end
            function item:setFreezingTime(value) self.freezingTime = value end
            function item:getHungChange() return self.hungChange end
            function item:setHungChange(value) self.hungChange = value end
            function item:getThirstChange() return self.thirstChange end
            function item:setThirstChange(value) self.thirstChange = value end
            function item:getCalories() return self.calories end
            function item:setCalories(value) self.calories = value end
            function item:getCarbohydrates() return self.carbohydrates end
            function item:setCarbohydrates(value) self.carbohydrates = value end
            function item:getProteins() return self.proteins end
            function item:setProteins(value) self.proteins = value end
            function item:getLipids() return self.lipids end
            function item:setLipids(value) self.lipids = value end
            function item:isbDangerousUncooked() return self.dangerousUncooked end
            function item:setbDangerousUncooked(value) self.dangerousUncooked = value end
            function item:isPoison() return self.poison end
            function item:getPoisonDetectionLevel() return self.poisonDetectionLevel end
            function item:setPoisonDetectionLevel(value) self.poisonDetectionLevel = value end
            function item:getPoisonLevelForRecipe() return self.poisonLevelForRecipe end
            function item:setPoisonLevelForRecipe(value) self.poisonLevelForRecipe = value end
            function item:getPoisonPower() return self.poisonPower end
            function item:setPoisonPower(value) self.poisonPower = value end
            function item:getRottenTime() return self.rottenTime end
            function item:setRottenTime(value) self.rottenTime = value end
            function item:isCookedInMicrowave() return self.cookedInMicrowave end
            function item:setCookedInMicrowave(value) self.cookedInMicrowave = value end
            function item:isTainted() return self.tainted end
            function item:setTainted(value) self.tainted = value end
            function item:isFertilized() return self.fertilized end
            function item:setFertilized(value) self.fertilized = value end
            function item:getFertilizedTime() return self.fertilizedTime end
            function item:setFertilizedTime(value) self.fertilizedTime = value end
            function item:getHeat() return self.heat end
            function item:setHeat(value) self.heat = value end
            function item:getLastCookMinute() return self.lastCookMinute end
            function item:setLastCookMinute(value) self.lastCookMinute = value end
            function item:getCookingTime() return self.cookingTime end
            function item:setCookingTime(value) self.cookingTime = value end
            item.isFood = true
            return item
        end

        Types.load(nil)
        Types.scan({ "Base.Apple" })
        local source = makeFood("Base.Apple")
        local encoded = Inventory.encodeItem(source, 1)
        truthy(encoded, "food record encodes")
        truthy(Util.hasFlag(encoded[C.FLAGS], C.FLAG_FOOD),
            "food codec selected")
        truthy(encoded[C.STATE][1][8],
            "optional food fields use a compact presence mask")
        truthy(Util.hasFlag(encoded[C.STATE][1][8], 8192),
            "food lifecycle checkpoint is persisted in the food codec")
        truthy(Util.hasFlag(encoded[C.STATE][1][8], 16384),
            "food creation anchor is persisted in the food codec")

        local decoded = Inventory.decodeItem(encoded, function()
            return makeFood("Base.Apple")
        end)
        truthy(decoded, "food record decodes")
        equal(decoded:getAge(), 1.25, "age restored")
        equal(decoded.poisonPower, 5, "poison power restored")
        equal(decoded.tainted, true, "taint restored")
        equal(decoded.fertilizedTime, 4, "fertilized time restored")
        equal(decoded:getCookingTime(), 9, "cooking time restored")
        equal(decoded:getCalories(), 720, "calories restored")
        equal(decoded:getCarbohydrates(), 72, "carbohydrates restored")
        equal(decoded:getProteins(), 18, "proteins restored")
        equal(decoded:getLipids(), 36, "lipids restored")
        equal(decoded.foodLastAgedHours, 42, "lifecycle checkpoint restored")
        equal(decoded.foodCreatedAtHours, 41, "food creation anchor restored")

        local state = { age = 0, frozen = false }
        local profile = { food = true, offAge = 1, offAgeMax = 2 }
        local changed, status = Portable.AdvanceFoodState(
            state, profile, 0, { foodRotSpeed = 1 }
        )
        truthy(changed, "lifecycle initializes checkpoint")
        changed, status = Portable.AdvanceFoodState(
            state, profile, 24, { foodRotSpeed = 1 }
        )
        truthy(changed, "lifecycle advances age")
        equal(state.age, 1, "lifecycle age uses days")
        equal(status.stale, true, "lifecycle status derives stale state")

        local frozenState = { age = 0.25, frozen = true, freezingTime = 100 }
        changed = Portable.AdvanceFoodState(
            frozenState, profile, 0, { foodRotSpeed = 1, keepFrozen = true }
        )
        truthy(changed, "freezer policy initializes checkpoint")
        Portable.AdvanceFoodState(
            frozenState, profile, 240, { foodRotSpeed = 1, keepFrozen = true }
        )
        equal(frozenState.age, 0.25, "freezer policy stops food aging")
        equal(frozenState.frozen, true, "freezer policy preserves frozen state")

        local thawingState = { age = 0.25, frozen = true, freezingTime = 100 }
        Portable.AdvanceFoodState(
            thawingState, profile, 0, { foodRotSpeed = 1 }
        )
        Portable.AdvanceFoodState(
            thawingState, profile, 2, { foodRotSpeed = 1 }
        )
        equal(thawingState.frozen, false, "ambient policy thaws food")

        print("psychopatz_food_state_smoke: PASS")
    end)

    T.test("grid_region", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function equal(actual, expected, message)
            if actual ~= expected then
                error((message or "assertion failed") .. ": expected "
                    .. tostring(expected) .. ", got " .. tostring(actual))
            end
        end

        package.path = table.concat({
            (T.layerRoot("common_shared") .. "?.lua"),
            (T.layerRoot("runtime_shared") .. "?.lua"),
            package.path,
        }, ";")

        -- Build 42's Kahlua sandbox does not expose the global next() helper.
        next = nil

        local GridRegion = require "PsychopatzCore/World/PC_GridRegion"
        local Editor = require "PsychopatzCore/World/PC_GridRegionEditor"
        local Zones = require "PsychopatzCore/World/PC_ZoneRegistry"

        local rectangle = Editor.rectangle(5, 6, 7, 8, 0)
        equal(GridRegion.countTiles(rectangle), 9, "editor rectangle")
        local edited = Editor.apply(rectangle, Editor.point(8, 8, 0), "add")
        edited = Editor.apply(edited, Editor.point(6, 7, 0), "erase")
        equal(GridRegion.countTiles(edited), 9, "editor add and erase")
        local moved = Editor.translate(edited, 10, -2)
        equal(GridRegion.containsPoint(moved, 15, 4, 0), true, "editor translate")

        local normalized = GridRegion.normalize({ levels = { [0] = { rows = {
            [10] = { 10, 15, 14, 20, 21, 25, 40, 39, 9 },
        } } } })
        equal(#normalized.levels[0].rows[10], 2, "normalization span count")
        equal(normalized.levels[0].rows[10][1], 10, "normalization minimum")
        equal(normalized.levels[0].rows[10][2], 25, "normalization maximum")

        local lShape = { levels = { [0] = { rows = {
            [0] = { 0, 3 }, [1] = { 0, 0 }, [2] = { 0, 0 },
        } } } }
        equal(GridRegion.countTiles(lShape), 6, "L shape tile count")
        equal(GridRegion.containsPoint(lShape, 3, 0, 0), true, "point membership")
        equal(GridRegion.containsPoint(lShape, 3, 1, 0), false, "point rejection")
        equal(GridRegion.isConnected(lShape, 4), true, "L shape connected")

        local hole = { levels = { [0] = { rows = {
            [0] = { 0, 2 }, [1] = { 0, 0, 2, 2 }, [2] = { 0, 2 },
        } } } }
        equal(GridRegion.countTiles(hole), 8, "hole tile count")
        equal(GridRegion.isConnected(hole), true, "ring around hole connected")

        local island = { levels = { [0] = { rows = {
            [0] = { 0, 1 }, [1] = { 2, 3 },
        } } } }
        equal(GridRegion.componentCount(island), 2, "diagonal does not connect")

        local added = GridRegion.union(lShape, { levels = { [0] = { rows = {
            [1] = { 1, 2 },
        } } } })
        equal(GridRegion.countTiles(added), 8, "union")
        equal(GridRegion.countTiles(GridRegion.intersection(added, lShape)), 6,
            "intersection")
        equal(GridRegion.countTiles(GridRegion.subtract(added, lShape)), 2,
            "subtraction")
        equal(GridRegion.containsRegion(added, lShape), true, "region containment")

        Zones.import({ byID = {} })
        local ok, zone = Zones.register({
            id = "test", ownerType = "test", ownerId = "owner",
            type = "shape", geometry = hole,
        })
        equal(ok, true, "zone registration")
        equal(zone.cachedTileCount, 8, "zone cached count")
        equal(#Zones.queryPoint(0, 0, 0, "shape"), 1, "indexed query")
        equal(#Zones.queryPoint(1, 1, 0, "shape"), 0, "indexed hole query")
        local previousRevision = zone.revision
        ok, zone = Zones.updateGeometry("test", lShape, previousRevision)
        equal(ok, true, "zone geometry update")
        equal(zone.revision, previousRevision + 1, "zone revision")

        print("psychopatz_grid_region_smoke: ok")
    end)

    T.test("helicopter_episode", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.installMemoryStorage()

        local SHARED_ROOT = T.layerRoot("common_shared")
        local VERSIONED_ROOT = T.layerRoot("runtime_shared")
        package.path = VERSIONED_ROOT .. "?.lua;" .. SHARED_ROOT .. "?.lua;" .. package.path

        local function eq(actual, expected, label)
            if actual ~= expected then
                error((label or "eq") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function truthy(val, label)
            if not val then error(label or "expected truthy") end
        end

        local function falsy(val, label)
            if val then error((label or "expected falsy") .. " got=" .. tostring(val)) end
        end

        local mockClockHours = 100
        local mockModData = {}
        local heliState = { active = false, x = 8050, y = 11550 }
        local everyTenMinutesHandlers = {}

        ModData = {
            getOrCreate = function(key)
                mockModData[key] = mockModData[key] or {}
                return mockModData[key]
            end,
            get = function(key)
                return mockModData[key]
            end,
        }

        Events = {
            EveryTenMinutes = {
                Add = function(fn) everyTenMinutesHandlers[#everyTenMinutesHandlers + 1] = fn end,
            },
        }

        function getWorld()
            return {
                helicopter = {
                    isActive = function() return heliState.active end,
                    x = heliState.x,
                    y = heliState.y,
                },
            }
        end

        -- Update coordinates cleanly when testing movement
        local function setHeli(active, x, y)
            heliState.active = active
            heliState.x = x or heliState.x
            heliState.y = y or heliState.y
        end

        function getGameTime()
            return {
                getWorldAgeHours = function() return mockClockHours end,
            }
        end

        PsychopatzCore = {}
        local Core = require "PsychopatzCore/00_PsychopatzCore_Init"
        local ScopedEvents = Core.ScopedWorldEvents
        local Observer = Core.VanillaEventObserver
        local Adapter = Core.WorldEventAdapter
        local Location = Core.WorldEventLocation
        local WorldKnowledge = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"

        ScopedEvents.Reset()
        Observer.Reset()
        WorldKnowledge.Reset()
        Location.ClearProviders()

        Location.RegisterProvider("heli_settlements", function(x, y)
            if x >= 8000 and x <= 8200 and y >= 11400 and y <= 11600 then
                return {
                    settlementID = "settlement:rosewood",
                    regionID = "region_south",
                    label = "Rosewood",
                    kind = "settlement",
                }
            end
            return nil
        end, 10)

        local regCount = 0
        ScopedEvents.OnEventRegistered(function()
            regCount = regCount + 1
        end, { id = "count_heli_writes" })

        local function heliReader()
            return {
                isActive = function() return heliState.active end,
                x = heliState.x,
                y = heliState.y,
            }
        end

        -- 1. Inactive -> nothing written
        local idleRes, idleStatus = Adapter.ObserveHelicopter(mockClockHours, { helicopter = heliReader() })
        falsy(idleRes, "inactive helicopter creates no episode")
        eq(idleStatus, "helicopter_inactive", "inactive status")

        -- 2. Inactive -> active starts ONE regional episode + ONE canonical fact
        setHeli(true, 8050, 11550)
        mockClockHours = 101
        local startRes = assert(Adapter.ObserveHelicopter(mockClockHours, { helicopter = heliReader() }))
        eq(startRes.action, "started", "helicopter episode started")
        eq(regCount, 1, "start performs 1 scoped event registration")
        eq(ScopedEvents.GetStats().activeCount, 1, "single canonical helicopter event")

        local ev = ScopedEvents.Get(startRes.eventID)
        truthy(ev ~= nil, "helicopter scoped event active")
        eq(ev.scope, "region", "helicopter uses regional scope when resolved")
        eq(ev.scopeID, "region_south", "helicopter regional scopeID")
        local fact = WorldKnowledge.Ledger.Get(WorldKnowledge.LedgerState, startRes.factID)
        truthy(fact ~= nil, "canonical helicopter fact published")
        eq(fact.payload.sampleCount, 1, "initial sampleCount = 1")

        -- 3. Active within same coarse 100x100 bucket -> ZERO persistent writes
        for i = 1, 10 do
            setHeli(true, 8050 + i, 11550 - i)
            mockClockHours = 101 + i * 0.01
            local sameRes, sameStatus = Adapter.ObserveHelicopter(mockClockHours, { helicopter = heliReader() })
            falsy(sameRes, "same bucket skips write")
            eq(sameStatus, "same_coarse_region", "same coarse region status")
        end
        eq(regCount, 1, "10 small moves in same bucket caused 0 extra writes")

        -- 4. Meaningful coarse moves across 8 buckets -> capped at MAX_EPISODE_SAMPLES = 5
        for step = 1, 8 do
            setHeli(true, 8500 + step * 350, 11550)
            mockClockHours = 102 + step * 0.05
            local moveRes = Adapter.ObserveHelicopter(mockClockHours, { helicopter = heliReader() })
            truthy(moveRes and moveRes.action == "updated", "coarse move updates canonical episode")
        end
        local updatedFact = WorldKnowledge.Ledger.Get(WorldKnowledge.LedgerState, startRes.factID)
        eq(updatedFact.payload.sampleCount, Observer.MAX_EPISODE_SAMPLES,
            "helicopter sample count strictly capped at MAX_EPISODE_SAMPLES=5")
        eq(ScopedEvents.GetStats().activeCount, 1, "still only ONE active helicopter event")

        -- 5. Save & reload while active preserves episode identity without duplicating
        assert(ScopedEvents.SaveToModData({ nowHours = mockClockHours }))
        local savedWkg = WorldKnowledge.ToPayload()
        ScopedEvents.Reset()
        Observer.Reset()
        WorldKnowledge.Reset()
        assert(ScopedEvents.LoadFromModData({ nowHours = mockClockHours + 0.1 }))
        assert(WorldKnowledge.FromPayload(savedWkg, { now = mockClockHours + 0.1 }))

        local samePostReload, samePostStatus = Adapter.ObserveHelicopter(mockClockHours + 0.2, {
            helicopter = heliReader(),
        })
        falsy(samePostReload, "post-reload same area does NOT duplicate episode")
        eq(samePostStatus, "same_coarse_region", "post-reload same area status")
        eq(Observer.GetHelicopterState().episodeSeq, 1, "episodeSeq stays 1 across reload")

        -- 6. Active -> inactive ends episode cleanly and moves to history
        setHeli(false, heliState.x, heliState.y)
        mockClockHours = 103
        local endRes = assert(Adapter.ObserveHelicopter(mockClockHours, { helicopter = heliReader() }))
        eq(endRes.action, "ended", "helicopter episode ended")
        falsy(ScopedEvents.Get(startRes.eventID), "ended helicopter removed from active events")
        eq(#ScopedEvents.GetHistory(10), 1, "ended helicopter archived in history")
        local endedFact = WorldKnowledge.Ledger.Get(WorldKnowledge.LedgerState, startRes.factID)
        eq(endedFact.payload.phase, "end", "canonical fact marked end")

        -- 7. Next overflight increments episodeSeq cleanly
        setHeli(true, 10620, 10020)
        mockClockHours = 120
        local nextRes = assert(Adapter.ObserveHelicopter(mockClockHours, { helicopter = heliReader() }))
        eq(nextRes.action, "started", "second helicopter overflight starts new episode")
        eq(Observer.GetHelicopterState().episodeSeq, 2, "second episode increments seq to 2")

        print("psychopatz_helicopter_episode_smoke: OK")
    end)

    T.test("image_resolver", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.path("runtime_client", "PsychopatzCore/")

        local function assertEqual(actual, expected, label)
            if actual ~= expected then
                error((label or "assertEqual") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        PsychopatzCore = { UI = {} }
        local itemTexture = {}
        local scriptTexture = {}
        local factoryTexture = {}
        local instanceTexture = {}
        local moveableTexture = {}
        local pathTexture = {}
        local placeholderTexture = {}
        function placeholderTexture:getName() return "Question_Highlight" end
        local questionOnTexture = {}
        function questionOnTexture:getName() return "Question_On" end
        local itemCalls = 0
        local pathCalls = 0

        getItemTex = function(fullType)
            itemCalls = itemCalls + 1
            if fullType == "Base.Axe" then return itemTexture end
            if fullType == "Base.PlaceholderBox" then return placeholderTexture end
            if fullType == "Base.MoveableAppliance" then return questionOnTexture end
            return nil
        end

        local scriptItems = {
            ["Base.Toolbox"] = {
                getIcon = function() return "Toolbox.png" end,
            },
            ["Base.BoxVariant"] = {
                getIconsForTexture = function() return { "BoxVariant" } end,
            },
            ["Base.PlaceholderBox"] = {
                getIcon = function() return "PlaceholderBox.png" end,
            },
            ["Base.MoveableAppliance"] = {
                getNormalTexture = function() return questionOnTexture end,
            },
        }
        function getScriptManager()
            return {
                getItem = function(_, fullType) return scriptItems[fullType] end,
            }
        end

        InventoryItemFactory = {
            CreateItem = function(fullType)
                if fullType == "Base.FactoryIconBox" then
                    return {
                        getIcon = function() return "FactoryIcon.png" end,
                    }
                end
                if fullType ~= "Base.FactoryBox" then return nil end
                return {
                    getTex = function() return factoryTexture end,
                }
            end,
        }
        function instanceItem(fullType)
            if fullType ~= "Base.InstanceBox" then return nil end
            return {
                getTex = function() return instanceTexture end,
            }
        end
        local createItem = InventoryItemFactory.CreateItem
        InventoryItemFactory.CreateItem = function(fullType)
            if fullType == "Base.MoveableAppliance" then
                return {
                    getTex = function() return moveableTexture end,
                }
            end
            return createItem(fullType)
        end

        tryGetTexture = function(path)
            pathCalls = pathCalls + 1
            return path == "media/ui/test.png" and pathTexture or nil
        end
        getTexture = function(path)
            if path == "Item_FactoryIcon" then return scriptTexture end
            if path == "Item_Toolbox" then return scriptTexture end
            if path == "Item_BoxVariant" then return scriptTexture end
            if path == "Item_PlaceholderBox" then return scriptTexture end
            return nil
        end

        local Resolver = dofile(ROOT .. "UI/Components/PsychopatzImageResolver.lua")
        assertEqual(Resolver.ResolveItemTexture("Base.Axe"), itemTexture,
            "item texture resolves")
        assertEqual(Resolver.ResolveItemTexture("Base.Axe"), itemTexture,
            "item texture cache resolves")
        assertEqual(itemCalls, 1, "item texture is looked up once")
        assertEqual(Resolver.ResolveItemTexture("Base.Missing"), nil,
            "missing item texture is safe")
        assertEqual(Resolver.ResolveItemTexture("Base.Missing"), nil,
            "missing item texture cache is safe")
        assertEqual(itemCalls, 2, "missing item texture is looked up once")
        assertEqual(Resolver.ResolveItemTexture("Base.PlaceholderBox"), scriptTexture,
            "placeholder item texture falls through to script icon")
        assertEqual(Resolver.ResolveItemTexture("Base.MoveableAppliance"), moveableTexture,
            "moveable item texture falls through to instantiated item icon")
        assertEqual(Resolver.ResolveItemTexture("Base.Toolbox"), scriptTexture,
            "script-defined container icon resolves through icon name variants")
        assertEqual(Resolver.ResolveItemTexture("Base.BoxVariant"), scriptTexture,
            "script-defined icon variants resolve")
        assertEqual(Resolver.ResolveItemTexture("Base.FactoryBox"), factoryTexture,
            "inventory factory icon fallback resolves")
        assertEqual(Resolver.ResolveItemTexture("Base.FactoryIconBox"), scriptTexture,
            "inventory factory icon-name fallback resolves")
        assertEqual(Resolver.ResolveItemTexture("Base.InstanceBox"), instanceTexture,
            "instance-item icon fallback resolves")

        local element = {}
        function element:drawTextureScaledAspect(texture, x, y, width, height, alpha)
            self.drawn = { texture = texture, x = x, y = y, width = width,
                height = height, alpha = alpha }
        end
        function element:drawItemIcon(item, x, y, alpha, width, height)
            self.nativeDrawn = { item = item, x = x, y = y, alpha = alpha,
                width = width, height = height }
        end
        assertEqual(Resolver.DrawItemIcon(element, "Base.Axe", 8, 9, 34, 35, 0.8),
            itemTexture, "item icon draw returns texture")
        assertEqual(element.drawn.texture, itemTexture, "item icon draws resolved texture")
        assertEqual(element.drawn.alpha, 0.8, "item icon preserves alpha")
        element.nativeDrawn = nil
        assertEqual(Resolver.DrawItemIcon(element, "Base.MoveableAppliance", 10, 11,
            36, 37, 0.7), moveableTexture,
            "moveable item icon draw returns texture")
        assertEqual(element.nativeDrawn.x, 10, "moveable item uses native icon renderer")
        assertEqual(element.nativeDrawn.alpha, 0.7,
            "native item icon renderer preserves alpha")
        pathCalls = 0
        assertEqual(Resolver.Resolve("media/ui/test.png"), pathTexture,
            "path texture resolves")
        assertEqual(Resolver.Resolve("media/ui/test.png"), pathTexture,
            "path texture cache resolves")
        assertEqual(pathCalls, 1, "path texture is looked up once")
        assertEqual(Resolver.DrawItemIcon({}, "Base.Missing", 0, 0, 1, 1), nil,
            "item icon drawing is safe without texture or draw method")

        Resolver.ClearCache()
        local callsBeforeClear = itemCalls
        assertEqual(Resolver.ResolveItemTexture("Base.Axe"), itemTexture,
            "cache clear permits a fresh item lookup")
        assertEqual(itemCalls, callsBeforeClear + 1,
            "cache clear resets item texture cache")

        print("psychopatz_image_resolver_smoke: ok")
    end)

    T.test("json", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("common_shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"

        local function assertEqual(actual, expected, message)
            assert(actual == expected,
                message .. ": expected " .. tostring(expected)
                .. ", got " .. tostring(actual))
        end

        local decoded = Json.Decode(
            "\239\187\191{\"text\":\"line\\n\\u0041\","
            .. "\"items\":[true,false,null,3.5],"
            .. "\"emoji\":\"\\uD83D\\uDE00\"}",
            { preserveNull = true }
        )
        assert(decoded, "bounded JSON document should decode")
        assertEqual(decoded.text, "line\nA", "escaped text")
        assertEqual(decoded.items[1], true, "boolean array value")
        assertEqual(decoded.items[2], false, "false array value")
        assertEqual(decoded.items[3], Json.NULL, "preserved null marker")
        assertEqual(decoded.items[4], 3.5, "number array value")
        assert(#decoded.emoji == 4, "surrogate pair should produce UTF-8")

        local encoded = Json.Encode({ b = "line\n", a = 2 })
        assertEqual(encoded, '{"a":2,"b":"line\\n"}', "stable object encoding")

        local nullEncoded = Json.Encode({ value = Json.NULL, nested = { Json.NULL } })
        assertEqual(nullEncoded, '{"nested":[null],"value":null}',
            "null marker encoding")

        local _, duplicateReason = Json.Decode('{"a":1,"a":2}')
        assert(string.find(duplicateReason, "duplicate key", 1, true),
            "duplicate key rejection")
        local _, collectionReason = Json.Decode("[1,2]", { maxCollection = 1 })
        assert(string.find(collectionReason, "collection limit", 1, true),
            "collection limit")
        local _, surrogateReason = Json.Decode('"\\uD800"')
        assert(string.find(surrogateReason, "unpaired unicode surrogate", 1, true),
            "unpaired surrogate rejection")
        local _, typeReason = Json.Decode(42)
        assertEqual(typeReason, "json text required", "decode type validation")

        print("psychopatz json: ok")
    end)

    T.test("kernel", function()
        -- uses shared kernel T
        T.addPackagePaths()

        -- Smoke test for PsychopatzCore Minimal Kernel (P1 acceptance)

        package.path = table.concat({
            (T.layerRoot("common_shared") .. "?.lua"),
            (T.layerRoot("runtime_shared") .. "?.lua"),
            package.path,
        }, ";")

        local Kernel = require "PsychopatzCore/Kernel/PC_Kernel"
        local Registry = Kernel.Registry
        local Resolver = Kernel.Resolver
        local Lifecycle = Kernel.Lifecycle
        local STATES = Kernel.STATES

        local function assertEqual(actual, expected, msg)
            if actual ~= expected then
                error((msg or "mismatch") .. ": expected=" .. tostring(expected) .. " actual=" .. tostring(actual))
            end
        end

        -- 1. Kernel Boot Isolation
        -- Before InitCatalog, registry is empty
        assertEqual(Kernel.catalogInitialized, false, "catalog should not be initialized yet")
        Kernel.InitCatalog()
        assertEqual(Kernel.catalogInitialized, true, "catalog should now be initialized")

        local allStates = Kernel.GetAllStatus()
        local registeredCount = 0
        for id, state in pairs(allStates) do
            registeredCount = registeredCount + 1
            assertEqual(state.state, STATES.REGISTERED, "capability " .. id .. " should be REGISTERED, not loaded")
            assertEqual(state.totalConsumers, 0, "capability " .. id .. " should have 0 consumers")
        end
        assert(registeredCount >= 25, "expected at least 25 registered capabilities")

        -- 2. Mock Capabilities for strict contract & lifecycle testing
        local activated = {}
        local deactivated = {}
        local loaded = {}

        Registry.Register({
            id = "test.base",
            domain = "Test",
            roles = { shared = true },
            load = function()
                table.insert(loaded, "test.base")
                return { name = "BaseModule" }
            end,
            activate = function()
                table.insert(activated, "test.base")
            end,
            deactivate = function()
                table.insert(deactivated, "test.base")
            end,
        })

        Registry.Register({
            id = "test.dependent",
            domain = "Test",
            roles = { shared = true },
            depends = { "test.base" },
            load = function()
                table.insert(loaded, "test.dependent")
                return { name = "DependentModule" }
            end,
            activate = function()
                table.insert(activated, "test.dependent")
            end,
            deactivate = function()
                table.insert(deactivated, "test.dependent")
            end,
        })

        -- Before activation, nothing was loaded or activated
        assertEqual(#loaded, 0, "no module should be loaded before require")
        assertEqual(#activated, 0, "no callback should be activated before require")

        -- 3. Demand-driven activation & dependency closure
        local ok, facade = Kernel.Require("test.dependent", "ConsumerA")
        assertEqual(ok, true, "Require test.dependent failed")

        -- Verify topological ordering: test.base loaded and activated BEFORE test.dependent
        assertEqual(#loaded, 2, "both base and dependent should be loaded")
        assertEqual(loaded[1], "test.base", "base must load before dependent")
        assertEqual(loaded[2], "test.dependent", "dependent loads second")

        assertEqual(#activated, 2, "both base and dependent should be activated")
        assertEqual(activated[1], "test.base", "base must activate before dependent")
        assertEqual(activated[2], "test.dependent", "dependent activates second")

        local stateDep = Kernel.GetStatus("test.dependent")
        assertEqual(stateDep.state, STATES.ACTIVE, "dependent state should be ACTIVE")
        assertEqual(stateDep.totalConsumers, 1, "dependent totalConsumers should be 1")

        local stateBase = Kernel.GetStatus("test.base")
        assertEqual(stateBase.state, STATES.ACTIVE, "base state should be ACTIVE")
        assertEqual(stateBase.totalConsumers, 1, "base totalConsumers should be 1")

        -- 4. Multi-consumer reference counting
        local ok2 = Kernel.Require("test.dependent", "ConsumerB")
        assertEqual(ok2, true, "second require should succeed")
        assertEqual(Kernel.GetStatus("test.dependent").totalConsumers, 2, "totalConsumers should be 2")

        -- Release ConsumerA: should remain ACTIVE because ConsumerB still holds it
        Kernel.Release("test.dependent", "ConsumerA")
        assertEqual(Kernel.GetStatus("test.dependent").state, STATES.ACTIVE, "should remain ACTIVE with 1 consumer")
        assertEqual(Kernel.GetStatus("test.dependent").totalConsumers, 1, "totalConsumers should now be 1")
        assertEqual(#deactivated, 0, "deactivate should not run while consumers remain")

        -- Release ConsumerB: now reaches 0 consumers -> becomes DORMANT
        Kernel.Release("test.dependent", "ConsumerB")
        assertEqual(Kernel.GetStatus("test.dependent").state, STATES.DORMANT, "should transition to DORMANT")
        assertEqual(Kernel.GetStatus("test.dependent").totalConsumers, 0, "totalConsumers should be 0")
        assertEqual(#deactivated, 1, "deactivate should run once on last release")
        assertEqual(deactivated[1], "test.dependent", "dependent was deactivated")

        -- 5. Cycle Detection
        Registry.Register({
            id = "cycle.a",
            roles = { shared = true },
            depends = { "cycle.b" },
        })
        Registry.Register({
            id = "cycle.b",
            roles = { shared = true },
            depends = { "cycle.c" },
        })
        Registry.Register({
            id = "cycle.c",
            roles = { shared = true },
            depends = { "cycle.a" },
        })

        local cycleOk, cycleErr = Resolver.ResolveClosure(Registry, "cycle.a")
        assertEqual(cycleOk, nil, "cycle should fail resolution")
        assert(string.find(cycleErr, "cycle detected", 1, true) ~= nil, "error should report cycle detected: " .. tostring(cycleErr))

        -- 6. Role Eligibility Enforcement
        Registry.Register({
            id = "role.server_only",
            roles = { server = true },
            load = function() return true end,
        })

        local clientOnlyRoles = { shared = true, client = true }
        local roleOk, roleErr = Resolver.ResolveClosure(Registry, "role.server_only", clientOnlyRoles)
        assertEqual(roleOk, nil, "server_only capability should fail on client role")
        assert(string.find(roleErr, "not eligible", 1, true) ~= nil, "error should report role ineligibility: " .. tostring(roleErr))

        local serverRoles = { shared = true, server = true }
        local srvClosure, srvErr = Resolver.ResolveClosure(Registry, "role.server_only", serverRoles)
        assert(srvClosure ~= nil, "server_only capability should succeed on server role: " .. tostring(srvErr))
        assertEqual(srvClosure[1], "role.server_only", "closure contains server_only")

        print("psychopatz kernel smoke: ok")
    end)

    T.test("keybinds", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT =
            T.path("runtime_client", "PsychopatzCore/")

        local function equal(actual, expected, message)
            if actual ~= expected then
                error((message or "mismatch") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local now = 1000
        local downKey = 0
        local pressedKey = 0
        local bootCount = 0
        local tickCount = 0

        getKeyCode = function(name)
            local keys = { T = 20, G = 34, D = 44, H = 50 }
            return keys[name] or 34
        end
        getTimeInMillis = function() return now end
        -- Exercise the same numeric Keyboard API available in the game runtime.
        -- The globals below intentionally report false so the raw Keyboard fallback
        -- is covered as well. This mirrors multiplayer chat/text-entry suppression.
        Keyboard = {
            isKeyDown = function(key) return key == downKey end,
            isKeyPressed = function(key) return key == pressedKey end,
        }
        isKeyDown = function() return false end
        isKeyPressed = function() return false end
        getText = function(key) return key end

        Events = {
            OnGameBoot = {
                Add = function(callback) Events.boot = callback end,
            },
            OnTick = {
                Add = function(callback)
                    Events.tick = callback
                    tickCount = tickCount + 1
                end,
            },
        }

        local options = {
            data = {},
            dict = {},
        }
        function options:addTitle(name)
            self.data[#self.data + 1] = { type = "title", name = name }
        end
        function options:addKeyBind(id, name, key, tooltip)
            local option = {
                id = id,
                name = name,
                key = key,
                defaultkey = key,
                tooltip = tooltip,
            }
            function option:getValue() return self.key end
            function option:setValue(v) self.key = v end
            self.data[#self.data + 1] = option
            self.dict[id] = option
            return option
        end
        function options:getOption(id) return self.dict[id] end

        local saveCount = 0
        local forceLegacyOnLoad = false
        PZAPI = {
            ModOptions = {
                getOptions = function() return options end,
                load = function()
                    bootCount = bootCount + 1
                    if forceLegacyOnLoad and options.dict["Smoke.Migrated"] then
                        options.dict["Smoke.Migrated"].key = 47
                    end
                end,
                save = function() saveCount = saveCount + 1 end,
            },
        }

        PsychopatzCore = {}
        local Keybinds = dofile(ROOT .. "Input/PsychopatzKeybinds.lua")

        equal(tickCount, 1, "keybind tick hook")
        equal(Keybinds.RegisterPress({
            id = "Smoke.Press",
            label = "Smoke press",
            defaultKey = getKeyCode("G"),
            onTrigger = function() _G.pressCount = (_G.pressCount or 0) + 1 end,
        }) ~= false, true, "press registration")
        equal(Keybinds.RegisterLongPress({
            id = "Smoke.Long",
            label = "Smoke long press",
            defaultKey = getKeyCode("T"),
            longPressMs = 500,
            onTrigger = function() _G.longCount = (_G.longCount or 0) + 1 end,
        }) ~= false, true, "long press registration")
        equal(Keybinds.RegisterTapLongPress({
            id = "Smoke.TapLong",
            label = "Smoke tap-long press",
            defaultKey = getKeyCode("D"),
            longPressMs = 500,
            onTap = function() _G.tapCount = (_G.tapCount or 0) + 1 end,
            onLongPress = function()
                _G.tapLongCount = (_G.tapLongCount or 0) + 1
            end,
        }) ~= false, true, "tap-long press registration")
        equal(#options.data, 4, "settings entries")
        equal(Keybinds.RegisterPress({
            id = "Smoke.Hidden",
            label = "Hidden press",
            exposeInOptions = false,
            defaultKey = getKeyCode("H"),
            onTrigger = function() end,
        }) ~= false, true, "hidden press registration")
        equal(#options.data, 4, "hidden binding omitted from settings")

        Events.boot()
        equal(bootCount, 1, "settings loaded at game boot")

        pressedKey = 34
        Events.tick()
        pressedKey = 0
        equal(_G.pressCount, 1, "single press trigger")

        downKey = 20
        now = 1000
        Events.tick()
        now = 1499
        Events.tick()
        equal(_G.longCount, nil, "long press fired too early")
        now = 1500
        Events.tick()
        equal(_G.longCount, 1, "long press trigger")
        now = 1800
        Events.tick()
        equal(_G.longCount, 1, "long press repeated while held")

        downKey = 0
        Events.tick()
        downKey = 20
        now = 2000
        Events.tick()
        now = 2500
        Events.tick()
        equal(_G.longCount, 2, "long press rearmed after release")

        downKey = 0
        now = 2600
        Events.tick()

        local longBinding = Keybinds.Get("Smoke.Long")
        longBinding.option.key = 34
        equal(Keybinds.GetKeyCode(longBinding), 34,
            "runtime reads the rebindable option value")

        downKey = 44
        now = 3000
        Events.tick()
        downKey = 0
        now = 3001
        Events.tick()
        equal(_G.tapCount, 1, "tap-long press tap trigger")
        equal(_G.tapLongCount, nil, "tap-long press did not fire on tap")

        downKey = 44
        now = 4000
        Events.tick()
        now = 4499
        Events.tick()
        equal(_G.tapLongCount, nil, "tap-long press fired too early")
        now = 4500
        Events.tick()
        equal(_G.tapLongCount, 1, "tap-long press long trigger")
        downKey = 0
        now = 4501
        Events.tick()
        equal(_G.tapCount, 1, "tap-long press did not tap after long press")

        -- Regression: PZAPI.ModOptions:load() (called at OnGameBoot and again whenever
        -- MainOptions opens via Escape/Options) must never revert a migrated keybind
        -- back to its deprecatedDefaultKey (e.g. legacy V=47 -> new SLASH=53).
        local migratedTriggers = 0
        equal(Keybinds.RegisterPress({
            id = "Smoke.Migrated",
            label = "Migrated press",
            defaultKey = 53,
            deprecatedDefaultKey = 47,
            onTrigger = function() migratedTriggers = migratedTriggers + 1 end,
        }) ~= false, true, "migrated press registration")
        forceLegacyOnLoad = true
        PZAPI.ModOptions:load()
        equal(Keybinds.GetKeyCode("Smoke.Migrated"), 53,
            "ModOptions:load() must migrate deprecated default key 47 -> 53")
        equal(saveCount >= 1, true, "migrated keybind persists via ModOptions:save()")
        pressedKey = 47
        Events.tick()
        equal(migratedTriggers, 0, "deprecated key 47 must not trigger after migration")
        pressedKey = 53
        Events.tick()
        pressedKey = 0
        equal(migratedTriggers, 1, "new default key 53 still triggers after ModOptions:load()")

        print("psychopatz keybinds: ok")
    end)

    T.test("layout_host", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("runtime_client")
            .. "PsychopatzCore/UI/"

        PsychopatzCore = {
            UI = {
                Layout = {
                    Scale = function() return 1 end,
                },
            },
        }
        package.preload["PsychopatzCore/UI/Core/PsychopatzUILayout"] =
            function() return PsychopatzCore.UI.Layout end
        local LayoutHost = dofile(ROOT .. "Components/PsychopatzLayoutHost.lua")

        local window = { width = 100, height = 80, uiScale = 1 }
        function window:getWidth() return self.width end
        function window:getHeight() return self.height end
        local layoutCalls = 0
        function window:onResponsiveLayout() layoutCalls = layoutCalls + 1 end

        LayoutHost.Install(window)
        assert(LayoutHost.Perform(window, false) == true,
            "initial layout was not performed")
        assert(layoutCalls == 1, "initial layout callback count changed")
        assert(LayoutHost.Perform(window, false) == false,
            "unchanged layout was performed again")
        LayoutHost.Invalidate(window, "test_change")
        assert(LayoutHost.Perform(window, false) == true,
            "invalidated layout was not performed")
        assert(layoutCalls == 2, "invalidated layout callback did not run")

        local failingWindow = { width = 100, height = 80, uiScale = 1 }
        function failingWindow:getWidth() return self.width end
        function failingWindow:getHeight() return self.height end
        function failingWindow:onResponsiveLayout() error("expected layout failure") end
        LayoutHost.Install(failingWindow)
        local failed = pcall(function() LayoutHost.Perform(failingWindow, false) end)
        assert(failed == false, "layout failure was silently swallowed")
        assert(LayoutHost.IsDirty(failingWindow),
            "failed layout was incorrectly committed as clean")

        print("psychopatz_layout_host_smoke: ok")
    end)

    T.test("lifecycle", function()
        -- uses shared kernel T
        T.addPackagePaths()

        -- Smoke test for P4 Event and Lifecycle Ownership
        -- Verifies that features own their event callbacks via activate and detach them on deactivate.

        package.path = table.concat({
            (T.layerRoot("common_shared") .. "?.lua"),
            (T.layerRoot("runtime_shared") .. "?.lua"),
            (T.layerRoot("common_client") .. "?.lua"),
            (T.layerRoot("runtime_client") .. "?.lua"),
            package.path,
        }, ";")

        local eventHooks = {
            OnPlayerUpdate = {},
            OnCreatePlayer = {},
            OnTick = {},
            OnGameBoot = {},
        }

        Events = setmetatable({}, {
            __index = function(t, eventName)
                local store = eventHooks[eventName] or {}
                eventHooks[eventName] = store
                local handler = {
                    Add = function(fn)
                        table.insert(store, fn)
                    end,
                    Remove = function(fn)
                        for i = #store, 1, -1 do
                            if store[i] == fn then
                                table.remove(store, i)
                            end
                        end
                    end,
                }
                rawset(t, eventName, handler)
                return handler
            end,
        })

        isClient = function() return true end
        isServer = function() return false end
        getText = function(s) return s end

        local Kernel = require "PsychopatzCore/Kernel/PC_Kernel"
        Kernel.InitCatalog()

        -- 1. Initial State: Unrequested features must contribute ZERO callbacks
        assert(#eventHooks.OnPlayerUpdate == 0, "OnPlayerUpdate must have 0 listeners initially")
        assert(#eventHooks.OnCreatePlayer == 0, "OnCreatePlayer must have 0 listeners initially")
        assert(#eventHooks.OnTick == 0, "OnTick must have 0 listeners initially")

        -- 2. Activate core.traits
        local ok, facade = Kernel.Require("core.traits", "LifecycleTestConsumer")
        assert(ok == true, "Failed to activate core.traits")
        assert(#eventHooks.OnPlayerUpdate > 0, "OnPlayerUpdate must have listeners after activation")
        assert(#eventHooks.OnCreatePlayer > 0, "OnCreatePlayer must have listeners after activation")

        -- 3. Deactivate core.traits
        Kernel.Release("core.traits", "LifecycleTestConsumer")
        assert(#eventHooks.OnPlayerUpdate == 0, "OnPlayerUpdate listeners must be detached on deactivation")
        assert(#eventHooks.OnCreatePlayer == 0, "OnCreatePlayer listeners must be detached on deactivation")

        -- 4. Activate core.input_keybinds
        local okKb = Kernel.Require("core.input_keybinds", "LifecycleTestConsumer")
        assert(okKb == true, "Failed to activate core.input_keybinds")
        assert(#eventHooks.OnTick > 0, "OnTick must have listeners after keybinds activation")

        -- 5. Deactivate core.input_keybinds
        Kernel.Release("core.input_keybinds", "LifecycleTestConsumer")
        assert(#eventHooks.OnTick == 0, "OnTick listeners must be detached on keybinds deactivation")

        print("psychopatz lifecycle smoke: ok")
    end)
end)

return T.finish("debug_profiler_kernel.kernel_runtime_transport_core")
