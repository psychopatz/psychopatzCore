-- Domain test suite: Core Unified Actor Interaction, Actor Rendezvous
-- (refusal + polite cancel + time-waster strikes + gross barter fulfillment +
-- IsActorHeld), shared RF EffectiveRange, and Radio OS Actor Channel Bridge.

local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

local function makeMockRadio(rangeTiles, cond, condMax, active)
    return {
        getCondition = function() return cond or 10 end,
        getConditionMax = function() return condMax or 10 end,
        getDeviceData = function()
            return {
                getIsPortable = function() return true end,
                getIsTwoWay = function() return true end,
                getIsTelevision = function() return false end,
                getIsTurnedOn = function() return active ~= false end,
                getPower = function() return active ~= false and 0.8 or 0 end,
                getDeviceVolume = function() return 0.6 end,
                getMicIsMuted = function() return false end,
                getTransmitRange = function() return rangeTiles or 1500 end,
            }
        end,
    }
end

local function makeMockPlayer(x, y, radioDevice, trackingLvl)
    return {
        getX = function() return x end,
        getY = function() return y end,
        getZ = function() return 0 end,
        isLocalPlayer = function() return true end,
        getUsername = function() return "Psycho" end,
        getEquipedRadio = function() return radioDevice end,
        getPerkLevel = function() return trackingLvl or 0 end,
    }
end

T.suite("world_survivors.actor_interaction_rendezvous_and_radio_bridge", function()
    T.test("unified_actor_interaction_handles_sp_loopback_radio_and_rf_range_gating", function()
        T.addPackagePaths()
        local prevIsClient, prevIsServer = _G.isClient, _G.isServer
        _G.isClient = function() return false end
        _G.isServer = function() return false end

        local Transport = require "PsychopatzCore/Runtime/PC_Transport"
        local Interaction = require "PsychopatzCore/Actors/PsychopatzActorInteraction"
        Interaction.ResetForTests()
        Interaction.InstallServerTransport()
        Interaction.InstallClientTransport()

        local shortRadio = makeMockRadio(600, 10, 10, true) -- effectiveRange = 600
        local playerWithRadio = makeMockPlayer(1000, 1000, shortRadio, 0)
        local playerNoRadio = makeMockPlayer(1000, 1000, nil, 0)

        -- Domain policy enforcing RF range (like distant companions)
        Interaction.RegisterPolicy("test.companion", {
            ownerMod = "TestMod",
            priority = 90,
            requirePlayerRadio = true,
            enforceRadioRange = true,
            matches = function(args) return args.domain == "test.companion" end,
            resolvePosition = function(args)
                if args.actorID == "comp_far" then return { x = 2500, y = 1000 } end
                return { x = 1300, y = 1000 }
            end,
            validate = function(_, args)
                return true, "authorized", {
                    actorID = args.actorID,
                    targetID = args.targetID,
                    providerState = "abstract",
                }
            end,
        })

        local openedOutcome = nil
        Interaction.RegisterClientOpener("test.companion", {
            ownerMod = "TestMod",
            priority = 90,
            matches = function(out) return out.domain == "test.companion" end,
            open = function(out)
                openedOutcome = out
                return true, "radio_ui_opened"
            end,
        })

        -- 1. Without active radio -> rejected cleanly at Core baseline
        Interaction.Request({
            domain = "test.companion",
            actorID = "comp_near",
            targetID = "comp_near",
            medium = "radio",
            player = playerNoRadio,
        })
        Transport.FlushLoopback()
        Transport.FlushLoopback()
        T.falsy(Interaction.LastResult.accepted, "missing radio rejected at Core gate")
        T.equal(Interaction.LastResult.reason, "radio_required", "clear radio_required reason")

        -- 2. Distant actor beyond 600-tile short walkie range -> rejected by RF EffectiveRange
        Interaction.Request({
            domain = "test.companion",
            actorID = "comp_far",
            targetID = "comp_far",
            medium = "radio",
            player = playerWithRadio,
        })
        Transport.FlushLoopback()
        Transport.FlushLoopback()
        T.falsy(Interaction.LastResult.accepted, "distant companion outside walkie EffectiveRange rejected")
        T.equal(Interaction.LastResult.reason, "radio_out_of_range", "clear radio_out_of_range reason")

        -- 3. In-range abstract actor -> authorized & client opener receives channelFreqKhz
        Interaction.Request({
            domain = "test.companion",
            actorID = "comp_near",
            targetID = "comp_near",
            medium = "radio",
            channelFreqKhz = 96200,
            player = playerWithRadio,
        })
        Transport.FlushLoopback()
        Transport.FlushLoopback()
        T.truthy(Interaction.LastResult.accepted and openedOutcome ~= nil,
            "in-range abstract actor authorized & opened via unified client opener")
        T.equal(openedOutcome.channelFreqKhz, 96200, "preserves channel frequency")
        T.equal(openedOutcome.providerState, "abstract", "preserves abstract state parity")

        Interaction.ResetForTests()
        _G.isClient, _G.isServer = prevIsClient, prevIsServer
    end)

    T.test("actor_rendezvous_evaluates_refusal_barter_fulfillment_polite_cancel_and_time_waster_lockout", function()
        T.addPackagePaths()
        local Rendezvous = require "PsychopatzCore/Actors/PsychopatzActorRendezvous"
        Rendezvous.ResetForTests()

        local outcomes = {}
        Rendezvous.SubscribeOutcomes("test.rv", function(kind, contract, details)
            outcomes[#outcomes + 1] = { kind = kind, contract = contract, details = details }
        end)

        -- 1. Neutral stranger nearby accepts summon; hostile or too far refuses
        local okNear = Rendezvous.EvaluateSummon({
            actorID = "tr_1", playerKey = "p1", nowHours = 10,
            distance = 300, relationship = { approval = 0, respect = 0 },
        })
        T.truthy(okNear.accepted, "neutral trader at 300 tiles accepts summon")

        local badHostile = Rendezvous.EvaluateSummon({
            actorID = "tr_1", playerKey = "p1", nowHours = 10,
            distance = 200, relationship = { approval = -45, respect = -20 },
        })
        T.falsy(badHostile.accepted, "hostile trader refuses summon")
        T.equal(badHostile.reason, "hostile", "hostile refusal reason")

        local okFarDefault = Rendezvous.EvaluateSummon({
            actorID = "tr_1", playerKey = "p1", nowHours = 10,
            distance = 1600, relationship = { approval = 10, respect = 10 },
        })
        T.truthy(okFarDefault.accepted, "unlimited distance accepts distant trader by default")

        local badFarCap = Rendezvous.EvaluateSummon({
            actorID = "tr_1", playerKey = "p1", nowHours = 10,
            distance = 1600, maxDetourTiles = 1200,
            relationship = { approval = 10, respect = 10 },
        })
        T.falsy(badFarCap.accepted, "explicit maxDetourTiles still refuses detour beyond cap")
        T.equal(badFarCap.reason, "too_far", "too_far refusal reason")

        -- 2. Active contract -> MP other-player conflict guard -> arrival -> pure barter fulfills!
        local c1 = Rendezvous.StartContract({
            actorID = "tr_1", targetID = "trader_1", playerKey = "p1",
            nowHours = 10, detourDistance = 300, minExpectedValue = 60,
        })
        T.truthy(c1 and c1.state == "en_route", "contract started en_route")
        local mpConflict = Rendezvous.EvaluateSummon({
            actorID = "tr_1", playerKey = "p2", nowHours = 11,
            distance = 150, relationship = { approval = 40, respect = 40 },
        })
        T.falsy(mpConflict.accepted, "MP Player B cannot hijack trader en route to Player A")
        T.equal(mpConflict.reason, "busy_other_player", "busy_other_player refusal reason")
        Rendezvous.MarkArrived("tr_1", 15)
        T.equal(Rendezvous.IsActorHeld("tr_1", 16), true, "waiting trader held during 3h window")

        -- Pure barter: $50 bought + $50 sold = $100 gross turnover (net cash = $0) -> fulfills!
        local _, status1 = Rendezvous.RecordProgress("tr_1", 100, 16)
        T.equal(status1, "fulfilled", "gross barter volume fulfills rendezvous contract")
        T.equal(Rendezvous.IsActorHeld("tr_1", 16), false, "hold released immediately on fulfillment")
        T.equal(Rendezvous.GetReputation("tr_1", "p1").fulfilledCount, 1, "fulfilledCount incremented")

        -- 3. Polite early cancel while EN ROUTE does NOT create a time-waster strike
        Rendezvous.StartContract({
            actorID = "tr_2", targetID = "trader_2", playerKey = "p1",
            nowHours = 20, detourDistance = 350, minExpectedValue = 60,
        })
        local _, cancelStatus = Rendezvous.CancelContract("tr_2", 21)
        T.equal(cancelStatus, "cancelled_polite", "early cancel resolves politely")
        T.equal(Rendezvous.GetReputation("tr_2", "p1").timeWasterCount, 0, "early cancel causes 0 strikes")

        -- 4. Waiting trader expires with no-show -> wasted -> 24h lockout & strike penalty!
        Rendezvous.StartContract({
            actorID = "tr_3", targetID = "trader_3", playerKey = "p1",
            nowHours = 30, detourDistance = 400, minExpectedValue = 80,
        })
        Rendezvous.MarkArrived("tr_3", 36)
        local resolvedCount = Rendezvous.EvaluateAllExpiries(40) -- > 36 + 3.0
        T.equal(resolvedCount, 1, "expired waiting contract resolved lazily")
        local rep3 = Rendezvous.GetReputation("tr_3", "p1")
        T.equal(rep3.timeWasterCount, 1, "no-show records time-waster strike")
        T.truthy(rep3.summonBlockedUntil >= 64, "24h lockout applied")

        local blockedEval = Rendezvous.EvaluateSummon({
            actorID = "tr_3", playerKey = "p1", nowHours = 45,
            distance = 150, relationship = { approval = 20, respect = 20 },
        })
        T.falsy(blockedEval.accepted, "locked-out trader refuses new summon")
        T.equal(blockedEval.reason, "time_waster_cooldown", "time_waster_cooldown reported")

        -- Even after lockout expires, time-waster rumor drags down brand-new trader willingness
        local rumorEval = Rendezvous.EvaluateSummon({
            actorID = "tr_brand_new", playerKey = "p1", nowHours = 80,
            distance = 350, isEnRoute = true, hasTimeWasterRumor = true,
            relationship = { approval = 0, respect = 0 },
        })
        T.falsy(rumorEval.accepted, "en-route stranger who heard time-waster rumor refuses detour")
        T.equal(rumorEval.reason, "time_waster_distrust", "time_waster_distrust reason")

        -- 5. Owned companion obeys by default, refuses if busy with construction work
        local compBusy = Rendezvous.EvaluateSummon({
            actorID = "comp_1", isOwnedCompanion = true,
            busyReason = "WORK_ORDER_IN_PROGRESS",
            relationship = { approval = 80, respect = 80 },
        })
        T.falsy(compBusy.accepted and compBusy.reason ~= "WORK_ORDER_IN_PROGRESS", "busy companion refuses cleanly")

        -- 6. Negative approval (< 0) declines outright when willingness is enforced,
        --    but Sandbox toggle (enforceWillingness = false) allows any available trader
        local badNeg = Rendezvous.EvaluateSummon({
            actorID = "tr_neg", playerKey = "p1", nowHours = 90,
            distance = 150, relationship = { approval = -5, respect = 0 },
        })
        T.falsy(badNeg.accepted, "negative approval (< 0) declines summon")
        T.equal(badNeg.reason, "negative_approval", "negative_approval reason reported")

        local okSandboxBypass = Rendezvous.EvaluateSummon({
            actorID = "tr_neg", playerKey = "p1", nowHours = 90,
            distance = 150, relationship = { approval = -20, respect = -10 },
            enforceWillingness = false,
        })
        T.truthy(okSandboxBypass.accepted, "enforceWillingness=false bypasses negative approval refusal")
        T.equal(okSandboxBypass.reason, "sandbox_always_accept", "sandbox_always_accept reason")

        -- 7. Generous fulfillment (>= 2x quota, min $100) sets details.generous = true
        Rendezvous.StartContract({
            actorID = "tr_gen", targetID = "trader_gen", playerKey = "p1",
            nowHours = 100, detourDistance = 300, minExpectedValue = 60,
        })
        Rendezvous.MarkArrived("tr_gen", 102)
        local _, genStatus, genDetails = Rendezvous.RecordProgress("tr_gen", 140, 103)
        T.equal(genStatus, "fulfilled", "generous trade fulfills contract")

        -- 8. Anti-cheese Mid-Route Interception: rejects 4-tile / yard-edge / short-hop,
        --    scales proportionally on real mid-route intercept with 35%/$20 hard floor.
        local yardCheese = Rendezvous.EvaluateInterceptQuota(55, 450, 4)
        T.equal(yardCheese.qualified, false, "4-tile cheese must NOT qualify as intercept")
        T.equal(yardCheese.newQuota, 55, "4-tile cheese keeps 100% original quota")

        local almostArrived = Rendezvous.EvaluateInterceptQuota(55, 450, 90)
        T.equal(almostArrived.qualified, false, "20% saved (< 25%) does NOT qualify as intercept")
        T.equal(almostArrived.newQuota, 55, "almost-arrived keeps full quota")

        local shortHop = Rendezvous.EvaluateInterceptQuota(30, 110, 90)
        T.equal(shortHop.qualified, false, "short local hop (< 150m detour) does NOT qualify")

        local halfway = Rendezvous.EvaluateInterceptQuota(60, 500, 250)
        T.equal(halfway.qualified, true, "halfway intercept (250m / 50%) qualifies")
        T.equal(halfway.newQuota, 30, "halfway intercept scales $60 quota to $30")
        T.equal(halfway.reduced, true, "halfway intercept marks reduced=true")

        local immediate = Rendezvous.EvaluateInterceptQuota(60, 500, 460)
        T.equal(immediate.qualified, true, "early road intercept qualifies")
        T.equal(immediate.newQuota, 20, "hard 35% / $20 floor prevents $0 cheese")

        -- IsSummoner prevents MP Player B from intercepting Player A's caravan
        Rendezvous.StartContract({
            actorID = "tr_int", targetID = "trader_int", playerKey = "alice",
            nowHours = 120, detourDistance = 500, minExpectedValue = 60,
            destination = { x = 1000, y = 1000, z = 0 },
        })
        T.equal(Rendezvous.IsSummoner("tr_int", "alice"), true, "summoner matches contract owner")
        T.equal(Rendezvous.IsSummoner("tr_int", "bob"), false, "non-summoner cannot hijack in MP")
        local cInt, stInt = Rendezvous.MarkArrived("tr_int", 121, {
            met = true, intercepted = true, remainingDistance = 250,
            interceptPos = { x = 750, y = 1000, z = 0 },
        })
        T.equal(stInt, "waiting", "intercepted contract moves into waiting")
        T.equal(cInt.intercepted, true, "contract records intercepted=true")
        T.equal(cInt.minExpectedValue, 30, "contract scales minExpectedValue to $30")
        T.equal(cInt.destination.x, 750, "contract re-anchors destination to intercept coordinates")

        -- 9. Cash-on-Arrival Persuasion, MP Highest-Bidder Auction, Lock-in, Disconnect Fallback & Anti-Scam
        local MapTracking = require "PsychopatzCore/World/PsychopatzMapTracking"
        MapTracking.ResetForTests()
        MapTracking.Pin("intel_1", { pinnedBy = "intel_intercept", expiresAtHours = 105, x = 500, y = 500 })
        T.equal(MapTracking.PruneExpired(104), 0, "intel pin stays alive before expiry")
        T.equal(MapTracking.PruneExpired(106), 1, "intel pin auto-prunes after 5h expiry")

        local startFee = Rendezvous.ComputePersuasionFee(400, { refusalReason = "low_trust" })
        T.truthy(startFee >= 80, "persuasion fee scales with detour distance: " .. tostring(startFee))

        local brokeRes, brokeReason = Rendezvous.PlaceBid("tr_bid", {
            playerKey = "broke_guy", bidAmount = 120, playerCash = 10, minAsk = 100, nowSec = 100,
        })
        T.falsy(brokeRes, "broke player cannot place unbacked cash bid")
        T.equal(brokeReason, "insufficient_cash_on_hand", "solvency refusal reason")

        local okInit = Rendezvous.PlaceBid("tr_bid", {
            playerKey = "alice", bidAmount = 120, playerCash = 500, minAsk = 100, nowSec = 100,
        })
        T.equal(okInit and okInit.status, "accepted", "solvent initial persuasion bid accepted")
        Rendezvous.StartContract({
            actorID = "tr_bid", targetID = "trader_bid", playerKey = "alice",
            nowHours = 200, detourDistance = 500, minExpectedValue = 0, promisedFee = 120,
            destination = { x = 1000, y = 1000, z = 0 },
        })

        local snipeRes, snipeReason = Rendezvous.PlaceBid("tr_bid", {
            playerKey = "bob", bidAmount = 200, playerCash = 500, remainingDistance = 80, isMultiplayer = true, nowSec = 110,
        })
        T.falsy(snipeRes, "cannot snipe caravan within 100 tiles of winner")
        T.equal(snipeReason, "route_locked_near_destination", "route lock reason")

        local outbidRes, outbidStatus = Rendezvous.PlaceBid("tr_bid", {
            playerKey = "bob", bidAmount = 150, playerCash = 500, remainingDistance = 300,
            isMultiplayer = true, ownerOnline = true, nowSec = 115,
            destination = { x = 1500, y = 1500, z = 0 },
        })
        T.equal(outbidStatus, "outbid_pending", "MP outbid opens 25s counter window")
        T.equal(outbidRes.notifyOwnerKey, "alice", "notifies previous winning bidder")
        local promoted = Rendezvous.ResolvePendingOutbid("tr_bid", 145)
        T.truthy(promoted and promoted.playerKey == "bob" and promoted.promisedFee == 150,
            "highest bidder Bob wins after 25s window")

        local fbContract, fbStatus = Rendezvous.FallbackOnDisconnect("tr_bid", "bob", 201)
        T.equal(fbStatus, "runner_up_promoted", "disconnect promotes runner-up cleanly")
        T.equal(fbContract.playerKey, "alice", "Alice restored on Bob disconnect")

        local cFeeInt = Rendezvous.MarkArrived("tr_bid", 202, {
            met = true, intercepted = true, remainingDistance = 250,
            interceptPos = { x = 750, y = 1000, z = 0 },
        })
        T.equal(cFeeInt.promisedFee, 60, "mid-route intercept scales promisedFee $120 -> $60")
        local _, settleSt, settleDet = Rendezvous.SettlePromisedFee("tr_bid", 202)
        T.equal(settleSt, "fee_settled", "face-to-face cash settlement fulfills contract")
        T.equal(settleDet.approvalDelta, 8, "honoring promised fee builds real trust (+8 approval)")

        Rendezvous.StartContract({
            actorID = "tr_scam", targetID = "trader_scam", playerKey = "scammer",
            nowHours = 210, detourDistance = 400, minExpectedValue = 0, promisedFee = 100,
        })
        Rendezvous.MarkArrived("tr_scam", 212, { met = true })
        local _, scSt = Rendezvous.FinalizeAfterMeeting("tr_scam", 212)
        T.equal(scSt, "fee_reneged", "leaving without paying promised fee triggers fee_reneged")
        local canTrust, trustReason = Rendezvous.CanAcceptVerbalPromise("tr_other", "scammer", 215)
        T.equal(canTrust, false, "scammer verbal promises rejected by other traders")
        T.equal(trustReason, "fee_reneged_distrust", "fee_reneged_distrust reported")
        T.equal(genDetails and genDetails.generous, true, "generous flag set when >= 2x quota")

        -- 8. Partial trade shortfall (> $0 but < quota) does NOT add a time-waster strike/lockout
        Rendezvous.StartContract({
            actorID = "tr_part", targetID = "trader_part", playerKey = "p1",
            nowHours = 110, detourDistance = 300, minExpectedValue = 80,
        })
        Rendezvous.MarkArrived("tr_part", 112)
        local _, partProg = Rendezvous.RecordProgress("tr_part", 30, 113)
        T.equal(partProg, "partial", "partial trade reports partial status")
        Rendezvous.FinalizeAfterMeeting("tr_part", 114)
        local repPart = Rendezvous.GetReputation("tr_part", "p1")
        T.equal(repPart.timeWasterCount, 0, "partial trade shortfall avoids time-waster strike")
        T.equal(repPart.summonBlockedUntil, 0, "partial trade shortfall avoids 24h lockout")

        Rendezvous.ResetForTests()
    end)

    T.test("radio_os_actor_bridge_registers_signals_contacts_and_enforces_range", function()
        T.addPackagePaths()
        local OS = require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSRegistry"
        require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSActorBridge"

        local hailed = nil
        local okReg = OS.RegisterActorChannelSource("test:bridge_companions", {
            ownerModID = "TestMod",
            order = 15,
            enforceRangeInContacts = true,
            listActors = function()
                return {
                    { id = "c_near", actorID = "c_near", title = "Malinda", status = "AT BASE", x = 1200, y = 1000 },
                    { id = "c_far", actorID = "c_far", title = "Shelton", status = "AT BASE", x = 4000, y = 1000 },
                }
            end,
            onHail = function(entry, freqKhz)
                hailed = { id = entry.id, freqKhz = freqKhz }
                return true, "hailed"
            end,
        })
        T.truthy(okReg, "RegisterActorChannelSource succeeded")

        local shortRadio = makeMockRadio(600, 10, 10, true)
        local ctx = {
            active = true,
            device = shortRadio,
            deviceData = shortRadio:getDeviceData(),
            player = makeMockPlayer(1000, 1000, shortRadio, 0),
        }

        local okList, page = OS.ListContacts("test:bridge_companions", ctx, { offset = 0, limit = 12 })
        T.truthy(okList and page and page.total == 2, "both companions listed in Contacts with range badges")
        local nearRow, farRow = nil, nil
        for _, row in ipairs(page.contacts) do
            if row.id == "c_near" then nearRow = row end
            if row.id == "c_far" then farRow = row end
        end
        T.truthy(nearRow and nearRow.capabilities and nearRow.capabilities.inRange == true, "near companion in RF range")
        T.truthy(farRow and farRow.capabilities and farRow.capabilities.inRange == false and farRow.status == "OUT OF RANGE",
            "far companion clearly marked OUT OF RANGE")

        local okFar, errFar = OS.InvokeContact("test:bridge_companions", ctx, "c_far", "test:bridge_companions:hail")
        T.falsy(okFar, "out-of-range companion contact cannot be hailed")
        T.equal(errFar, "radio_out_of_range", "radio_out_of_range error returned")

        local okNear = OS.InvokeContact("test:bridge_companions", ctx, "c_near", "test:bridge_companions:hail")
        T.truthy(okNear and hailed and hailed.id == "c_near" and hailed.freqKhz ~= nil,
            "in-range companion hailed cleanly with allocated 200 kHz channel")

        OS.UnregisterActorChannelSource("test:bridge_companions")
    end)

    T.test("ephemeral_radio_signals_publish_scan_option_a_intercept_and_ttl_expire", function()
        T.addPackagePaths()
        local prevIsClient, prevIsServer = _G.isClient, _G.isServer
        _G.isClient = function() return false end
        _G.isServer = function() return false end

        local Transport = require "PsychopatzCore/Runtime/PC_Transport"
        local OS = require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSRegistry"
        local Ephemeral = require "PsychopatzCore/Radio/PsychopatzRadioEphemeralSignals"
        Ephemeral.ResetForTests()
        Ephemeral.InstallServerHooks()
        Ephemeral.InstallClientHooks()
        Ephemeral.RegisterRadioOSSignalProvider()

        local sos = Ephemeral.Publish({
            id = "sos:malinda:1",
            ownerModID = "ProjectHoomans",
            category = "sos",
            kind = "COLONIST_SOS",
            title = "SOS: Malinda",
            summary = "Malinda broadcast an SOS from a farmhouse east of Rosewood.",
            lines = { "Mayday! Cornered in a farmhouse east of Rosewood!" },
            x = 1200,
            y = 1000,
            priority = 75,
            ttlHours = 2.0,
            consumeOnLock = true,
        }, 10.0)
        T.truthy(sos and sos.freqKhz >= 88400 and sos.freqKhz <= 107800,
            "ephemeral SOS allocated within standard FM walkie-talkie band (88.4-107.8 MHz)")

        local shortRadio = makeMockRadio(600, 10, 10, true)
        local ctx = {
            active = true,
            device = shortRadio,
            deviceData = shortRadio:getDeviceData(),
            player = makeMockPlayer(1000, 1000, shortRadio, 2),
        }
        local inRange = OS.Signals.QueryInRange(ctx)
        local foundSos = nil
        for _, sig in ipairs(inRange) do
            if sig.id == "sos:malinda:1" then foundSos = sig break end
        end
        T.truthy(foundSos and foundSos.persistence == "ephemeral" and foundSos.canSave == false,
            "ephemeral SOS exposed as scannable TEMP signal inside Radio OS")

        local clientIntercepted, serverIntercepted, flavorShown = nil, nil, nil
        Ephemeral.RegisterClientInterceptListener("test.client", function(entry)
            clientIntercepted = entry
        end)
        Ephemeral.RegisterServerInterceptListener("test.server", function(_, entry)
            serverIntercepted = entry
        end)
        local fakeWin = {
            emitRadioFlavor = function(_, kind, text)
                flavorShown = { kind = kind, text = text }
            end,
        }
        foundSos.onLock(ctx, fakeWin, foundSos)
        Transport.FlushLoopback()
        Transport.FlushLoopback()

        T.truthy(flavorShown and flavorShown.kind == "intercept", "Option A emits radio flavor subtitle")
        T.truthy(clientIntercepted and clientIntercepted.id == "sos:malinda:1", "client listener notified")
        T.truthy(serverIntercepted and serverIntercepted.id == "sos:malinda:1", "server listener notified over loopback")
        T.falsy(Ephemeral.Get("sos:malinda:1"), "consumeOnLock clears one-shot ephemeral signal after intercept")

        local okPub2 = Ephemeral.Publish({
            id = "amb:chatter:1",
            ownerModID = "ProjectHoomans",
            category = "ambient",
            lines = { "<wzzt>", "...copy that... static on the line.", "<fzzt>" },
            global = true,
            priority = 20,
            ttlHours = 1.0,
        }, 20.0)
        T.equal(okPub2.summary, "...copy that... static on the line.",
            "ephemeral summary strips bare <wzzt>/<fzzt> static tags")
        T.equal(#Ephemeral.List(20.5), 1, "ambient chatter active before TTL")
        T.equal(#Ephemeral.List(21.5), 0, "ambient chatter pruned after TTL expires")

        -- Verify Channel nearbyLive predicate & analog ±0.4 MHz FindNearbyCarrier
        local Channel = require "PsychopatzCore/Conversation/PsychopatzConversationChannel"
        local ch = Channel.Resolve({ mode = "radio", nearbyLive = true, nearbyDistance = 8.5, channelFreqKhz = 96800 })
        T.equal(ch.nearbyLive, true, "Channel preserves nearbyLive")
        T.equal(ch.nearbyDistance, 8.5, "Channel preserves nearbyDistance")
        T.equal(Channel.MatchesWhen({ medium = "radio", nearby_live = true }, ch), true,
            "Channel.MatchesWhen supports nearby_live predicate")

        Ephemeral.Publish({
            id = "carrier:test:1",
            ownerModID = "PsychopatzCore",
            category = "chatter",
            text = "Testing nearby carrier.",
            freqKhz = 96800,
            global = true,
            ttlHours = 2.0,
        }, 25.0)
        local nearSig, nearDelta = OS.Signals.FindNearbyCarrier(ctx, 96600, 400)
        T.truthy(nearSig and nearSig.id == "carrier:test:1" and nearDelta == 200,
            "FindNearbyCarrier detects adjacent ±0.4 MHz carrier for analog crackle")

        Ephemeral.ResetForTests()
        _G.isClient, _G.isServer = prevIsClient, prevIsServer
    end)
end)

return T.finish("world_survivors.actor_interaction_rendezvous_and_radio_bridge")
