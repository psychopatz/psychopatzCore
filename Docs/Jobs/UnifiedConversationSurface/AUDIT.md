# Audit — Split Interactive Conversation Surfaces & Medium-Awareness Gaps

Verified against live source on `main`:
- `psychopatzCore @ 949322b6`
- `ProjectHoomans @ aeb774b6d`
- `DynamicTrading @ d69230c2`

---

## 1. Root Cause of the Radio `"What's your name?"` Persistence Bug

When a player speaks to a trader over Radio OS (`CH 101.0`) and completes the identity exchange (`What's your name?` -> `I'm Psycho patz` -> `Okay Psycho, nice to meet you. I'm Hattie.`), the header transitions from `Stranger` to `Hattie` while the `"What's your name?"` quick-reply button remains permanently visible. Three verified defects compound:

1. **Eager static choice baking at open time:**
   - `PsychopatzActorConversationLanding.lua:56-60, 146` evaluates `spec.choices(context)` once during `Landing.Build` and stores a frozen array on `landing.nodes.landing.choices`.
   - `DTCommon_TraderConversation.lua:1164-1182` dispatches `CoreClient.SubmitActorIdentityClaim` asynchronously and returns `nil`, so `Session:selectChoice` (`PsychopatzConversationSession.lua:455-483`) immediately re-enters `"landing"` with the original frozen choice array.
2. **`knowledgeKey` burned while `session.busy == true` in `PsychopatzConversationInline.lua`:**
   - When the server reply arrives, `PsychopatzActorKnowledgeClient.lua:311-331` (`deliverResponse`) updates `Client.Store`, calls `Inline.RefreshTitle()` (updating the header to `Hattie`), and queues Hattie's reply via `view.session:queueMessage("npc", ...)`, which sets `session.busy = true` for the 320–1800 ms typing delay.
   - On the 500 ms tick (`PsychopatzConversationInline.lua:466-488`), `active.spec.refreshPresentation(active.host)` (`DTCommon_TraderConversation.lua:2911-2942`) sees `cachedKey ~= activeKey` and returns the rebuilt `refreshed` spec (where `"What's your name?"` is replaced by `"Tell me about yourself."`).
   - `PsychopatzConversationInline.lua:472-475` **immediately writes `active.spec.knowledgeKey = refreshed.knowledgeKey`**, then checks `if ... active.host.session.busy ~= true` (line 477). Because Hattie is still typing (`busy == true`), the choice refresh is skipped — unlike `PsychopatzConversationView:refreshConversationSpec` (`PsychopatzConversationView.lua:334-340`), which preserves `self.session.pendingChoices = nextChoices`. On every later tick `cachedKey == activeKey`, so `refreshPresentation` returns `nil` forever.
3. **`session.spec` and `host.spec.nodes` are never updated in `Inline`:**
   - Even when `busy == false`, `PsychopatzConversationInline.lua:471-485` only overwrites `active.host.session.currentNode`, never `active.host.spec` or `active.host.session.spec`. The next choice returning to `next = "landing"` calls `Session:enterNode("landing")` -> `Session:getNode("landing")` (`PsychopatzConversationSession.lua:106-109`), reading the stale original `self.spec.nodes["landing"]` and resurrecting `"What's your name?"`.

---

## 2. Three-Surface Split-System Matrix

| Seam | Full Conversation GUI (`PsychopatzConversationView.lua`, 578 LOC) | Headless `"/"` World Chat (`PNC/Conversation/InlineChat/*.lua`, 12 files / 1,871 LOC) | Radio Inline Dialogue (`PsychopatzConversationInline.lua`, 785 LOC) | Defect / Duplication |
| :--- | :--- | :--- | :--- | :--- |
| **Host & Widget Ownership** | Owns `ISPanel`, `Session`, `portraitPart`/`squadStage`, `historyPart`, `choicesPart`, `extensionParts.msgInput` | **Zero calls to `Core.Conversation.OpenInline`** (`PNC_InlineChatOpen.lua:247` builds its own `MsgInput:new` over `CreateHeadless`) | Instantiates a **second** `MsgInput:new` (`PsychopatzConversationInline.lua:511`) over `CreateHeadless` with its own `TickBus` loop | Duplicate widget lifecycle, focus teardown, quick-reply dispatch, and `session:update()` ticking |
| **Spec & Choice Refresh** | `refreshConversationSpec` (`PsychopatzConversationView.lua:230-345`) updates `spec`, `session.spec`, `context`, `pendingChoices` (when busy), and live choices (when idle); polls `refreshPresentation` **every frame** (`:453`) | `PNC_InlineChatLifecycle.lua:158-161` only updates target entry context (`Hosts.RefreshLocked`); does not call `refreshConversationSpec` | Partial copy (`PsychopatzConversationInline.lua:466-488`) polling every 500 ms; drops `pendingChoices` when `busy == true`; never updates `session.spec` | Divergent refresh contracts, idle polling waste, and the radio stale-choice bug |
| **Async Knowledge & Disclosure Receipts** | Matched via `conv.instance` in `PsychopatzActorKnowledgeClient.lua:57-59`, `PNC_ConversationDefinition_Lifecycle_Refresh.lua:14-16`, and `..._Disclosure.lua:149` | **Missed by all three** (`conv.instance` is nil; `PNC.Conversation.InlineChat.State.host` is never registered in Core) | Matched only via a hardcoded `elseif inline` branch in `PsychopatzActorKnowledgeClient.lua:60-63`; missed by `PNC` receipt handlers | Inline surfaces silently miss knowledge/disclosure updates |
| **Quick-Reply / Choice Source** | `Session:setChoices` + `spec.choicePresentation` (`Input_Lifecycle_Navigation.lua:87`) for Hoomans; `Landing.Build` static table for DT | Custom `activeQuickReplies` (`PNC_InlineChat.lua:128-194`) merging toll, combat surface, and post-submit semantic suggestions | Custom `buildQuickReplies` (`PsychopatzConversationInline.lua:157-196`) intercepting `host.choicesPart:setChoices` | Three separate choice normalization & farewell-pinning implementations |
| **Text Submit Routing** | Hoomans: `PNC.ConvoEngine.DialogueInput.Submit`; DT: `PsychopatzActorConversationInput.Submit` | `PNC_InlineChatOpen.lua:161-199` (Toll -> `PNC.ConvoEngine.DialogueInput.Submit`) | `PsychopatzConversationInline.lua:570-589` (`spec.onInlineSubmit` -> `ActorInput.Submit`) | Surface-owned transmit/busy/close glue duplicated across inline hosts |
| **Speaker Label & Role Ownership** | `spec.npcName` / `squadStage` / `context.resolveSpeakerName` | `Config.TITLE` + world target highlights | `PsychopatzConversationInline.lua:198-226` hardcodes `"guard"`, `"caravan_guard"`, `"merchant"` inside `psychopatzCore` | Gameplay role-string leakage inside Core |

---

## 3. Medium-Awareness & Pipeline Findings

1. **No `channel.*` predicates in `ConvoDSL_Schema.lua`:**
   - `ConvoDSL_Schema.lua:62-240` defines `actor.*`, `rel.*`, `env.*`, `world.*`, `mood.*`, `trade.*`, `combat.*`, etc., but has **no `channel.medium`, `channel.remote`, or `channel.signal_quality`**.
   - As a result, `DTCommon_TraderDialogueLines.lua` (496 LOC) hardcodes parallel English Lua pools (`TRADE_REPLY_MERCHANT_NEARBY` vs. `TRADE_REPLY_MERCHANT_RADIO`, lines 76–106), bypassing `.convo` localization and third-party `extend dialogue` packs.
   - `DTCommon/common/media/translation/EN/ConvoBlocks/social/trader_trading.convo` (14 lines) cannot distinguish radio vs. face-to-face openings, and `story_trader_social.convo` emits `do trade` unconditionally.
2. **Standalone `ConvoDSL` default catalog ignores non-`topic` predicates:**
   - `ConvoDSL.lua:48-66` (`createDefaultCatalog`) only matches `cond.topic == wantedTopic`, ignoring `channel.*`, `rel.tier`, `actor.social_style`, etc., whenever `DynamicTrading` runs standalone (`PNC == nil`).
3. **`DTCommon_TraderConversation.lua` monolith (3,015 LOC / 118 KB):**
   - Mixes 7 unrelated domains in one file: channel/knowledge context projection, identity disclosure helpers, NLU policy (`policyFor`/`responseFor`), stock/rumor/route topic handlers, choice construction, physical 3D `SquadStage` portrait/weapon instantiation, and UI opening.
   - Scatters ad-hoc `mode == "radio"` / `mode ~= "radio"` checks instead of declarative channel capability gating.
   - Radio sessions still live in the same module as 3D `SquadStage` weapon/portrait instantiation helpers.
