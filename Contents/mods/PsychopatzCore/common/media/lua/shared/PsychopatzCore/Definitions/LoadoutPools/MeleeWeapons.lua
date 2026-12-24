-- Self-registering melee weapon loadout pools.
-- Third-party mods can extend any pool via LoadoutPools.ExtendPool("<poolID>", { ... }).

local LoadoutPools = require "PsychopatzCore/Actors/PsychopatzLoadoutPools"

LoadoutPools.RegisterPool("melee.improvised", {
    kind = "melee",
    entries = {
        { type = "Base.Pipe", weight = 5 },
        { type = "Base.KitchenKnife", weight = 5 },
        { type = "Base.Hammer", weight = 4 },
        { type = "Base.Wrench", weight = 4 },
        { type = "Base.PipeWrench", weight = 3 },
        { type = "Base.GardenFork", weight = 3 },
        { type = "Base.Shovel", weight = 3 },
        { type = "Base.SpearCrafted", weight = 4, worldAgeBuckets = { "mid", "late" } },
        { type = "Base.BaseballBatNails", weight = 3, worldAgeBuckets = { "mid", "late" } },
    },
    marketSense = {
        category = "Weapon",
        subcategory = "Weapon.Melee",
        maxPrice = 60,
        excludeRarities = { "Rare", "UltraRare", "Legendary" },
        minMaxDamage = 0.35,
    },
})

LoadoutPools.RegisterPool("melee.civilian", {
    kind = "melee",
    entries = {
        { type = "Base.BaseballBat", weight = 6 },
        { type = "Base.Crowbar", weight = 5 },
        { type = "Base.Hammer", weight = 5 },
        { type = "Base.KitchenKnife", weight = 4 },
        { type = "Base.Pipe", weight = 4 },
        { type = "Base.PipeWrench", weight = 4 },
        { type = "Base.HandAxe", weight = 3 },
        { type = "Base.Wrench", weight = 3 },
        { type = "Base.Shovel", weight = 2 },
        { type = "Base.GardenFork", weight = 2 },
    },
    marketSense = {
        category = "Weapon",
        subcategory = "Weapon.Melee",
        maxPrice = 95,
        excludeRarities = { "UltraRare", "Legendary" },
        minMaxDamage = 0.45,
    },
})

LoadoutPools.RegisterPool("melee.tool", {
    kind = "melee",
    entries = {
        { type = "Base.Hammer", weight = 6 },
        { type = "Base.Crowbar", weight = 6 },
        { type = "Base.PipeWrench", weight = 5 },
        { type = "Base.Wrench", weight = 5 },
        { type = "Base.HandAxe", weight = 5 },
        { type = "Base.Axe", weight = 3 },
        { type = "Base.Shovel", weight = 3 },
        { type = "Base.Screwdriver", weight = 3 },
    },
    marketSense = {
        category = "Weapon",
        subcategory = "Weapon.Melee",
        anyTags = { "WeaponAxe", "WeaponSmallBlunt", "WeaponBlunt" },
        maxPrice = 110,
        excludeRarities = { "UltraRare", "Legendary" },
        minMaxDamage = 0.50,
    },
})

LoadoutPools.RegisterPool("melee.combat", {
    kind = "melee",
    entries = {
        { type = "Base.Crowbar", weight = 6 },
        { type = "Base.BaseballBat", weight = 5 },
        { type = "Base.HandAxe", weight = 5 },
        { type = "Base.Axe", weight = 4 },
        { type = "Base.HuntingKnife", weight = 5, grants = {
            { key = "belt", type = "Base.Belt2", wornSlot = "Belt", onlyIfSlotEmpty = true },
        } },
        { type = "Base.Nightstick", weight = 4, grants = {
            { key = "belt", type = "Base.Belt2", wornSlot = "Belt", onlyIfSlotEmpty = true },
        } },
        { type = "Base.Machete", weight = 2 },
        { type = "Base.BaseballBatNails", weight = 3, worldAgeBuckets = { "mid", "late" } },
    },
    marketSense = {
        category = "Weapon",
        subcategory = "Weapon.Melee",
        anyTags = { "WeaponLongBlade", "WeaponBlunt", "WeaponAxe", "WeaponSpear", "WeaponSmallBlade" },
        maxPrice = 220,
        excludeRarities = { "Legendary" },
        minMaxDamage = 0.70,
    },
})

return true
