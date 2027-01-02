-- Comprehensive tests for Core WorldClock, DeterministicStat, ActorDailyLifecycle,
-- Performance.Idle, ConvoAtmosphere/DialogueFlow activity hooks, and ConvoRuntimeReset.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("actors.daily_lifecycle_and_idle", function()
    T.test("world_clock_and_deterministic_stat_parity", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local Clock = require("PsychopatzCore/Runtime/PC_WorldClock")
        local Stat = require("PsychopatzCore/Actors/PsychopatzDeterministicStat")
        local Signals = require("PsychopatzCore/Events/PC_EngineSignals")

        Clock.SetTestWorldAgeHours(42.5) -- 18:30 dusk
        local h, avail = Clock.GetWorldAgeHours()
        T.near(h, 42.5, 0.001)
        T.equal(avail, true)
        T.equal(Clock.GetTimeBand(), "dusk")
        T.equal(Clock.IsNightCampHour(19.5), true)
        T.equal(Clock.IsSleepCurfewHour(23.2), true)
        T.near(Signals.GetWorldAgeHours(), 42.5, 0.001, "EngineSignals delegates to PC_WorldClock")

        local anchor = Stat.Anchor(0.2, 10, 0.1, 0, 1)
        T.near(Stat.Evaluate(anchor, 15, 0, 1), 0.7, 0.001)
        Stat.Bake(anchor, 15, -0.05, 0, 1)
        T.near(Stat.Evaluate(anchor, 19, 0, 1), 0.5, 0.001)
        T.truthy(Stat.CaloriesToFuelHours(1000, -0.3) > 4)
        Clock.Reset()
    end)

    T.test("daily_lifecycle_watch_rotation_weather_quirks_and_atmosphere", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local Daily = require("PsychopatzCore/Actors/PsychopatzActorDailyLifecycle")
        local Atmosphere = require("PsychopatzCore/ConvoEngine/PsychopatzConvoAtmosphere")
        local Flow = require("PsychopatzCore/ConvoEngine/DialogueFlow")

        local merchant = { actorID = "caravan_m1", internalRole = "merchant", isLeader = true, quirk = "smoker" }
        local guardCautious = { actorID = "caravan_g1", internalRole = "guard", personality = { bravery = 20, loyalty = 85 } }
        local guardBold = { actorID = "caravan_g2", internalRole = "guard", personality = { bravery = 90, loyalty = 40 } }
        local guard3 = { actorID = "caravan_g3", internalRole = "guard", personality = { bravery = 60, loyalty = 50 } }
        local group = { merchant, guardCautious, guardBold, guard3 }

        -- 1. Alert and en_route strictly prevent sitting
        local alertSnap = Daily.Resolve(merchant, { alertActive = true, worldAgeHours = 36, groupMembers = group })
        T.equal(alertSnap.activity, "alert")
        T.equal(alertSnap.canSit, false)

        local travelSnap = Daily.Resolve(merchant, { travelState = "en_route", worldAgeHours = 36, groupMembers = group })
        T.equal(travelSnap.activity, "traveling")
        T.equal(travelSnap.canSit, false)

        local packSnap = Daily.Resolve(merchant, { travelState = "parked", departureStage = "packing_up", worldAgeHours = 36, groupMembers = group })
        T.equal(packSnap.activity, "packing_up")
        T.equal(packSnap.canSit, false)

        -- 2. Outdoor rain forbids sitting; indoors permits sitting even when raining
        local rainOut = Daily.Resolve(merchant, { travelState = "parked", worldAgeHours = 36, env = { raining = true, indoors = false }, groupMembers = group })
        T.equal(rainOut.canSit, false, "outdoor rain prevents sitting")
        local rainIn = Daily.Resolve(merchant, { travelState = "parked", worldAgeHours = 36, env = { raining = true, indoors = true }, groupMembers = group })
        T.equal(rainIn.canSit, true, "indoors allows sitting during rain")

        -- 3. Cold night outdoors sets preferWarmHands
        local coldNight = Daily.Resolve(guardBold, { travelState = "parked", worldAgeHours = 45, timeOfDay = 21.0, env = { cold = true, indoors = false }, groupMembers = group })
        T.equal(coldNight.preferWarmHands, true)

        -- 4. Watch rotation guarantees >= 1 armed guard on watch in 3+ group, and solo guard in 2-person group
        local watchCount = 0
        for i = 2, #group do
            local s = Daily.Resolve(group[i], { travelState = "parked", worldAgeHours = 36, groupMembers = group })
            if s.onWatch then watchCount = watchCount + 1 end
        end
        T.truthy(watchCount >= 1 and watchCount < 3, "3-guard group assigns >=1 guard on watch while letting others rest")
        local soloWatch = Daily.Resolve(guardBold, { travelState = "parked", worldAgeHours = 36, groupMembers = { merchant, guardBold } })
        T.equal(soloWatch.onWatch, true, "solo guard in 2-person group stays on watch")

        -- 5. Quirk bias: smoker prefers smoking break when parked & dry (outside meal/drink windows)
        local smokerSnap = Daily.Resolve(merchant, { travelState = "parked", worldAgeHours = 40.5, timeOfDay = 16.5, env = { indoors = true }, groupMembers = group })
        T.equal(smokerSnap.activity, "smoking")
        T.equal(smokerSnap.propHint, "cigarette")
        T.equal(smokerSnap.facialActivity, "smoke")

        -- 6. Real needs override works cleanly for colonists
        local colSnap = Daily.Resolve(merchant, { travelState = "parked", worldAgeHours = 35.0, needs = { hunger = 0.91, thirst = 0.12, fatigue = 0.2 } })
        T.near(colSnap.needs.hunger, 0.91, 0.001)

        -- 7. ConvoAtmosphere patience & DialogueFlow utility react to activity / interruptedActivity
        local pWatch = Atmosphere.NewPatience(guardCautious, { activity = "watch_standing" })
        local pSit = Atmosphere.NewPatience(guardCautious, { activity = "sitting_rest" })
        T.truthy(pWatch.max < pSit.max, "on-watch guard has crisper patience than seated member")

        local picked = Flow.ResolveUtilityOutcome({
            { id = "normal", baseWeight = 20 },
            { id = "interrupted_bite", baseWeight = 10, interruptedActivity = { eating = 40 } },
        }, { actor = merchant, interruptedActivity = "eating", deterministicMax = true }, "seed1")
        T.equal(picked and picked.id, "interrupted_bite")
    end)

    T.test("performance_idle_selector_and_unmount_reset", function()
        T.addPackagePaths({ { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" } })
        local Idle = require("PsychopatzCore/Performance/PsychopatzPerformanceIdle")
        local Clock = require("PsychopatzCore/Runtime/PC_WorldClock")
        local StoreMgr = require("PsychopatzCore/Storage/PsychopatzStoreManager")
        require("PsychopatzCore/ConvoEngine/ConvoRuntimeReset")

        Idle.Reset()
        local first = Idle.PickNext("npc_idle_1", { surface = "portrait", posture = "standing", seed = "s1" })
        local second = Idle.PickNext("npc_idle_1", { surface = "portrait", posture = "standing", seed = "s2" })
        T.truthy(first ~= nil and second ~= nil, "picks portrait standing idles")
        local livePick = Idle.PickNext("npc_idle_2", { surface = "live", posture = "standing", isCold = true, seed = "s3" })
        T.truthy(livePick ~= nil and livePick.live and livePick.live.bump ~= nil, "live surface only returns entries with live bindings")
        local seatedPick = Idle.PickNext("npc_idle_3", { surface = "portrait", posture = "seated_ground", activity = "warming_hands", isCold = true, seed = "s4" })
        T.truthy(seatedPick ~= nil and seatedPick.portrait and string.find(seatedPick.portrait.state, "sit_", 1, true) ~= nil, "seated surface picks seated clip")

        Clock.SetTestWorldAgeHours(99)
        StoreMgr.unmountWorld()
        T.equal(Idle.CountTrackedActors(), 0, "Performance.Idle LRU cleared on unmount")
        local resetH = Clock.GetWorldAgeHours()
        T.equal(resetH, 0, "WorldClock reset on unmount")
    end)
end)

T.finish("actors.daily_lifecycle_and_idle")
