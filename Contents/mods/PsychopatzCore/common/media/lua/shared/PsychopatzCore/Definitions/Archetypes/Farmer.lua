local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "farmer",
    label = "Market Farmer",
    sourceMod = "PsychopatzCore",
    tags = { "civilian", "agriculture", "food" },
    visualProfile = "core_farmer",
    spawnWeight = 11,
    resourceWeights = { food = 0.65, water = 0.25, materials = 0.10 },
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        spawnOutfit = { male = "PNCCompanionMale", female = "PNCCompanionFemale" },
        variants = {
            male = {
                { "Base.Hat_StrawHat", "Base.Dungarees", "Base.Shirt_Lumberjack", "Base.Shoes_Wellies" },
                { "Base.Hat_Cowboy", "Base.Shirt_Denim", "Base.Trousers_Denim", "Base.Shoes_WorkBoots" },
            },
            female = {
                { "Base.Hat_StrawHat", "Base.Dungarees", "Base.Shirt_Lumberjack", "Base.Shoes_Wellies" },
                { "Base.Hat_Cowboy", "Base.Shirt_Denim", "Base.Trousers_Denim", "Base.Shoes_WorkBoots" },
            },
        },
    },
    skills = {
        Agriculture = { min = 5, max = 8 },
        AnimalCare = { min = 3, max = 6 },
        Cooking = { min = 2, max = 4 },
    },
    loadout = {
        kit = {
            bag = { pool = "bag.work" },
            meleeWeapon = { pool = "melee.tool", chance = "sandbox" },
            rangedWeapon = { pool = "ranged.rifle", chance = { base = "sandbox", add = 10 } },
            radio = { pool = "gear.radio", chance = 100 },
            medical = { pool = "medical.basic", preferredContainer = "bag", chance = 85 },
            water = { pool = "water.bottle", preferredContainer = "bag", chance = 100 },
            food = { pool = "food.fresh", preferredContainer = "bag", chance = 100 },
            pocket = { pool = "pocket.civilian", chance = 50 },
        },
    },
    extensions = {},
})
