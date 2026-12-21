# Progress — Unified Social Pipeline

- **Status:** `IN_PROGRESS` (`U1` starting)
- **Baseline HEADs:** `psychopatzCore@3cd31430`, `ProjectHoomans@5b57b0b31`, `DynamicTrading@e9604ee6`
- **Verified Gaps:**
  - Live screenshot showed `"fuck you"` falling through `DTCommon_TraderConvoPolicy` to `"Tell me what you need from the road."` because social NLU & relationship-mutation primitives lived only in `ProjectHoomans`.
  - Live screenshot showed `route_to_player_result` logged while Hattie's radio chat box stayed on `"Checking my map for your coordinates..."` due to `DTAbstract_CoreConversation.lua:195` reading `inline.session` instead of `Conversation.GetActiveHost()`.
