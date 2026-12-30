# Architecture Simplification Refactor — Roadmap (A0–A7)

## Orchestration Topology
- **Master Orchestrator (`Neon High`):** Sole architect, lock manager, ratchet gatekeeper, cross-repo seam owner, doc maintainer, and local git committer.
- **Scoped Workers & Independent Verifiers (`Helium Low/Medium/High`):** File-locked disjoint workers + fresh independent adversarial verifiers at wave gates.
- **No `HANDOFF.md`:** `PROGRESS.md` is the single live state ledger.

## Waves

### A0 — Baseline Verification & Job Seeding
- Verify clean git status on `main` across all 4 repos.
- Run `refactor_ratchet.py --compare ratchet_baseline.json --strict`, `test_lua_require_cycles.py`, `cross_mod_contract_audit.py`, and all 4 repo test suites to lock exact baseline pass/fail counts.
- Audit all ratchet categories (`stray`, `orphans`, `legacy`, `stubs`, `micro`, `sorts`, `monoliths`).
- Author `ARCHITECTURE.md`, `ROADMAP.md`, `PROGRESS.md` and commit A0 baseline in `psychopatzCore`.

### A1 — Stray Media, Dead/Orphan Purge & Pre-Publication Legacy Cleanup
- Delete `ProjectHoomans/Contents/mods/ProjectHoomans/42.23/media/lua/.codebase-memory`.
- Verify and delete dead/orphan Lua files (`PNC_InventoryUI_List/*`, dead `PNC_InventoryUI_Model/*`, `MS_TagTaxonomy_Data.lua`, dead stubs/orphans across Core, MS, PH), rewiring any test-only callers.
- Remove genuine pre-publication legacy/compat shims and dead fallback branches (`legacy` hits across Core, MS, DT, PH) while preserving real third-party mod compat frameworks (`DialogueCompat.lua`, `PNC_Compatibility_*`, `Compatibility/Mods/`, `Dialogue/Compat/`).
- Gate: full 4-repo tests (zero regressions), `cross_mod_contract_audit`, `test_lua_require_cycles`, `refactor_ratchet --strict`, independent verifier pass, local commits.

### A2 — Forwarding Stubs (`322` → `0`) & `<35 LOC` Micro-Helper Consolidation
- Order: `psychopatzCore` → `MarketSense` → `DynamicTrading` → `ProjectHoomans`.
- Collapse all forwarding stubs by rewiring all cross-repo `require()` callers to canonical targets (and updating `test_manifest.json` / tests as needed) and deleting stub files.
- Consolidate fragmented runtime `<35 LOC` micro-helpers into cohesive owning modules (excluding CodeBuilder-owned `Generated/` and genuine tiny data packs).
- Gate: full 4-repo tests, require-cycle check, cross-mod contract audit, `refactor_ratchet --strict`, independent verifier pass, local commits.

### A3 — Bare `table.sort` (`738` → `0`) & Inline Closure (`566` → `0`) Eradication
- Order: `psychopatzCore` → `MarketSense` → `DynamicTrading` → `ProjectHoomans`.
- Replace every bare `table.sort(...)` with `PC_Util.sort` / `PsychopatzCore.Util.sort` / `PNC.Core.Sort` (or MarketSense deterministic sort helper) using module-level static comparators with strict weak ordering and deterministic tie-breakers.
- Eliminate all inline sort closures.
- Gate: full 4-repo tests, `tier0` static gates, `refactor_ratchet --strict`, independent verifier pass, local commits.

### A4 — Cross-Repo Seam, Split-System & Authority Cleanup
- Eliminate duplicated state/helpers and cross-repo boundary leaks across `psychopatzCore` seams, `MarketSense`, `DynamicTrading` (`DTCommon`/`DTAbstract`/`DTLive`), and `ProjectHoomans` (`ConvoEngine`/`Dialogue`, `PNC` authority/networking/radio/inventory seams).
- Clean remaining genuine legacy branches identified in `legacy` audit and fix high-impact broken contracts surfaced by `cross_mod_contract_audit.py`.
- Gate: full 4-repo tests, `cross_mod_contract_audit`, `refactor_ratchet --strict`, independent verifier pass, local commits.

### A5 — `>600 LOC` Monolith Decomposition into Cohesive `<= 350 LOC` Modules
- Order: `psychopatzCore` → `MarketSense` → `DynamicTrading` → `ProjectHoomans`.
- Decompose runtime `>600 LOC` god-files into cohesive `100–350 LOC` role-based modules behind stable public facades (`>= 40 LOC`, zero circular requires, zero new stubs).
- Respect CodeBuilder ownership for generated data files (`Patterns/`, `Index/Director.lua`, `PNC_PlayerAnimationDebugCatalog.lua`, etc.) — do not hand-split CodeBuilder-owned generated artifacts.
- Gate: full 4-repo tests, require-cycle check, cross-mod contract audit, `refactor_ratchet --strict`, independent verifier pass, local commits.

### A6 — Documentation & Stale `Jobs/` Archival / Reconciliation
- Prune/archive completed stale `Jobs/` folders across `psychopatzCore` (6), `DynamicTrading` (8), and `ProjectHoomans` (50) where superseded, keeping active jobs and durable architecture docs clean.
- Reconcile `ProjectHoomans/docs/01_SYSTEM_MAP.md` and `ARCHITECTURE.md` with post-refactor module paths and boundaries.
- Gate: verify no broken doc/test references, `refactor_ratchet --strict`, local commits.

### A7 — Final Full-Ecosystem Verification & Closure
- Fresh independent `Helium High` adversarial verification across all 4 repos.
- Run full `tests/run_tests.py --suite all` across all 4 repos, `test_lua_require_cycles.py`, `cross_mod_contract_audit.py`, `git diff --check`, and final `refactor_ratchet.py --compare ratchet_baseline.json --strict`.
- Update `PROGRESS.md` with final before/after scorecard and commit final docs.
