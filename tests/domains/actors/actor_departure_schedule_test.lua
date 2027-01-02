-- Domain test suite: Core Unified Actor Departure, Schedule Cadence, Sandbox Sliders,
-- Conversation Grace Holds, Weather Holds, Polite Release, Force-Leave, MP Snapshots,
-- ConvoEngine Facts/Topics/Shortcuts, and EN/TL Dialogue parity.

local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("actors.actor_departure_schedule", function()
    T.test("sandbox_getters_and_proportional_cadence_scale_including_ultra_short_collapse", function()
        T.addPackagePaths()
        local prevSV = _G.SandboxVars
        local Departure = require "PsychopatzCore/Actors/PsychopatzActorDeparture"
        Departure.ResetRuntime()

        _G.SandboxVars = { PsychopatzCore = { RendezvousWaitHours = 1.0, ActorStopDurationHours = 2.0 } }
        T.near(Departure.GetRendezvousWaitHours(), 1.0, 0.001)
        T.near(Departure.GetActorStopDurationHours(), 2.0, 0.001)
        T.near(Departure.GetScaledSettlementVisitHours(), 5.0, 0.001)

        -- Clamp bounds
        _G.SandboxVars = { PsychopatzCore = { RendezvousWaitHours = 0.1, ActorStopDurationHours = 99.0 } }
        T.near(Departure.GetRendezvousWaitHours(), 0.5, 0.001)
        T.near(Departure.GetActorStopDurationHours(), 48.0, 0.001)

        -- 3.0h cadence: settled (>1.5), winding_down (0.5..1.5), packing_up (<=0.5), rolling_out (<=0)
        T.equal(Departure.ComputeStage(2.0, 3.0), "settled")
        T.equal(Departure.ComputeStage(1.2, 3.0), "winding_down")
        T.equal(Departure.ComputeStage(0.4, 3.0), "packing_up")
        T.equal(Departure.ComputeStage(0.0, 3.0), "rolling_out")

        -- 1.0h cadence: packWin = clamp(0.20, 0.15, 0.50) = 0.20
        T.equal(Departure.ComputeStage(0.7, 1.0), "settled")
        T.equal(Departure.ComputeStage(0.4, 1.0), "winding_down")
        T.equal(Departure.ComputeStage(0.18, 1.0), "packing_up")

        -- 0.5h ultra-short collapse: skips winding_down, packWin = clamp(0.15, 0.12, 0.25) = 0.15
        T.equal(Departure.ComputeStage(0.30, 0.5), "settled")
        T.equal(Departure.ComputeStage(0.20, 0.5), "settled")
        T.equal(Departure.ComputeStage(0.14, 0.5), "packing_up")
        T.equal(Departure.ComputeStage(-0.01, 0.5), "rolling_out")

        _G.SandboxVars = prevSV
    end)

    T.test("rendezvous_provider_grace_hold_extension_cap_and_radio_warning_hook", function()
        T.addPackagePaths()
        local prevSV = _G.SandboxVars
        _G.SandboxVars = { PsychopatzCore = { RendezvousWaitHours = 1.0, ActorStopDurationHours = 4.0 } }

        local Departure = require "PsychopatzCore/Actors/PsychopatzActorDeparture"
        local Rendezvous = require "PsychopatzCore/Actors/PsychopatzActorRendezvous"
        require "PsychopatzCore/Dialogue/Social/actor_departure"
        Departure.ResetRuntime()
        Rendezvous.ResetForTests()
        Rendezvous.RegisterHoldCheck("core.actor_departure", function(aid, nowH)
            return Departure.IsHoldActive(aid, nil, nowH)
        end)

        local barks, radioWarns = {}, {}
        Departure.RegisterBarkEmitter("test.capture", function(payload)
            barks[#barks + 1] = payload
            return true
        end, 100, "Test")
        Departure.RegisterRadioWarningHook("test.radio_warn", function(snap)
            radioWarns[#radioWarns + 1] = snap.actorID
        end)

        local contract = Rendezvous.StartContract({
            contractID = "rv_test_1",
            actorID = "actor_rv_1",
            targetID = "actor_rv_1",
            playerKey = "player:Alice",
            domain = "dynamic_trading",
            nowHours = 10.0,
            minExpectedValue = 50,
        })
        T.near(contract.waitDurationHours, 1.0, 0.001)
        Rendezvous.MarkArrived("actor_rv_1", 10.5)
        T.near(contract.waitUntilHours, 11.5, 0.001)

        -- winding_down at 11.1 (0.4h remaining of 1.0h)
        local st1 = Departure.EvaluateStageTransition("actor_rv_1", {}, 11.1)
        T.equal(st1, "winding_down")
        T.equal(#radioWarns, 0)

        -- packing_up at 11.35 (0.15h remaining) -> 1 radio warning for unfulfilled summoned rendezvous
        local st2 = Departure.EvaluateStageTransition("actor_rv_1", {}, 11.35)
        T.equal(st2, "packing_up")
        T.equal(#radioWarns, 1)

        -- One-time hold extension (+1.0h) succeeds once, second attempt refused
        local ext1 = Departure.ExtendStay("actor_rv_1", 1.0, { forceAccept = true }, 11.35)
        T.truthy(ext1.ok and ext1.accepted)
        T.near(contract.waitUntilHours, 12.5, 0.001)

        local ext2 = Departure.ExtendStay("actor_rv_1", 1.0, { forceAccept = true }, 11.40)
        T.falsy(ext2.accepted)
        T.equal(ext2.reason, "already_extended")

        -- Grace hold defers natural expiry while talking
        local stHeld = Departure.EvaluateStageTransition("actor_rv_1", { isConversationHeld = true }, 12.6)
        T.equal(stHeld, "held_grace")
        T.truthy(Rendezvous.GetContract("actor_rv_1") ~= nil)

        -- Once conversation ends, natural expiry fires and skips rolling_out bark (unfulfilled -> wasted)
        local barksBefore = #barks
        local stExp = Departure.EvaluateStageTransition("actor_rv_1", { isConversationHeld = false }, 12.6)
        T.equal(stExp, "rolling_out")
        T.equal(#barks, barksBefore) -- no duplicate bark alongside rendezvous_wasted
        T.falsy(Rendezvous.GetContract("actor_rv_1"))

        _G.SandboxVars = prevSV
    end)

    T.test("weather_hold_force_leave_turf_guards_and_6h_reentry_block", function()
        T.addPackagePaths()
        local Departure = require "PsychopatzCore/Actors/PsychopatzActorDeparture"
        require "PsychopatzCore/Dialogue/Social/actor_departure"
        Departure.ResetRuntime()

        local state = {
            parked = { departAt = 20.0, startedAt = 16.0, departed = false, turf = "player_turf", canForceLeave = true, nextDest = "Rosewood" },
            publicNpc = { departAt = 20.0, startedAt = 16.0, departed = false, turf = "public_settlement", canForceLeave = true },
            resident = { departAt = nil, status = "resident", canForceLeave = false, turf = "player_turf" },
        }
        Departure.RegisterProvider("test.visitors", {
            owner = "Test", priority = 70,
            resolve = function(aid, _ctx, nowH)
                local s = state[aid]
                if not s or s.departed then return nil end
                return {
                    scheduleID = "sched_" .. aid, actorID = aid, groupKey = "grp_" .. aid,
                    status = s.status or "parked", kind = "ambient_visit", turf = s.turf,
                    startedAtHours = s.startedAt, departAtHours = s.departAt,
                    totalHours = s.departAt and (s.departAt - s.startedAt) or nil,
                    remainingHours = s.departAt and (s.departAt - nowH) or nil,
                    nextDestination = s.nextDest, canForceLeave = s.canForceLeave,
                }
            end,
            extend = function(aid, addH)
                state[aid].departAt = state[aid].departAt + addH
                return true, state[aid].departAt
            end,
            depart = function(aid, reason)
                state[aid].departed = true
                state[aid].departReason = reason
                return true, { reason = reason }
            end,
        })

        -- Weather self-hold grants +1.0h once during active storm
        local wStage = Departure.EvaluateStageTransition("parked", { hazardKind = "storm" }, 20.0)
        T.equal(wStage, "weather_hold")
        T.near(state.parked.departAt, 21.0, 0.001)
        T.falsy(state.parked.departed)

        -- Resident cannot be force-evicted
        local resEvict = Departure.ForceDepart("resident", "forced_out", { playerKey = "player:A" }, 20.1)
        T.falsy(resEvict.ok)
        T.equal(resEvict.reason, "cannot_force_leave_resident")

        -- Public settlement ground refuses eviction & flags hostile strike
        local pubEvict = Departure.ForceDepart("publicNpc", "forced_out", { playerKey = "player:A" }, 20.1)
        T.falsy(pubEvict.ok)
        T.equal(pubEvict.reason, "public_ground_refuse")
        T.truthy(pubEvict.recordHostileStrike)
        T.falsy(state.publicNpc.departed)

        -- Player turf eviction during storm uses harsher forced_out_weather consequence + 6h re-entry block
        local turfEvict = Departure.ForceDepart("parked", "forced_out", { playerKey = "player:A", hazardKind = "storm" }, 20.2)
        T.truthy(turfEvict.ok)
        T.equal(turfEvict.consequenceEvent, "forced_out_weather")
        T.truthy(turfEvict.socialDelta and turfEvict.socialDelta.approval <= -14)
        T.truthy(state.parked.departed)
        T.equal(state.parked.departReason, "forced_out")
        T.truthy(Departure.IsReentryBlocked("grp_parked", "player_turf", 23.0))
        T.falsy(Departure.IsReentryBlocked("grp_parked", "player_turf", 26.5))

        Departure.UnregisterProvider("test.visitors")
    end)

    T.test("transport_mp_snapshots_convo_topics_and_trust_gated_en_tl_replies", function()
        T.addPackagePaths()
        local prevIsClient, prevIsServer = _G.isClient, _G.isServer
        _G.isClient = function() return false end
        _G.isServer = function() return false end

        local Departure = require "PsychopatzCore/Actors/PsychopatzActorDeparture"
        local Format = require "PsychopatzCore/Actors/PsychopatzActorDeparture_Format"
        local Server = require "PsychopatzCore/Actors/PsychopatzActorDepartureServer"
        local Client = require "PsychopatzCore/Actors/PsychopatzActorDepartureClient"
        local Topics = require "PsychopatzCore/ConvoEngine/Topics/CoreDepartureTopics"
        local Facts = require "PsychopatzCore/ConvoEngine/Facts/ConvoFactsRegistry"
        local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
        local TopicRegistry = require "PsychopatzCore/ConvoEngine/TopicRegistry"
        local Reset = require "PsychopatzCore/ConvoEngine/ConvoRuntimeReset"
        require "PsychopatzCore/Dialogue/Social/actor_departure"
        require "PsychopatzCore/Dialogue/Text/TL/actor_departure_tl"

        Departure.ResetRuntime()
        Client.Reset()

        local curDepart = 10.2
        Departure.RegisterProvider("test.mp_actor", {
            owner = "Test", priority = 75,
            resolve = function(aid, _ctx, nowH)
                if aid ~= "npc_mp_1" then return nil end
                return {
                    scheduleID = "mp_sched_1", actorID = aid, groupKey = aid,
                    status = "parked", kind = "settlement_stop", turf = "player_turf",
                    startedAtHours = 8.0, departAtHours = curDepart, totalHours = 2.2,
                    remainingHours = curDepart - nowH, nextDestination = "Muldraugh",
                    canExtend = true, canForceLeave = true,
                }
            end,
            extend = function(aid, addH)
                if aid ~= "npc_mp_1" then return false end
                curDepart = curDepart + addH
                return true, curDepart
            end,
            depart = function() return true, { ok = true } end,
        })

        -- Trust-gated destination redaction: hostile hides Muldraugh, friend reveals Muldraugh
        local snap = Departure.ResolveSchedule("npc_mp_1", {}, 10.0)
        T.equal(snap.stage, "packing_up")
        local hostileLine = Format.SelectLine("ask_reply", snap, { approval = -15, stance = "negative" }, 10.0)
        local friendLine = Format.SelectLine("ask_reply", snap, { approval = 25, bondClass = "friend" }, 10.0)
        T.falsy(string.find(hostileLine or "", "Muldraugh", 1, true))
        T.truthy(string.find(friendLine or "", "Muldraugh", 1, true))

        -- TL overlay parity check
        Dialogue.SetLanguage("TL")
        package.loaded["PsychopatzCore/Dialogue/Text/TL/actor_departure_tl"] = nil
        require "PsychopatzCore/Dialogue/Text/TL/actor_departure_tl"
        local tlLine = Format.SelectLine("packing_up", snap, { bondClass = "friend" }, 10.0)
        T.truthy(type(tlLine) == "string" and #tlLine > 0
            and (string.find(tlLine, "kaibigan", 1, true) ~= nil or string.find(tlLine, "gamit", 1, true) ~= nil))
        Dialogue.SetLanguage("EN")

        -- Fact provider + packing_up root promotion
        local fact = Facts.Query("core.departure_schedule", { actorID = "npc_mp_1", worldAgeHours = 10.0, approval = 20 })
        T.truthy(fact and fact.available and fact.stage == "packing_up")
        T.equal(fact.nextDestination, "Muldraugh")

        local shortcuts = TopicRegistry.ProjectShortcuts({ actorID = "npc_mp_1", worldAgeHours = 10.0, approval = 20 }, { surface = "root" })
        local promoted = false
        for i = 1, #shortcuts do
            if shortcuts[i].id == "core.shortcut.ask_departure" and shortcuts[i].band == "urgent" then
                promoted = true
            end
        end
        T.truthy(promoted)

        -- Server -> Client snapshot + extend action roundtrip
        T.truthy(Server.HandleSnapshotRequest(nil, { requestID = "s1", actorID = "npc_mp_1" }))
        local okAct, payload = Client.RequestAction("npc_mp_1", "EXTEND_STAY", { addHours = 1.0, approval = 30 })
        T.truthy(okAct and type(payload) == "table")
        T.truthy(Topics.AnswerAskDeparture({ actorID = "npc_mp_1", worldAgeHours = 10.0, approval = 20 }) ~= nil)

        -- Unmount reset clears RAM caches cleanly
        Departure.SetReentryBlock("npc_mp_1", "player_turf", 99.0)
        Reset.Run()
        T.falsy(Departure.IsReentryBlocked("npc_mp_1", "player_turf", 10.0))

        Departure.UnregisterProvider("test.mp_actor")
        _G.isClient, _G.isServer = prevIsClient, prevIsServer
    end)
end)

T.finish("actors.actor_departure_schedule")
