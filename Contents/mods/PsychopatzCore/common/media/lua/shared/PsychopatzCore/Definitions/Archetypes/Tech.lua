local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "tech",
    label = "Tech Salvager",
    sourceMod = "PsychopatzCore",
    tags = { "civilian", "electronics" },
    visualProfile = "core_tech",
    spawnWeight = 2,
    resourceWeights = { materials = 0.60, medical = 0.15, ammo = 0.15, water = 0.10 },
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        variants = {
            male = { { "Base.Vest_Hunting_Grey", "Base.Shirt_FormalWhite", "Base.Trousers_DefaultTEXTURE", "Base.Shoes_Black" } },
            female = { { "Base.Vest_Hunting_Grey", "Base.Shirt_FormalWhite", "Base.Trousers_DefaultTEXTURE", "Base.Shoes_Black" } },
        },
    },
    skills = {
        Electricity = { min = 5, max = 8 },
        Maintenance = { min = 2, max = 4 },
    },
    loadout = {
        kit = {
            bag          = { pool = "bag.work" },
            meleeWeapon  = { pool = "melee.tool", chance = "sandbox" },
            rangedWeapon = { pool = "ranged.sidearm", chance = "sandbox" },
            radio        = { pool = "gear.radio", chance = 100 },
            medical      = { pool = "medical.basic", preferredContainer = "bag", chance = 85 },
            water        = { pool = "water.bottle", preferredContainer = "bag", chance = 85 },
            food         = { pool = "food.snack", preferredContainer = "bag", chance = 75 },
            pocket       = { pool = "pocket.mechanic", chance = 70 },
        },
    },
    extensions = {},
})
