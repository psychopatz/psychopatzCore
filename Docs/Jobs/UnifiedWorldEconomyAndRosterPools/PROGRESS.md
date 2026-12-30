# Unified World Economy, Archetype Roster Pools & Event-Ready Simulation Primitives — Progress

## Current Status
**`READY FOR USER LIVE TEST`**

All 4 phases (**Phase 0 -> Phase 1 -> Phase 2 -> Phase 3 -> Phase 4**) are implemented, verified across all 4 repositories (`MarketSense` -> `psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`), and committed locally on `main` in strict dependency order.

## Verified Multi-Repo Delivery Summary (2026-12-30)
| Repository | Branch | Base HEAD | Verification Gates |
| :--- | :--- | :--- | :--- |
| `MarketSense` | `main` | `ecd6e8b4` | `PASS 20/20 lua \| tier0=18/18 \| PASS 3/3 python-tools`; `PASS golden_economy_anchors` (221 anchors / 12 cats); `pz_verify` Kahlua WARNING+: `0` issues (1 Lua file); `git diff --check` clean |
| `psychopatzCore` | `main` | `dcabdc27` | `81/83 lua \| py=19/19 \| tier0=18/18` (100% of world_survivors & economy suites pass incl. new `world_economy_roster_pool_test.lua`; 2 pre-existing unrelated `HEAD` failures: `walkie_hotbar_guard` & `vanilla_live_meta_events`); `b42_signature_guard`: `PASS 108/108`; `pz_verify` Kahlua WARNING+: `0` issues (43 Lua files); `git diff --check` clean |
| `ProjectHoomans` | `main` | `a02e55ab9` | `tier0=18/18 \| py=1/1`; `abstract_world_travel` `PASS 4/4` (incl. new `world_economy_integration_test.lua`); `factions_communities` `PASS 3/3`; full `--suite all`: `118/134 lua` (all 16 failing suites confirmed pre-existing unrelated baseline failures in convo/semantics/social/translation); `pz_verify` Kahlua WARNING+: `0` issues (5 Lua files); `git diff --check` clean |
| `DynamicTrading` | `main` | `55b2885d` | `--profile dt_standalone`: `PASS 33/33 lua \| tier0=18/18`; `--profile dt_expanded`: `PASS 33/33 lua \| tier0=18/18` (incl. Economy Studio `50%/100%/200%` + mid-game blacklist invariance test & 90-day headless ecosystem balance sim `< 1.0s`); `pz_verify` Kahlua WARNING+: `0` issues (43 Lua files); zero leftover `TraderProgression` refs; `git diff --check` clean |

## Phase Tracker
- [x] **Phase 0** — Full-Codebase Discovery, Split-System Audit & Plan Polish across all 4 repos
- [x] **Phase 1** — `MarketSense` read-only query filter parity (`minTier`/`maxTier`, table-or-string 7-axis filters, array/set `excludeTags`) & `psychopatzCore` 6-resource persistence/upkeep/raids, 9 promoted/new archetypes (`Farmer`, `Butcher`, `Outdoorsman`, `Blacksmith`, `Bartender`, `Archivist`, `Pawnbroker`, `HomeGoods`, `Police`), `PsychopatzRosterPool.lua` (340 LOC), `PsychopatzEntityWealth.lua` (282 LOC), `ScopedWorldEvents` O(1) revision cache + 6 new effect specs + unmount reset, `PopulationRegistry` dynamic resolvers, `roleKitModifiers` guard combat overlay & `LoadoutMarketSenseBridge` prosperity alignment
- [x] **Phase 2** — `ProjectHoomans` single-owner Core `ResourceUpkeep` delegation (zero double-drain, strict player-base immunity), archetype-weighted 6-resource scavenge/pit-stop deposits, `EntityWealth` organic settlement/group growth & contraction, and live prosperity + `factionKitModifiers` wiring in `PNC_Inventory_Templates.lua`
- [x] **Phase 3** — `DynamicTrading` (`DTCommon`, `DTAbstract`, `DTLive`): single `DTCommon.TraderWealth` (`1..5`) sandbox dial (EN + TL), restored `"Beverage"` 13th category & 7-axis MarketSense forwarding + `ClassifyResourceBucket`, pure `:Extend()` on promoted archetypes + `Police.lua`, role-vs-archetype caravans (retired `guard.shotgun`/`guard.sidearm` hardcodes), deleted `DTCommon_TraderProgression.lua` -> `DTCommon_CaravanPool.lua` (308 LOC) + `DTCommon_CaravanWealth.lua` (348 LOC), cash-low cargo auto-liquidation, leader succession on death, hourly round-robin economy slicing (`<= 3`/tick), and Trade UI / Radio OS `Wealth` + `Crew` transparency
- [x] **Phase 4** — 90-day headless ecosystem balance simulation (`< 1.0s`), MarketSense Economy Studio `50%/100%/200%` + mid-game blacklist invariance test, full 4-repo verification gates, and dependency-ordered local commits

## Retired & Consolidated Code Summary
- **Deleted:** `DynamicTrading/.../DTCommon_TraderProgression.lua` (`xp`, `cycleXP`, `tier`, `ordersFilled`, `supplyLine`, `MAX_CREW = 5`, `CREW_RECRUIT_RULES`) -> replaced by `DTCommon_CaravanPool.lua` + `DTCommon_CaravanWealth.lua`.
- **Retired Sandbox Knobs:** `DTCommon.MaxRoamingTraders`, `DTCommon.StockItemsPerTrader`, `DTCommon.BaseBudgetMin`, `DTCommon.BaseBudgetMax` -> replaced by single `DTCommon.TraderWealth` (`1..5`: Destitute..Opulent, EN + TL).
- **Retired Split Upkeep & Ad-Hoc `.supplies`:** Removed duplicate PH `0.80/0.60` food/water drain and `lastSustainabilityTickAt` clock in `PNC_CommunitySustainabilityService.lua`; removed flat `60/25/15` `carriedSupplies` / `.supplies` writes across Core, PH (`PNC_AbstractTraversal_{Travel,Arrival}`), and DT (`DTCommon_TraderService_Settlement.lua`).
- **Retired Duplicate Archetypes & Guard Clones:** Deleted ~360 lines of duplicate base archetype registration in 8 DT trader archetype files (now pure `:Extend()` over Core); removed hardcoded `guard.shotgun`/`guard.sidearm` caravan & faction assignments in favor of global rarity-weighted `RosterPool.RollArchetype` + Core `roleKitModifiers`.
- **Retired Stale Commerce Grade Standing Gate:** Replaced XP `MaxGradeForStanding`/`IsAllowedForStanding` with dynamic revision-refreshed 13-category anchors (incl. `Beverage`), Rank I/II/III `MaxGradeForArchetypeRank`, and 7-axis `BuildAxisFiltersForRank`.
