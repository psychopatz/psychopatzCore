local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "outfitter",
    label = "Outfitter",
    sourceMod = "PsychopatzCore",
    tags = { "civilian", "tailor" },
    visualProfile = "core_outfitter",
    spawnWeight = 6,
    resourceWeights = { materials = 0.45, weapons = 0.20, food = 0.20, water = 0.15 },
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        variants = {
            male = { { "Base.Jacket_Padded", "Base.Trousers_DefaultTEXTURE", "Base.Shoes_Black" } },
            female = { { "Base.Jacket_Padded", "Base.Trousers_DefaultTEXTURE", "Base.Shoes_Black" } },
        },
    },
    skills = {
        Tailoring = { min = 4, max = 7 },
        Maintenance = { min = 2, max = 4 },
    },
    loadout = {
        kit = {
            bag          = { pool = "bag.tactical" },
            meleeWeapon  = { pool = "melee.civilian", chance = "sandbox" },
            rangedWeapon = { pool = "ranged.sidearm", chance = "sandbox" },
            radio        = { pool = "gear.radio", chance = 100 },
            medical      = { pool = "medical.basic", preferredContainer = "bag", chance = 95 },
            water        = { pool = "water.bottle", preferredContainer = "bag", chance = 90 },
            food         = { pool = "food.snack", preferredContainer = "bag", chance = 75 },
            pocket       = { pool = "pocket.civilian", chance = 50 },
        },
    },
    extensions = {},
})
