# Architecture — Unified Conversation Adapter & Medium-Aware Dialogue Pipeline

## 1. Architectural Invariants
1. **Single Session & Refresh Authority (`PsychopatzCore.Conversation.Host`):** Full Conversation GUI, Headless `"/"` World Inline Chat, and Radio Inline Dialogue are thin presentation consumers over one shared session host. No UI surface may own its own `refreshPresentation` loop, choice cache, or active-actor lookup branch.
2. **Core Owns Mechanisms, Adopters Own Policy:** `psychopatzCore` never hardcodes gameplay role strings (`"guard"`, `"merchant"`, `"trader"`), trade rules, or Hoomans target resolvers. Domain labels, choices, semantic submission, and targeting are supplied via typed adapter hooks.
3. **Medium Is a First-Class Pipeline Concept (`channel.*`):** Communication medium (`in_person`, `radio`, extensible) and its derived capabilities flow from `Channel` -> `Session.context` -> `ConvoDSL` `[when]` predicates -> declarative choice filtering.
4. **Event-Driven Dirty Refresh (Zero Idle Polling):** Knowledge snapshots and actor state changes mark the active host dirty via subscription (`ActorKnowledgeClient` / `Conversation.MarkActorDirty`). Idle frames perform zero spec rebuilds.
5. **Dual-Mode Isolation & Kahlua2 Discipline:** `DTCommon` + `DTAbstract` must operate cleanly standalone (`PNC == nil`) and expanded (`DTHoomans`), with zero bare `table.sort`, zero hot-path allocations/closures, and cohesive modules (`<= 350 LOC` target).

---

## 2. Core Contracts (`psychopatzCore`)

### 2.1 `PsychopatzCore.Conversation.Channel` (`shared/PsychopatzCore/Conversation/PsychopatzConversationChannel.lua`)
Normalizes communication medium, surface kind, signal quality, and capability flags into one immutable descriptor attached to `spec.channel` and `spec.context.channel`:

```lua
-- Canonical channel descriptor returned by Channel.Resolve(specOrMode)
{
    medium = "radio",             -- "in_person" | "radio" (extensible via Channel.RegisterMedium)
    surface = "inline_radio",     -- "full" | "inline_world" | "inline_radio"
    isRemote = true,              -- derived from medium definition
    signalQuality = "clear",      -- "clear" | "degraded" | "weak" | nil (when in_person)
    freqKhz = 101000,             -- optional radio frequency metadata
    callsign = "CH 101.0",        -- optional display callsign
    capabilities = {
        physicalTrade = false,    -- true when in_person
        physicalExchange = false, -- true when in_person
        followOrders = false,     -- true when in_person
        remoteSummon = true,      -- true when radio
        remoteIntel = true,       -- true in both
        squadSwitch = false,      -- true when in_person + squad
    },
}
```
- **API:** `Channel.Resolve(input)`, `Channel.RegisterMedium(mediumID, defaults)`, `Channel.HasCapability(channel, capID)`, `Channel.ToDSLContext(channel, targetCtx)`.
- `Channel.ToDSLContext` projects flat keys (`channelMedium`, `channelRemote`, `channelSignalQuality`) onto any ConvoDSL selection context.

### 2.2 `ConvoDSL` Medium Predicates & Standalone Evaluator (`shared/PsychopatzCore/ConvoEngine/ConvoDSL/`)
- **`ConvoDSL_Schema.lua`:** Register core channel fields:
  - `channel.medium` -> `channelMedium` (`string`, extensible allowed set `{"in_person", "radio"}`)
  - `channel.remote` -> `channelRemote` (`bool`)
  - `channel.signal_quality` -> `channelSignalQuality` (`string`, `{"clear", "degraded", "weak"}`)
- **`ConvoDSL.lua` (`createDefaultCatalog`):** Upgrade the standalone default catalog selector to evaluate **all** `[when]` conditions (string equality, pipe-delimited lists/sets, booleans, numeric comparisons, specificity scoring, and deterministic seeded pick) — matching ProjectHoomans's catalog semantics when running standalone (`PNC == nil`).

### 2.3 Lazy Dynamic Choices in `PsychopatzActorConversationLanding.lua`
- `Landing.Build(spec)` preserves dynamic choice evaluation by storing `nodes[landingID].choices` as a **closure/function** (`function(context, session) ... end`) that re-collects capability-gated actions + `spec.choices(context)` + deterministic `PC_Util.sort` on every `enterNode` and `refreshChoices` call.
- Choices may declare optional `when` capability/context gates (e.g., `when = { remote = true }`, `when = { capability = "physicalTrade" }`) evaluated automatically during choice collection.

### 2.4 Unified Adapter: `PsychopatzCore.Conversation.Host` (`client/PsychopatzCore/UI/Conversation/PsychopatzConversationHost.lua`)
Replaces duplicated session-wrapper, refresh, and active-host lookup logic across `PsychopatzConversationView`, `PsychopatzConversation.CreateHeadless`, `PsychopatzConversationInline`, and `PsychopatzActorKnowledgeClient`.

```text
  Full View (PsychopatzConversationView) ──┐
  Radio Bar (Inline: surface="radio")    ──┼──► PsychopatzConversationHost (Single Adapter)
  World "/" (Inline: surface="world")    ──┘       ├── Session + Lifecycle + Channel
                                                   ├── Active Host Registry (GetActiveHost)
                                                   ├── Event-Driven Dirty Refresh (refreshSpec)
                                                   ├── Busy-Safe pendingChoices Queueing
                                                   ├── Normalized Snapshot & Speaker Label
                                                   └── Zero-Cost-When-OFF getDiagnostics()
```

#### Public Contract
- **Registry:**
  - `Conversation.RegisterActiveHost(host)` / `Conversation.UnregisterActiveHost(host)`
  - `Conversation.GetActiveHost(actorID, sourceActorID)` — single lookup used by `ActorKnowledgeClient` and all adopter async receipt handlers (`ProjectHoomans`, `DynamicTrading`). Supports multi-host groups (such as `"/"` nearby group chat) by matching primary or member hosts.
  - `Conversation.MarkActorDirty(actorID, sourceActorID)` — marks matching active host(s) dirty for spec refresh.
- **Host Methods:**
  - `Host.New(spec, options)` — constructs normalized `channel`, initializes `Lifecycle.Begin`, creates `Conversation.Session`, subscribes to `ActorKnowledgeClient` once (unsubscribed cleanly on `close`).
  - `host:start()` — starts `session` and emits initial snapshot.
  - `host:tick(nowMs)` — runs `Lifecycle.Update`, `session:update()`, and flushes pending `dirty` spec refresh cleanly (never polling `refreshPresentation` when clean).
  - `host:refreshSpec(newSpec)` — **single canonical in-place refresh**:
    1. Updates `self.spec`, `self.channel`, `self.session.spec`, `self.session.context`, `self.session.npcID`.
    2. Handles speaker switches (saving pause-switch exchange, resetting queue, loading new speaker history).
    3. Re-resolves `currentNode` and evaluates dynamic `node.choices`.
    4. **Busy-safe choice update:** If `session.busy == true` or `#session.queue > 0` or `session.pendingChoices ~= nil`, writes `session.pendingChoices = nextChoices` (delivered automatically by `Session:finishPending()` the moment typing finishes); otherwise calls `session:setChoices(nextChoices)` immediately.
    5. Emits `"spec_refreshed"` / `"snapshot_changed"` to attached consumer views.
  - `host:submitText(value, widget)` — delegates to `spec.onSubmit` or `Conversation.ActorInput.Submit`.
  - `host:selectChoice(choiceOrID)` — delegates to `spec.onSelectChoice` or `session:selectChoice`, with unified busy guard and farewell detection.
  - `host:resolveSpeakerLabel()` — calls domain callback `spec.formatSpeakerLabel(context, knowledge, channel)` first, falling back only to `spec.publicName` / `spec.npcName` / `"Stranger"` (zero hardcoded role strings in Core).
  - `host:getSnapshot()` — returns `{ speakerLabel, title, channel, interactive, busy, statusText, transcript, quickReplies, choices }`.
  - `host:getDiagnostics()` — lazy on-demand table for `PsychopatzConvoInspector` (`{ surface, medium, isRemote, capabilities, knowledgeRevision, busy, queueLength, pendingChoicesCount, activeChoiceIDs }`; zero overhead when inspector is closed).

### 2.5 Thin Presentation Consumers (`psychopatzCore`)
- **`PsychopatzConversationView.lua`:** Instantiates/binds `Host` with `surface = "full"`; `refreshConversationSpec` delegates to `self.host:refreshSpec(spec)` and only updates visual widgets (`portraitPart`, `squadStage`, `extensionParts`).
- **`PsychopatzConversationInline.lua`:** Single compact `MsgInput` presentation shell consuming `Host` with pluggable **`surfaceProfile`**:
  - **`"radio"` profile (`surface = "inline_radio"`):** Docks beside Radio OS (`SyncToRadio`), auto-closes when Radio OS hides/powers off, formats `CH %.1f [bars bearing dist] Speaker`, triggers `pulseTransmit` / `EmitRadioNoise` / `DrainBattery` on transmit.
  - **`"world"` profile (`surface = "inline_world"`):** Supports draggable or world-target positioning, mode/scope toggles, prev/next target cycling, `maxTranscriptLines = 0` overhead mode, and custom quick-reply providers (e.g., toll/combat overlays).
- **`PsychopatzActorKnowledgeClient.lua`:** Replaces hardcoded `conv.instance` / `conv.Inline.active` branching with `Conversation.GetActiveHost(actorID, sourceActorID)` + `Conversation.MarkActorDirty(actorID, sourceActorID)`.

---

## 3. Adopter Integration Contracts

### 3.1 `ProjectHoomans`
- **`PNC_InlineChatOpen.lua` & `PNC_InlineChatLifecycle.lua`:** Stop constructing a private `MsgInput` and manually pumping `session:update()`. Open `PsychopatzCore.Conversation.OpenInline(spec)` using the `"world"` surface profile while keeping `PNC_InlineChatTargets` (target selection/highlights/world anchoring) and `PNC_ConversationGroup` (multi-NPC fanout) as ProjectHoomans-owned adapters.
- **`PNC_ConversationDefinition_Lifecycle_Refresh.lua` & `..._Disclosure.lua`:** Look up active conversations via `PsychopatzCore.Conversation.GetActiveHost(npcID)` instead of `PsychopatzCore.Conversation.instance`. Knowledge snapshots, identity reveals, and disclosure replies now work identically across Full GUI, Headless `"/"` InlineChat, and any future Hoomans Radio OS voice/text call.

### 3.2 `DynamicTrading`
- **Modular Decomposition of `DTCommon_TraderConversation.lua` (3,015 LOC -> thin facade + 6 cohesive slices `<= 350 LOC`):**
  ```text
  DTCommon/42.23/media/lua/client/DTCommon/
  ├── DTCommon_TraderConversation.lua              -- Thin public facade (Open, BuildSpec, OpenForNPC, CanOpenNPC, RegisterExternalOpener)
  └── Conversation/
      ├── DTCommon_TraderConvoContext.lua          -- Channel, capability, relationship, and knowledge context projection
      ├── DTCommon_TraderConvoChoices.lua          -- Declarative medium- & knowledge-gated choices (dynamic closure)
      ├── DTCommon_TraderConvoPolicy.lua           -- Shared NLU policy & .convo response dispatch (all surfaces)
      ├── DTCommon_TraderConvoIdentity.lua         -- Identity exchange & disclosure helpers over Core ActorKnowledgeClient
      ├── DTCommon_TraderConvoTopics.lua           -- Stock summary, rumors, market news, weather, route/summon topic replies
      └── DTCommon_TraderConvoSquad.lua            -- Physical SquadStage roster/portrait/weapon builder (loaded only when in_person)
  ```
- **Medium-Aware `.convo` Dialogue (`DTCommon/common/media/translation/{EN,TL}/ConvoBlocks/social/trader_trading.convo`):**
  - Author `[channel.medium=radio]` (including `[channel.signal_quality=weak]`) and `[channel.medium=in_person]` variants for trader opening, trade-unavailable-on-radio, trade-open-nearby, occupation, and guard watch replies.
  - Keep `DTCommon_TraderDialogueLines.lua` as a thin `.convo`-backed resolver with safe fallback literals (retiring duplicated hardcoded nearby-vs-radio prose tables).
- **Event-Driven Spec Refresh:** `DTCommon_TraderConversation` registers a lightweight spec-rebuilder hook (`spec.rebuildOnDirty`) invoked by `PsychopatzConversationHost` only when `ActorKnowledgeClient` publishes a changed snapshot for the active actor — zero 500 ms or per-frame polling.
