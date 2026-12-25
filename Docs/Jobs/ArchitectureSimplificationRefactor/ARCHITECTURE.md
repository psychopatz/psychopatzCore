# Architecture Simplification Refactor — Target Architecture

## Ecosystem Dependency Graph (Strict One-Way Flow)

```
psychopatzCore  (portable mechanisms, runtime role, transport, tick/event bus, storage, ConvoEngine core, UI primitives)
       ↓
  MarketSense   (immutable intrinsic prices, item taxonomy, availability, read-only catalog queries & Economy Studio)
       ↓
DynamicTrading  (DTCommon + DTAbstract standalone; DTLive optional expansion; merchant stock/treasury/scarcity/trade authority)
       ↓
ProjectHoomans  (PNC NPC simulation, pathing, combat, work/facilities, factions, colonies, companion orders, Hoomans dialogue/UI)
```

Cross-repo contract edits strictly flow top-down: `psychopatzCore` → `MarketSense` → `DynamicTrading` → `ProjectHoomans`.

## Post-Refactor Structural State (Waves A0–A6)

- **Zero runtime `>600 LOC` monoliths** across all 4 repositories (`145 → 8`, where the 8 remaining `>600 LOC` files are exclusively generated/static data catalogs: Core `Index/Director.lua`, `Patterns/Common/GreetingWhatsUp.lua`, `Dialogue/Stories/social_core_stories.lua`; MarketSense `Pricing/MS_PricingConfig_Data.lua`; ProjectHoomans `PNC_PlayerAnimationDebugCatalog.lua`, `PNC_AnimationDebugCatalog.lua`, `Index/Director.lua`, `Dialogue/Stories/world_and_camp.lua`).
- **Zero bare `table.sort` calls (`738 → 0`) and zero inline sort closures (`566 → 0`)** across all 4 repositories.
- **Zero forwarding stubs in Core (`19 → 0`), MarketSense (`3 → 0`), DynamicTrading (`0`), and 91.6% reduction ecosystem-wide (`322 → 27`)**, with `<35 LOC` files reduced `682 → 303 (-55.6%)`.
- **Single SP/MP authority:** `0` raw `isServer()`/`isClient()` calls in `psychopatzCore` (outside `PC_RuntimeRole.lua`) and `DynamicTrading`.
- **Zero stray `media/` artifacts (`1 → 0`), `88.1%` fewer legacy-marker files (`126 → 15`), and completed historical `Jobs/` archived cleanly (`64 → 2` active).**

## Core Architectural Invariants


1. **Zero Pre-Publication Shims or Legacy Compatibility Layers:**
   - None of the 4 mods are published on Steam Workshop yet.
   - Delete obsolete modules, forwarding stubs, v1/v2 migration branches, and `*Legacy*`/`*Compat*`/`*Shim*` wrappers immediately after updating all callers in the same wave.
   - Preserve genuine third-party mod adapters under `Compatibility/Mods/`, `PNC/Core/Compatibility/`, and `Dialogue/Compat/` (plus Core `DialogueCompat.lua`).
2. **Cohesive Granularity (`100–350 LOC` target):**
   - Eliminate pure re-export forwarding stubs (`322` baseline) by rewiring callers directly to canonical modules or collapsing trivial wrapper chains.
   - Consolidate fragmented `<35 LOC` runtime micro-helpers into their owning subsystem modules (excluding CodeBuilder-owned `Generated/` packs and declarative data packs).
   - Decompose `>600 LOC` runtime monoliths into cohesive `<= 350 LOC` modules behind stable public facades (`>= 40 LOC`, never creating new `<35 LOC` forwarding stubs or circular `require()` cycles).
3. **Kahlua2 / Build 42 Determinism & Safety:**
   - Zero bare `table.sort(...)` calls (`738` baseline) and zero inline sort closures (`566` baseline): use `PsychopatzCore.Util.sort` (`PC_Util.sort`) or `PNC.Core.Sort` (and `MS_Sort` / `PC_Util.sort` in MarketSense) with module-level static comparators enforcing strict weak ordering and deterministic tie-breakers.
   - Single SP/MP authority (`PC_RuntimeRole` / `PC_Players`), readiness gating (`PC_WorldReadiness`), flat payloads, `WorldAgeHours` clocks, and boundary-only `safeBoundary`.
   - Never stage temporary directories (`*.tmpdir`) or stray artifacts (`.codebase-memory`) inside `Contents/mods/**/media/`.
4. **CodeBuilder Authority:**
   - Never hand-edit CodeBuilder-generated Lua/translation files under `Generated/` or `Translate/` owned by `reconcile.py`.
5. **Anti-Spaghetti Monotonic Ratchet:**
   - Every wave must pass:
     ```bash
     python3 /home/psychopatz/Zomboid/Workshop/psychopatzCore/tools/refactor_ratchet.py \
       --compare /home/psychopatz/Zomboid/Workshop/psychopatzCore/Docs/Jobs/ArchitectureSimplificationRefactor/ratchet_baseline.json \
       --strict
     ```
   - Ratcheted metrics (`lua_files`, `lua_loc`, `tiny_files`, `forwarding_stubs`, `monoliths`, `suspect_orphans`, `legacy_marker_files`, `bare_table_sort_hits`, `stray_media_artifacts`) must never regress above baseline.
