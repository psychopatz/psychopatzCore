local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "medic",
    label = "Field Medic",
    sourceMod = "PsychopatzCore",
    tags = { "civilian", "medical" },
    visualProfile = "core_medic",
    spawnWeight = 6,
    resourceWeights = { medical = 0.65, water = 0.20, food = 0.15 },
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        spawnOutfit = { male = "PNCCompanionMale", female = "PNCCompanionFemale" },
        variants = {
            male = {
                { "Base.Hat_SurgicalMask", "Base.JacketLong_Doctor", "Base.Shirt_FormalWhite", "Base.Trousers_Suit", "Base.Shoes_Black" },
                { "Base.Hat_SurgicalCap", "Base.Shirt_Scrubs", "Base.Trousers_Scrubs", "Base.Shoes_BlueTrainers" },
                { "Base.Hat_HeadMirrorUP", "Base.JacketLong_Doctor", "Base.Shirt_FormalWhite", "Base.Trousers_Black", "Base.Shoes_Black" },
                { "Base.Glasses_Reading", "Base.Tshirt_Scrubs", "Base.Trousers_Scrubs", "Base.Shoes_BlueTrainers" },
            },
            female = {
                { "Base.Hat_SurgicalMask", "Base.JacketLong_Doctor", "Base.Shirt_FormalWhite", "Base.Skirt_Knees", "Base.Shoes_Black" },
                { "Base.Hat_SurgicalCap", "Base.Shirt_Scrubs", "Base.Trousers_Scrubs", "Base.Shoes_BlueTrainers" },
                { "Base.Hat_HeadMirrorUP", "Base.JacketLong_Doctor", "Base.Shirt_FormalWhite", "Base.Trousers_Black", "Base.Shoes_Black" },
                { "Base.Glasses_Reading", "Base.Tshirt_Scrubs", "Base.Trousers_Scrubs", "Base.Shoes_BlueTrainers" },
            },
        },
    },
    skills = {
        FirstAid = { min = 5, max = 8 },
        Nimble = { min = 2, max = 4 },
        Sneaking = { min = 1, max = 3 },
        Fitness = { min = 1, max = 3 },
    },
    loadout = {
        kit = {
            bag          = { pool = "bag.medical" },
            meleeWeapon  = { pool = "melee.civilian", chance = { base = "sandbox", mult = 0.85 } },
            rangedWeapon = { pool = "ranged.sidearm", chance = { base = "sandbox", mult = 0.80 } },
            radio        = { pool = "gear.radio", chance = 100 },
            medical      = { pool = "medical.field", count = 2, preferredContainer = "bag", chance = 100 },
            role_disinf  = { item = "Base.Disinfectant", stack = 1, preferredContainer = "bag", chance = 100 },
            water        = { pool = "water.bottle", preferredContainer = "bag", chance = 90 },
            food         = { pool = "food.snack", preferredContainer = "bag", chance = 75 },
            pocket       = { pool = "pocket.medical", chance = 85 },
        },
    },
    extensions = {},
})
