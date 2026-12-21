# Progress — Unified Conversation Surface & Medium-Aware Dialogue Adapter

- **Parent Goal Status:** `READY FOR USER LIVE TEST` (`S0`–`S4` complete & locally committed on `main` across all 3 repos)
- **Current Phase:** `S4` — Cross-Repo Diagnostics & Closure (`COMPLETE`)
- **Primary Repo:** `psychopatzCore` (`Docs/Jobs/UnifiedConversationSurface/`)

## Accepted Phases
- **Phase S0 — Live Codebase Audit & Job Documentation (`CODE_VERIFIED`):**
  - Root-caused the Radio `"What's your name?"` stale quick-reply bug, documented the 3-surface split matrix, and locked contracts.
- **Phase S1 — Core Unified Host, Channel Contract & Medium-Aware `ConvoDSL` (`psychopatzCore`, `11ce19b4` + `40320f54`, `TEST_VERIFIED`):**
  - Added `PsychopatzConversationChannel.lua` and `PsychopatzConversationHost.lua` (active-host registry `GetActiveHost`/`GetActiveHosts`/`MarkActorDirty`, busy-safe `refreshSpec`, event-driven `ActorKnowledgeClient` subscription, domain `formatSpeakerLabel` callback, lazy `getDiagnostics`).
  - Added `channel.medium`, `channel.remote`, and `channel.signal_quality` (+ `RegisterChannelMedium`) to `ConvoDSL_Schema.lua`.
  - Upgraded `ConvoDSL.lua` standalone default catalog selector to evaluate full `[when]` predicates (specificity, priority, pipe lists, booleans, numbers, deterministic seeded pick).
  - Converted `PsychopatzActorConversationLanding.lua` to dynamic `choices` closure with `Channel.MatchesWhen` and `PC_Util.sort`.
  - Migrated `PsychopatzConversation.lua`, `PsychopatzConversationView.lua`, `PsychopatzConversationInline.lua`, and `PsychopatzActorKnowledgeClient.lua` onto `PsychopatzConversationHost` (zero hardcoded role strings, zero idle polling).
  - Added `tests/domains/social_conversation/unified_conversation_host_and_channel_test.lua` (3/3 PASS) and updated `actor_lifecycle_gc_test.lua` + `social_memory_continuity_test.lua`.
- **Phase S2 — `ProjectHoomans` `"/"` InlineChat & Async Receipt Convergence (`ProjectHoomans`, `5b57b0b31`, `TEST_VERIFIED`):**
  - Migrated `PNC_InlineChatOpen`, `PNC_InlineChatHosts`, `PNC_InlineChatLifecycle`, and `PNC_InlineChatSession` onto `PsychopatzCore.Conversation.OpenInline(spec)` (`surfaceProfile = "world"`, `groupActorIDs` registration, `host:tick()`), removing private `MsgInput:new`.
  - Routed `PNC_ConversationDefinition_Lifecycle_Refresh.lua` and `..._Disclosure.lua` through `PsychopatzCore.Conversation.GetActiveHost(npcID)` (including group members).
  - Added `tests/domains/conversation_director/inline_and_full_surface_parity_test.lua` (2/2 PASS).
- **Phase S3 — `DynamicTrading` Medium-Aware `.convo` Dialogue & Modular Split (`DynamicTrading`, `e9604ee6`, `TEST_VERIFIED`):**
  - Decomposed `DTCommon_TraderConversation.lua` (3,015 LOC -> 420 LOC facade + 6 cohesive slices under `DTCommon/Conversation/`).
  - Skipped loading/building `SquadStage` completely on remote radio calls.
  - Replaced 500 ms `refreshPresentation` polling with event-driven `rebuildOnDirty` and domain `formatSpeakerLabel`.
  - Added medium-aware `[channel.medium=radio]` / `[channel.signal_quality=weak]` / `[channel.medium=in_person]` variants in EN + TL `trader_trading.convo`; slimmed `DTCommon_TraderDialogueLines.lua` onto `ConvoDSL` + `Channel.ToDSLContext`.
  - Added `radio_identity_reveal_and_medium_convo_parity` test (reproducing exact screenshot flow + standalone `PNC == nil` `.convo` selection + zero SquadStage on radio).
  - Full `DynamicTrading` suite: `PASS 18/18 lua | tier0=15/15`.
- **Phase S4 — Cross-Repo Regression, `ConvoInspector` Diagnostics & Closure (`psychopatzCore`, this commit, `TEST_VERIFIED`):**
  - Wired read-only on-demand `Inspector.GetActiveConversationHosts()` and active host summary rows in `PsychopatzConvoInspector.GetBrainSnapshot()` (zero overhead when closed).
  - Extended `convo_inspector_providers_and_live_feed_test.lua` using real `Conversation.RegisterActiveHost`/`UnregisterActiveHost`.
  - Verified `tier0=15/15` across all 3 repositories, `git diff --check` clean, zero bare `table.sort`, zero hardcoded `"guard"`/`"caravan_guard"`/`"merchant"` role strings in Core conversation modules.

## Known Unrelated Pre-Existing Test Failures (Not Touched)
- `psychopatzCore/tests/domains/debug_profiler_kernel/profiler_telemetry_test.lua::profiler_server_composition` (`expected=1 actual=4` `OnClientCommand` listeners during `00_PsychopatzCore_Server_Init`).
- `ProjectHoomans/tests/domains/conversation_director/conversation_director_alpha_test.lua::conversation_director` (`CoPresenceService.TryTriggerAmbientBubble` returns `INSUFFICIENT_CALM_NPCS`).

## Next Action
- **User-owned native SP/MP in-game live test** (no further developer-side implementation remaining).
