-- Consolidated PsychopatzCore domain test suite: debug_profiler_kernel/kernel_runtime_transport_extended (24 cases)
-- @allow-fault-injection: internal Core unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("debug_profiler_kernel.kernel_runtime_transport_extended", function()
    T.test("markdown", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local COMMON = T.layerRoot("shared")
        package.path = COMMON .. "?.lua;" .. package.path

        PsychopatzCore = {}
        local Markdown = require "PsychopatzCore/Text/PsychopatzMarkdown"

        local document = Markdown.Parse(
            "# Hello **world**\nI *really* mean it. * chuckles*\n- [safe](https://example.invalid)"
        )
        assert(document.version == Markdown.VERSION, "Markdown version missing")
        assert(document.lines[1].kind == "heading", "heading was not classified")
        assert(Markdown.LineText(document.lines[1]) == "Hello world", "bold markers remained")
        assert(Markdown.LineText(document.lines[2]) == "I really mean it. chuckles",
            "inline emphasis changed the message")
        assert(document.lines[3].kind == "list", "list was not classified")
        assert(Markdown.LineText(document.lines[3]) == "• safe", "link was not reduced to its label")
        assert(Markdown.ToText(document):find("Hello world", 1, true) ~= nil,
            "flattened Markdown text was not available")
        assert(Markdown.ToSingleLine("**hello**\n- world") == "hello • world",
            "single-line Markdown projection was not available")

        local wrapped = Markdown.Wrap(document, 80, function(value)
            return #value * 8
        end)
        assert(#wrapped >= 3, "Markdown wrapping lost explicit lines")

        print("PsychopatzCore Markdown smoke passed")
    end)

    T.test("material_transaction", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. " expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local Material = require(
            "PsychopatzCore/Inventory/PsychopatzMaterialTransaction"
        )

        local function store(initial, failRemove)
            local value = initial
            local output = {}
            function output:count() return value end
            function output:remove(_, quantity)
                if failRemove then return false, "forced_remove_failure" end
                if value < quantity then return false, "insufficient_quantity" end
                value = value - quantity
                return true, {{ quantity = quantity }}
            end
            function output:restoreRemoved(removed)
                for _, row in ipairs(removed or {}) do value = value + row.quantity end
                return true
            end
            function output:value() return value end
            return output
        end

        local player = store(1)
        local stockpile = store(2)
        local sources = {
            { id = "stockpile", priority = 2, store = stockpile },
            { id = "player", priority = 1, store = player },
        }
        local recipe = { costs = {
            { fullType = "Base.Money", amount = 2 },
            { fullType = "Base.Money", amount = 1 },
        } }
        local quote = Material.Quote(recipe, sources)
        equal(quote.affordable, true, "combined source affordability")
        equal(quote.costs[1].required, 3, "duplicate recipe rows aggregate")
        equal(quote.costs[1].allocations[1].sourceId, "player",
            "source priority")
        equal(quote.costs[1].allocations[1].quantity, 1, "player allocation")
        equal(quote.costs[1].allocations[2].quantity, 2, "stockpile allocation")

        local ok = Material.Consume(recipe, sources)
        equal(ok, true, "multi-source consume")
        equal(player:value(), 0, "player consumed first")
        equal(stockpile:value(), 0, "stockpile consumed remainder")

        local rollbackPlayer = store(1)
        local failingStockpile = store(2, true)
        local failed, reason, failedQuote = Material.Consume(recipe, {
            { id = "player", priority = 1, store = rollbackPlayer },
            { id = "stockpile", priority = 2, store = failingStockpile },
        })
        equal(failed, false, "later source failure")
        equal(reason, "forced_remove_failure", "failure reason")
        equal(failedQuote.rollbackOK, true, "rollback status")
        equal(rollbackPlayer:value(), 1, "earlier source rolled back")
        equal(failingStockpile:value(), 2, "failed source unchanged")

        local insufficient = Material.Quote(recipe, {
            { id = "player", store = store(1) },
        })
        equal(insufficient.affordable, false, "insufficient quote")
        equal(insufficient.costs[1].missing, 2, "missing quantity")

        print("psychopatz_material_transaction_smoke: PASS")
    end)

    T.test("meter", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("runtime_client")
        package.path = ROOT .. "?.lua;" .. package.path

        UIFont = { Small = 1 }

        local Base = {}
        function Base:derive()
            local child = {}
            child.__index = child
            setmetatable(child, { __index = self })
            return child
        end
        function Base:new(x, y, width, height)
            return setmetatable({ x = x, y = y, width = width, height = height }, {
                __index = self,
            })
        end
        function Base:initialise() end
        ISUIElement = Base

        package.preload["ISUI/ISUIElement"] = function() return Base end
        package.preload["PsychopatzCore/UI/Core/PsychopatzUITheme"] = function()
            return PsychopatzCore.UI.Theme
        end

        PsychopatzCore = { UI = { Theme = {
            colors = {
                surfaceRaised = { r = 0, g = 0, b = 0, a = 1 },
                borderStrong = { r = 1, g = 1, b = 1, a = 1 },
                text = { r = 1, g = 1, b = 1, a = 1 },
                accent = { r = 0, g = 1, b = 1, a = 1 },
                danger = { r = 1, g = 0, b = 0, a = 1 },
                success = { r = 0, g = 1, b = 0, a = 1 },
            },
            FontHeight = function() return 10 end,
            TextWidth = function(_, value) return #tostring(value or "") end,
        } } }

        local Meter = dofile(ROOT
            .. "PsychopatzCore/UI/Components/PsychopatzMeter.lua")

        local ratio, value = Meter.Normalize(125, 0, 100)
        assert(ratio == 1 and value == 100, "meter maximum clamp")
        ratio, value = Meter.Normalize(-5, 0, 100)
        assert(ratio == 0 and value == 0, "meter minimum clamp")

        local color = Meter.ResolveColor({ thresholds = {
            { maximum = 0.25, color = "danger" },
            { maximum = 1, color = "success" },
        } }, 0.2, 20)
        assert(color == PsychopatzCore.UI.Theme.colors.danger,
            "threshold color selection")

        local draws = {}
        local canvas = {
            drawRect = function(_, x, y, width, height)
                draws[#draws + 1] = { x = x, y = y, width = width, height = height }
            end,
            drawRectBorder = function() end,
            drawTextCentre = function(_, text) draws.text = text end,
        }
        ratio, value = Meter.Draw(canvas, {
            width = 102, height = 18, value = 35, maximum = 100,
            colorName = "accent", decimals = 1,
        })
        assert(ratio == 0.35 and value == 35, "meter render value")
        assert(draws[2].width == 35, "meter proportional fill")
        assert(draws.text == "35.0 / 100.0", "meter actual amount text")

        local widget = PsychopatzMeter:new(0, 0, 120, 20, { value = 10 })
        widget:setValue(45)
        widget:setStyle({ colorName = "success", showMaximum = false })
        assert(widget.spec.value == 45, "standalone meter value update")
        assert(widget.spec.colorName == "success", "standalone meter style update")

        print("psychopatz_meter_smoke: ok")
    end)

    T.test("money_bundler", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED_ROOT = T.layerRoot("shared")
        package.path = SHARED_ROOT .. "?.lua;" .. package.path

        local item = { recipe = "UnbundleMoney" }
        function item:getDoubleClickRecipe() return self.recipe end
        function item:setDoubleClickRecipe(value) self.recipe = value end

        local manager = {}
        function manager:getItem(fullType)
            if fullType == "Base.MoneyBundle" then return item end
        end
        function getScriptManager() return manager end

        PsychopatzCore = {
            Currency = {
                MONEY_TYPE = "Base.Money",
                BUNDLE_TYPE = "Base.MoneyBundle",
                BUNDLE_VALUE = 100,
            },
        }

        local MoneyBundler = require "PsychopatzCore/Economy/PsychopatzMoneyBundler"
        assert(item.recipe == "", "vanilla unbundle recipe disabled")

        item.recipe = "OtherModRecipe"
        assert(MoneyBundler.DisableVanillaUnbundle() == true,
            "custom recipe compatibility check")
        assert(item.recipe == "OtherModRecipe", "custom recipe preserved")

        local SERVER_ROOT =
            T.layerRoot("runtime_server")
        package.path = SERVER_ROOT .. "?.lua;" .. package.path

        package.preload["PsychopatzCore/00_PsychopatzCore_Init"] =
            function() return PsychopatzCore end
        package.preload["PsychopatzCore/Economy/PsychopatzCurrencyServer"] =
            function() return PsychopatzCore.Currency end

        local onClientCommand
        Events = {
            OnClientCommand = {
                Add = function(fn) onClientCommand = fn end,
            },
        }
        local originalPrint = print
        local messages = {}
        print = function(message)
            messages[#messages + 1] = tostring(message)
        end

        package.loaded[
            "PsychopatzCore/Economy/PsychopatzMoneyBundlerServer"
        ] = nil
        require "PsychopatzCore/Economy/PsychopatzMoneyBundlerServer"
        assert(type(onClientCommand) == "function",
            "money bundler server command hook registered")

        local player = {
            getInventory = function() return nil end,
        }
        onClientCommand(
            "PsychopatzCore",
            "ActorProjectionRequest",
            player,
            {}
        )
        assert(#messages == 0,
            "money bundler logged unrelated PsychopatzCore command")

        onClientCommand(
            "PsychopatzCore",
            MoneyBundler.BUNDLE_COMMAND,
            player,
            {}
        )
        assert(#messages == 1
            and string.find(messages[1], "BundleMoney", 1, true),
            "money bundler did not log its own command")

        print = originalPrint
        print("psychopatz money bundler smoke: ok")
    end)

    T.test("money_weight_roles", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED_ROOT = T.layerRoot("shared")
        local MODULE = "PsychopatzCore/Compatibility/PsychopatzMoneyWeight"
        package.path = SHARED_ROOT .. "?.lua;" .. package.path

        local function runRole(role)
            local items = {
                ["Base.Money"] = { weight = 0.5 },
                ["Base.MoneyBundle"] = { weight = 5.0 },
            }
            local manager = {}

            for _, item in pairs(items) do
                function item:setActualWeight(weight)
                    self.weight = weight
                end
                function item:getActualWeight()
                    return self.weight
                end
            end

            function manager:getItem(fullType)
                return items[fullType]
            end

            function getScriptManager()
                return manager
            end

            isClient = function() return role == "multiplayer_client" end
            isServer = function() return role == "multiplayer_server" end
            Events = {}
            PsychopatzCore = {}
            package.loaded[MODULE] = nil

            local MoneyWeight = require(MODULE)
            assert(MoneyWeight.GetStatus().applied, role .. " patch status")
            assert(items["Base.Money"].weight == 0.0,
                role .. " Base.Money weight")
            assert(items["Base.MoneyBundle"].weight == 0.0,
                role .. " Base.MoneyBundle weight")
        end

        runRole("singleplayer")
        runRole("multiplayer_server")
        runRole("multiplayer_client")

        print("psychopatz money weight roles smoke: ok")
    end)

    T.test("money_weight", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED_ROOT = T.layerRoot("shared")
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
        local tick = makeEvent()
        Events = { OnGameBoot = boot, OnGameStart = start, OnTick = tick }

        local items = {
            ["Base.Money"] = { weight = 0.5 },
            ["Base.MoneyBundle"] = { weight = 5.0 },
            ["Base.Other"] = { weight = 1.25 },
        }
        for _, item in pairs(items) do
            function item:setActualWeight(weight)
                self.weight = weight
            end
            function item:getActualWeight()
                return self.weight
            end
        end

        local manager = {}
        function manager:getItem(fullType)
            return items[fullType]
        end
        function getScriptManager()
            return manager
        end

        PsychopatzCore = {}
        local MoneyWeight = require "PsychopatzCore/Compatibility/PsychopatzMoneyWeight"

        assertEqual(items["Base.Money"].weight, 0.0, "money weight at shared load")
        assertEqual(items["Base.MoneyBundle"].weight, 0.0,
            "bundle weight at shared load")
        assertEqual(items["Base.Other"].weight, 1.25, "unrelated item changed")
        assertEqual(#boot.listeners, 1, "OnGameBoot binding")
        assertEqual(#start.listeners, 1, "OnGameStart binding")

        items["Base.Money"].weight = 3.0
        boot.listeners[1]()
        assertEqual(items["Base.Money"].weight, 0.0, "boot reconciliation")
        assertEqual(#boot.listeners, 0, "boot callback removed")

        items["Base.MoneyBundle"].weight = 7.0
        start.listeners[1]()
        assertEqual(items["Base.MoneyBundle"].weight, 0.0,
            "start reconciliation")
        assertEqual(#start.listeners, 0, "start callback removed")
        assertEqual(#tick.listeners, 1, "deferred tick reconciliation binding")

        items["Base.Money"].weight = 9.0
        tick.listeners[1]()
        assertEqual(items["Base.Money"].weight, 0.0,
            "deferred tick reconciliation")
        assertEqual(#tick.listeners, 0, "deferred tick callback removed")

        local status = MoneyWeight.GetStatus()
        assertEqual(status.applied, true, "patch status")
        assertEqual(status.items["Base.Money"].verified, true,
            "money readback")
        assertEqual(status.items["Base.MoneyBundle"].verified, true,
            "bundle readback")

        print("psychopatz money weight smoke: ok")
    end)

    T.test("player_character_lifecycle_mp", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("shared")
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

        local modDataStore = {}
        ModData = {
            getOrCreate = function(key)
                modDataStore[key] = modDataStore[key] or {}
                return modDataStore[key]
            end,
            get = function(key)
                return modDataStore[key]
            end,
            transmit = function() end,
        }

        local playerDeathHandlers = {}
        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
            EveryDays = { Add = function() end },
            OnPlayerDeath = {
                Add = function(fn)
                    playerDeathHandlers[#playerDeathHandlers + 1] = fn
                end,
            },
        }

        local isServerFlag, isClientFlag = true, false
        isServer = function() return isServerFlag end
        isClient = function() return isClientFlag end
        getGameTime = function()
            return { getWorldAgeHours = function() return 100 end }
        end

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local PlayerIdentity = require "PsychopatzCore/Actors/PsychopatzPlayerIdentity"
        local Social = require "PsychopatzCore/Actors/PsychopatzSocial"
        local Authority = require "PsychopatzCore/Actors/PsychopatzActorSocialAuthority"
        local GC = require "PsychopatzCore/Actors/PsychopatzActorGC"
        local Lifecycle = require "PsychopatzCore/Actors/PsychopatzActorLifecycle"

        local reg = Actors.NewRegistry()
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Actors = Actors
        PsychopatzCore.Actors.DefaultRegistry = reg
        Actors.DefaultRegistry = reg
        PlayerIdentity.Reset()

        local function makePlayer(opts)
            local md = opts.modData or {}
            return {
                getUsername = function() return opts.username end,
                getDisplayName = function() return opts.displayName end,
                getOnlineID = function() return opts.onlineID end,
                getPlayerNum = function() return opts.playerNum end,
                getModData = function() return md end,
                isLocalPlayer = function() return opts.localPlayer == true end,
            }
        end

        -- 1. MP player spawns & reconnects with changed onlineID -> exact same char1 & relationships
        local playerA1 = makePlayer({ username = "acctA", displayName = "Alice One", onlineID = 10 })
        local char1Key = assert(PlayerIdentity.GetTargetKey(playerA1))
        local char1UUID = assert(PlayerIdentity.GetCharacterUUID(playerA1))

        local playerA1Reconnect = makePlayer({
            username = "acctA",
            displayName = "Alice One",
            onlineID = 99,
            modData = playerA1:getModData(),
        })
        equal(PlayerIdentity.GetTargetKey(playerA1Reconnect), char1Key,
            "Reconnect with new onlineID keeps exact same canonical character key")
        local validLive, liveInfo = PlayerIdentity.ValidateLiveInteraction(playerA1Reconnect)
        truthy(validLive and liveInfo.status == "LIVE" and liveInfo.lifecycleRevision == 1,
            "Live player interaction validated at rev 1")

        -- Surviving NPCs: one with STRONG anchor toward char1, one with WEAK trade toward char1
        local strongNpc = assert(reg:Create({ actorId = "actor:l6:strong_friend", identitySeed = "l6-sf" }))
        local weakNpc = assert(reg:Create({ actorId = "actor:l6:weak_trader", identitySeed = "l6-wt" }))
        assert(Authority.RecordAuthorizedEvent(strongNpc.actorId, {
            targetKey = char1Key,
            eventID = "ev:l6:oath",
            type = "social.betrayal_anchor",
            retentionClass = Social.RETENTION_ANCHOR,
            refStrength = Social.REF_STRONG,
            salience = 230,
            approvalDelta = -60,
            createdAt = 20,
            authority = "server",
            authorized = true,
        }, { Actors = { DefaultRegistry = reg } }, strongNpc.revision))
        assert(Authority.RecordAuthorizedEvent(weakNpc.actorId, {
            targetKey = char1Key,
            eventID = "ev:l6:chat",
            type = "commercial_trade",
            retentionClass = Social.RETENTION_LONG,
            refStrength = Social.REF_WEAK,
            approvalDelta = 2,
            createdAt = 20,
            authority = "server",
            authorized = true,
        }, { Actors = { DefaultRegistry = reg } }, weakNpc.revision))

        -- 2. Authoritative death retires char1; client mutation & stale expectedRevision fail closed
        local cliRetire, cliErr = PlayerIdentity.RetirePlayerCharacter(playerA1Reconnect, {
            authority = "client",
        })
        equal(cliRetire, nil)
        equal(cliErr, "server_authority_required", "Client retirement rejected")

        local staleRetire, staleErr = PlayerIdentity.RetirePlayerCharacter(playerA1Reconnect, {
            authority = "server",
            expectedLifecycleRevision = 99,
        })
        equal(staleRetire, nil)
        equal(staleErr, "lifecycle_revision_conflict", "Stale expectedLifecycleRevision rejected")

        local deadTs, retireErr = PlayerIdentity.RetirePlayerCharacter(playerA1Reconnect, {
            authority = "server",
            reason = "player_death",
            retiredAt = 100,
            graceHours = 24,
        })
        truthy(deadTs, "Authoritative RetirePlayerCharacter succeeded: " .. tostring(retireErr))
        equal(deadTs.kind, "player")
        equal(deadTs.rev, 2)

        local liveAfterDeath, liveAfterErr = PlayerIdentity.ValidateLiveInteraction(playerA1Reconnect)
        equal(liveAfterDeath, false)
        equal(liveAfterErr, "actor_retired", "Dead player rejected for live interactions")

        local staleRevValid, staleRevErr = PlayerIdentity.ValidateLiveInteraction(char1Key, {
            expectedLifecycleRevision = 1,
        })
        equal(staleRevValid, false)
        equal(staleRevErr, "actor_retired", "Dead player fails live validation cleanly")

        -- Firing Events.OnPlayerDeath on already-dead player is idempotent
        truthy(#playerDeathHandlers >= 1, "OnPlayerDeath hook registered")
        playerDeathHandlers[1](playerA1Reconnect)
        equal(reg:GetTombstone(char1Key).rev, 2, "Idempotent second death does not fork or bump rev")

        -- 3. Same account respawns char2 -> distinct key, ZERO relationship transfer, spoofed dead UUID rejected
        local playerA2 = makePlayer({ username = "acctA", displayName = "Alice Two", onlineID = 105 })
        local char2Key = assert(PlayerIdentity.GetTargetKey(playerA2))
        local char2UUID = assert(PlayerIdentity.GetCharacterUUID(playerA2))
        truthy(char2Key ~= char1Key and char2UUID ~= char1UUID,
            "New character on same account gets fresh UUID and canonical key")

        local strongNpcState = assert(reg:Get(strongNpc.actorId))
        local relChar2, relChar2Err = Social.Get(strongNpcState.social, char2Key)
        equal(relChar2, nil, "No automatic relationship transfer from dead char1 to new char2")
        equal(relChar2Err, "relationship_not_found")
        local relChar1 = assert(Social.Get(strongNpcState.social, char1Key))
        equal(relChar1.approval, -60, "Survivor historical consequences toward dead char1 survive")

        -- Attempting to verify spoofed/dead char1 provenance fails closed, and calling GetCharacterUUID
        -- on a player carrying a retired UUID mints a new UUID instead of reviving dead char1
        local spoofedDeadPlayer = makePlayer({
            username = "acctA",
            displayName = "Zombie Spoof",
            onlineID = 106,
            modData = {
                [PlayerIdentity.MODDATA_CORE_UUID] = char1UUID,
                [PlayerIdentity.MODDATA_PNC_UUID] = char1UUID,
                [PlayerIdentity.MODDATA_CORE_ACCOUNT] = "acctA",
                [PlayerIdentity.MODDATA_CORE_SIGNATURE] = playerA1:getModData()[PlayerIdentity.MODDATA_CORE_SIGNATURE],
            },
        })
        local provDeadOK, provDeadErr = PlayerIdentity.VerifyProvenance(spoofedDeadPlayer, char1UUID, "acctA")
        equal(provDeadOK, false)
        equal(provDeadErr, "identity_retired", "Retired UUID fails VerifyProvenance")
        local recoveredUUID = assert(PlayerIdentity.GetCharacterUUID(spoofedDeadPlayer))
        truthy(recoveredUUID ~= char1UUID, "GetCharacterUUID never revives a retired UUID")

        -- Cross-account isolation: Account B claiming Account A's live char2 UUID rejected
        local accountBSpoof = makePlayer({
            username = "acctB",
            displayName = "Mallory",
            onlineID = 200,
            modData = {
                [PlayerIdentity.MODDATA_CORE_UUID] = char2UUID,
                [PlayerIdentity.MODDATA_CORE_ACCOUNT] = "acctB",
                [PlayerIdentity.MODDATA_CORE_SIGNATURE] = PlayerIdentity.SignProvenance(char2UUID, "acctB"),
            },
        })
        local crossOK, crossErr = PlayerIdentity.VerifyProvenance(accountBSpoof, char2UUID, "acctB")
        equal(crossOK, false)
        equal(crossErr, "account_mismatch", "Cross-account UUID claim fails closed")
        local crossInteractOK, crossInteractErr = PlayerIdentity.ValidateLiveInteraction(char2Key, {
            expectedAccountKey = "acctB",
        })
        equal(crossInteractOK, false)
        equal(crossInteractErr, "account_mismatch")

        -- 4. GC retains char1 while strong anchor exists; after anchor removed & grace elapses, char1 purges
        local gc1 = assert(GC.RunFull(reg, { authority = "server", now = 200 }))
        equal(gc1.purgedCount, 0)
        truthy(reg:GetTombstone(char1Key), "STRONG survivor anchor retains char1 player tombstone")

        -- Now clear strongNpc's betrayal memory & significant edge, then run GC again
        strongNpc = assert(Authority.RemoveMemory(strongNpc.actorId, "ev:l6:oath",
            { Actors = { DefaultRegistry = reg } }, strongNpcState.revision))
        strongNpc = assert(Authority.CommitSocial(strongNpc.actorId, Social.NewState(),
            { Actors = { DefaultRegistry = reg } }, strongNpc.revision))

        local gc2 = assert(GC.RunFull(reg, { authority = "server", now = 200 }))
        equal(gc2.purgedCount, 1, "char1 player tombstone purged once strong anchor gone & grace elapsed")
        equal(reg:GetTombstone(char1Key), nil, "char1 tombstone removed")
        local pStatus, _ = Lifecycle.GetLifecycleState(reg, char1Key)
        equal(pStatus, "FORGOTTEN", "char1 lifecycle reaches FORGOTTEN after purge")

        local weakAfterPurge = assert(reg:Get(weakNpc.actorId))
        equal(weakAfterPurge.social.relationships[char1Key], nil,
            "Weak commercial edge to purged player compacted away")

        -- 5. SP isolation + _G.next=nil Save/Load roundtrip parity
        isServerFlag, isClientFlag = false, false
        local spSlot0 = makePlayer({ playerNum = 0, localPlayer = true, displayName = "SP Hero" })
        local spKey = assert(PlayerIdentity.GetTargetKey(spSlot0))
        truthy(string.find(spKey, "^player:sp_slot_0:char_") ~= nil, "SP uses sp_slot_0 namespace")
        assert(PlayerIdentity.RetirePlayerCharacter(spSlot0, { reason = "player_death", retiredAt = 300 }))
        truthy(reg:GetTombstone(spKey), "SP death also creates compact player tombstone")

        local realNext = _G.next
        _G.next = nil
        local okSave, savedReg = pcall(function() return reg:Save() end)
        local okIdSave, savedIdentities = pcall(function() return PlayerIdentity.Save() end)
        _G.next = realNext
        truthy(okSave and okIdSave, "Save works under _G.next = nil")

        PlayerIdentity.Reset()
        PlayerIdentity.Load(savedIdentities)
        local reloaded = Actors.NewRegistry()
        truthy(reloaded:Load(savedReg))
        truthy(reloaded:GetTombstone(spKey), "Reloaded registry preserves SP player tombstone")
        local spState, _ = Lifecycle.GetLifecycleState(reloaded, spKey)
        equal(spState, "RETIRED", "Reloaded PlayerIdentity + Registry agree on RETIRED status")

        print("psychopatz_player_character_lifecycle_mp_smoke: PASS")
    end)

    T.test("radio_image_animation", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("runtime_client")
            .. "PsychopatzCore/Radio/"

        local function equal(actual, expected, label)
            if actual ~= expected then
                error((label or "equal") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        PsychopatzCore = {}
        getTexture = function(path) return path end
        getTimestampMs = function() return 1000 end
        dofile(ROOT .. "PC_RadioImageAnimation.lua")

        local Animation = PsychopatzCore.RadioImageAnimation
        local controller = Animation.New({ frameDuration = 200 })

        equal(Animation.SignalPath("found", 2),
            "media/ui/Radio/Signal_found/2.png",
            "core exposes the shared found signal asset path")
        equal(Animation.SignalPath("none", 1),
            "media/ui/Radio/Signal_none/1.png",
            "core exposes the shared no-signal asset path")
        equal(Animation.SignalPath("search", 5),
            "media/ui/Radio/Signal_search/5.png",
            "core exposes the shared search signal asset path")
        equal(controller:GetPath(false, 1000),
            "media/ui/Radio/Signal_found/2.png",
            "inactive radio uses the idle frame")
        equal(controller:GetPath(true, 1000),
            "media/ui/Radio/Signal_search/1.png",
            "active radio starts at search frame one")
        equal(controller:GetPath(true, 1199),
            "media/ui/Radio/Signal_search/1.png",
            "search frame holds for its duration")
        equal(controller:GetPath(true, 1200),
            "media/ui/Radio/Signal_search/2.png",
            "search frame advances at the configured cadence")
        equal(controller:GetPath(true, 2000),
            "media/ui/Radio/Signal_search/1.png",
            "search animation loops")
        equal(controller:GetTexture(false, 2200),
            "media/ui/Radio/Signal_found/2.png",
            "idle texture is resolved from the shared radio media path")

        print("psychopatz_radio_image_animation_smoke: ok")
    end)

    T.test("runtime_role", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"

        local function setRole(client, server)
            isClient = function() return client end
            isServer = function() return server end
        end

        setRole(false, false)
        assert(RuntimeRole.IsSinglePlayer(), "single-player role not detected")
        assert(RuntimeRole.AllowsServerCode(), "single player lost server code")
        assert(RuntimeRole.AllowsClientCode(), "single player lost client code")

        setRole(true, false)
        assert(RuntimeRole.IsPureClient(), "pure client role not detected")
        assert(not RuntimeRole.AllowsServerCode(), "pure client allowed server code")
        assert(RuntimeRole.AllowsClientCode(), "pure client lost client code")

        setRole(false, true)
        assert(RuntimeRole.IsServer(), "dedicated server role not detected")
        assert(RuntimeRole.AllowsServerCode(), "dedicated server lost server code")
        assert(not RuntimeRole.AllowsClientCode(), "dedicated server allowed client code")

        setRole(true, true)
        assert(RuntimeRole.IsClient() and RuntimeRole.IsServer(),
            "combined hosted role not detected")
        assert(RuntimeRole.AllowsServerCode(), "hosted role lost server code")
        assert(RuntimeRole.AllowsClientCode(), "hosted role lost client code")

        print("psychopatz_runtime_role_smoke: ok")
    end)

    T.test("runtime_role_split", function()
        -- Smoke test for P7 Runtime-Role Split Enforcement

        package.path = table.concat({
            (T.layerRoot("shared") .. "?.lua"),
            "Contents/mods/PsychopatzCore/" .. T.runtime() .. "/media/lua/shared/?.lua",
            package.path,
        }, ";")

        local function run_role_test(testName, roleSetup, testBody)
            local script = string.format(([[
                package.path = table.concat({
                    "Contents/mods/PsychopatzCore/__RT__/media/lua/shared/?.lua",
                    "Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua",
                    "Contents/mods/PsychopatzCore/__RT__/media/lua/client/?.lua",
                    "Contents/mods/PsychopatzCore/__RT__/media/lua/server/?.lua",
                    package.path,
                }, ";")

                -- Role setup
                %s

                -- Mock events
                Events = setmetatable({}, {
                    __index = function(t, k)
                        local h = { Add = function() end, Remove = function() end }
                        rawset(t, k, h)
                        return h
                    end
                })

                local Kernel = require "PsychopatzCore/Kernel/PC_Kernel"
                Kernel.InitCatalog()

                -- Test Body
                %s

                print("%s: ok")
            ]]):gsub("__RT__", T.runtime()), roleSetup, testBody, testName)

            local tmpPath = os.tmpname()
            local f, err = io.open(tmpPath, "w")
            if not f then
                error("Failed to open temp role test file " .. tostring(tmpPath) .. ": " .. tostring(err))
            end
            f:write(script)
            f:close()

            local res = os.execute("lua " .. tmpPath)
            os.remove(tmpPath)
            if res ~= 0 and res ~= true then
                error("Role test failed: " .. testName)
            end
        end

        -- 1. Dedicated Server Role Test
        run_role_test("Dedicated Server Role", [[
            isServer = function() return true end
            isClient = function() return false end
        ]], [[
            -- Client-only capability must fail
            local okCli, errCli = Kernel.Require("core.radio_os", "ServerConsumer")
            assert(okCli == false, "Client-only capability should fail on dedicated server")
            assert(string.find(errCli, "not eligible", 1, true) ~= nil, "Should report not eligible")

            -- Server capability must succeed
            local okSrv, errSrv = Kernel.Require("core.currency_server", "ServerConsumer")
            assert(okSrv == true, "Server capability should succeed on dedicated server: " .. tostring(errSrv))

            -- Pack requiring abstract trading should filter out client-only radio_os without crashing
            local okPack, errPack = Kernel.RequirePack("pack.trading_abstract", "ServerConsumer")
            assert(okPack == true, "Pack activation should succeed on server via filtering: " .. tostring(errPack))
            local statusRadio = Kernel.GetStatus("core.radio_os")
            assert(statusRadio.state == "REGISTERED", "core.radio_os should remain REGISTERED on server, not loaded or active")
        ]])

        -- 2. Pure Client Role Test
        run_role_test("Pure Client Role", [[
            isServer = function() return false end
            isClient = function() return true end
        ]], [[
            -- Server-only capability must fail
            local okSrv, errSrv = Kernel.Require("core.currency_server", "ClientConsumer")
            assert(okSrv == false, "Server-only capability should fail on pure client")
            assert(string.find(errSrv, "not eligible", 1, true) ~= nil, "Should report not eligible")

            -- Client capability must succeed
            local okCli, errCli = Kernel.Require("core.preview", "ClientConsumer")
            assert(okCli == true, "Client capability should succeed on client: " .. tostring(errCli))
        ]])

        print("psychopatz runtime role split smoke: ok")
    end)

    T.test("server_composition_sp", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SERVER = T.layerRoot("runtime_server")

        local loaded = {
            projection = 0,
            discovery = 0,
            bootstrap = 0,
            worldEvents = 0,
            vanillaDiscovery = 0,
        }

        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldProjectionServer"
        ] = function()
            loaded.projection = loaded.projection + 1
            return {}
        end
        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldDiscoveryServer"
        ] = function()
            loaded.discovery = loaded.discovery + 1
            return {}
        end
        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldBootstrapServer"
        ] = function()
            loaded.bootstrap = loaded.bootstrap + 1
            return {}
        end
        package.preload[
            "PsychopatzCore/WorldEvents/PsychopatzPZWorldEventAdapter"
        ] = function()
            loaded.worldEvents = loaded.worldEvents + 1
            return {}
        end
        package.preload[
            "PsychopatzCore/WorldEvents/PsychopatzVanillaDiscoveryAdapter"
        ] = function()
            loaded.vanillaDiscovery = loaded.vanillaDiscovery + 1
            return {}
        end

        PsychopatzCore = {
            RuntimeRole = {
                IsServer = function() return false end,
                IsClient = function() return false end,
                IsSinglePlayer = function() return true end,
                AllowsServerCode = function() return true end,
            },
            Composition = {},
        }

        local composition = assert(dofile(
            SERVER .. "PsychopatzCore/Composition/PC_ServerComposition.lua"
        ))
        assert(composition.serverLoaded == true,
            "single-player authority did not load server composition")
        assert(loaded.projection == 1,
            "single-player authority skipped SurvivorWorld projection server")
        assert(loaded.discovery == 1,
            "single-player authority skipped SurvivorWorld discovery server")
        assert(loaded.bootstrap == 1,
            "single-player authority skipped SurvivorWorld bootstrap server")
        assert(loaded.worldEvents == 1,
            "single-player authority skipped PZ world event adapter")
        assert(loaded.vanillaDiscovery == 1,
            "single-player authority skipped vanilla discovery adapter")

        -- A pure client must still refuse server composition.
        PsychopatzCore.Composition = {}
        PsychopatzCore.RuntimeRole.AllowsServerCode =
            function() return false end
        local beforeProjection = loaded.projection
        local pureClient = assert(dofile(
            SERVER .. "PsychopatzCore/Composition/PC_ServerComposition.lua"
        ))
        assert(pureClient.serverLoaded ~= true,
            "pure client loaded server composition")
        assert(loaded.projection == beforeProjection,
            "pure client loaded SurvivorWorld projection server")

        print("psychopatz_server_composition_sp_smoke: PASS")
    end)

    T.test("services", function()
        -- uses shared kernel T
        T.addPackagePaths()

        -- Smoke test for P6 Domain Capsule Refinement and Services Lookup Facade

        package.path = table.concat({
            (T.layerRoot("shared") .. "?.lua"),
            (T.layerRoot("runtime_shared") .. "?.lua"),
            package.path,
        }, ";")

        -- PZ mock globals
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

        assert(Core.Services ~= nil, "Services facade missing on Core")
        assert(Core.Features ~= nil, "Features facade missing on Core")

        -- 1. Check initial state
        assert(Core.Services.Has("inventory") == false, "inventory should not be active initially")
        assert(Core.Services.Has("currency") == false, "currency should not be active initially")

        -- 2. Retrieve Inventory service
        local inv, err = Core.Services.Get("inventory", "ServicesSmokeTest")
        assert(inv ~= nil, "Failed to get inventory service: " .. tostring(err))
        assert(type(inv.encodeItem) == "function", "inv.encodeItem missing")
        assert(inv.Constants ~= nil, "inv.Constants missing on facade")
        assert(Core.Services.Has("inventory") == true, "inventory should now be active")

        -- 3. Retrieve Currency service
        local curr, currErr = Core.Services.Get("currency", "ServicesSmokeTest")
        assert(curr ~= nil, "Failed to get currency service: " .. tostring(currErr))
        assert(type(curr.IsType) == "function", "curr.IsType missing")
        assert(Core.Services.Has("currency") == true, "currency should now be active")

        -- 4. Check ListActive
        local activeList = Core.Services.ListActive()
        assert(#activeList >= 2, "expected at least 2 active services")

        -- 5. Features alias check
        assert(Core.Features.Require == Core.Capabilities.Require, "Features.Require must alias Capabilities.Require")

        print("psychopatz services smoke: ok")
    end)

    T.test("sidebar", function()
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

        local function buttonMethod(name, fn)
            return function(self, ...)
                if fn then return fn(self, ...) end
            end
        end

        local Button = {}
        Button.__index = Button
        function Button:new(x, y, width, height, title, target, onclick)
            return setmetatable({
                Type = "ISButton", x = x, y = y, width = width, height = height,
                title = title, target = target, onclick = onclick, enable = true,
                visible = true,
            }, self)
        end
        Button.initialise = buttonMethod("initialise")
        Button.instantiate = buttonMethod("instantiate")
        Button.setDisplayBackground = buttonMethod("setDisplayBackground")
        Button.setImage = buttonMethod("setImage")
        Button.setTitle = function(self, value) self.title = value end
        Button.setVisible = function(self, value) self.visible = value end
        Button.getIsVisible = function(self) return self.visible end
        Button.setX = function(self, value) self.x = value end
        Button.setY = function(self, value) self.y = value end
        Button.setWidth = function(self, value) self.width = value end
        Button.setHeight = function(self, value) self.height = value end
        Button.getX = function(self) return self.x end
        Button.getY = function(self) return self.y end
        Button.getWidth = function(self) return self.width end
        Button.getHeight = function(self) return self.height end
        Button.getBottom = function(self) return self.y + self.height end

        ISButton = Button
        package.preload["ISUI/ISButton"] = function() return Button end
        PsychopatzCore = { UI = {
            StyleButton = function(button, variant)
                button.variant = variant
                return button
            end,
        } }
        Events = { OnTick = { Add = function() end } }
        getTimestampMs = function() return 1000 end

        local function makeChild(typeName, y, height)
            return {
                Type = typeName, x = 0, y = y, width = 48, height = height,
                visible = true,
                getBottom = function(self) return self.y + self.height end,
                getWidth = function(self) return self.width end,
                getHeight = function(self) return self.height end,
                getIsVisible = function(self) return self.visible end,
            }
        end

        local host = {
            chr = { getPlayerNum = function() return 0 end },
            children = {}, mouseOverList = {}, width = 48, height = 60,
            offHand = makeChild("ISImage", 0, 36),
            getChildren = function(self) return self.children end,
            addChild = function(self, child)
                child.parent = self
                self.children[#self.children + 1] = child
            end,
            addMouseOverToolTipItem = function(self, object, text)
                self.mouseOverList[#self.mouseOverList + 1] = {
                    object = object, displayString = text,
                }
            end,
            getHeight = function(self) return self.height end,
            setHeight = function(self, value) self.height = value end,
            getWidth = function(self) return self.width end,
            getIsVisible = function() return true end,
        }
        host.addChild(host, host.offHand)
        host.addChild(host, makeChild("ISButton", 51, 36))

        ISEquippedItem = {
            initialise = function(self) ISEquippedItem.instance = self end,
            prerender = function() end,
        }

        dofile(ROOT .. "PsychopatzSidebar.lua")
        local Sidebar = PsychopatzCore.UI.Sidebar
        Sidebar.Register({ id = "mod.first", order = 20, title = "First" })
        Sidebar.Register({ id = "mod.early", order = 10, title = "Early" })
        ISEquippedItem.initialise(host)

        local early = host.psychopatzSidebarEntries["mod.early"]
        local first = host.psychopatzSidebarEntries["mod.first"]
        equal(early.parent, host, "registered control is a sidebar child")
        equal(early:getY(), 102, "first registered control follows native controls")
        equal(first:getY(), 153, "registered controls use stable ordered spacing")
        equal(host.mouseOverList[1].object, early,
            "registered control uses the sidebar tooltip group")

        print("psychopatz_sidebar_smoke: ok")
    end)

    T.test("spatial_relation", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED_ROOT = T.layerRoot("shared")
        package.path = SHARED_ROOT .. "?.lua;" .. package.path

        PsychopatzCore = {}
        local Relation = require "PsychopatzCore/Spatial/PsychopatzSpatialRelation"

        local function assertEqual(actual, expected, label)
            if actual ~= expected then
                error((label or "assertEqual") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local function assertNear(actual, expected, label)
            if math.abs(actual - expected) > 0.000001 then
                error((label or "assertNear") .. ": expected=" .. tostring(expected)
                    .. " actual=" .. tostring(actual))
            end
        end

        local origin = { x = 100, y = 100, z = 0 }
        local cases = {
            { name = "NORTH", point = { x = 100, y = 90, z = 0 } },
            { name = "NORTHEAST", point = { x = 110, y = 90, z = 0 } },
            { name = "EAST", point = { x = 110, y = 100, z = 0 } },
            { name = "SOUTHEAST", point = { x = 110, y = 110, z = 0 } },
            { name = "SOUTH", point = { x = 100, y = 110, z = 0 } },
            { name = "SOUTHWEST", point = { x = 90, y = 110, z = 0 } },
            { name = "WEST", point = { x = 90, y = 100, z = 0 } },
            { name = "NORTHWEST", point = { x = 90, y = 90, z = 0 } },
        }

        for _, case in ipairs(cases) do
            local relation, reason = Relation.Between(origin, case.point)
            assert(relation, case.name .. " relation failed: " .. tostring(reason))
            assertEqual(relation.direction8, case.name,
                "PZ axis direction for " .. case.name)
            assertEqual(Relation.Opposite(case.name),
                Relation.Between(case.point, origin).direction8,
                "opposite symmetry for " .. case.name)
        end

        local localRelation = Relation.Between(origin, { x = 100.5, y = 100.5, z = 0 },
            { sameAreaThreshold = 1.0 })
        assert(localRelation.sameArea, "dead-zone relation should be same area")
        assertEqual(localRelation.direction8, "SAME_AREA", "same-area token")

        local measured = Relation.Between({ x = 0, y = 0, z = 0 },
            { x = 3, y = 4, z = 12 }, { distanceBands = {
                { max = 5, token = "NEAR" },
                { max = 20, token = "MEDIUM" },
            } })
        assertNear(measured.distance, 13, "numeric Euclidean distance")
        assertEqual(measured.dx, 3, "dx")
        assertEqual(measured.dy, 4, "dy")
        assertEqual(measured.dz, 12, "dz")
        assertEqual(measured.distanceBand, "MEDIUM", "configured distance band")
        assertNear(measured.bearingDegrees, 143.1301023542,
            "canonical compass bearing")

        local nan = 0 / 0
        local invalidCases = {
            { point = { x = nan, y = 0 }, reason = "XY_REQUIRED" },
            { point = { x = math.huge, y = 0 }, reason = "XY_REQUIRED" },
            { point = { x = 0, y = 0, z = -math.huge }, reason = "Z_INVALID" },
            { point = { y = 0 }, reason = "XY_REQUIRED" },
        }
        for _, case in ipairs(invalidCases) do
            local relation, reason = Relation.Between(origin, case.point)
            assertEqual(relation, nil, "invalid coordinate rejected")
            assertEqual(reason, case.reason, "invalid coordinate reason")
        end

        assertEqual(Relation.GetDirectionLabelKey("NORTHEAST"),
            "UI_PsychopatzCore_Spatial_Direction_Northeast", "direction label key")
        assertEqual(Relation.GetDirectionLabel("NORTHEAST"), "northeast",
            "fallback direction label")

        -- Observer-relative tactical bearing acceptance.
        local function assertClock(target, heading, expectedHour, expectedToken, expectedSector, label)
            local relation, reason = Relation.RelativeToHeading(origin, target, heading,
                { sameAreaThreshold = 0.1 })
            assert(relation, (label or "clock") .. " relation failed: " .. tostring(reason))
            assertEqual(relation.clockHour, expectedHour, (label or "clock") .. " hour")
            assertEqual(relation.clockToken, expectedToken, (label or "clock") .. " token")
            assertEqual(relation.relativeSector8, expectedSector, (label or "clock") .. " sector")
            return relation
        end

        local northHeading = { x = 0, y = -1 }
        assertClock({ x = 100, y = 90 }, northHeading, 12, "CLOCK_12", "AHEAD", "ahead")
        assertClock({ x = 110, y = 100 }, northHeading, 3, "CLOCK_03", "RIGHT", "right")
        assertClock({ x = 100, y = 110 }, northHeading, 6, "CLOCK_06", "BEHIND", "behind")
        assertClock({ x = 90, y = 100 }, northHeading, 9, "CLOCK_09", "LEFT", "left")

        local angle240 = math.rad(240)
        local clockEightPoint = {
            x = origin.x + math.sin(angle240) * 10,
            y = origin.y - math.cos(angle240) * 10,
        }
        assertClock(clockEightPoint, northHeading, 8, "CLOCK_08", "REAR_LEFT",
            "rear-left eight o'clock")

        for hour = 1, 12 do
            local degrees = (hour % 12) * 30
            local radians = math.rad(degrees)
            local point = {
                x = origin.x + math.sin(radians) * 10,
                y = origin.y - math.cos(radians) * 10,
            }
            local expected = string.format("CLOCK_%02d", hour)
            local relation = Relation.RelativeToHeading(origin, point, northHeading,
                { sameAreaThreshold = 0.1 })
            assert(relation, "clock sector " .. hour .. " should resolve")
            assertEqual(relation.clockHour, hour, "clock sector hour " .. hour)
            assertEqual(relation.clockToken, expected, "clock sector token " .. hour)
        end

        local diagonalHeading = { x = 3, y = -3 }
        local diagonalScaled = { x = 30, y = -30 }
        local diagTarget = { x = 110, y = 90 }
        local diagA = Relation.RelativeToHeading(origin, diagTarget, diagonalHeading,
            { sameAreaThreshold = 0.1 })
        local diagB = Relation.RelativeToHeading(origin, diagTarget, diagonalScaled,
            { sameAreaThreshold = 0.1 })
        assertEqual(diagA.clockToken, "CLOCK_12", "non-cardinal heading forward")
        assertEqual(diagB.clockToken, diagA.clockToken, "heading scale invariance")

        local rotated = Relation.RelativeToHeading(origin, { x = 110, y = 100 },
            { x = 1, y = 0 }, { sameAreaThreshold = 0.1 })
        assertEqual(rotated.clockToken, "CLOCK_12", "observer rotation updates clock relation")

        local invalidHeading, invalidHeadingReason = Relation.RelativeToHeading(origin,
            { x = 110, y = 100 }, { x = 0, y = 0 })
        assertEqual(invalidHeading, nil, "zero heading rejected")
        assertEqual(invalidHeadingReason, "HEADING_ZERO", "zero heading reason")

        local malformedHeading, malformedHeadingReason = Relation.RelativeToHeading(origin,
            { x = 110, y = 100 }, { x = 0 / 0, y = 1 })
        assertEqual(malformedHeading, nil, "invalid heading rejected")
        assertEqual(malformedHeadingReason, "HEADING_XY_REQUIRED", "invalid heading reason")

        local sameAreaClock = Relation.RelativeToHeading(origin,
            { x = 100.05, y = 100.05 }, northHeading, { sameAreaThreshold = 1.0 })
        assert(sameAreaClock and sameAreaClock.sameArea, "same-area clock relation exists")
        assertEqual(sameAreaClock.clockHour, nil, "same-area suppresses clock hour")
        assertEqual(sameAreaClock.clockToken, nil, "same-area suppresses clock token")
        assertEqual(sameAreaClock.relativeSector8, nil, "same-area suppresses relative sector")

        assertEqual(Relation.GetClockLabelKey("CLOCK_08"),
            "UI_PsychopatzCore_Spatial_Clock_08", "clock label key")
        assertEqual(Relation.GetClockLabel("CLOCK_08"), "8 o'clock", "clock fallback label")
        assertEqual(Relation.GetRelativeSectorLabelKey("REAR_LEFT"),
            "UI_PsychopatzCore_Spatial_Relative_RearLeft", "relative sector label key")
        assertEqual(Relation.GetRelativeSectorLabel("REAR_LEFT"), "behind us, left side",
            "relative sector fallback label")

        local function pointAtClockDegrees(degrees, radius)
            local radians = math.rad(degrees)
            return {
                x = origin.x + math.sin(radians) * (radius or 10),
                y = origin.y - math.cos(radians) * (radius or 10),
            }
        end

        local justBeforeBoundary = Relation.RelativeToHeading(origin,
            pointAtClockDegrees(14.999), northHeading, { sameAreaThreshold = 0.1 })
        local exactBoundary = Relation.RelativeToHeading(origin,
            pointAtClockDegrees(15.0), northHeading, { sameAreaThreshold = 0.1 })
        local justAfterBoundary = Relation.RelativeToHeading(origin,
            pointAtClockDegrees(15.001), northHeading, { sameAreaThreshold = 0.1 })
        assertEqual(justBeforeBoundary.clockToken, "CLOCK_12",
            "clock boundary below 15 degrees")
        assertEqual(exactBoundary.clockToken, "CLOCK_01",
            "clock boundary at 15 degrees is deterministic")
        assertEqual(justAfterBoundary.clockToken, "CLOCK_01",
            "clock boundary above 15 degrees")

        print("psychopatz spatial relation: ok")
    end)

    T.test("square_rules", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function equal(actual, expected, message)
            if actual ~= expected then
                error((message or "assertion failed") .. ": expected "
                    .. tostring(expected) .. ", got " .. tostring(actual))
            end
        end

        package.path = table.concat({
            (T.layerRoot("shared") .. "?.lua"),
            package.path,
        }, ";")

        local function javaList(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        local function object(sprite, properties, data, grid)
            local propertySet = properties or {}
            local propertyContainer = {
                Is = function(_, key) return propertySet[key] ~= nil end,
                Val = function(_, key) return propertySet[key] end,
            }
            local spriteValue = {
                getName = function() return sprite end,
                getProperties = function() return propertyContainer end,
                getSpriteGrid = function() return grid end,
            }
            return {
                getSprite = function() return spriteValue end,
                getProperties = function() return propertyContainer end,
                getModData = function() return data or {} end,
            }
        end

        local squares = {}
        local function square(x, y, objects, data)
            local value = {
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return 0 end,
                getObjects = function() return javaList(objects or {}) end,
                getModData = function() return data or {} end,
            }
            squares[x .. ":" .. y .. ":0"] = value
            return value
        end

        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return squares[x .. ":" .. y .. ":" .. z]
                end,
            }
        end

        local bedSquare = square(1, 1, {
            object("furniture_bedding_01_0", {
                BedType = "GoodBed", CustomName = "Bed", Facing = "E",
            }, nil, {
                getSpriteGridPosX = function() return 0 end,
                getSpriteGridPosY = function() return 0 end,
                getWidth = function() return 2 end,
                getHeight = function() return 1 end,
            }),
        })
        square(2, 1, { object("vegetation_farming_01_4") })
        square(3, 1, {}, { farming = true })
        square(4, 1, {})

        local Rules = require "PsychopatzCore/World/PsychopatzSquareRules"
        equal(Rules.MatchSquare(bedSquare, "bed"), true, "bed property rule")
        local bed = Rules.DescribeBed(bedSquare)
        equal(bed.x, 2, "multi-tile bed center x")
        equal(bed.y, 1.5, "multi-tile bed center y")
        equal(bed.axis, "x", "multi-tile bed axis")
        equal(bed.facing, "E", "bed facing")
        equal(Rules.MatchAt(2, 1, 0, "farmland"), true, "farmland sprite rule")
        equal(Rules.MatchAt(3, 1, 0, "farmland"), true, "farmland mod-data rule")
        equal(Rules.MatchAt(4, 1, 0, "farmland"), false, "ordinary ground rejected")

        local valid, reason = Rules.ValidateRegion({
            levels = { [0] = { rows = { [1] = { 2, 3 } } } },
        }, "farmland")
        equal(valid, true, "all-farmland region accepted")

        valid, reason = Rules.ValidateRegion({
            levels = { [0] = { rows = { [1] = { 2, 4 } } } },
        }, "farmland")
        equal(valid, false, "mixed ground region rejected")
        equal(reason, "FARMLAND_REQUIRED", "region rejection reason")

        print("psychopatz_square_rules_smoke: ok")
    end)

    T.test("toggle_button", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local CLIENT = T.layerRoot("runtime_client")
        package.path = CLIENT .. "?.lua;" .. package.path

        PsychopatzCore = { UI = {} }
        local UI = PsychopatzCore.UI
        UI.SetButtonVariant = function(button, variant)
            button.variant = variant
        end
        UI.StyleButton = UI.SetButtonVariant
        UI.CreateButton = function(parent, definition)
            local button = {
                target = definition.target or parent,
                onclick = definition.onclick,
                title = definition.title,
            }
            function button:setTitle(value) self.title = value end
            if parent and parent.addChild then parent:addChild(button) end
            return button
        end

        package.preload["PsychopatzCore/UI/Components/PsychopatzUIControls"] =
            function() return UI end

        dofile(CLIENT .. "PsychopatzCore/UI/Components/PsychopatzToggleButton.lua")

        local parent = {
            children = {},
            addChild = function(self, child) self.children[#self.children + 1] = child end,
        }
        local changes = {}
        local button = UI.CreateToggleButton(parent, {
            offTitle = "Debug Access: OFF",
            onTitle = "Debug Access: ON",
            offVariant = "quiet",
            onVariant = "success",
            autoToggle = true,
            onChange = function(_, _, value) changes[#changes + 1] = value end,
        })

        assert(button:getToggleState() == false, "toggle starts enabled")
        assert(button.title == "Debug Access: OFF", "off title was not applied")
        assert(button.variant == "quiet", "off variant was not applied")

        button.onclick(button.target, button)
        assert(button:getToggleState() == true, "toggle did not enable")
        assert(button.title == "Debug Access: ON", "on title was not applied")
        assert(button.variant == "success", "on variant was not applied")
        assert(changes[1] == true, "onChange did not receive enabled state")

        button.onclick(button.target, button)
        assert(button:getToggleState() == false, "toggle did not disable")
        assert(changes[2] == false, "onChange did not receive disabled state")

        print("psychopatz_toggle_button_smoke: ok")
    end)

    T.test("traits", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT =
            T.path("runtime_shared", "PsychopatzCore/Traits/")

        local function assertEqual(actual, expected, label)
            if actual ~= expected then
                error((label or "assertEqual") .. ": expected="
                    .. tostring(expected) .. " actual=" .. tostring(actual))
            end
        end

        local engineTraits = {}
        local definitions = {}
        CharacterTrait = {
            get = function(location) return engineTraits[location] end,
            register = function(resource)
                local trait = {
                    resource = resource,
                    toString = function(self) return self.resource end,
                }
                engineTraits[resource] = trait
                return trait
            end,
        }
        ResourceLocation = { of = function(value) return value end }
        CharacterTraitDefinition = {
            getCharacterTraitDefinition = function(trait)
                return definitions[trait]
            end,
            addCharacterTraitDefinition = function(trait, name, cost, description)
                definitions[trait] = {
                    name = getText and getText(name) or name,
                    cost = cost,
                    description = getText and getText(description) or description,
                    exclusions = {},
                }
                return definitions[trait]
            end,
            setMutualExclusive = function(left, right)
                definitions[left].exclusions[right] = true
                definitions[right].exclusions[left] = true
            end,
        }
        Events = { OnGameBoot = { Add = function() end } }
        getText = function(key) return "Localized " .. tostring(key) end

        PsychopatzCore = {}
        dofile(ROOT .. "PsychopatzTraitRegistry.lua")
        local Traits = PsychopatzCore.Traits
        local ok = Traits.RegisterCatalog("Example", {
            { id = "Example_A", resource = "example:a", cost = 2,
                uiName = "UI_A", uiDescription = "UI_A_Description" },
            { id = "Example_B", resource = "example:b", cost = 0,
                uiName = "UI_B", uiDescription = "UI_B_Description" },
        }, { { "Example_A", "Example_B" } })
        assertEqual(ok, true, "catalog registration")
        assertEqual(#Traits.GetDefinitions("Example"), 2, "catalog definitions")
        assertEqual(definitions[Traits.EngineTraits.Example_A].cost, 2,
            "vanilla cost retained")
        assertEqual(definitions[Traits.EngineTraits.Example_A].name,
            "Localized UI_A", "trait label localized by engine registration")
        assertEqual(definitions[Traits.EngineTraits.Example_A]
            .exclusions[Traits.EngineTraits.Example_B], true,
            "mutual exclusion registered")

        local known = {
            values = { Traits.EngineTraits.Example_A },
            size = function(self) return #self.values end,
            get = function(self, index) return self.values[index + 1] end,
        }
        local player = {
            getCharacterTraits = function()
                return { getKnownTraits = function() return known end }
            end,
        }
        local selected, reason = Traits.ReadPlayer(player, "Example")
        assertEqual(reason, "ready", "player traits synchronized")
        assertEqual(selected.Example_A, true, "selected trait read")
        assertEqual(Traits.PlayerHas(player, "example:a", "Example"), true,
            "resource alias read")

        print("psychopatz_traits_smoke: ok")
    end)

    T.test("translation_coverage_model", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local CLIENT = T.layerRoot("runtime_client")
        package.path = CLIENT .. "?.lua;" .. package.path

        PsychopatzCore = {
            Translation = {
                GetKey = function(key, fallback) return fallback or key end,
                FormatKey = function(_, fallback) return fallback end,
            },
        }
        CustomTranslationManager = {
            getLanguage = function() return "TL" end,
        }

        local Model = dofile(CLIENT
            .. "PsychopatzCore/UI/PsychopatzTranslationCoverageWindow_Model.lua")
        local missing = { status = "missing_key", key = "UI_Missing" }
        local translated = { status = "translated", key = "UI_Hello" }

        assert(Model.MatchesFilter(missing, "needs"),
            "needs filter dropped a missing key")
        assert(not Model.MatchesFilter(translated, "needs"),
            "needs filter included translated content")
        assert(Model.MatchesFilter(translated, "all"),
            "all filter dropped translated content")
        assert(Model.MatchesSearch({ modID = "Core", systemName = "UI",
            key = "UI_Hello", status = "translated" }, "hello"),
            "search did not match a key")
        assert(Model.DisplayValue(nil) == "-", "nil display value changed")
        assert(Model.CurrentLanguage(CustomTranslationManager) == "TL",
            "language provider was not used")
        assert(Model.EmptySnapshot(CustomTranslationManager).language == "TL",
            "empty snapshot language changed")

        print("psychopatz_translation_coverage_model_smoke: ok")
    end)

    T.test("unified_runtime_readiness", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.installMemoryStorage()

        local VERSIONED_SERVER = T.layerRoot("runtime_server")
        local VERSIONED_SHARED = T.layerRoot("runtime_shared")
        local COMMON_SHARED = T.layerRoot("shared")
        package.path = VERSIONED_SERVER .. "?.lua;"
            .. VERSIONED_SHARED .. "?.lua;"
            .. COMMON_SHARED .. "?.lua;"
            .. package.path

        local function assertEqual(actual, expected, msg)
            if actual ~= expected then
                error((msg or "mismatch") .. ": expected=" .. tostring(expected) .. " actual=" .. tostring(actual))
            end
        end

        -- Mock PZ event registry
        local eventCallbacks = {}
        local function makeEvent(name)
            eventCallbacks[name] = {}
            return {
                Add = function(fn)
                    eventCallbacks[name][#eventCallbacks[name] + 1] = fn
                end,
                Remove = function(fn)
                    local list = eventCallbacks[name]
                    for i = #list, 1, -1 do
                        if list[i] == fn then
                            table.remove(list, i)
                        end
                    end
                end,
                Fire = function(...)
                    local copy = {}
                    for i = 1, #eventCallbacks[name] do
                        copy[i] = eventCallbacks[name][i]
                    end
                    for i = 1, #copy do
                        copy[i](...)
                    end
                end,
                Count = function()
                    return #eventCallbacks[name]
                end,
            }
        end

        Events = {
            OnInitGlobalModData = makeEvent("OnInitGlobalModData"),
            OnServerStarted = makeEvent("OnServerStarted"),
            OnGameStart = makeEvent("OnGameStart"),
            OnCreatePlayer = makeEvent("OnCreatePlayer"),
            OnClientCommand = makeEvent("OnClientCommand"),
            OnResetLua = makeEvent("OnResetLua"),
            OnSave = makeEvent("OnSave"),
            OnTick = makeEvent("OnTick"),
            OnPreUIDraw = makeEvent("OnPreUIDraw"),
            OnZombieUpdate = makeEvent("OnZombieUpdate"),
            OnWorldSound = makeEvent("OnWorldSound"),
            OnAmbientSound = makeEvent("OnAmbientSound"),
            OnDeviceText = makeEvent("OnDeviceText"),
            OnThunderEvent = makeEvent("OnThunderEvent"),
            LoadGridsquare = makeEvent("LoadGridsquare"),
        }

        local roots = {}
        ModData = {
            getOrCreate = function(key)
                roots[key] = roots[key] or {}
                return roots[key]
            end,
            get = function(key) return roots[key] end,
        }

        local worldHours = 12.5
        getGameTime = function()
            return { getWorldAgeHours = function() return worldHours end }
        end

        local mockClient = false
        local mockServer = false
        isClient = function() return mockClient end
        isServer = function() return mockServer end

        local localPlayers = {}
        local onlinePlayers = {}
        local getSpecificCalls = 0
        getNumActivePlayers = function() return 1 end
        getSpecificPlayer = function(idx)
            getSpecificCalls = getSpecificCalls + 1
            return localPlayers[idx or 0]
        end
        getOnlinePlayers = function()
            return {
                size = function() return #onlinePlayers end,
                get = function(_, i) return onlinePlayers[i + 1] end,
            }
        end

        local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
        local Resolver = require "PsychopatzCore/Kernel/PC_CapabilityResolver"
        local Util = require "PsychopatzCore/Collections/PC_Util"
        local Players = require "PsychopatzCore/Runtime/PC_Players"
        local TickBusMod = require "PsychopatzCore/Events/PC_TickBus"
        local WorldReadiness = require "PsychopatzCore/Runtime/PC_WorldReadiness"
        local EngineSignals = require "PsychopatzCore/Events/PC_EngineSignals"
        local BootstrapServer = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldBootstrapServer"

        local function makePlayer(id, x, y, z, isLocal)
            return {
                id = id,
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return z or 0 end,
                isLocalPlayer = isLocal ~= nil and function() return isLocal end or nil,
            }
        end

        -- 1. Verify all 4 topology modes and PC_CapabilityResolver SP fix
        local hostP = makePlayer("host", 100, 200, 0)
        local remoteP = makePlayer("remote", 300, 400, 0)

        -- SINGLEPLAYER
        mockClient, mockServer = false, false
        localPlayers = { [0] = hostP }
        onlinePlayers = {}
        assertEqual(RuntimeRole.GetMode(), "SINGLEPLAYER", "SP mode")
        assertEqual(RuntimeRole.HasServerAuthority(), true, "SP HasServerAuthority")
        assertEqual(RuntimeRole.HasLocalClient(), true, "SP HasLocalClient")
        assertEqual(RuntimeRole.HasRemoteClients(), false, "SP HasRemoteClients")
        assertEqual(RuntimeRole.IsLocalPlayer(hostP), true, "SP local player")
        assertEqual(RuntimeRole.IsLocalPlayer(remoteP), false, "SP non-local player")
        assertEqual(Resolver.IsRoleEligible({ roles = { server = true } }), true,
            "PC_CapabilityResolver must admit server capabilities in SP")
        assertEqual(Resolver.IsRoleEligible({ roles = { client = true } }), true,
            "PC_CapabilityResolver must admit client capabilities in SP")

        -- LISTEN_HOST
        mockClient, mockServer = true, true
        localPlayers = { [0] = hostP }
        onlinePlayers = { hostP, remoteP }
        assertEqual(RuntimeRole.GetMode(), "LISTEN_HOST", "Listen-Host mode")
        assertEqual(RuntimeRole.HasServerAuthority(), true, "Listen-Host HasServerAuthority")
        assertEqual(RuntimeRole.HasLocalClient(), true, "Listen-Host HasLocalClient")
        assertEqual(RuntimeRole.HasRemoteClients(), true, "Listen-Host HasRemoteClients")
        assertEqual(RuntimeRole.IsLocalPlayer(hostP), true, "Listen-Host local host player")
        assertEqual(RuntimeRole.IsLocalPlayer(remoteP), false, "Listen-Host remote player")
        assertEqual(Players.GetOnlineCount(), 2, "Listen-Host deduplicates host + remote")

        -- DEDICATED_SERVER
        mockClient, mockServer = false, true
        localPlayers = {}
        onlinePlayers = { remoteP }
        getSpecificCalls = 0
        assertEqual(RuntimeRole.GetMode(), "DEDICATED_SERVER", "Dedicated mode")
        assertEqual(RuntimeRole.HasServerAuthority(), true, "Dedicated HasServerAuthority")
        assertEqual(RuntimeRole.HasLocalClient(), false, "Dedicated HasLocalClient")
        assertEqual(RuntimeRole.HasRemoteClients(), true, "Dedicated HasRemoteClients")
        assertEqual(RuntimeRole.IsLocalPlayer(remoteP), false, "Dedicated has no local player")
        assertEqual(Players.GetOnlineCount(), 1, "Dedicated online count")
        assertEqual(getSpecificCalls, 0, "Dedicated server must never call getSpecificPlayer(0)")
        assertEqual(Resolver.IsRoleEligible({ roles = { server = true } }), true, "Dedicated server cap")
        assertEqual(Resolver.IsRoleEligible({ roles = { client = true } }), false, "Dedicated rejects client cap")

        -- REMOTE_CLIENT
        mockClient, mockServer = true, false
        localPlayers = { [0] = hostP }
        onlinePlayers = { hostP, remoteP }
        assertEqual(RuntimeRole.GetMode(), "REMOTE_CLIENT", "Remote client mode")
        assertEqual(RuntimeRole.HasServerAuthority(), false, "Remote client HasServerAuthority")
        assertEqual(RuntimeRole.HasLocalClient(), true, "Remote client HasLocalClient")
        assertEqual(RuntimeRole.HasRemoteClients(), false, "Remote client HasRemoteClients")
        assertEqual(Resolver.IsRoleEligible({ roles = { server = true } }), false, "Remote client rejects server cap")
        assertEqual(Resolver.IsRoleEligible({ roles = { client = true } }), true, "Remote client admits client cap")

        -- 2. Dedicated MP 0-player startup -> idle ticks -> delayed remote player join
        mockClient, mockServer = false, true
        localPlayers = {}
        onlinePlayers = {}
        WorldReadiness.Reset()
        BootstrapServer.ResetForTests()

        local stagesSeen = {}
        local orderSeen = {}
        WorldReadiness.OnPersistenceLoaded("test.persist", function(ctx)
            stagesSeen[#stagesSeen + 1] = "PERSISTENCE_LOADED"
            orderSeen[#orderSeen + 1] = "persist"
        end, 10)
        WorldReadiness.OnWorldAnchored("test.anchor_after_core", function(ctx)
            stagesSeen[#stagesSeen + 1] = "WORLD_ANCHORED"
            orderSeen[#orderSeen + 1] = "anchor_after_core"
            assert(BootstrapServer.Completed == true, "Core bootstrap must run before priority 50 adopters")
        end, 50)
        WorldReadiness.OnSimulationReady("test.sim", function(ctx)
            stagesSeen[#stagesSeen + 1] = "SIMULATION_ACTIVE"
            orderSeen[#orderSeen + 1] = "sim"
        end, 10)

        Events.OnServerStarted.Fire()
        assertEqual(WorldReadiness.GetStage(), "PERSISTENCE_LOADED",
            "Dedicated MP with 0 players stays in PERSISTENCE_LOADED")
        assertEqual(BootstrapServer.Completed == true, false,
            "SurvivorWorld bootstrap must NOT fail/run with 0 players")
        assertEqual(BootstrapServer.LastStatus, nil,
            "Zero failed bootstrap attempts before anchor")

        -- 50 idle ticks with 0 players: stays cleanly in PERSISTENCE_LOADED
        for _ = 1, 50 do
            TickBusMod.TickBus.Pump()
        end
        assertEqual(WorldReadiness.GetStage(), "PERSISTENCE_LOADED",
            "50 idle ticks with 0 players stays in PERSISTENCE_LOADED")

        -- Delayed remote player connects -> anchor probe picks up player
        onlinePlayers = { makePlayer("mp_joiner", 10500, 9800, 0) }
        for _ = 1, 20 do
            TickBusMod.TickBus.Pump()
        end
        assertEqual(WorldReadiness.GetStage(), "SIMULATION_ACTIVE",
            "Delayed MP player join advances readiness to SIMULATION_ACTIVE")
        assertEqual(BootstrapServer.Completed, true,
            "SurvivorWorld bootstrapped exactly once on delayed MP join")
        assert(BootstrapServer.LastStatus and BootstrapServer.LastStatus.active == true,
            "Bootstrap status active")
        assert(BootstrapServer.LastStatus.counts.communities > 0, "Communities generated")
        assert(BootstrapServer.LastStatus.counts.groups > 0, "Groups generated")
        assertEqual(#orderSeen, 3, "All 3 readiness stages fired in order")
        assertEqual(orderSeen[1], "persist", "stage 1")
        assertEqual(orderSeen[2], "anchor_after_core", "stage 2")
        assertEqual(orderSeen[3], "sim", "stage 3")

        -- Late subscriber replays immediately
        local lateReplayed = false
        WorldReadiness.OnSimulationReady("test.late", function(ctx)
            lateReplayed = (ctx.stage == "SIMULATION_ACTIVE" and ctx.anchor and ctx.anchor.x == 10500)
        end, 90)
        assertEqual(lateReplayed, true, "Late OnSimulationReady subscriber must replay immediately")

        -- Verify OnCreatePlayer(playerIndex, player) 2-argument signature:
        -- In SP, OnCreatePlayer defers until OnGameStart (after IsoPlayer:updateUsername());
        -- once persistence is loaded or in Listen-Host/MP, OnCreatePlayer(0, player) extracts 2nd arg.
        mockClient, mockServer = false, false
        local spPlayer = makePlayer("sp_hero", 420, 840, 0)
        localPlayers = { [0] = spPlayer }
        onlinePlayers = {}
        WorldReadiness.Reset()
        Events.OnCreatePlayer.Fire(0, spPlayer)
        assertEqual(WorldReadiness.GetStage(), "BOOTING",
            "SP OnCreatePlayer defers until OnGameStart (after IsoPlayer:updateUsername)")
        Events.OnGameStart.Fire()
        assertEqual(WorldReadiness.GetStage(), "SIMULATION_ACTIVE",
            "SP OnGameStart anchors world cleanly")
        assertEqual(WorldReadiness.GetAnchor().x, 420, "SP OnGameStart extracted local player anchor")

        mockClient, mockServer = true, true
        localPlayers = {}
        onlinePlayers = {}
        WorldReadiness.Reset()
        local lhPlayer = makePlayer("lh_hero", 512, 768, 0)
        Events.OnCreatePlayer.Fire(0, lhPlayer)
        assertEqual(WorldReadiness.GetStage(), "SIMULATION_ACTIVE",
            "OnCreatePlayer(0, player) anchors Listen-Host world cleanly")
        assertEqual(WorldReadiness.GetAnchor().x, 512, "OnCreatePlayer extracted 2nd arg player anchor")

        -- 3. PC_EngineSignals SP OnWorldSound(Alarm) vs MP OnAmbientSound("burglar2") parity + dedupe
        EngineSignals.Reset({ clearSubscribers = true })
        local alarms = {}
        local metas = {}
        EngineSignals.Subscribe("HOUSE_ALARM", "test.alarm", function(sig)
            alarms[#alarms + 1] = sig
        end, 10)
        EngineSignals.Subscribe("AMBIENT_META", "test.meta", function(sig)
            metas[#metas + 1] = sig
        end, 10)

        local fakeAlarmSource = { __class = "zombie.iso.Alarm" }
        Events.OnWorldSound.Fire(1000, 2000, 0, 80, 100, fakeAlarmSource)
        assertEqual(#alarms, 1, "SP OnWorldSound(Alarm) emitted HOUSE_ALARM")
        assertEqual(alarms[1].category, "house_alarm", "SP alarm category")

        -- Same quantized location & minute via MP OnAmbientSound("burglar2") is deduplicated
        Events.OnAmbientSound.Fire("burglar2", 1002, 2001)
        assertEqual(#alarms, 1, "Duplicate same-window HOUSE_ALARM deduplicated")

        -- Ongoing SP OnWorldSound pulse after >= 1.5s advances to subscribers for retry/silence tracking
        local fakeNowMs = 10000
        getTimestampMs = function() return fakeNowMs end
        EngineSignals.Reset()
        Events.OnWorldSound.Fire(1000, 2000, 0, 80, 100, fakeAlarmSource)
        assertEqual(#alarms, 2, "Initial timed SP OnWorldSound(Alarm) emitted HOUSE_ALARM")
        Events.OnWorldSound.Fire(1000, 2000, 0, 80, 100, fakeAlarmSource)
        assertEqual(#alarms, 2, "Immediate same-origin burst deduplicated")
        fakeNowMs = fakeNowMs + 2000
        Events.OnWorldSound.Fire(1000, 2000, 0, 80, 100, fakeAlarmSource)
        assertEqual(#alarms, 3, "Ongoing SP OnWorldSound pulse after 2s forwarded for retry/end tracking")
        getTimestampMs = nil

        -- Different location MP OnAmbientSound("burglar2") emits identical HOUSE_ALARM signal
        Events.OnAmbientSound.Fire("burglar2", 1500, 2500)
        assertEqual(#alarms, 4, "MP OnAmbientSound('burglar2') emitted HOUSE_ALARM")
        assertEqual(alarms[4].type, "HOUSE_ALARM", "MP alarm type")
        assertEqual(alarms[4].category, "house_alarm", "MP alarm category")

        -- Meta sound
        Events.OnAmbientSound.Fire("GunshotDistant", 1100, 2100)
        assertEqual(#metas, 1, "Meta ambient sound emitted")
        assertEqual(metas[1].category, "gunshot", "Meta ambient category")

        -- 4. PC_Util Kahlua2 safety: sort 2,500 items, sortedKeys, assertFlatPayload, safeBoundary
        local bigList = {}
        for i = 1, 2500 do
            bigList[i] = (i % 50 == 0) and 42 or (2501 - i)
        end
        Util.sort(bigList)
        for i = 2, #bigList do
            assert(bigList[i - 1] <= bigList[i], "Util.sort ordering broken at " .. tostring(i))
        end

        local keys = Util.sortedKeys({ z = 1, a = 2, m = 3 })
        assertEqual(keys[1], "a", "sortedKeys[1]")
        assertEqual(keys[2], "m", "sortedKeys[2]")
        assertEqual(keys[3], "z", "sortedKeys[3]")

        assertEqual(Util.hasMethod(spPlayer, "getX"), true, "hasMethod true")
        assertEqual(Util.hasMethod(spPlayer, "missingFn"), false, "hasMethod false")
        assertEqual(Util.isClass(fakeAlarmSource, "Alarm"), true, "isClass suffix match")

        local flatOk = Util.assertFlatPayload({ a = 1, b = "ok", c = { 1, 2, 3 } })
        assertEqual(flatOk, true, "flat payload valid")

        local cyclic = { a = 1 }
        cyclic.self = cyclic
        local cycOk, cycErr = Util.assertFlatPayload(cyclic)
        assertEqual(cycOk, false, "cyclic payload rejected")
        assertEqual(cycErr, "payload_cycle_detected", "cycle reason")

        local fnOk, fnErr = Util.assertFlatPayload({ cb = function() end })
        assertEqual(fnOk, false, "function payload rejected")
        assertEqual(fnErr, "payload_invalid_value_type:function", "function reason")

        local sparseOk, sparseErr = Util.assertFlatPayload({ [1] = "a", [4] = "b" })
        assertEqual(sparseOk, false, "sparse array rejected")
        assertEqual(sparseErr, "payload_sparse_array", "sparse reason")

        local mixedOk, mixedErr = Util.assertFlatPayload({ [1] = "a", foo = "b" })
        assertEqual(mixedOk, false, "mixed keys rejected")
        assertEqual(mixedErr, "payload_mixed_key_types", "mixed reason")

        Util.ResetBoundariesForTests()
        local bOk, bVal = Util.safeBoundary("test.ok_boundary", function(x, y) return x + y end, 3, 4)
        assertEqual(bOk, true, "safeBoundary happy path")
        assertEqual(bVal, 7, "safeBoundary return value")
        assertEqual(Util.GetBoundaryStatus("test.ok_boundary").status, "OK", "boundary OK")

        local fOk, fErr = Util.safeBoundary("test.bad_boundary", function() error("boom_injected") end)
        assertEqual(fOk, false, "safeBoundary contains error")
        assert(string.find(tostring(fErr), "boom_injected", 1, true), "safeBoundary preserves error text")
        local st = Util.GetBoundaryStatus("test.bad_boundary")
        assertEqual(st.status, "DEGRADED", "boundary marked DEGRADED")
        assertEqual(st.errorCount, 1, "boundary errorCount")

        -- 5. PC_TickBus ZombieUpdateBus and ChunkLoadBus
        local zCalls, cCalls = 0, 0
        TickBusMod.ZombieUpdateBus.Subscribe("test.z", function() zCalls = zCalls + 1 end, { priority = 10 })
        TickBusMod.ChunkLoadBus.Subscribe("test.c", function() cCalls = cCalls + 1 end, { priority = 10 })
        assertEqual(Events.OnZombieUpdate.Count(), 1, "ZombieUpdateBus attached")
        assertEqual(Events.LoadGridsquare.Count(), 1, "ChunkLoadBus attached")
        Events.OnZombieUpdate.Fire({})
        Events.LoadGridsquare.Fire({})
        assertEqual(zCalls, 1, "ZombieUpdateBus dispatched")
        assertEqual(cCalls, 1, "ChunkLoadBus dispatched")
        TickBusMod.ZombieUpdateBus.Unsubscribe("test.z")
        TickBusMod.ChunkLoadBus.Unsubscribe("test.c")
        assertEqual(Events.OnZombieUpdate.Count(), 0, "ZombieUpdateBus detached when empty")
        assertEqual(Events.LoadGridsquare.Count(), 0, "ChunkLoadBus detached when empty")

        print("psychopatz_unified_runtime_readiness_smoke: PASS")
    end)

    T.test("unified_transport", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local COMMON_SHARED = T.layerRoot("shared")
        local VERSIONED_SHARED = T.layerRoot("runtime_shared")
        package.path = COMMON_SHARED .. "?.lua;"
            .. VERSIONED_SHARED .. "?.lua;"
            .. package.path

        local function assertEqual(actual, expected, msg)
            if actual ~= expected then
                error((msg or "mismatch") .. ": expected=" .. tostring(expected) .. " actual=" .. tostring(actual))
            end
        end

        local eventCallbacks = {}
        local function makeEvent(name)
            eventCallbacks[name] = {}
            return {
                Add = function(fn)
                    eventCallbacks[name][#eventCallbacks[name] + 1] = fn
                end,
                Remove = function(fn)
                    local list = eventCallbacks[name]
                    for i = #list, 1, -1 do
                        if list[i] == fn then table.remove(list, i) end
                    end
                end,
                Fire = function(...)
                    local copy = {}
                    for i = 1, #eventCallbacks[name] do copy[i] = eventCallbacks[name][i] end
                    for i = 1, #copy do copy[i](...) end
                end,
            }
        end

        Events = {
            OnClientCommand = makeEvent("OnClientCommand"),
            OnServerCommand = makeEvent("OnServerCommand"),
            OnTick = makeEvent("OnTick"),
            OnPreUIDraw = makeEvent("OnPreUIDraw"),
        }

        local socketServerCommands = {}
        local socketClientCommands = {}
        local triggerEvents = {}

        sendServerCommand = function(arg1, arg2, arg3, arg4)
            if arg4 ~= nil then
                socketServerCommands[#socketServerCommands + 1] = {
                    player = arg1, moduleId = arg2, command = arg3, payload = arg4,
                }
            else
                socketServerCommands[#socketServerCommands + 1] = {
                    player = nil, moduleId = arg1, command = arg2, payload = arg3,
                }
            end
        end

        sendClientCommand = function(player, moduleId, command, payload)
            socketClientCommands[#socketClientCommands + 1] = {
                player = player, moduleId = moduleId, command = command, payload = payload,
            }
        end

        triggerEvent = function(eventName, moduleId, command, payload)
            triggerEvents[#triggerEvents + 1] = {
                eventName = eventName, moduleId = moduleId, command = command, payload = payload,
            }
            if Events[eventName] then
                Events[eventName].Fire(moduleId, command, payload)
            end
        end

        local mockClient, mockServer = false, false
        isClient = function() return mockClient end
        isServer = function() return mockServer end

        local hostP = { id = "host", getX = function() return 10 end, getY = function() return 20 end }
        local remoteP = { id = "remote", getX = function() return 30 end, getY = function() return 40 end }
        local localPlayers = { [0] = hostP }
        local onlinePlayers = {}

        getNumActivePlayers = function() return 1 end
        getSpecificPlayer = function(idx) return localPlayers[idx or 0] end
        getOnlinePlayers = function()
            return {
                size = function() return #onlinePlayers end,
                get = function(_, i) return onlinePlayers[i + 1] end,
            }
        end

        local Util = require "PsychopatzCore/Collections/PC_Util"
        local TickBusMod = require "PsychopatzCore/Events/PC_TickBus"
        local Transport = require "PsychopatzCore/Runtime/PC_Transport"
        Transport.ValidatePayloads = true

        local function clearMocks()
            socketServerCommands = {}
            socketClientCommands = {}
            triggerEvents = {}
        end

        -- 1. SINGLEPLAYER: non-reentrant loopback, exact-once delivery, zero sockets
        mockClient, mockServer = false, false
        localPlayers = { [0] = hostP }
        onlinePlayers = {}
        Transport.ResetForTests({ clearHandlers = true })
        clearMocks()

        local spServerCalls = {}
        local spClientCalls = {}
        local inServerTick = true

        Transport.RegisterServerHandler("TestMod", "Ping", function(player, payload, meta)
            assertEqual(inServerTick, false, "SP authority loopback must not re-enter mid-tick")
            spServerCalls[#spServerCalls + 1] = { player = player, payload = payload, origin = meta.origin }
            -- Replying from inside a server handler queues onto client loopback
            Transport.SendToClient(player, "TestMod", "Pong", { echo = payload.seq })
        end)

        Transport.RegisterClientHandler("TestMod", "Pong", function(payload, meta)
            spClientCalls[#spClientCalls + 1] = { payload = payload, origin = meta.origin }
        end)

        local ok1, r1 = Transport.SendToAuthority("TestMod", "Ping", { seq = 1 }, hostP)
        assertEqual(ok1, true, "SP SendToAuthority succeeded")
        assertEqual(r1, "loopback_queued", "SP SendToAuthority queued")
        assertEqual(#spServerCalls, 0, "Zero mid-tick synchronous re-entrancy")
        assertEqual(#socketClientCommands, 0, "Zero client socket calls in SP")

        -- End of server tick: TickBus drains loopback
        inServerTick = false
        TickBusMod.TickBus.Pump()
        assertEqual(#spServerCalls, 1, "SP server handler invoked exactly once")
        assertEqual(spServerCalls[1].origin, "loopback", "SP server origin")
        assertEqual(#spClientCalls, 1, "SP client reply handler invoked exactly once")
        assertEqual(spClientCalls[1].payload.echo, 1, "SP echo value matched")
        assertEqual(spClientCalls[1].origin, "loopback", "SP client origin")
        assertEqual(#socketServerCommands, 0, "Zero server socket calls in SP")
        assertEqual(#triggerEvents, 0, "Zero fallback triggerEvent calls when client handler is registered")

        -- 2. LISTEN_HOST: host gets loopback ONLY, remote gets sendServerCommand ONLY (zero double delivery)
        mockClient, mockServer = true, true
        localPlayers = { [0] = hostP }
        onlinePlayers = { hostP, remoteP }
        Transport.ResetForTests({ clearHandlers = true })
        clearMocks()

        local hostClientDeliveries = {}
        Transport.RegisterClientHandler("TestMod", "StateSync", function(payload)
            hostClientDeliveries[#hostClientDeliveries + 1] = payload
        end)

        local sentCount = Transport.BroadcastToPlayers(nil, "TestMod", "StateSync", { rev = 42 })
        assertEqual(sentCount, 2, "Listen-Host broadcast reached host + remote")
        assertEqual(#hostClientDeliveries, 0, "Host loopback deferred until drain")
        assertEqual(#socketServerCommands, 1, "Exactly 1 socket sendServerCommand for remote player only")
        assertEqual(socketServerCommands[1].player, remoteP, "Socket targeted remote player only")

        Transport.FlushLoopback()
        assertEqual(#hostClientDeliveries, 1, "Host received loopback exactly once")
        assertEqual(hostClientDeliveries[1].rev, 42, "Host received rev=42")
        assertEqual(#socketServerCommands, 1, "Still exactly 1 socket command (zero double delivery)")

        -- 3. DEDICATED_SERVER + REMOTE_CLIENT full socket round-trip
        Transport.ResetForTests({ clearHandlers = true })
        clearMocks()

        local dedServerReceived = {}
        local remClientReceived = {}
        Transport.RegisterServerHandler("TestMod", "TradeReq", function(player, payload, meta)
            dedServerReceived[#dedServerReceived + 1] = { player = player, payload = payload, origin = meta.origin }
        end)
        Transport.RegisterClientHandler("TestMod", "TradeRes", function(payload, meta)
            remClientReceived[#remClientReceived + 1] = { payload = payload, origin = meta.origin }
        end)

        -- Remote client sends request -> socket
        mockClient, mockServer = true, false
        localPlayers = { [0] = remoteP }
        onlinePlayers = { remoteP }
        local cOk, cReason = Transport.SendToAuthority("TestMod", "TradeReq", { item = "Bandage" }, remoteP)
        assertEqual(cOk, true, "Remote client SendToAuthority ok")
        assertEqual(cReason, "socket_sent", "Remote client used socket")
        assertEqual(#socketClientCommands, 1, "1 client socket packet")

        -- Dedicated server receives OnClientCommand and replies -> socket
        mockClient, mockServer = false, true
        localPlayers = {}
        onlinePlayers = { remoteP }
        local reqPkt = socketClientCommands[1]
        Events.OnClientCommand.Fire(reqPkt.moduleId, reqPkt.command, reqPkt.player, reqPkt.payload)
        assertEqual(#dedServerReceived, 1, "Dedicated server received client packet")
        assertEqual(dedServerReceived[1].origin, "socket", "Dedicated server origin")

        local sOk, sReason = Transport.SendToClient(remoteP, "TestMod", "TradeRes", { accepted = true })
        assertEqual(sOk, true, "Dedicated server SendToClient ok")
        assertEqual(sReason, "socket_sent", "Dedicated server used socket")
        assertEqual(#socketServerCommands, 1, "1 server socket packet")

        -- Remote client receives OnServerCommand
        mockClient, mockServer = true, false
        local resPkt = socketServerCommands[1]
        Events.OnServerCommand.Fire(resPkt.moduleId, resPkt.command, resPkt.payload)
        assertEqual(#remClientReceived, 1, "Remote client received server packet")
        assertEqual(remClientReceived[1].payload.accepted, true, "Remote client payload matched")
        assertEqual(remClientReceived[1].origin, "socket", "Remote client origin")

        -- 4. Flat-payload rejection & safeBoundary fault containment
        mockClient, mockServer = false, false
        localPlayers = { [0] = hostP }
        onlinePlayers = {}
        Transport.ResetForTests({ clearHandlers = true })
        Util.ResetBoundariesForTests()
        clearMocks()

        local badOk, badErr = Transport.SendToClient(hostP, "TestMod", "Bad", { fn = function() end })
        assertEqual(badOk, false, "Function payload rejected")
        assertEqual(badErr, "payload_invalid_value_type:function", "Rejection reason")

        local siblingRan = false
        Transport.RegisterClientHandler("TestMod", "Broken", function()
            error("injected_transport_fault")
        end)
        Transport.RegisterClientHandler("TestMod", "Healthy", function(payload)
            siblingRan = (payload.ok == true)
        end)

        Transport.SendToClient(hostP, "TestMod", "Broken", { a = 1 })
        Transport.SendToClient(hostP, "TestMod", "Healthy", { ok = true })
        local flushed = Transport.FlushLoopback()
        assertEqual(flushed, 2, "Both packets drained despite first handler throwing")
        assertEqual(siblingRan, true, "Sibling packet still delivered after handler fault")
        assertEqual(Transport.GetStats().handlerErrors, 1, "Handler error counted")
        assertEqual(Util.GetBoundaryStatus("Transport.Client:TestMod:Broken").status, "DEGRADED",
            "Broken handler boundary marked DEGRADED")

        print("psychopatz_unified_transport_smoke: PASS")
    end)

    T.test("vanilla_discovery", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local SHARED_ROOT = T.layerRoot("shared")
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

        local mockClockHours = 80
        local hooks = {
            LoadChunk = {},
            OnSpawnVehicleEnd = {},
            OnSeeNewRoom = {},
        }

        Events = {}
        for k, list in pairs(hooks) do
            Events[k] = {
                Add = function(fn) list[#list + 1] = fn end,
            }
        end

        function getGameTime()
            return { getWorldAgeHours = function() return mockClockHours end }
        end

        PsychopatzCore = {}
        local Core = require "PsychopatzCore/00_PsychopatzCore_Init"
        local ScopedEvents = Core.ScopedWorldEvents
        local Observer = Core.VanillaEventObserver
        local Discovery = Core.VanillaDiscoveryAdapter
        local Location = Core.WorldEventLocation
        local WorldKnowledge = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"

        ScopedEvents.Reset()
        Observer.Reset()
        Discovery.Reset()
        WorldKnowledge.Reset()
        Location.ClearProviders()

        truthy(#hooks.LoadChunk >= 1, "LoadChunk discovery hook installed")
        truthy(#hooks.OnSpawnVehicleEnd >= 1, "OnSpawnVehicleEnd discovery hook installed")
        truthy(#hooks.OnSeeNewRoom >= 1, "OnSeeNewRoom discovery hook installed")

        -- 1. Streaming a chunk with Ambulance Crash, Murder Scene, and Ranch ONLY records pending sites (NO omniscience!)
        local chunkRecorded = Discovery.InspectChunk({
            vehicleStorySpawnData = {
                story = { getName = function() return "Ambulance Crash" end },
                spawnX = 8150,
                spawnY = 11520,
            },
            zones = {
                {
                    type = "ZoneStory",
                    pickedRzStory = { getName = function() return "Murder Scene" end },
                    pickedXForZoneStory = 8160,
                    pickedYForZoneStory = 11530,
                },
                {
                    type = "Ranch",
                    name = "cow",
                    x = 8170,
                    y = 11540,
                },
            },
        }, { nowHours = mockClockHours })
        eq(chunkRecorded, 3, "InspectChunk buffered 3 pending stories")
        eq(ScopedEvents.GetStats().activeCount, 0, "NO omniscient facts or scoped events created before discovery")
        eq(#WorldKnowledge.Ledger.Query(WorldKnowledge.LedgerState, { max = 50 }), 0,
            "WorldKnowledge remains empty until observer discovers site")

        -- 2. Observer far away promotes nothing
        local farPromote = Discovery.DiscoverNearPoint(12000, 3000, 75, { nowHours = mockClockHours })
        eq(#farPromote, 0, "far observer does not discover pending sites")

        -- 3. Observer enters area -> promotes Ambulance Crash, Murder Scene, and Ranch to canonical facts & scoped events
        local localPromote = Discovery.DiscoverNearPoint(8155, 11525, 75, { nowHours = mockClockHours })
        eq(#localPromote, 3, "nearby observer discovers all 3 local sites")

        local facts = WorldKnowledge.Ledger.Query(WorldKnowledge.LedgerState, { max = 50 })
        local byKind = {}
        for i = 1, #facts do
            byKind[facts[i].kind] = facts[i]
        end
        local amb = byKind["discovery.vehicle_story.ambulance_crash"]
        truthy(amb ~= nil, "mandatory ambulance crash discovery published")
        eq(amb.payload.vanillaSourceID, "RVSAmbulanceCrash", "exact RVSAmbulanceCrash identity preserved")

        local murder = byKind["discovery.zone_story.murder_scene"]
        truthy(murder ~= nil, "zone murder scene discovery published")
        eq(murder.payload.vanillaSourceID, "RZSMurderScene", "exact RZSMurderScene identity preserved")

        local ranch = byKind["discovery.ranch_livestock"]
        truthy(ranch ~= nil, "ranch discovery published")
        eq(ranch.payload.animalType, "cow", "ranch animalType preserved")

        -- 4. Duplicate ambulance story at same area is fingerprint-deduped
        local dupAmb = assert(Discovery.DiscoverVehicleStory("RVSAmbulanceCrash", 8155, 11525, { nowHours = mockClockHours + 1 }))
        eq(dupAmb.status, "deduped", "repeat ambulance discovery in same area deduped")
        eq(dupAmb.reason, "discovery_fingerprint_exists", "discovery dedupe reason")

        -- 5. OnSpawnVehicleEnd captures spawned VanAmbulance even if vehicleStorySpawnData was already cleared
        local ambFallback = Discovery.OnSpawnVehicleEnd({
            getScriptName = function() return "Base.VanAmbulance" end,
            getX = function() return 10520 end,
            getY = function() return 10620 end,
        }, { observerPresent = true, nowHours = mockClockHours })
        eq(ambFallback.observation.semanticType, "discovery.vehicle_story.ambulance_crash",
            "OnSpawnVehicleEnd identifies Base.VanAmbulance crash cleanly")

        -- 6. Bandit road, police blockade, crash horde, survivalist camp stories
        local banditRoad = assert(Discovery.DiscoverVehicleStory("Bandits on Road", 6120, 5220, { nowHours = mockClockHours }))
        eq(banditRoad.observation.semanticType, "discovery.vehicle_story.bandit_road", "bandit road mapped")
        local blockade = assert(Discovery.DiscoverVehicleStory("Police Blockade Shooting", 6420, 5220, { nowHours = mockClockHours }))
        eq(blockade.observation.semanticType, "discovery.vehicle_story.police_blockade", "police blockade mapped")
        local crashHorde = assert(Discovery.DiscoverVehicleStory("Crash Horde", 6720, 5220, { nowHours = mockClockHours }))
        eq(crashHorde.observation.semanticType, "discovery.vehicle_story.crash_horde", "crash horde mapped")
        local survCamp = assert(Discovery.DiscoverZoneStory("Survivalist Campsite", 7020, 5220, { nowHours = mockClockHours }))
        eq(survCamp.observation.semanticType, "discovery.zone_story.survivalist_camp", "survivalist camp mapped")

        -- 7. Observable building & dead-survivor scenes (no fabricated RB*/RDS* internal class!)
        local gunSiege = assert(Discovery.InspectRoomObservation({
            roomName = "gunstore",
            barricadeCount = 3,
            weaponBagCount = 2,
            deadBodyCount = 2,
            x = 7520,
            y = 5520,
        }, { nowHours = mockClockHours }))
        eq(gunSiege.observation.semanticType, "discovery.building_scene.gunstore_siege", "observable gunstore siege")
        eq(gunSiege.fact.payload.vanillaSourceID, "observable_room_scene", "never fabricates unexposed RB* class ID")

        local safehouse = assert(Discovery.InspectRoomObservation({
            roomName = "livingroom",
            barricadeCount = 4,
            survivorBagCount = 1,
            x = 7820,
            y = 5520,
        }, { nowHours = mockClockHours }))
        eq(safehouse.observation.semanticType, "discovery.building_scene.safehouse", "observable safehouse")

        local banditRaid = assert(Discovery.InspectRoomObservation({
            roomName = "hall",
            banditCount = 2,
            deadBodyCount = 2,
            x = 8420,
            y = 5520,
        }, { nowHours = mockClockHours }))
        eq(banditRaid.observation.semanticType, "discovery.dead_survivor.bandit_raid", "observable bandit raid")

        local suicide = assert(Discovery.InspectRoomObservation({
            roomName = "bedroom",
            hasSuicideClues = true,
            deadBodyCount = 2,
            x = 8720,
            y = 5520,
        }, { nowHours = mockClockHours }))
        eq(suicide.observation.semanticType, "discovery.dead_survivor.suicide_pact", "observable suicide scene")

        local rats = assert(Discovery.InspectRoomObservation({
            roomName = "kitchen",
            ratCount = 5,
            x = 9020,
            y = 5520,
        }, { nowHours = mockClockHours }))
        eq(rats.observation.semanticType, "discovery.dead_survivor.rat_infestation", "observable rat infestation")

        print("psychopatz_vanilla_discovery_smoke: OK")
    end)

    T.test("vanilla_utilities", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.installMemoryStorage()

        local SHARED_ROOT = T.layerRoot("shared")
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

        local mockPowerOn = true
        local mockWorldDays = 5
        local mockWaterShutDay = 14
        local mockModData = {}
        local hookCallbacks = { OnElectricityChanged = {}, OnGameStart = {}, EveryHours = {} }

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
            OnElectricityChanged = {
                Add = function(fn) hookCallbacks.OnElectricityChanged[#hookCallbacks.OnElectricityChanged + 1] = fn end,
            },
            OnGameStart = {
                Add = function(fn) hookCallbacks.OnGameStart[#hookCallbacks.OnGameStart + 1] = fn end,
            },
            EveryHours = {
                Add = function(fn) hookCallbacks.EveryHours[#hookCallbacks.EveryHours + 1] = fn end,
            },
        }

        function getWorld()
            return {
                isHydroPowerOn = function() return mockPowerOn end,
            }
        end

        function getSandboxOptions()
            return {
                doesPowerGridExist = function() return mockPowerOn end,
                getWaterShutModifier = function() return mockWaterShutDay end,
            }
        end

        function getGameTime()
            return {
                getWorldAgeDaysSinceBegin = function() return mockWorldDays end,
                getWorldAgeHours = function() return mockWorldDays * 24 end,
            }
        end

        PsychopatzCore = {}
        local Core = require "PsychopatzCore/00_PsychopatzCore_Init"
        local ScopedEvents = Core.ScopedWorldEvents
        local Observer = Core.VanillaEventObserver
        local Adapter = Core.WorldEventAdapter
        local WorldKnowledge = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"

        truthy(Adapter ~= nil, "Core.WorldEventAdapter loaded")
        truthy(#hookCallbacks.OnElectricityChanged >= 1, "OnElectricityChanged hook installed")
        truthy(#hookCallbacks.EveryHours >= 1, "EveryHours hook installed")

        ScopedEvents.Reset()
        Observer.Reset()
        WorldKnowledge.Reset()

        -- 1. Missing authority fails closed
        local failRes, failDiag = Adapter.ObserveUtilities(10, {
            world = false,
            sandbox = false,
            gameTime = false,
            force = true,
        })
        eq(#failRes, 0, "unavailable authority produces 0 events")
        eq(failDiag.electricity, "electricity_authority_unknown", "power fails closed")
        eq(failDiag.water, "water_authority_unknown", "water fails closed")

        -- 2. Power and water initially ON -> 0 cutoff events
        mockPowerOn = true
        mockWorldDays = 5
        local initRes = Adapter.ObserveUtilities(5 * 24)
        eq(#initRes, 0, "utilities ON emit 0 cutoff events")
        eq(Observer.GetUtilityState("electricity").on, true, "electricity watermark recorded ON")
        eq(Observer.GetUtilityState("water").on, true, "water watermark recorded ON")

        -- 3. Power cutoff via OnElectricityChanged -> exactly one global event + fact
        mockPowerOn = false
        mockWorldDays = 10
        hookCallbacks.OnElectricityChanged[1]()
        local elecEv = ScopedEvents.Get("core:utility:electricity_cutoff")
        truthy(elecEv ~= nil, "electricity cutoff registered in ScopedWorldEvents")
        eq(elecEv.scope, "global", "electricity cutoff is global")
        local elecFact = WorldKnowledge.Ledger.Get(WorldKnowledge.LedgerState, "fact:core:utility.electricity_cutoff:global")
        truthy(elecFact ~= nil, "electricity cutoff fact published to WorldKnowledge")

        -- Repeat calls do NOT duplicate
        local repeatRes = Adapter.ObserveUtilities(10 * 24 + 1)
        eq(#repeatRes, 0, "repeated utility check does NOT duplicate electricity cutoff")

        -- 4. Water shutoff via day >= waterShutDay -> exactly one global event + fact
        mockWorldDays = 14
        hookCallbacks.EveryHours[1]()
        local waterEv = ScopedEvents.Get("core:utility:water_cutoff")
        truthy(waterEv ~= nil, "water cutoff registered in ScopedWorldEvents")
        eq(waterEv.scope, "global", "water cutoff is global")
        local waterFact = WorldKnowledge.Ledger.Get(WorldKnowledge.LedgerState, "fact:core:utility.water_cutoff:global")
        truthy(waterFact ~= nil, "water cutoff fact published to WorldKnowledge")

        -- 5. Save/reload preserves utility watermarks -> zero duplicates after reload
        assert(ScopedEvents.SaveToModData({ nowHours = 14 * 24 }))
        ScopedEvents.Reset()
        Observer.Reset()
        assert(ScopedEvents.LoadFromModData({ nowHours = 15 * 24 }))
        local postReloadRes = Adapter.ObserveUtilities(15 * 24)
        eq(#postReloadRes, 0, "post-reload utility check does not duplicate cutoffs")
        truthy(ScopedEvents.Get("core:utility:electricity_cutoff") ~= nil, "electricity cutoff survives reload")
        truthy(ScopedEvents.Get("core:utility:water_cutoff") ~= nil, "water cutoff survives reload")

        -- 6. Power restoration closes active electricity cutoff event cleanly
        mockPowerOn = true
        mockWorldDays = 16
        local restoreRes = Adapter.ObserveUtilities(16 * 24)
        eq(#restoreRes, 1, "restoration emitted 1 close transition")
        falsy(ScopedEvents.Get("core:utility:electricity_cutoff"), "restored electricity removes cutoff from active registry")
        eq(Observer.GetUtilityState("electricity").cutoffEmitted, false, "cutoffEmitted cleared on restore")

        print("psychopatz_vanilla_utilities_smoke: OK")
    end)

    T.test("zombie_kill_detector_client", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local handlers = {}
        local sent = {}
        local clientHits = 0
        local clientKills = 0

        Events = {
            OnWeaponHitCharacter = {
                Add = function(handler) handlers.hit = handler end,
            },
            OnZombieDead = {
                Add = function(handler) handlers.dead = handler end,
            },
            OnClientCommand = {
                Add = function(handler) handlers.command = handler end,
            },
        }

        isClient = function() return true end
        isServer = function() return false end
        instanceof = function(value, className)
            return (className == "IsoPlayer" and value.kind == "player")
                or (className == "IsoZombie" and value.kind == "zombie")
        end

        local player = {
            kind = "player",
            getOnlineID = function() return 7 end,
            getPlayerNum = function() return 0 end,
            isLocalPlayer = function() return true end,
            getUsername = function() return "client" end,
            getZombieKills = function() return 12 end,
        }
        local zombie = {
            kind = "zombie",
            getOnlineID = function() return 42 end,
            getPersistentOutfitID = function() return 99 end,
            getAttackedBy = function() return player end,
            isDead = function() return true end,
            isOnKillDone = function() return true end,
        }

        getPlayer = function() return player end
        getSpecificPlayer = function() return player end
        sendClientCommand = function(receivedPlayer, module, command, args)
            sent[#sent + 1] = {
                player = receivedPlayer,
                module = module,
                command = command,
                args = args,
            }
        end

        PsychopatzCore = {
            COMMAND_MODULE = "PsychopatzCore",
        }

        local Detector = dofile(
            ROOT .. "PsychopatzCore/ZombieKillDetector/"
                .. "PsychopatzZombieKillDetector.lua"
        )
        assert(Detector.IsAuditEnabled() == false,
            "kill detector hot-path audit is disabled by default")
        Detector.RegisterConsumer("CoreClientSmoke", {
            onClientHit = function() clientHits = clientHits + 1 end,
            onClientKill = function() clientKills = clientKills + 1 end,
        })

        assert(handlers.hit and handlers.dead, "core client hooks registered")
        handlers.hit(player, zombie, {}, 1)
        handlers.dead(zombie)
        assert(clientHits == 1, "client hit callback emitted")
        assert(clientKills == 1, "client kill callback emitted")
        assert(#sent == 1, "client kill report sent")
        assert(sent[1].module == "PsychopatzCore", "core report module")
        assert(sent[1].command == "ZombieKillReport", "core report command")
        assert(sent[1].args.zombieOnlineID == 42, "core report zombie identity")
        assert(sent[1].args.nativeZombieKills == 12, "core report native counter")
        assert(Detector.GetNativeZombieKills(player) == 12,
            "core exposes the native zombie counter")

        local fallbackZombie = {
            kind = "zombie",
            getOnlineID = function() return 43 end,
            getPersistentOutfitID = function() return 100 end,
            getAttackedBy = function() return nil end,
            isDead = function() return true end,
        }
        handlers.hit(player, fallbackZombie, {}, 1)
        handlers.dead(fallbackZombie)
        assert(#sent == 2, "client weapon-hit fallback report sent")
        assert(sent[2].args.zombieOnlineID == 43,
            "fallback report uses the cached hit zombie")
        assert(sent[2].args.killerSource == "weapon_hit_cache",
            "fallback report identifies its source")

        print("psychopatz_zombie_kill_detector_client_smoke: ok")
    end)

    T.test("zombie_kill_detector_server", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local ROOT = T.layerRoot("shared")
        package.path = ROOT .. "?.lua;" .. package.path

        local handlers = {}
        local serverHits = 0
        local serverKills = 0
        local zombies = {}

        Events = {
            OnWeaponHitCharacter = {
                Add = function(handler) handlers.hit = handler end,
            },
            OnZombieDead = {
                Add = function(handler) handlers.dead = handler end,
            },
            OnClientCommand = {
                Add = function(handler) handlers.command = handler end,
            },
        }

        isClient = function() return false end
        isServer = function() return true end
        instanceof = function(value, className)
            return (className == "IsoPlayer" and value.kind == "player")
                or (className == "IsoZombie" and value.kind == "zombie")
        end

        local player = {
            kind = "player",
            getOnlineID = function() return 7 end,
            getUsername = function() return "server" end,
            getZombieKills = function() return 12 end,
        }
        local nativeZombie = {
            kind = "zombie",
            getOnlineID = function() return 42 end,
            getPersistentOutfitID = function() return 99 end,
            getAttackedBy = function() return player end,
            isDead = function() return true end,
            getHealth = function() return 0 end,
        }
        local reportedZombie = {
            kind = "zombie",
            getOnlineID = function() return 43 end,
            getPersistentOutfitID = function() return 100 end,
            getAttackedBy = function() return nil end,
            isDead = function() return true end,
            getHealth = function() return 0 end,
        }
        local singlePlayerZombie = {
            kind = "zombie",
            getOnlineID = function() return -1 end,
            getPersistentOutfitID = function() return 101 end,
            getAttackedBy = function() return nil end,
            isDead = function() return true end,
            getHealth = function() return 0 end,
        }
        zombies = { nativeZombie, reportedZombie }

        local zombieList = {
            size = function() return #zombies end,
            get = function(_, index) return zombies[index + 1] end,
        }
        getCell = function()
            return { getZombieList = function() return zombieList end }
        end

        PsychopatzCore = {
            COMMAND_MODULE = "PsychopatzCore",
        }

        local Detector = dofile(
            ROOT .. "PsychopatzCore/ZombieKillDetector/"
                .. "PsychopatzZombieKillDetector.lua"
        )
        assert(Detector.IsAuditEnabled() == false,
            "kill detector hot-path audit is disabled by default")
        Detector.RegisterConsumer("CoreServerSmoke", {
            onServerHit = function() serverHits = serverHits + 1 end,
            onServerKill = function(_, _, context)
                serverKills = serverKills + 1
                assert(context and context.source, "server kill context source")
                return true, "accepted"
            end,
        })

        assert(handlers.hit and handlers.dead and handlers.command,
            "core server hooks registered")
        handlers.hit(player, nativeZombie, {}, 1)
        handlers.dead(nativeZombie)
        assert(serverHits == 1, "server hit callback emitted")
        assert(serverKills == 1, "server native kill callback emitted")

        -- Single-player can clear getAttackedBy before OnZombieDead. The authority
        -- hit cache must preserve the player identity for the death callback.
        isClient = function() return false end
        isServer = function() return false end
        handlers.hit(player, singlePlayerZombie, {}, 1)
        handlers.dead(singlePlayerZombie)
        assert(serverHits == 2, "single-player hit callback emitted")
        assert(serverKills == 2,
            "single-player kill uses the authoritative hit fallback")

        isServer = function() return true end

        local report = {
            zombieOnlineID = 43,
            bodyInstanceID = 100,
            killerOnlineID = 7,
            nativeZombieKills = 13,
        }
        local accepted, reason = handlers.command(
            "PsychopatzCore",
            "ZombieKillReport",
            player,
            report
        )
        assert(accepted == true and reason == "accepted",
            "server accepts the validated core report")
        assert(serverKills == 3, "server report callback emitted")

        local mismatched, mismatchReason = handlers.command(
            "PsychopatzCore",
            "ZombieKillReport",
            player,
            {
                zombieOnlineID = 43,
                bodyInstanceID = 100,
                killerOnlineID = 999,
            }
        )
        assert(mismatched == false and mismatchReason == "killer_mismatch",
            "server preserves sender identity validation")

        local duplicate, duplicateReason = handlers.command(
            "PsychopatzCore",
            "ZombieKillReport",
            player,
            report
        )
        assert(duplicate == false and duplicateReason == "duplicate_server_death",
            "server suppresses duplicate reports")
        assert(serverKills == 3, "duplicate report did not emit another kill")

        local invalid, invalidReason = handlers.command(
            "WrongModule",
            "ZombieKillReport",
            player,
            report
        )
        assert(invalid == false and invalidReason == nil,
            "unrelated commands are ignored")

        print("psychopatz_zombie_kill_detector_server_smoke: ok")
    end)

    T.test("sp_mp_rc4_coop_host_menu_reset_and_3arg_transport", function()
        T.addPackagePaths()
        local Fakes = require("tools.test_kernel.lua.pz_boundary_fakes")
        local env = Fakes.Install({ isServer = false, isClient = false, isCoopHost = false })

        local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
        local WorldReadiness = require "PsychopatzCore/Runtime/PC_WorldReadiness"
        local Transport = require "PsychopatzCore/Runtime/PC_Transport"

        -- 1. Coop host client mode detection
        env.setServerClient(false, true, true)
        T.truthy(RuntimeRole.IsCoopHost(), "IsCoopHost returns true on coop host client")
        T.equal(RuntimeRole.GetMode(), "COOP_HOST_CLIENT", "GetMode reports COOP_HOST_CLIENT")
        T.falsy(RuntimeRole.AllowsServerCode(), "coop host client JVM is still pure client")

        env.setServerClient(false, true, false)
        T.falsy(RuntimeRole.IsCoopHost(), "regular remote client is not coop host")
        T.equal(RuntimeRole.GetMode(), "REMOTE_CLIENT", "GetMode reports REMOTE_CLIENT")

        -- 2. 3-arg sendClientCommand fallback when player == nil on pure client
        local ok3, reason3 = Transport.SendToAuthority("PsychopatzCore", "WorldAnchorRequest", { probe = 1 }, nil)
        T.truthy(ok3, "3-arg SendToAuthority succeeds without local player object")
        T.equal(reason3, "socket_sent", "3-arg SendToAuthority routes via socket")
        T.equal(#env.clientCommands, 1, "one client command recorded")
        T.equal(env.clientCommands[1].player, nil, "3-arg sendClientCommand passes nil player")
        T.equal(env.clientCommands[1].module, "PsychopatzCore")
        T.equal(env.clientCommands[1].command, "WorldAnchorRequest")

        -- 3. WorldReadiness resets cleanly on OnMainMenuEnter (SP quit-to-menu without OnResetLua)
        env.setServerClient(false, false, false)
        WorldReadiness.Reset({ resetHooks = true })
        WorldReadiness.InstallHooks()
        WorldReadiness.AnchorWorld({ x = 100, y = 200, z = 0 }, nil, { trigger = "save_a" })
        T.equal(WorldReadiness.GetStage(), "SIMULATION_ACTIVE", "save A reached SIMULATION_ACTIVE")
        T.truthy(WorldReadiness.GetAnchor() ~= nil, "save A anchor set")

        triggerEvent("OnMainMenuEnter")
        T.equal(WorldReadiness.GetStage(), "BOOTING", "OnMainMenuEnter resets WorldReadiness to BOOTING")
        T.equal(WorldReadiness.GetAnchor(), nil, "OnMainMenuEnter clears previous save anchor")
    end)

    T.test("pc_registry_plug_and_play", function()
        T.addPackagePaths({ { "PsychopatzCore", "shared" } })
        local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"
        local PC_Util = require "PsychopatzCore/Collections/PC_Util"
        PC_Util.ResetBoundariesForTests()

        local reg = PC_Registry.New("Test.PlugAndPlay", {
            orderBy = "priority_desc",
            onDuplicate = "reject",
            validate = function(entry)
                if type(entry.domain) ~= "string" or entry.domain == "" then
                    return false, "domain_required"
                end
                return true
            end,
            indexes = {
                domain = "domain",
                tags = "tags",
                intent = "emit.intent",
            },
        })

        -- 1. Order-independent Extend() BEFORE base Register() queues and applies cleanly
        local extOk, extState = reg:Extend("weapon_pricer", {
            bonus = 15,
            meta = { addon = true },
        }, { owner = "EarlyAddon", priority = 5 })
        T.equal(extOk, true, "early Extend succeeds")
        T.equal(extState, "queued", "early Extend queues until base entry registers")

        -- 2. Batch Define() with validation + automatic pending-extension flush
        local defOk, count, errs = reg:Define({
            owner = "BaseMod",
            entries = {
                weapon_pricer = {
                    domain = "pricing",
                    priority = 10,
                    tags = { "combat", "gear" },
                    emit = { intent = "PRICE" },
                    meta = { base = true },
                    run = function(x) return x * 2 end,
                },
                food_pricer = {
                    domain = "pricing",
                    priority = 20,
                    tags = { "survival" },
                    emit = { intent = "PRICE" },
                    run = function() error("boom_from_addon") end,
                },
            },
        })
        T.equal(defOk, true, "valid batch Define succeeds")
        T.equal(count, 2, "two valid entries registered")
        T.equal(errs, 0, "zero errors")

        local wp = reg:Get("weapon_pricer")
        T.truthy(wp ~= nil, "weapon_pricer retrievable")
        T.equal(wp.bonus, 15, "queued early Extend applied automatically on Register")
        T.equal(wp.meta.base, true, "deep merge preserves base nested keys")
        T.equal(wp.meta.addon, true, "deep merge adds addon nested keys")

        -- 3. Lazy compile once + O(1) secondary indexes + deterministic priority_desc order
        local list = reg:List()
        T.equal(#list, 2, "List returns both entries")
        T.equal(list[1]._id, "food_pricer", "priority_desc puts priority 20 before 10")
        T.equal(list[2]._id, "weapon_pricer", "priority 10 is second")
        T.equal(#reg:ByIndex("domain", "pricing"), 2, "scalar index works")
        T.equal(#reg:ByIndex("tags", "combat"), 1, "array index works")
        T.equal(#reg:ByIndex("intent", "PRICE"), 2, "dotted-path index works")
        T.equal(#reg:ByIndex("domain", "missing"), 0, "missing index returns shared empty table")

        -- 4. Duplicate rejection & invalid schema containment (never throws)
        local dupOk, dupReason = reg:Register("weapon_pricer", { domain = "pricing" }, { owner = "ConflictMod" })
        T.equal(dupOk, false, "duplicate id rejected under reject policy")
        T.equal(dupReason, "duplicate_id")
        local badOk, badReason = reg:Register("broken_entry", { priority = 1 }, { owner = "BadMod" })
        T.equal(badOk, false, "invalid entry rejected without throwing")
        T.equal(badReason, "domain_required")

        -- 5. Save-removal safe fallback
        local fb, usedFallback = reg:GetOrFallback("uninstalled_mod_id", "weapon_pricer")
        T.equal(usedFallback, true, "missing id triggers fallback flag")
        T.equal(fb._id, "weapon_pricer", "fallback returns baseline entry")

        -- 6. Fault-isolated callback execution via safeBoundary
        local okGood, valGood = reg:CallSafe("weapon_pricer", "run", 7)
        T.equal(okGood, true, "healthy callback succeeds")
        T.equal(valGood, 14, "healthy callback returns expected value")
        local okBoom, errBoom = reg:CallSafe("food_pricer", "run")
        T.equal(okBoom, false, "throwing addon callback is safely contained")
        T.truthy(string.find(tostring(errBoom), "boom_from_addon", 1, true), "error detail preserved")

        -- 7. Audit & global catalog discovery
        local audit = reg:Audit()
        T.equal(audit.count, 2, "audit reports active count")
        T.equal(#audit.rejected, 2, "audit records both rejected entries")
        T.equal(PC_Registry.Get("Test.PlugAndPlay"), reg, "global catalog discovers registry")

        reg:ResetForTests()
        T.equal(reg:Count(), 0, "ResetForTests clears entries cleanly")
    end)
end)

return T.finish("debug_profiler_kernel.kernel_runtime_transport_extended")
