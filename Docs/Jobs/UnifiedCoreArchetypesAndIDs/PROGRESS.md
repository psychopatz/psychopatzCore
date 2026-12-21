# Progress — Unified Core Archetypes & Compact IDs

- **Status:** `READY FOR USER LIVE TEST`
- **Baseline:**
  - `psychopatzCore`: `main` @ `f753d8b2`
  - `ProjectHoomans`: `main` @ `f92d56edf`
  - `DynamicTrading`: `main` @ `cc8d2324`
  - `MarketSense`: `main` @ `026739c` (read-only)
- **Completed Phases (local commits on `main`, nothing pushed):**
  - **`U-1` (`psychopatzCore` @ `0b87b240`):** 13 self-registering canonical base archetypes under `common/.../Definitions/Archetypes/*.lua`, `Extend(id, patch)` + `ListByExtension(extKey)` on `PsychopatzCore.Actors.Archetypes`, compact faction-tagged base36 entity IDs (`fc_`/`cm_`/`gr_`/`lc_`/`n_`/`tr_<slug>_<rand5>`). Verified `--domain world_survivors` `PASS 3/3 lua | tier0=15/15`, `--tier 0` `PASS 0/0 lua | tier0=15/15`, Kahlua lint 0 errors.
  - **`U-2` (`ProjectHoomans` @ `aeb774b6d`):** Replaced legacy `ArchetypeDefinitions/*` & `PNC_ArchetypeImporter.lua` with 6 thin self-registering `pnc.role` extensions under `common/.../PNC/ArchetypeExtensions/*.lua`; `PNC_Archetypes.lua` refactored into a thin Core view; zero legacy shims/aliases; canonical lowercase IDs (`general`, `medic`, `mechanic`, `provisioner`, `builder`, `scavenger`). Verified `presence_body_bravo_test.lua` & `inventory_equipment_bravo_test.lua` pass, `tier0=15/15`, Kahlua lint 0 errors. (5 unrelated pre-existing failures in `factions_communities_bravo`, `presence_body_alpha`, `presence_body_foxtrot`, `presence_body_hotel` documented in session.)
  - **`U-3` (`DynamicTrading` @ `475141c7`):** Converted all 11 `Definitions/TraderArchetypes/*.lua` into thin self-registering `dt.trade` extensions on Core (renamed `mechanic_fuel`→`mechanic`, `tech_salvager`→`tech`, `survivor_junk`→`drifter`; retired duplicate visuals & `occupationHints` string-matching); simplified `TraderArchetypeRegistry.lua` & `DTCommon_TraderPresets.lua` (removed duplicate `DEFINITIONS` table and wrapper IDs; guards use `guard.shotgun`/`guard.sidearm`; preserved procedural `displayName`); switched `traderID` generation to compact `tr_<slug>_<rand5>` across `DTAbstract` and `DTHoomans`; updated `Definitions/README_MODDING.md`. Verified `--suite all` `PASS 18/18 lua | tier0=15/15`, `--profile dt_standalone` `PASS 18/18`, `--profile dt_expanded` `PASS 18/18`, `--tier 0` `PASS 0/0 lua | tier0=15/15`, Kahlua lint 0 errors.
