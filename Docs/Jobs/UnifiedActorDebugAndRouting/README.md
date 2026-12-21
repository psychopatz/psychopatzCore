# Unified Actor Debug, Character Sheet & Trader Routing

Goal: Eliminate the remaining split systems across `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading`:
1. **`R1` (`DynamicTrading`):** Promote factor-based commercial destination scoring into `DTCommon_CommercialRouting.lua`, track `policy.recentSettlements` ring, fix `journeyKind = "rendezvous"` arrival bug, wire `DTAbstract` (`scoreDestination` + corridor routing), and support `destinationPosition` in `DTHoomans`.
2. **`C1` (`psychopatzCore`):** Add `PsychopatzActorDebugServer.lua` + `PsychopatzActorDebugClient.lua` over `PC_Transport` (compact actor roster, directed relationship snapshot, debug mutators, bounded social interaction diary).
3. **`C2` (`psychopatzCore`):** Move `CharacterWindow` shell + `Info`, `Dossier`, `Interactions` tabs into Core with 4 disclaimer stubs (`Skills`, `Health`, `Protection`, `Temperature`) replaceable via `RegisterTab`.
4. **`C3` (`psychopatzCore`):** Add Core `PsychopatzRelationshipDebugWindow` (with `SocialActRegistry` tester + pluggable sections/actions) & `PsychopatzActorMonitorWindow` registered in `PsychopatzCore.DebugHub`.
5. **`C4` (`ProjectHoomans`):** Migrate PH `CharacterWindow`, `RelationshipDebugWindow`, and `NPCMonitor` to register PH tabs/sections/actions into Core's single windows.
6. **`C5` (`DynamicTrading`):** Wire `"View Character"` and `"Inspect Relationship"` into `DTCommon_TraderManager` and trader conversation/context entries plus DT-specific read-only rows (`priceModifier`, `journeyKind`, `recentSettlements`, `destination`).
7. **`C6` (Cross-repo closure):** Verify `DT_STANDALONE` + `DT_EXPANDED`, `tier0` across all 3 repos, zero bare `table.sort` in modified/new files, and update docs to `READY FOR USER LIVE TEST`.
