local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "outdoorsman",
    label = "Outdoorsman",
    sourceMod = "PsychopatzCore",
    tags = { "civilian", "survival", "ranger" },
    visualProfile = "core_outdoorsman",
    spawnWeight = 6,
    resourceWeights = { food = 0.35, water = 0.35, materials = 0.20, weapons = 0.10 },
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        spawnOutfit = { male = "PNCCompanionMale", female = "PNCCompanionFemale" },
        variants = {
            male = {
                { "Base.Hat_BoonieHat", "Base.Shirt_Lumberjack_Green", "Base.Trousers_CamoGreen", "Base.Shoes_HikingBoots" },
                { "Base.Hat_Beany", "Base.Vest_Hunting_Camo", "Base.Trousers_Denim", "Base.Shoes_HikingBoots" },
            },
            female = {
                { "Base.Hat_BoonieHat", "Base.Shirt_Lumberjack_Green", "Base.Trousers_CamoGreen", "Base.Shoes_HikingBoots" },
                { "Base.Hat_Beany", "Base.Vest_Hunting_Camo", "Base.Trousers_Denim", "Base.Shoes_HikingBoots" },
            },
        },
    },
    skills = {
        Fishing = { min = 4, max = 7 },
        Trapping = { min = 4, max = 7 },
        Foraging = { min = 4, max = 7 },
    },
    loadout = {
        kit = {
            bag = { pool = "bag.work" },
            meleeWeapon = { pool = "melee.tool", chance = "sandbox" },
            rangedWeapon = { pool = "ranged.rifle", chance = { base = "sandbox", add = 15 } },
            radio = { pool = "gear.radio", chance = 100 },
            medical = { pool = "medical.basic", preferredContainer = "bag", chance = 90 },
            water = { pool = "water.bottle", preferredContainer = "bag", chance = 100 },
            food = { pool = "food.snack", preferredContainer = "bag", chance = 95 },
            pocket = { pool = "pocket.civilian", chance = 50 },
        },
    },
    extensions = {},
})
