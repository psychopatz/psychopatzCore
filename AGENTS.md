# PsychopatzCore — Agent Policy

## Durable-policy & ownership rules
- Keep `AGENTS.md` small and durable; put goal state, phases, Next Chunks, and progress in `Docs/Jobs/<Goal>/` (`ARCHITECTURE.md`, `ROADMAP.md`, `PROGRESS.md` — no `HANDOFF.md`; keep `/goal` prompts conversational).
- PsychopatzCore owns reusable mechanisms and portable contracts; product-specific gameplay rules belong in adopting repositories. Reuse public seams (`PC_Registry`, `PC_Util`, `PC_RuntimeRole`, `PC_WorldReadiness`, `PC_Transport`, `PC_TickBus`, `PC_EngineSignals`) instead of duplicating adopter state in Core.

## Unified SP/MP & Kahlua2 rules
- **Single authority:** Use `PC_RuntimeRole` (`HasServerAuthority`, `HasLocalClient`, `HasRemoteClients`, `IsLocalPlayer`) and `PC_Players` instead of raw `isServer()`/`isClient()`. Delete legacy branches/shims on clean-slate migrations.
- **Readiness, transport & signals:** Gate bootstrap on `PC_WorldReadiness` (`BOOTING -> PERSISTENCE_LOADED -> WORLD_ANCHORED -> SIMULATION_ACTIVE`; in SP defer `OnCreatePlayer` until `OnGameStart`). Route packets through `PC_Transport` (`SendToClient`/`SendToAuthority` with bounded non-reentrant `TickBus` loopback) and events through `PC_EngineSignals` + `PC_TickBus` (`TickBus`, `RenderBus`, `ZombieUpdateBus`, `ChunkLoadBus`).
- **Kahlua2 safety:** Use `PC_Util.sort` with static comparators (zero bare `table.sort`), zero hot-path allocations/closures, iterative loops, `PC_Util.hasMethod`/`className` over fragile `instanceof`, flat payloads (`assertFlatPayload`), `WorldAgeHours` clocks, and boundary-only `PC_Util.safeBoundary`.
- **B42 engine gotchas:** `instanceof` misses unexposed Java classes (e.g. `zombie.iso.Alarm` in SP) — check `pz-java-baseline` or `typeof(obj)`/`getClassSimpleName(obj)`. SP (`AmbientStreamManager`) and MP (`AmbientSoundManager`) can emit different Lua events (`OnWorldSound` vs `OnAmbientSound`).
- **Execution hygiene:** Work sequentially (no swarms); default to `rg` + targeted `read_file` (tight line ranges on >400 LOC files) for Lua/JSON discovery, reserving `codebase-memory-mcp` for `pz-java-baseline` and opt-in structural tracing. Search and reuse existing Core/MarketSense/adopter modules before adding new utilities or widgets.

## Unified Lua Dialogue & Extensible Registries
- **Self-registering registries (`PC_Registry`):** Author extensible registries via `PsychopatzCore/Collections/PC_Registry` (lazy compile-once sorted arrays/indexes, load-order-independent `:Extend()`, `GetOrFallback()` save-removal safety, `PC_Util.safeBoundary` fault isolation, and live Debug Hub inspection via `PsychopatzRegistryAuditWindow`). See `Docs/MODDER_EXTENSIONS.md`.
- **Unified Lua `Dialogue` standard (`0` `.convo` files; CodeBuilder retired):** Author **all** player-facing spoken dialogue, stories, and overlays as self-registering pure-data Lua packs under `media/lua/shared/<Mod>/Dialogue/{Social,Stories,Text/<LANG>}/` using `PsychopatzCore/ConvoEngine/Dialogue`, `DialogueStories`, and `DialogueCircle` (see `ConvoEngine/DIALOGUE_GUIDE.md`). Zero manual priority numbers (use `when` + `override / normal / fallback` tiers), pure ASCII (`-`), 1993 Knox Country voice, closed-end story leaves (`done = true` or valid `action`), `EN` + `TL` overlay parity, and zero inline spoken strings in logic/UI handlers.
- **Unified Primitive Feeling (`PsychopatzCore.Feeling`):** Emotional state across Core and all adopters standardizes on 12 canonical feelings in 4 families (`positive`: `happy|grateful|flirty|proud`; `vulnerable`: `sad|afraid|guilty`; `aversive`: `annoyed|angry|disgust|suspicious`; `baseline`: `calm`; 0 bytes persisted) + compositional `feeling.opener` / domain body / branching tails + `PsychopatzSocialNLU` / `SocialActRegistry` (`RegisterConsequenceHook`). Never create split demeanor enums or duplicate insult/social-act routers (see `Docs/Jobs/UnifiedPrimitiveFeeling/ARCHITECTURE.md`).
- Validate third-party/modder expansion packs with `python3 tools/validate_expansion.py <path>` and track cross-repo architecture health with `python3 tools/refactor_ratchet.py`.

## Canonical test suite
- Run `python3 tests/run_tests.py --suite all` (use `--domain`, `--case`, `--locate`, `--affected`, `--tier 0`, `--tier 3`).
- Place new Lua tests in `tests/domains/<domain>/*_test.lua` using `require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")` (no flat `*_smoke.lua`, no bare `table.sort`, no hardcoded `42.xx` paths, no phase-named files). Run `--rebuild-manifest` after adding/removing tests.
- On Build 42 Steam updates, run `python3 tools/test_kernel/py/b42_update_audit.py --refresh` (add `--write-snapshot` after fixing `BREAKING` drift).

## Git, runtime & publication
- Stay on existing `main` (never create branches across PsychopatzCore/ProjectHoomans/DynamicTrading). Verify local HEAD, dirty work, and worktrees first; preserve unrelated work; never blind-pull, force-push, reset, rebase, or auto-stash.
- Local commit != push != Workshop publication. Never push, publish Workshop content, or launch native Project Zomboid unless explicitly authorized.
