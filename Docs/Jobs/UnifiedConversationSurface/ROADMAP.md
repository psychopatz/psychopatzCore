# Roadmap — Unified Conversation Surface & Medium-Aware Dialogue Adapter

## Parent Objective
Unify Full Conversation GUI, Headless `"/"` World InlineChat, and Radio Inline Dialogue as thin presentation consumers over a single Core `PsychopatzConversationHost` adapter with first-class `channel.*` medium awareness in `ConvoDSL`, event-driven dirty-state refreshes, zero stale quick-reply bugs, and modular `DynamicTrading` conversation slices.

## Non-Goals
- Do not introduce a second conversation engine, a second `MsgInput` widget, or revive CodeBuilder.
- Do not patch vanilla Project Zomboid files.
- Do not change NPC ambient/beat transport (`DialogueBeats` / `SpeechTransport` / `SocialFlavorClient`).
- Do not launch native Project Zomboid or push/publish without explicit user authorization.

---

## Phases & Acceptance Gates

### Phase S0 — Live Codebase Audit & Job Documentation (**COMPLETE**)
- **Purpose:** Verify the exact root cause of the radio `"What's your name?"` bug, map all three surface splits across `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading`, and lock contracts in `Docs/Jobs/UnifiedConversationSurface/`.
- **Evidence:** `AUDIT.md`, `ARCHITECTURE.md`, `ROADMAP.md`, `PROGRESS.md`, `HANDOFF.md`, `AGENT_RUNBOOK.md` verified against clean `main` HEADs (`psychopatzCore@949322b6`, `ProjectHoomans@aeb774b6d`, `DynamicTrading@d69230c2`). Zero production edits.

---

### Phase S1 — Core Unified Host, Channel Contract & Medium-Aware `ConvoDSL` (`psychopatzCore`)
- **Dependencies:** `S0`.
- **Owned Paths (`psychopatzCore`):**
  - New: `common/media/lua/shared/PsychopatzCore/Conversation/PsychopatzConversationChannel.lua`
  - New: `common/media/lua/client/PsychopatzCore/UI/Conversation/PsychopatzConversationHost.lua`
  - Edit: `common/media/lua/shared/PsychopatzCore/ConvoEngine/ConvoDSL/ConvoDSL_Schema.lua`
  - Edit: `common/media/lua/shared/PsychopatzCore/ConvoEngine/ConvoDSL/ConvoDSL.lua`
  - Edit: `common/media/lua/shared/PsychopatzCore/Conversation/PsychopatzActorConversationLanding.lua`
  - Edit: `common/media/lua/client/PsychopatzCore/UI/Conversation/PsychopatzConversation.lua`
  - Edit: `common/media/lua/client/PsychopatzCore/UI/Conversation/PsychopatzConversationView.lua`
  - Edit: `common/media/lua/client/PsychopatzCore/UI/Conversation/PsychopatzConversationInline.lua`
  - Edit: `42.23/media/lua/client/PsychopatzCore/Actors/PsychopatzActorKnowledgeClient.lua`
  - New Test: `tests/domains/social_conversation/unified_conversation_host_and_channel_test.lua`
- **Responsibilities:**
  1. Implement `PsychopatzConversationChannel` (`in_person`, `radio`, extensible registry, capability table, `ToDSLContext`).
  2. Add `channel.medium`, `channel.remote`, and `channel.signal_quality` to `ConvoDSL_Schema.lua`; upgrade `ConvoDSL.lua`'s standalone default catalog selector to evaluate full `[when]` predicates (`string`, pipe-lists, `bool`, specificity).
  3. Upgrade `PsychopatzActorConversationLanding.Build` to keep `nodes[landingID].choices` dynamically evaluated on every `enterNode` / `refreshChoices` with optional `when` capability/context predicates.
  4. Implement `PsychopatzConversationHost` (active-host registry `GetActiveHost`/`MarkActorDirty`, single busy-safe `refreshSpec`, event-driven `ActorKnowledgeClient` subscription, domain `formatSpeakerLabel` callback, unified `getSnapshot` & zero-cost `getDiagnostics`).
  5. Refactor `PsychopatzConversationView` and `PsychopatzConversationInline` (`"radio"` & `"world"` surface profiles) to consume `Host`; remove hardcoded `"guard"`/`"merchant"` role strings and duplicated 500 ms `refreshPresentation` / choice refresh logic from `PsychopatzConversationInline.lua`; update `PsychopatzActorKnowledgeClient.lua` to use `Conversation.GetActiveHost` + `MarkActorDirty`.
- **Acceptance Gate (`TEST_VERIFIED`):**
  - `unified_conversation_host_and_channel_test.lua` proves:
    1. Radio identity exchange while `session.busy == true` queues updated choices into `pendingChoices`, removes `"What's your name?"` on `finishPending()`, updates `session.spec`, and never resurrects `"What's your name?"` on subsequent `enterNode("landing")`.
    2. Full view, inline radio, and inline world surfaces all resolve through `GetActiveHost` and converge on identical `refreshSpec` snapshots when `ActorKnowledgeClient.ApplySnapshot` fires.
    3. `ConvoDSL` standalone catalog selects `[channel.medium=radio, channel.signal_quality=weak]` vs `[channel.medium=in_person]` deterministically without `ProjectHoomans`.
    4. `Host:getDiagnostics()` reports surface/medium/capabilities/choiceIDs cleanly without overhead when uninspected.
  - `python3 tests/run_tests.py --rebuild-manifest && python3 tests/run_tests.py --suite all` in `psychopatzCore` passes (`--tier 0` green, zero bare `table.sort`, zero require cycles).
  - Local commit in `psychopatzCore` on `main`.

---

### Phase S2 — `ProjectHoomans` `"/"` InlineChat & Async Receipt Convergence (`ProjectHoomans`)
- **Dependencies:** `S1` committed in `psychopatzCore`.
- **Owned Paths (`ProjectHoomans`):**
  - Edit: `42.23/media/lua/client/PNC/Conversation/InlineChat/PNC_InlineChat.lua`
  - Edit: `42.23/media/lua/client/PNC/Conversation/InlineChat/PNC_InlineChatOpen.lua`
  - Edit: `42.23/media/lua/client/PNC/Conversation/InlineChat/PNC_InlineChatHosts.lua`
  - Edit: `42.23/media/lua/client/PNC/Conversation/InlineChat/PNC_InlineChatLifecycle.lua`
  - Edit: `42.23/media/lua/client/PNC/Conversation/InlineChat/PNC_InlineChatSession.lua`
  - Edit: `42.23/media/lua/client/PNC/Conversation/Definition/PNC_ConversationDefinition_Lifecycle_Refresh.lua`
  - Edit: `42.23/media/lua/client/PNC/Conversation/Definition/PNC_ConversationDefinition_Lifecycle_Disclosure.lua`
  - New Test: `tests/domains/conversation_director/inline_and_full_surface_parity_test.lua`
- **Responsibilities:**
  1. Migrate `PNC_InlineChatOpen` / `PNC_InlineChatSession` / `PNC_InlineChatLifecycle` onto `PsychopatzCore.Conversation.OpenInline(spec)` using the `"world"` surface profile — deleting duplicate `MsgInput` construction, duplicate close/focus teardown, and duplicate `session:update()` pumping while keeping `PNC_InlineChatTargets` (world targeting/highlights/positioning) and `PNC_ConversationGroup` (multi-target fanout) intact.
  2. Register active inline target host(s) with `PsychopatzCore.Conversation.Host` so `GetActiveHost(npcID)` matches full GUI, `"/"` single-target inline, and `"/"` nearby group primary/member hosts.
  3. Update `PNC_ConversationDefinition_Lifecycle_Refresh.lua` (`refreshForNPC`) and `..._Disclosure.lua` (`ReceiveDisclosureResult`) to route via `Conversation.GetActiveHost(npcID)` instead of `Conversation.instance`.
- **Acceptance Gate (`TEST_VERIFIED`):**
  - `inline_and_full_surface_parity_test.lua` proves:
    1. Knowledge snapshots, identity reveals, and disclosure receipts update both Full GUI and `"/"` InlineChat identically (including removing `"Ask name"` / refreshing suggestions when `session.busy == true`).
    2. `"/"` InlineChat preserves nearby group fanout, target cycling (`prev`/`next`), mode/scope toggles, faction toll quick-replies, combat response overlays, and clean mutual exclusion with Full GUI and Radio Inline.
  - `python3 tests/run_tests.py --rebuild-manifest && python3 tests/run_tests.py --domain conversation_director --domain semantics_convo_engine` and `--tier 0` pass in `ProjectHoomans`.
  - Local commit in `ProjectHoomans` on `main`.

---

### Phase S3 — `DynamicTrading` Medium-Aware `.convo` Dialogue & Modular Conversation Split (`DynamicTrading`)
- **Dependencies:** `S1` committed in `psychopatzCore` (and `S2` for expanded parity).
- **Owned Paths (`DynamicTrading`):**
  - Edit: `Contents/mods/DTCommon/42.23/media/lua/client/DTCommon/DTCommon_TraderConversation.lua` (slim to thin public facade `<= 350 LOC`)
  - New: `Contents/mods/DTCommon/42.23/media/lua/client/DTCommon/Conversation/DTCommon_TraderConvoContext.lua`
  - New: `Contents/mods/DTCommon/42.23/media/lua/client/DTCommon/Conversation/DTCommon_TraderConvoChoices.lua`
  - New: `Contents/mods/DTCommon/42.23/media/lua/client/DTCommon/Conversation/DTCommon_TraderConvoPolicy.lua`
  - New: `Contents/mods/DTCommon/42.23/media/lua/client/DTCommon/Conversation/DTCommon_TraderConvoIdentity.lua`
  - New: `Contents/mods/DTCommon/42.23/media/lua/client/DTCommon/Conversation/DTCommon_TraderConvoTopics.lua`
  - New: `Contents/mods/DTCommon/42.23/media/lua/client/DTCommon/Conversation/DTCommon_TraderConvoSquad.lua`
  - Edit: `Contents/mods/DTCommon/42.23/media/lua/client/DTCommon/DTCommon_TraderDialogueLines.lua`
  - Edit: `Contents/mods/DTCommon/common/media/translation/EN/ConvoBlocks/social/trader_trading.convo`
  - New/Edit: `Contents/mods/DTCommon/common/media/translation/TL/ConvoBlocks/social/trader_trading.convo`
  - Edit/Extend: `tests/domains/conversation_radio_ui/conversation_radio_ui_test.lua` and `trader_dialogue_referral_test.lua`
- **Responsibilities:**
  1. Decompose the 3,015-line `DTCommon_TraderConversation.lua` monolith into the thin facade + 6 cohesive slices (`<= 350 LOC` target each); skip loading/building `SquadStage` descriptors entirely on radio calls.
  2. Supply `channel = Channel.Resolve(...)`, `formatSpeakerLabel`, dynamic `choices` with declarative `when` gates (`physicalTrade` vs `remoteSummon` vs `nameKnown`), and event-driven `rebuildOnDirty` (retiring 500 ms `refreshPresentation` polling).
  3. Move radio vs. live/nearby trader openings, trade-unavailable-over-radio, occupation, and guard-watch lines into `trader_trading.convo` (EN + TL) using `[channel.medium=radio]` / `[channel.signal_quality=weak]` / `[channel.medium=in_person]` predicates; slim `DTCommon_TraderDialogueLines.lua` into a `.convo`-backed resolver.
- **Acceptance Gate (`TEST_VERIFIED`):**
  - Radio conversation test reproduces the exact screenshot scenario (`Stranger` -> `What's your name?` -> `I'm Psycho patz` -> async server identity result while typing -> `Hattie` header + `"What's your name?"` replaced by `"Tell me about yourself."` + stays replaced after clicking another choice that returns to `"landing"`).
  - Verifies radio vs. live/nearby channel-aware `.convo` replies in both **Standalone (`PNC == nil`)** and **Expanded (`DTHoomans`)** profiles, and confirms zero SquadStage construction on radio calls.
  - `python3 tests/run_tests.py --rebuild-manifest && python3 tests/run_tests.py --suite all` in `DynamicTrading` passes.
  - Local commit in `DynamicTrading` on `main`.

---

### Phase S4 — Cross-Repo Regression, ConvoInspector Diagnostics & Closure (`psychopatzCore` + `ProjectHoomans` + `DynamicTrading`)
- **Dependencies:** `S1`–`S3`.
- **Responsibilities:**
  1. Wire `Host:getDiagnostics()` into `PsychopatzConvoInspector` (read-only on-demand view when Debug Hub Inspector is open; zero overhead when closed).
  2. Run full `--suite all` and `--tier 0` across all 3 repositories (`psychopatzCore`, `ProjectHoomans`, `DynamicTrading`) plus `git diff --check` and Kahlua2 static verification (zero bare `table.sort`, zero require cycles, zero legacy shims).
  3. Reconcile `PROGRESS.md` and `HANDOFF.md` with exact final SHAs, set status to `READY FOR USER LIVE TEST`, and present a concise SP/MP native in-game acceptance checklist covering Full GUI, `"/"` InlineChat, and Radio OS trader calls.
- **Exit Condition:** All 3 repo suites pass, zero split host/refresh implementations remain, and only user-owned native SP/MP playtesting remains.
