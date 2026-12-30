# Unified World Events — Phased Execution Roadmap

Execute sequentially as a single agent in strict dependency order (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading` -> Verification & Local Commits). Preserve all unrelated dirty files untouched.

---

## Phase 1 — `psychopatzCore`: 7 Primitives, Sandbox Dial, Starter Pack & Unified Right-Click GUI
1. **Sandbox & Translations (`EN` + `TL`):**
   - Add `PsychopatzCore.WorldEventFrequency` (`1=Off .. 5=Chaotic`, default `3=Standard`) and `PsychopatzCore.WorldEventVisibility` (`1=KnownRegional [default]`, `2=DiscoveredOnly`, `3=All`) to `42.23/media/sandbox-options.txt` and both `42.23` & `common` `Translate/{EN,TL}/Sandbox.json`.
2. **Build the 6 Core Simulation Primitives (`<= 300 LOC` each, Kahlua2-safe):**
   - `PsychopatzEventArchetypeRegistry.lua` (`PC_Registry` store, `:Register` / `:Extend`, O(1) trigger indices, `ValidateAll`, `ResolvePresentation`)
   - `PsychopatzEventConditionEvaluator.lua` (stateless predicate DSL + `RegisterPredicate`)
   - `PsychopatzEventTriggerIndex.lua` (hooks `EntityWealth.OnPressureChanged`, `VanillaEventObserver`, `SettlementOps`, `market_stress`, `RecordDelivery`)
   - `PsychopatzEventBudgetScheduler.lua` (frequency dial, caps, cooldowns, symmetric mutual exclusion, player-base guard, bounded hourly storyteller cursor `<= 2` scopes/h)
   - `PsychopatzEventLifecycleEngine.lua` (`Start`, `RecordProgress`, `AdvanceStage`, `Resolve`, `TickLifecycle`, `resourceShocks`, spatial `SurvivorWorld.Events` + `MapEventTypes` mirror & cleanup, `rootEventID` loop guard)
   - `PsychopatzEventConsequenceBridge.lua` (`RegisterConsumer`, Core resource shocks + `WorldKnowledge` facts, `StoreManager.registerUnmountCallback` cache flush)
   - Wire into `PC_SharedComposition.lua` / `PsychopatzCore.WorldEvents` facade & auto-discover inside `PsychopatzWorldEventDebugTriggers`.
3. **Author Starter Pack of 10 Self-Registering Core Events:**
   - `common/media/lua/shared/PsychopatzCore/Definitions/WorldEvents/`: `FoodCrisis.lua`, `AgriculturalSurplus.lua`, `WaterCrisis.lua`, `MedicalOutbreak.lua`, `PostRaidStrain.lua`, `BanditTargeting.lua`, `TradeDisruption.lua`, `WinterFreeze.lua`, `TradeBoom.lua`, `ReliefRecovery.lua`.
4. **Build Primitive 7 — Revision-Cached Sync & Unified Right-Click GUI:**
   - `PsychopatzWorldEventsSync.lua` (O(1) revision-cached SP/MP snapshot + `RegisterDetailProvider` slots + visibility filter)
   - `PsychopatzWorldEventsWindow.lua` (`PsychopatzWindow` 3-tab UI: `ACTIVE`, `WORLD PULSE`, `HISTORY`, category filters, progress bar, `Pin on Map`, pluggable Core/PH/DT impact sections)
   - `PsychopatzWorldEventsContextMenu.lua` (right-click world menu + World Map right-click `World Events (N)` entry, zero debug gate)
5. **Phase 1 Verification Gate:**
   - New suite `tests/domains/world_survivors/world_event_primitives_test.lua` covering all 7 primitives (registry validation, `:Extend()`, condition DSL, reactive triggers, multi-stage escalation, `RecordProgress` resolution + follow-up chain, spatial mirror + cleanup, loop guard, player-base immunity, frequency dial, revision-cached sync snapshot, unmount cache reset).
   - Run `pz_verify.py --kahlua --severity WARNING` (`0` issues), `b42_signature_guard.py`, `run_tests.py --rebuild-manifest`, and affected + full Core suites.

---

## Phase 2 — `ProjectHoomans`: `"ph.director"` Consumer, Catalog Migration & UI Detail Provider
1. **Migrate Hardcoded Catalog -> Self-Registering `:Extend()` Definitions:**
   - Create `ProjectHoomans/common/media/lua/shared/PNC/Definitions/WorldEvents/` files extending Core's 10 starter archetypes with `extensions["ph.director"]` (demeanor axes, raid bias, scavenge POI bias, physical scene materializer specs).
2. **Refactor `PNC_ScopedWorldEventDirector.lua` & `_Eval.lua`:**
   - Retire inline `Director.CATALOG` and duplicate bucket rolling; register PH as `"ph.director"` consumer on `Core.EventConsequenceBridge`.
   - Keep PH-owned responsibilities cleanly: demeanor projection (`ComputeDemeanorBias`), raid frequency weighting (`rich_target` + `unfortified` -> Looter scorer), physical scene resolution (`RecordProgress("clear_scene", 1)` when player clears a materialized ambush/roadblock), and NPC gossip/dialogue beat lookup.
3. **Register PH UI Detail Provider:**
   - Register `"ph.director"` provider with `Core.WorldEventsUI.RegisterDetailProvider` to render `"Settlement & Roads"` (mood/demeanor shifts, raid threat, physical scene status) inside the Unified Events GUI.
4. **Phase 2 Verification Gate:**
   - New/updated PH tests verifying zero double-firing between Core & PH, demeanor projection via `:Extend()`, `clear_scene` resolving Core spatial events, player-base immunity, and PH detail provider output.
   - Run `pz_verify.py --kahlua --severity WARNING`, `run_tests.py --rebuild-manifest`, tier 0, and affected PH domains.

---

## Phase 3 — `DynamicTrading`: `"dt.market"` Consumer, Micro<->Macro Intertwining & UI Detail Provider
1. **Self-Registering `:Extend()` Market Definitions:**
   - Create `DTCommon/common/media/lua/shared/DTCommon/Definitions/WorldEvents/` files extending Core's 10 starter archetypes with `extensions["dt.market"]` (category/subcategory modifiers, `wanted`/`wantedBonus`, `caravanRoutingBias` preferred archetypes).
2. **Upgrade `DTCommon_CoreWorldEventProjection.lua` & `_Modifiers.lua`:**
   - Register `"dt.market"` consumer on `Core.EventConsequenceBridge`.
   - Read `def.extensions["dt.market"].modifiers` directly in O(1); retire manual event-type `if/elseif` branches while preserving concise generic `EFFECT_SPECS` fallback for 3rd-party events.
   - Wire `caravanRoutingBias` lightly into `CaravanEntry.lua` / `CommercialRouting` so specialist caravans naturally converge on towns facing matching crises.
3. **Bi-Directional Micro <-> Macro Intertwining:**
   - In `DTCommon_MarketEventProducer.lua`: sustained `category_surplus` / `item_glut` gently tops up the settlement's matching Core 6-resource bucket via `ClassifyResourceBucket` -> `ResourceUpkeep`; persistent `category_shortage` emits `Core.EventTriggerIndex.EvaluateSignal("market_stress", bucket, ctx)` (strictly guarded by `originKind` / `rootEventID` so zero loops occur).
   - In `DTCommon_TraderService_Settlement.lua` & `DTCommon_SettlementExchange.lua`: player and caravan trade deliveries call `Core.EventTriggerIndex.RecordDelivery(settlementID, bucket, qty, actorInfo)` so trading actively progresses & resolves matching Core crises!
   - Surface cash-low barter cue in Trade Window when `CaravanWealth.NeedsLiquidity(record)` is true.
4. **Register DT UI Detail Provider:**
   - Register `"dt.market"` provider with `Core.WorldEventsUI.RegisterDetailProvider` to render `"Market & Trade"` (price multipliers, Wanted Orders, favored caravan archetypes, and active local `dt-market:*` item gluts/shortages) inside the Unified Events GUI & `WORLD PULSE` tab.
5. **Phase 3 Verification Gate:**
   - Pass both `--profile dt_standalone` (`PNC == nil`) and `--profile dt_expanded`, proving DT standalone runs full Core World Events + Unified GUI + micro/macro intertwining cleanly.

---

## Phase 4 — 90-Day Intertwined Event Simulation, 3-Repo Gates & Dependency-Ordered Commits
1. **90-Day Headless Event & Economy Stress Sim (`< 1.0s`):**
   - Proves: reactive triggers (`dehydrated` -> `water_crisis`), multi-stage escalation, player/caravan bucket delivery -> `RecordProgress` -> early `Resolve` -> `relief_recovery` follow-up, micro `category_shortage` -> macro escalation with **0 infinite feedback loops**, `WorldEventFrequency` (`Off`/`Standard`/`Chaotic`) pacing bounds, and player-base immunity.
2. **Full 3-Repo Gate:**
   - `run_tests.py --rebuild-manifest` + `--suite all` across `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading` (`dt_standalone` + `dt_expanded`), `pz_verify.py --kahlua --severity WARNING` (`0` issues), `b42_signature_guard.py`, `git diff --check`.
3. **Update `PROGRESS.md` -> `READY FOR USER LIVE TEST` & Commit Locally on `main`:**
   - Commit exact job-owned paths only in strict dependency order: `psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`.
