# Unified Conversation Surface & Medium-Aware Dialogue Adapter

## Parent Objective
Eliminate the split conversation host, refresh, and quick-reply pipelines across all three interactive UI surfaces — **Full Conversation GUI** (`PsychopatzConversationView`), **Headless `"/"` World Inline Chat** (`PNC.Conversation.InlineChat`), and **Radio Inline Dialogue** (`PsychopatzCore.Conversation.Inline`) — by consolidating them as thin presentation consumers over a single authoritative Core adapter (`PsychopatzCore.Conversation.Host`) with first-class communication-medium awareness (`channel.*` in `ConvoDSL`), event-driven dirty-state refreshes, and modular trader conversation slices.

## Why This Exists
Live playtesting exposed that asking an NPC trader's name over Radio (`CH 101.0`) updates the speaker label (`Stranger` -> `Hattie`), yet leaves `"What's your name?"` permanently stuck in the quick-reply pills. Live codebase auditing traced this to three split host/refresh implementations, static landing choice baking, a busy-queue refresh race, missing async receipt wiring on inline hosts, zero `channel.*` predicates in `ConvoDSL`, and a 3,015-line `DTCommon_TraderConversation.lua` monolith.

## Participating Repositories (Strict Dependency Order)
1. **`psychopatzCore`** (Primary Owner — Job Docs & Shared Mechanisms)
   - `Contents/mods/PsychopatzCore/common/media/lua/shared/PsychopatzCore/Conversation/`
   - `Contents/mods/PsychopatzCore/common/media/lua/shared/PsychopatzCore/ConvoEngine/ConvoDSL/`
   - `Contents/mods/PsychopatzCore/common/media/lua/client/PsychopatzCore/UI/Conversation/`
   - `Contents/mods/PsychopatzCore/42.23/media/lua/client/PsychopatzCore/Actors/`
2. **`ProjectHoomans`** (Adopter — `"/"` InlineChat & Async Receipt Parity)
   - `Contents/mods/ProjectHoomans/42.23/media/lua/client/PNC/Conversation/InlineChat/`
   - `Contents/mods/ProjectHoomans/42.23/media/lua/client/PNC/Conversation/Definition/`
3. **`DynamicTrading`** (Adopter — Medium-Aware `.convo` Dialogue & Modular Trader Conversation)
   - `Contents/mods/DTCommon/common/media/translation/{EN,TL}/ConvoBlocks/social/`
   - `Contents/mods/DTCommon/42.23/media/lua/client/DTCommon/`

## Document Map
- **`AUDIT.md`** — Line-verified root cause of the radio `"What's your name?"` bug, full 3-surface split matrix, `ConvoDSL` medium-awareness gaps, and monolith metrics.
- **`ARCHITECTURE.md`** — Stable contracts for `PsychopatzConversationHost`, `PsychopatzConversationChannel`, `ConvoDSL` `channel.*` predicates, surface profiles (`full`, `inline_radio`, `inline_world`), event-driven dirty refresh, and modular `DTCommon` decomposition.
- **`ROADMAP.md`** — Phased execution plan (`S0`–`S4`) with file ownership, legacy retirements, and behavioral acceptance gates.
- **`PROGRESS.md`** — Verified current truth, baseline SHAs, and the single immediate Next Chunk.
- **`HANDOFF.md`** — Resumable multi-repo session baton.
- **`AGENT_RUNBOOK.md`** — Sequential execution rules, Kahlua2/SP-MP constraints, canonical test commands, and Git safety rules.
