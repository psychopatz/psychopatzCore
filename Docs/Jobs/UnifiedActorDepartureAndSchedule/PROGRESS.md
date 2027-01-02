# Unified Actor Departure, Schedule Cadence & Force-Leave — Progress

## Current Status
**`READY FOR USER LIVE TEST`**

All four implementation phases (`Phase 0`–`Phase 4`) across **`psychopatzCore`**, **`ProjectHoomans`**, and **`DynamicTrading`** (`DTCommon`, `DTAbstract`, `DTLive`) are complete, verified with Kahlua2/Lua-5.1 static lint, compiled NLP/lexicon `--check`, Tier-0 gates, EN+TL Dialogue parity checks, a 36-case contrastive NLU evaluation gate (`36/36`, `0` OOD false positives), and dependency-ordered local commits on `main`.

## Phase Tracker
- [x] **Phase 0** — Full-Codebase Read-Only Discovery, Split-System Audit & Plan Polish
- [x] **Phase 1** — `psychopatzCore` Agnostic Departure Engine (`ActorDeparture`, Sandbox options + EN/TL Build 42 JSON translations, `core.rendezvous`/`core.group_journey`, `SocialConsequences`, `CoreDepartureTopics` + Tier-1 patterns, `ActorDepartureServer`/`Client`, EN/TL `actor_departure` pools, 3 compiled NLP packs)
- [x] **Phase 2** — `DynamicTrading` Adoption (`DTCommon_TraderDepartureProvider` at priority `95`, `plannedNextSettlementID` pre-selection + `CoreActorPolicy`/`TraderCodec`/`StorageSync` persistence & MP projection, `0.05h` cadence tick, `DTLive` `isConversationHeld`/`ReleaseConversationHold` & `mobile.visit` sync, `dt.rendezvous_departing_soon` incoming radio call, `DTCommon_TraderConvoDeparture`, Strike-3 walk-away routing, legacy topic/dataset unification, EN/TL `trader_departure` pools)
- [x] **Phase 3** — `ProjectHoomans` Non-Trader Adoption (`PNC_ActorDepartureBridge` + `_Providers` for `ph.ambient_visit` at priority `50`, `ph.settlement_visit` at priority `40` skipping `dynamicTrading` factions, proximity-safe `SpeechTransport` bark emitter at priority `90`, `PNC_ConvoDepartureShortcuts` for `semantic_hub.whats_up` + `packing_up` promotion & urgent opening, `DTLive` commercial visit duration alignment in `MobileSettlementVisitService_Arrival`, unified Strike-3/fedUp storm-out across `CoreSocialBridge` + `ApplySocialEvent`, `6h` re-entry gate, `ResolvePerimeterPoint` base ejection, `MAX_DURATION_HOURS = 48`, MP server file guard updated `1097 -> 1099`)
- [x] **Phase 4** — 36-Case Contrastive NLU Eval Gate (`schedule_and_departure.json`), Cross-Repo Verification, Kahlua2 Lint & Dependency-Ordered Local Commits

## New Modular Files & LOC Health (All `<= 350` LOC, `0` Kahlua Errors/Warnings)
| Repo | File | LOC |
| :--- | :--- | ---: |
| `psychopatzCore` | `shared/PsychopatzCore/Actors/PsychopatzActorDeparture.lua` | 348 |
| `psychopatzCore` | `shared/PsychopatzCore/Actors/PsychopatzActorDeparture_Actions.lua` | 210 |
| `psychopatzCore` | `shared/PsychopatzCore/Actors/PsychopatzActorDeparture_Format.lua` | 223 |
| `psychopatzCore` | `shared/PsychopatzCore/Actors/PsychopatzActorDeparture_RendezvousProvider.lua` | 155 |
| `psychopatzCore` | `shared/PsychopatzCore/ConvoEngine/Topics/CoreDepartureTopics.lua` | 313 |
| `psychopatzCore` | `shared/PsychopatzCore/ConvoEngine/Topics/CoreDepartureTopics_Patterns.lua` | 84 |
| `psychopatzCore` | `server/PsychopatzCore/Actors/PsychopatzActorDepartureServer.lua` | 215 |
| `psychopatzCore` | `client/PsychopatzCore/Actors/PsychopatzActorDepartureClient.lua` | 191 |
| `ProjectHoomans` | `server/PNC/World/PNC_ActorDepartureBridge.lua` | 283 |
| `ProjectHoomans` | `server/PNC/World/PNC_ActorDepartureBridge_Providers.lua` | 199 |
| `ProjectHoomans` | `shared/PNC/ConvoEngine/Topics/PNC_ConvoDepartureShortcuts.lua` | 132 |
| `DynamicTrading` | `shared/DTCommon/DTCommon_TraderDepartureProvider.lua` | 347 |
| `DynamicTrading` | `client/DTCommon/Conversation/DTCommon_TraderConvoDeparture.lua` | 185 |

## Verification Gate Summary (2027-01-02)
- **NLP Compilers (`psychopatzCore`):**
  - `compile_lexicon.py --all --check`: **PASS** (`TimeAndScheduleLexicon_EN.lua`, `SurfaceDepartureEn.lua`, `0` collisions, `0` era leaks)
  - `compile_intent_dataset.py --all --check`: **PASS** (`ScheduleAndDeparture_EN.lua`: `4` intents, `63` phrases, `bench=63/63 100.0%`, `gib=0/4`; `DynamicTrading/IntentDataset_EN.lua`: `32` intents, `231` phrases, `bench=226/231 97.8%`, `gib=0/4`)
- **Contrastive NLU & Shortcut Audits (`convo_sandbox.py --strict`):**
  - `eval_suites/schedule_and_departure.json`: **36/36 (100.0%)**, OOD false positives `0/3` (verified `WHEN_LEAVING`, `EXTEND_STAY`, `DISMISS_POLITE`, `FORCE_LEAVE` vs `HOSTILE_REMARK`, `DEESCALATE`, `FAREWELL`, `STAY`, `SURVIVAL_DURATION`, `FOLLOW`, `BOARD_VEHICLE`, `destination`, and 1993 OOD controls)
  - `eval_suites/e7b_knowledge_packs.json`: **69/69 (100.0%)**, OOD FP `0/5`
  - `eval_suites/profanity_and_insults.json`: **30/30 (100.0%)**, OOD FP `0/0`
  - `--audit-shortcuts --strict`: **PASS** (`errors=0`, `warnings=0`)
- **Lua Test Suites & Tier-0 Gates:**
  - `psychopatzCore`: `--affected` **PASS 16/16 | tier0=18/18**; `--domain actors` **PASS 8/8 | tier0=18/18** (`dialogue_quality` `violations=0`, `pz_verify_kahlua` PASS, `kahlua_load_order` PASS). *(Full suite: 84/86; 2 unrelated pre-existing failures outside task scope: `radio_os_core_test.lua:785` `walkie_hotbar_guard` and `world_knowledge_travel_extended_test.lua:1653` `vanilla_live_meta_events`.)*
  - `DynamicTrading`: Full suite **PASS 37/37 | tier0=18/18** (`dt_standalone` & `dt_expanded` profiles both PASS; `dialogue_quality` `violations=0`, `first_party_mocks` `0`, `pz_verify_kahlua` PASS).
  - `ProjectHoomans`: `actor_departure_and_stormout_test.lua` **PASS 1/1 | tier0=18/18**, `networking_sp_mp_bravo_test.lua` (`mp_server_file_guard` 1099) **PASS**, `--domain abstract_world_travel` **PASS 4/4**, `core_social_bridge_and_gift_matcher_test.lua` **PASS**, `social_relationships_charlie_test.lua` **PASS** (`dialogue_quality` `violations=0`, `pz_verify_kahlua` PASS, `contract_matrix` PASS). *(Unrelated pre-existing baseline failures outside task scope: `social_relationships_alpha::non_destructive_social_mutation`, `social_relationships_bravo::patience_mood_redundant_command`, `networking_sp_mp_alpha::{broadcast_media_reactions,choreography_transport}`.)*
- **Hygiene:** `pz_verify.py --kahlua --severity WARNING` (`0` errors, `0` warnings across all 13 new Lua modules), `git diff --check` clean across all 3 repos.

## Live In-Game Verification Checklist (For User)
1. **Sandbox Options:** Verify `PsychopatzCore` -> `Rendezvous Wait Hours` (default `3.0h`) and `Actor Stop Duration Hours` (default `4.0h`) appear cleanly in EN & TL.
2. **DynamicTrading (Standalone & Live):** Summon a caravan over radio -> verify `winding_down` / `packing_up` barks, `dt.rendezvous_departing_soon` incoming call with quick replies, 1x hold extension, urgent greeting on `packing_up`, and departure to the exact `plannedNextSettlementID` announced in Q&A.
3. **ProjectHoomans Visitors:** Invite a friendly survivor into a player base -> ask *"When are you leaving?"* via `What's up?` or typed chat -> test 1x extension, polite dismissal, harsh-weather force-leave (rep hit + perimeter walk-out + 6h re-entry block), and Strike-3 insult storm-out. Verify recruited colonists refuse `FORCE_LEAVE`.
