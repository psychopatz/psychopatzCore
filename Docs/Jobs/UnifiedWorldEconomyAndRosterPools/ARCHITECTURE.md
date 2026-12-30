# Unified World Economy, Archetype Roster Pools & Event-Ready Simulation Primitives — Architecture

> **Status:** `PHASE 0 VERIFIED — READY FOR PHASE 1 IMPLEMENTATION`
> **Participating Repos (Strict Dependency Order):** `MarketSense` (read-only item taxonomy, 7-axis tags, pricing & policy intelligence — read-only query filter parity only, zero gameplay policy) -> `psychopatzCore` (shared simulation primitives, 6-resource upkeep, RosterPool, EntityWealth, Loadout/MarketSense bridge) -> `ProjectHoomans` (settlements & mobile groups) -> `DynamicTrading` (`DTCommon`, `DTAbstract`, `DTLive` as three distinct mods under `Contents/mods/`).
> **Phase 0 Verified:** Full 4-repo discovery completed against live `main` HEADs (`MarketSense@ecd6e8b4`, `psychopatzCore@dcabdc27`, `ProjectHoomans@a02e55ab9`, `DynamicTrading@55b2885d`). All 4 repos are clean (except untracked `psychopatzCore/Docs/Jobs/`). See Section 6 for the verified Discovery Findings & Retired-Code Manifest.

---

## 1. Core Architectural Principles
1. **Role vs. Archetype Separation:**
   - **`factionRole`** (`leader`, `trader`, `guard`, `scout`, `laborer`, `civilian`) defines *what job* an actor performs in a group/settlement (negotiating commerce, perimeter security, haul/labor).
   - **`archetypeID`** (`farmer`, `medic`, `police`, `arms`, `mechanic`, `builder`, `butcher`, `outdoorsman`, `blacksmith`, `tech`, `provisioner`, `outfitter`, `quartermaster`, `archivist`, `pawnbroker`, `bartender`, `homegoods`, `scavenger`, `general`) defines *who the actor is* — their skills, appearance, resource yield specialization, and `dt.trade` stock/buy expertise.
   - Guards are **never** trade-blind clones: every caravan/group/settlement member rolls a rarity-weighted `archetypeID`, while `factionRole == "guard"` applies a Core combat kit overlay (`roleKitModifiers`) guaranteeing combat-viable armament and protective gear.
2. **Global Rarity-Weighted Randomization (No Regional Monocultures):**
   - Archetype rolls for spawning and recruitment use global `spawnWeight` rarity tiers declared once on the canonical Core archetype definition — **not** settlement-type lock-in that turns nearby areas into monocultures.
   - Tier targets: **Common (`10-12`)**, **Uncommon (`5-6`)**, **Rare (`2-3`: `arms`, `police`, `tech`)**.
   - Deterministic hashing (`Util.hash` — zero `math.random`). Modders adding a single self-registering archetype file with `spawnWeight` automatically join all settlement, mobile-group, and caravan pools.
3. **Single Authority & Zero Split Systems:**
   - One canonical 6-resource schema across Core, PH, and DT.
   - One authoritative daily upkeep & starvation clock (`psychopatzCore` `ResourceUpkeep`) — zero duplicate food/water drain loops in `ProjectHoomans`.
   - One shared roster aggregator (`PsychopatzRosterPool`) and one shared RimWorld-style Wealth Points engine (`PsychopatzEntityWealth`).
   - One shared canonical recruitment/departure transaction across `DTAbstract`, `DTLive`, and `ProjectHoomans` (always backed by real actors in `PsychopatzCore.Actors.DefaultRegistry`).
4. **Event-Ready Without Premature Coupling:**
   - Future emergent abstracted events are **out of scope** for this job, but every simulation mechanic reads O(1) revision-cached typed effects from `PsychopatzCore.ScopedWorldEvents.AggregateEffects(...)` and emits dirty-only hysteresis pressure transitions. Future event packs plug in with zero edits to upkeep, raids, rosters, or markets.
5. **MarketSense as Single Item-Intelligence Authority (Zero Duplicate Taxonomy or Price Tables):**
   - `MarketSense` owns the 13 root categories (`Food`, `Beverage`, `Liquid`, `Medical`, `Weapon`, `Tool`, `Clothing`, `Container`, `Electronics`, `Literature`, `Resource`, `Building`, `Misc`), expanded subcategories/leaves, the 7 orthogonal tag axes (`Craft.*`, `Rarity.*`, `Trade.*`, `Tier.1..5`, `Role.*`, `Theme.*`, mechanical/safety facets), immutable intrinsic prices, Economy Studio policy overrides, and deterministic `SampleItems` / `QueryItems`.
   - Neither `psychopatzCore`, `ProjectHoomans`, nor `DynamicTrading` may duplicate item-tier heuristics, drop `Beverage` from the 13-category list, or drift from `MarketSense.GetCatalogRevision()` / `MarketSense.GetPricingRevision()`.
   - `MarketSense` itself stays **100% gameplay-agnostic** — only minimal read-only query/filter additions in `MS_ItemsRegistry_Query.lua` / `MS_PublicAPI.lua` are permitted if Phase 0 discovery confirms a needed filter (e.g., `maxTier` / multi-tag `craft` / `trade` / `excludeTags`) is missing or unforwarded.

---

## 1.5 Layer 0 — `MarketSense` Integration Contract (4-Repo Seam)
1. **Full 13-Category & 7-Axis Parity Across All Consumers:**
   - Fix `TraderArchetypeRegistry.ALL_CATEGORIES` and `DTCommon_CommerceGrade.lua` to include all **13** MarketSense root categories (restoring missing `Beverage`) and eliminate stale hardcoded pre-overhaul price anchors by calibrating dynamically on `(GetCatalogRevision(), GetPricingRevision())`.
   - Upgrade `DTCommon_MarketSenseGateway.Sample()` (and `MS_ItemsRegistry_Query.lua` if any filter is absent) to forward MarketSense's native orthogonal filters (`craft`, `trade`, `tier` / `maxTier`, `rarity`, `role`, `theme`, `excludeTags`, `origin`) directly into `MarketSense.SampleItems` so `StockGenerator` pulls clean, rank-appropriate items on the first pass instead of over-sampling and discarding in Lua.
2. **Drive Archetype Rank & Wealth Scaling Directly Off MarketSense Axes:**
   - Replace arbitrary grade guesswork in `DTCommon_CommerceGrade.lua` with direct MarketSense axis alignment (`Tier.1..5`, `Craft.*`, `Rarity.*`, `Trade.*`):
     - **Rank I (1 member):** `Tier.1-2` (`Tier.3` if caravan wealthy), `Craft.Improvised / Handcrafted / Manufactured`, `Rarity.Common / Uncommon`, `Trade.Staple` + basic `Trade.Specialty`.
     - **Rank II (2 same archetype):** Unlocks `Tier.3-4`, `Craft.Forged`, `Rarity.Rare`, broader `Trade.Specialty` & `Trade.Luxury`.
     - **Rank III (3+ same archetype):** Unlocks `Tier.4-5`, `Craft.Military`, `Rarity.UltraRare`, top-shelf `Trade.Specialty` & `Trade.Luxury`.
   - Automatically pass `excludeTags = { "Trade.Unsellable", "Hazard.Broken" }` (plus `Trade.Novelty` on specialist shelves, `Trade.Perishable` unless coldStorage or perishable-enabled archetype) so **every Workshop mod** automatically respects MarketSense Economy Studio blacklists, per-mod disables, and tradability quarantine.
3. **MarketSense Economy Studio & Price-Scale Immunity:**
   - All RimWorld `WP` calculations in `DTCommon_CaravanWealth.lua` (`cashWP`, `cargoStockWP`) divide by `MarketSenseGateway.GetPriceScaleFactor()` and cache against `MarketSense.GetPricingRevision()`. If an admin edits prices mid-game in MarketSense Economy Studio (`Abundant` 50%, `Harsh` 200%, or custom category/item overrides), caravan `WP`, target cash, and recruitment thresholds stay stable without false layoffs or runaway hiring.
4. **Canonical 6-Resource Classification via MarketSense Taxonomy:**
   - Provide one clean category/subcategory/tag -> 6-resource mapper (`Food` -> `food`; `Beverage` / `Liquid.Water` -> `water`; `Medical` / `Theme.Medical` -> `medical`; `Weapon.Ammo` / `Container.Ammo` -> `ammo`; `Weapon` / `Clothing.ProtectiveGear` / `Theme.Combat` -> `weapons`; `Building` / `Tool` / `Resource` / `Electronics` / `Container` / `Liquid.Fuel` -> `materials`) so real player trades and caravan barters replenish Core's exact 6 resources for vanilla AND modded items alike (with a clean fallback when MarketSense is absent in standalone Core/PH).
5. **Loadout Prosperity Alignment (`PsychopatzLoadoutMarketSenseBridge.lua`):**
   - Map `PsychopatzEntityWealth` prosperity bands (`destitute` -> `opulent`) directly onto MarketSense `Tier.1..5` and `Craft.*` (`destitute`: `Tier.1-2` + `Craft.Improvised`; `established`: `Tier.2-3` + `Craft.Manufactured`; `prosperous`/`opulent`: `Tier.3-5` + `Craft.Manufactured`/`Craft.Military`), so wealthy surviving settlements and caravans visually field higher-tier vanilla & modded gear automatically.

---

## 2. Layer 1 — `psychopatzCore` Canonical Primitives

### 2.1 Canonical 6-Resource Schema & Lifecycle Persistence
- **Single Canonical Buckets (`TypesCore.NormalizeResources`):**
  - `food`, `water`, `medical`, `ammo`, `materials`, `weapons`.
  - **Retire dangling `supplies` key:** Migrate all Core (`ResourceUpkeep`, `SettlementOps`), PH (`CommunitySustainabilityService`, `AbstractTraversal_*`, `CommunityGroupFormation`), and DT references off ad-hoc `supplies` onto the canonical 6 buckets (splitting legacy/generic replenishment proportionally into `materials` + `medical` + `ammo` only where needed at boundaries; zero v1 save-migration shims).
- **Compact Persisted Lifecycle Scalars (`NormalizeCommunity`, `NormalizeGroup`, `Persistence_Compact`):**
  - Persist non-zero scalars cleanly (omitted when `0`/default):
    `lastUpkeepAt`, `starvationHours`, `fortificationLevel`, `wealthPoints`, `shortageCycles`, `lastRaidedAt`, `lastAITradeAt`.
  - Keep all derived views (`RosterPool`, `PressureTags`, `ProsperityBand`, `AggregateEffects`) **100% RAM-derived** (0 bytes in ModData).
- **Soft Storage Caps:**
  - `cap(bucket, members)`:
    - `food`, `water`: `25 + members * 15`
    - `medical`, `ammo`, `materials`, `weapons`: `20 + members * 10`
  - Surplus above 80% cap on AI settlements lightly converts into settlement `wealthPoints` / treasury credit (preventing unbounded resource hoarding).

### 2.2 Unified Archetypes (`common/.../Definitions/Archetypes/*.lua`)
- Promote shared civilian/specialist archetypes currently defined only inside `DynamicTrading` (`farmer`, `butcher`, `outdoorsman`, `blacksmith`, `bartender`, `archivist`, `pawnbroker`, `homegoods`, plus new `police`) into `psychopatzCore` so PH settlements, PH mobile groups, and DT caravans share one single canonical definition per archetype.
- `DynamicTrading` calls `Actors.Archetypes:Extend(id, { extensions = { ["dt.trade"] = ... } })` exclusively (zero duplicate actor definitions).
- Every archetype carries:
  - `spawnWeight` (positive number; default `6`).
  - `resourceWeights` (optional normalized map across the 6 buckets, e.g. `farmer = { food = 0.65, water = 0.25, materials = 0.10 }`, `police = { ammo = 0.45, weapons = 0.35, medical = 0.20 }`).
  - **Automatic Category-to-Resource Fallback:** If a third-party archetype omits `resourceWeights` but defines `extensions["dt.trade"].stockPolicy`, `PsychopatzRosterPool` automatically derives its 6-bucket weights:
    - `Food` -> `food`
    - `Liquid` / `Beverage` -> `water`
    - `Medical` -> `medical`
    - `Weapon.Ammo` / `Container.Ammo` -> `ammo`
    - `Weapon` / `Clothing.ProtectiveGear` -> `weapons`
    - `Building` / `Tool` / `Resource` / `Electronics` / `Container` / `Misc` -> `materials`

### 2.3 `PsychopatzRosterPool.lua` (Shared Multi-Member Aggregator & Stacking)
- Evaluates a list of living `memberActorIDs` (resolved from `Actors.DefaultRegistry`) and caches the result in RAM keyed by a compact `rosterSignature` (e.g., `"arms:1|farmer:2|medic:1"`), invalidating only on member join/leave/death or unmount.
- **Organic Archetype Stacking (Diminishing Power Curve):**

| Same-Archetype Count | Rank | Effective Power Weight | Stock / Yield Multiplier | Commerce Grade Ceiling (for that archetype) |
| :---: | :---: | :---: | :---: | :---: |
| `1` | **Rank I** | `1.00` | `1.00x` | Grade 1-2 *(Grade 3 if entity wealthy)* |
| `2` | **Rank II** | `1.85` | `1.25x` | Grade 1-3 *(Grade 4 rare slot if wealthy)* |
| `3+` | **Rank III** | `2.50` *(+0.35/extra, soft-capped)* | `1.50x` | Grade 1-4 (UltraRare unlocked) |

- **Public API:**
  - `RosterPool.Resolve(memberActorIDs, options)` -> `{ signature, livingCount, leaderArchetypeID, byArchetype = { [id] = { count, rank, powerWeight, share } }, orderedArchetypes, yieldWeights }`.
  - `RosterPool.ComputeRunYield(memberActorIDs, baseUnits, effectModifiers)` -> exact 6-bucket yield `{ food, water, medical, ammo, materials, weapons }` combining every living member's archetype weights, stack rank bonus, and `ScopedWorldEvents` modifiers (`scavengingYieldMultiplier`, `foodAvailabilityPressure`, `waterAvailabilityPressure`).
  - `RosterPool.RollArchetype(seed, options)` -> deterministic global rarity-weighted roll over active Core archetypes using `spawnWeight`.

### 2.4 `PsychopatzEntityWealth.lua` (RimWorld-Style Wealth Points & Hysteresis Signals)
- **Single Abstract Wealth Formula (MarketSense-Scale-Independent):**
  - `ResourceWP = food*4 + water*3 + medical*6 + ammo*5 + materials*4 + weapons*7`
  - `AssetWP = wornBagCapacitySum*2 + (coldStorage and 80 or 0) + fortificationLevel*300`
  - `ExternalWP` *(optional domain hook, e.g. DT adds `cashWP + cargoStockWP` normalized by `MarketSenseGateway.GetPriceScaleFactor()`)*
  - `TotalWP = ResourceWP + AssetWP + ExternalWP`
- **Prosperity Bands (With Hysteresis — No Flapping):**
  - `destitute` (`< 600`), `modest` (`600-1499`), `established` (`1500-3199`), `prosperous` (`3200-5999`), `opulent` (`>= 6000`).
  - Band changes require crossing a `+/- 12%` hysteresis margin before firing `OnEntityPressureChanged`.
- **Progressive Organic Scaling (Zero Hard Cap Walls):**
  - Sustainable member floor & recruitment threshold scale progressively: `recruitWP(nextCrew) = math.floor(550 * (nextCrew ^ 1.55))`.
  - **Growth:** When `TotalWP >= recruitWP(livingCount + 1)` AND `starvationHours == 0` AND no critical deficit, entity is eligible to recruit a new rarity-weighted member (scaled by `ScopedWorldEvents` `recruitmentMultiplier`).
  - **Contraction:** When `TotalWP < floorWP(livingCount)` OR `starvationHours >= 24` for `2` consecutive cycles (and `livingCount > 1`), the lowest-seniority non-leader member departs cleanly (shrinking daily upkeep) — distinct from combat death, which removes the slain member immediately.
- **Event-Ready Pressure Snapshot (`EntityWealth.EvaluateSnapshot`):**
  - Emits compact pressure tags (`starving`, `dehydrated`, `dry_ammo`, `low_medical`, `unfortified`, `rich_target`, `booming`, `overextended`) strictly on hysteresis band transitions (`OnEntityPressureChanged(kind, id, prevTags, nextTags)`).

### 2.5 Unified `ResourceUpkeep`, `SettlementOps` & `ScopedWorldEvents`
- **`PsychopatzSurvivorWorldResourceUpkeep.lua` (Single Upkeep Authority):**
  - Drains all 6 resources per `deltaHours = nowHours - entity.lastUpkeepAt` (scaled by `ScopedWorldEvents` `upkeepDrainMultiplier`, `foodAvailabilityPressure`, `waterAvailabilityPressure`, `materialsDecayPressure`):
    - `food`: `0.80 / member / day`
    - `water`: `0.60 / member / day`
    - `medical`: `0.10 / member / day`
    - `ammo`: `0.15 / armedMember / day`
    - `weapons`: `0.05 / armedMember / day`
    - `materials`: `0.25 / member / day` (when `0`, `fortificationLevel` decays gradually toward `0`)
  - `Ops.IsPlayerOwned(community)` is **strictly exempt** from abstract upkeep drain and auto-collapse.
  - Round-robin bounded tick (`<= 2` communities + `<= 3` mobile groups per hourly tick slice).
- **`PsychopatzSurvivorWorldSettlementOps.lua` (6-Resource Raid & Barter):**
  - `ResolveRaid`: Scales firearm power by `ammoRatio` (`0.60 + 0.40 * ammoRatio`) and `weaponsRatio` (`0.75 + 0.25 * weaponsRatio`), spends combat `ammo`, spends `medical` (`4` units per casualty) to stabilize/prevent permanent member deaths, and plunders proportionally across all 6 buckets.
  - `ResolveTraderBarter`: Trades across real shortages (`food`, `water`, `medical`, `ammo`, `materials`, `weapons`) rather than only `food`/`water`/`supplies`.
- **`PsychopatzScopedWorldEvents.lua` (O(1) Revision Cache + Event-Ready Effect Specs):**
  - Add monotonic `self._revision` (bumped on `Register`, `Remove`, `PruneExpired`) and cache `AggregateEffects` per `(scopeKey, revision)`.
  - Expand `EFFECT_SPECS` (within `MAX_EFFECT_KEYS = 24`) with:
    `waterAvailabilityPressure`, `upkeepDrainMultiplier`, `ammoDemand`, `materialsDecayPressure`, `recruitmentMultiplier`, `raidFrequencyMultiplier`.
  - Keep strict boundary: `ScopedWorldEvents` = ongoing conditions/modifiers; `SurvivorWorld.Events` = spatial `(x, y, radius)` physical incident markers.
  - Register a single Core unmount callback (`StoreManager.registerUnmountCallback`) clearing `RosterPool` cache, `EntityWealth` hysteresis cache, and `ScopedWorldEvents` effect cache on save switch.

---

## 3. Layer 2 — `ProjectHoomans` Integration
1. **Eliminate Duplicate Drain:** Refactor `PNC_CommunitySustainabilityService.lua` so Core `ResourceUpkeep` is the sole resource drain/clock writer. PH consumes Core upkeep results to run PH-only reactions: collapse-to-Refugee group creation, `CorridorGraph` demand hub updates, radio aftermath broadcasts, and player-base hub registration.
2. **Archetype-Weighted Scavenge & Settlement Runs:** Replace flat `carriedSupplies` (`60/25/15`) in `PNC_AbstractTraversal_{Travel,Arrival}.lua` and `DepositScavengerSupplies` with `Core.RosterPool.ComputeRunYield(...)` depositing exact 6-bucket yields into the home settlement or group.
3. **Balanced Settlement & Group Lifecycle:** Wire AI settlement & mobile group growth/contraction through `Core.EntityWealth` (respecting `PNC` population safety budgets) and feed live `EntityWealth` prosperity into `LoadoutResolver`'s `worldContext.prosperity` so rich surviving factions look well-equipped and starving camps look ragged.

---

## 4. Layer 3 — `DynamicTrading` Overhaul

### 4.1 Single `DTCommon.TraderWealth` Sandbox Combobox
Retire the 4 fragmented raw knobs (`MaxRoamingTraders`, `BaseBudgetMin`, `BaseBudgetMax`, `StockItemsPerTrader`) and replace them with **one `DTCommon.TraderWealth` enum (`1..5`)** (preserving `InitialSettlementCount`, `SeparateTraderPool`, `ModdedItemMixPercent`, `TraderBuyStrictness`, `EnforceRendezvousWillingness`, plus any user-added sandbox options found in Phase 0):

| Level | Label | Starting Caravan WP | Starting Crew | World Caravans (Auto) | Settlement Wealth Shift / Treasury Mult |
| :---: | :--- | :---: | :---: | :---: | :---: |
| `1` | Destitute | `350 - 650` | `1 - 2` | `4` | `-0.15` / `0.50x` |
| `2` | Modest | `700 - 1200` | `1 - 3` | `6` | `-0.08` / `0.75x` |
| `3` | Standard *(Default)* | `1200 - 2200` | `2 - 4` | `9` | `+0.00` / `1.00x` |
| `4` | Prosperous | `2400 - 4200` | `3 - 5` | `13` | `+0.08` / `1.50x` |
| `5` | Opulent | `4500 - 7500` | `4 - 7` | `18` | `+0.15` / `2.25x` |

- **Performance Safety for Full-Scale Spawning (Zero `MaxRoamingTraders` Needed):**
  - 100% `startPresence = "abstract"`, `minPlayerDistance = 250`, sector spreading (`maxPerSector = 1` for levels 1-4, `2` for level 5).
  - Live convoy materialization in `DTLive` trickles `1-2` bodies per server tick when entering loaded chunks (plus safe physical convoy ceiling so 18 world caravans never saturate loaded-chunk CPU).
  - Hourly economy slicing caps heavy restock/exchange/recruitment processing to `<= 3` caravans per tick round-robin.
  - `CaravanEntry.lua` reads dynamic runtime functions (never frozen module-load constants).

### 4.2 `DTCommon_CaravanPool.lua` (<= 350 LOC)
- Wraps `Core.RosterPool.Resolve(livingMemberIDs)` for roaming caravans (and community members for `resident` trading posts).
- **Composite Stock Generation (`DTCommon_StockGenerator.lua`):**
  - Allocates specialty shelf quotas across all active member archetypes proportional to their `powerWeight` (leader gets `+0.5` presence bias so their personal role remains prominent).
  - Applies **per-archetype Commerce Grade ceiling** (`DTCommon_CommerceGrade.lua`) from each archetype's organic Rank (`I` / `II` / `III`) + caravan `WP` prosperity bonus — so `2x Farmer` unlocks Grade 3 farming gear while `1x Medic` in the same caravan stays Grade 1-2 medical!
  - Merges `guaranteedStock`, `fluidReserves`, and `stockPolicy` (`allowFreshPerishables` unlocked if any member has it; `salvageBroken` unlocked if a `mechanic` or `scavenger` is in the crew).
- **Composite Buy Appetite (`DTCommon_TraderAppetite.lua`):**
  - Positive interest beats indifference: if *any* living member `prefers` an item, the caravan prefers it (with `+5%` affinity buyback & `1.35x` hold cap at Rank II, `+10%` & `1.75x` at Rank III). Only universal hygiene/unsellable gates block across the whole caravan.

### 4.3 `DTCommon_CaravanWealth.lua` (<= 350 LOC — Replaces `DTCommon_TraderProgression.lua`)
- **Delete artificial XP progression (`xp`, `cycleXP`, `tier`, `ordersFilled`, `supplyLine`, hardcoded `MAX_CREW = 5`, `CREW_RECRUIT_RULES`).**
- **Keep grounded physical logistics:** `wornBags`, `coldStorage`, `playerSold` protection TTL, `turnover`, `routesDone`.
- **Caravan RimWorld `WP`:** Combines `Core.EntityWealth` (Core 6 resources + physical bags/cooler) + `record.b / priceScale` (liquid cash) + `record.ca.stockWP` (cached unsold cargo value, updated only on trade/restock/exchange).
- **Cash Liquidity Self-Healing:** Buying player loot drops cash but increases `stockWP` (net `WP` rises!). When a cargo-rich, cash-low caravan (`record.b < 0.35 * targetCash`) visits a settlement, `SettlementExchange` + `TraderRestock.ReconcileCash` prioritize liquidating surplus cargo back into cash.
- **Unified Recruitment, Departure & Leader Succession:**
  - Single transaction creates a real canonical Core actor (rarity-weighted random `archetypeID`, `factionRole = "guard"`) in `Core.Actors.DefaultRegistry` and appends to `record.m` (both `DTAbstract` and `DTLive`; `DTLive` materializes that exact actor when live).
  - Real combat death removes the actor immediately (recomputing pool & dropping any lost archetype rank on next refresh); sustained low-`WP`/starvation (`2` cycles) departs the lowest-seniority non-leader guard.
  - If the `trader` leader dies with surviving crew, promote the highest-seniority surviving member to `role = "trader"` and rebind `record.l`/`record.p`/`record.n` instead of retiring the caravan.
- **UI & Radio Transparency (`DTCommon_TradePresentation.lua`):**
  - Surface live crew expertise summary and wealth band (e.g., `Wealth: Prosperous · Crew (4): Medic I · Farmer II · Police I`) cleanly in Trade Window header and Radio OS details.

---

## 5. Strict Kahlua2, Mod-Boundary & Verification Invariants
- Zero bare `table.sort` (`PC_Util.sort` / `PNC.Core.Sort` with static comparators); zero `OnTick` polling; zero hot-path allocations/closures; `WorldAgeHours` clocks; flat ModData payloads.
- All new/modified modules target `<= 350 LOC`.
- `DynamicTrading` must pass both `DT_STANDALONE` (`PNC == nil`) and `DT_EXPANDED`.
- Preserve all unrelated dirty working-tree changes across all 4 repos; never push, create branches, or launch native Project Zomboid.

---

## 6. Phase 0 Verified Discovery Findings & Retired-Code Manifest

### 6.1 Live Path & Baseline Corrections
- **Distinct 3-Mod `DynamicTrading` Layout:** Commit `9e5d0ae2` restored `DTAbstract` and `DTLive` as distinct mods on disk:
  - `DynamicTrading/Contents/mods/DTCommon/{42.23,common}/media/`
  - `DynamicTrading/Contents/mods/DTAbstract/42.23/media/`
  - `DynamicTrading/Contents/mods/DTLive/42.23/media/`
- **Clean Multi-Repo Baseline:** All 4 repos are clean on `main` (`MarketSense@ecd6e8b4`, `psychopatzCore@dcabdc27`, `ProjectHoomans@a02e55ab9`, `DynamicTrading@55b2885d`), with only untracked `psychopatzCore/Docs/Jobs/`.

### 6.2 Verified `MarketSense` Read-Only Query Seam Gap
- **Confirmed:** `MS_PolicySchema.ROOT_CATEGORIES` & `MS_Config.lua` define all **13** root categories (`Food`, `Beverage`, `Liquid`, `Medical`, `Weapon`, `Tool`, `Clothing`, `Container`, `Electronics`, `Literature`, `Resource`, `Building`, `Misc`). `MS_ItemsRegistry_RuntimeCatalog.refreshCatalogPrices()` already toggles `entry.policyBlocked`, bumps `ItemRegistryRevision`, and invalidates `Registry.state.queryIndex`.
- **Confirmed Gap (`MS_ItemsRegistry_Query.lua`, lines 441-452 & 573-594):** `Query.sample` accepts only single strings for `craft`, `trade`, `tier`, `rarity`, `role`, `theme`, `origin` and lacks `minTier`/`maxTier` numeric bounds.
- **Minimal Read-Only Fix (Phase 1.0):** Extend `MS_ItemsRegistry_Query.lua` cleanly to accept single string OR table (array/set) for orthogonal axis filters plus numeric `minTier`/`maxTier` (`1..5`), with zero pricing/heuristic/gameplay changes.

### 6.3 Split Systems & Retired-Code Manifest (Delete / Replace In-Place)
| Repo | Live Path | Retired / Superseded Behavior | Replacement Contract |
| :--- | :--- | :--- | :--- |
| `psychopatzCore` | `42.23/.../SurvivorWorld/PsychopatzSurvivorWorldResourceUpkeep.lua` | Ad-hoc `.supplies` key (silently wiped by `NormalizeResources`), 2-resource drain (`food`/`water`), unbounded registry loop | Canonical 6-resource upkeep (`food`, `water`, `medical`, `ammo`, `materials`, `weapons`), fortification decay, `ScopedWorldEvents` modifiers, soft caps, bounded round-robin ticking, `Ops.IsPlayerOwned` immunity |
| `psychopatzCore` | `42.23/.../SurvivorWorld/PsychopatzSurvivorWorldSettlementOps.lua` | `{ "food", "water", "supplies" }` plunder & food/water-only barter | 6-resource `ResolveRaid` (ammo/weapons combat scaling, medical casualty stabilization, 6-bucket plunder) & 6-bucket shortage `ResolveTraderBarter` |
| `psychopatzCore` | `42.23/.../SurvivorWorld/{PsychopatzSurvivorWorldTypes.lua,Types/PsychopatzSurvivorWorldTypesGroup.lua,PsychopatzSurvivorWorldPersistence_Compact.lua}` | Silently drops `lastUpkeepAt`, `starvationHours`, `fortificationLevel`, `wealthPoints`, `shortageCycles`, `lastRaidedAt`, `lastAITradeAt`, `lastRaidOutcome` on save/load | Normalize and delta-compact all non-zero lifecycle scalars cleanly |
| `psychopatzCore` | `42.23/.../Generation/PsychopatzPopulationRegistry.lua` | Static load-time freeze of `maxActiveGlobal`, `maxPerSector`, `memberCount` | Parallel non-serialized `resolvers[entryID]` supporting dynamic runtime functions while keeping `entry` 100% serializable |
| `psychopatzCore` | `42.23/.../WorldEvents/PsychopatzScopedWorldEvents{_Query,}.lua` | Uncached `AggregateEffects` recomputing/cloning every call; only 8 `EFFECT_SPECS` | Monotonic `_revision` + O(1) revision/window-cached `AggregateEffects`, 6 new `EFFECT_SPECS`, unmount cache reset |
| `psychopatzCore` | `42.23/.../Actors/PsychopatzLoadoutMarketSenseBridge.lua` & `PsychopatzLoadoutResolver*.lua` | Ignores `worldContext.prosperity` in modded candidate selection; no `roleKitModifiers` combat overlay for civilian-archetype guards | Prosperity-band (`destitute`..`opulent`) MarketSense `minTier`/`maxTier` & `craft` filters; Core `roleKitModifiers` (`guard` combat overlay) |
| `ProjectHoomans` | `42.23/.../Director/Population/PNC_CommunitySustainabilityService.lua` | Duplicate `0.80`/`0.60` food/water drain, separate `lastSustainabilityTickAt` clock, ad-hoc `.supplies`, hardcoded `60/25/15` `DepositScavengerSupplies`, `{ food=4, water=4, supplies=5 }` refugee collapse | Delegate drain/clock directly to Core `ResourceUpkeep.TickCommunity`; route `DepositScavengerSupplies` via `Core.RosterPool.ComputeRunYield` (6 buckets); wire AI growth/contraction via `Core.EntityWealth` |
| `ProjectHoomans` | `42.23/.../Director/AbstractTraversal/PNC_AbstractTraversal_{Travel,Arrival}.lua` | Pit-stop writes to `.supplies`; flat scalar `carriedSupplies` without archetype composition | 6-bucket pit-stop & scavenge runs via `Core.RosterPool.ComputeRunYield` |
| `ProjectHoomans` | `42.23/.../Inventory/PNC_Inventory/PNC_Inventory_Templates.lua` | Calls `ResolvePlan` without `worldContext.prosperity` or `factionKitModifiers` | Feed live community/group `Core.EntityWealth` prosperity and faction `kitModifiers` into `ResolvePlan` |
| `DynamicTrading` | `DTCommon/42.23/media/sandbox-options.txt` & `Translate/{EN,TL}/Sandbox.json` | 4 fragmented knobs (`MaxRoamingTraders`, `StockItemsPerTrader`, `BaseBudgetMin`, `BaseBudgetMax`) | Single `DTCommon.TraderWealth` combobox (`1..5`: Destitute..Opulent) driving caravan WP, crew, world count, and settlement scaling |
| `DynamicTrading` | `DTCommon/42.23/.../DTCommon_TraderProgression.lua` *(DELETE FILE)* | Artificial XP (`xp`, `cycleXP`, `tier`, `ordersFilled`, `supplyLine`), hardcoded `MAX_CREW = 5`, `CREW_RECRUIT_RULES` | Replaced by `DTCommon_CaravanWealth.lua` (RimWorld `WP`, bags, cooler, `playerSold` TTL, liquidation, recruitment/departure/succession) & `DTCommon_CaravanPool.lua` (composite multi-member pooling & Rank I/II/III) |
| `DynamicTrading` | `DTCommon/42.23/.../DTCommon_MarketSenseGateway.lua`, `Registries/TraderArchetypeRegistry.lua`, `DTCommon_CommerceGrade.lua`, `DTCommon_StockGenerator.lua` | Missing `"Beverage"` (12 vs 13 categories); `Gateway.Sample` drops `craft`/`trade`/`tier`/`minTier`/`maxTier`/`role`/`theme`/`origin`/`excludeTags`; stale hardcoded `DEFAULT_ANCHORS` & XP `MaxGradeForStanding` | Full 13-category parity, full 7-axis filter forwarding + `ClassifyResourceBucket`, revision-keyed catalog quantiles, Rank I/II/III + prosperity-band grade & axis ceilings |
| `DynamicTrading` | `DTCommon/common/.../Definitions/TraderArchetypes/{Farmer,Butcher,Outdoorsman,Blacksmith,Bartender,Archivist,Pawnbroker,HomeGoods}.lua` & `DTCommon_TraderPresets.lua` | Duplicate actor registrations in DT; hardcoded `guard.shotgun`/`guard.sidearm` caravan members | Promote 8 shared archetypes + new `Police` into Core; DT files become pure `Actors.Archetypes:Extend(...)` + new `Police.lua`; caravans roll global rarity-weighted `dt.trade` archetypes with `factionRole = "guard"` |
| `DynamicTrading` | `DTCommon/42.23/.../DTCommon_TraderService_Settlement.lua` | Manual category-to-`phResFood`/`phResWater`/`phResSup` & `comm.resources.supplies` writes | Canonical 6-bucket replenishment via `MarketSenseGateway.ClassifyResourceBucket` + Core `ResourceUpkeep.Replenish` |
| `DynamicTrading` | `DTCommon/42.23/.../DTCommon_ActorLifecycle_Retire.lua` | Retires entire caravan when leader dies even with surviving crew | Promote highest-seniority surviving living member to `trader` leader and rebind `record.l`/`record.p`/`record.ca.actorID`/`record.n`/`record.sp` |
| `DynamicTrading` | `DTCommon/common/.../Definitions/Population/CaravanEntry.lua`, `DTCommon_TraderWorld.lua`, `DTLive_CaravanService*.lua` | Load-time frozen `maxActiveGlobal`; uncapped per-tick caravan processing; `DTLive` `liveCount >= 5` cap | Dynamic `PopulationRegistry` resolvers; `<= 3` caravans/hourly-tick round-robin economy slice; unified canonical recruitment/departure; trickle live body materialization |
