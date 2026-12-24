-- Self-registering ranged weapon loadout pools (each with matching ammo grants
-- and optional visible holster when the holster slot is unoccupied).

local LoadoutPools = require "PsychopatzCore/Actors/PsychopatzLoadoutPools"

LoadoutPools.RegisterPool("ranged.sidearm", {
    kind = "ranged",
    entries = {
        {
            type = "Base.Pistol",
            weight = 5,
            grants = {
                { key = "ammo_9mm", type = "Base.Bullets9mm", stack = 24, preferredContainer = "bag" },
                { key = "holster", type = "Base.HolsterSimple", wornSlot = "BeltExtra", onlyIfSlotEmpty = true },
            },
        },
        {
            type = "Base.Revolver_Short",
            weight = 4,
            grants = {
                { key = "ammo_38", type = "Base.Bullets38", stack = 18, preferredContainer = "bag" },
                { key = "holster", type = "Base.HolsterSimple", wornSlot = "BeltExtra", onlyIfSlotEmpty = true },
            },
        },
        {
            type = "Base.Revolver",
            weight = 3,
            grants = {
                { key = "ammo_45", type = "Base.Bullets45", stack = 18, preferredContainer = "bag" },
                { key = "holster", type = "Base.HolsterSimple", wornSlot = "BeltExtra", onlyIfSlotEmpty = true },
            },
        },
        {
            type = "Base.Pistol2",
            weight = 2,
            grants = {
                { key = "ammo_45", type = "Base.Bullets45", stack = 21, preferredContainer = "bag" },
                { key = "holster", type = "Base.HolsterSimple", wornSlot = "BeltExtra", onlyIfSlotEmpty = true },
            },
        },
    },
    marketSense = {
        category = "Weapon",
        subcategory = "Weapon.Firearm",
        firearmClass = "sidearm",
        maxPrice = 260,
        excludeRarities = { "UltraRare", "Legendary" },
        ammoMin = 12,
        ammoMax = 30,
    },
})

LoadoutPools.RegisterPool("ranged.shotgun", {
    kind = "ranged",
    entries = {
        {
            type = "Base.DoubleBarrelShotgun",
            weight = 5,
            grants = {
                { key = "ammo_shells", type = "Base.ShotgunShells", stack = 12, preferredContainer = "bag" },
            },
        },
        {
            type = "Base.Shotgun",
            weight = 4,
            grants = {
                { key = "ammo_shells", type = "Base.ShotgunShells", stack = 16, preferredContainer = "bag" },
            },
        },
        {
            type = "Base.DoubleBarrelShotgunSawnoff",
            weight = 2,
            grants = {
                { key = "ammo_shells", type = "Base.ShotgunShells", stack = 12, preferredContainer = "bag" },
            },
        },
    },
    marketSense = {
        category = "Weapon",
        subcategory = "Weapon.Firearm",
        firearmClass = "shotgun",
        maxPrice = 420,
        excludeRarities = { "Legendary" },
        ammoMin = 10,
        ammoMax = 24,
    },
})

LoadoutPools.RegisterPool("ranged.rifle", {
    kind = "ranged",
    entries = {
        {
            type = "Base.VarmintRifle",
            weight = 5,
            grants = {
                { key = "ammo_223", type = "Base.223Bullets", stack = 18, preferredContainer = "bag" },
            },
        },
        {
            type = "Base.HuntingRifle",
            weight = 4,
            grants = {
                { key = "ammo_308", type = "Base.308Bullets", stack = 15, preferredContainer = "bag" },
            },
        },
        {
            type = "Base.AssaultRifle2",
            weight = 2,
            grants = {
                { key = "ammo_308", type = "Base.308Bullets", stack = 20, preferredContainer = "bag" },
            },
        },
    },
    marketSense = {
        category = "Weapon",
        subcategory = "Weapon.Firearm",
        firearmClass = "rifle",
        maxPrice = 550,
        excludeRarities = { "Legendary" },
        ammoMin = 12,
        ammoMax = 30,
    },
})

return true
