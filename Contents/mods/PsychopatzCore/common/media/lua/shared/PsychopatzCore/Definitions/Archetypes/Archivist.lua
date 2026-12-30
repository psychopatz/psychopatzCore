local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "archivist",
    label = "Archivist",
    sourceMod = "PsychopatzCore",
    tags = { "civilian", "commercial", "scholar" },
    visualProfile = "core_archivist",
    spawnWeight = 5,
    resourceWeights = { materials = 0.40, medical = 0.25, food = 0.20, water = 0.15 },
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        spawnOutfit = { male = "PNCCompanionMale", female = "PNCCompanionFemale" },
        variants = {
            male = {
                { "Base.Glasses_Reading", "Base.Jumper_VNeck", "Base.Trousers_Suit", "Base.Shoes_Black" },
                { "Base.Glasses_Reading", "Base.Shirt_FormalWhite", "Base.Trousers_Denim", "Base.Shoes_Black" },
            },
            female = {
                { "Base.Glasses_Reading", "Base.Jumper_VNeck", "Base.Trousers_Suit", "Base.Shoes_Black" },
                { "Base.Glasses_Reading", "Base.Shirt_FormalWhite", "Base.Trousers_Denim", "Base.Shoes_Black" },
            },
        },
    },
    skills = {
        Maintenance = { min = 2, max = 4 },
        Electricity = { min = 2, max = 4 },
        FirstAid = { min = 1, max = 3 },
    },
    loadout = {
        kit = {
            bag = { pool = "bag.civilian" },
            meleeWeapon = { pool = "melee.tool", chance = "sandbox" },
            rangedWeapon = { pool = "ranged.sidearm", chance = { base = "sandbox", add = 5 } },
            radio = { pool = "gear.radio", chance = 100 },
            medical = { pool = "medical.basic", preferredContainer = "bag", chance = 85 },
            water = { pool = "water.bottle", preferredContainer = "bag", chance = 100 },
            food = { pool = "food.snack", preferredContainer = "bag", chance = 90 },
            pocket = { pool = "pocket.civilian", chance = 60 },
        },
    },
    extensions = {},
})
