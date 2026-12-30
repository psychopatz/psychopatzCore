local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

local function loadEventModules()
    T.addPackagePaths({ "PsychopatzCore" })
    local ScopedEvents = require "PsychopatzCore/WorldEvents/PsychopatzScopedWorldEvents"
    local Archetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"
    local Evaluator = require "PsychopatzCore/WorldEvents/PsychopatzEventConditionEvaluator"
    local Scheduler = require "PsychopatzCore/WorldEvents/PsychopatzEventBudgetScheduler"
    local Bridge = require "PsychopatzCore/WorldEvents/PsychopatzEventConsequenceBridge"
    local Lifecycle = require "PsychopatzCore/WorldEvents/PsychopatzEventLifecycleEngine"
    local TriggerIndex = require "PsychopatzCore/WorldEvents/PsychopatzEventTriggerIndex"
    local Sync = require "PsychopatzCore/WorldEvents/PsychopatzWorldEventsSync"
    local SpatialEvents = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldEvents"
    Archetypes.EnsureBuiltins()
    return {
        ScopedEvents = ScopedEvents,
        Archetypes = Archetypes,
        Evaluator = Evaluator,
        Scheduler = Scheduler,
        Bridge = Bridge,
        Lifecycle = Lifecycle,
        TriggerIndex = TriggerIndex,
        Sync = Sync,
        SpatialEvents = SpatialEvents,
    }
end

local function makeSettlement(id, opts)
    opts = opts or {}
    return {
        id = id,
        name = opts.name or id,
        owner = opts.ownerType == "PLAYER" and "player" or "npc",
        isPlayerBase = opts.ownerType == "PLAYER",
        population = opts.population or 8,
        home = { x = opts.x or 10500, y = opts.y or 9800, z = 0, radius = 14 },
        resources = opts.resources or { food = 18, water = 18, medical = 12, ammo = 16, materials = 20, weapons = 8 },
    }
end

T.suite("world_survivors.world_event_primitives", function()
    T.test("10 starter archetypes self-register, validate cleanly, and support non-destructive :Extend()", function()
        local M = loadEventModules()
        local okAll = M.Archetypes.ValidateAll()
        T.truthy(okAll, "all starter archetypes validate")
        local ids = M.Archetypes.ListIDs()
        T.truthy(#ids >= 10, "at least 10 starter archetypes registered")
        T.truthy(M.Archetypes.Get("food_crisis") ~= nil, "food_crisis exists")
        T.truthy(M.Archetypes.Get("bandit_targeting") ~= nil, "bandit_targeting exists")
        T.truthy(M.Archetypes.Get("relief_recovery") ~= nil, "relief_recovery exists")

        local okExt1 = M.Archetypes.Extend("food_crisis", {
            extensions = { ["ph.director"] = { demeanor = "desperate", raidWeightBonus = 0.2 } },
        })
        local okExt2 = M.Archetypes.Extend("food_crisis", {
            extensions = { ["dt.market"] = { wanted = { "Food" }, wantedBonus = 1.35 } },
        })
        T.truthy(okExt1 and okExt2, "both extensions succeeded")
        local merged = M.Archetypes.Get("food_crisis")
        T.equal(merged.extensions["ph.director"].demeanor, "desperate", "ph.director preserved")
        T.equal(merged.extensions["dt.market"].wantedBonus, 1.35, "dt.market preserved")

        local badOk, badErr = M.Archetypes.Register("bad_test_event", {
            allowedScopes = { "settlement" },
            effects = { completelyFakeEffectKey = 0.5 },
        })
        T.falsy(badOk, "unknown EFFECT_SPECS key rejected")
        T.truthy(string.find(tostring(badErr), "unknown_effect", 1, true) ~= nil, "unknown_effect reported")
    end)

    T.test("condition evaluator handles compound predicates and custom predicates", function()
        local M = loadEventModules()
        local ctx = {
            scope = "settlement",
            worldAgeHours = 96,
            season = "Winter",
            wealthBand = "prosperous",
            pressureTags = { starving = true, unfortified = true },
            entity = makeSettlement("s_cond", { resources = { food = 6, water = 40, medical = 12, ammo = 12, materials = 12, weapons = 6 } }),
        }
        T.truthy(M.Evaluator.Evaluate({
            type = "all",
            rules = {
                { type = "pressure_tag", tag = "starving" },
                { type = "season", eq = "Winter" },
                { type = "wealth_band", inList = { "prosperous", "booming" } },
                { type = "world_age", minHours = 48 },
                { type = "resource_ratio", resource = "food", op = "<=", value = 0.25 },
                { type = "not", rule = { type = "is_player_base" } },
            },
        }, ctx), "compound all predicate evaluates true")
        T.falsy(M.Evaluator.Evaluate({ type = "season", eq = "Summer" }, ctx), "mismatched season evaluates false")
    end)

    T.test("budget scheduler enforces frequency profiles, mutual exclusion, cooldowns, and player-base immunity", function()
        local M = loadEventModules()
        M.Bridge.ResetAllCaches()
        local reg = M.ScopedEvents.NewRegistry()
        local npc = makeSettlement("s_budget_npc")
        local pBase = makeSettlement("s_budget_player", { ownerType = "PLAYER" })

        local okOff, rOff = M.Scheduler.CanStart("food_crisis", { scope = "settlement", scopeID = npc.id, entity = npc }, 10, {
            registry = reg, frequencyLevel = 1,
        })
        T.falsy(okOff, "off profile blocks start")
        T.equal(rOff, "events_disabled", "reason is events_disabled")

        local okPlayer, rPlayer = M.Scheduler.CanStart("food_crisis", { scope = "settlement", scopeID = pBase.id, entity = pBase }, 10, {
            registry = reg, frequencyLevel = 3,
        })
        T.falsy(okPlayer, "negative event blocked on player base")
        T.equal(rPlayer, "player_base_exempt", "reason is player_base_exempt")

        local okPlayerGood = M.Scheduler.CanStart("trade_boom", { scope = "settlement", scopeID = pBase.id, entity = pBase }, 10, {
            registry = reg, frequencyLevel = 3,
        })
        T.truthy(okPlayerGood, "positive allowPlayerBase event permitted on player base")

        local ev = M.Lifecycle.Start("food_crisis", { scope = "settlement", scopeID = npc.id, entity = npc }, {
            nowHours = 10, registry = reg, frequencyLevel = 3,
        })
        T.truthy(ev ~= nil, "food_crisis started")

        local okMut, rMut = M.Scheduler.CanStart("agricultural_surplus", { scope = "settlement", scopeID = npc.id, entity = npc }, 12, {
            registry = reg, frequencyLevel = 3,
        })
        T.falsy(okMut, "mutually exclusive event blocked")
        T.equal(rMut, "mutually_exclusive_or_active", "reason is mutually_exclusive_or_active")

        M.Lifecycle.Resolve(ev.eventID, "expired", { nowHours = 82, registry = reg, entity = npc })
        local okCd, rCd = M.Scheduler.CanStart("food_crisis", { scope = "settlement", scopeID = npc.id, entity = npc }, 90, {
            registry = reg, frequencyLevel = 3,
        })
        T.falsy(okCd, "cooldown blocks restart")
        T.equal(rCd, "on_cooldown", "reason is on_cooldown")

        local okAfterCd = M.Scheduler.CanStart("food_crisis", { scope = "settlement", scopeID = npc.id, entity = npc }, 200, {
            registry = reg, frequencyLevel = 3,
        })
        T.truthy(okAfterCd, "eligible once cooldown elapses")
    end)

    T.test("multi-stage escalation, RecordDelivery resolution, follow-up relief, and rootEventID loop guard", function()
        local M = loadEventModules()
        M.Bridge.ResetAllCaches()
        local reg = M.ScopedEvents.NewRegistry()
        local comm = makeSettlement("s_stage_camp", { resources = { food = 14, water = 30, medical = 12, ammo = 12, materials = 12, weapons = 6 } })

        local ev = M.Lifecycle.Start("food_crisis", { scope = "settlement", scopeID = comm.id, entity = comm }, {
            nowHours = 100, registry = reg, frequencyLevel = 3,
        })
        T.truthy(ev ~= nil, "food_crisis started")
        T.equal(ev.metadata.stage, 1, "starts at stage 1")
        T.equal(ev.metadata.stageLabel, "Rationing", "stage 1 label is Rationing")

        local foodBefore = comm.resources.food
        local actions = M.Lifecycle.TickLifecycle(137, { registry = reg })
        T.equal(actions, 1, "TickLifecycle advanced 1 stage")
        local ev2 = reg:Get(ev.eventID)
        T.equal(ev2.metadata.stage, 2, "advanced to stage 2")
        T.equal(ev2.metadata.stageLabel, "Famine", "stage 2 label is Famine")
        T.truthy(ev2.effects.foodAvailabilityPressure > 0.8, "stage 2 intensifies effects")

        local hit1 = M.TriggerIndex.RecordDelivery(comm.id, "food", 10, { kind = "player" }, { nowHours = 140, registry = reg, entity = comm })
        T.equal(hit1, 1, "first delivery recorded")
        local mid = reg:Get(ev.eventID)
        T.truthy(mid ~= nil, "event still active mid-delivery")
        T.equal(mid.metadata.progress["deliver:food"], 10, "progress is 10")

        local hit2 = M.TriggerIndex.RecordDelivery(comm.id, "food", 15, { kind = "player" }, { nowHours = 141, registry = reg, entity = comm })
        T.equal(hit2, 1, "second delivery recorded")
        T.truthy(reg:Get(ev.eventID) == nil, "food_crisis resolved upon reaching delivery goal")
        T.truthy(comm.resources.food >= foodBefore, "onResolve replenished food reserves")

        local activeAfter = reg:QueryActive({ settlementID = comm.id, includeGlobal = false }, 141)
        T.equal(#activeAfter, 1, "relief_recovery follow-up active")
        T.equal(activeAfter[1].eventType, "relief_recovery", "follow-up is relief_recovery")

        local echo, echoErr = M.Lifecycle.Start("food_crisis", { scope = "settlement", scopeID = comm.id, entity = comm }, {
            nowHours = 142, registry = reg, frequencyLevel = 3,
            rootEventID = ev.metadata.rootEventID, ignoreCooldown = true, force = true,
        })
        T.truthy(echo == nil, "echo blocked")
        T.equal(echoErr, "loop_guard_blocked", "loop guard blocks echo under same rootEventID")
    end)

    T.test("spatial mirroring publishes SurvivorWorld.Events only for spatial archetypes and cancels on resolution", function()
        local M = loadEventModules()
        M.Bridge.ResetAllCaches()
        local reg = M.ScopedEvents.NewRegistry()
        local comm = makeSettlement("s_spatial_town", { x = 11200, y = 8900 })

        local macroEv = M.Lifecycle.Start("food_crisis", { scope = "settlement", scopeID = comm.id, entity = comm }, {
            nowHours = 10, registry = reg, frequencyLevel = 3,
        })
        T.truthy(macroEv.metadata.spatialEventID == nil, "macro event creates zero spatial map clutter")

        local spEv = M.Lifecycle.Start("bandit_targeting", { scope = "settlement", scopeID = comm.id, entity = comm }, {
            nowHours = 12, registry = reg, frequencyLevel = 3,
        })
        T.truthy(spEv ~= nil, "bandit_targeting started")
        local spID = spEv.metadata.spatialEventID
        T.truthy(spID ~= nil, "spatial archetype mirrors into SurvivorWorld.Events")
        T.truthy(M.SpatialEvents._events[spID] ~= nil, "spatial record active in ledger")

        M.Lifecycle.RecordProgress(spEv.eventID, "clear_scene", 1, { kind = "player" }, {
            nowHours = 15, registry = reg, entity = comm,
        })
        T.truthy(reg:Get(spEv.eventID) == nil, "bandit_targeting resolved via clear_scene")
        T.truthy(M.SpatialEvents._events[spID] == nil, "spatial record automatically cancelled on resolution")
    end)

    T.test("reactive TriggerIndex routes pressure, outcome, and market_stress signals with O(1) lookup", function()
        local M = loadEventModules()
        M.Bridge.ResetAllCaches()
        local reg = M.ScopedEvents.NewRegistry()
        local comm = makeSettlement("s_reactive")

        local started = M.TriggerIndex.EvaluateSignal("outcome", "raid_decisive", {
            scope = "settlement", scopeID = comm.id, entity = comm, nowHours = 50,
        }, { nowHours = 50, registry = reg, frequencyLevel = 3 })
        T.equal(#started, 1, "raid_decisive started 1 event")
        T.equal(started[1].eventType, "post_raid_strain", "started post_raid_strain")

        local waterStart = M.TriggerIndex.EvaluateSignal("pressure", "dehydrated", {
            scope = "settlement", scopeID = comm.id, entity = comm, nowHours = 55,
            pressureTags = { dehydrated = true },
        }, { nowHours = 55, registry = reg, frequencyLevel = 3 })
        T.equal(#waterStart, 1, "dehydrated started 1 event")
        T.equal(waterStart[1].eventType, "water_crisis", "started water_crisis")

        local cleared = M.TriggerIndex.CheckPressureCleared(comm.id, {}, { nowHours = 60, registry = reg, entity = comm })
        T.equal(cleared, 1, "clearing dehydrated pressure auto-resolves water_crisis")
    end)

    T.test("ConsequenceBridge dispatches consumers and WorldEventsSync caches O(1) snapshots with pluggable providers", function()
        local M = loadEventModules()
        M.Bridge.ResetAllCaches()
        M.ScopedEvents.Reset()

        local consumerLog = {}
        M.Bridge.RegisterConsumer("test.consumer", {
            onStart = function(ev) consumerLog[#consumerLog + 1] = "start:" .. ev.eventType end,
            onResolve = function(ev) consumerLog[#consumerLog + 1] = "resolve:" .. ev.eventType end,
        })
        M.Sync.RegisterDetailProvider("test.provider", function(ev)
            return { title = "Test Provider", lines = { "Custom line for " .. ev.eventType } }
        end)
        M.Sync.RegisterSettlementPulseProvider("test.pulse", function(comm)
            return { lines = { "Market pulse ok for " .. comm.name } }
        end)

        local comm = makeSettlement("s_sync_town", { name = "West Point Camp" })
        local ev = M.Lifecycle.Start("water_crisis", { scope = "settlement", scopeID = comm.id, entity = comm }, {
            nowHours = 20, frequencyLevel = 3,
        })
        T.truthy(ev ~= nil, "water_crisis started on default registry")
        T.equal(consumerLog[1], "start:water_crisis", "consumer onStart fired")

        local snap1 = M.Sync.BuildSnapshot({ nowHours = 20, communities = { [comm.id] = comm } })
        local snap2 = M.Sync.BuildSnapshot({ nowHours = 20, communities = { [comm.id] = comm } })
        T.truthy(snap1 == snap2, "O(1) revision cache returns identical snapshot table when unchanged")
        T.equal(snap1.activeCount, 1, "1 active event")
        T.equal(snap1.active[1].sections[1].title, "Test Provider", "detail provider section attached")
        T.equal(#snap1.settlements, 1, "1 settlement pulse row")
        T.equal(snap1.settlements[1].pulseLines[1], "Market pulse ok for West Point Camp", "pulse provider attached")

        local hiddenSnap = M.Sync.BuildSnapshot({
            nowHours = 20, visibilityMode = M.Sync.VISIBILITY.DISCOVERED_ONLY, discoveredSet = {},
        })
        T.equal(hiddenSnap.activeCount, 0, "DiscoveredOnly hides undiscovered settlement events")

        M.Lifecycle.Resolve(ev.eventID, "resolved_success", { nowHours = 25, entity = comm })
        T.equal(consumerLog[2], "resolve:water_crisis", "consumer onResolve fired before follow-up")
        T.equal(consumerLog[3], "start:relief_recovery", "consumer onStart fired for follow-up")
        M.Bridge.UnregisterConsumer("test.consumer")
        M.Sync.UnregisterDetailProvider("test.provider")
        M.Sync.UnregisterSettlementPulseProvider("test.pulse")
        M.ScopedEvents.Reset()
        M.Bridge.ResetAllCaches()
    end)

    T.test("DebugTriggers auto-discovers registered Core event archetypes", function()
        loadEventModules()
        local Triggers = require "PsychopatzCore/Debug/PsychopatzWorldEventDebugTriggers"
        Triggers.SyncWorldEventArchetypes()
        T.truthy(Triggers.Get("we_arch_food_crisis") ~= nil, "food_crisis debug trigger auto-registered")
        T.truthy(Triggers.Get("we_arch_bandit_targeting") ~= nil, "bandit_targeting debug trigger auto-registered")
    end)
end)

T.finish()
