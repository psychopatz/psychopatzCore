local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "guard.sidearm",
    label = "Guard (Sidearm)",
    sourceMod = "PsychopatzCore",
    role = "guard",
    tags = { "combat", "guard" },
    visualProfile = "core_guard_sidearm",
    spawnWeight = 1,
    excludeFromRandomRoll = true,
    resourceWeights = { ammo = 0.45, weapons = 0.35, medical = 0.10, food = 0.10 },
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        variants = {
            male = { { "Base.Hat_HardHat", "Base.Vest_HighViz", "Base.Trousers_Denim", "Base.Shoes_WorkBoots" } },
            female = { { "Base.Hat_HardHat", "Base.Vest_HighViz", "Base.Trousers_Denim", "Base.Shoes_WorkBoots" } },
        },
    },
    skills = {
        Aiming = { min = 3, max = 5 },
        Reloading = { min = 2, max = 5 },
    },
    loadout = {
        kit = {
            bag          = { pool = "bag.tactical" },
            rangedWeapon = {
                item = "Base.Pistol",
                pool = "ranged.sidearm",
                chance = { base = "sandbox", mult = 2.5, add = 50, min = 100, max = 100 },
                grants = {
                    { key = "guard_bullets", type = "Base.Bullets9mm", stack = 24, preferredContainer = "bag" },
                    { key = "holster", type = "Base.HolsterSimple", wornSlot = "BeltExtra", onlyIfSlotEmpty = true },
                },
            },
            meleeWeapon  = {
                pool = "melee.combat",
                chance = { base = "sandbox", mult = 1.35, add = 20, min = 80, max = 100 },
            },
            radio        = { pool = "gear.radio", chance = 100 },
            medical      = { pool = "medical.basic", preferredContainer = "bag", chance = 90 },
            water        = { pool = "water.bottle", preferredContainer = "bag", chance = 85 },
            pocket       = { pool = "pocket.combat", chance = 75 },
        },
    },
    extensions = {},
})
