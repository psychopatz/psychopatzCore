# Unified World Events — Primitives-First Architecture

## 1. Design Goals & Non-Negotiables
Build a **single, self-registering, primitives-first World Events architecture** in `PsychopatzCore` that serves **Project Hoomans (`PH`)**, **Dynamic Trading (`DT`)**, **DT Standalone (`PNC == nil`)**, **PH Standalone (`DT == nil`)**, **Expanded (`Core + PH + DT`)**, and **future 3rd-party Event Addon mods** with zero split catalogs, zero `OnTick` polling, and zero infinite feedback loops.

### Strict Architectural Invariants
1. **Single Authoritative Event Truth:** `PsychopatzCore.ScopedWorldEvents` remains the sole persisted active/history ledger. Active lifecycle state (`archetypeID`, `stage`, `progress`, `originKind`, `rootEventID`) is stored compactly inside the event record's `metadata` / normalized fields (zero parallel save stores, `< 3 KB` total at `MAX_ACTIVE_EVENTS = 32`).
2. **Self-Registering 1-File-Per-Event Pattern:** Mirrors `Actors.Archetypes` and `FactionProfiles`. Core owns base world-event archetypes in `common/.../Definitions/WorldEvents/*.lua`; PH, DT, and 3rd-party mods attach domain behavior via `:Extend(id, { extensions = { ["ph.director"] = ..., ["dt.market"] = ... } })` or register addon events via `:Register(...)`.
3. **Bi-Directional Intertwining with Built-In Loop Guard:**
   - **Macro -> Settlement & Market:** Active Core world events drive ongoing `EFFECT_SPECS` (drain, yields, morale, recruitment, raid frequency), optional one-shot `resourceShocks` (via Core `ResourceUpkeep`), PH demeanor/raids/physical scenes, and DT market prices/Wanted Orders/caravan routing.
   - **Micro Market -> Settlement & Macro Escalation:** DT's item-granular `ItemFlow` events (`item_glut`, `item_shortage`, `category_shortage` in `DTCommon.MarketEventRegistry`) gently feed matching Core 6-resource settlement buckets via `MarketSenseGateway.ClassifyResourceBucket` and signal Core's `TriggerIndex` (`market_stress:<bucket>`) when persistent — while stamping `originKind` + `rootEventID` so a projected macro event can **never** echo back into Core.
   - **Cross-Mod Interactive Resolution:** Players and AI caravans can progress and resolve the *same* canonical Core event from either mod (DT trade bucket delivery -> `RecordProgress("deliver:<bucket>", qty)`, PH clearing a physical roadblock/ambush -> `RecordProgress("clear_scene", 1)`).
4. **Player-Base Immunity:** Negative crisis/drain/resource-shock events targeting `scope = "settlement"` automatically skip `SettlementOps.IsPlayerOwned(entity)` unless an archetype explicitly declares `allowPlayerBase = true` (e.g. positive `trade_boom` or perimeter `bandit_scouting` warning).
5. **Zero `OnTick` Polling & O(1) Reads:** All reactive triggers fire on dirty state transitions; storyteller rolls run on a bounded hourly cursor (`<= 2` scopes/hour); effect queries read `ScopedWorldEvents.AggregateEffects` (O(1) revision + time-window cached); GUI snapshots build lazily on revision change (`0` cost when closed).
6. **Kahlua2 & Modularity Discipline:** Every primitive module `<= 300 LOC`, Lua 5.1 safe, `PC_Util.sort` with static comparators (zero bare `table.sort`), zero `next()`, `WorldAgeHours` clocks, and Core `StoreManager.registerUnmountCallback` cache resets.

---

## 2. Reused Existing Core Foundations (Do Not Duplicate)
- `PsychopatzCore/Collections/PC_Registry.lua` — deterministic sorted registry backing `ArchetypeRegistry`.
- `PsychopatzCore/Events/PC_EventBus.lua` — synchronous lifecycle event broadcast (`world_event.*`).
- `PsychopatzCore/WorldEvents/PsychopatzScopedWorldEvents.lua` + `_Query.lua` + `_Normalize.lua` — persisted ledger, 14 `EFFECT_SPECS`, O(1) cached `AggregateEffects`, history ring.
- `PsychopatzCore/WorldEvents/PsychopatzWorldEventLocation.lua` — region / local-area / zone resolution.
- `PsychopatzCore/WorldEvents/PsychopatzPZWorldEventAdapter*.lua` + `PsychopatzVanillaEventObserver.lua` — vanilla power/water shutoff, weather, season, helicopter, fire, alarm intake.
- `PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldEvents.lua` + `EventMaterializer.lua` + `PsychopatzMapEventTypes.lua` — spatial `x,y,z` map pins, radio hails, and on-approach physical scene spawning & cleanup.
- `PsychopatzCore/World/SurvivorWorld/PsychopatzEntityWealth.lua` (`OnPressureChanged`) & `PsychopatzSurvivorWorldResourceUpkeep.lua` (6 canonical buckets).

---

## 3. The 7 Core Event Primitives (`PsychopatzCore`)

```text
  Sensors (EntityWealth / VanillaObserver / SettlementOps / DT Trade & Micro Market)
       │  (dirty-only signals, O(1) indexed)
       ▼
  [3] TriggerIndex ──► [2] ConditionEvaluator ──► [4] BudgetScheduler
                                                         │
                                                         ▼
                                               [5] LifecycleEngine
                                                  ├──► ScopedWorldEvents (Persisted Truth + O(1) Effects)
                                                  ├──► SurvivorWorld.Events + MapEventTypes (Optional Spatial)
                                                  └──► [6] ConsequenceBridge
                                                         ├──► Core ResourceShocks & WorldKnowledge
                                                         ├──► PH Consumer ("ph.director")
                                                         ├──► DT Consumer ("dt.market")
                                                         └──► [7] WorldEventsSync + Unified Right-Click GUI
```

### Primitive 1 — `PsychopatzEventArchetypeRegistry.lua` (`shared/PsychopatzCore/WorldEvents/`, `<= 280 LOC`)
- Backed by `PC_Registry.GetOrCreate("PsychopatzCore.WorldEventArchetypes", { orderBy = "id_asc" })`.
- API:
  - `Register(id, def)` / `Extend(id, patch)` / `Get(id)` / `Has(id)` / `List()` / `ListByCategory(cat)` / `ListByTag(tag)` / `ListStorytellerCandidates()`
  - `GetTriggerSubscribers(kind, key)` -> O(1) pre-indexed array of archetype IDs subscribed to `kind:key`.
  - `Validate(def)` / `ValidateAll()` -> verifies `allowedScopes`, `EFFECT_SPECS` keys, trigger kinds, stage definitions, serializable extensions, and mutual exclusion symmetry.
  - `ResolvePresentation(archetypeOrID, tokens)` -> localized (`EN` + `TL`) + pure-ASCII fallback interpolation for `{scopeLabel}`, `{target}`, `{actor}`, `{remainingHours}`, `{progressCurrent}`, `{progressTarget}`, `{stageLabel}`.

### Primitive 2 — `PsychopatzEventConditionEvaluator.lua` (`shared/PsychopatzCore/WorldEvents/`, `<= 220 LOC`)
- Pure stateless predicate library evaluated against a single read-only `EvalContext`:
  ```lua
  EvalContext = {
      nowHours = 0, worldAgeDays = 0, season = "Summer",
      scope = "settlement", scopeID = "comm_1",
      entity = communityOrGroupOrNil,
      isPlayerBase = false,
      pressureTags = { dehydrated = true }, -- set
      resourceRatios = { food = 0.8, water = 0.15, ... },
      wealthBand = "established", wealthPoints = 1800,
      rosterPool = poolOrNil,
      utilities = { powerOn = true, waterOn = false },
      activeEventTypes = { food_crisis = true },
  }
  ```
- Built-in predicates (extensible via `RegisterPredicate(kind, fn)`):
  - `pressure_tag`, `resource_ratio`, `wealth_band`, `roster_has`, `world_age`, `season`, `utility`, `active_event`, `scope_kind`, `is_player_base`, `all`, `any`, `not`.

### Primitive 3 — `PsychopatzEventTriggerIndex.lua` (`shared/PsychopatzCore/WorldEvents/`, `<= 220 LOC`)
- Subscribes once to Core dirty-only signals (zero `OnTick` polling):
  - `EntityWealth.OnPressureChanged` -> `EvaluateSignal("pressure", tag, ctx)` (plus automatic `clearWhenPressureAbsent` resolution check when a pressure tag disappears!)
  - `VanillaEventObserver` / `PC_EventBus` -> `EvaluateSignal("vanilla", semanticType, ctx)` (water shutoff, power shutoff, blizzard/storm, season transition, helicopter)
  - `SettlementOps` outcomes -> `EvaluateSignal("outcome", outcomeKind, ctx)` (`raid_decisive`, `raid_repelled`, `settlement_collapsed`)
  - DT market stress -> `EvaluateSignal("market_stress", bucket, ctx)` (with lineage guard!)
- Exposes `EvaluateSignal(kind, key, ctx)` and `RecordDelivery(scopeID, bucket, units, actorInfo)` (checks active events on `scopeID` whose `resolution.resolveOnBucketDelivery.bucket == bucket` and calls `LifecycleEngine.RecordProgress`).

### Primitive 4 — `PsychopatzEventBudgetScheduler.lua` (`shared/PsychopatzCore/WorldEvents/`, `<= 260 LOC`)
- Single pacing governor across Core, PH, DT, and addons:
  - **Sandbox Dial:** `PsychopatzCore.WorldEventFrequency` (`1=Off`, `2=Quiet`, `3=Standard [default]`, `4=Dynamic`, `5=Chaotic`).
    - Maps to `{ enabled, cooldownMult, quietChancePct, maxPerSettlement, maxPerRegion, maxGlobal }`:
      - `1 (Off)`: storyteller disabled (reactive vanilla shocks still tracked quietly if needed; no synthetic rolls).
      - `2 (Quiet)`: `cooldownMult = 1.6`, `quietChancePct = 45`, `maxPerSettlement = 1`, `maxPerRegion = 2`, `maxGlobal = 12`.
      - `3 (Standard)`: `cooldownMult = 1.0`, `quietChancePct = 25`, `maxPerSettlement = 2`, `maxPerRegion = 3`, `maxGlobal = 20`.
      - `4 (Dynamic)`: `cooldownMult = 0.7`, `quietChancePct = 15`, `maxPerSettlement = 2`, `maxPerRegion = 4`, `maxGlobal = 26`.
      - `5 (Chaotic)`: `cooldownMult = 0.45`, `quietChancePct = 5`, `maxPerSettlement = 3`, `maxPerRegion = 5`, `maxGlobal = 32`.
  - Enforces: symmetric `mutuallyExclusiveWith`, per-archetype & per-category cooldowns (checked against `ScopedWorldEvents` history ring), active scope caps, player-base guard (`allowPlayerBase ~= true` blocks negative events on `IsPlayerOwned` settlements), and bounded hourly storyteller cursor (`<= 2` scopes/hour, deterministic `WorldAgeHours` bucket + Park-Miller MINSTD hash).

### Primitive 5 — `PsychopatzEventLifecycleEngine.lua` (`shared/PsychopatzCore/WorldEvents/`, `<= 300 LOC`)
- Wraps `ScopedWorldEvents` with 4 universal lifecycle verbs:
  1. `Start(archetypeID, target, opts)` — Validates via Scheduler, checks `rootEventID` loop guard, registers event in `ScopedWorldEvents` (storing `{ archetypeID, stage = 1, maxStages, progress = {}, originKind, rootEventID }` in `metadata`), applies stage-1 `resourceShocks` (AI-only), mirrors spatial anchor to `SurvivorWorld.Events` + `MapEventTypes` if `def.spatial ~= nil`, emits `world_event.started`.
  2. `RecordProgress(eventID, metricKey, delta, actorInfo)` — Increments clamped progress counter (`progress[metricKey]`), emits `world_event.progress`, auto-calls `Resolve(eventID, "resolved_success", ...)` when target reached.
  3. `AdvanceStage(eventID, nowHours)` — Transitions `stage -> stage + 1`, swaps active `effects` to next stage's effects (bumping `ScopedWorldEvents` revision), applies stage `resourceShocks`, emits `world_event.stage_changed`.
  4. `Resolve(eventID, outcome, opts)` & `TickLifecycle(nowHours, budget)` — Ends event (`"resolved_success"` / `"resolved_failed"` / `"expired"` / `"cancelled"`), removes spatial mirror from `SurvivorWorld.Events` (triggering `EventMaterializer` cleanup automatically), applies `onResolve.resourceShocks`, queues optional `followUpEventID` or `escalateToEventID` (carrying `rootEventID` so chains stay bounded `maxChainDepth = 2`!), and archives to history.

### Primitive 6 — `PsychopatzEventConsequenceBridge.lua` (`shared/PsychopatzCore/WorldEvents/`, `<= 220 LOC`)
- Clean plugin boundary (`RegisterConsumer(namespace, callbacks)` with `{ onStart, onStageChanged, onProgress, onResolve, onExpire }`):
  - Core-native handler: applies `resourceShocks` through `ResourceUpkeep` (respecting `Ops.IsPlayerOwned`), publishes templated `WorldKnowledge` facts, manages spatial mirror.
  - **PH Consumer (`"ph.director"`):** reads `def.extensions["ph.director"]` (demeanor deltas, raid bias, scavenge POI bias, dialogue beat hooks, physical scene materializer).
  - **DT Consumer (`"dt.market"`):** reads `def.extensions["dt.market"]` (market modifiers, Wanted Orders, caravan archetype routing bias, Radio OS alerts), falling back cleanly to generic `EFFECT_SPECS` projection if an event has no `dt.market` extension.
- Registers `StoreManager.registerUnmountCallback("core.world_event_primitives", ...)` to clear all RAM trigger/scheduler/sync caches cleanly on save switch.

### Primitive 7 — `PsychopatzWorldEventsSync.lua` & `PsychopatzWorldEventsWindow.lua` (`<= 300 LOC` each)
- **Revision-Cached Projection (`PsychopatzWorldEventsSync.lua`, shared/server+client):**
  - Builds a compact, serializable GUI snapshot ONLY when `(ScopedWorldEvents.GetRevision(), marketRevision, settlementsRevision)` changes (`0` work when GUI is closed, O(1) cached in SP & MP).
  - Respects `PsychopatzCore.WorldEventVisibility` sandbox enum (`1=KnownRegional [default: all active known/regional events]`, `2=DiscoveredOnly [fog-of-war via Radio/Gossip/Visited]`, `3=All [omniscient]`; Debug mode always sees all).
  - Exposes `WorldEventsUI.RegisterDetailProvider(id, fn)` so DT and PH inject structured detail sections (`"Market & Trade"`, `"Settlement & Roads"`) without Core referencing `DTCommon` or `PNC`.
- **Unified Right-Click GUI (`PsychopatzWorldEventsWindow.lua` + `PsychopatzWorldEventsContextMenu.lua`, client):**
  - Accessed via **right-click world context menu** (`World Events (N)`) and **World Map right-click** (`Open World Events Board`).
  - Built on `PsychopatzWindow` + `PsychopatzUI` (matching Trade Window / Character Window theme & DPI scaling).
  - **3 Tabs:**
    1. **`ACTIVE`**: Category filter chips (`All` | `Crisis` | `Economy` | `Security` | `Weather`), 2-line master list (`Headline` + `Scope · Stage · Time Left · Progress`), right detail pane with lore summary, resolution progress bar, pluggable Core/DT/PH impact cards, and `Pin on Map` / `Track` buttons.
    2. **`WORLD PULSE`**: Known settlements with live `EntityWealth` band, 6-resource pressure badges, active event count, and DT market maturity / top Wanted category (when DT present).
    3. **`HISTORY`**: Recent resolved/expired/collapsed events from `ScopedWorldEvents.GetHistory()`.
- **Debug Lab Auto-Discovery:** `PsychopatzWorldEventDebugTriggers` auto-discovers every archetype in `PsychopatzEventArchetypeRegistry` for 1-click spawn/stage/progress/resolve testing.

---

## 4. Canonical Self-Registering Event Archetype Schema

```lua
-- PsychopatzCore/common/media/lua/shared/PsychopatzCore/Definitions/WorldEvents/WaterCrisis.lua
local Archetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"

Archetypes.Register("water_crisis", {
    schemaVersion = 1,
    sourceMod = "PsychopatzCore",
    label = "Water Shortage",
    category = "resource", -- "resource" | "security" | "weather" | "economic" | "social" | "vanilla_shock"

    allowedScopes = { "settlement", "region" },
    allowGlobal = false,
    allowPlayerBase = false,
    weight = 20,              -- 0 = purely reactive/chain-only (never rolled by storyteller)
    durationHours = 72,
    cooldownHours = 120,
    severity = 0.72,
    bypassQuiet = true,       -- reactive pressure/shutoff emergencies ignore quiet storyteller rolls
    mutuallyExclusiveWith = { "water_surplus" },
    semanticTags = { "scarcity", "water", "crisis" },

    triggers = {
        { kind = "pressure", key = "dehydrated", scope = "settlement" },
        { kind = "vanilla", key = "utilities.water_shutoff", scope = "region" },
        { kind = "market_stress", key = "water", scope = "settlement" },
        { kind = "storyteller", conditions = {
            all = {
                { kind = "world_age", minDays = 7 },
                { kind = "season", anyOf = { "Summer", "Autumn" } },
            },
        }},
    },

    -- Optional multi-stage arc (if omitted, single-stage using top-level effects & durationHours)
    stages = {
        [1] = {
            label = "Warning",
            durationHours = 24,
            effects = { waterAvailabilityPressure = 0.45, tradeScarcity = 0.25 },
        },
        [2] = {
            label = "Crisis",
            durationHours = 48,
            effects = { waterAvailabilityPressure = 0.80, upkeepDrainMultiplier = 1.25, moralePressure = 0.40, tradeScarcity = 0.50 },
            resourceShocks = { water = -6 }, -- AI settlements only
        },
    },

    resolution = {
        clearWhenPressureAbsent = { "dehydrated" },
        progressGoals = {
            { metric = "deliver:water", target = 25, label = "Water Relief Delivered" },
        },
        onResolve = {
            resourceShocks = { water = 10 },
            followUpEventID = "relief_recovery",
        },
        onExpireUnresolved = {
            escalateToEventID = nil,
        },
    },

    presentation = {
        headlineKey = "UI_Core_WorldEvent_WaterCrisis_Headline",
        headlineFallback = "Water running dry around {scopeLabel}",
        factSummary = "Clean drinking water has grown scarce across {scopeLabel}.",
        radioChannel = "emergency",
        gossipTopic = "event.water_crisis",
        importance = 3,
    },

    -- Optional spatial scene mirror (only for physical map events; nil for macro events)
    spatial = nil,

    -- Adopter namespaces populated via :Extend()
    extensions = {},
})
```

---

## 5. Starter Core Event Pack (~10 Intertwined Archetypes)
1. `food_crisis` *(multi-stage: Shortage -> Famine; triggered by `starving` / `market_stress:food` / storyteller; resolved by `deliver:food` -> `relief_recovery`)*
2. `agricultural_surplus` *(mutually exclusive with `food_crisis`; positive `foodAvailabilityPressure`, `resourceShocks` surplus)*
3. `water_crisis` *(multi-stage: Warning -> Crisis; triggered by `dehydrated` / `utilities.water_shutoff` / `market_stress:water`; resolved by `deliver:water` -> `relief_recovery`)*
4. `medical_outbreak` *(triggered by `low_medical` / `market_stress:medical` / storyteller; boosts `medicalDemand` & `upkeepDrainMultiplier`; resolved by `deliver:medical`)*
5. `post_raid_strain` *(triggered by `outcome:raid_decisive` / `outcome:raid_repelled`; spikes `ammoDemand`, `medicalDemand`, `moralePressure`; resolved by `deliver:ammo` or `deliver:medical`)*
6. `bandit_targeting` *(spatial! triggered by `rich_target` + `unfortified` or storyteller; mirrors to `SurvivorWorld.Events` + `MapEventTypes.roadblock`; spikes `caravanRisk` & `raidFrequencyMultiplier`; resolved by `clear_scene` or `deliver:materials`)*
7. `trade_disruption` *(spatial roadblock/hazard; spikes `caravanRisk` & `tradeScarcity`; resolved by `clear_scene` or timeout)*
8. `winter_freeze` *(triggered by `vanilla:weather.season_transition` Winter or blizzard; regional `upkeepDrainMultiplier` + `foodAvailabilityPressure`)*
9. `trade_boom` *(allowPlayerBase = true; triggered by `booming`; negative `tradeScarcity`, boosts `recruitmentMultiplier` & market liquidity)*
10. `relief_recovery` *(chain-only `weight = 0`; short 24h morale & recovery buff emitted on successful crisis resolution)*

---

## 6. Retired & Consolidated Code Manifest
- **Retire in `ProjectHoomans`:** Inline hardcoded `Director.CATALOG` and duplicate storyteller selection logic in `PNC_ScopedWorldEventDirector.lua` / `PNC_ScopedWorldEventDirector_Eval.lua` (becomes thin PH `"ph.director"` consumer & demeanor bridge over Core's 7 primitives).
- **Retire in `DynamicTrading`:** Giant hardcoded `if/elseif` event-type translation table in `DTCommon_CoreWorldEventProjection_Modifiers.lua` (reads `def.extensions["dt.market"]` directly first, keeping only concise generic `EFFECT_SPECS` fallback for 3rd-party events).
- **Keep & Intertwine in `DynamicTrading`:** `DTCommon.MarketEventRegistry` stays sole owner of per-item micro `ItemFlow` events (`item_glut`, `item_shortage`, `category_shortage`, `category_surplus`) and connects bi-directionally to Core via `ClassifyResourceBucket` -> `ResourceUpkeep` + `TriggerIndex.EvaluateSignal("market_stress", ...)` with strict `rootEventID` loop guards.
