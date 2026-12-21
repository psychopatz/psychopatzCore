# Progress — Unified Conversation Surface & Medium-Aware Dialogue Adapter

- **Parent Goal Status:** `IN_PROGRESS` (`S0` and `S1` complete; `S2`–`S4` remaining)
- **Current Phase:** `S2` — `ProjectHoomans` `"/"` InlineChat & Async Receipt Convergence
- **Primary Repo:** `psychopatzCore` (`Docs/Jobs/UnifiedConversationSurface/`)

## Accepted
- **Phase S0 — Live Codebase Audit & Job Documentation (`CODE_VERIFIED`):**
  - Verified clean `main` HEADs (`psychopatzCore@949322b6`, `ProjectHoomans@aeb774b6d`, `DynamicTrading@d69230c2`), root-caused the Radio `"What's your name?"` bug, cataloged the 3-surface split matrix, and authored job docs.
- **Phase S1 — Core Unified Host, Channel Contract & Medium-Aware `ConvoDSL` (`TEST_VERIFIED`):**
  - Added `PsychopatzConversationChannel.lua` (`in_person`, `radio`, extensible `RegisterMedium`, capability table, `ToDSLContext`, `MatchesWhen`).
  - Added `PsychopatzConversationHost.lua` (active-host registry `RegisterActiveHost`/`UnregisterActiveHost`/`GetActiveHost`/`GetActiveHosts`/`MarkActorDirty`, single busy-safe `refreshSpec`, event-driven `ActorKnowledgeClient` subscription, domain `formatSpeakerLabel` callback, `getSnapshot`, lazy `getDiagnostics`).
  - Added `channel.medium`, `channel.remote`, `channel.signal_quality` (+ `RegisterChannelMedium`) to `ConvoDSL_Schema.lua`.
  - Upgraded `ConvoDSL.lua` standalone default catalog selector to evaluate full `[when]` predicates with specificity scoring, priority, pipe lists, booleans, numbers, and deterministic seeded pick.
  - Upgraded `PsychopatzActorConversationLanding.lua` to keep `nodes[landingID].choices` as a dynamic closure with `Channel.MatchesWhen` filtering and `PC_Util.sort` (zero bare `table.sort`).
  - Migrated `PsychopatzConversation.lua` (`CreateHeadless` -> `Host.New`), `PsychopatzConversationView.lua` (`refreshConversationSpec` -> `host:refreshSpec`, dirty-flag refresh replacing per-frame polling), `PsychopatzConversationInline.lua` (`Host` consumer with `"radio"`/`"world"` surface profiles, zero hardcoded role strings, zero 500 ms polling; lazy-requires `Host` so `radio_os_core_test` stays lightweight), and `PsychopatzActorKnowledgeClient.lua` (`GetActiveHost` + `MarkActorDirty`).
  - Added `tests/domains/social_conversation/unified_conversation_host_and_channel_test.lua` (3/3 PASS) and updated `actor_lifecycle_gc_test.lua` (`GetActiveHost` fixture) + `social_memory_continuity_test.lua` (dynamic `choices` contract).

## Current Evidence
- `TEST_VERIFIED`: `psychopatzCore`:
  - `unified_conversation_host_and_channel_test.lua`: 3/3 PASS
  - `actors`, `radio_os`, `convo_engine_semantics` domains: PASS
  - `social_memory_continuity_test.lua`: PASS in full suite (`social_memory_bank_migration` 15.60s standalone)
  - `tier0`: 15/15 PASS
  - Pre-existing unrelated failure noted: `debug_profiler_kernel/profiler_telemetry_test.lua::profiler_server_composition` (`expected=1 actual=4` `OnClientCommand` listeners in `00_PsychopatzCore_Server_Init`).

## Known Gap
- Phases `S2` (`ProjectHoomans`), `S3` (`DynamicTrading`), and `S4` (cross-repo inspector diagnostics & closure) remain.

## Next Chunk
**Phase `S2` in `ProjectHoomans`:**
1. Migrate `PNC_InlineChatOpen`, `PNC_InlineChatHosts`, `PNC_InlineChatLifecycle`, and `PNC_InlineChatSession` onto `PsychopatzCore.Conversation.OpenInline(spec)` (`surfaceProfile = "world"`, `existingHost = State.host`, `groupActorIDs`/`matchActorID` registration, `host:tick()`).
2. Update `PNC_ConversationDefinition_Lifecycle_Refresh.lua` and `..._Disclosure.lua` to use `PsychopatzCore.Conversation.GetActiveHost(npcID)`.
3. Add and pass `tests/domains/conversation_director/inline_and_full_surface_parity_test.lua` + affected domains + `tier0`.
