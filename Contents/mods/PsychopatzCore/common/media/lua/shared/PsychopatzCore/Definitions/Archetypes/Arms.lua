local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "arms",
    label = "Arms Dealer",
    sourceMod = "PsychopatzCore",
    tags = { "combat", "arms" },
    visualProfile = "core_arms",
    spawnWeight = 2,
    resourceWeights = { ammo = 0.45, weapons = 0.45, materials = 0.10 },
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        variants = {
            male = { { "Base.Jacket_ArmyCamoGreen", "Base.Trousers_ArmyService", "Base.Shoes_ArmyBoots" } },
            female = { { "Base.Jacket_ArmyCamoGreen", "Base.Trousers_ArmyService", "Base.Shoes_ArmyBoots" } },
        },
    },
    skills = {
        Aiming = { min = 4, max = 7 },
        Reloading = { min = 3, max = 6 },
        Maintenance = { min = 2, max = 5 },
    },
    loadout = {
        kit = {
            bag          = { pool = "bag.tactical" },
            meleeWeapon  = { pool = "melee.combat", chance = { base = "sandbox", mult = 1.30, add = 20, min = 85, max = 100 } },
            rangedWeapon = { pool = "ranged.rifle", chance = { base = "sandbox", mult = 2.00, add = 35, min = 70, max = 95 } },
            radio        = { pool = "gear.radio", chance = 100 },
            medical      = { pool = "medical.basic", preferredContainer = "bag", chance = 95 },
            water        = { pool = "water.bottle", preferredContainer = "bag", chance = 90 },
            food         = { pool = "food.canned", preferredContainer = "bag", chance = 75 },
            pocket       = { pool = "pocket.combat", chance = 75 },
        },
    },
    extensions = {},
})
