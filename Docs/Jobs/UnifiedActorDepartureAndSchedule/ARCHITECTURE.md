# Unified Actor Departure, Schedule Cadence & Force-Leave — Architecture

## 1. Parent Objective & Design Boundary
Provide an immersive, grounded, **actor-agnostic** departure and stay-schedule system across **`psychopatzCore`**, **`DynamicTrading`** (`DTCommon`, `DTAbstract`, `DTLive`), and **`ProjectHoomans`** (plus any future addon mod) with **zero split systems**:

1. **Incremental Departure Communication:** Parked traders, summoned caravans, visiting non-trader squads, invited guests, and rain/night shelter groups progressively communicate that they are winding down, packing up, and rolling out onto their next route — instead of silently vanishing when an internal timer ticks to `0`.
2. **Player Schedule Q&A (*"When are you leaving?"*):** Players can ask any actor (via click or free-text typing, in-person or over radio) how much time they have left and where they are heading next, receiving grounded 1993 Knox Country time phrasing modulated by personality, PAD feeling, relationship, and trust-gated route secrecy.
3. **Sandbox-Configurable Stay Durations:** Two clean Core sandbox options (`PsychopatzCore.RendezvousWaitHours` and `PsychopatzCore.ActorStopDurationHours`) govern rendezvous wait windows and stop/visit durations across all adopting mods, with proportional cadence scaling that works smoothly down to `0.5h` / `1.0h`.
4. **Full Stay Lifecycle Controls:**
   - **One-Time Hold Extension** (*"Wait a little longer?"*, utility-curved via `DialogueFlow.ResolveUtilityOutcome`, capped at 1 extension per stay, server-authoritative over `PC_Transport`).
   - **Polite Early Release** (*"We're all set — safe travels"*, `0` relationship penalty when obligations are met; unifies en-route rendezvous cancellation).
   - **Player Force-Leave / Kick Out** (*"Leave now" / "Get out of here"*): damages relationship via `SocialConsequences`, escalates harshly during storms/blizzards/chopper events, respects public ground vs. player turf, physically ejects invited visitors outside player-base perimeter (`ResolvePerimeterPoint`), and sets a bounded `6h` re-entry block.
   - **Bad-Mood / 3-Strike Storm-Out:** Unified across **both** traders (`DTCommon_TraderDemeanor`) and non-trader visitors (`PNC_CoreSocialBridge` + `PNC_ServerSemanticSocialInteractionCommandHandler_ApplySocialEvent`) so cursing/insulting an actor to their breaking point triggers an explicit angry departure bark, cancels holds/visits, pulls the whole squad/caravan out together, and marches them off.

### Ecosystem Ownership Boundary (Zero Split Systems)
- **`psychopatzCore` owns:** Reusable schedule/departure registry (`PsychopatzCore.ActorDeparture`), proportional stage engine, RAM-only `PC_RingCache` stage-dedup & 1x-extension cache, Core sandbox options (`42.23/media/sandbox-options.txt` + `42.23/media/lua/shared/Translate/{EN,TL}/Sandbox.json`), `PC_Transport` server/client request & MP snapshot replication seam, built-in `core.rendezvous` (and optional `core.group_journey` shelter) provider, `SocialConsequences` `forced_out` / `forced_out_weather` events, `ConvoFactsRegistry` (`core.departure_schedule`), `TurnPipeline` fact responder, Core topics (`core.ask_departure`, `core.extend_stay`, `core.dismiss_polite`, `core.force_leave`), pure-data `actor.departure.*` EN/TL dialogue pools, and 3 compiled EN NLP packs.
- **`DynamicTrading` owns:** `dt.trader_schedule` provider (`DTCommon_TraderDepartureProvider.lua` covering `cooldownUntil`, `plannedNextSettlementID`, resident detection, `DTAbstract`/`DTLive` unified departure + `mobile.visit` sync), `dt.rendezvous_departing_soon` incoming radio call (summoned caravans only, in `DTCommon_IncomingCalls.lua`), trader-flavored `dt.trader.departure.*` EN/TL pools, Strike-3 `walk_away` delegation to `ActorDeparture.ForceDepart`, client schedule helpers (`DTCommon_TraderConvoDeparture.lua`), and folding legacy `dt.trade_window` / `dt.delay_rendezvous` / `dt.cancel_rendezvous` onto Core.
- **`ProjectHoomans` owns:** `PNC_ActorDepartureBridge.lua` registering `ph.ambient_visit` and `ph.settlement_visit` (skipping `faction.tags.dynamicTrading == true` to prevent split ownership with DT), proximity-safe `RegisterBarkEmitter` over `DialogueBeats` / `SpeechTransport`, `TryStormOutVisitor` wired from both `PNC_CoreSocialBridge` and `ApplySocialEvent`, `6h` re-entry block checks in `AmbientVisitService.Invite` / `MobileSettlementVisitService.IsSettlementVisitEligible`, base-perimeter ejection via `AmbientVisitService.ResolvePerimeterPoint`, and `PNC_ConvoDepartureShortcuts.lua` for `semantic_hub.whats_up` + `packing_up` landing promotion & urgent greeting.
- **No duplicate timers:** `ActorDeparture` **never** creates a second shadow clock. Every `extend()` and `depart()` call mutates the owning system's authoritative timer (`contract.waitUntilHours`, `policy.cooldownUntil`, `lease.expiresAt`, `mobile.visit.expiresAt`).

---

## 2. Phase 0 Verified Discovery Findings (Line-Verified, 2026-12-31)

### 2.1 Live Repository & Mod Layout Baseline
- **`psychopatzCore`** (`main` @ `4138e50b`, ahead 8): Single mod `Contents/mods/PsychopatzCore/{42.23,common}`. Sandbox uses Build 42 JSON at `42.23/media/lua/shared/Translate/{EN,TL}/Sandbox.json` (not legacy `Sandbox_EN.txt`/`Sandbox_TL.txt`). `PC_RingCache` already exists at `42.23/media/lua/shared/PsychopatzCore/Collections/PC_RingCache.lua` (`RingCache.NewMap(maxSize)`). `ConvoRuntimeReset.lua` (`Reset.Register(id, fn)`) already hooks `StoreManager.registerUnmountCallback("core.convo_runtime_reset", Reset.Run, 25)`.
- **`DynamicTrading`** (`main` @ `89e12140`, ahead 8): **Three** distinct active mods under `Contents/mods/`: `DTCommon/{42.23,common}`, `DTAbstract/42.23`, and `DTLive/42.23`.
- **`ProjectHoomans`** (`main` @ `c69a8dc08`): Single mod `Contents/mods/ProjectHoomans/{42.23,common}`.

### 2.2 Critical Architectural Gaps & Bugs Found in Discovery (Addressed in Plan)
1. **`DTLive` Dual-Timer Conflict (`PNC_MobileSettlementVisitService_Arrival.lua:102-135` vs `DTCommon_TraderWorld_Journey.lua:349`):**
   - When a `DTLive` caravan (`faction.tags.dynamicTrading == true`) arrives at a settlement, `NotifySettlementArrival` fires `DTLive_SettlementVisit` -> `TraderWorld.Arrive` (sets `policy.cooldownUntil = now + 4h`), and then `OnSettlementArrival` sets `faction.mobile.visit.expiresAt = now + (Config.MOBILE_SETTLEMENT_VISIT_HOURS or 12)` (`12h`).
   - Both `PNC_MobileGroupDirector_Departures.lua:55-58` (`H.CanStartSettlementTravel`) and `PNC_CommercialMobilityService.lua:149-152` **reject** settlement travel while `mobile.visit.expiresAt > now`!
   - **Required fix:** (a) In `PNC_MobileSettlementVisitService_Arrival.lua`, derive visit duration from `ActorDeparture.GetActorStopDurationHours()` (exact `stopHours` for `visitIntent == "commercial"` / `dynamicTrading` factions; `clamp(stopHours * 2.5, 2.0, 48.0)` for non-trader mobile settlement visits). (b) In `dt.trader_schedule.extend` / `depart` (`DTLive`), synchronize or clear `faction.mobile.visit` via `PNC.MobileSettlementVisitService` before `StartCommercialTravel` so early release, `forced_out`, `social_walkaway`, and short sandbox durations (`1.0h`) are never blocked by stale `mobile.visit.expiresAt`. (c) `ph.settlement_visit` skips `faction.tags.dynamicTrading == true` so DT caravans have a single schedule owner (`dt.trader_schedule`).
2. **`DTCommon_TraderWorldRuntime.lua` Tick Cadence Gap (`lines 32-139`):**
   - `Runtime.Tick` runs only once per `World.INTERVAL_HOURS` (`1.0h`) with a rolling `advanceBudget = 3` (out of up to 18 caravans), while `Runtime.AdvanceActiveJourneys` runs every `0.02h` (~1.2 in-game minutes) **only** for `traveling`/`en_route` traders.
   - At `0.5h` or `1.0h` wait windows, waiting rendezvous (`lifecycleState == "waiting"`) and parked cooldown (`lifecycleState == "cooldown"`) traders would skip `winding_down` / `packing_up` stages and fire `dt.rendezvous_departing_soon` hours late.
   - **Required fix:** Inside existing `DTCommon_TraderWorldRuntime.onTick` (zero new `OnTick` hooks), add a lightweight `0.05h` (~3 in-game minutes) pass (`Runtime.EvaluateDepartureCadence(now)`) iterating waiting rendezvous & parked cooldown traders to call `ActorDeparture.TickActor` and guarded rendezvous expiry.
3. **Conversation / Trade Grace-Hold Gaps:**
   - `PsychopatzActorRendezvous.EvaluateExpiry` (`PsychopatzActorRendezvous.lua:508-524`) resolves expired waiting contracts without checking conversation/trade holds. **Fix:** Add `Rendezvous.SetHoldCheck(fn)` (or query `ActorDeparture.IsHoldActive(actorID)`) so natural expiry defers while `isConversationHeld == true` or `inActiveTrade == true`, while explicit `forced_out` and `social_walkaway` bypass the hold.
   - `DTLive_TraderWorldProvider.lua:629-685` does not expose `isConversationHeld` (unlike `DTAbstract_TraderWorldProvider.lua:280`). **Fix:** Register `isConversationHeld` on `DTLive` checking active `record.runtime.conversationLease` (`PNC_ConversationScene_Lease.lua:60-68`) and active DT trade window lock.
4. **MP Pure-Client Schedule Replication Gap (`DTCommon_StorageSync.lua:80-114` & PH/Core server-only leases):**
   - `DTCommon_StorageSync.projectTrader` does not replicate `ca.cooldownUntil`, `ca.plannedNextSettlementID`, or `ca.route.waitUntilHours`, and Core `ActorRendezvous._contracts` + PH `AmbientVisitService.Runtime.leases` / `faction.mobile.visit` are server-only.
   - **Required fix:** (a) Add `cooldownUntil` and `plannedNextSettlementID` to `DTCommon_StorageSync.lua:projectTrader` and `DTCommon_TraderCodec.lua:HOT_CA` (and mirror `waitUntilHours` on `ca.route` when waiting). (b) `PsychopatzActorDepartureServer` / `Client` over `PC_Transport` supports `core.departure.snapshot_request` -> `core.departure.snapshot` (plus push on stage change / extend / depart / conversation open) so pure MP clients get exact schedule snapshots for **all** providers (DT, PH, Core, addons).
5. **PH Dual Social-Act Entry Points & Base-Perimeter Ejection:**
   - PH social acts arrive via **both** `PNC_CoreSocialBridge.OnCoreSocialActApplied` (`lines 293-366`, which currently escalates only at `afterState == "enemy"` / `-35`, ignoring `event.fedUp` / `-20`) **and** `PNC_ServerSemanticSocialInteractionCommandHandler_ApplySocialEvent.lua` (`lines 49-115`, direct `HATE_SPEECH`/`INSULT` mutations). Both must invoke one shared `PNC_ActorDepartureBridge.TryStormOutVisitor(record, player, event)` -> `ActorDeparture.ForceDepart(..., "social_walkaway")`, closing the live conversation via `PNC.ConversationScene.End`.
   - `PNC_AmbientVisitService_Core.lua:19` clamps `MAX_DURATION_HOURS = 12` (below sandbox max `48.0`); widen to `48`.
   - `PNC_AmbientVisitService.Release` (`PNC_AmbientVisitService.lua:241-283`) restores `lease.previousOrder` or `ORDER_GUARD` in place. On `forced_out` / `social_walkaway` for `player_visitor` leases, use existing `PNC_AmbientVisitService.ResolvePerimeterPoint(base, x, y, 6)` (`PNC_AmbientVisitService_Core.lua:455`) to walk the visitor outside the player base perimeter (or start mobile departure for mobile groups).
6. **Existing Split Topics & NLP Intent Collisions:**
   - `DTCommon/Conversation/Topics/Travel.lua:456-531` + `DTCommon_TraderConvoTopics_Commerce.lua:72-129` already contain stubbed/client-mutating `dt.trade_window` (reads nonexistent `ca.departAt`/`ca.stayUntilHours`), `dt.delay_rendezvous` (mutates `contract.waitUntilHours` directly on client with zero MP authority or cap!), and `dt.cancel_rendezvous`.
   - `psychopatzCore/tools/nlp_datasets/en/packs/negotiation_and_settlements_en.json:69-82` (`e7b_dt_caravan_schedule`) maps `"when does your caravan pack up and leave"` and `"how long is your caravan staying camped here"` to `topic = "destination"`.
   - `ProfanityPragmatics_Matchers.IsHostileDismissal` (`lines 98-121`) classifies `"fuck off"`, `"piss off"`, `"screw off"`, `"get lost"`, `"get the fuck out"`, `"get out of my face"`, `"shut up"`, `"nobody likes you"` as `HOSTILE_REMARK` (asserted in `eval_suites/profanity_and_insults.json`). `ProfanityPragmatics.lua:224` already preserves matched non-social intents with expletives as `playerTone="rough"`.
   - `ProjectHoomans/tools/nlp_datasets/en/companion_intents.json` owns `stay` (`"stay here"`, `"wait right here"`, `"wait for me"`), `camp` (`"go home"`, `"go back to base"`), `retreat_flee` (`"lets get out of here"`), `exit_vehicle` (`"get out of the car"`), `follow` (`"roll out"`, `"lets head out"`, `"we're leaving"`), and `social_farewell` (`"gotta head out"`). `social_intents.json` owns 1st-person `DEESCALATE` (`"easy, i'm leaving"`, `"okay, i'll leave you alone"`), `plan_stay_or_go` (`"stay or move"`), and `survival_duration` (`"how long have you been out here"`).

---

## 3. Split-System & Overlap Disposition Table (Reuse / Unify / Retire)

| Existing Symbol / File | Current Role / Problem | Disposition | Unified Target |
| :--- | :--- | :--- | :--- |
| `PsychopatzActorRendezvous.lua:20, 508-539` | Authoritative summoned wait timer (`DEFAULT_WAIT_HOURS = 3.0`, `waitUntilHours`); lacks sandbox read, `ExtendWait`, & convo-hold guard. | **REUSE & EXTEND** | Read `ActorDeparture.GetRendezvousWaitHours()`, add `ExtendWait` (1x cap), add convo/trade hold guard in `EvaluateExpiry`, wrap in `core.rendezvous` provider. |
| `PsychopatzSurvivorWorldGroupJourney.lua:346-428` | Authoritative pit-stop & weather/night shelter `waitRemainingHours` on traveling abstract groups. | **REUSE** | Read-only / shelter `core.group_journey` provider (priority 30, below active rendezvous/stop/visit) so sheltering road groups can answer *"When are you leaving?"* and respect weather holds. |
| `DTCommon_TraderWorld.lua:45, 258-274` & `_Journey.lua:349` | Authoritative trader stop timer (`COOLDOWN_HOURS = 4`, `policy.cooldownUntil`). | **REUSE & EXTEND** | Read `ActorDeparture.GetActorStopDurationHours()`, lazily pre-select & honor `policy.plannedNextSettlementID`, expose via `dt.trader_schedule` provider (priority 60). |
| `DTCommon_TraderWorld.HandleSocialEscalation` (`:282-310`) | Cancels rendezvous & calls `provider.onSocialEscalation` / `BeginJourney`. | **UNIFY** | Keep `aggro` path intact; route `walk_away` through `ActorDeparture.ForceDepart(actorID, "social_walkaway")` so bark, 6h re-entry block, pin cleanup, and caravan cohesion run through ONE seam. |
| `DTCommon/Conversation/Topics/Travel.lua:456-481` (`dt.trade_window`) + `DTCommon_TraderConvoTopics_Commerce.lua:72-93` (`TradeWindowResponse`) + `trader_intents.json` (`dt_trade_cutoff_ask`) | Broken stub reading nonexistent `ca.departAt`/`ca.stayUntilHours` with inline prose; duplicates schedule Q&A. | **RETIRE STUB / UNIFY** | Remove duplicate utterances from `trader_intents.json` (moved to Core `core_ask_departure`); make `dt.trade_window` / `TradeWindowResponse` a thin delegation to Core `core.ask_departure` (`dt.trader.departure.ask_reply` pool) so existing topic IDs stay backward-compatible with zero split logic. |
| `DTCommon/Conversation/Topics/Travel.lua:508-531` (`dt.delay_rendezvous`) + `DTCommon_TraderConvoTopics_Commerce.lua:116-129` (`DelayRendezvousResponse`) + `trader_intents.json` (`dt_delay_rendezvous`) | Unsafe direct client mutation of `contract.waitUntilHours` with zero MP authority, zero extension cap, and inline prose. | **RETIRE MUTATION / UNIFY** | Remove `dt_delay_rendezvous` from `trader_intents.json` (folded into Core `core_extend_stay`); delegate `dt.delay_rendezvous` topic to Core `core.extend_stay` -> `ActorDepartureClient` -> `ActorDepartureServer`. |
| `DTCommon/Conversation/Topics/Travel.lua:483-506` (`dt.cancel_rendezvous`) + `DTCommon_TraderConvoTopics.lua:695-717` + `DTFactProviders.lua:87` + `trader_intents.json` (`dt_cancel_rendezvous`) | Trader-only cancel path overlapping polite early release. | **UNIFY** | Fold `dt_cancel_rendezvous` utterances into Core `core_dismiss_polite` (keeping `CANCEL_RENDEZVOUS` alias in `DTFactProviders` routing to `ActorDepartureClient.RequestDismissPolite` -> `World.CancelRendezvous` + `"auto_rendezvous"` pin cleanup). |
| `negotiation_and_settlements_en.json:69-82` (`e7b_dt_caravan_schedule`) | Mixes schedule-timing utterances (`"when does your caravan pack up and leave"`, `"how long is your caravan staying camped here"`) under `topic = "destination"`. | **SPLIT / REASSIGN** | Move the 2 timing utterances to Core `core_ask_departure` (`topic = "departure_schedule"`); keep route-only utterances in `e7b_dt_caravan_schedule` (`topic = "destination"`). |
| `PNC_AmbientVisitService*.lua` (`lease.expiresAt`, `DEFAULT_DURATION_HOURS = 4`, `MAX_DURATION_HOURS = 12`) | Authoritative invited-visit & mobile-shelter lease timer; silent expiry; caps at 12h; no re-entry block. | **REUSE & EXTEND** | Read `ActorDeparture.GetActorStopDurationHours()`, widen `MAX_DURATION_HOURS = 48`, expose `ph.ambient_visit` (priority 50), add 6h re-entry check in `Invite`, eject via `ResolvePerimeterPoint` on `forced_out`/`social_walkaway`. |
| `PNC_MobileSettlementVisitService*.lua` (`mobile.visit.expiresAt`, `MOBILE_SETTLEMENT_VISIT_HOURS = 12`) | Authoritative mobile-group settlement visit timer; conflicted with `DTLive` `cooldownUntil` (`12h` vs `4h`). | **REUSE & ALIGN** | Use `ActorDeparture.GetActorStopDurationHours()` (1x for commercial/DT visits, `clamp(val * 2.5, 2.0, 48.0)` for non-trader visits); expose `ph.settlement_visit` (priority 40, skipping `dynamicTrading` factions); check 6h re-entry block in `IsSettlementVisitEligible`. |
| `PNC_ColonistDepartureService*.lua` + `PNC_ConversationAuthority_Departure.lua` + `RootChoices_CompanionSpecs.lua:129-175` (`ph.root.disband`) | Recruited player colonist expulsion (`-50` approval/respect, 2-step confirmation). | **KEEP SEPARATE** | Strictly for recruited colonists. `ActorDeparture` enforces `canForceLeave = false` for `recruited == true or colonyOwned == true` so visitor eviction never interferes with colonist disbandment. |
| `ProfanityPragmatics_Matchers.IsHostileDismissal` (`:98-121`) | Classifies pure insults/profane dismissals (`"fuck off"`, `"get lost"`, `"nobody likes you"`, `"shut up"`) as `HOSTILE_REMARK`. | **REUSE AS-IS** | Keep tested `IsHostileDismissal` phrases as `HOSTILE_REMARK` (feeds Strike 3 -> `social_walkaway`). Scope `core_force_leave` to explicit leave/eviction imperatives (`"get out of here"`, `"leave now"`, `"get off my property"`, `"clear out"`). |
| `DTCommon_IncomingCalls.lua` (`:1-105`) | Registers `dt.rendezvous_approaching`, `dt.rendezvous_arrived`, `dt.sourcing_found`. | **REUSE & EXTEND** | Add `dt.rendezvous_departing_soon` (priority 78, `requireRFLink = true`) using the exact same `openIncomingTraderCall` seam. |
| `PsychopatzMapTracking.lua` + `DTCommon_TraderPresentation.ReconcileActiveRendezvousPins` | Manages `"auto_rendezvous"` pins. | **REUSE** | Call `RemoveTracked(actorID, { onlyPinnedBy = "auto_rendezvous" })` via client departure result on `rolling_out` / `released_polite` / `forced_out` / `social_walkaway`. |
| `PNC_SemanticSpeechTransport.Deliver` + `PNC_SemanticDialogueBeats` + `PsychopatzSocialFlavorClient.Enqueue` | Live MP proximity-filtered overhead speech (`witnessRadius` / `canHear` / `SceneLock`) & abstract/local flavor queue. | **REUSE** | Wrap behind `ActorDeparture.RegisterBarkEmitter` (PH registers `PNC_SemanticSpeechTransport.Deliver` / `DialogueBeats`; Core/DTAbstract falls back to `SocialFlavorClient.Enqueue` with local proximity gate). |

---

## 4. Sandbox Configuration (`psychopatzCore`)
Add two clean options in `psychopatzCore/Contents/mods/PsychopatzCore/42.23/media/sandbox-options.txt` and Build 42 JSON translations in `psychopatzCore/Contents/mods/PsychopatzCore/42.23/media/lua/shared/Translate/{EN,TL}/Sandbox.json`, read via `ActorDeparture.GetRendezvousWaitHours()` and `ActorDeparture.GetActorStopDurationHours()`:

| Option | Type | Range | Default | Consumers |
| :--- | :--- | :--- | :--- | :--- |
| `PsychopatzCore.RendezvousWaitHours` | `double` | `0.5` – `24.0` | `3.0` | `PsychopatzActorRendezvous` (`StartContract` wait window for all summoned caravans & future summoned non-traders). Smoothly scales down to `0.5h` / `1.0h`. |
| `PsychopatzCore.ActorStopDurationHours` | `double` | `1.0` – `48.0` | `4.0` | `DTCommon_TraderWorld` settlement cooldown (`COOLDOWN_HOURS`), `DTLive` commercial visit duration, `PNC_AmbientVisitService` default duration (`MAX_DURATION_HOURS` widened to `48`), and proportional scale (`clamp(val * 2.5, 2.0, 48.0)`) for non-trader `PNC_MobileSettlementVisitService` visits. |

---

## 5. Core Engine Contract: `PsychopatzCore.ActorDeparture`
Every new Core module stays `<= 350` LOC (Kahlua2-safe Lua 5.1, zero bare `table.sort`, zero new `OnTick` loops, zero new ModStorage schemas, bounded `PC_RingCache` cleared via `ConvoRuntimeReset.Register`):
- `shared/PsychopatzCore/Actors/PsychopatzActorDeparture.lua` — `PC_Registry`-backed provider registry, sandbox getters, `ResolveSchedule`, `EvaluateStageTransition`, `TickActor`, `ExtendStay`, `ForceDepart`, `DismissPolite`, `IsHoldActive`, `RegisterBarkEmitter`, `ResetRuntime` (registered on `ConvoRuntimeReset`).
- `shared/PsychopatzCore/Actors/PsychopatzActorDeparture_Format.lua` — Grounded 1993 Kentucky time phrasing buckets, trust-gated destination redaction, time-of-day awareness (`before dark`, `till morning`), weather/chopper hazard detector.
- `shared/PsychopatzCore/Actors/PsychopatzActorDeparture_RendezvousProvider.lua` — Built-in `core.rendezvous` (priority 90) and `core.group_journey` shelter/pit-stop (priority 30) providers, keeping `PsychopatzActorRendezvous.lua` (579 LOC) untouched beyond minimal hooks.
- `shared/PsychopatzCore/ConvoEngine/Topics/CoreDepartureTopics.lua` — Registers `core.departure_schedule` in `ConvoFactsRegistry`, responder in `TurnPipeline_Facts`, Core topics (`core.ask_departure`, `core.extend_stay`, `core.dismiss_polite`, `core.force_leave`), and dynamic shortcut provider in `TopicRegistry`.
- `server/PsychopatzCore/Actors/PsychopatzActorDepartureServer.lua` — Authoritative `PC_Transport` handler (`core.departure.request` -> `core.departure.result`, `core.departure.snapshot_request` -> `core.departure.snapshot`) enforcing MP server authority, summoner/co-op ownership checks, active-trade checks, turf vs. public-ground validation, weather/chopper checks, `DialogueFlow.ResolveUtilityOutcome` extension rolls, and `SocialConsequences` commits.
- `client/PsychopatzCore/Actors/PsychopatzActorDepartureClient.lua` — Client request dispatcher, bounded `PC_RingCache` of replicated actor schedule snapshots (for pure MP client UI/conversation parity), `"auto_rendezvous"` pin cleanup on departure result, and chat-close signal handling.

### 5.1 Provider Interface (`ActorDeparture.RegisterProvider(id, spec)`)
```lua
ActorDeparture.RegisterProvider("dt.trader_schedule", {
    owner = "DynamicTrading",
    priority = 60, -- core.rendezvous = 90 > dt.trader_schedule = 60 > ph.ambient_visit = 50 > ph.settlement_visit = 40 > core.group_journey = 30
    resolve = function(actorID, ctx, nowHours)
        -- Returns nil if this provider does not manage actorID, OR normalized snapshot:
        return {
            scheduleID = "unique_stay_key",   -- dedup key for PC_RingCache & 1x extension cap
            groupKey = groupID or actorID,    -- squad/caravan cohesion key (leader speaks once)
            leaderActorID = leaderID,         -- canonical announcer
            status = "parked",                -- "parked" | "packing" | "departing" | "en_route" | "resident" | "unknown"
            kind = "settlement_stop",         -- "rendezvous" | "settlement_stop" | "settlement_visit" | "ambient_visit" | "shelter" | "pit_stop"
            startedAtHours = startH,
            departAtHours = departH,          -- authoritative worldAgeHours (nil if resident/unknown)
            totalHours = totalH,
            remainingHours = remH,
            nextDestination = placeNameOrNil, -- honest planned next route (nil if unknown/secret)
            reason = "resupply",              -- "waiting_for_deal" | "resupply" | "weather_shelter" | "night_camp" | "rest" | "visit"
            turf = "public_settlement",       -- "player_turf" | "rendezvous" | "public_settlement" | "wilderness"
            canExtend = true,                 -- false if already extended once or resident
            extendedCount = 0,
            canForceLeave = true,             -- false for residents / recruited colonists
            isConversationHeld = false,       -- grace hold during natural expiry
            obligationsUnmet = false,         -- e.g., summoned rendezvous with unpaid fee / unmet quota
            summonerPlayerKey = nil,          -- MP co-op grief guard
            inActiveTrade = false,            -- blocks third-party kick-out mid-trade
            dialogueDomain = "trader",        -- "trader" | "actor" (selects dt.trader.departure.* vs actor.departure.*)
        }
    end,
    extend = function(actorID, addHours, ctx, nowHours)
        -- Mutates owning timer directly; returns ok, newDepartAtHours, reason
    end,
    depart = function(actorID, reason, ctx, nowHours)
        -- Reasons: "timer_expired" | "released_polite" | "forced_out" | "social_walkaway"
        -- Mutates owning state / starts next route / stamps 6h re-entry block on forced_out/social_walkaway
        -- Returns ok, detailTable
    end,
})
```

### 5.2 Proportional 3-Stage Cadence & Ultra-Short Collapse
Stage boundaries scale smoothly with `totalHours` (evaluated lazily inside existing world/visit pumps — **never** a new `OnTick` loop; tracked in a RAM-only `PC_RingCache.NewMap(256)` keyed by `groupKey .. "|" .. scheduleID`, `0` save bytes, cleared via `ConvoRuntimeReset`):

| Stage | Condition (`totalHours > 0.75h`) | Ultra-Short (`totalHours <= 0.75h`) | Proactive Cue |
| :--- | :--- | :--- | :--- |
| `settled` | `remaining > total * 0.50` | `remaining > packingWindow` | Silent |
| `winding_down` | `packingWindow < remaining <= total * 0.50` | *(skipped — collapsed)* | Leader-only nearby overhead bark (`RegisterBarkEmitter`). Silent on radio. |
| `packing_up` | `0 < remaining <= clamp(total * 0.20, 0.15, 0.50)` | `0 < remaining <= clamp(total * 0.30, 0.12, 0.25)` | Leader-only nearby overhead bark + **1 radio ring (`dt.rendezvous_departing_soon`) ONLY for active unfulfilled summoned rendezvous** + convo opening urgency override + root UI chip promotion. |
| `rolling_out` | `remaining <= 0` (or immediate release/kick/storm-out) | `remaining <= 0` | Dedicated departure bark (strictly mutually exclusive with `rendezvous_wasted` so annoyed traders never double-speak), optional 1-hop crew chime, auto-cleanup of `"auto_rendezvous"` map pin. |

### 5.3 Four Departure Modes & Consequences
1. **Natural Expiry (`timer_expired`):**
   - **Active Conversation / Trade Grace Hold:** If `isConversationHeld == true` or `inActiveTrade == true`, defer expiry cleanly (including in `ActorRendezvous.EvaluateExpiry`) until close, then depart with a brief *"Past schedule — gotta run"* line.
   - **Weather / Chopper Self-Hold:** Peaceful visitors / parked traders hitting `0m` during an active storm, blizzard, or helicopter event automatically grant themselves a single `+1.0h` weather hold (tracked in RAM ring cache per `scheduleID`) with a grounded bark (`actor.departure.weather_hold`).
   - **Zero penalty** for normal visits/stops; unfulfilled summoned rendezvous delegates cleanly to `ActorRendezvous.ResolveWasted` (single consequence + single dialogue line).
2. **Polite Early Release (`released_polite`):**
   - Triggered by *"We're all set — you can head out"* / *"Call off the meet"* (`core.dismiss_polite`, unifying `dt.cancel_rendezvous`).
   - `0` relationship penalty when obligations are met or while rendezvous is still en route; if waiting rendezvous has unmet quota/unpaid fee, warns before confirming or routes through standard rendezvous resolution.
   - Releases actor/group immediately onto their next route with warm `released_polite` farewell + `"auto_rendezvous"` pin cleanup.
3. **Player Force-Leave / Kick Out (`forced_out`):**
   - Triggered by *"Get out of here"* / *"Leave now"* (`core.force_leave`).
   - **MP Co-op & Active-Trade Guard:** Non-summoner third-party players cannot kick out another player's active rendezvous (`summonerPlayerKey`) or an actor currently mid-trade (`inActiveTrade == true`).
   - **Turf vs. Public Ground Rule:**
     - On `player_turf` (player base, invited ambient visit) or `rendezvous`: immediately ejects the actor/group (walking base visitors out via `ResolvePerimeterPoint`), bypasses conversation grace hold, closes chat, stamps `reentryBlockedUntil = now + 6.0`, and commits `SocialConsequences` **`forced_out`** (`approval -8`, `respect -5`, PAD drop -> `annoyed`/`angry`).
     - During active **storm / blizzard / helicopter**: commits **`forced_out_weather`** (`approval -14`, `respect -8`, `ripple = true`, `bad_host` memory tag) and plays harsher weather-eviction lines.
     - If summoned rendezvous & unfulfilled: escalates to `time_waster` strike.
     - High-aggression / already-hostile actors may refuse to go quietly or escalate via `DialogueFlow.ResolveUtilityOutcome` (e.g., `STATE_ENEMY` if already at enemy threshold).
     - On `public_settlement` (public town street/market): refuses ejection (`actor.departure.public_ground_refuse`) and records a hostile strike toward their 3-strike `social_walkaway` / `aggro` cutoff.
   - **Residents / Recruited Colonists (`canForceLeave == false`):** Never evicted by `ActorDeparture`; handled strictly by `PNC_ColonistDepartureService` / `ph.root.disband`.
4. **Bad-Mood / 3-Strike Storm-Out (`social_walkaway`):**
   - Triggered automatically when **either**:
     - `DTCommon_TraderDemeanor` reaches `walk_away` (2–4 hostile strikes or `approval <= -20`), **or**
     - `PNC_CoreSocialBridge` / `PNC_ServerSemanticSocialInteractionCommandHandler_ApplySocialEvent` detects a non-trader visitor reaching `fedUp` / Strike 3 / `approval <= -20` (closing the current gap where PH visitors linger until `-35` enemy).
   - Routes through `ActorDeparture.ForceDepart(actorID, "social_walkaway", ctx)` -> plays angry `bad_mood` departure bark (plus optional 1-hop crew chime), bypasses grace hold, closes chat (via `PNC.ConversationScene.End` or DT client result / radio `*click*`), cancels active rendezvous/visit leases, stamps `reentryBlockedUntil = now + 6.0`, and pulls the **entire squad/caravan** away onto their next route.

### 5.4 Honest Next-Route Preview (`plannedNextSettlementID`)
When a roaming trader enters settlement cooldown in `DTCommon_TraderWorld_Journey.lua` (or lazily on first schedule resolve), pre-select and store `policy.plannedNextSettlementID` via `World.SelectDestination` (persisted in `DTCommon_TraderCodec.HOT_CA` and projected in `DTCommon_StorageSync`). When `AdvanceTrader` departs, it honors `policy.plannedNextSettlementID` (re-selecting only if disabled/invalid) and clears it on `BeginJourney`, guaranteeing spoken route announcements match actual world movement.

---

## 6. Conversation, UI, Dialogue Pools & Compiled NLP Architecture

### 6.1 Single Pipeline for Clicks & Free-Text Input
- **Fact Provider:** `ConvoFactsRegistry` registers `core.departure_schedule` (queries `ActorDeparture.ResolveSchedule` on authority or `ActorDepartureClient.GetCachedSnapshot` on pure MP client).
- **Fact Responder:** `TurnPipeline.RegisterFactResponder("core.departure_schedule", ...)` answers `WHEN_LEAVING` / `topic = "departure_schedule"` via `actor.departure.ask_reply` / `dt.trader.departure.ask_reply`, and routes `EXTEND_STAY`, `DISMISS_POLITE`, and `FORCE_LEAVE` actions through `ActorDepartureClient` -> `ActorDepartureServer`.
- **Core Topics & Dynamic Shortcuts (`CoreDepartureTopics.lua`):**
  - `core.ask_departure` (`QUESTION`, `topic = "departure_schedule"`) — nested in `dt.hub.trade_intel` (DT) and `semantic_hub.whats_up` (PH); auto-promotes to root landing with `band = "urgent"`, `variant = "warning"` ONLY when `stage == "packing_up"`.
  - `core.extend_stay` (`REQUEST`, `action = "EXTEND_STAY"`) — contextual chip when `canExtend == true` and (`stage == "packing_up"` or right after asking `core.ask_departure` or on `dt.rendezvous_departing_soon` incoming radio call).
  - `core.dismiss_polite` (`REQUEST`, `action = "DISMISS_POLITE"`) — visible on active rendezvous / invited visits when not hostile.
  - `core.force_leave` (`REQUEST`, `action = "FORCE_LEAVE"`) — free-text always supported; contextual chip surfaced cleanly under hostile/dismissal affordances on `player_turf` / `rendezvous` without cluttering friendly root menus.
- **Convo Opening Urgency:** Opening chat with an actor in `packing_up` selects `actor.departure.opening_urgent` / `dt.trader.departure.opening_urgent` instead of a generic idle greeting (`DTCommon_TraderConversation_Nodes.ResolveDefaultGreeting` & PH `PNC_ConversationDefinition_Builder` via `PNC_ConvoDepartureShortcuts`).

### 6.2 Pure-Data Dialogue Pools (Zero Inline Strings, EN + TL Parity)
- **Core (`psychopatzCore/Contents/mods/PsychopatzCore/common/media/lua/shared/PsychopatzCore/Dialogue/Social/actor_departure.lua` + `Dialogue/Text/TL/actor_departure_tl.lua`):**
  `actor.departure.winding_down`, `actor.departure.packing_up`, `actor.departure.rolling_out`, `actor.departure.weather_hold`, `actor.departure.ask_reply`, `actor.departure.extend_accept`, `actor.departure.extend_refuse`, `actor.departure.released_polite`, `actor.departure.forced_out`, `actor.departure.forced_out_weather`, `actor.departure.public_ground_refuse`, `actor.departure.bad_mood`, `actor.departure.crew_chime`, `actor.departure.opening_urgent`.
- **DynamicTrading (`DTCommon/common/media/lua/shared/DTCommon/Dialogue/Social/trader_departure.lua` + `Dialogue/Text/TL/trader_departure_tl.lua`):**
  Trader-specific overrides (`dt.trader.departure.*` + `dt.trader.rv_call_departing_soon`) referencing packs, cargo, highways, and deals.

### 6.3 Compiled NLP Datasets & Contrastive Eval Gate (`psychopatzCore/tools/nlp_datasets/`)
All 3 pure-data JSON packs compile via existing `compile_lexicon.py --all` and `compile_intent_dataset.py --all` (zero new compiler code; `compile_lexicon.py` auto-discovers `lexicons/*_en.json` and `lexicons/surface/*.json`; `compile_intent_dataset.py` auto-discovers `en/packs/*.json` -> `Definitions/Intents/Packs/LoadPacks_EN.lua`):
1. `en/packs/schedule_and_departure_en.json` (`owner: "PsychopatzCore"`): 4 agnostic Core intents (`core_ask_departure`, `core_extend_stay`, `core_dismiss_polite`, `core_force_leave`), carefully disjoint from `companion_intents.json` (`stay`/`camp`/`follow`/`retreat_flee`/`exit_vehicle`), `social_intents.json` (`DEESCALATE`/`plan_stay_or_go`/`survival_duration`), and `ProfanityPragmatics_Matchers.IsHostileDismissal`.
2. `lexicons/time_and_schedule_en.json`: Temporal anchors (`before dark`, `till morning`, `sundown`, `half an hour`), departure verbs (`rolling out`, `packing up`, `breaking camp`, `saddling up`), and politeness vs. eviction polarity markers.
3. `lexicons/surface/surface_departure_en.json`: Tone-locked compositional surface keys (`departure.*`) conditioned on `voiceRegister`, `profanityStyle`, `warmth`, and `feelingFamily` (`<= 3` `{lex.*}` tokens/line).
4. **Mandatory ~30-Case Contrastive Eval Slice (`tools/convo_sandbox/eval_suites/schedule_and_departure.json`, run via `convo_sandbox.py --eval-nlu --strict`):** Guards zero cross-contamination across `FORCE_LEAVE` vs. `DEESCALATE`/`FAREWELL` vs. `DISMISS_POLITE` vs. `RETURN_HOME`/`CAMP` vs. `STAY` vs. `RETREAT` vs. `EXIT_VEHICLE` vs. `HOSTILE_REMARK` (`IsHostileDismissal`) vs. `EXTEND_STAY` vs. `SURVIVAL_DURATION`.

---

## 7. File Touch & Modularity Plan (All New Modules `<= 350` LOC)

Because several legacy touch files are already above `350` LOC, **all new logic is isolated into cohesive new modules (`<= 350` LOC)** and edits to existing files `>= 320` LOC are strictly thin 3–20 line delegation hooks.

### 7.1 `psychopatzCore` (Phase 1)
- **New modules (each `<= 350` LOC):**
  - `42.23/media/lua/shared/PsychopatzCore/Actors/PsychopatzActorDeparture.lua`
  - `42.23/media/lua/shared/PsychopatzCore/Actors/PsychopatzActorDeparture_Format.lua`
  - `42.23/media/lua/shared/PsychopatzCore/Actors/PsychopatzActorDeparture_RendezvousProvider.lua`
  - `42.23/media/lua/shared/PsychopatzCore/ConvoEngine/Topics/CoreDepartureTopics.lua`
  - `42.23/media/lua/server/PsychopatzCore/Actors/PsychopatzActorDepartureServer.lua`
  - `42.23/media/lua/client/PsychopatzCore/Actors/PsychopatzActorDepartureClient.lua`
  - `common/media/lua/shared/PsychopatzCore/Dialogue/Social/actor_departure.lua` & `Text/TL/actor_departure_tl.lua`
  - `tools/nlp_datasets/en/packs/schedule_and_departure_en.json`, `lexicons/time_and_schedule_en.json`, `lexicons/surface/surface_departure_en.json` (+ compiled Lua outputs)
  - `tests/domains/actors/actor_departure_schedule_test.lua`
- **Targeted edits (existing LOC -> delta):**
  - `42.23/media/sandbox-options.txt` (`89` LOC -> `+20` LOC) & `42.23/media/lua/shared/Translate/{EN,TL}/Sandbox.json` (`21` LOC -> `+4` keys each)
  - `PsychopatzActorRendezvous.lua` (`579` LOC -> thin `+15` LOC: sandbox wait getter, `ExtendWait`, optional hold-check guard in `EvaluateExpiry`)
  - `PsychopatzSocialConsequences.lua` (`245` LOC -> `+4` LOC: `forced_out`, `forced_out_weather` in `EVENTS`)
  - `ConvoRuntimeReset.lua` (`96` LOC -> `+3` LOC: reset `ActorDeparture` RAM caches)
  - `tools/nlp_datasets/en/packs/negotiation_and_settlements_en.json` (`84` LOC -> `-2` lines moving schedule-timing examples out of `e7b_dt_caravan_schedule`)

### 7.2 `DynamicTrading` (Phase 2)
- **New modules (each `<= 350` LOC):**
  - `DTCommon/42.23/media/lua/shared/DTCommon/DTCommon_TraderDepartureProvider.lua` (`dt.trader_schedule` provider, weather hold, `dt.rendezvous_departing_soon` dispatch, unified `DTAbstract`/`DTLive` departure + `mobile.visit` sync)
  - `DTCommon/42.23/media/lua/client/DTCommon/Conversation/DTCommon_TraderConvoDeparture.lua` (urgent greeting hook, `dt.rendezvous_departing_soon` call choices, `packing_up` chip promotion, unified wrappers for `dt.trade_window`/`dt.delay_rendezvous`/`dt.cancel_rendezvous`)
  - `DTCommon/common/media/lua/shared/DTCommon/Dialogue/Social/trader_departure.lua` & `Text/TL/trader_departure_tl.lua`
  - `tests/domains/caravans_excursions/trader_departure_schedule_test.lua`
- **Targeted edits (existing LOC -> thin hooks only):**
  - `DTCommon_TraderWorld.lua` (`554` LOC -> `+12` LOC: sandbox cooldown helper, `plannedNextSettlementID` honor in `AdvanceTrader`, delegate `HandleSocialEscalation` `walk_away` to `ActorDeparture.ForceDepart`)
  - `DTCommon_TraderWorld_Journey.lua` (`398` LOC -> `+10` LOC: pre-select `plannedNextSettlementID` on `Arrive`, clear on `BeginJourney`)
  - `DTCommon_TraderWorldRuntime.lua` (`183` LOC -> `+22` LOC: `0.05h` `EvaluateDepartureCadence` pass inside existing `onTick`)
  - `DTCommon_StorageSync.lua` (`354` LOC -> `+3` LOC: project `cooldownUntil`, `plannedNextSettlementID`) & `DTCommon_TraderCodec.lua` (`177` LOC -> `+1` line: `plannedNextSettlementID` in `HOT_CA`)
  - `DTCommon_IncomingCalls.lua` (`105` LOC -> `+12` LOC: register `dt.rendezvous_departing_soon`)
  - `DTCommon_TraderConversation_Nodes.lua` (`604` LOC -> `+8` LOC: delegate `packing_up` greeting & `dt.rendezvous_departing_soon` override to `DTCommon_TraderConvoDeparture`)
  - `DTCommon_TraderConvoChoices.lua` (`550` LOC -> `+6` LOC: delegate `packing_up` / `extend` / `dismiss` landing choices to `DTCommon_TraderConvoDeparture`)
  - `Travel.lua` (`558` LOC -> net reduction: delegate `dt.trade_window`, `dt.delay_rendezvous`, `dt.cancel_rendezvous` to Core `ActorDeparture`), `DTCommon_TraderConvoTopics_Commerce.lua` (`332` LOC -> net reduction: retire client-side `waitUntilHours` mutation & broken `departAt` stub), `DTFactProviders.lua` (`132` LOC -> `+4` LOC: route `CANCEL_RENDEZVOUS` alias cleanly), `tools/nlp_datasets/en/trader_intents.json` (remove duplicate `dt_delay_rendezvous`, `dt_cancel_rendezvous`, `dt_trade_cutoff_ask` examples folded into Core)
  - `DTLive_TraderWorldProvider.lua` (`687` LOC -> `+15` LOC: register `isConversationHeld` checking PH `conversationLease` & clear `mobile.visit` cleanly on forced departure)

### 7.3 `ProjectHoomans` (Phase 3)
- **New modules (each `<= 350` LOC):**
  - `42.23/media/lua/server/PNC/World/PNC_ActorDepartureBridge.lua` (`ph.ambient_visit` & `ph.settlement_visit` providers, proximity-safe `RegisterBarkEmitter` over `SpeechTransport`/`DialogueBeats`, `6h` re-entry block cache, `TryStormOutVisitor`, `ResolvePerimeterPoint` ejection)
  - `42.23/media/lua/shared/PNC/ConvoEngine/Topics/PNC_ConvoDepartureShortcuts.lua` (`semantic_hub.whats_up` wiring, `packing_up` landing promotion, urgent opening helper)
  - `tests/domains/world_simulation/actor_departure_and_stormout_test.lua`
- **Targeted edits (existing LOC -> thin hooks only):**
  - `PNC_AmbientVisitService_Core.lua` (`560` LOC -> `+5` LOC: widen `MAX_DURATION_HOURS = 48`, read `ActorStopDurationHours` default)
  - `PNC_AmbientVisitService_Invitation.lua` (`145` LOC -> `+6` LOC: check `PNC_ActorDepartureBridge.IsReentryBlocked`)
  - `PNC_AmbientVisitService.lua` (`324` LOC -> `+6` LOC: call `ActorDeparture.TickActor` inside existing `Pump`)
  - `PNC_MobileSettlementVisitService_Arrival.lua` (`229` LOC -> `+10` LOC: scale `expiresAt` from `ActorStopDurationHours` — 1x for commercial/DT visits, `clamp(val * 2.5, 2.0, 48.0)` for non-trader visits)
  - `PNC_MobileSettlementVisitService_Core.lua` (`403` LOC -> `+6` LOC: check 6h re-entry block in `IsSettlementVisitEligible`)
  - `PNC_MobileSettlementVisitService.lua` (`230` LOC -> `+8` LOC: evaluate `ActorDeparture.TickActor` in existing `ExpireVisits` loop for non-DT active visits)
  - `PNC_CoreSocialBridge.lua` (`398` LOC -> `+10` LOC: call `PNC_ActorDepartureBridge.TryStormOutVisitor` when `fedUp` / `approval <= -20` / Strike 3)
  - `PNC_ServerSemanticSocialInteractionCommandHandler_ApplySocialEvent.lua` (`347` LOC -> `+6` LOC: call `TryStormOutVisitor` on cutoff / Strike-3 threshold)
  - `Suggestions_Build_Sources.lua` (`434` LOC -> `+5` LOC: append `PNC_ConvoDepartureShortcuts` candidates) & `PNC_ConversationDefinition_Builder.lua` (`491` LOC -> `+5` LOC: apply `packing_up` opening hook)

---

## 8. Performance, Memory & MP Invariants
- **Zero new `OnTick` loops:** Stage checks run lazily inside existing `DTCommon_TraderWorldRuntime.onTick` (`0.05h` cadence), `PNC_AmbientVisitService.Pump` (`2/60h` cadence), and `PNC_MobileSettlementVisitService.ExpireVisits` / `MobileGroupDirector` pumps.
- **Zero ModStorage bloat:** Stage dedup, weather-hold flags, 6h re-entry blocks, and 1-time extension counts live in bounded RAM `PC_RingCache` tables (`0` new ModStorage schemas; full reset via `ConvoRuntimeReset.Register` -> `StoreManager.registerUnmountCallback`).
- **Proximity-safe barks:** `RegisterBarkEmitter` delegates to `PNC_SemanticSpeechTransport.Deliver` / `DialogueBeats` (live MP `canHear` + `SceneLock` arbitration) and `PsychopatzSocialFlavorClient.Enqueue` (abstract/local), guaranteeing distant actors never spam local overhead speech.
- **Dual-mode & MP parity:** `DynamicTrading` runs identically under `--profile dt_standalone` (`PNC == nil`) and `--profile dt_expanded`, and pure MP clients read replicated schedule snapshots via `ActorDepartureClient` + `DTCommon_StorageSync`.
- **Boy-Scout modularity:** Every new Lua file is `<= 350` LOC, Kahlua2-clean (`pz_verify.py --kahlua --severity WARNING` = `0` issues), zero bare `table.sort`, zero inline spoken strings.
