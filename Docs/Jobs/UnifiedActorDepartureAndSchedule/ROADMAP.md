# Unified Actor Departure, Schedule Cadence & Force-Leave — Roadmap

## Goal
Deliver a single, actor-agnostic, sandbox-configurable departure cadence, schedule Q&A, one-time hold extension, polite dismissal, player force-leave (with grounded social/weather/turf consequences), and 3-strike bad-mood storm-out system across **`psychopatzCore`**, **`DynamicTrading`** (`DTCommon`, `DTAbstract`, `DTLive`), and **`ProjectHoomans`** — with **zero split systems**, **EN + TL dialogue parity**, **MP client snapshot parity**, and **compiled NLU datasets + contrastive eval gates**.

## Why
Currently, summoned traders, parked roaming traders, visiting non-trader squads, invited guests, and shelter groups all run silent independent timers (`waitUntilHours`, `cooldownUntil`, `lease.expiresAt`, `mobile.visit.expiresAt`) and abruptly walk off without warning. Phase 0 discovery also uncovered a live dual-timer conflict in `DTLive` (`12h` `mobile.visit.expiresAt` blocking `4h` `cooldownUntil` departure), client-only unguarded timer mutation in `DTCommon_TraderConvoTopics_Commerce.DelayRendezvousResponse`, broken `TradeWindowResponse` field reads (`ca.departAt`), missing MP schedule projection, and non-trader PH visitors lingering after Strike 3 (`-20`) until enemy (`-35`).

## Current Verified Baseline (2026-12-31)
| Repository | Branch | HEAD | Worktree |
| :--- | :--- | :--- | :--- |
| `psychopatzCore` | `main` | `4138e50b` | `ahead 8`; only untracked `Docs/Jobs/UnifiedActorDepartureAndSchedule/` |
| `ProjectHoomans` | `main` | `c69a8dc08` | Clean |
| `DynamicTrading` | `main` | `89e12140` | Clean (`ahead 8`) |

## Scope (Mandatory)
- **Phase 0 (COMPLETE — STOP GATE FOR USER APPROVAL):** Deep read-only codebase discovery, split-system audit, LOC health check, and plan polish across all 3 repos (**zero production edits**).
- **Phase 1:** `psychopatzCore` sandbox options (`sandbox-options.txt` + Build 42 `Sandbox.json` EN/TL), `ActorDeparture` engine + server/client transport + MP snapshot cache, `core.rendezvous` & `core.group_journey` providers, `ActorRendezvous` convo-hold guard + `ExtendWait`, `SocialConsequences` eviction events, `CoreDepartureTopics` (`ConvoFactsRegistry`, `TurnPipeline_Facts`, `TopicRegistry`), EN/TL `actor_departure` pools, and 3 compiled NLP packs (plus splitting 2 schedule-timing utterances out of `e7b_dt_caravan_schedule`).
- **Phase 2:** `DynamicTrading` (`DTCommon`, `DTAbstract`, `DTLive`) `DTCommon_TraderDepartureProvider`, `plannedNextSettlementID` (with `TraderCodec` + `StorageSync` projection), `Runtime.EvaluateDepartureCadence` (`0.05h` pass inside existing `onTick`), `DTLive` `isConversationHeld` + `mobile.visit` sync, `dt.rendezvous_departing_soon` radio call, Strike-3 storm-out delegation, `DTCommon_TraderConvoDeparture` hub/urgent-opening helper, retirement/unification of `dt.trade_window`/`dt.delay_rendezvous`/`dt.cancel_rendezvous`, and EN/TL `trader_departure` pools.
- **Phase 3:** `ProjectHoomans` `PNC_ActorDepartureBridge` (`ph.ambient_visit` & `ph.settlement_visit` skipping `dynamicTrading` factions, proximity-safe `RegisterBarkEmitter` over `SpeechTransport`/`DialogueBeats`, `6h` re-entry gate, `ResolvePerimeterPoint` base ejection, unified `TryStormOutVisitor` wired from both `PNC_CoreSocialBridge` and `ApplySocialEvent`), `MAX_DURATION_HOURS = 48` + sandbox duration scaling, and `PNC_ConvoDepartureShortcuts` (`semantic_hub.whats_up` + `packing_up` promotion & urgent opening).
- **Phase 4:** 30+ case contrastive NLU eval suite (`schedule_and_departure.json`), multi-repo Lua 5.1 regression tests, Kahlua2 lint (`0` warnings), full `convo_sandbox` gates, and dependency-ordered local commits.

## Non-Goals
- Do NOT introduce new ModStorage schemas or shadow clocks alongside existing timers.
- Do NOT ring the player's radio for random passing/untracked traders (radio final-warning call is strictly for active summoned rendezvous).
- Do NOT allow force-leave to evict permanent residents, recruited colonists (`PNC_ColonistDepartureService` / `ph.root.disband` remains separate), or strangers standing on public settlement roads.
- Do NOT steal tested `ProfanityPragmatics_Matchers.IsHostileDismissal` insults (`"fuck off"`, `"nobody likes you"`, etc.) or `companion_intents.json` companion orders (`"stay here"`, `"go home"`, `"lets get out of here"`).
- Do NOT push to remotes, publish Workshop builds, or launch native Project Zomboid.

## Architecture Constraints
See `psychopatzCore/Docs/Jobs/UnifiedActorDepartureAndSchedule/ARCHITECTURE.md` (includes verified file:line findings, Split-System & Overlap Disposition Table, and File Touch & Modularity Plan).

---

## Phases

### Phase 0 — Deep Discovery, Split-System Audit & Plan Polish (**COMPLETE — AWAITING USER APPROVAL**)
- **Status:** **DONE (Read-Only Verified 2026-12-31).** Zero production files modified.
- **Completed Audits:**
  1. Verified live Git baselines across all 3 repos and confirmed `DynamicTrading` active 3-mod layout (`DTCommon`, `DTAbstract`, `DTLive`).
  2. Audited every existing timer across Core (`PsychopatzActorRendezvous`, `PsychopatzSurvivorWorldGroupJourney`, `PsychopatzDestinationDirector`, `PsychopatzMapTracking`, `ConvoRuntimeReset`), DT (`DTCommon_TraderWorld*`, `DTCommon_TraderWorldRuntime`, `DTAbstract_TraderWorldProvider*`, `DTLive_TraderWorldProvider`, `DTLive_SettlementVisit`, `DTLive_ResidentExcursion`), and PH (`PNC_AmbientVisitService*`, `PNC_MobileSettlementVisitService*`, `PNC_MobileGroupDirector_Departures`, `PNC_CommercialMobilityService`, `PNC_AbstractTraversal_Arrival`, `PNC_WorldDirector`, `PNC_ColonistDepartureService*`).
  3. Audited every delay/cancel/dismiss/kick-out/Strike-3 seam (`Travel.lua`, `DTCommon_TraderConvoTopics_Commerce.lua`, `DTCommon_TraderDemeanor.lua`, `DTFactProviders.lua`, `PNC_CoreSocialBridge.lua`, `ApplySocialEvent.lua`, `PsychopatzActorSocialServer.lua`, `ProfanityPragmatics*.lua`, `RootChoices_CompanionSpecs.lua`).
  4. Audited conversation, hub, incoming radio call, speech transport, and MP replication seams (`ConvoFactsRegistry`, `TurnPipeline_Facts`, `TopicRegistry_Shortcuts*`, `DialogueFlow.ResolveUtilityOutcome`, `DTCommon_IncomingCalls`, `DTCommon_TraderConversation_Nodes`, `DTCommon_TraderConvoChoices`, `DTCommon_StorageSync`, `DTCommon_TraderCodec`, `PNC_SemanticSpeechTransport`, `PNC_ConversationScene_Lease`, `Suggestions_Build_Sources`, `PNC_ConversationDefinition_Builder`).
  5. Audited Build 42 `Sandbox.json` EN/TL paths, `compile_lexicon.py` / `compile_intent_dataset.py` auto-discovery rules, cross-repo NLP intent collisions, and exact LOC of all 49 candidate files.
- **Exit Condition (HARD STOP):** Docs updated cleanly; **STOP and wait for explicit user approval** before starting Phase 1.

---

### Phase 1 — `psychopatzCore` Agnostic Departure Engine, Sandbox, Dialogue Pools & NLP Packs
- **Purpose:** Build the reusable Core departure mechanism, sandbox sliders, MP transport & snapshot seam, ConvoEngine integration, EN/TL pools, and compiled NLP datasets.
- **Dependencies:** User approval of Phase 0 revised plan.
- **Responsibilities:**
  - Add `PsychopatzCore.RendezvousWaitHours` (`0.5–24.0`, default `3.0`) and `PsychopatzCore.ActorStopDurationHours` (`1.0–48.0`, default `4.0`) to `42.23/media/sandbox-options.txt` + `42.23/media/lua/shared/Translate/{EN,TL}/Sandbox.json`.
  - Implement 6 cohesive Core modules (each `<= 350` LOC): `PsychopatzActorDeparture.lua` (backed by `PC_Registry` + `PC_RingCache`), `PsychopatzActorDeparture_Format.lua`, `PsychopatzActorDeparture_RendezvousProvider.lua` (`core.rendezvous` + `core.group_journey`), `CoreDepartureTopics.lua`, `PsychopatzActorDepartureServer.lua`, and `PsychopatzActorDepartureClient.lua`, wired into `ConvoRuntimeReset`.
  - Add thin hooks in `PsychopatzActorRendezvous.lua` (sandbox wait getter, `ExtendWait` 1x cap, convo/trade hold guard in `EvaluateExpiry`) and add `forced_out` / `forced_out_weather` to `PsychopatzSocialConsequences.lua`.
  - Author pure-data `actor_departure.lua` (EN) + `actor_departure_tl.lua` (TL overlay).
  - Author and compile `schedule_and_departure_en.json`, `time_and_schedule_en.json`, and `surface_departure_en.json` via `compile_lexicon.py --all` and `compile_intent_dataset.py --all`, and move the 2 timing utterances out of `negotiation_and_settlements_en.json` (`e7b_dt_caravan_schedule`) into `core_ask_departure`.
- **Acceptance Gates:** `compile_lexicon.py --all --check`, `compile_intent_dataset.py --all --check`, Core Lua departure/sandbox/cadence/hold/MP-snapshot tests green (`0.5h` collapse, `1.0h`, `3.0h`), `pz_verify --kahlua --severity WARNING` = `0`.

### Phase 2 — `DynamicTrading` Adoption (`DTCommon`, `DTAbstract`, `DTLive`)
- **Purpose:** Plug roaming & summoned traders cleanly into Core `ActorDeparture` across both standalone (`DTAbstract`) and expanded (`DTLive`) modes, resolving the `DTLive` `mobile.visit` conflict and retiring split client mutations.
- **Dependencies:** Phase 1 complete.
- **Responsibilities:**
  - Read `ActorStopDurationHours` for settlement cooldown; lazily pre-select, persist (`TraderCodec.HOT_CA`), replicate (`StorageSync`), and honor `policy.plannedNextSettlementID`.
  - Implement `DTCommon_TraderDepartureProvider.lua` (`<= 350` LOC) registering `dt.trader_schedule` (resolve/extend/depart, resident detection, `DTLive` `mobile.visit` sync/clear, weather hold, active-trade & convo-hold awareness) and wire `Runtime.EvaluateDepartureCadence` (`0.05h`) inside existing `DTCommon_TraderWorldRuntime.onTick`.
  - Add `DTLive_TraderWorldProvider.isConversationHeld` (checking PH `conversationLease`) so `DTLive` matches `DTAbstract` grace-hold parity.
  - Register `dt.rendezvous_departing_soon` in `DTCommon_IncomingCalls.lua` (summoned rendezvous `packing_up` only) and implement `DTCommon_TraderConvoDeparture.lua` (`<= 350` LOC) for incoming call quick replies (`[On my way]`, `[Wait a bit longer]`, `[Call it off]`), urgent opening override, and `packing_up` landing promotion.
  - Route `DTCommon_TraderWorld.HandleSocialEscalation` (`walk_away`) through `ActorDeparture.ForceDepart(..., "social_walkaway")` (whole-caravan cohesion, zero double-bark with `rendezvous_wasted`, `"auto_rendezvous"` pin cleanup).
  - Retire unsafe client-side `DelayRendezvousResponse` mutation & broken `TradeWindowResponse` stub by delegating `dt.trade_window`, `dt.delay_rendezvous`, `dt.cancel_rendezvous` to Core `ActorDeparture` and removing duplicate utterances from `trader_intents.json` (recompile `IntentDataset_EN.lua`).
  - Author pure-data `trader_departure.lua` (EN) + `trader_departure_tl.lua` (TL overlay).
- **Acceptance Gates:** `DynamicTrading` tests green under BOTH `--profile dt_standalone` and `--profile dt_expanded`, `pz_verify --kahlua --severity WARNING` = `0`.

### Phase 3 — `ProjectHoomans` Non-Trader Adoption
- **Purpose:** Plug non-trader visitors, invited guests, and rain/night shelter groups into the exact same Core `ActorDeparture` pipeline and close the Strike-3 non-trader storm-out gap across both PH social entry points.
- **Dependencies:** Phase 1 complete (Phase 2 recommended first so `DTLive` + PH commercial visit alignment is validated end-to-end).
- **Responsibilities:**
  - Widen `PNC_AmbientVisitService_Core.MAX_DURATION_HOURS` to `48` and read `ActorStopDurationHours` in `AmbientVisitService` (1x) and `MobileSettlementVisitService_Arrival` (1x for commercial/DT visits, `clamp(val * 2.5, 2.0, 48.0)` for non-trader mobile visits).
  - Implement `PNC_ActorDepartureBridge.lua` (`<= 350` LOC): register `ph.ambient_visit` (priority 50) & `ph.settlement_visit` (priority 40, skipping `faction.tags.dynamicTrading == true`), register proximity-safe `RegisterBarkEmitter` over `PNC_SemanticSpeechTransport.Deliver` / `DialogueBeats`, manage bounded RAM `6h` re-entry blocks, eject invited base visitors outside base perimeter via `AmbientVisitService.ResolvePerimeterPoint`, and expose `TryStormOutVisitor`.
  - Wire thin `ActorDeparture.TickActor` hooks inside existing `AmbientVisitService.Pump` and `MobileSettlementVisitService.ExpireVisits`, and wire `6h` re-entry gate in `AmbientVisitService.Invite` and `MobileSettlementVisitService.IsSettlementVisitEligible`.
  - Wire `TryStormOutVisitor` into both `PNC_CoreSocialBridge.OnCoreSocialActApplied` and `PNC_ServerSemanticSocialInteractionCommandHandler_ApplySocialEvent` on Strike-3 / `fedUp` / `approval <= -20` (closing conversation via `PNC.ConversationScene.End`, strictly respecting recruited-colonist/resident immunity).
  - Implement `PNC_ConvoDepartureShortcuts.lua` (`<= 350` LOC) and wire thin hooks in `Suggestions_Build_Sources.lua` & `PNC_ConversationDefinition_Builder.lua` for `semantic_hub.whats_up`, `packing_up` landing promotion, and urgent opening greeting.
- **Acceptance Gates:** ProjectHoomans departure/visit/storm-out/perimeter-ejection tests green, `mp_server_file_guard` green, `pz_verify --kahlua --severity WARNING` = `0`.

### Phase 4 — Contrastive Eval Gate, Full 3-Repo Verification & Local Commits
- **Purpose:** Prove zero regressions, zero NLU misclassifications on dangerous `FORCE_LEAVE` / companion / de-escalation / profanity boundaries, and full SP/MP & `DT_STANDALONE`/`DT_EXPANDED` parity.
- **Dependencies:** Phases 1–3 complete.
- **Responsibilities:**
  - Add 30+ case contrastive NLU eval suite (`tools/convo_sandbox/eval_suites/schedule_and_departure.json`) covering `FORCE_LEAVE` vs. `DEESCALATE`/`FAREWELL` vs. `DISMISS_POLITE` vs. `RETURN_HOME`/`CAMP` vs. `STAY` vs. `RETREAT` vs. `EXIT_VEHICLE` vs. `HOSTILE_REMARK` vs. `EXTEND_STAY` vs. `SURVIVAL_DURATION`, and verify `100%` pass, `0` OOD FP, `0` strict audit findings.
  - Run full verification suites across `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading` (`--rebuild-manifest`, domain suites, Tier-0, `--ci-full`, `pz_verify --kahlua --severity WARNING`, `git diff --check`).
  - Update `PROGRESS.md` to `READY FOR USER LIVE TEST` and commit locally on `main` in strict dependency order (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`).
- **Exit Condition:** All 3 worktrees clean on `main`, every gate green with recorded evidence.
