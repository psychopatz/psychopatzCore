# Roadmap — Unified Primitive Feeling & Compositional Social Dialogue

Follows `Docs/Jobs/UnifiedPrimitiveFeeling/ARCHITECTURE.md`. Every phase keeps `PsychopatzCore`, `DynamicTrading` (`DT_STANDALONE` + `DT_EXPANDED`), and `ProjectHoomans` passing their full canonical test suites with zero split demeanor systems and zero persisted save bloat.

---

## Phase F0 — Canonical Architecture & Cross-Repo Doc Freeze
- [x] Author `Docs/Jobs/UnifiedPrimitiveFeeling/{ARCHITECTURE,ROADMAP,PROGRESS}.md`.
- [x] Document the 12 canonical feelings, 4 families, 3 intensities, compositional fallback ladder, and anti-split contract in `ConvoEngine/DIALOGUE_GUIDE.md`.
- [x] Add durable cross-repo pointers in `psychopatzCore/AGENTS.md`, `DynamicTrading/AGENTS.md`, `DynamicTrading/Docs/portable_social_state_trader_adoption/ARCHITECTURE.md`, `ProjectHoomans/AGENTS.md`, and `ProjectHoomans/docs/Systems/EmergentSocialDialogue.md`.

**Gate F0:** Any future LLM opening any of the three repos immediately discovers `PsychopatzCore.Feeling` as the single emotional primitive and knows not to build split demeanor enums or duplicate insult counters.

---

## Phase F1 — Core `PsychopatzCore.Feeling` Primitive & `Dialogue` Integration
- [x] Add `42.23/media/lua/shared/PsychopatzCore/Actors/PsychopatzFeeling.lua` (purely additive, Kahlua2-safe, 0 bytes persisted):
  - Canonical constants: 12 feelings, 4 families, 3 intensities, valid sources.
  - Bounded RAM stimulus store with lazy `WorldAgeHours` decay + LRU cap + `Reset()` on unmount/`OnMainMenuEnter`.
  - 4-layer deterministic `Feeling.Resolve(actor, targetOrCtx, opts)` (Stimulus > Relationship/Patience > World/Survival > 7-Axis Personality Filter).
  - `Feeling.RecordStimulus(...)`, `Feeling.ApplyToDialogueContext(ctx, resolved)`, `Feeling.Explain(resolved)`.
  - `Feeling.AuditCoverage(poolList)` producing the 12-feeling × family coverage matrix.
- [x] Register `feeling`, `feelingFamily`, and `feelingIntensity` via `Dialogue.RegisterConditionField(...)` (auto-scored specificity ladder: `feeling + voiceRegister` > `feeling` > `feelingFamily` > `stance` > `fallback`; zero manual priority numbers).
- [x] Unit tests in `tests/domains/actors/feeling_primitive_test.lua` verifying:
  - 0-byte persistence invariant (`PsychopatzActorPersistence` untouched).
  - Same stimulus produces distinct feelings across personality archetypes.
  - Lazy decay over `WorldAgeHours` without `OnTick`.
  - Fallback ladder selection order and `DialogueQualityAudit` compatibility (`>= 80`).

**Gate F1:** `python3 tests/run_tests.py --suite all` green in `psychopatzCore`; all 12 feelings deterministically reachable and explainable.

---

## Phase F2 — Core 12-Feeling Openers, Emotional NLU Acts & Social Act Transitions
- [x] Add Core pure-data Lua pack `common/media/lua/shared/PsychopatzCore/Dialogue/Social/feeling_openers.lua` (+ `Text/TL/` overlay):
  - `feeling.opener` covering all 12 feelings × `voiceRegister` (`warm | mercantile | rough | guarded | tactical`) in grounded 1993 Knox Country voice.
  - `feeling.reaction` micro-reactions for quick emotional feedback.
- [x] Expand `PsychopatzSocialNLU.lua` + `SocialActRegistry.lua` + `social_acts.lua` (+ `Text/TL/` overlay) with emotional player acts (`FLIRT`, `COMFORT`, `JOKE`, `BRAG`, `MOCK`, `CONFESS`) wired to `Feeling.RecordStimulus` transition rules.
- [x] Wire `PsychopatzActorSocialServer` / `DialogueTurn` / `ConvoSession` to inject `Feeling.ApplyToDialogueContext` automatically and compose optional `feeling.opener` + domain body + branching follow-ups.
- [x] Add Tier-0 / coverage test asserting `12/12` Core feeling opener coverage and zero unknown `when` keys.

**Gate F2:** `psychopatzCore` full suite + `DialogueQualityAudit` >= 80 + `12/12` Core feeling coverage matrix green.

---

## Phase F3 — DynamicTrading Unification & Trading Sandbox Parity
- [x] Refactor `DTCommon_TraderDemeanor.lua` & `trader_social_demeanor.lua` to eliminate the DT-only 5-demeanor split (`folksy|hustler|gruff|wary|proud`) and duplicate `insultCount`:
  - Delegate all feeling resolution to `PsychopatzCore.Feeling`.
  - Route insults, threats, apologies, compliments, gifts, flirts, jokes, and comfort through `SocialActRegistry` + `PsychopatzActorSocialServer`.
  - Attach DT trade consequences (hostile cutoff `fedUp`, haggle patience, deal warmth) via `SocialActRegistry.RegisterConsequenceHook("DTCommon.TraderSocial", ...)`.
  - Move trader social reactions to additive `when = { role = "trader", feeling = ... }` / `feelingFamily = ...` entries in `social.act.*` and `dt.trader.*` (+ `TL` overlay parity).
- [x] Update `tools/trading_sandbox/` (`sandbox_live_convo.lua`, `sandbox_worker.lua`, `trading_sandbox_gui.py`):
  - Emit unified `[FEELING]` trace lines on every chat/trade/gift turn.
  - Expose a compact feeling/coverage inspector (live resolved feeling + `Feeling.AuditCoverage` matrix) alongside the existing standing presets (`Hostile | Stranger | Regular | Favorite`).
- [x] Verify `python3 tests/run_tests.py --suite all`, `tools/trading_sandbox/run.sh --audit --strict --rolls 10`, and live Tkinter GUI E2E test.

**Gate F3:** Zero DT-only demeanor enum or parallel insult counter; `DT_STANDALONE` + `DT_EXPANDED` tests 100% green; live sandbox parity verified.

---

## Phase F4 — ProjectHoomans Adoption & Cross-Repo Verification
- [x] Route `PNC_ScopedWorldEventDirector_Effects.lua` (`temporaryDemeanor`) and PH survival/moodle adapters into `PsychopatzCore.Feeling.RecordStimulus` / context inputs.
- [x] Expose `feeling` / `feelingFamily` predicates to `DialogueStories` and `DialogueCircle` bystander urge scoring so NPC<->NPC and group scenes branch naturally by feeling.
- [x] Surface `[FEELING]` trace + `Feeling.AuditCoverage` in `convo_sandbox` with identical format to `trading_sandbox`.
- [x] Run full test suites across `psychopatzCore`, `DynamicTrading`, and `ProjectHoomans`.

**Gate F4:** All three repositories consume one canonical `PsychopatzCore.Feeling` primitive with zero split demeanor systems and green cross-repo suites.
