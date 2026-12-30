local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "pawnbroker",
    label = "Pawnbroker",
    sourceMod = "PsychopatzCore",
    tags = { "civilian", "commercial", "luxury" },
    visualProfile = "core_pawnbroker",
    spawnWeight = 5,
    resourceWeights = { materials = 0.30, weapons = 0.25, ammo = 0.20, food = 0.15, water = 0.10 },
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        spawnOutfit = { male = "PNCCompanionMale", female = "PNCCompanionFemale" },
        variants = {
            male = {
                { "Base.Jacket_Suit", "Base.Shirt_FormalWhite", "Base.Trousers_Suit", "Base.Shoes_Black" },
                { "Base.Vest_Waistcoat", "Base.Shirt_FormalTINT", "Base.Trousers_Suit", "Base.Shoes_Black" },
            },
            female = {
                { "Base.Jacket_Suit", "Base.Shirt_FormalWhite", "Base.Trousers_Suit", "Base.Shoes_Black" },
                { "Base.Vest_Waistcoat", "Base.Shirt_FormalTINT", "Base.Trousers_Suit", "Base.Shoes_Black" },
            },
        },
    },
    skills = {
        Aiming = { min = 2, max = 5 },
        Maintenance = { min = 2, max = 5 },
        Nimble = { min = 2, max = 4 },
    },
    loadout = {
        kit = {
            bag = { pool = "bag.civilian" },
            meleeWeapon = { pool = "melee.combat", chance = "sandbox" },
            rangedWeapon = { pool = "ranged.sidearm", chance = { base = "sandbox", add = 20 } },
            radio = { pool = "gear.radio", chance = 100 },
            medical = { pool = "medical.basic", preferredContainer = "bag", chance = 85 },
            water = { pool = "water.bottle", preferredContainer = "bag", chance = 100 },
            food = { pool = "food.snack", preferredContainer = "bag", chance = 85 },
            pocket = { pool = "pocket.civilian", chance = 70 },
        },
    },
    extensions = {},
})
