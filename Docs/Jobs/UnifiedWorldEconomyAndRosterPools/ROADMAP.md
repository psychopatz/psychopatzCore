# Unified World Economy, Archetype Roster Pools & Event-Ready Simulation Primitives — Roadmap

## Parent Objective
Replace rigid single-archetype traders, artificial XP/tier caps, fragmented sandbox knobs, and split Core/PH resource-upkeep pipelines with **one unified, MarketSense-calibrated, RimWorld-style Wealth Points + Rarity-Weighted Archetype Roster Pool simulation** spanning `MarketSense` (read-only taxonomy/pricing/sampling intelligence) -> `psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`, with an O(1) event-ready foundation for future emergent world events.

## Explicit Non-Goals
- Do **not** author the future Emergent Abstracted Event content pack/storyteller yet (only build the clean event-ready primitives: typed `ScopedWorldEvents` effects, revision-cached `AggregateEffects`, and hysteresis pressure transition signals).
- Do **not** apply abstract upkeep drain or auto-collapse to player-owned bases (`Ops.IsPlayerOwned(community) == true`).
- Do **not** revert or disturb unrelated dirty working-tree edits already present in `psychopatzCore`, `ProjectHoomans`, or `DynamicTrading`.
- Do **not** introduce v1/v2 save-migration shims or duplicate wrapper files; retire superseded code and update all callers in the same phase.

---

## Phase 0 — Full-Codebase Discovery, Split-System Audit & Plan Polish (MANDATORY FIRST)
**Goal:** Before editing any production Lua, scan all 4 repositories (`MarketSense`, `psychopatzCore`, `ProjectHoomans`, `DynamicTrading`) thoroughly so zero split systems, dead legacy remnants, MarketSense filter/taxonomy drifts, or missed callers survive.

### Discovery Checklist
1. **Repository & Dirty-Worktree Reconciliation:**
   - Inspect live `git status -sb` across all 4 repos (`MarketSense`, `psychopatzCore`, `ProjectHoomans`, `DynamicTrading`). Note the in-flight `DynamicTrading` consolidation (`DTAbstract`/`DTLive` folded inside `Contents/mods/DTCommon/42.23/media/lua/`), and ensure every file target in this plan uses the **actual live paths on disk**.
   - Check `codebase-memory-mcp` index freshness; re-index if stale or use direct targeted searches (`search_text` / `search_graph`) across all 4 repos.
2. **Audit MarketSense Integration & Filter/Taxonomy Parity (4-Repo Seam):**
   - Inspect `MarketSense`'s `MS_ItemsRegistry_Query.lua`, `MS_PublicAPI.lua`, `MS_PolicyEngine.lua`, and `signatures/TagFilters/MS_filter_*.lua` to verify exact supported `SampleItems` / `QueryItems` filter parameters (`craft`, `trade`, `tier`, `maxTier`, `rarity`, `role`, `theme`, `excludeTags`, `origin`), exact 13 root categories (confirming `Beverage` parity), and `GetCatalogRevision()` / `GetPricingRevision()`.
   - Inspect `DTCommon_MarketSenseGateway.lua`, `DTCommon_CommerceGrade.lua`, `DTCommon_StockCuration.lua`, `TraderArchetypeRegistry.lua`, and `PsychopatzLoadoutMarketSenseBridge.lua` to log every dropped filter, missing `Beverage` category, stale hardcoded `DEFAULT_ANCHORS`, or duplicated tier/rarity rule.
   - Confirm whether `MarketSense` needs **zero** edits or only a tiny read-only query-filter addition (e.g., `maxTier` / multi-value `craft` / `excludeTags` in `MS_ItemsRegistry_Query.lua`, keeping `MarketSense` strictly gameplay-agnostic).
2. **Audit Every Resource, Upkeep & Sustainability Touchpoint:**
   - Find every reader/writer of `.resources`, `.supplies`, `carriedSupplies`, `starvationHours`, `fortificationLevel`, `lastUpkeepAt`, `lastSustainabilityTickAt`, `ResolveTraderBarter`, `ResolveRaid`, and `ResourceUpkeep` across `psychopatzCore`, `ProjectHoomans`, and `DynamicTrading`.
   - Flag every duplicate tick loop, silent field drop in `Types*` / `Persistence_Compact`, or dead sustainability helper.
3. **Audit Every Archetype, Roster & Guard Generation Touchpoint:**
   - Inventory all archetypes in `psychopatzCore/.../Definitions/Archetypes/` and `DynamicTrading/.../Definitions/TraderArchetypes/` plus every `guard.shotgun` / `guard.sidearm` hardcode in `DTCommon_TraderPresets`, `DTCommon_TraderFactionProfile`, `DTLive_CaravanService*`, `PNC_GroupGenerator*`, `PNC_SettlementGenerator*`, and `FactionProfiles/*`.
   - Verify how Core `Actors.Archetypes:ResolvePlan` applies `factionRole` / `kitModifiers` so guard combat overlays work cleanly for any civilian archetype without breaking outfits or skills.
4. **Audit Every Progression, Budget, Capacity & Sandbox Touchpoint:**
   - Find every caller of `DTCommon_TraderProgression`, `GetMaxRoamingTraders`, `GetBudgetRange`, `GetStockItemsPerTrader`, `MAX_CREW`, `CREW_RECRUIT_RULES`, `prog.xp`, `prog.tier`, `prog.upgrades`, `CommerceGrade.MaxGradeForStanding`, and `TraderCapacity`.
   - Identify every dead/legacy trader progression, recruitment, or stock-generation remnant across tests, UI, dialogue, and Radio OS.
5. **Polish the Plan Docs:**
   - Write a concise **Discovery Findings & Retired-Code Manifest** section directly into `ARCHITECTURE.md` and `PROGRESS.md` (exact verified file paths, line ranges, and every split/dead block scheduled for deletion), and adjust Phase 1-4 tasks if discovery reveals any missing seam or dependency.

### Exit Gate (Phase 0) — COMPLETE (2026-12-30)
- `ARCHITECTURE.md`, `ROADMAP.md`, and `PROGRESS.md` updated with verified live paths (confirming 3 distinct mods `DTCommon`/`DTAbstract`/`DTLive` in `DynamicTrading` and clean `main` across all 4 repos), exact `MarketSense` read-only query filter parity scope (`minTier`/`maxTier` + table-or-string axis filters in `MS_ItemsRegistry_Query.lua`), and complete retired-code/split-system manifest.

---

## Phase 1 — `MarketSense` (Read-Only Query Filter Parity) & `psychopatzCore` Primitives
**Repos:** `MarketSense` *(read-only query filter parity in `MS_ItemsRegistry_Query.lua` only; zero gameplay policy)* -> `psychopatzCore`
0. **`MarketSense` Read-Only Query Seam (Verified Required in Phase 0):**
   - Extend `Contents/mods/MarketSense/42.23/media/lua/shared/MarketSense/ItemsRegistry/MS_ItemsRegistry_Query.lua` so `Query.sample` supports numeric `minTier` / `maxTier` (`1..5`) and table-or-string values for `craft`, `trade`, `tier`, `rarity`, `role`, `theme`, `origin` (preserving 100% backward compatibility with single strings, zero pricing/heuristic changes).
   - Verify with `MarketSense` `python3 tests/run_tests.py --suite all`, `pz_verify.py --kahlua --severity WARNING`, and `verify_golden_anchors.py` (if present).
1. **Standardize 6-Resource Persistence & Lifecycle Scalars:**
   - Ensure `TypesCore.NormalizeResources` owns `{ food, water, medical, ammo, materials, weapons }`, and persist non-zero `lastUpkeepAt`, `starvationHours`, `fortificationLevel`, `wealthPoints`, `shortageCycles`, `lastRaidedAt`, `lastAITradeAt` in `NormalizeCommunity`, `NormalizeGroup`, and `Persistence_Compact`.
2. **Promote Shared Archetypes & Rarity Weights:**
   - Move shared archetypes (`farmer`, `butcher`, `outdoorsman`, `blacksmith`, `bartender`, `archivist`, `pawnbroker`, `homegoods`) into Core `common/.../Definitions/Archetypes/`, add `police`, add `spawnWeight` + `resourceWeights` across all Core archetypes, and support Core `roleKitModifiers` for `guard` combat readiness.
3. **Build `PsychopatzRosterPool.lua` (`<= 350 LOC`):**
   - Cached by `rosterSignature`, Rank I/II/III stacking (`1.0 / 1.85 / 2.5`), global rarity-weighted `RollArchetype`, category-to-resource fallback for `dt.trade` modder archetypes, and `ComputeRunYield`.
4. **Build `PsychopatzEntityWealth.lua` (`<= 350 LOC`):**
   - RimWorld-style `WP` calculation (`ResourceWP + AssetWP + ExternalWP`), hysteresis prosperity bands, progressive recruitment (`550 * crew^1.55`) & contraction thresholds, and dirty-only `OnEntityPressureChanged` transitions.
5. **Upgrade `ResourceUpkeep`, `SettlementOps`, `ScopedWorldEvents` & `LoadoutMarketSenseBridge`:**
   - Upgrade `ResourceUpkeep` to all 6 resources + fortification decay + `ScopedWorldEvents` effect reads + bounded round-robin ticking + soft storage caps (exempting player bases).
   - Upgrade `SettlementOps.ResolveRaid` (ammo/weapons combat scaling, medical casualty stabilization, 6-bucket plunder) & `ResolveTraderBarter` (6-bucket shortage exchange).
   - Add `ScopedWorldEvents` monotonic `revision` + O(1) cached `AggregateEffects` + 6 new resource/lifecycle `EFFECT_SPECS` keys + Core save-unmount cache reset.
   - Align `PsychopatzLoadoutMarketSenseBridge.lua` with `EntityWealth` prosperity bands (`destitute` -> `Tier.1-2` / `Craft.Improvised`; `prosperous`/`opulent` -> `Tier.3-5` / `Craft.Manufactured`/`Craft.Military`, keeping existing 6 safety gates & ammo/mag verification intact).
6. **Tests & Gate:**
   - Add domain tests in `psychopatzCore/tests/domains/` covering persistence round-trip, `RosterPool` stacking & category derivation, `EntityWealth` hysteresis & recruitment curves, 6-resource upkeep/raid stabilization, and O(1) `ScopedWorldEvents` revision caching.
   - Run `python3 tests/run_tests.py --rebuild-manifest && python3 tests/run_tests.py --suite all`, `pz_verify.py --kahlua --severity WARNING` (`0` errors/warnings), `git diff --check`.

---

## Phase 2 — `ProjectHoomans`: Balanced Settlements & Mobile Group Ecosystem
**Repo:** `ProjectHoomans`
1. **Retire Duplicate Drain Loop:**
   - Delegate `PNC_CommunitySustainabilityService.lua` upkeep math directly to `PsychopatzCore.SurvivorWorld.ResourceUpkeep` (single writer); keep PH strictly on PH-owned reactions (collapse -> displaced Refugee group, `CorridorGraph` hub sync, radio aftermath broadcast, player-base hub registration).
2. **Archetype-Weighted Scavenge & Settlement Runs:**
   - Update `PNC_AbstractTraversal_{Travel,Arrival}.lua` and `DepositScavengerSupplies` to route run yields through `Core.RosterPool.ComputeRunYield` into the canonical 6 resources (retiring hardcoded `60/25/15` scalar split and dangling `supplies` writes).
3. **Balanced Roster Generation, Growth, Departure & Loadout Prosperity:**
   - Update settlement/group generation (`FactionProfiles`, `GroupGenerator`, `SettlementGenerator`) to use Core rarity-weighted archetypes cleanly (separating `guard` role combat overlay from archetype identity).
   - Wire AI settlement/group organic recruitment & distress contraction via `Core.EntityWealth` (respecting PH population budgets), and feed live `EntityWealth` prosperity into `LoadoutResolver`'s `worldContext.prosperity`.
4. **Tests & Gate:**
   - Add/update PH domain tests proving zero double-drain between Core and PH, archetype-weighted 6-resource scavenge deposits, balanced vs. unbalanced settlement outcomes, and player-base immunity.
   - Run `python3 tests/run_tests.py --rebuild-manifest && python3 tests/run_tests.py --tier 0` plus affected sustainability/population/traversal/combat domains, `pz_verify.py --kahlua --severity WARNING`, `git diff --check`.

---

## Phase 3 — `DynamicTrading`: `TraderWealth` Combobox, Composite Caravan Pools & RimWorld `WP`
**Repo:** `DynamicTrading`
1. **Sandbox `TraderWealth` Combobox & Config Simplification:**
   - Replace `MaxRoamingTraders`, `BaseBudgetMin`, `BaseBudgetMax`, `StockItemsPerTrader` in `DTCommon/42.23/media/sandbox-options.txt` and `Translate/{EN,TL}/Sandbox.json` with `DTCommon.TraderWealth` (`1..5`).
   - Update `DTCommon_Config.lua`, `CaravanEntry.lua` (dynamic runtime sizing & abstract-first sector spread), `DTCommon_TraderWorld*` (hourly economy slicing `<= 3` caravans/tick), `DTLive` trickle convoy materialization, and `DTCommon_SettlementMarket.lua` (gentle settlement starting wealth/treasury scaling).
2. **Archetype Extensions Cleanup:**
   - Convert promoted trader archetypes under `DTCommon/common/.../Definitions/TraderArchetypes/` into pure `Actors.Archetypes:Extend(id, { extensions = { ["dt.trade"] = ... } })` extensions (including new `Police.lua`), eliminating duplicated actor shells.
   - Update `DTCommon_TraderFactionProfile.lua` and `DTCommon_TraderPresets.lua` so all caravan members roll rarity-weighted `dt.trade` archetypes while guards get the Core combat overlay.
3. **Build `DTCommon_CaravanPool.lua` & `DTCommon_CaravanWealth.lua` (`<= 350 LOC` each) & Full MarketSense 7-Axis Wiring:**
   - Upgrade `DTCommon_MarketSenseGateway.lua` (`Sample` forwards `craft`, `trade`, `tier`/`maxTier`, `rarity`, `role`, `theme`, `excludeTags`, `origin`), restore all 13 MarketSense root categories (including `Beverage`) across `TraderArchetypeRegistry.ALL_CATEGORIES` and `DTCommon_CommerceGrade.lua`, and calibrate `CommerceGrade` directly off MarketSense's live `Tier.1..5`, `Craft.*`, `Rarity.*`, `Trade.*` + revision-keyed catalog quantiles.
   - Replace `DTCommon_TraderProgression.lua` cleanly (delete artificial XP/tier/hard `MAX_CREW = 5` rules; keep `wornBags`, `coldStorage`, `playerSold`, `turnover`, `routesDone`).
   - Wire `DTCommon_CaravanPool` into `DTCommon_StockGenerator.lua` (passing Rank-derived MarketSense axis filters directly into `Gateway.Sample`), `DTCommon_CommerceGrade.lua`, `DTCommon_TraderAppetite.lua`, `DTCommon_TraderCapacity.lua`, and `DTCommon_TraderRestock.lua`.
   - Wire `DTCommon_CaravanWealth` into `DTCommon_TraderService*` (replenishing Core 6 resources via MarketSense taxonomy mapping on trade), `DTCommon_SettlementExchange.lua` (auto-liquidation when cargo-rich / cash-low), `DTCommon_TraderCodec.lua` (`stockWP`, `wealthPoints`, `shortageCycles`), and unified canonical recruitment / departure / leader succession across `DTAbstract` & `DTLive` — all normalized against `MarketSenseGateway.GetPriceScaleFactor()` and `MarketSense.GetPricingRevision()` so Economy Studio presets (`Abundant`/`Harsh`/custom overrides) never break caravan `WP`.
4. **Trade UI & Radio OS Transparency:**
   - Surface live Crew Expertise (`Medic I · Farmer II · Police I`) and Wealth band in `DTCommon_TradePresentation.lua` / Trade Window / Radio OS without leaking Core policy.
   - Verify any trader dialogue tokens/pools touched remain pure ASCII, 1993 Knox Country voice, and zero `"Tier"`/`"XP"` leaks.
5. **Tests & Gate:**
   - Update/add DT domain tests proving `TraderWealth` `1..5` scaling, multi-archetype pooling, `2x`/`3x` same-archetype grade & shelf scaling, cash-paradox immunity (buying player loot raises `WP`), cargo liquidation, unified `DTAbstract`/`DTLive` recruitment, member-death rank downgrade, distress departure, and leader succession.
   - Run `python3 tests/run_tests.py --rebuild-manifest && python3 tests/run_tests.py --suite all --profile dt_standalone && python3 tests/run_tests.py --suite all --profile dt_expanded`, `pz_verify.py --kahlua --severity WARNING`, `git diff --check`.

---

## Phase 4 — 90-Day Headless Ecosystem Balance Simulation & Full 3-Repo Verification Gate
1. **Headless 90-Day Ecosystem Simulator Test (`< 1s` runtime):**
   - Prove over 90 simulated days (`2,160` world-age hours):
     - Balanced settlement (`Farmer + Medic + Police + Builder`) survives cleanly, repels raids with ammo/medical stabilization, and reaches stable equilibrium without infinite hoarding.
     - Unbalanced settlement (`4x Scavenger` or `4x Police`, no trade) bleeds specific deficits and either stabilizes via passing Caravan trade or collapses cleanly into Refugees.
     - Caravans across `Destitute`, `Standard`, and `Opulent` presets grow/contract smoothly via RimWorld `WP` with zero runaway inflation, zero cash-paradox layoffs, and bounded per-tick work.
2. **Final Cross-Repo Gate (All 4 Repos):**
   - Full `tests/run_tests.py --suite all` in `MarketSense` (plus `verify_golden_anchors.py` if touched), `psychopatzCore`, `DynamicTrading` (`dt_standalone` + `dt_expanded`), and `ProjectHoomans`.
   - Include a MarketSense Economy Studio invariance test (`50% Abundant` / `100% Standard` / `200% Harsh` + modded item blacklist) proving Caravan `WP`, recruitment thresholds, and Rank I/II/III item shelves stay calibrated and honor blacklists mid-game.
   - `pz_verify.py --kahlua --severity WARNING` (`0` errors/warnings across all touched Lua files) + `b42_signature_guard.py` + `git diff --check` across all 4 repos.
   - Update `PROGRESS.md` to `READY FOR USER LIVE TEST`, commit ONLY wave-owned paths locally on `main` in strict dependency order (`MarketSense` [if touched] -> `psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`), preserving any unrelated dirty files untouched.
