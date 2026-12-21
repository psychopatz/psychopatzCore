# Handoff — Unified Core Archetypes & Compact IDs

- **Status:** `READY FOR USER LIVE TEST`
- **Job Folder:** `/home/psychopatz/Zomboid/Workshop/psychopatzCore/Docs/Jobs/UnifiedCoreArchetypesAndIDs/`
- **`U-1` (`psychopatzCore`):** `DONE` (`0b87b240`)
- **`U-2` (`ProjectHoomans`):** `DONE` (`aeb774b6d`)
- **`U-3` (`DynamicTrading`):** `DONE` (`475141c7`)
- **Clean-slate note:** Requires a **new save** (zero legacy shims, aliases, or wrapper IDs kept by request).
- **Pre-existing unrelated failures (untouched):**
  - `psychopatzCore/tests/domains/social_conversation/social_memory_continuity_test.lua` (30s timeout)
  - `ProjectHoomans`: `factions_communities_bravo` (`faction_warfare`, `population_director`), `presence_body_alpha` (`behavior_script_compiler`), `presence_body_foxtrot` (`trader_restock_unavailable`), `presence_body_hotel` (`role_isolation_switch_and_farewell`)
  - `MarketSense/tests/marketsense_tool_smoke.py:373` (`rarity == "Rare"`)
- **Next step:** User runs fresh-save SP/MP live test covering:
  1. New save with `PsychopatzCore` + `ProjectHoomans` + `DynamicTrading`: verify compact IDs (`fc_`/`cm_`/`gr_`/`lc_`/`n_`/`tr_<slug>_<rand5>`) in debug views.
  2. New save with `DTAbstract` standalone (no `ProjectHoomans`): verify roaming traders spawn, have procedural names, outfits match archetypes, and trading works cleanly.
  3. Open Trader Archetype Inspector debug tool (`dtcommon.archetypeInspector`), confirm all 11 `dt.trade` archetypes (`general`, `medic`, `mechanic`, `provisioner`, `builder`, `scavenger`, `arms`, `quartermaster`, `outfitter`, `tech`, `drifter`) load and reroll cleanly.
