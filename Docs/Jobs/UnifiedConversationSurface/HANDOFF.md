# Handoff — Unified Conversation Surface & Medium-Aware Dialogue Adapter

- **State:** `CLEAN_CHECKPOINT` (S1 committed locally in `psychopatzCore`; moving to S2)
- **Parent Goal Status:** `IN_PROGRESS` (`S0`–`S1` complete; `S2`–`S4` remaining)
- **Primary Repository:** `/home/psychopatz/Zomboid/Workshop/psychopatzCore`
- **Branch:** `main`
- **Current Phase & Chunk:** `S2` — `ProjectHoomans` `"/"` InlineChat & Async Receipt Convergence

## Multi-Repository Commit / State Vector
| Repository | Branch | HEAD | Worktree |
| :--- | :--- | :--- | :--- |
| `psychopatzCore` | `main` | committing `S1` now | Phase `S1` files only |
| `ProjectHoomans` | `main` | `aeb774b6daf4504cdb70ffe9f1d7e9e4218b9ef8` (`aeb774b6d`) | Clean |
| `DynamicTrading` | `main` | `d69230c2eeecdd14c1a5c85814f6cfdb3843fbcf` (`d69230c2`) | Clean |

## What Became True in S1
- `PsychopatzCore.Conversation.Channel` and `PsychopatzCore.Conversation.Host` are live on `main` in `psychopatzCore`.
- `ConvoDSL_Schema.lua` accepts `channel.medium`, `channel.remote`, and `channel.signal_quality` (extensible via `Channel.RegisterMedium`).
- `ConvoDSL.lua` standalone default catalog evaluates full `[when]` predicates with specificity, priority, pipe lists, booleans, numbers, and deterministic seeded pick.
- `PsychopatzActorConversationLanding.lua` keeps `nodes[landingID].choices` dynamic and sorts with `PC_Util.sort`.
- `PsychopatzConversationView`, `PsychopatzConversationInline`, `PsychopatzConversation.CreateHeadless`, and `PsychopatzActorKnowledgeClient` all share `PsychopatzConversationHost` and `Conversation.GetActiveHost`/`MarkActorDirty`.
- Busy-queue identity reveal on Radio inline queues updated choices in `pendingChoices`, removes `"What's your name?"` on `finishPending()`, updates `session.spec`, and survives re-entering `"landing"`.
- Zero hardcoded `"guard"`/`"caravan_guard"`/`"merchant"` role strings and zero bare `table.sort` in S1 Core files.

## Known Unrelated Finding
- `psychopatzCore/tests/domains/debug_profiler_kernel/profiler_telemetry_test.lua::profiler_server_composition` fails pre-existing (`expected=1 actual=4` `OnClientCommand` listeners during `00_PsychopatzCore_Server_Init`).

## Exact Resume Action
Execute **Phase `S2`** in `ProjectHoomans` -> verify & commit -> **Phase `S3`** in `DynamicTrading` -> **Phase `S4`** cross-repo closure & `ConvoInspector` diagnostics.
