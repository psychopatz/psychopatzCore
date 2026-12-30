# Unified World Events — Progress

## Current Status
**`READY FOR USER LIVE TEST`**

## Verified Multi-Repo Summary (2026-12-30)
| Repository | Branch | Scope | Verification Gate |
| :--- | :--- | :--- | :--- |
| `MarketSense` | `main` | Unchanged (`92caff1`, read-only gameplay-agnostic seam preserved) | Clean working tree |
| `psychopatzCore` | `main` | 7 Core Event Primitives (`<= 345 LOC`), 10 self-registering archetypes, `WorldEventFrequency`/`WorldEventVisibility` sandbox options (`EN`/`TL`), Unified Right-Click GUI + Map Right-Click, Debug Lab auto-discovery | `tier0=18/18`, `5/5` targeted Lua suites (`world_event_primitives`, `world_economy_roster_pool`, `scoped_world_events`, `survivor_world_core`, `profiler_telemetry`), `pz_verify=0`, `git diff --check=0` |
| `ProjectHoomans` | `main` | `"ph.director"` consumer, `:Extend()` definitions, retired inline `Director.CATALOG`, raid -> `post_raid_strain`, scavenger/barter -> `RecordDelivery`, `NotifySceneCleared` (`clear_scene`), PH UI detail provider | `tier0=18/18`, `abstract_world_travel=5/5`, `factions_communities=3/3`, `pz_verify=0`, `git diff --check=0` |
| `DynamicTrading` | `main` | `"dt.market"` consumer, `:Extend()` definitions, retired hardcoded modifier branches, critical micro shortage -> Core macro escalation (zero echo loops), player/caravan trade -> `RecordDelivery`, specialist caravan affinity routing, cash-low barter cue, DT UI detail + pulse providers | `dt_standalone: 34/34 lua + 18/18 tier0`, `dt_expanded: 34/34 lua + 18/18 tier0`, 90-day soak `< 1.0s`, `pz_verify=0`, `git diff --check=0` |

## Phase Tracker
- [x] **Planning** — Existing event audit, 7-Primitive architecture, schema, intertwining contract, and Unified GUI blueprint written to `ARCHITECTURE.md` & `ROADMAP.md`
- [x] **Phase 1** — `psychopatzCore`: 7 Core Event Primitives, `WorldEventFrequency` & `WorldEventVisibility` sandbox options (`EN`/`TL`), 10 self-registering starter archetypes, Unified Right-Click GUI + Debug Lab auto-discovery, and Core verification gate
- [x] **Phase 2** — `ProjectHoomans`: `"ph.director"` consumer, PH `:Extend()` archetype definitions, retired hardcoded `PNC_ScopedWorldEventDirector` catalog, wired `clear_scene` progress, raid outcome triggers, scavenger deliveries, and PH UI detail provider
- [x] **Phase 3** — `DynamicTrading`: `"dt.market"` consumer, DT `:Extend()` archetype definitions, retired manual projection branches, wired bi-directional micro<->macro intertwining & `RecordDelivery`, specialist caravan routing affinity, cash-low barter cue, and DT UI detail/pulse providers (`dt_standalone` + `dt_expanded`)
- [x] **Phase 4** — 90-Day Event Pacing & Intertwining Headless Sim (`< 1.0s`, 0 feedback loops, strict player-base immunity), full 3-repo verification gates, and dependency-ordered local commits
- [x] **Phase 5 (Primitives Ergonomics & Grounded World Bandits)** — Added `PsychopatzEventWorldBinding` (`hostile_group`/`caravan_group`/`neighbor_settlement`, approach-corridor anchoring, casualty/rout auto-resolution, 1-hop `targetScope` ripples), `PsychopatzEventTemplates` (`resource_shortage`, `hostile_threat`, `regional_weather`, `prosperity_boon` + `AuditAll` cross-ref lint), `ExplainEligibility`, contributor ledger + declarative `rewards`, template-built `AmmoCrisis` & 1-hop `RefugeeInflux`, PH grounded `BANDIT_ROADBLOCK` materializer + real `launch_bound_raid` expiry + zero-boilerplate demeanor inference, and DT zero-boilerplate Wanted/routing inference + crisis bounty refresh + `WORLD PULSE` live cross-settlement Arbitrage hints

## Retired / Consolidated Code
- **Retired duplicate inline catalog** in `PNC_ScopedWorldEventDirector.lua` (`Director.CATALOG` is now a read-through projection onto `PsychopatzCore.EventArchetypes`, eliminating split event definitions).
- **Retired duplicate bucket cooldown/mutual-exclusion logic** in `PNC_ScopedWorldEventDirector_Eval.lua` (now delegates to `PsychopatzCore.EventBudgetScheduler` and `PsychopatzCore.EventLifecycle`).
- **Retired hardcoded `rawType == "food_crisis"` / `"agricultural_surplus"` / `"bandit_bonanza"` / `"trade_disruption"` branches** in `DTCommon_CoreWorldEventProjection_Modifiers.lua` (now reads `extensions["dt.market"].modifiers` in O(1) with stage scaling, falling back cleanly to generic `EFFECT_SPECS` for 3rd-party addons).

## Known Pre-Existing Unrelated Baseline Failures (Untouched)
- `psychopatzCore`: `radio_os_core :: walkie_hotbar_guard` (prior `PC_TickBus` refactor) and `world_knowledge_travel_extended :: vanilla_live_meta_events` (prior E7A `PsychopatzBroadcastDigest`).
- `ProjectHoomans`: 16 unrelated pre-existing suites in convo/semantics/social/translation baseline.
