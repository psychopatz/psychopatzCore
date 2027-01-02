# Architecture: Unified NPC Daily Lifecycle, Idle System & Animation/Banter Parity

> **Status:** Phase 0 Discovery Verified (`2027-01-02`) — Ready for User Review & Approval before Phase 1.

## 1. Parent Objective & Non-Negotiable Principles
Unify the daily NPC lifecycle (world clock, deterministic meal/drink/camp windows, pseudo-needs, personality/weather-aware routine & watch rotation), idle & posture animation system (standing micro-idles, seated rest, sit-in/sit-out/quick-stand, eat/drink/smoke/read, weapon-aware guard poses), and multi-actor ambient banter pipeline (`ConvoSession` + `DialogueStories`) into **one Core-owned mechanism layer** inside `psychopatzCore`.

Both presentation interfaces consume this **exact same** pipeline with zero split systems:
- **Live Interface (`ProjectHoomans` + `DTLive` — ZERO `SquadStage`):** Real world `IsoZombie` bodies eat, sit, warm hands, wave, and banter overhead via `ConvoSession` + `SpeechTransport`; player talks via right-click or headless `/` (`PNC_InlineChat`) routed cleanly through external openers (`DTCommon_TraderConversation`).
- **Abstract Interface (`DTAbstract` + future abstract group encounters):** `PsychopatzConversationSquadStage` renders the exact same daily schedule, idle/posture selector, weapon-aware guard poses, meal props + synchronized facial chew/sip/smoke, and `ConvoSession` banter stories into the panoramic campfire/caravan view (with the SquadStage input bar serving as the abstract equivalent of `/`).

### Locked Architectural Invariants
1. **Strict Ownership Boundary (`psychopatzCore` vs. Adopters):**
   - `psychopatzCore` owns reusable Build 42 mechanisms (`WorldClock`, `DeterministicStat`, `ActorDailyLifecycle`, `Performance.Idle`, unified weapon-aware `zombie/idle` portrait AnimSets, dynamic portrait prop swapping, and `ConvoEngine.AmbientCircleRunner`). Zero `PNC` or `DynamicTrading` gameplay policy in Core.
   - `ProjectHoomans` owns live world autonomy executors, `PNC.AnimationScenes`, live `ConvoSessionService` delivery (`SpeechTransport`), and `PNC_InlineChat` (`/`).
   - `DynamicTrading` (`DTCommon` / `DTAbstract` / `DTLive`) owns trader/caravan commercial context, stock-backed meal item selection (strictly from already-cached client snapshots/summaries in MP — **0 extra network packets**), caravan banter stories, `DTAbstract` SquadStage hydration, and `DTLive` live-body opener/autonomy bridges. **`DTLive` MUST NEVER open `SquadStage`.**
2. **Zero Save Bloat, Zero Extra Polling Loops & Zero Unmount Leaks:**
   - `ActorDailyLifecycle` is stateless O(1) deterministic math over `(identitySeed, worldAgeHours, role, personality, quirks, travelState, departureStage, env, alertActive)` — **0 ModData bytes persisted** (distinct from `PsychopatzActorLifecycle.lua`, which owns tombstone/retirement states `LIVE|RETIRED|FORGOTTEN`).
   - Zero new `Events.OnTick` loops; reuse `PC_TickBus`, `SquadStage:prerender()` throttled cadences, `DangerGuard`'s existing `warn`/`abortWarn` hook on `PsychopatzConversationView.lua:650-671`, and existing PH autonomy/co-presence pumps.
   - Register `PC_WorldClock`, `Performance.Idle`, and `AmbientCircleRunner` with `ConvoRuntimeReset.Register` (`ConvoRuntimeReset.lua:21-28`) so save switches/unmounts wipe all transient caches cleanly.
3. **Zero Split Systems & Zero Legacy Shims:**
   - Retire dangling `PsychopatzAmbientBanter.lua` completely (0 production callers); fold its quirk-reveal, world-rumor provenance/appraisal, and `RecordOverheardFacts` hooks cleanly into `DialogueStories` + `AmbientCircleRunner` and remove its `ConvoRuntimeReset.lua:57-59` entry.
   - Retire `SquadStage`'s hardcoded `IDLE_ROTATION` (`SquadStage_Environment.lua:155-160`) and the `"player"` AnimSet switch (`PsychopatzPortraitPanel_View.lua:349-354`) that locks armed guards out of `refreshAnimationState()` (`:160`).
   - Retire duplicate clock/stat/schedule definitions in `ProjectHoomans` by delegating `PNC_WorldClock`, `PNC_DeterministicStat`, `PNC_WorldHourNeeds` pseudo-needs, and `PNC_AutonomyExecutor_RoamAmbient_Schedule` directly to Core.
4. **Kahlua2, Build 42 & Dual-Mode Safety:**
   - Zero bare `table.sort` (use `PC_Util.sort` with static comparators), zero hot-path allocations/closures, memoized file-local `require` upvalues (negative-caching `false`), O(1) `PC_RingCache` for all LRU/cooldown maps, `<= 350 LOC` cohesive modules, pure-data Lua `Dialogue`/`DialogueStories` (`0` `.convo` files, pure ASCII `-`, 1993 Knox Country voice, `EN` + `TL` parity), `PC_RuntimeRole` + `PC_Players` + `PC_Transport`, and strict `DT_STANDALONE` (`PNC == nil`) isolation.
   - Never put `<m_TrackTimeToVariable>` on `<m_Looped>true</m_Looped>` AnimSet XML nodes; never create temp staging directories inside `Contents/mods/**/media/`.

---

## 2. Phase 0 Verified Discovery Findings (`file:line` Ground Truth)

### 2.1 Critical Corrections Against Draft Assumptions
1. **No `ActorPersonality.caution` axis (`PsychopatzActorPersonality.lua:24-32,135-138`):** `Personality.AXES` contains exactly 7 canonical 0..100 axes: `compassion`, `sociability`, `forgiveness`, `bravery`, `materialism`, `aggression`, `loyalty`. Legacy explicit `src.caution` is inverted into `bravery` (`100 - caution`). Therefore `ActorDailyLifecycle` derives caution as `100 - axes.bravery` (blended with `axes.loyalty` for watch duty) instead of reading a nonexistent `axes.caution`.
2. **Exact Quirk & Trait Resolution (`DTCommon_TraderAppetite.lua:106-119`, `PsychopatzSocialInquiry_Catalog.lua:123-127`, `TraitKits.lua:7-9`):** DT trader quirks (`smoker`, `teetotaler`, `bookworm`) are derived deterministically on both SP and MP clients via `DTCommon.TraderAppetite.ResolveQuirk(rec)` (`hashSeed(seed .. "|quirk") % 20` — 0 replicated bytes); Core/PH traits also populate `actor.traits` (e.g. `smoker`, `coffee_lover`, `bookworm`). `ActorDailyLifecycle` reads both `actor.quirk` and `actor.traits`.
3. **Voice Catalog Event IDs (`PsychopatzVoiceCatalog.lua:54-190`):** `mood.yawn` does **NOT** exist in `PsychopatzVoiceCatalog`. Exact verified Build 42 stock voice events are:
   - `mood.bored` (`SighBored`, `PRIORITY_AMBIENT`) — yawn / restless idle cue
   - `mood.shiver` (`FreezeShiver`, `PRIORITY_AMBIENT`) — cold/night hand-warming shiver
   - `action.smoke` (`Smoke`, `PRIORITY_AMBIENT`) — smoking break (also handled by `PsychopatzPerformanceFacial.lua:374-376`)
   - `combat.startle` (`PainFromFallLow`, `PRIORITY_COMBAT`) — `DangerGuard` `OutQuick` threat scramble
   - `social.greet` (`ShoutHey`/`WhisperHey`) / `mood.relief` (`SighReliefed`) — soft arrival wave beat
   - **Collision Guard (`PsychopatzVoicePlayback.lua:532`):** `Playback.PlayPortrait` calls `Playback.StopSurface(surfaceID)` before playing and fires `notifyPlayedHooks` -> `PsychopatzPerformanceFacial.lua:366-391` (`onVoicePlayed`). SquadStage subtle reflexes MUST use an isolated `surfaceID` (`"squad_ambient_reflex:" .. slot.actorID`) and bail whenever `session.busy`, active dialogue voice/TTS is playing, or `self._animationsPaused == true`.
4. **DangerGuard Already Wires SquadStage (`PsychopatzConversationView.lua:624-671`):** `"psychopatzcore:conversation_view"` is already registered on `PsychopatzCore.UI.DangerGuard` and invokes `v.squadStage:applyAlertStance(true)` on `warn(info)` and `v.squadStage:applyAlertStance(false)` on `abortWarn(info)`. Upgrading `applyAlertStance(alertActive, info)` gives synchronized `OutQuick` scramble + on-watch guard warning delivery with **0 extra TickBus loops**.
5. **No Dedicated Weapon-Emote `.x` Clips for Wave/Yes/No/Thumbs (`media/anims_X/Bob/` + `AnimSets/player/emote/*.xml`):** Vanilla Build 42 `wavehi_Rifle.xml`, `yesRifle.xml`, `ByeRifle.xml`, and `thumbsupRifle.xml` use `<animNode x_extends="wavehi.xml">` + `m_SubStateBoneWeights` over the base weapon idle — `Bob_EmoteWaveHiRifle`, `Bob_EmoteWaveHi2H`, `Bob_EmoteYesRifle`, `Bob_EmoteNoRifle`, and `Bob_EmoteThumbsUpRifle` **do not exist** as `.x` files. Dedicated weapon `.x` clips that **do** exist on disk are cataloged in Section 4.
6. **Critical `Facial` vs. `Equipment` Shared-Body Invariant (`PsychopatzPortraitPanel_Equipment.lua:16-18`, `_View.lua:359-374`, `_Facial.lua:238-255,410-424`):**
   - Currently `Equipment.Build` returns `nil` for unarmed NPCs (`held == nil and stowed == nil`), forcing `targetMode = "descriptor"` and causing `Facial` to bind a separate `_facialWorkingDesc` (`model:setSurvivorDesc(st.targetObj)` every 50–140 ms). If `setTemporaryProp` later swapped to `model:setCharacter(equipmentPreviewBody)`, the very next facial blink/chew frame would call `setSurvivorDesc` and wipe out the prop!
   - **Verified Fix:** Whenever `panel.portraitAnimationEnabled == true` or `spec.supportDynamicProps == true`, `Equipment.Build` MUST allocate `self.equipmentPreviewBody` even when `held == nil and stowed == nil`. Then `targetMode` is always `"equipment_preview"`, and both `Facial` (`st.kind == "equipment_body"`) and `setTemporaryProp` mutate and push the **exact same `self.equipmentPreviewBody`**.
7. **Vanilla PZ Consumable Hand Slots (`ISEatFoodAction.lua:114-116`, `ISReadABook.lua:155`, `ISDrinkFluidAction.lua:75,81`, `PNC_ActionProps.lua:181-205`):**
   - Eat (`Bob_IdleEating*`, `Bob_IdleSittingEating_Box`), Drink (`Bob_DrinkFromBottle`, `Bob_IdleDrinkPopCan`), and Read (`Bob_IdleReadBook`) all attach to the **secondary** hand (`Bip01_Prop2`), NOT primary!
   - Smoking (`Bob_IdleSmoke`) attaches to `primary` (`Bip01_Prop1`, visually verified in Phase 2).
   - Live `ambient.roam.eat` / `ambient.roam.drink` (`PNC_AnimationSceneDefinitions_Ambient.lua:29-65`) use `EAT_STEPS`/`DRINK_STEPS` (`PNC_AnimationSceneDefinitions_Base.lua:6-17`), which end with `wipe_brow`/`wipe_head`; attach `props = { secondaryFrom = "action_item", fallbackSecondary = "Base.TinnedBeans"|"Base.WaterBottle" }` ONLY on the `eat_*`/`drink` steps so NPCs drop the item before wiping their brow.
8. **Exact `DTLive` Parked-Caravan Blocking Conditions (`DTLive_TraderWorldProvider.lua:460-476`, `PNC_MobileGroupDirector_Core.lua:152-160`, `PNC_AutonomyExecutor_RoamAmbient_Policy.lua:110-130,212-232`, `PNC_AutonomyTaskProvider.lua:155-182`):**
   - `PNC_CoPresenceService.lua:85-106` (`isParticipantEligible`) ALREADY admits live `DTLive` caravans, but `PNC_CoPresenceService_Topics.lua:146-147` references undefined `okCtx`/`ctxMod` (and `AudienceFromPlayers` no longer exists anywhere in PH), leaving `audience = {}`.
   - For **rendezvous waits**, `DTLive_TraderWorldProvider.haltRendezvousHere` (`:460-476`) sets `group.state = "WAITING"` + `faction.mobile.destinationKind = "RENDEZVOUS"` and calls `orders.ClearOrder(...)`. For **settlement visits**, `PNC_MobileSettlementVisitService_Arrival.lua:120-165` sets `faction.mobile.visit.active = true`, while `PNC_MobileGroupDirector_Core.lua:152-160` assigns `ORDER_GUARD` without `runtime.mobileNoShelterHold = true`. Both states currently fail `RoamAmbient_Policy.IsRoamOrder` (`:110-130`), blocking live parked caravans from scheduled eat/drink/camp. Additionally, `RoamingSeat.CanAttemptGuard` (`:157-191`) lets all guards sit simultaneously without watch discipline.
9. **Headless `/` (`InlineChat`) Synchronous Edge Cases (`DTCommon_TraderConversation.lua:70-94,390-405`, `PNC_InlineChatHosts.lua:24-48`):**
   - `BuildSpec` rejects when `projection == nil` (`"core_actor_projection_pending"`, `:80-87`) OR when `portrait == nil and effectiveMode ~= "radio"` (`"core_actor_portrait_unavailable"`, `:92`).
   - Synchronous headless `/` (`surface = "inline_world"`, `headless = true`) has no portrait panel and already holds live `entry` (`entry.id`, `entry.name`, `entry.zombie`, `entry.record`, `entry.snapshot`), so `BuildSpec` must accept `_allowLiveEntryFallback = true` (building a live projection fallback while firing non-blocking `CoreClient.RequestActorsIfDue(1000)`) and bypass the portrait requirement when `headless == true`.
10. **Weapon-Preview Callers Outside SquadStage (`PNC_NPCAuthoringPortraitView.lua:93-102`, `PsychopatzActorSocialClient.lua:266-267`, `PNC_AnimationStudio_PortraitTab.lua:485`):**
    - `NPCAuthoring` toggles `panel:setWeaponPreviewAttacking(true/false)` for melee/ranged loadout preview, and `ActorSocialClient` resets `setWeaponPreviewAttacking(false)` on reconciliation. Because `Bob_AttackRifle_Small`, `Bob_AttackHandgun`, and `Bob_AttackBat` all exist on disk in `Bob/`, `setWeaponPreviewAttacking` and `setWeaponStance` can run natively on unified `zombie/idle` (`PNCPortraitWeapon` + `PNCPortraitState = "weapon_aim" | "weapon_attack" | "idle"`) with zero `"player"` AnimSet switching!
11. **`Host:mirrorAmbientLine` Caller Check:** `Host:mirrorAmbientLine` (`PsychopatzConversationHost_Mirror.lua:98`) already has 1 live caller (`PNC_SemanticSpeechPresentation_Delivery.lua:77-81`), while `Stage:pushAmbientLine` (`PsychopatzConversationSquadStage_Interaction.lua:220`) has 0 callers and is the unwired SquadStage -> Host mirror seam.

---

## 3. Split-System & Dangling-Code Disposition Table

| System / File | Repo | Current State (`file:line`) | Disposition | Target Replacement / Action |
| :--- | :--- | :--- | :--- | :--- |
| `PsychopatzAmbientBanter.lua` | `psychopatzCore` | 253 LOC, 0 prod callers; refs in `ConvoRuntimeReset.lua:57-59`, `sandbox_worker.lua:390,4269,5584`, 2 tests | **Retire (Delete)** | Fold quirk/rumor/provenance/appraisal & `RecordOverheardFacts` into `AmbientCircleRunner.lua` + `social_core_stories*.lua` (`EN`/`TL`); reuse `social_ambient_banter.lua` pools; zero shims. |
| `"player"` AnimSet weapon lockout | `psychopatzCore` | `PsychopatzPortraitPanel_View.lua:349-354,160` switches armed portraits to `"player"` & early-returns in `refreshAnimationState()` | **Retire / Unify** | Keep ALL portraits on single AnimSet `"zombie"` (`zombie/idle`) using `PNCPortraitWeapon` (`unarmed|firearm|handgun|2handed`) + `PNCPortraitState`. |
| `SquadStage` hardcoded `IDLE_ROTATION` | `psychopatzCore` | `SquadStage_Environment.lua:155-160` static 4-mood table | **Retire / Unify** | Route through `PsychopatzCore.Performance.Idle.PickNext(actorID, ctx)` + `ActorDailyLifecycle`. |
| `PNC_PortraitSpeech.xml` (`Bob_Idle`) | `psychopatzCore` | `common/media/AnimSets/zombie/idle/PNC_PortraitSpeech.xml:4` points to flat `Bob_Idle` | **Repair** | Repoint to verified custom clip `PC_CalmExplain` (on disk in `Bob/PC_Social/PC_CalmExplain.x`). |
| `PNC_WorldClock.lua` | `ProjectHoomans` | `shared/PNC/Core/Base/PNC_WorldClock.lua` (255 LOC) — PH-only | **Unify (Promote)** | Promote to `PsychopatzCore/Runtime/PC_WorldClock.lua` (registered in `ConvoRuntimeReset`); `PNC_WorldClock.lua` delegates directly; `PC_EngineSignals.GetWorldAgeHours()` & `PsychopatzActorDeparture` reuse it. |
| `PNC_DeterministicStat.lua` | `ProjectHoomans` | `shared/PNC/Core/Needs/PNC_DeterministicStat.lua` (154 LOC) — PH-only | **Unify (Promote)** | Promote to `PsychopatzCore/Actors/PsychopatzDeterministicStat.lua`; `PNC_DeterministicStat.lua` delegates directly. |
| `PNC_WorldHourNeeds.lua` pseudo-needs | `ProjectHoomans` | `shared/PNC/Core/Needs/PNC_WorldHourNeeds.lua:60-110` (422 LOC total) | **Unify (Partial)** | Delegate `deterministicPseudoNeed` / `GetPseudoNeed` horizon math to Core `ActorDailyLifecycle.GetPseudoNeeds`; keep PH group/settlement/inventory survival in PH. |
| `PNC_AutonomyExecutor_RoamAmbient_Schedule.lua` | `ProjectHoomans` | `server/PNC/.../RoamAmbient_Schedule.lua` (118 LOC) + `EAT_SLOTS`/`DRINK_SLOTS` in `RoamAmbient_Policy.lua:26-35` | **Unify** | Delegate schedule window calculation to Core `ActorDailyLifecycle.GetScheduleWindow` (single schedule table). |
| `PNC_AnimationScenes_Idle.lua` (`idle.ambient`) | `ProjectHoomans` | `PNC_AnimationScenes_Idle.lua:123` picks only 4 bumps (`ShiftWeight`, `SmellBad`, `SmellGag`, `Sneeze`) | **Unify** | Query Core `Performance.Idle.PickNext(actorID, { surface = "live", ... })` for mood/weather/personality live idles. |
| `PNC_CoPresenceService_Topics.lua:146-147` | `ProjectHoomans` | Undefined globals `okCtx`/`ctxMod` & deleted `AudienceFromPlayers` leave `audience = {}` | **Repair + Unify** | Compute `audience` directly from nearby `players` within `radius`; route domain story lookup through Core `AmbientCircleRunner` story provider registry. |
| `PNC_InlineChatHosts.lua:24-31` | `ProjectHoomans` | Calls `PNC.Conversation.BuildDefinition` directly, bypassing `PNC.Conversation.Openers` | **Unify** | Check `PNC.Conversation.Openers.BuildHeadlessSpec(entry, player)` first so `DTLive` `/` runs through `DTCommon_TraderConversation` synchronously (zero `SquadStage`). |
| 34 `player/actions/PNC_PH_*.xml` | `ProjectHoomans` | Missing B42 clips (`Bob_WalkBwd_Attack*`, `Bob_FrontKick`, `Bob_HighKick`, `Bob_Defecation`, `Bob_Strafe*`); 0 prod callers | **Retire (Delete)** | Delete all 34 dead XMLs & prune stale rows from `PNC_PlayerAnimationDebugCatalog.lua`. |
| 25 `zombie/bumped/PNC_*Bwd/KnifeMiss/Defecate*.xml` | `ProjectHoomans` | Missing B42 clips; 0 prod callers | **Retire (Delete)** | Delete all 25 dead XMLs & prune stale rows from `PNC_AnimationDebugCatalog.lua`. |
| 4 `zombie/bumped/PNC_{Anim_,}{Front,High}Kick.xml` | `ProjectHoomans` | Missing `Bob_FrontKick`/`Bob_HighKick`; **active callers** in `PNC_Combat.lua:39-40` & `PNC_Animation_BumpState.lua:62-65` | **Retire / Repair** | Remove nonexistent `PNC_FrontKick`/`PNC_HighKick` from `PNC_Combat.lua:39-40` + `PNC_Animation_BumpState.lua:62-65` and delete the 4 broken XMLs (cleanest — no fake punch-as-kick). |
| 2 `zombie/staggerback/PNC_Anim_from{Left,Right}.xml` + 3 `zombie/thump/PNC_Anim_{DoorBang,DoorClaw,door}.xml` | `ProjectHoomans` | Missing `Bob_Strafe{Left,Right}` / `Bob_FrontKick`; 0 prod callers; broken duplicate/empty condition tags | **Retire (Delete)** | Delete all 5 dead broken XMLs & prune stale debug catalog rows. |
| `PsychopatzCore.UI.DangerGuard` + `PerceptionCache` | `psychopatzCore` | Already active on `ConversationView.lua:624-671` calling `squadStage:applyAlertStance` | **Reuse** | Pass `info` into `applyAlertStance(true, info)` for synchronized `OutQuick` scramble + on-watch guard warning. |
| `PsychopatzVoicePlayback.RegisterPlayedHook` | `psychopatzCore` | Already hooked by `PsychopatzPerformanceFacial.lua:389` (`onVoicePlayed`) | **Reuse** | Emit cooldown-gated subtle cues (`mood.bored`, `mood.shiver`, `action.smoke`, `combat.startle`) on an isolated `surfaceID`, gated on `!session.busy && !ttsActive && !_animationsPaused`. |
| `PsychopatzConversationHost_Mirror.lua` | `psychopatzCore` | `Host:mirrorAmbientLine` (`:98`) + `Stage:pushAmbientLine` (`SquadStage_Interaction.lua:220`) | **Reuse** | Wire `AmbientCircleRunner` SquadStage sink directly into `Stage:pushAmbientLine` -> `Host:mirrorAmbientLine`. |

---

## 4. Verified Build 42 Clip, AnimSet & `pz-java-baseline` Rebind Matrix

### 4.1 Verified Clips on Disk (`media/anims_X/Bob/` = 1,641 clips; Core `PC_Social/` = 40 clips)

| Portrait State (`PNCPortraitState`) | Unarmed (`unarmed`) | Rifle (`firearm`) | Handgun (`handgun`) | 2-Handed (`2handed`) | Looped | Hand Prop Slot |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `idle` / resting watch | `Bob_Idle` / `PC_Idle*` | `Bob_IdleRifle` | `Bob_IdleHandgun` | `Bob_IdleBat` | `true` | weapon `primary` |
| `speech` | `PC_CalmExplain` *(replaces `Bob_Idle`)* | `Bob_IdleRifleExt01` | `Bob_IdleHandgunExt01` | `Bob_IdleBatExt01` | `true` | weapon `primary` |
| `walk` | `Bob_Walk` | `Bob_WalkRifle` | `Bob_WalkHandgun` | `Bob_WalkBat` | `true` | weapon `primary` |
| `weapon_aim` | `Bob_Idle` | `Bob_IdleAimRifle` | `Bob_IdleAimHandgun` | `Bob_IdleAimBat` | `true` | weapon `primary` |
| `weapon_attack` *(NPCAuthoring)* | `Bob_Attack1Hand01_Hit` | `Bob_AttackRifle_Small` | `Bob_AttackHandgun` | `Bob_AttackBat` | `false` | weapon `primary` |
| `sit_in` | `Bob_SitGround_In` | `Bob_SitGround_In_Rifle` | `Bob_SitGround_In_hgun` | `Bob_SitGround_In_2H` | `false` | weapon `primary` |
| `sit_ground` | `Bob_SitGround_Idle` | `Bob_SitGround_Idle_Rifle` | `Bob_SitGround_Idle_hgun` | `Bob_SitGround_Idle_2H` | `true` | weapon `primary` |
| `sit_action` | `Bob_SitGround_ActionIdle` | `Bob_SitGround_ActionIdle_Rifle` | `Bob_SitGround_ActionIdle_hgun` | `Bob_SitGround_ActionIdle_2H` | `true` | weapon `primary` |
| `sit_warm_hands` | `Bob_SitGround_WarmHands` | *(stow weapon)* `Bob_SitGround_WarmHands` | *(stow)* `Bob_SitGround_WarmHands` | *(stow)* `Bob_SitGround_WarmHands` | `true` | stowed |
| `sit_rub_hands` | `Bob_SitGround_RubHands` | *(stow)* `Bob_SitGround_RubHands` | *(stow)* `Bob_SitGround_RubHands` | *(stow)* `Bob_SitGround_RubHands` | `true` | stowed |
| `sit_shiver` | `Bob_Emote_Shiver_Sat_1H` | `Bob_Emote_Shiver_Sat_Rifle` | `Bob_Emote_Shiver_Sat_1H` | `Bob_Emote_Shiver_Sat_2H` | `false` | weapon `primary` |
| `sit_out` | `Bob_SitGround_Out` | `Bob_SitGround_Out_Rifle` | `Bob_SitGround_Out_hgun` | `Bob_SitGround_Out_2H` | `false` | weapon `primary` |
| `sit_out_quick` *(DangerGuard)* | `Bob_SitGround_OutQuick` | `Bob_SitGround_OutQuick` -> `weapon_aim` | `Bob_SitGround_OutQuick` -> `weapon_aim` | `Bob_SitGround_OutQuick` -> `weapon_aim` | `false` | restore `primary` |
| `eat_1h` / `eat_can` / `eat_box` | `Bob_IdleEating1Hand` / `Bob_IdleEatingFromCan` / `Bob_IdleEating_Box` | *(stow -> `unarmed`)* | *(stow -> `unarmed`)* | *(stow -> `unarmed`)* | `true` | **`secondary` (`Bip01_Prop2`)** |
| `eat_seated_box` | `Bob_IdleSittingEating_Box` | *(stow -> `unarmed`)* | *(stow -> `unarmed`)* | *(stow -> `unarmed`)* | `true` | **`secondary` (`Bip01_Prop2`)** |
| `drink_bottle` / `drink_can` | `Bob_DrinkFromBottle` / `Bob_IdleDrinkPopCan` | *(stow -> `unarmed`)* | *(stow -> `unarmed`)* | *(stow -> `unarmed`)* | `true` | **`secondary` (`Bip01_Prop2`)** |
| `smoke` | `Bob_IdleSmoke` | *(stow -> `unarmed`)* | *(stow -> `unarmed`)* | *(stow -> `unarmed`)* | `true` | `primary` (`Bip01_Prop1`)* |
| `read_book` | `Bob_IdleReadBook` | *(stow -> `unarmed`)* | *(stow -> `unarmed`)* | *(stow -> `unarmed`)* | `true` | **`secondary` (`Bip01_Prop2`)** |
| `idle_shift_weight` | `Bob_EmoteShiftWeight` | `Bob_IdleRifleExt02` | `Bob_IdleHandgunExt02` | `Bob_EmoteShiftWeight2H` | `false` | weapon `primary` |
| `idle_stretch` | `Bob_EmoteTiredStretch` | `Bob_IdleRifleExt03` | `Bob_IdleHandgunExt03` | `Bob_EmoteTiredStretch2H` | `false` | weapon `primary` |
| `idle_pull_collar` | `Bob_EmotePullAtCollar` | `Bob_EmoteShiverRifle` | `Bob_EmotePullAtCollar` | `Bob_EmotePullAtCollar2H` | `false` | weapon `primary` |
| `yawn` | `Bob_EmoteYawn` | `Bob_IdleRifleExt01` | `Bob_IdleHandgunExt04` | `Bob_EmoteYawn2H` | `false` | weapon `primary` |
| `idle_ext_01..03` | `Bob_IdleExt01..03` | `Bob_IdleRifleExt01..03` | `Bob_IdleHandgunExt01..03` | `Bob_IdleBatExt01..03` | `false` | weapon `primary` |
| `shrug` | `Bob_EmoteShrug` | `Bob_EmoteShrugRifle` | `Bob_EmoteShrug` | `Bob_EmoteShrug2H` | `false` | weapon `primary` |
| `shiver` | `Bob_EmoteShiver` | `Bob_EmoteShiverRifle` | `Bob_EmoteShiver` | `Bob_EmoteShiver2H` | `false` | weapon `primary` |
| `salute` / `wavehi` / `yes` / `no` | `Bob_Emote{Salute_Casual,WaveHi,Yes,No}` | `Bob_EmoteSalute_Casual` / `Bob_EmoteYes` / `Bob_EmoteNo` *(render-verified in Phase 2)* | `Bob_Emote{WaveHi,Yes,No,Salute_Casual}` | `Bob_EmoteSalute_Casual` / `Bob_EmoteYes` / `Bob_EmoteNo` *(render-verified in Phase 2)* | `false` | weapon `primary` |

*\*Note: `smoke` hand attachment (`Bip01_Prop1` vs `Bip01_Prop2`) and armed `salute`/`wavehi`/`yes`/`no` rifle/2H alignment will be visually verified via `pz_anim_studio__render_preview` 3-view renders in Phase 2.*

### 4.2 `pz-java-baseline` `UI3DModel` / `AnimatedModel` / `AdvancedAnimator` Rebind Proof
- **`AnimatedModel.setCharacter(IsoGameCharacter)` (`AnimatedModel.java:232-256`):** copies `character.getAttachedItems()` into `this.attachedModelNames` (`:244`) and calls `setModelData(iHumanVisual.getHumanVisual(), this.itemVisuals)` (`:250`).
- **`AnimatedModel.setModelData(...)` (`AnimatedModel.java:290-391`):** calls `this.DoCharacterModelEquipped()` (`:345`, attaching `Bip01_Prop1`, `Bip01_Prop2`, and all `attachedModelNames` entries from `AttachedItems` in `AnimatedModel.java:634-666`). When `this.animate == true` and `animSet` (`"zombie"`), `animPlayer`, and `model` are unchanged, `reset` remains **`false`** (`:346-352`) so `OnAnimDataChanged` is skipped.
- **`AdvancedAnimator.setState(rootState, subStates)` (`AdvancedAnimator.java:343-345`):** checks `if (!this.isCurrentState(rootState, subStates))` — when the panel stays in state `"idle"` on AnimSet `"zombie"`, `setState` is a **no-op**, keeping active animation tracks running smoothly with **zero frame-0 snap and zero flicker**.
- **Required Shared-Body Contract:** `PsychopatzPortraitPanel_Equipment.Build` (`:16-18`) MUST initialize `panel.equipmentPreviewBody` whenever `spec.supportDynamicProps == true` or `panel.portraitAnimationEnabled == true` (even for unarmed actors with no held/stowed items) so `PsychopatzPortraitPanel_Facial` (`st.kind == "equipment_body"`) and `setTemporaryProp` / `clearTemporaryProp` share the exact same detached `IsoZombie` and `model:setCharacter(body)` call.

---

## 5. Core Contracts (`psychopatzCore`)

### 5.1 `PsychopatzCore.WorldClock` (`42.23/media/lua/shared/PsychopatzCore/Runtime/PC_WorldClock.lua`)
- Promoted from `PNC_WorldClock.lua` (255 LOC). 250 ms cached engine `Snapshot(nowMs, force)` returning `{ available, sampledAtMs, worldAgeHours, timeOfDay, hour, minute, band, isNightCamp, isSleepCurfew, isNight }`, plus `GetWorldAgeHours`, `GetTimeOfDay`, `GetTimeBand`, `IsNightCampHour` (19:00–06:00), `IsSleepCurfewHour` (23:00–06:00), `NightRemainingHours`, `NightCycleKey`, `ElapsedWorkSeconds`, and `SetTestWorldAgeHours`.
- Registered with `ConvoRuntimeReset.Register("core.world_clock", Clock.Invalidate)`.
- `PNC_WorldClock.lua` becomes a thin delegate; `PC_EngineSignals.GetWorldAgeHours()` (`PC_EngineSignals.lua:48-57`) and `PsychopatzActorDeparture` (`:55-66`) reuse `PC_WorldClock.GetWorldAgeHours()`.

### 5.2 `PsychopatzCore.DeterministicStat` (`42.23/media/lua/shared/PsychopatzCore/Actors/PsychopatzDeterministicStat.lua`)
- Promoted from `PNC_DeterministicStat.lua` (154 LOC). Pure O(1) anchor-and-slope stat math (`Anchor`, `Evaluate`, `Bake`, `Shift`, `HorizonNeed`, `NeedToHorizon`, `CaloriesToFuelHours`, `FuelHoursToCalories`, `ThirstToWaterHours`, `EvaluateWeightFromFuelHours`, `HashUnit`). Zero persistence, zero read allocations.
- `PNC_DeterministicStat.lua` delegates directly to Core.

### 5.3 `PsychopatzCore.Actors.DailyLifecycle` (`42.23/media/lua/shared/PsychopatzCore/Actors/PsychopatzActorDailyLifecycle.lua`)
- **Seeded Schedule Windows (Exact Parity with `RoamAmbient`):**
  - `EAT_SLOTS`: `breakfast` (08:00 ± 35m), `lunch` (13:00 ± 35m), `dinner` (18:30 ± 35m), `windowHours = 0.75`.
  - `DRINK_SLOTS`: `morning` (10:00 ± 50m), `afternoon` (15:00 ± 50m), `evening` (20:30 ± 50m), `windowHours = 0.75`.
  - `NIGHT_CAMP`: 19:00–06:00 (`SLEEP_CURFEW`: 23:00–06:00).
- **Primary API:**
  - `DailyLifecycle.GetScheduleWindow(actorSeed, worldAgeHours, timeOfDay, opts)` -> `{ action = "eat"|"drink"|"sleep"|nil, slotId, key, scheduledAt, windowUntil, wakeAt }`.
  - `DailyLifecycle.GetPseudoNeeds(actorSeed, worldAgeHours, persistedHorizons)` -> `{ hunger, thirst, fatigue }` (exact parity with `PNC_WorldHourNeeds.lua:60-110`).
  - `DailyLifecycle.Resolve(actor, ctx)` -> canonical Activity Snapshot:
    ```lua
    {
      activity = "alert" | "traveling" | "packing_up" | "eating" | "drinking"
               | "smoking" | "reading" | "warming_hands" | "sitting_rest"
               | "watch_standing" | "idle_standing",
      posture = "standing" | "seated_ground" | "seated_chair" | "sleeping",
      schedule = windowOrNil,
      needs = { hunger = 0..1, thirst = 0..1, fatigue = 0..1 },
      preferWarmHands = boolean,
      canSit = boolean,
      onWatch = boolean,
      propHint = "food" | "drink" | "cigarette" | "book" | nil,
      facialActivity = "eat" | "drink" | "smoke" | nil,
    }
    ```
- **Role-Aware Watch Discipline, Personality Weighting & Weather Reactivity:**
  - **Optional Real Needs Override:** When `ctx.needs` (e.g. colonist `PNC.IndividualNeeds`) is supplied, `DailyLifecycle.Resolve` consumes it directly instead of deterministic `GetPseudoNeeds(...)`, keeping one contract ready for both colonists and non-colonists without overriding colonist survival math.
  - **Threat & Travel Gates:** `alertActive == true` -> `activity = "alert"`, `posture = "standing"`, `canSit = false`. `travelState == "en_route"` or `departureStage == "packing_up"|"rolling_out"` -> `posture = "standing"`, `canSit = false`.
  - **Weather & Exposure (`ctx.env`):** Outdoor rain/storm/blizzard -> `canSit = false` (no sitting in mud), biases micro-idles toward collar-pull/weight-shift. Outdoor cold/freezing/night -> `preferWarmHands = true` (`warming_hands` + `sit_shiver` / `mood.shiver`). Indoors -> permits sitting/eating/reading regardless of outdoor storms.
  - **Hourly Caution-Weighted Watch Rotation:** When `travelState == "parked"` and `alertActive == false`, bucket non-schedule watch rotation and resting-posture rolls by `math.floor(worldAgeHours)` so postures never pop across sub-hour boundaries: in 1–2 person groups a solo guard stays standing on watch (`watch_standing`); in 3+ person groups, hourly rotation weighted by `caution = 100 - axes.bravery` + `axes.loyalty * 0.25` guarantees **at least 1 armed guard stays standing on watch**, while off-duty guards and merchants may sit (`sitting_rest` / `warming_hands`) or eat/drink/smoke/read.
  - **Personality & Quirk Utility Bias (Zero `if hasTrait` Walls):** Feeds `ActorPersonality` axes (`bravery`, `loyalty`, `sociability`, `materialism`) + actor quirks/traits (`smoker`, `bookworm`, `coffee_lover`) into bounded utility weights so `smoker` favors `smoking`, `bookworm` favors `reading`, `coffee_lover` favors morning hot drink, and high `sociability` biases `AmbientCircleRunner` initiation.
- **`ConvoAtmosphere` & `DialogueFlow` Integration:**
  - `PsychopatzConvoAtmosphere.NewPatience` (`:72-104`) adjusts base patience by `context.activity` (`watch_standing`/`packing_up`/`rolling_out` -> `-1..-2`; `sitting_rest`/`warming_hands` -> `+1`).
  - `DialogueFlow.extractUtilityInputs` (`DialogueFlow.lua:120-163`) & `ResolveUtilityOutcome` (`:169-269`) accept `ctx.activity` and `ctx.interruptedActivity` (`"eating"|"drinking"|"reading"|"smoking"|nil`), and interrupted-meal greeting lines live purely in Lua `Dialogue` packs (`EN` + `TL`, zero inline prose in `ConvoAtmosphere`).

### 5.4 `PsychopatzCore.Performance.Idle` & `Definitions/Animations/CoreIdles.lua`
- `common/media/lua/shared/PsychopatzCore/Definitions/Animations/CoreIdles.lua` registers all standing micro-idles, seated camp idles, posture transitions, and consumables (Section 4.1) into `PsychopatzCore.Performance.Animations` with both `portrait` and `live` bindings + `facial` / `voiceEvent` / `propHand` metadata.
- `42.23/media/lua/shared/PsychopatzCore/Performance/PsychopatzPerformanceIdle.lua` (`PC_RingCache`-backed per-actor LRU, registered with `ConvoRuntimeReset`) exposes `Idle.PickNext(actorID, ctx)` shared by `PNC_AnimationScenes_Idle.lua` (live) and `SquadStage_Lifecycle.lua` (abstract).

### 5.5 `PsychopatzCore.ConvoEngine.AmbientCircleRunner`
- `42.23/media/lua/shared/PsychopatzCore/ConvoEngine/AmbientCircleRunner.lua` wraps `ConvoSession` + `DialogueStories` + `ConvoSessionMemory` + `PsychopatzGossip` + `WorldKnowledge` (`Ledger.PeekRecent`) + `DialogueFlow` belief appraisal + `PC_RingCache` pair/story cooldowns (registered with `ConvoRuntimeReset`).
- **Retires `PsychopatzAmbientBanter.lua` cleanly:** Migrates `QUIRK_OPENERS` (`smoker`, `teetotaler`, `bookworm`, `coffee_lover`), `personality_tell`, `world_era`, `world_news` provenance/appraisal, and `RecordOverheardFacts` (`ActorKnowledgeServer.RecordThirdPartyFacts`) into `social_core_stories_ambient.lua` (+ `EN`/`TL` overlays) and `AmbientCircleRunner`. Reuses existing `core.banter.world_lead` / `core.banter.world_reply` pools in `social_ambient_banter.lua`.
- **Extensible Story Provider Registry (`PC_Registry`):** `Runner.RegisterStoryProvider(id, spec)` lets domains (`DynamicTrading` caravan banter, PH camp/guard stories, modder packs) register contextual stories once for **both** live `PNC_CoPresenceService` circles and abstract `SquadStage`.
- **Delivery Sinks:**
  - **Live Sink (`ProjectHoomans`):** `PNC_ConvoSessionService_Delivery` -> `SpeechTransport` overhead lines + live body animation + facial lip-sync.
  - **Abstract Sink (`SquadStage`):** `Stage:pushAmbientLine` -> `Host:mirrorAmbientLine` -> conversation history + target slot `pulseSpeech` + `lastSpokenAt` nameplate glow.

---

## 6. Presentation, Adopter & Tooling Contracts

### 6.1 `SquadStage` Posture State Machine, Threat Scramble & Guard Liveliness (`psychopatzCore`)
Implemented in a new cohesive `PsychopatzConversationSquadStage_Lifecycle.lua` (`<= 280 LOC`) paired with `SquadStage_{Layout,Environment,Interaction,Overlay}.lua`:
- **Per-slot State Machine:** `standing_idle`, `seated`, `standing_up`, `walking_forward`, `front_ready`, `walking_back`, `sitting_down`, `alert`.
  - Selecting a seated member clears its temporary prop & facial activity immediately, plays `sit_out` (~800 ms), and **holds bounds glide until stand-up finishes**, then enters `walking_forward` (`GLIDE_MS = 480 ms`) -> `front_ready` (stamping `interruptedActivity` on conversation context when pulled mid-eat/drink/read/smoke).
  - Previous active speaker walks back (`walking_back`) and, if `parked` and `DailyLifecycle.Resolve().canSit == true`, plays `sit_in` (~850 ms) after a settle beat -> `seated`.
- **Natural Campfire Facing & Seating Depth:** Give background slots inward campfire angles (`SE` on the left, `S` in the center, `SW` on the right), turn smoothly to `S` on `walking_forward -> front_ready` (and toward banter partner while speaking), and draw slightly wider contact shadows for seated slots.
- **Transient Banter Context Handoff (0 save bytes):** Stamp `slot.lastAmbientTopic` (60 s TTL) whenever a slot speaks in `AmbientCircleRunner`, forwarding it into `conversationContext` if the player clicks that member to talk immediately afterward.
- **Posture Continuity Across `"Talk"` -> `"Return to Squad"`:** `DTCommon_TraderConversation_Squad.lua` snapshots `stage:getSlotPostures()` into `talkOpts.returnToSquad.options.savedSlotPostures` and passes `returningFromMember = true` (`DTCommon_TraderConversation.lua:308-320`). On reopen, `SquadStage` restores background postures directly (skipping entrance walk-in) so slots never pop between seated and standing.
- **`DangerGuard` `OutQuick` Threat Scramble:** `PsychopatzConversationView.lua:650-665` forwards `info` into `v.squadStage:applyAlertStance(true, info)`. Every seated/eating slot drops its prop & facial activity, plays `Bob_SitGround_OutQuick` (~420 ms) -> `weapon_aim`, emits a gated `combat.startle` voice cue, and routes `info.text` through the on-watch guard slot (`lastSpokenAt` glow + `pulseSpeech`). `abortWarn` clears alert cleanly.
- **Arrival & Bounded Ambient Banter:** Non-active guards react physically on stage open (friendly wave/salute, cautious nod/shrug, hostile aim); periodic `AmbientCircleRunner` banter runs every ~15–25 s (`maxTurns = 2..3`), automatically paused when `session.busy`, non-empty `msgInput` draft, Trade Window open, `alertActive == true`, or `self._animationsPaused == true`, and yields immediately on player submit or slot click. Speaking background slots pulse a subtle nameplate border/dot highlight (`slot.lastSpokenAt`, 2.5 s decay) in `SquadStage_Overlay_Callout.lua`.

### 6.2 `ProjectHoomans` Live Adoption, Headless `/` Seam, Debug Lab & XML Cleanup
- **Delegation:** `PNC_WorldClock`, `PNC_DeterministicStat`, `PNC_WorldHourNeeds` (pseudo-needs), and `PNC_AutonomyExecutor_RoamAmbient_Schedule` delegate directly to Core.
- **Live Idle & Props:** `PNC_AnimationScenes_Idle.lua` calls `PsychopatzCore.Performance.Idle.PickNext(...)`; `ambient.roam.eat`/`drink` attach `secondary` (`Bip01_Prop2`) food/drink props on `eat_*`/`drink` steps (cleared before `wipe_brow`/`wipe_head`).
- **CoPresence Fix & Parked-Caravan Eligibility:** Fix `PNC_CoPresenceService_Topics.lua:146-147` (`audience` from nearby `players`), wire `AmbientCircleRunner` story providers into `CoPresenceService_Topics`, admit parked mobile visits & rendezvous `WAITING` holds into `RoamAmbient_Policy` + `AutonomyTaskProvider`, and consult `ActorDailyLifecycle` in `RoamingSeat.CanAttemptGuard` so >= 1 guard remains standing on watch.
- **Headless `/` Opener Seam:** Add `buildHeadlessSpec` + `Openers.BuildHeadlessSpec(entry, player)` in `PNC_ConversationOpeners.lua`; wire `PNC_InlineChatHosts.Build(entry, player)` to check `Openers.BuildHeadlessSpec` before falling back to `PNC.Conversation.BuildDefinition`.
- **Debug Lab & XML Cleanup:** Mount compact `PNC_AnimationStudio_LifecycleBar.lua` (`<= 180 LOC`, zero cost when closed) inside `PortraitTab`; delete 64 dead missing-clip XMLs + remove 2 nonexistent kick entries from `PNC_Combat.lua:39-40` & `PNC_Animation_BumpState.lua:62-65` and delete the 4 broken kick XMLs (total 68 missing-clip XMLs -> 0 errors in `pz_anim_verify.py`); prune stale rows in `PNC_PlayerAnimationDebugCatalog.lua` / `PNC_AnimationDebugCatalog.lua`.

### 6.3 `DynamicTrading` Parity (`DTCommon` + `DTAbstract` + `DTLive`)
- **Shared Caravan Banter Stories:** `DTCommon/common/media/lua/shared/DTCommon/Dialogue/Stories/caravan_banter.lua` (+ `Text/TL/caravan_banter_tl.lua`) registered via `AmbientCircleRunner.RegisterStoryProvider` — runs identically in live `DTLive` circles and `DTAbstract` `SquadStage`; add interrupted-meal greeting lines to `DTCommon` dialogue pools (+ `TL` parity).
- **`DTAbstract` MP-Safe Hydration (`DTCommon_TraderConvoSquad_Lifecycle.lua`):** Derives `travelState` (`"en_route"` iff `ca.lifecycleState == "traveling" or ca.journeyState == "en_route"`, else `"parked"`), `departureStage` (from `ActorDeparture`/`ActorDepartureClient`), `quirk` (`TraderAppetite.ResolveQuirk(record)`), resolved `feeling`, and food/drink item hints strictly from cached `DTCommon.Client.StockSummaries[traderID]` -> `DTCommon.Client.Snapshots[traderID]` -> (SP authority only) `Storage.LoadInventory` -> trail rations (`Base.TinnedBeans` / `Base.Crisps` / `Base.WaterBottle`). **0 extra network packets.**
- **`DTLive` Synchronous `/` Registration:** `DTCommon_TraderConversation_Open.lua` registers `buildHeadlessSpec` on `PNC.Conversation.Openers` -> calls `BuildSpec` with `{ mode = "physical", headless = true, _allowLiveEntryFallback = true, entry = entry, sceneMode = "single", fullView = false }` (single + nearby group modes; server-validated trade actions; **never opens `SquadStage`**).
- **Debug Lab:** Mount compact `DTCommon_TraderManager_LifecycleLab.lua` (`<= 160 LOC`, zero cost when closed) inside `DTCommon_TraderManager.lua` / `DTAbstract_DebugHub.lua`.

---

## 7. File Touch & Modularity Plan (`<= 350 LOC` Guard)

| Repo | File | Current LOC | Planned Action | Post-Edit Target LOC |
| :--- | :--- | :---: | :--- | :---: |
| `Core` | `42.23/.../Runtime/PC_WorldClock.lua` | new | Promote from `PNC_WorldClock.lua` + `ConvoRuntimeReset` | ~240 |
| `Core` | `42.23/.../Actors/PsychopatzDeterministicStat.lua` | new | Promote from `PNC_DeterministicStat.lua` | ~155 |
| `Core` | `42.23/.../Actors/PsychopatzActorDailyLifecycle.lua` | new | Stateless O(1) schedule, pseudo-needs, weather, personality/quirk, watch rotation | ~280 |
| `Core` | `42.23/.../Performance/PsychopatzPerformanceIdle.lua` | new | `PC_RingCache`-backed unified idle selector (`portrait` & `live`) | ~220 |
| `Core` | `common/.../Definitions/Animations/CoreIdles.lua` | new | Self-registering idles, postures, consumables & weapon poses | ~260 |
| `Core` | `42.23/.../ConvoEngine/AmbientCircleRunner.lua` | new | Unified `ConvoSession` + `PC_Registry` story provider + `PC_RingCache` runner | ~290 |
| `Core` | `common/.../Dialogue/Stories/social_core_stories_ambient.lua` + `TL` | new | Migrated quirk/rumor/world-era/personality stories (`EN` + `TL`) | ~240 / ~180 |
| `Core` | `42.23/.../ConvoEngine/PsychopatzAmbientBanter.lua` | 253 | **Delete** (0 prod callers; zero shims) | 0 |
| `Core` | `42.23/.../ConvoEngine/ConvoRuntimeReset.lua` | 102 | Replace `AmbientBanter` with `AmbientCircleRunner`; keep `Register` hooks | ~105 |
| `Core` | `42.23/.../Events/PC_EngineSignals.lua` | 208 | Delegate `GetWorldAgeHours()` to `PC_WorldClock` | ~205 |
| `Core` | `42.23/.../Actors/PsychopatzActorDeparture.lua` | 348 | Reuse `PC_WorldClock.GetWorldAgeHours()` | ~340 |
| `Core` | `42.23/.../ConvoEngine/PsychopatzConvoAtmosphere.lua` | 270 | Add `context.activity` patience modifiers | ~285 |
| `Core` | `42.23/.../ConvoEngine/DialogueFlow.lua` | 282 | Add `ctx.activity` & `ctx.interruptedActivity` to `extractUtilityInputs` / utility scoring | ~300 |
| `Core` | `42.23/.../UI/Components/PsychopatzPortraitPanel_View.lua` | 420 | **Split** animation/weapon/prop control into `_Animation.lua`; retire `"player"` AnimSet switch | **<= 290** |
| `Core` | `42.23/.../UI/Components/PsychopatzPortraitPanel_Animation.lua` | new | Unified `zombie/idle` `PNCPortraitWeapon`, `setWeaponStance`, `setWeaponPreviewAttacking`, `setTemporaryProp` | ~220 |
| `Core` | `42.23/.../UI/Components/PsychopatzPortraitPanel_Equipment.lua` | 48 | Always allocate `equipmentPreviewBody` for dynamic-prop panels; in-place `SetTemporaryProp` / weapon stow/restore | ~150 |
| `Core` | `42.23/.../UI/Conversation/Parts/PsychopatzConversationSquadStage_Lifecycle.lua` | new | Posture state machine, `OutQuick` threat scramble, voice reflex gating, `AmbientCircleRunner` pump, `getSlotPostures` | ~280 |
| `Core` | `42.23/.../UI/Conversation/Parts/PsychopatzConversationSquadStage_{Environment,Layout,Interaction}.lua` | 280 / 337 / 352 | Delegate posture/idle/banter to `_Lifecycle.lua` (retires `IDLE_ROTATION` & raw `walkingUntil`) | <= 250 / 320 / 330 |
| `Core` | `42.23/.../UI/Conversation/Parts/PsychopatzConversationSquadStage_Overlay_Callout.lua` | 371 | Split `drawFloatingTag` (with `lastSpokenAt` speaker glow) into `SquadStage_Overlay_Tags.lua` | **<= 230** + ~180 |
| `Core` | `42.23/.../UI/Conversation/PsychopatzConversationView.lua` | 687 | Minimal 6-line edit forwarding `DangerGuard` `info` to `squadStage:applyAlertStance(true, info)` | ~690 *(touched minimally)* |
| `Core` | `tools/pz_anim_studio/pz_anim_studio/exporters/core_idles.py` + `project_hoomans.py` | new / 715 | Add unified `core_idle` exporter bundle (Core portrait XML + PH live XML + Lua) | ~180 / ~725 |
| `Core` | `tools/convo_sandbox/{convo_sandbox.py,sandbox_worker.lua}` | — | Replace `PsychopatzAmbientBanter` refs with `AmbientCircleRunner`; add story/banter audit gate | +~70 |
| `PH` | `42.23/.../Base/PNC_WorldClock.lua` & `Needs/PNC_DeterministicStat.lua` | 255 / 154 | Thin delegates to `PsychopatzCore.WorldClock` & `DeterministicStat` | ~35 / ~25 |
| `PH` | `42.23/.../Needs/PNC_WorldHourNeeds.lua` | 422 | Delegate pseudo-need math to Core `ActorDailyLifecycle` / `DeterministicStat` | **<= 375** |
| `PH` | `42.23/.../Executors/PNC_AutonomyExecutor_RoamAmbient_{Schedule,Policy}.lua` | 118 / 238 | Delegate schedule to Core; admit parked mobile visits & rendezvous `WAITING` holds | ~70 / ~255 |
| `PH` | `42.23/.../Executors/PNC_AutonomyExecutor_RoamingSeat_Policy.lua` | 257 | Consult `ActorDailyLifecycle` watch discipline in `CanAttemptGuard` | ~275 |
| `PH` | `42.23/.../Autonomy/PNC_AutonomyTaskProvider.lua` | 460 | Minimal ~8-line parked-caravan admission hook via `RoamAmbient_Policy` | ~465 *(touched minimally)* |
| `PH` | `42.23/.../Visuals/PNC_AnimationScenes_Idle.lua` & `...Definitions_Ambient.lua` | 132 / 352 | Query Core `Performance.Idle.PickNext`; attach `secondary` props on `ambient.roam.{eat,drink}` steps | ~160 / ~350 |
| `PH` | `42.23/.../Autonomy/PNC_CoPresenceService_Topics.lua` | 368 | Fix `:146` `audience` bug; wire `AmbientCircleRunner` domain story providers | **<= 330** |
| `PH` | `42.23/.../Conversation/PNC_ConversationOpeners.lua` & `InlineChat/PNC_InlineChatHosts.lua` | 92 / 193 | Add `buildHeadlessSpec` / `Openers.BuildHeadlessSpec` and route `Hosts.Build` through it | ~125 / ~210 |
| `PH` | `42.23/.../UI/AnimationStudio/PNC_AnimationStudio_LifecycleBar.lua` + `PortraitTab.lua` | new / 629 | Mount compact Lifecycle & Posture Preview bar (<= 10 wiring lines in `PortraitTab`) | ~180 / ~638 |
| `PH` | `42.23/.../Combat/PNC_Combat.lua`, `PNC_Animation_BumpState.lua`, 68 XMLs, Debug catalogs | — | Remove 2 nonexistent kick entries + delete 68 broken missing-clip XMLs + prune debug catalogs | net reduction |
| `DT` | `DTCommon/common/.../Dialogue/Stories/caravan_banter.lua` + `Text/TL/caravan_banter_tl.lua` | new | Shared caravan ambient banter stories (`AmbientCircleRunner.RegisterStoryProvider`, `EN` + `TL`) | ~260 / ~220 |
| `DT` | `DTCommon/42.23/.../Conversation/DTCommon_TraderConvoSquad_Lifecycle.lua` + `_Squad.lua` | new / 183 | MP-safe `travelState`, `departureStage`, `quirk`, cached stock food/drink hints (0 extra packets) | ~160 / ~205 |
| `DT` | `DTCommon/42.23/.../DTCommon_TraderConversation_Squad.lua` | 356 | Snapshot/restore `savedSlotPostures` across `Talk -> Return to Squad` & hydrate `SquadStage` lifecycle fields | **<= 345** |
| `DT` | `DTCommon/42.23/.../DTCommon_TraderConversation_Open.lua` + `...Conversation.lua` | 177 / 443 | Add `BuildHeadlessSpecForNPC` in `_Open.lua`; minimal `headless` / `_allowLiveEntryFallback` guard in `BuildSpec` | ~240 / ~450 |
| `DT` | `DTCommon/42.23/.../DTCommon_TraderManager_LifecycleLab.lua` + `...TraderManager.lua` | new / 472 | Compact zero-cost-when-closed Lifecycle & Posture Preview lab (<= 10 wiring lines in `TraderManager`) | ~160 / ~480 |
