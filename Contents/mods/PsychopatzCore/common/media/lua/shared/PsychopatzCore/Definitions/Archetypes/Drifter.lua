local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "drifter",
    label = "Drifter",
    sourceMod = "PsychopatzCore",
    tags = { "civilian", "scrap" },
    visualProfile = "core_drifter",
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        variants = {
            male = { { "Base.HoodieDOWN_WhiteTINT", "Base.Trousers_JeanBaggy", "Base.Shoes_TrainerTINT" } },
            female = { { "Base.HoodieDOWN_WhiteTINT", "Base.Trousers_JeanBaggy", "Base.Shoes_TrainerTINT" } },
        },
    },
    skills = {
        Sneaking = { min = 2, max = 4 },
        Nimble = { min = 1, max = 3 },
    },
    loadout = {
        kit = {
            bag          = { pool = "bag.civilian" },
            meleeWeapon  = { pool = "melee.improvised", chance = { base = "sandbox", mult = 0.90 } },
            rangedWeapon = { pool = "ranged.sidearm", chance = { base = "sandbox", mult = 0.50 } },
            medical      = { pool = "medical.makeshift", preferredContainer = "bag", chance = 80 },
            water        = { pool = "water.bottle", preferredContainer = "bag", chance = 75 },
            food         = { pool = "food.snack", preferredContainer = "bag", chance = 60 },
            pocket       = { pool = "pocket.fire", chance = 55 },
        },
    },
    extensions = {},
})
