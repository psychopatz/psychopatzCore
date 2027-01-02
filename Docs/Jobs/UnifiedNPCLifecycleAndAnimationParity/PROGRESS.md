# Progress: Unified NPC Daily Lifecycle, Idle System & Animation/Banter Parity

## Current Status
- **Active State:** `PHASE 3 IN PROGRESS — ProjectHoomans Live Lifecycle Adoption, Headless / Seam, Debug Lab & XML Cleanup`
- **Completed Phases:**
  - **Phase 0 (Deep Read-Only Discovery & Plan Polish — Approved by User)**
  - **Phase 1 (Core Unified Lifecycle, Idle & Ambient Circle Kernel — Verified & Committed on `psychopatzCore` `main`)**
  - **Phase 2 (Unified Weapon-Aware Portrait AnimSets, Prop Swapping & Exporter Parity — Verified & Committed on `psychopatzCore` `main`)**
- **Owner Repository for Job Docs:** `psychopatzCore` (`Docs/Jobs/UnifiedNPCLifecycleAndAnimationParity/`)

## Verified Workspace Baselines (`2027-01-02`)
| Repository | Branch | HEAD | Working Tree | Active Layer |
| :--- | :--- | :--- | :--- | :--- |
| `psychopatzCore` | `main` | `9fced61b` | Only untracked `Docs/Jobs/UnifiedNPCLifecycleAndAnimationParity/` (`ahead 11`) | `42.23` + `common` |
| `ProjectHoomans` | `main` | `4174507fd` | Clean (`ahead 3`) | `42.23` + `common` |
| `DynamicTrading` | `main` | `b2505144` | Clean (`ahead 9`) | `42.23` + `common` (`DTCommon`, `DTAbstract`, `DTLive`) |

## Phase 0 Discovery Findings (Line-Verified Across All 3 Repos)
1. **`ActorPersonality` Caution Axis Correction:** `PsychopatzActorPersonality.lua:24-32,135-138` has 7 axes (`compassion`, `sociability`, `forgiveness`, `bravery`, `materialism`, `aggression`, `loyalty`) and NO `caution` axis (`src.caution` maps to inverted `bravery`). Watch rotation uses `caution = 100 - axes.bravery` (+ `axes.loyalty`). Quirks (`smoker`, `teetotaler`, `bookworm`) resolve deterministically on SP & MP clients via `DTCommon_TraderAppetite.lua:106-119` (`ResolveQuirk`, 0 replicated bytes) and `actor.traits`.
2. **Voice Catalog & Reflex Safety:** `PsychopatzVoiceCatalog.lua:54-190` has **no `mood.yawn`**; valid Build 42 cues are `mood.bored`, `mood.shiver`, `action.smoke`, `combat.startle`, `social.greet`, and `mood.relief`. `PsychopatzVoicePlayback.PlayPortrait` (`:532`) calls `StopSurface(surfaceID)` and notifies `PsychopatzPerformanceFacial.lua:366-391` (`onVoicePlayed`), so SquadStage ambient reflexes must use an isolated `surfaceID` and bail when `session.busy`, TTS/voice is active, or `_animationsPaused == true`.
3. **`DangerGuard` Already Hooks SquadStage:** `PsychopatzConversationView.lua:624-671` already calls `v.squadStage:applyAlertStance(true/false)` on `warn`/`abortWarn`. Forwarding `info` into `applyAlertStance(true, info)` enables synchronized `OutQuick` threat scramble + on-watch guard warning delivery with 0 extra TickBus loops.
4. **Build 42 Vanilla `.x` Clips Ground Truth (`media/anims_X/Bob/` = 1,641 clips; Core `PC_Social/` = 40 clips):**
   - Confirmed on disk: `Bob_SitGround_{In,Idle,ActionIdle,Out}_{Rifle,hgun,2H}`, `Bob_SitGround_{In,Idle,ActionIdle,Ext01,WarmHands,RubHands,Out,OutQuick}`, `Bob_Emote_Shiver_Sat_{1H,2H,Rifle}`, `Bob_Idle{,Rifle,Handgun,Bat}`, `Bob_Idle{,Rifle,Handgun,Bat}Ext01..03+`, `Bob_IdleAim{Rifle,Handgun,Bat}`, `Bob_Walk{,Rifle,Handgun,Bat}`, `Bob_Attack{Rifle_Small,Handgun,Bat}`, `Bob_IdleEating{1Hand,FromCan,_Box}`, `Bob_IdleSittingEating_Box`, `Bob_DrinkFromBottle`, `Bob_IdleDrinkPopCan`, `Bob_IdleSmoke`, `Bob_IdleReadBook`, `Bob_Emote{ShiftWeight,TiredStretch,PullAtCollar,Yawn}[2H]`, `Bob_EmoteShrug{,2H,Rifle}`, `Bob_EmoteShiver{,2H,Rifle}`, `Bob_EmoteSalute_Casual`, and Core `PC_CalmExplain` (replaces flat `Bob_Idle` in `PNC_PortraitSpeech.xml:4`).
   - Confirmed **NOT** on disk: `Bob_EmoteWaveHi{Rifle,2H}`, `Bob_EmoteYesRifle`, `Bob_EmoteNoRifle`, `Bob_EmoteThumbsUpRifle` (vanilla `AnimSets/player/emote/*Rifle.xml` layers base emotes via `x_extends` + `m_SubStateBoneWeights`).
5. **`pz-java-baseline` Rebind Proof & `Equipment`/`Facial` Body-Sharing Catch:**
   - Verified in `AnimatedModel.java:232-391,634-666` + `AdvancedAnimator.java:343-345`: mutating `equipmentPreviewBody:setAttachedItems(...)` + calling `model:setCharacter(body)` on fixed AnimSet `"zombie"` / state `"idle"` refreshes props via `DoCharacterModelEquipped()` with `reset = false` and `setState` no-op (**0 frame-0 snap / 0 flicker**).
   - **Critical catch:** `PsychopatzPortraitPanel_Equipment.lua:16-18` currently returns `nil` for unarmed actors, causing `Facial` (`_Facial.lua:248-252,410-424`) to use `_facialWorkingDesc` (`setSurvivorDesc`), which would erase dynamic props on the next blink frame. Always creating `equipmentPreviewBody` for `portraitAnimationEnabled` / `supportDynamicProps` panels eliminates this completely.
   - Confirmed `NPCAuthoringPortraitView.lua:93-102` and `PsychopatzActorSocialClient.lua:266-267` call `setWeaponPreviewAttacking`; preserved natively on unified `zombie/idle`.
   - Confirmed vanilla eat/drink/read attach to **`secondary` (`Bip01_Prop2`)** (`ISEatFoodAction.lua:114-116`, `ISReadABook.lua:155`, `ISDrinkFluidAction.lua:75,81`, `PNC_ActionProps.lua:181-205`).
6. **68 Missing-Clip PH XMLs Classified by Caller:**
   - `34` `player/actions/PNC_PH_*.xml`: **DEAD** (0 prod callers).
   - `25` `zombie/bumped/PNC_*Bwd/KnifeMiss/Defecate*.xml`: **DEAD** (0 prod callers).
   - `4` `zombie/bumped/PNC_{Anim_,}{Front,High}Kick.xml`: **ACTIVE CALLERS** in `PNC_Combat.lua:39-40` & `PNC_Animation_BumpState.lua:62-65` -> retire dead kick entries from combat/bump tables and delete the 4 broken XMLs.
   - `2` `zombie/staggerback/PNC_Anim_from{Left,Right}.xml` + `3` `zombie/thump/PNC_Anim_{DoorBang,DoorClaw,door}.xml`: **DEAD** (0 prod callers, broken XML conditions).
7. **MP-Safe `SquadStage` Hydration (0 Extra Packets):** `DTCommon_StorageSync.lua:80-112` already replicates `ca.journeyState`, `ca.lifecycleState`, `ca.providerState`, `ca.actorID`, `m` (roster). Cached client stock lives in `DTCommon.Client.StockSummaries[traderID]` (`DTCommon_Client_StockSummary.lua:64`) & `DTCommon.Client.Snapshots[traderID]` (`DTCommon_Client.lua:7,155,179`), with deterministic trail-ration fallback.
8. **`DTLive` Parked-Caravan Gates:** `PNC_CoPresenceService.lua:85-106` already admits live caravans, but `PNC_CoPresenceService_Topics.lua:146-147` fails on undefined `okCtx`/`ctxMod` (`AudienceFromPlayers` deleted). Meanwhile `DTLive_TraderWorldProvider.haltRendezvousHere` (`:460-476`, `ClearOrder` + `WAITING`) and `PNC_MobileSettlementVisitService_Arrival.lua:120-165` (`visit.active` + `ORDER_GUARD` without `mobileNoShelterHold`) fail `RoamAmbient_Policy.IsRoamOrder` (`:110-130`), and `RoamingSeat.CanAttemptGuard` (`:157-191`) lacks watch discipline.
9. **Ambient Banter & Headless `/` (`InlineChat`) Seams:**
   - `PsychopatzAmbientBanter.lua` has 0 prod callers (only `ConvoRuntimeReset.lua:57-59`, `sandbox_worker.lua:390,4269,5584`, and 2 tests); `Stage:pushAmbientLine` (`SquadStage_Interaction.lua:220`) has 0 callers while `Host:mirrorAmbientLine` (`Host_Mirror.lua:98`) is called by PH live speech delivery (`PNC_SemanticSpeechPresentation_Delivery.lua:77-81`).
   - `PNC_InlineChatHosts.lua:24-31` bypasses `PNC.Conversation.Openers`. Adding synchronous `buildHeadlessSpec` + `_allowLiveEntryFallback` + `headless = true` portrait-check bypass in `DTCommon_TraderConversation.lua:70-94` enables instant `/` talk for `DTLive` merchants & guards in single + nearby group modes with **zero `SquadStage`** and server-validated trades.
10. **Tooling & LOC Health:** `PNC_AnimationStudio_PortraitTab.lua` (629 LOC), `DTCommon_TraderManager.lua` (472 LOC), `PsychopatzPortraitPanel_View.lua` (420 LOC), and `SquadStage_Overlay_Callout.lua` (371 LOC) are already >350 LOC; all Phase 1–4 additions are sliced into new cohesive `<= 280 LOC` modules (full touch table in `ARCHITECTURE.md` §7).

## Phase 1 Completion Summary (`psychopatzCore`)
- **Promoted & Unified Core Modules (all `<= 310 LOC`, Kahlua2-safe, 0 ModData bytes):**
  - `Runtime/PC_WorldClock.lua` (275 LOC, `ConvoRuntimeReset` hooked, safe `now > 0` cache guard) — delegated `PC_EngineSignals.GetWorldAgeHours()` & `PsychopatzActorDeparture.lua`.
  - `Actors/PsychopatzDeterministicStat.lua` (156 LOC).
  - `Actors/PsychopatzActorDailyLifecycle.lua` (169 LOC) + `PsychopatzActorDailyLifecycle_Schedule.lua` (282 LOC) — seeded schedules, pseudo-needs, optional colonist `ctx.needs` override, `100 - axes.bravery` watch rotation, weather/exposure & quirk/trait utility weighting.
  - `Performance/PsychopatzPerformanceIdle.lua` (210 LOC) + `Definitions/Animations/CoreIdles.lua` (308 LOC).
  - `ConvoEngine/AmbientCircleRunner.lua` (287 LOC) + `AmbientCircleRunner_Selection.lua` (203 LOC) — `ConvoSession` + `DialogueStories` + `PC_Registry` story providers + `PC_RingCache` cooldowns + dual live/SquadStage sinks.
  - `Dialogue/Stories/social_core_stories_ambient.lua` + `Text/TL/social_core_stories_ambient_tl.lua` — 4 depth-2 bond-aware closed-end ambient stories + `core.social.interrupted_activity` pool (`tier0.dialogue_quality` PASS, 0 violations).
  - Integrated `activity`/`interruptedActivity` into `PsychopatzConvoAtmosphere.lua` & `DialogueFlow.lua`.
- **Retired:** Deleted `PsychopatzAmbientBanter.lua` (0 code refs across all 3 repos), updated `ConvoRuntimeReset.lua`, `tools/convo_sandbox/sandbox_worker.lua`, and migrated affected Core tests + added `tests/domains/actors/actor_daily_lifecycle_and_idle_test.lua`.
- **Gates:** `12/12` affected Core Lua suites + `18/18` Tier 0 + `19/19` Python tests PASS; `pz_verify.py --kahlua --severity WARNING` = 0 errors/warnings on all Phase 1 files. (Note: 3 unrelated pre-existing Core test failures in `radio_os_core::walkie_hotbar_guard`, `map_and_preview::portrait`, and `world_knowledge_travel_extended::vanilla_live_meta_events` confirmed outside Phase 1 scope.)

## Phase 2 Completion Summary (`psychopatzCore`)
- **Portrait AnimSet XMLs (`common/media/AnimSets/zombie/idle/`):** Added 80 verified Build 42 weapon-aware portrait XMLs (`PNCPortraitWeapon = firearm|handgun|2handed` + unarmed defaults for `idle`, `speech`, `walk`, `weapon_aim`, `weapon_attack`, `sit_in`, `sit_ground`, `sit_action`, `sit_warm_hands`, `sit_rub_hands`, `sit_shiver`, `sit_out`, `sit_out_quick`, `eat_*`, `drink_*`, `smoke`, `read_book`, `idle_shift_weight`, `idle_stretch`, `idle_pull_collar`, `yawn`, `idle_ext_01..03`, `shrug`, `shiver`, `salute`), repaired `PNC_PortraitSpeech.xml` (`Bob_Idle` -> `PC_CalmExplain`), verified bone hand-proximity (`Bob_IdleSmoke` uses `secondary` `Bip01_Prop2` -> fixed `CoreIdles.lua`; armed `salute` maps to `Bob_IdleRifleExt01`/`Bob_IdleBatExt01` to avoid rifle-to-forehead clipping) and rendered 3-view previews via `pz_anim_studio`.
- **Modular PortraitPanel Refactor (`<= 350 LOC`):** Extracted `PsychopatzPortraitPanel_Animation.lua` (312 LOC) from `PsychopatzPortraitPanel_View.lua` (420 -> 181 LOC), retired `"player"` AnimSet switch & `weaponPoseActive` lockout while keeping `setWeaponStance`/`setWeaponPreviewAttacking` compatible on unified `zombie/idle`, upgraded `PsychopatzPortraitPanel_Equipment.lua` (223 LOC) to always build shared `equipmentPreviewBody` for animated/dynamic-prop portraits and support flicker-free in-place `setTemporaryProp`/`clearTemporaryProp` with weapon stowing onto `Back` and synchronized `setFacialActivity`. Fixed singleton-mock descriptor overwrite in `PsychopatzPortraitPanel_Facial.lua`.
- **Exporter Parity:** Added `tools/pz_anim_studio/pz_anim_studio/exporters/core_idles.py` wired into `exporters/project_hoomans.py` (`mode="core_idle"`) + unit test in `test_pz_anim_studio.py`.
- **Gates:** `pz_anim_verify.py` (156 XMLs, 0 Errors, 0 Warnings), `36/36` Core Lua suites + `18/18` Tier 0 PASS, `19/19` `pz_anim_studio` Python tests PASS, `pz_verify.py --kahlua --severity WARNING` (33 files, 0 Errors, 0 Warnings).

## Immediate Next Chunk
- Execute **Phase 3 (`ProjectHoomans`)**: Core delegation, live idle & `ambient.roam.{eat,drink}` `secondary` props, parked-caravan admission + guard watch discipline, `CoPresenceService_Topics` audience fix + `AmbientCircleRunner` story providers, `PNC_ConversationOpeners.BuildHeadlessSpec` + `PNC_InlineChatHosts`, `PNC_AnimationStudio_LifecycleBar.lua`, and 68 missing-clip XML cleanup.
