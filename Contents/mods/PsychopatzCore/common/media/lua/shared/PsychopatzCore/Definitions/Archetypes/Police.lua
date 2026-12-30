local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "police",
    label = "Law Enforcement",
    sourceMod = "PsychopatzCore",
    tags = { "combat", "security", "police", "law_enforcement" },
    visualProfile = "core_police",
    spawnWeight = 3,
    resourceWeights = { ammo = 0.45, weapons = 0.35, medical = 0.20 },
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        spawnOutfit = { male = "PNCCompanionMale", female = "PNCCompanionFemale" },
        variants = {
            male = {
                { "Base.Hat_Police", "Base.Shirt_PoliceBlue", "Base.Vest_BulletPolice", "Base.Trousers_Police", "Base.Shoes_BlackBoots" },
                { "Base.Shirt_PoliceGrey", "Base.Vest_BulletPolice", "Base.Trousers_PoliceGrey", "Base.Shoes_BlackBoots" },
            },
            female = {
                { "Base.Hat_Police", "Base.Shirt_PoliceBlue", "Base.Vest_BulletPolice", "Base.Trousers_Police", "Base.Shoes_BlackBoots" },
                { "Base.Shirt_PoliceGrey", "Base.Vest_BulletPolice", "Base.Trousers_PoliceGrey", "Base.Shoes_BlackBoots" },
            },
        },
    },
    skills = {
        Aiming = { min = 4, max = 7 },
        Reloading = { min = 4, max = 7 },
        Nimble = { min = 2, max = 5 },
        Fitness = { min = 3, max = 6 },
    },
    loadout = {
        kit = {
            bag = { pool = "bag.tactical" },
            rangedWeapon = {
                pool = "ranged.sidearm",
                chance = { base = "sandbox", mult = 1.8, add = 35, min = 85, max = 100 },
            },
            meleeWeapon = {
                pool = "melee.combat",
                chance = { base = "sandbox", mult = 1.2, add = 15, min = 70, max = 100 },
            },
            radio = { pool = "gear.radio", chance = 100 },
            medical = { pool = "medical.basic", preferredContainer = "bag", chance = 95 },
            water = { pool = "water.bottle", preferredContainer = "bag", chance = 90 },
            food = { pool = "food.snack", preferredContainer = "bag", chance = 75 },
            pocket = { pool = "pocket.combat", chance = 80 },
        },
    },
    extensions = {},
})
