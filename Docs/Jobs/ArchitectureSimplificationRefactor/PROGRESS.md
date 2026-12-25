# Architecture Simplification Refactor — Progress Ledger

Single live state file (no `HANDOFF.md`).

## Baseline Snapshot (A0 — 2026-12-25)

| Repo | Baseline HEAD | Lua Files | Lua LOC | <35 LOC | Fwd Stubs | Micro | >600 LOC | Orphans? | Legacy | table.sort | Closures | Stray | Jobs/ |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `psychopatzCore` | `bb0abfeb` | 690 | 177,160 | 53 | 19 | 20 | 60 | 2 | 18 | 190 | 103 | 0 | 6 |
| `MarketSense` | `d9ee4bb` | 111 | 27,338 | 11 | 3 | 8 | 14 | 3 | 4 | 39 | 0 | 0 | 0 |
| `DynamicTrading` | `ad033650` | 161 | 41,611 | 11 | 0 | 1 | 9 | 0 | 5 | 30 | 11 | 0 | 8 |
| `ProjectHoomans` | `0cd8df1bc` | 3,713 | 680,053 | 607 | 300 | 188 | 62 | 31 | 99 | 479 | 452 | 1 | 50 |
| **TOTAL** | - | **4,675** | **926,162** | **682** | **322** | **217** | **145** | **36** | **126** | **738** | **566** | **1** | **64** |

### Baseline Automated Verification (A0)
- `psychopatzCore`: `PASS 40/40 lua | py=19/19 | tier0=17/17` (`test_lua_require_cycles.py`: OK)
- `MarketSense`: `PASS 18/18 lua | 2/2 python-tools | tier0=17/17`
- `DynamicTrading`: `PASS 20/20 lua | tier0=17/17`
- `ProjectHoomans`: `65/106 lua PASS | py=1/1 | tier0=17/17` (41 pre-existing failing Lua test files at `0cd8df1bc` — primarily prior Unified Lua Dialogue / Radio test drift; zero regressions allowed on the 65 passing suites)
- `cross_mod_contract_audit.py`: `missing_requires=0`, `wrong_side_requires=0`, `case_mismatch_requires=0`, `style_mismatches=0`, `split_traps=0`, `bad_glyphs=0`, `mock_drift=0`
- `refactor_ratchet.py --compare ratchet_baseline.json --strict`: PASS (all UNCHANGED)

## Wave Status

| Wave | Status | Summary |
| --- | --- | --- |
| A0 | DONE | Baseline verified, audits completed, job docs seeded and committed (`34a16bfa`). |
| A1 | DONE | Deleted stray `.codebase-memory`, 22 dead/orphan files, dead pre-pub legacy branches (`-1,958 LOC`, `orphans` 36→14, `legacy` 126→100, `stray` 1→0). Independent verifier PASS. Commits: MS `baecf81`, DT `e4d66b56`, PH `1771764ac`, Core `b86a270d`. |
| A2 | DONE | Collapsed 295 forwarding stubs (`322→27`, `-91.6%`; Core/MS/DT `0`), 379 tiny files (`682→303`), `-457` Lua files (`4,675→4,218`), `0` new monoliths. Fixed 6 verifier-caught global-scope leaks (`luac5.1 -l` clean). All 4 suites + cycles + cross-mod audit green. Commits: MS `dc02cde`, DT `5c0094df`, PH `09be59883`, Core `bb9f58bd`. |
| A3 | DONE | Eradicated ALL `738 → 0` bare `table.sort` calls (`-100%`) and ALL `566 → 0` inline sort closures (`-100%`) across all 4 repos using `PC_Util.sort` + static comparators (0 SWO bugs, 0 global leaks, 0 regressions). Commits: MS `647e10b`, DT `42444ec0`, PH `eb6e71d92`, Core `a08f55cc`. |
| A4 | DONE | Unified Core (22 files) & DT (8 files) onto `PC_RuntimeRole` (0 raw `isServer`/`isClient` outside `PC_RuntimeRole`), fixed 3 Core authority bugs + `SETGLOBAL value` + 2 DT dead contract calls, dropped `legacy_marker_files` `126→15 (-88.1%)`, deleted dead `PNC_StartingCompanionSanitizer` (`orphans 36→13`). Commits: DT `d20b7811`, PH `270eac790`, Core `f74d9a5a`. |
| A5 | DONE | Decomposed ALL `136 / 136` runtime `>600 LOC` monoliths (`145 → 8` data-packs only, `-94.5%`): Core `56/56` (`14356aaf`, `-4,436 LOC`), MarketSense `13/13` (`14130ac`), DynamicTrading `9/9` (`713a758a`, `0` monoliths), ProjectHoomans `58/58` (`660d08266`, `0` regressions). `lua_files` `-211`, `lua_loc` `-3,564` vs baseline. |
| A6 | DONE | Removed stray `luac.out`, archived 62 completed/historical `Jobs/` folders into `Archive/Jobs/` (`64 → 2` active), reconciled `01_SYSTEM_MAP.md` & `ARCHITECTURE.md`. Commits: DT `e5846e5b`, PH `17664f696`, Core `9bef51b1`. |
| A7 | DONE | Full-ecosystem verification, independent adversarial verifier fix (`VANILLA_EVENT_COVERAGE.json` archive path in `test_vanilla_event_coverage_manifest.py` & `generate_manifest.py`), 9/9 ratchet metrics IMPROVED, all 4 repos clean on `main`, independent verifier `VERDICT: PASS`. |

## Final Snapshot (A7 — 2026-12-25)

| Repo | Final HEAD (before A7 doc commit) | Lua Files | Lua LOC | <35 LOC | Fwd Stubs | Micro | >600 LOC | Orphans? | Legacy | table.sort | Closures | Stray | Jobs/ |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `psychopatzCore` | `9bef51b1` (+A7) | 770 | 172,866 | 27 | 0 | 13 | 3 | 1 | 1 | 0 | 0 | 0 | 1 |
| `MarketSense` | `14130ac` | 127 | 27,057 | 1 | 0 | 1 | 1 | 1 | 0 | 0 | 0 | 0 | 0 |
| `DynamicTrading` | `e5846e5b` | 179 | 41,507 | 11 | 0 | 1 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| `ProjectHoomans` | `17664f696` | 3,388 | 681,168 | 264 | 27 | 118 | 4 | 11 | 14 | 0 | 0 | 0 | 1 |
| **TOTAL** | - | **4,464** | **922,598** | **303** | **27** | **133** | **8** | **13** | **15** | **0** | **0** | **0** | **2** |

### Before vs After Ratchet Scorecard (`--strict` PASS — 9/9 IMPROVED)

| Metric | Baseline (A0) | Final (A7) | Delta | Status |
| --- | ---: | ---: | ---: | --- |
| `lua_files` | 4,675 | 4,464 | `-211` (`-4.5%`) | IMPROVED |
| `lua_loc` | 926,162 | 922,598 | `-3,564` (`-0.4%`) | IMPROVED |
| `tiny_files` (`<35 LOC`) | 682 | 303 | `-379` (`-55.6%`) | IMPROVED |
| `forwarding_stubs` | 322 | 27 | `-295` (`-91.6%`) | IMPROVED |
| `monoliths` (`>600 LOC`) | 145 | 8 *(pure data catalogs)* | `-137` (`-94.5%`) | IMPROVED |
| `suspect_orphans` | 36 | 13 | `-23` (`-63.9%`) | IMPROVED |
| `legacy_marker_files` | 126 | 15 | `-111` (`-88.1%`) | IMPROVED |
| `bare_table_sort_hits` | 738 | 0 | `-738` (`-100.0%`) | IMPROVED |
| `inline_sort_closure_hits` | 566 | 0 | `-566` (`-100.0%`) | IMPROVED |
| `stray_media_artifacts` | 1 | 0 | `-1` (`-100.0%`) | IMPROVED |
| `jobs_doc_folders` (active) | 64 | 2 | `-62` (`-96.9%`) | IMPROVED |

### Final Automated Verification (A7)
- `psychopatzCore`: `PASS 40/40 lua | py=19/19 | tier0=17/17`, `unittest discover tests/test_*.py` `6/6 OK` (`test_lua_require_cycles`, `test_vanilla_event_coverage_manifest`, `test_worn_item_ids`), `generate_manifest.py --check` OK (203 entries).
- `MarketSense`: `PASS 18/18 lua | 2/2 python-tools | tier0=17/17`.
- `DynamicTrading`: `PASS 20/20 lua | tier0=17/17`.
- `ProjectHoomans`: `65/106 lua PASS | py=1/1 | tier0=17/17` (`0` regressions vs A0 baseline `97` pre-existing failing cases: `NEW=0`), `tests/test_*.py` `22/22 OK`, `1,094/1,095` server Lua files guarded by `RuntimeRole.AllowsServerCode()` (sole exception: 2-line `00_PNC_Server_Init.lua` delegating to guarded `PNC_ServerComposition.lua`).
- `cross_mod_contract_audit.py`: `missing_requires=0`, `wrong_side_requires=0`, `case_mismatch_requires=0`, `style_mismatches=0`, `split_traps=0`, `bad_glyphs=0`, `mock_drift=0`.
- Independent Adversarial Verifier (`A7`): `VERDICT: PASS` across all 1,226 modified/added Lua files (`luac5.1 -p` 0 errors, 0 `require("...")`, 0 Kahlua2 hazards, 0 bare sorts/inline closures, 0 pushes, 0 new branches).

---

## Phase B — Deep Semantic & Size Consolidation (B1–B6 — 2026-12-25)

| Step | Status | Summary |
| --- | --- | --- |
| B1 | DONE | Fixed all 41 pre-existing failing `ProjectHoomans` Lua test suites (`65/106 → 106/106 PASS`), fixing live production regressions along the way (`Dialogue_Compile` `requiresTokens` scoring, `UtterancePlan_Catalog`, `ResponseCatalog_PoolOffers`, `LocalResponse_Core` token forwarding, `StaticProvider_Identity` fallback, `TacticalSpatialLanguage` fallbacks, `ConvoPlanFamily` player-prompt pool collision fix, `Input_Presentation` hungry offer consent trigger, `ResponseCatalog_Core` `combatTagTeamStomp` condition field, `health_and_knox` `medicalBandageStatus`, `conflict_and_reactions` & `lifecycle_and_core` & `wounds_and_kills` variants). Commits: Core `8a8239b2`, PH `9b1c228dd`. |
| B2 | DONE | Added canonical zero-allocation sort comparators (`compareAsc`, `compareDesc`, `compareStringAsc`, `compareMixedAsc`, `compareIdAsc`, `compareIdSafeAsc`) and primitives (`isFinite`, `finite`, `clamp`, `trim`, `shallowCopy`, `nowMs`, `worldAgeHours`) to `PC_Util.lua` (with `PNC_Core.lua` delegation), deduplicating 245 files across all 4 repos (`-752 LOC`, Kahlua2-clean). Commits: Core `86beaed0`, MS `69366e8`, DT `588fbdd5`, PH `a20e7f2ab`. |
| B3 | DONE | Compacted & lazy-hydrated `PNC_AnimationDebugCatalog.lua` (`17,501 → 371 LOC`) and `PNC_PlayerAnimationDebugCatalog.lua` (`40,782 → 547 LOC`) inside `ProjectHoomans` with 100% bit-for-bit verified entry equality (`-57,365 LOC`, `-2` monoliths, zero boot table allocations). Commit: PH `d2f393a1d`. |
| B4 | DONE | Deleted dead `PNC_NeedsDebugWindow.lua` (`227 LOC`) and `PNC_SkillsWindow.lua`, consolidated 6 `ArchetypeExtensions/*.lua` into `PNC_ArchetypeExtensions.lua`, folded `PNC_InventoryTransferEndpoint/_Trade.lua` and `PNC_MapHoomansMenu.lua`, consolidated 3 `NPCAuthoring` preview micro-files into `PNC_NPCAuthoringPreviewHelpers.lua`, updated `DynamicTrading` trade endpoint test directly onto `PsychopatzTradeEndpoint`. Commits: PH `dc9f9a8ff`, DT (B6). |
| B5 | DONE | Pruned 5 dead `ConvoEngine` orphan files (`SpeechRealization/Families/{Status,Social,Conversation}.lua`, `SpeechRealization_FamilyBuilders.lua`, `UI/StaticSuggestions.lua`), compacted both `Index/Director.lua` monoliths (`psychopatzCore` `1,121 → 69 LOC`, `ProjectHoomans` `2,065 → 96 LOC`), and merged 6 `psychopatzCore` pattern packs (`3,044 LOC`) into `CommonPatterns.lua` (`100 LOC`, 85 patterns bit-for-bit verified). Commits: Core `36437465`, PH `3e4a5fe03`. |
| B6 | DONE | Full sequential 4-repo `--suite all` (`100% PASS`), `test_lua_require_cycles.py` (`OK`), `cross_mod_contract_audit.py` (`0` critical defects), strict `refactor_ratchet.py` (`9/9 IMPROVED`), `PROGRESS.md` finalized. |

## Final Snapshot (Phase B Closeout — 2026-12-25)

| Repo | Final HEAD | Lua Files | Lua LOC | <35 LOC | Fwd Stubs | Micro | >600 LOC | Orphans? | Legacy | table.sort | Closures | Stray | Jobs/ |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `psychopatzCore` | `36437465` (+B6 doc) | 765 | 168,830 | 27 | 0 | 13 | 1 | 1 | 1 | 0 | 0 | 0 | 1 |
| `MarketSense` | `69366e8` | 127 | 27,017 | 1 | 0 | 1 | 1 | 1 | 0 | 0 | 0 | 0 | 0 |
| `DynamicTrading` | `588fbdd5` (+B6 test) | 179 | 41,475 | 11 | 0 | 1 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| `ProjectHoomans` | `3e4a5fe03` | 3,374 | 621,270 | 252 | 23 | 110 | 1 | 1 | 15 | 0 | 0 | 0 | 1 |
| **TOTAL** | - | **4,445** | **858,592** | **291** | **23** | **125** | **3** | **3** | **16** | **0** | **0** | **0** | **2** |

### Cumulative Baseline (A0) -> Phase B Closeout (B6) Scorecard (`--strict` PASS — 9/9 IMPROVED)

| Metric | Baseline (A0) | Final (B6) | Delta | Status |
| --- | ---: | ---: | ---: | --- |
| `lua_files` | 4,675 | 4,445 | `-230` (`-4.9%`) | IMPROVED |
| `lua_loc` | 926,162 | 858,592 | `-67,570` (`-7.3%`) | IMPROVED |
| `tiny_files` (`<35 LOC`) | 682 | 291 | `-391` (`-57.3%`) | IMPROVED |
| `forwarding_stubs` | 322 | 23 | `-299` (`-92.9%`) | IMPROVED |
| `monoliths` (`>600 LOC`) | 145 | 3 *(pure data/story packs)* | `-142` (`-97.9%`) | IMPROVED |
| `suspect_orphans` | 36 | 3 *(1 test-only, 2 auto-loaded)* | `-33` (`-91.7%`) | IMPROVED |
| `legacy_marker_files` | 126 | 16 | `-110` (`-87.3%`) | IMPROVED |
| `bare_table_sort_hits` | 738 | 0 | `-738` (`-100.0%`) | IMPROVED |
| `inline_sort_closure_hits` | 566 | 0 | `-566` (`-100.0%`) | IMPROVED |
| `stray_media_artifacts` | 1 | 0 | `-1` (`-100.0%`) | IMPROVED |
| `jobs_doc_folders` (active) | 64 | 2 | `-62` (`-96.9%`) | IMPROVED |

### Final Automated Verification (B6 — 100% PASS Across All 4 Repos)
- `psychopatzCore`: `PASS 40/40 lua | py=19/19 | tier0=17/17`
- `MarketSense`: `PASS 18/18 lua | 2/2 python-tools | tier0=17/17`
- `DynamicTrading`: `PASS 20/20 lua | tier0=17/17`
- `ProjectHoomans`: `PASS 106/106 lua | py=1/1 | tier0=17/17` *(up from `65/106` at A0 baseline)*
- `test_lua_require_cycles.py`: `2/2 OK` (zero circular `require()` cycles across all 4 repos)
- `cross_mod_contract_audit.py`: `missing_requires=0`, `wrong_side_requires=0`, `case_mismatch_requires=0`, `style_mismatches=0`, `split_traps=0`, `bad_glyphs=0`, `mock_drift=0`
- `refactor_ratchet.py --compare ratchet_baseline.json --strict`: `PASS` (`9/9 IMPROVED`)

---

## Phase C — Plug-and-Play Self-Registering Registry Standardization (C1–C5 — 2026-12-25)

| Step | Status | Summary |
| --- | --- | --- |
| C1 | DONE | Built [PC_Registry.lua](../../Contents/mods/PsychopatzCore/42.23/media/lua/shared/PsychopatzCore/Collections/PC_Registry.lua) — zero-per-tick-overhead registry factory with lazy compile-once sorted arrays & O(1) secondary indexes, mod-load-order-independent `:Extend()`, `GetOrFallback()` save-removal safety, `PC_Util.safeBoundary` fault isolation, and global `PsychopatzCore.Registry.AuditAll()` introspection. Verified in `kernel_runtime_transport_extended_test.lua`. Commit: Core `bc4c2df4`. |
| C2 | DONE | Added `FoundationRegistry.DefinePatterns` / `PsychopatzCore.ConvoEngine.Patterns.Define` DSL and split `CommonPatterns.lua` into 3 readable self-registering domain packs (`GreetingAndSocial.lua`, `IdentityAndPersonal.lua`, `WorldAndNeeds.lua`); replaced static generated `Index/Director.lua` snapshots with `PC_Registry`-backed `DirectorIndex.lua` (auto-compiling `byActivity`, `byDomain`, `byEventType`, `byKind`, `byMemory`, `byStimulus`, `byTopic`). Commits: Core `2ec4e0da`, PH `74442ca02`. |
| C2b | DONE | Added automatic condition-field discovery (`Dialogue._conditionFields`), variant `meta` tags (`acceptsGift` on `ph_off_hungry`), and `Dialogue.Define` `poolMeta` (`offers`, `presentationClass`) in `Dialogue_Compile.lua`; deduplicated `PASSTHROUGH_FIELDS` in `ResponseCatalog_Core.lua` and added `DefineBlueprint` / `BindPool` to `ResponseCatalog_PoolOffers.lua`. Commits: Core `68db187b`, PH `6da10b8ce`. |
| C3a | DONE | Added `MS_PricingRegistry.lua` (replacing 12-branch `if/elseif` switch in `MS_PricingRaw.lua`) and `MS_SignatureRegistry.lua` (plug-and-play root + fallback tag signatures in `MS_Classifier.lua`), with `safeBoundary` containment for third-party addons. Commit: MS `81fe2ad`. |
| C3b | DONE | Backed `PC_CapabilityCatalog.lua` with `PC_Registry` and split into 3 domain slices (`PC_Cap_CoreRuntime`, `PC_Cap_SocialAndActors`, `PC_Cap_WorldAndTools`) + `Kernel.RegisterCapability` / `RegisterPack`; built `PNC_SocialEventRegistry.lua` and split `PNC_SocialEventDefinitions.lua` into self-registering domain packs (`CombatAndHealth`, `SocialAndEmotes`). Commits: Core `33edf43d`, PH `d5c3f2012`. |
| C4 | DONE | Backed `PsychopatzWorldLootSourceRegistry`, `PsychopatzItemCodecRegistry`, `FluidCommerceRegistry`, and `PNC_BehaviorRegistry` (with `safeBoundary` addon tick containment) onto `PC_Registry`; added 1-page copy-paste modder reference `Docs/MODDER_EXTENSIONS.md`. |
| C5 | DONE | Full sequential 4-repo `--suite all` (`40/40` Core, `18/18` MS, `20/20` DT, `106/106` PH), `test_lua_require_cycles.py` (`2/2 OK`), `cross_mod_contract_audit.py` (`0` critical defects), strict `refactor_ratchet.py` (`9/9 IMPROVED`). |

---

## Phase D — Modder Tooling, Remaining Registries & Zero-Monolith Polish (D1–D6 — 2026-12-26)

| Step | Status | Summary |
| --- | --- | --- |
| D1 | DONE | Added lazy-loaded [PsychopatzRegistryAuditWindow.lua](../../Contents/mods/PsychopatzCore/42.23/media/lua/client/PsychopatzCore/UI/PsychopatzRegistryAuditWindow.lua) registered in `PsychopatzDebugHub` (`psychopatz.registries.audit`) for live in-game inspection of all `PC_Registry` instances, owners, queued `:Extend()` patches, rejected entries, and `DEGRADED` boundary callbacks. Commit: Core `133638e2`. |
| D2 | DONE | Migrated `PsychopatzTraitRegistry`, `MarketProfileRegistry`, `MarketEventRegistry`, `PNC_FacilityDefinitions_Core`, and `PNC_NeedsDefinitions` onto `PC_Registry` (with `:Extend()` and `AuditAll()` visibility). Commits: Core `2b2b4202`, DT `61bcdb03`, PH `6d9f3cbaf`. |
| D3 | DONE | Stripped retired `.convo` `CONVO_PLANS` extractors from `ConvoPlanFamily.lua` (`549 → 257 LOC`, `-292 LOC`). Commit: PH `eba1844f9`. |
| D4 | DONE | Built `psychopatzCore/tools/validate_expansion.py` one-command expansion validator (Lua 5.1 syntax, Kahlua2/B42 rules, pure ASCII, server role guard, headless `PC_Registry` + `Dialogue` + `DialogueStories` audit, `--self-test`). Commit: Core `9ad3d44a`. |
| D5 | DONE | Split final 3 `>600 LOC` data/story packs (`social_core_stories.lua`, `world_and_camp.lua`, `MS_PricingConfig_Data.lua`), reducing ecosystem `monoliths` from **145 → 0 (`-100.0%`)** across all 4,461 Lua files. |
| D6 | DONE | Full sequential 4-repo `--suite all` (`40/40` Core, `18/18` MS, `20/20` DT, `106/106` PH), `test_lua_require_cycles.py` (`2/2 OK`), `validate_expansion.py --self-test` (`PASS`), strict `refactor_ratchet.py` (`9/9 IMPROVED`, `monoliths=0`, `table.sort=0`, `lua_loc=-65,923`). |
