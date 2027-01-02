# Progress: Unified NPC Daily Lifecycle, Idle System & Animation/Banter Parity

## Current Status
- **Active State:** `READY FOR USER LIVE TEST — All Phases 0–5 Complete & Verified Across All 3 Repos`
- **Completed Phases:**
  - **Phase 0:** Deep Read-Only Discovery & Plan Polish (Approved by User)
  - **Phase 1:** Core Unified Lifecycle, Idle & Ambient Circle Kernel (`psychopatzCore` `fceadbe9`)
  - **Phase 2:** Unified Weapon-Aware Portrait AnimSets, Prop Swapping & Exporter Parity (`psychopatzCore` `ecfa2b70`)
  - **Phase 3:** ProjectHoomans Live Lifecycle Adoption, Headless `/` Seam, Debug Lab & 68 XML Cleanup (`ProjectHoomans` `8c5b770b9`)
  - **Phase 4A:** Core SquadStage Choreography, DangerGuard OutQuick, Speaker Glow & Bounded Ambient Banter (`psychopatzCore` `796ca80f`)
  - **Phase 4B:** DynamicTrading (`DTCommon`/`DTAbstract`/`DTLive`) Shared Caravan Banter, MP-Safe Hydration, LifecycleLab & Headless `/` (`DynamicTrading` `3b29158a`)
  - **Phase 5:** Cross-Repo Verification, `convo_sandbox` Ambient-Story Audit & Doc Closure (`psychopatzCore` HEAD)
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

## Phase 3 Completion Summary (`ProjectHoomans`, commit `8c5b770b9`)
- **Core Delegation:** Delegated `PNC_WorldClock.lua`, `PNC_DeterministicStat.lua`, `PNC_WorldHourNeeds.lua` (pseudo-needs), and `PNC_AutonomyExecutor_RoamAmbient_Schedule.lua` directly to Core.
- **Live Idle, Props & Parked Caravans:** Routed `PNC_AnimationScenes_Idle.lua` through Core `Performance.Idle.PickNext`, attached `secondary` (`Bip01_Prop2`) food/drink props on `EAT_STEPS`/`DRINK_STEPS` (keeping `wipe_brow`/`wipe_head` prop-free), added 3 verified live idle XMLs (`PNC_Anim_TiredStretch`, `PNC_Anim_Yawn`, `PNC_Anim_Shiver`), admitted parked settlement visits & rendezvous `WAITING` holds into `RoamAmbient_Policy` + `AutonomyTaskProvider`, and enforced Core watch discipline in `RoamingSeat_Policy.CanAttemptGuard`.
- **CoPresence, Headless `/` & Lab:** Fixed `PNC_CoPresenceService_Topics.lua:146` nearby-player `audience` collection + wired Core `AmbientCircleRunner` domain story providers; added `buildHeadlessSpec` / `Openers.BuildHeadlessSpec` in `PNC_ConversationOpeners.lua` + `PNC_InlineChatHosts.lua`; mounted compact `PNC_AnimationStudio_LifecycleBar.lua` in `PortraitTab`.
- **68 Broken XML Cleanup:** Deleted all 68 missing-clip XMLs across `player/actions` (34), `zombie/bumped` (29), `zombie/staggerback` (2), `zombie/thump` (3); retired dead `PNC_FrontKick`/`PNC_HighKick` from `PNC_Combat.lua` & `PNC_Animation_BumpState.lua`; synced pruned counts in both debug catalogs.
- **Gates:** `pz_anim_verify.py` (0 Errors), `11/11` affected PH suites + `18/18` Tier 0 PASS, `pz_verify.py --kahlua --severity WARNING` = 0 Errors/0 Warnings across all 16 touched files.

## Phase 4A Completion Summary (`psychopatzCore`)
- **Lively SquadStage Choreography (`<= 315 LOC` per module):** Added `PsychopatzConversationSquadStage_Lifecycle.lua` (314 LOC) + `PsychopatzConversationSquadStage_Banter.lua` (237 LOC) owning the per-slot posture state machine (`standing_idle`, `seated`, `standing_up`, `walking_forward`, `front_ready`, `walking_back`, `sitting_down`, `alert_scramble`, `alert`), natural campfire facing (`SE`/`S`/`SW`), wider seated contact shadows, `en_route`/rain standing-only guard, `getSlotPostures()` / `returningFromMember` continuity, `lastAmbientTopic` (60 s TTL), DangerGuard `OutQuick` threat scramble + on-watch guard warning (`PsychopatzConversationView.lua:654`), cooldown-gated isolated-`surfaceID` voice reflexes, arrival reactions, and bounded `AmbientCircleRunner` chatter (`maxTurns = 3`, immediate yield on click/alert).
- **Speaker Glow Split:** Extracted `PsychopatzConversationSquadStage_Overlay_Tags.lua` (108 LOC) from `_Overlay_Callout.lua` (371 -> 295 LOC) with 2.5 s decaying `slot.lastSpokenAt` speaker highlight.
- **Gates:** `37/37` Core Lua suites (including new `squad_stage_lifecycle_choreography_test.lua`) + `18/18` Tier 0 PASS; `pz_verify.py --kahlua --severity WARNING` (73 files in `UI/Conversation`, 0 Errors, 0 Warnings).

## Phase 4B Completion Summary (`DynamicTrading`, commit `3b29158a`)
- **Shared Caravan Banter (`EN` + `TL`, `DT_STANDALONE` safe):** Added `DTCommon/common/.../Dialogue/Stories/caravan_banter.lua` + `Text/TL/caravan_banter_tl.lua` with 3 depth-2 bond-aware closed-end stories (`dt.caravan.watch_shift`, `dt.caravan.meal_break`, `dt.caravan.road_packing`), registered via `AmbientCircleRunner.RegisterStoryProvider("dt.caravan_banter", ...)`, plus trader/guard interrupted-activity lines.
- **MP-Safe 0-Packet Hydration & Continuity:** Added `DTCommon_TraderConvoSquad_Lifecycle.lua` (167 LOC) hydrating `travelState`, `departureStage`, `quirk`, cached `StockSummaries`/`Snapshots` consumables -> trail-ration fallback (**0 extra network packets**), wired into `DTCommon_TraderConvoSquad.lua` & `DTCommon_TraderConversation_Squad.lua` (including `savedSlotPostures` snapshot/restore across `Talk -> Return to Squad` and `interruptedActivity`/`lastAmbientTopic` forwarding).
- **Synchronous `DTLive` Headless `/` (Zero `SquadStage`):** Added `Conversation.BuildHeadlessSpecForNPC` in `DTCommon_TraderConversation_Open.lua` (213 LOC) registered as `buildHeadlessSpec` on `PNC.Conversation.Openers`, plus minimal `_allowLiveEntryFallback` & `headless == true` portrait bypass in `DTCommon_TraderConversation.lua`, preserving live `entry.zombie` and strictly forbidding `SquadStage`.
- **Debug Lab:** Added zero-cost-when-closed `DTCommon_TraderManager_LifecycleLab.lua` (82 LOC) mounted in `DTCommon_TraderManager.lua`.
- **Gates:** `38/38` DynamicTrading Lua suites + `18/18` Tier 0 PASS; `pz_verify.py --kahlua --severity WARNING` = 0 Errors/0 Warnings across all 9 touched files.

## Phase 5 Cross-Repo Closure & Final Gates
- **Tooling Audit Extended:** Updated `psychopatzCore/tools/convo_sandbox/{convo_sandbox.py,sandbox_worker.lua}` to run both `--audit-ui` and `--audit-all` when combined, and audit all registered `AmbientCircleRunner` / `DialogueStories` ambient stories (`core.ambient.*` + `dt.caravan.*`, 7 stories, 1 domain provider) for closed-end leaves (`score >= 85`), `EN`+`TL` overlay parity, and valid registered animations.
- **Final Cross-Repo Gates (All Green):**
  - `convo_sandbox.py --audit-all --audit-ui --strict`: `UI Perspective (47 files): 0 findings`; `Audit ALL (1134 pools, ambientStories=7, ambientProviders=1): 0 findings`.
  - `pz_anim_verify.py`: `psychopatzCore` (156 XMLs, 40 `.x` clips, 0 Errors, 0 Warnings); `ProjectHoomans` (1893 XMLs, 60 `.x` clips, 88 blueprint tracks, 0 Errors).
  - `psychopatzCore`: `38/38` affected Lua suites + `18/18` Tier 0 + `19/19` `pz_anim_studio` Python tests PASS.
  - `ProjectHoomans`: `11/11` affected Lua suites + `18/18` Tier 0 PASS.
  - `DynamicTrading`: `38/38` full Lua suites + `18/18` Tier 0 PASS.
  - `git diff --check`: clean across all 3 repos.

## Immediate Next Chunk
- **Ready for User SP & MP Live Playtest** (staying strictly on `main`, local commits only, nothing pushed or published).
