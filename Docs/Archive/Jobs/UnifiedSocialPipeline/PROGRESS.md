# Progress — Unified Social Pipeline

- **Status:** `READY FOR USER LIVE TEST`
- **Baseline HEADs:** `psychopatzCore@3cd31430`, `ProjectHoomans@5b57b0b31`, `DynamicTrading@e9604ee6`
- **Implementation Commit Vector (local `main`, unpushed):**
  - `psychopatzCore@f4e92e69` (`U1`–`U3` + inspector diagnostics)
  - `ProjectHoomans@c4fa9024e` (`U4a`: delegated portable social catalog to Core, `-368/+24` lines)
  - `DynamicTrading@063c8d32` (`U4b`: wired DT traders to Core social pipeline, fixed `RouteToPlayerResult` active host delivery, en-route choice state, EN/TL `trader_social_ext.convo`)

## Completed Phases
- **`U1` (`psychopatzCore@f4e92e69`):** Transit-aware channel descriptors (`transit`, `physicalGift`, `GetEscalationExit`, `WrapDelivery`), declarative `SocialActRegistry` + `RegisterConsequenceHook` / `EmitApplied`, portable `PsychopatzSocialNLU`, and 16 sharded EN/TL `.convo` packs under `ConvoBlocks/social/acts/`.
- **`U2` (`psychopatzCore@f4e92e69`):** Server-authoritative `ApplySocialEventOnTable` / `ApplySocialEvent` / `ApplyConversationEffect` (dedup, cooldowns, saturation caps, `hostilityCount`, morale), `PsychopatzActorGiftService` (`MarketSense` valuation + neutral fallback), `PsychopatzActorSocialServer` / `PsychopatzActorSocialClient` over `PC_Transport`.
- **`U3` (`psychopatzCore@f4e92e69`):** Host diagnostics (`lastSocialAct`, `hostilityCount`, `lastSocialState`) surfaced in `PsychopatzConvoInspector`.
- **`U4a` (`ProjectHoomans@c4fa9024e`):** `Catalog_Register.lua` slimmed to delegate portable social concepts/patterns to `PsychopatzSocialNLU` while retaining `PNC/ConvoEngine/Registry` packs (including `pnc.social.profanity`). Verified `semantics_convo_engine` `11/11 lua | tier0=15/15`.
- **`U4b` (`DynamicTrading@063c8d32`):**
  - Fixed `DTAbstract_CoreConversation.lua` `onRouteToPlayerResult` to deliver via `Conversation.GetActiveHost()` (resolving missed `"Copy - heading your way (~Xm, ETA ~Yh)."` line in Hattie's radio box).
  - Wired `DTCommon_TraderConvoPolicy.lua` to `PsychopatzSocialNLU`, `SocialActRegistry` (registering `DynamicTrading.TraderSocial` price-modifier hook), `Channel.ToDSLContext` (passing `actorRole`, `actorVoiceRegister`, `relationshipTier`), `ActorSocialClient.SubmitSocialAct`, and local `ConvoDSL` + `Channel.WrapDelivery` fallback.
  - Updated `DTCommon_TraderConvoChoices.lua` so `summon_trader` shows disabled `"Heading your way (en route)"` when `record.ca.route` is active.
  - Added EN/TL `trader_social_ext.convo` overrides extending `social.act.insult`.
  - Verified full suite `18/18 lua | tier0=15/15`.
- **`U5` (Closure):** Cross-repo `tier0=15/15`, zero bare `table.sort` in modified/added Lua files, clean `git diff --check`, and docs updated to `READY FOR USER LIVE TEST`.

## Verified Screenshot Notes
- **`[4/4 0m]`** on `CH 101.0` is genuine distance (not a formatting bug): `PsychopatzRadioOSSignals.lua` computes bearing/distance whenever `raw.x`/`raw.y` are present, so `0m` indicates the trader was sharing the player's coordinates during testing.

## Known Pre-Existing Unrelated Failures (Untouched)
- `psychopatzCore`: `profiler_telemetry_test.lua::profiler_server_composition` (`OnClientCommand` count `expected=1 actual=4` in `00_PsychopatzCore_Server_Init`).
- `ProjectHoomans`: `conversation_director_alpha_test.lua::conversation_director` (`INSUFFICIENT_CALM_NPCS`).
