local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "bartender",
    label = "Tavernkeeper",
    sourceMod = "PsychopatzCore",
    tags = { "civilian", "commercial", "hospitality" },
    visualProfile = "core_bartender",
    spawnWeight = 5,
    resourceWeights = { water = 0.55, food = 0.25, medical = 0.10, materials = 0.10 },
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        spawnOutfit = { male = "PNCCompanionMale", female = "PNCCompanionFemale" },
        variants = {
            male = {
                { "Base.Apron_Black", "Base.Shirt_FormalWhite", "Base.Trousers_Suit", "Base.Shoes_Black" },
                { "Base.Vest_Waistcoat", "Base.Shirt_Denim", "Base.Trousers_Denim", "Base.Shoes_Black" },
            },
            female = {
                { "Base.Apron_Black", "Base.Shirt_FormalWhite", "Base.Trousers_Suit", "Base.Shoes_Black" },
                { "Base.Vest_Waistcoat", "Base.Shirt_Denim", "Base.Trousers_Denim", "Base.Shoes_Black" },
            },
        },
    },
    skills = {
        Cooking = { min = 3, max = 6 },
        Nimble = { min = 2, max = 4 },
        SmallBlunt = { min = 2, max = 5 },
    },
    loadout = {
        kit = {
            bag = { pool = "bag.civilian" },
            meleeWeapon = { pool = "melee.combat", chance = "sandbox" },
            rangedWeapon = { pool = "ranged.sidearm", chance = { base = "sandbox", add = 10 } },
            radio = { pool = "gear.radio", chance = 95 },
            medical = { pool = "medical.basic", preferredContainer = "bag", chance = 80 },
            water = { pool = "water.bottle", preferredContainer = "bag", chance = 100 },
            food = { pool = "food.snack", preferredContainer = "bag", chance = 90 },
            pocket = { pool = "pocket.civilian", chance = 60 },
        },
    },
    extensions = {},
})
