# Agent Runbook — Unified Conversation Surface & Medium-Aware Dialogue Adapter

## 1. Execution Discipline
- **Single-Agent Sequential Execution (No Swarms):** Execute phases strictly in dependency order: **`psychopatzCore` (`S1`) -> `ProjectHoomans` (`S2`) -> `DynamicTrading` (`S3`) -> Cross-Repo Closure (`S4`)**.
- **Retrieval Hygiene:** Prefer `codebase-memory-mcp` (`search_graph`, `get_file_outline`, `get_code_snippet`, `trace_path`) and bounded line-range reads over loading entire large files.
- **No Split Shims / No Dead Parallels:** When migrating `PsychopatzConversationView`, `PsychopatzConversationInline`, `PNC_InlineChat`, or `DTCommon_TraderConversation`, delete superseded private refresh loops, hardcoded role-label copies, and duplicate `MsgInput` builders in the same phase their callers migrate.
- **Watched `media/` Safety:** Never create temporary staging directories (e.g., `*.tmpdir`) inside `Contents/mods/**/media/`.

## 2. Coding & Runtime Invariants (All 3 Repos)
- **Single Authority (SP/MP):** Use `PsychopatzCore.RuntimeRole` and `PsychopatzCore.Players` — zero raw `isServer()`/`isClient()` or server-side `getSpecificPlayer(0)`.
- **Kahlua2 / Lua 5.1 Safety:**
  - Zero bare `table.sort` — use `PsychopatzCore.Util.sort` / `PNC.Core.Sort` with static module-level comparators (no inline sort closures).
  - Zero hot-path per-frame allocations or polling loops when state is clean; use event-driven dirty flags.
  - No `pcall`/`xpcall` for normal control flow; keep `safeBoundary` strictly at real external/mod boundaries with a brief reason comment.
  - Keep refactored modules cohesive (`<= 350 LOC` target).
- **ConvoDSL Authoring:** Author medium-aware lines in runtime `.convo` packs (`common/media/translation/{EN,TL}/ConvoBlocks/`) using canonical tokens (`speaker.*`, `listener.*`, `target.*`, `{slot.*}`, `{scene.location}`). Do not touch retired CodeBuilder tools.
- **Dual-Mode Isolation (`DynamicTrading`):** Verify both Standalone (`PNC == nil`) and Expanded (`DTHoomans`) profiles pass.

## 3. Canonical Test Commands
Run from each respective repository root:

### `psychopatzCore`
```bash
# After adding/removing tests:
python3 tests/run_tests.py --rebuild-manifest

# Focused during S1:
python3 tests/run_tests.py --domain social_conversation --domain convo_engine_semantics --domain radio_os

# Phase gate:
python3 tests/run_tests.py --tier 0
python3 tests/run_tests.py --suite all
```
- Place new Lua tests in `tests/domains/social_conversation/*_test.lua` using `require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")`.

### `ProjectHoomans`
```bash
# After adding/removing tests:
python3 tests/run_tests.py --rebuild-manifest

# Focused during S2:
python3 tests/run_tests.py --domain conversation_director --domain semantics_convo_engine

# Phase gate:
python3 tests/run_tests.py --tier 0
python3 tests/run_tests.py --suite all
```
- Place new Lua tests in `tests/domains/conversation_director/*_test.lua` using `require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")`.

### `DynamicTrading`
```bash
# After adding/removing tests:
python3 tests/run_tests.py --rebuild-manifest

# Focused during S3:
python3 tests/run_tests.py --domain conversation_radio_ui --domain dt_abstract_standalone --domain dt_hoomans_bridge

# Phase gate (covers DT_STANDALONE + DT_EXPANDED):
python3 tests/run_tests.py --tier 0
python3 tests/run_tests.py --suite all
```
- Place new Lua tests in `tests/domains/conversation_radio_ui/*_test.lua` using `require("tools.test_kernel.lua.kernel").forMod("DTCommon")`.

## 4. Test Authoring Rules (No Over-Mocking)
- Mock **only** the PZ engine UI/network boundary (`ISPanel`, `ISTextEntryBox`, `ISButton`, `sendClientCommand`, `getTimeInMillis`, `getCore`); load real `PsychopatzConversationHost`, `PsychopatzConversationSession`, `PsychopatzConversationView`, `PsychopatzConversationInline`, `PsychopatzActorKnowledgeClient`, `ConvoDSL`, `PNC_InlineChat`, and `DTCommon_TraderConversation` modules.
- No flat root `*_smoke.lua`, no hardcoded `42.xx` paths in tests, no phase-named test files (`s1_*`, `s2_*`).

## 5. Git & Runtime Boundaries
- Stay on existing `main` in all 3 repositories (never create branches).
- Preserve any unrelated dirty work; stage only phase-owned paths (`git add <explicit paths>`, never `git add -A`).
- Run `git diff --check` before every local commit.
- Update `PROGRESS.md` and `HANDOFF.md` at every phase gate with exact verified SHAs and test counts.
- Never push, force-push, rebase, amend shared history, stash blindly, publish Workshop content, or launch native Project Zomboid unless explicitly authorized.
