local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "homegoods",
    label = "Curio & Home Goods",
    sourceMod = "PsychopatzCore",
    tags = { "civilian", "commercial", "curio" },
    visualProfile = "core_homegoods",
    spawnWeight = 5,
    resourceWeights = { materials = 0.45, food = 0.25, water = 0.20, medical = 0.10 },
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        spawnOutfit = { male = "PNCCompanionMale", female = "PNCCompanionFemale" },
        variants = {
            male = {
                { "Base.HoodieDOWN_WhiteTINT", "Base.Trousers_JeanBaggy", "Base.Shoes_TrainerTINT" },
                { "Base.Shirt_Denim", "Base.Trousers_Denim", "Base.Shoes_Black" },
            },
            female = {
                { "Base.HoodieDOWN_WhiteTINT", "Base.Trousers_JeanBaggy", "Base.Shoes_TrainerTINT" },
                { "Base.Shirt_Denim", "Base.Trousers_Denim", "Base.Shoes_Black" },
            },
        },
    },
    skills = {
        Carpentry = { min = 2, max = 4 },
        Tailoring = { min = 2, max = 4 },
        Maintenance = { min = 1, max = 4 },
    },
    loadout = {
        kit = {
            bag = { pool = "bag.civilian" },
            meleeWeapon = { pool = "melee.tool", chance = "sandbox" },
            rangedWeapon = { pool = "ranged.sidearm", chance = { base = "sandbox", add = 5 } },
            radio = { pool = "gear.radio", chance = 95 },
            medical = { pool = "medical.basic", preferredContainer = "bag", chance = 80 },
            water = { pool = "water.bottle", preferredContainer = "bag", chance = 100 },
            food = { pool = "food.snack", preferredContainer = "bag", chance = 90 },
            pocket = { pool = "pocket.civilian", chance = 65 },
        },
    },
    extensions = {},
})
