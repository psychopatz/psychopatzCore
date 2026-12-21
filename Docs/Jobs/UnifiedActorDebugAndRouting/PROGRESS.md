# Progress — Unified Actor Debug, Character Sheet & Trader Routing

- **Status:** `READY FOR USER LIVE TEST`
- **Baseline HEADs:** `psychopatzCore@e6c2648b`, `ProjectHoomans@c4fa9024e`, `DynamicTrading@063c8d32`
- **Implementation Commit Vector (local `main`, unpushed):**
  - `DynamicTrading@707a3802` (`R1`: unified `DTCommon_CommercialRouting`, `recentSettlements` ring, `journeyKind = "rendezvous"` arrival fix, `DTAbstract` `scoreDestination` + corridor planner hook, `DTHoomans` rendezvous + thin adapter)
  - `psychopatzCore@fbdc0bb1` (`C1`–`C3`: `ActorDebugServer`/`Client` over `PC_Transport`, bounded social diary ring, `CharacterWindow` + `Info`/`Dossier`/`Interactions` + 4 PH disclaimer stubs, `RelationshipDebugUI`, `ActorMonitorUI` registered in `DebugHub`)
  - `ProjectHoomans@5a500a4bf` (`C4`: `PNC_CoreActorUIBridge` overrides all 4 disclaimer tabs with real PH adapters, registers PH roster provider and actions on Core windows)
  - `DynamicTrading@2b7c6029` (`C5`: `DTCommon_CoreActorUIBridge` + `Info`/`Rel` buttons and `kind=` readout on `DTCommon_TraderManager`)

## Verification Summary
- `DynamicTrading`: `PASS 18/18 lua | tier0=15/15` (4.59s), zero bare `table.sort` in all touched files, clean `git diff --check`.
- `psychopatzCore`: `unified_actor_debug_and_character_window_test.lua` 3/3 PASS + `tier0=15/15`, zero bare `table.sort` in all new/edited files, clean `git diff --check`.
- `ProjectHoomans`: `core_actor_ui_bridge_test.lua` PASS + `tier0=15/15`, zero bare `table.sort` in touched files, clean `git diff --check`.

## Notes
- Non-debug players in `DT_STANDALONE` can view `Info`, `Profile`, `Interactions` (qualitative attitude + history), and the 4 `Requires Project Hoomans` disclaimer tabs (`Skills`, `Health`, `Protection`, `Temperature`).
- `Actor Monitor`, `Relationship Inspector`, numeric deltas/hostility counts, and mutation controls remain strictly gated by `PsychopatzCore.Debug.CanUse`.
