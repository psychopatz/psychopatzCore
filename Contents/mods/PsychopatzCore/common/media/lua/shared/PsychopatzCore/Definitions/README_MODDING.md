# PsychopatzCore — Modding Guide: Archetypes, Loadout Pools, Factions & Weather Gear

`PsychopatzCore` is the **single self-registering authority** shared by `ProjectHoomans`, `DynamicTrading`, and any third-party mod. Drop a `.lua` file under your mod's `common/media/lua/shared/` folder and Project Zomboid loads and registers it automatically — zero core edits required.

---

## 1. Three-Way Decoupling
- **Faction Profile (`SurvivorWorld.FactionProfiles`):** Organization type (`settler`, `looter`, `refugee`, `DT.trader`). Owns diplomacy defaults, positional `roster`, `roleArchetypes`, and `kitModifiers`.
- **Faction Role:** Organizational seat (`leader`, `guard`, `medic`, `builder`, `farmer`, `trader`, `raider`, `civilian`).
- **Actor Archetype (`Actors.Archetypes`):** Individual preset (`general`, `medic`, `builder`, `guard.shotgun`, etc.). Owns appearance, skills, `extends`, `loadout.kit`, and mod extensions (`pnc.role`, `dt.trade`).

---

## 2. Author a New Archetype Preset (`extends` + Named `kit` Slots)
Create 1 file under `<YourMod>/common/media/lua/shared/<YourMod>/Archetypes/Ranger.lua`:

```lua
local Actors = (PsychopatzCore and PsychopatzCore.Actors)
    or require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "mymod.ranger",
    extends = "general", -- inherits outfits, base skills, radio, water, medical, food
    label = "Park Ranger",
    sourceMod = "MyMod",
    tags = { "civilian", "ranger", "combat" },
    skills = {
        Aiming = { min = 3, max = 6 },
        Foraging = { min = 3, max = 5 },
    },
    loadout = {
        kit = {
            bag          = { pool = "bag.tactical" },
            meleeWeapon  = { pool = "melee.tool", chance = { base = "sandbox", add = 20, min = 80 } },
            rangedWeapon = { pool = "ranged.rifle", chance = { base = "sandbox", mult = 2.0, add = 25, min = 55 } },
            food         = { pool = "food.canned", stack = 2, preferredContainer = "bag" },
            -- Set any inherited slot to `false` to remove it cleanly:
            -- radio = false,
        },
    },
})
```

### Chance Curve Syntax
- `chance = 85` — fixed 85%
- `chance = "sandbox"` — uses `SandboxVars.PsychopatzCore.NPCMeleeWeaponSpawnChance` / `NPCRangedWeaponSpawnChance`
- `chance = { base = "sandbox", mult = 1.5, add = 20, min = 75, max = 100 }` — scales above sandbox baseline and automatically respects `0%` unless `guaranteed = true`

---

## 3. Extend Built-In Weapon, Medical, Food, Bag & Weather Pools
Built-in pool IDs:
- **Melee:** `melee.improvised`, `melee.civilian`, `melee.tool`, `melee.combat`
- **Ranged:** `ranged.sidearm`, `ranged.shotgun`, `ranged.rifle`
- **Supplies:** `medical.basic`, `medical.makeshift`, `medical.field`, `food.snack`, `food.canned`, `food.fresh`, `water.bottle`
- **Gear & Pockets:** `bag.civilian`, `bag.work`, `bag.medical`, `bag.tactical`, `gear.radio`, `pocket.civilian`, `pocket.combat`, `pocket.medical`, `pocket.mechanic`, `pocket.fire`
- **Dynamic Weather Overlays:** `weather.rain`, `weather.rain.tactical`, `weather.cold`, `weather.cold.tactical`

```lua
local LoadoutPools = require "PsychopatzCore/Actors/PsychopatzLoadoutPools"

-- Add a modded firearm + matching ammo into the sidearm pool
LoadoutPools.ExtendPool("ranged.sidearm", {
    {
        type = "MyWeapons.Glock19",
        weight = 4,
        grants = {
            { key = "ammo_9mm", type = "Base.Bullets9mm", stack = 24, preferredContainer = "bag" },
            { key = "holster", type = "Base.HolsterSimple", wornSlot = "BeltExtra", onlyIfSlotEmpty = true },
        },
    },
})

-- Add modded bandages or rations
LoadoutPools.ExtendPool("medical.basic", {
    { type = "MyMedMod.GauzeRoll", weight = 4, stack = 2, preferredContainer = "bag" },
})
```

---

## 4. Override Bandages, Food, Weapons, or Weather Gear by Scope
```lua
local LoadoutPools = require "PsychopatzCore/Actors/PsychopatzLoadoutPools"

LoadoutPools.RegisterOverride("mymod.hardcore_refugees", {
    priority = 50,
    scope = { factionType = "refugee" }, -- {} for global, or factionRole / archetypeID / tag / trait / worldAgeBucket / season
    kit = {
        medical = { item = "Base.RippedSheets", stack = 2, preferredContainer = "bag" },
        food    = { pool = "food.snack", chance = 45, preferredContainer = "bag" },
        radio   = false,
    },
    weather = {
        coldPool = "weather.cold",
        rainPool = "weather.rain",
    },
})
```

---

## 5. Trait-Linked Loadout Grants (`effects.loadout`)
Attach directly on any custom trait registered in `PsychopatzCore.ActorTraits.Register(...)`:
```lua
effects = {
    loadout = {
        grants = {
            { slot = "trait_notebook", item = "Base.Notebook", preferredContainer = "bag", chance = 80 },
        },
        slotBias = {
            rangedWeapon = { add = 10 },
        },
    },
}
```

---

## 6. MarketSense Modded Item Mixing & Exclusions
When `SandboxVars.PsychopatzCore.UseModdedNPCLoadouts` is enabled (default `true`) and `MarketSense` is active, pools automatically mix validated modded weapons (with verified ammo/magazine grants), bags, medical gear, food, and weather coats.
- Players can disable modded mixing anytime in Sandbox (`PsychopatzCore -> Include Modded Weapons & Gear in NPC Loadouts`).
- Exclude specific overpowered/broken items or mods from NPC loadouts without removing them from shops:
```lua
local LoadoutPools = require "PsychopatzCore/Actors/PsychopatzLoadoutPools"
LoadoutPools.BlacklistItem("OPMod.Minigun")
LoadoutPools.BlacklistMod("JokeWeaponPack")
```

---

## 7. Plug-and-Play World Population, Destination Scorers & Trade Providers
Any future mod can drop a single self-registering file under `common/media/lua/shared/` to add new roaming groups, settlements, custom destination goals, or specialized traders/barterers — zero edits to `ProjectHoomans` or `DynamicTrading`:

```lua
-- 1. Plug a new NPC group/settlement type into Core's single World Population Registry
local SurvivorWorld = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
SurvivorWorld.PopulationRegistry.Register("mymod.military_patrol", {
    label = "National Guard Patrol",
    kind = "group",
    factionType = "mymod.military",
    groupType = "MILITARY_PATROL",
    requiresMod = "MyMilitaryMod",
    weight = 12,
    memberCount = { min = 3, max = 5 },
    minWorldAgeDays = 3,
    minPlayerDistance = 250,
    startPresence = "abstract",
    allowPassiveScavenge = false,
    mobilityProfile = { settlementPreference = 20, speedTilesPerHour = 50 },
})

-- 2. Add a custom destination scoring factor (scoped to your groupType or factionType)
SurvivorWorld.DestinationDirector.RegisterScorer("mymod.patrol_checkpoints", {
    priority = 55,
    scope = { groupType = "MILITARY_PATROL" },
    score = function(ctx)
        return (ctx.location.tags and ctx.location.tags.MILITARY) and 90 or 0
    end,
})

-- 3. Register a priority Trade/Barter provider (renders in Core PsychopatzTradeWindow)
local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
Actors.TradeRegistry.Register("mymod.quartermaster_supply", {
    kind = "barter",
    priority = 75, -- > 50 (generic survivor barter), < 100 (DT dedicated merchant)
    ownerMod = "MyMilitaryMod",
    matches = function(ctx) return ctx and ctx.factionType == "mymod.military" end,
    open = function(ctx, opts) return true end,
})

-- 4. Register self-registering Gossip topics & templates (spoken across Hoomans & DynamicTrading)
local Gossip = require "PsychopatzCore/WorldKnowledge/PsychopatzGossip"
Gossip.RegisterTopic("mymod.convoy_spotted", { label = "Convoy Sighting", domain = "world", defaultSentiment = "neutral" })
Gossip.RegisterTemplate({
    id = "mymod_convoy_1",
    event = "mymod.convoy_spotted",
    mod = "MyMilitaryMod",
    arguments = { "place" },
    fallbackText = "Saw armored trucks rolling past {place} just before dusk.",
    weight = 40,
})
```

---

## 8. Domain Extensions & Compact Entity IDs
- **Domain extensions:** `Actors.Archetypes:Extend(id, { extensions = { ["yourmod.domain"] = { ... } } })` and `SurvivorWorld.FactionProfiles.Extend(id, { extensions = { ... } })`.
- **Built-in extensions:** `pnc.role` (`ProjectHoomans` AI/jobs), `dt.trade` (`DynamicTrading` stock/buy/budgets).
- **Compact entity IDs (`Generation.EntityID`):** `fc_` (faction), `cm_` (community), `gr_` (group), `lc_` (location), `n_` (actor), `tr_` (trader).

---

## 9. Plug-and-Play Incoming NPC Radio Calls (`PsychopatzCore.RadioIncomingCall`)
Any mod can ring a player's active walkie-talkie or nearby Base HAM (with automatic RF/battery/repeater discipline, headphone-aware zombie noise, Radio OS LCD ringing, non-blocking toast, and missed-call logging) in two calls:

```lua
local Incoming = require "PsychopatzCore/Radio/PsychopatzRadioIncomingCall"

-- 1. Register your call type once on client load:
Incoming.RegisterCallType("mymod.bounty_tip", {
    priority = 65, -- SOS (100) > Rendezvous (70-75) > Routine (40-55)
    ringDurationSec = 25,
    requireRFLink = true, -- radio OFF / dead / OOR silently logs a Missed Call
    resolveCallerLabel = function(call, player) return call.callerLabel end,
    buildConversation = function(call, player, ctx)
        -- Return a PsychopatzCore.Conversation.OpenInline spec table, or open your convo directly & return true
        return true
    end,
})

-- 2. Trigger from server authority (SP loopback & MP identical):
Incoming.DispatchToPlayer(playerOrUsername, {
    callType = "mymod.bounty_tip",
    dedupeKey = "mymod:bounty:" .. tostring(bountyID),
    actorID = fixerActorID,
    targetID = fixerID,
    callerLabel = "Fixer",
    subtitle = "NEW BOUNTY LEAD",
    freqKhz = 103400,
    callerPos = { x = fixerX, y = fixerY, z = 0 },
    meta = { bountyID = bountyID },
})
```
