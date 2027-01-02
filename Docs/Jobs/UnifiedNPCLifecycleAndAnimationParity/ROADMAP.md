# Roadmap: Unified NPC Daily Lifecycle, Idle System & Animation/Banter Parity

> **Gate Status:** **Phase 0 COMPLETE (`2027-01-02`) — HARD STOP FOR USER REVIEW & APPROVAL.** Do not start Phase 1 until the user approves this discovery-verified plan.

## Parent Objective
Establish a single Core-owned **NPC Daily Lifecycle, Unified Idle/Posture, Weapon-Aware Portrait, and Multi-Actor Ambient Banter** pipeline across `psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading` so that:
1. Live NPCs (`ProjectHoomans` + `DTLive`, zero `SquadStage`, native synchronous `/` `InlineChat` support) and abstracted groups (`DTAbstract` `SquadStage`) share **one** daily clock/schedule, **one** personality/weather-aware idle & posture selector, and **one** `ConvoSession`/`DialogueStories` banter pipeline.
2. Armed guards are lively, expressive, and talkative on both surfaces (reacting on arrival, sitting with weapons when parked while maintaining caution-weighted watch discipline via `100 - axes.bravery`, stowing weapons to eat/drink/smoke from cached stock/rations during schedule windows on `secondary` `Bip01_Prop2` / `primary` smoke hand without flicker, standing up before walking forward when selected, snapping up via `OutQuick` on `DangerGuard` threats, and participating in multi-actor squad banter).
3. All verified split systems, bugs, and dangling code in scope (`PsychopatzAmbientBanter.lua`, `PNC_CoPresenceService_Topics.lua:146`, `"player"` portrait AnimSet lockout, `PNC_PortraitSpeech.xml`, and all 68 missing-clip PH XMLs across 4 AnimSet directories) are cleanly retired or fixed.

---

## Phase 0 — Deep Read-Only Discovery & Plan Polish (`COMPLETE — HARD STOP`)
- [x] Verified live git baselines across all 3 repos (`psychopatzCore` `9fced61b`, `ProjectHoomans` `4174507fd`, `DynamicTrading` `b2505144` — all `main`, clean).
- [x] Completed recursive NPC lifecycle, schedule, personality/quirk, weather, `DTLive` parked caravan, MP replication (`DTCommon_StorageSync` / `StockSummaries` / `Snapshots`), `DangerGuard`, and `VoicePlayback` sweep.
- [x] Verified all 1,641 Build 42 vanilla `Bob/*.x` clips + 40 Core `PC_Social/*.x` clips on disk, verified `UI3DModel`/`AnimatedModel`/`AdvancedAnimator` rebind semantics in `pz-java-baseline`, confirmed vanilla eat/drink/read `secondary` (`Bip01_Prop2`) hand attachment, caught the unarmed `Equipment`/`Facial` body-sharing hazard, and classified all 68 missing-clip PH XMLs across `player/actions` (34), `zombie/bumped` (29, of which 4 kick XMLs have active callers in `PNC_Combat.lua:39-40` & `PNC_Animation_BumpState.lua:62-65`), `zombie/staggerback` (2), and `zombie/thump` (3).
- [x] Traced every `PsychopatzAmbientBanter` reference across all 3 repos, verified `PNC_CoPresenceService_Topics.lua:146` (`okCtx`/`ctxMod` + deleted `AudienceFromPlayers`), verified `Host:mirrorAmbientLine` vs `Stage:pushAmbientLine`, and designed the synchronous `buildHeadlessSpec` seam for `DTLive` `/` (`InlineChat`).
- [x] Audited `PNC_AnimationStudio`, `DTAbstract_DebugHub` / `DTCommon_TraderManager`, `pz_anim_studio`, `convo_sandbox.py`, and recorded exact LOC + modular slice targets (`<= 350 LOC`) in `ARCHITECTURE.md`.

---

## Phase 1 — Core Unified Lifecycle, Idle & Ambient Circle Kernel (`psychopatzCore`)
1. **WorldClock & DeterministicStat Promotion:**
   - Promote `PsychopatzCore.WorldClock` (`Runtime/PC_WorldClock.lua`, registered in `ConvoRuntimeReset.Register("core.world_clock", ...)`) and `PsychopatzCore.DeterministicStat` (`Actors/PsychopatzDeterministicStat.lua`).
   - Delegate `PC_EngineSignals.GetWorldAgeHours()` (`:48-57`) and `PsychopatzActorDeparture` (`:55-66`) to `PC_WorldClock`.
2. **Unified `ActorDailyLifecycle` (`Actors/PsychopatzActorDailyLifecycle.lua`):**
   - Implement O(1) deterministic `GetScheduleWindow`, `GetPseudoNeeds`, and `Resolve(actor, ctx)` (0 ModData bytes).
   - Wire `caution = 100 - axes.bravery` + `axes.loyalty` watch rotation, `actor.quirk` + `actor.traits` (`smoker`, `bookworm`, `coffee_lover`, `teetotaler`) utility bias, and `ctx.env` weather/exposure reactivity.
   - Integrate `context.activity` patience modifiers in `PsychopatzConvoAtmosphere.lua` (`:72-104`) and `ctx.activity` / `ctx.interruptedActivity` inputs in `DialogueFlow.lua` (`:120-269`).
3. **Unified Idle Selector (`Performance/PsychopatzPerformanceIdle.lua` + `Definitions/Animations/CoreIdles.lua`):**
   - Register all verified standing micro-idles, seated camp idles, posture transitions, and consumables (Section 4.1 of `ARCHITECTURE.md`) with `portrait` + `live` bindings, `propHand` (`secondary` for eat/drink/read, `primary` for smoke), `facial`, and valid `voiceEvent` (`mood.bored`, `mood.shiver`, `action.smoke`, `combat.startle`).
   - Back anti-repeat LRU on `PC_RingCache`, cleared via `ConvoRuntimeReset`.
4. **Unified `AmbientCircleRunner` & Retirement of `PsychopatzAmbientBanter.lua`:**
   - Implement `ConvoEngine/AmbientCircleRunner.lua` (`ConvoSession` + `DialogueStories` + `PC_Registry` story providers + `WorldKnowledge` provenance/appraisal + `RecordOverheardFacts` + `PC_RingCache` cooldowns, registered with `ConvoRuntimeReset`).
   - Migrate `QUIRK_OPENERS`, `personality_tell`, `world_era`, and world-rumor story flows into `common/.../Dialogue/Stories/social_core_stories_ambient.lua` + `Text/TL/social_core_stories_ambient_tl.lua` (reusing `social_ambient_banter.lua` pools).
   - Delete `PsychopatzAmbientBanter.lua` (zero shims), clean `ConvoRuntimeReset.lua:4,57-59`, update `tools/convo_sandbox/sandbox_worker.lua:390,4269,5584`, and migrate the 2 affected Core tests (`ambient_banter_and_hearsay_test.lua`, `broadcast_digest_unmount_and_primitives_test.lua`) + rebuild manifest.
- **Gate:** `psychopatzCore`: `python3 tests/run_tests.py --suite all` + `--tier 0` + `pz_verify.py --kahlua --severity WARNING` PASS; commit locally on `psychopatzCore` `main`.

---

## Phase 2 — Unified Weapon-Aware Portrait AnimSets, Prop Swapping & Exporter Parity (`psychopatzCore`)
1. **Validated Portrait AnimSet XMLs (`common/media/AnimSets/zombie/idle/PNC_Portrait*.xml`):**
   - Add XMLs exclusively referencing verified Build 42 `.x` stems (Section 4.1 of `ARCHITECTURE.md`): sit/stand/quick-stand (`unarmed`, `firearm`, `handgun`, `2handed`), eat/drink/smoke/read, micro-idles (`ShiftWeight`, `TiredStretch`, `PullAtCollar`, `Yawn`, `IdleExt`, `Shiver`), weapon resting/aim/walk/attack (`weapon_aim`, `weapon_attack`, `walk`), and guard gestures. Zero `<m_TrackTimeToVariable>` on looped nodes.
   - Repair `PNC_PortraitSpeech.xml` (`Bob_Idle` -> `PC_CalmExplain`).
   - Visually verify sit/stand/eat/smoke/weapon-emote pelvis grounding and prop-hand alignment via `pz_anim_studio__render_preview` 3-view renders.
2. **Modular Portrait Panel Refactor & Flicker-Free Dynamic Props:**
   - Extract `PsychopatzPortraitPanel_Animation.lua` (`<= 220 LOC`) from `PsychopatzPortraitPanel_View.lua` (`420 -> <= 290 LOC`).
   - Retire `model:setAnimSetName("player")` (`_View.lua:349-354`) and `self.weaponPoseActive` early-return lockout (`:160`); drive ALL portraits on single AnimSet `"zombie"` with `PNCPortraitWeapon` (`unarmed|firearm|handgun|2handed`) + `PNCPortraitState`, preserving `setWeaponStance` & `setWeaponPreviewAttacking` compatibility for `PNC_NPCAuthoringPortraitView.lua:93-102` and `PsychopatzActorSocialClient.lua:266-267`.
   - Upgrade `PsychopatzPortraitPanel_Equipment.lua` (`48 -> ~150 LOC`) so `Equipment.Build` always initializes `panel.equipmentPreviewBody` when `panel.portraitAnimationEnabled == true` or `spec.supportDynamicProps == true` (unarmed + armed share the exact same detached body with `Facial`), and add flicker-free in-place `setTemporaryProp(fullType, { hand = "secondary"|"primary", stowWeapon = true, facialActivity = "eat"|"drink"|"smoke" })` + `clearTemporaryProp()`.
3. **`pz_anim_studio` Unified `CoreIdles` Exporter:**
   - Add `tools/pz_anim_studio/pz_anim_studio/exporters/core_idles.py` wired from `exporters/project_hoomans.py` emitting Core portrait XML + PH live XML + 1 self-registering Lua file (`dry_run` supported).
- **Gate:** `pz_anim_verify.py` (0 errors on `psychopatzCore`) + Core UI/portrait tests + `pytest tools/pz_anim_studio/tests` + Kahlua lint PASS; commit locally on `psychopatzCore` `main`.

---

## Phase 3 — `ProjectHoomans` Live Lifecycle Adoption, Headless `/` Seam, Debug Lab & XML Cleanup (`ProjectHoomans`)
1. **Core Delegation:** Delegate `PNC_WorldClock.lua`, `PNC_DeterministicStat.lua`, `PNC_WorldHourNeeds.lua` (pseudo-needs), and `PNC_AutonomyExecutor_RoamAmbient_Schedule.lua` directly to Core.
2. **Live Idle Parity, Props & Parked-Caravan Eligibility:**
   - Route `PNC_AnimationScenes_Idle.lua` (`Scenes.TryIdle`) through Core `Performance.Idle.PickNext(actorID, { surface = "live", ... })`.
   - Add `props = { secondaryFrom = "action_item", fallbackSecondary = "Base.TinnedBeans"|"Base.WaterBottle" }` onto the `eat_*`/`drink` steps of `ambient.roam.eat` / `ambient.roam.drink` (`PNC_AnimationSceneDefinitions_Ambient.lua`) while keeping `wipe_brow`/`wipe_head` prop-free.
   - Admit parked mobile settlement visits (`faction.mobile.visit.active == true`) and rendezvous waits (`group.state == "WAITING"` / `destinationKind == "RENDEZVOUS"`) into `PNC_AutonomyExecutor_RoamAmbient_Policy.lua` + `PNC_AutonomyTaskProvider.lua`, and consult `ActorDailyLifecycle` watch discipline in `PNC_AutonomyExecutor_RoamingSeat_Policy.lua` (`CanAttemptGuard`).
3. **CoPresence Bugfix & `AmbientCircleRunner` Adoption:**
   - Fix `PNC_CoPresenceService_Topics.lua:146-147` (replace undefined `okCtx`/`ctxMod`/`AudienceFromPlayers` with direct nearby-player radius collection) and query Core `AmbientCircleRunner` story providers so domain stories (e.g. `DynamicTrading` caravan banter) run natively in live overhead circles.
4. **Headless `/` (`InlineChat`) External Opener Seam:**
   - Add optional `buildHeadlessSpec` + `Openers.BuildHeadlessSpec(entry, player)` in `PNC_ConversationOpeners.lua`.
   - Wire `PNC_InlineChatHosts.Build(entry, player)` to check `Openers.BuildHeadlessSpec(entry, player)` before `PNC.Conversation.BuildDefinition(entry, player)`.
5. **Debug Lab & 68 Missing-Clip XML Cleanup:**
   - Add compact `PNC_AnimationStudio_LifecycleBar.lua` (`<= 180 LOC`, zero cost when closed) mounted in `PNC_AnimationStudio_PortraitTab.lua` (also clean `:485` stale `weaponPoseActive = false`).
   - Delete 64 dead missing-clip XMLs (`34` `player/actions/PNC_PH_*.xml`, `25` `zombie/bumped`, `2` `zombie/staggerback`, `3` `zombie/thump`), remove nonexistent `PNC_FrontKick`/`PNC_HighKick` from `PNC_Combat.lua:39-40` + `PNC_Animation_BumpState.lua:62-65` and delete the 4 broken kick XMLs, and prune stale rows from `PNC_PlayerAnimationDebugCatalog.lua` & `PNC_AnimationDebugCatalog.lua`.
- **Gate:** `pz_anim_verify.py` (0 errors on `ProjectHoomans`) + `python3 tests/run_tests.py --suite all` + `--tier 0` + `pz_verify.py --kahlua --severity WARNING` PASS; commit locally on `ProjectHoomans` `main`.

---

## Phase 4 — Lively `SquadStage` Choreography + `DynamicTrading` (`DTAbstract` & `DTLive`) Parity (`psychopatzCore` -> `DynamicTrading`)
1. **`psychopatzCore` (`SquadStage` Choreography):**
   - Add `PsychopatzConversationSquadStage_Lifecycle.lua` (`<= 280 LOC`) owning the per-slot posture state machine (`standing_idle`, `seated`, `standing_up`, `walking_forward`, `front_ready`, `walking_back`, `sitting_down`, `alert`), `en_route`/rain standing-only rule, meal/drink/smoke/read props + `setFacialActivity`, cold/night hand-warming + shiver, posture continuity snapshot/restore (`returningFromMember = true` + `savedSlotPostures`), cooldown-gated voice/foley reflexes (`mood.bored`, `mood.shiver`, `action.smoke`, `combat.startle` on isolated `surfaceID`, silenced during `session.busy`/TTS/pause), arrival guard reactions, and bounded `AmbientCircleRunner` chatter (`maxTurns = 2..3`, paused while busy/typing/TradeWindow/alert/paused; immediate yield on player submit/click).
   - Upgrade `SquadStage:applyAlertStance(alertActive, info)` + 6-line `PsychopatzConversationView.lua:650-665` `DangerGuard` `warn` forwarding for synchronized `OutQuick` threat scramble + on-watch guard warning callout.
   - Split `drawFloatingTag` into `PsychopatzConversationSquadStage_Overlay_Tags.lua` (`<= 180 LOC`) and add subtle `slot.lastSpokenAt` speaker nameplate glow (2.5 s decay).
2. **`DynamicTrading` (`DTCommon` + `DTAbstract` + `DTLive`):**
   - Add `DTCommon/common/.../Dialogue/Stories/caravan_banter.lua` + `Text/TL/caravan_banter_tl.lua` registered via `AmbientCircleRunner.RegisterStoryProvider` (serves both live `DTLive` circles and `DTAbstract` `SquadStage`), plus interrupted-meal greeting lines (`EN` + `TL`) in `DTCommon` dialogue pools.
   - Add `DTCommon_TraderConvoSquad_Lifecycle.lua` (`<= 160 LOC`) hydrating `SquadStage` members with MP-safe `travelState` (`ca.lifecycleState`/`ca.journeyState`), `departureStage`, `quirk` (`TraderAppetite.ResolveQuirk`), resolved `feeling`, cached stock/trail-ration food/drink hints (**0 extra packets**), and `interruptedActivity`; snapshot/restore `savedSlotPostures` across `Talk -> Return to Squad` in `DTCommon_TraderConversation_Squad.lua`.
   - Add `DTCommon_TraderManager_LifecycleLab.lua` (`<= 160 LOC`, zero cost when closed) wired into `DTCommon_TraderManager.lua` / `DTAbstract_DebugHub.lua`.
   - Add synchronous `BuildHeadlessSpecForNPC` in `DTCommon_TraderConversation_Open.lua` (with `headless = true`, `_allowLiveEntryFallback = true`, `sceneMode = "single"`, `fullView = false` — strictly zero `SquadStage`) registered as `buildHeadlessSpec` on `PNC.Conversation.Openers` so pressing `/` near live `DTLive` merchants/guards talks natively in both single and nearby group modes with server-validated trades.
- **Gate:** `psychopatzCore` + `DynamicTrading` (`DT_STANDALONE` `PNC == nil` + `DT_EXPANDED`) `python3 tests/run_tests.py --suite all` + Kahlua lint PASS; commit locally in repo order (`psychopatzCore` first, then `DynamicTrading`).

---

## Phase 5 — Cross-Repo Verification, Audit Tooling & Closure (All 3 Repos)
1. **Tooling & Sandbox Audit:** Extend `psychopatzCore/tools/convo_sandbox/{convo_sandbox.py,sandbox_worker.lua}` to audit all registered `AmbientCircleRunner` / `DialogueStories` providers (`caravan_banter`, `social_core_stories_ambient`) for closed-end leaves, `EN`+`TL` overlay parity, and valid registered animations.
2. **Comprehensive Domain Tests (All 3 Repos):**
   - `psychopatzCore`: `WorldClock` + `DeterministicStat` + `ActorDailyLifecycle` determinism, `100 - axes.bravery` watch rotation, weather/quirk bias, `ConvoAtmosphere`/`DialogueFlow` activity & `interruptedActivity`, `ConvoRuntimeReset` cleanup (0 save bytes); `AmbientCircleRunner` dual-sink parity & `PsychopatzAmbientBanter` full retirement; `SquadStage` posture state machine, `DangerGuard` `OutQuick` scramble, `en_route`/rain never sits, shared `equipmentPreviewBody` weapon stow/restore + facial chew/sip/smoke sync, `returningFromMember` posture continuity, gated voice reflexes, and bounded ambient banter.
   - `ProjectHoomans`: Core clock/stat/schedule delegation, `PNC_AnimationScenes_Idle` Core routing, `ambient.roam.{eat,drink}` `secondary` props, `CoPresenceService_Topics` audience fix + `AmbientCircleRunner` provider dispatch, parked mobile visit/rendezvous eligibility + guard watch discipline, and `PNC_InlineChatHosts` external `buildHeadlessSpec` routing.
   - `DynamicTrading`: `DT_STANDALONE` (`PNC == nil`) parity, MP-safe cached-stock/trail-ration hydration (0 packets), `caravan_banter` story validation, and `DTLive` headless `/` routing (`DTCommon_TraderConversation`, single + group, strictly zero `SquadStage`).
3. **Final Gates:**
   - `python3 tests/run_tests.py --suite all` in `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading`
   - `pz_anim_verify.py` (0 errors across Core & PH)
   - `pz_verify.py --kahlua --severity WARNING` (0 errors/warnings across all 3 repos)
   - `convo_sandbox.py --audit-all --audit-ui --strict` (0 findings)
   - `git diff --check` across all 3 repos
4. **Closure:** Reconcile `PROGRESS.md` to `READY FOR USER LIVE TEST`, commit doc closure locally, and deliver a concise SP/MP live playtest checklist.

---

## Verified Risks & Edge Cases (Phase 0)
1. **Unarmed Portrait `Facial` vs. `Equipment` Desync:** Prevented by always initializing `equipmentPreviewBody` for `portraitAnimationEnabled` / `supportDynamicProps` panels (`ARCHITECTURE.md` §4.2).
2. **Armed Guard Gesture Clipping in Single-AnimSet `zombie/idle`:** Because vanilla `wavehi_Rifle`/`yesRifle` rely on `m_SubStateBoneWeights` rather than separate `.x` clips, Phase 2 must render-verify armed `salute`/`yes`/`no`/`wavehi` via `pz_anim_studio__render_preview` and map 2H/rifle guards to non-clipping clips (`Bob_EmoteSalute_Casual`, `Bob_EmoteYes`, `Bob_IdleRifleExt01`, `Bob_EmoteShrugRifle`) or stow-on-back where needed.
3. **`NPCAuthoringPortraitView` & `ActorSocialClient` Compatibility:** Preserved by keeping `setWeaponStance` and `setWeaponPreviewAttacking` working natively on `zombie/idle` (`Bob_AttackRifle_Small`, `Bob_AttackHandgun`, `Bob_AttackBat`).
4. **Voice Reflex Collision with Active Dialogue / TTS:** Prevented by isolating ambient voice reflexes onto a separate `surfaceID` and gating on `!session.busy && !ttsActive && !voiceActive && !_animationsPaused`.
5. **Synchronous `/` Projection Race in MP:** Prevented by `_allowLiveEntryFallback = true` + `headless = true` portrait bypass in `DTCommon_TraderConversation.BuildSpec` while triggering non-blocking `CoreClient.RequestActorsIfDue(1000)` in the background.
6. **Live Caravan Order Conflicts on Settlement Visits / Rendezvous:** Handled generically in `RoamAmbient_Policy` + `RoamingSeat_Policy` (zero trader-only AI loop) so caravans keep native PH movement/departure ownership while eating, warming hands, and maintaining guard watch when parked.
