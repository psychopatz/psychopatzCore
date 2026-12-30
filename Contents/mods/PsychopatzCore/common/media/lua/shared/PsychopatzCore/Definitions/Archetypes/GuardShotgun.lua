local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "guard.shotgun",
    label = "Guard (Shotgun)",
    sourceMod = "PsychopatzCore",
    role = "guard",
    tags = { "combat", "guard" },
    visualProfile = "core_guard_shotgun",
    spawnWeight = 1,
    excludeFromRandomRoll = true,
    resourceWeights = { ammo = 0.45, weapons = 0.35, medical = 0.10, food = 0.10 },
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        variants = {
            male = { { "Base.Hat_BalaclavaFace", "Base.Jacket_PaddedDOWN", "Base.Trousers_Padded", "Base.Shoes_BlackBoots" } },
            female = { { "Base.Hat_BalaclavaFace", "Base.Jacket_PaddedDOWN", "Base.Trousers_Padded", "Base.Shoes_BlackBoots" } },
        },
    },
    skills = {
        Aiming = { min = 3, max = 6 },
        Reloading = { min = 3, max = 5 },
    },
    loadout = {
        kit = {
            bag          = { pool = "bag.tactical" },
            rangedWeapon = {
                item = "Base.DoubleBarrelShotgun",
                pool = "ranged.shotgun",
                chance = { base = "sandbox", mult = 2.5, add = 50, min = 100, max = 100 },
                grants = {
                    { key = "guard_shells", type = "Base.ShotgunShells", stack = 12, preferredContainer = "bag" },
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
