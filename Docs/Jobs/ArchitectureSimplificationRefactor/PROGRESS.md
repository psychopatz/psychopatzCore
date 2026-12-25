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
| A2 | DONE | Collapsed 295 forwarding stubs (`322→27`, `-91.6%`; Core/MS/DT `0`), 379 tiny files (`682→303`), `-457` Lua files (`4,675→4,218`), `0` new monoliths. Fixed 6 verifier-caught global-scope leaks (`luac5.1 -l` clean). All 4 suites + cycles + cross-mod audit green. Commits: MS `dc02cde`, DT `5c0094df`, PH `09be59883`, Core (this commit). |
| A3 | DONE | Eradicated ALL `738 → 0` bare `table.sort` calls (`-100%`) and ALL `566 → 0` inline sort closures (`-100%`) across all 4 repos using `PC_Util.sort` + static comparators (0 SWO bugs, 0 global leaks, 0 regressions). Commits: MS `647e10b`, DT `42444ec0`, PH + Core (this wave). |
| A4 | DONE | Unified Core (22 files) & DT (8 files) onto `PC_RuntimeRole` (0 raw `isServer`/`isClient` outside `PC_RuntimeRole`), fixed 3 Core authority bugs + `SETGLOBAL value` + 2 DT dead contract calls, dropped `legacy_marker_files` `126→16 (-87.3%)`, deleted dead `PNC_StartingCompanionSanitizer` (`orphans 36→13`). All 4 suites + cycles + cross-mod audit + ratchet PASS. |
| A5 | DONE | Decomposed ALL `136 / 136` runtime `>600 LOC` monoliths (`145 → 8` data-packs only, `-94.5%`): Core `56/56` (`14356aaf`, `-4,436 LOC`), MarketSense `13/13` (`14130ac`), DynamicTrading `9/9` (`713a758a`, `0` monoliths), ProjectHoomans `58/58` (`660d08266`, `0` regressions). `lua_files` `-211`, `lua_loc` `-3,564` vs baseline. |
| A6 | DONE | Removed stray `luac.out`, archived 62 completed/historical `Jobs/` folders into `Archive/Jobs/` (`64 → 2` active), reconciled `01_SYSTEM_MAP.md` & `ARCHITECTURE.md`. |
| A7 | IN_PROGRESS | Final full-ecosystem adversarial verification, full 4-repo suites, and closure. |
