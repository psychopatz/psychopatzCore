local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "quartermaster",
    label = "Quartermaster",
    sourceMod = "PsychopatzCore",
    tags = { "civilian", "logistics" },
    visualProfile = "core_quartermaster",
    spawnWeight = 5,
    resourceWeights = { materials = 0.25, ammo = 0.20, food = 0.20, water = 0.15, medical = 0.10, weapons = 0.10 },
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        variants = {
            male = { { "Base.Jacket_Ranger", "Base.Trousers_Ranger", "Base.Shoes_ArmyBoots" } },
            female = { { "Base.Jacket_Ranger", "Base.Trousers_Ranger", "Base.Shoes_ArmyBoots" } },
        },
    },
    skills = {
        Strength = { min = 3, max = 6 },
        Maintenance = { min = 3, max = 6 },
        Carpentry = { min = 2, max = 4 },
    },
    loadout = {
        kit = {
            bag          = { pool = "bag.tactical" },
            meleeWeapon  = { pool = "melee.tool", chance = { base = "sandbox", add = 10 } },
            rangedWeapon = { pool = "ranged.sidearm", chance = { base = "sandbox", add = 15 } },
            radio        = { pool = "gear.radio", chance = 100 },
            medical      = { pool = "medical.basic", preferredContainer = "bag", chance = 95 },
            water        = { pool = "water.bottle", preferredContainer = "bag", chance = 95 },
            food         = { pool = "food.canned", preferredContainer = "bag", chance = 90 },
            pocket       = { pool = "pocket.combat", chance = 55 },
        },
    },
    extensions = {},
})
