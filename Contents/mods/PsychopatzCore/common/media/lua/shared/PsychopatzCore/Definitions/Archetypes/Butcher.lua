local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "butcher",
    label = "Butcher & Hunter",
    sourceMod = "PsychopatzCore",
    tags = { "civilian", "hunter", "food" },
    visualProfile = "core_butcher",
    spawnWeight = 6,
    resourceWeights = { food = 0.60, weapons = 0.15, ammo = 0.15, water = 0.10 },
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        spawnOutfit = { male = "PNCCompanionMale", female = "PNCCompanionFemale" },
        variants = {
            male = {
                { "Base.Apron_White", "Base.Shirt_Lumberjack", "Base.Trousers_Denim", "Base.Shoes_WorkBoots" },
                { "Base.Vest_Hunting_Camo", "Base.Shirt_Denim", "Base.Trousers_CamoGreen", "Base.Shoes_HikingBoots" },
            },
            female = {
                { "Base.Apron_White", "Base.Shirt_Lumberjack", "Base.Trousers_Denim", "Base.Shoes_WorkBoots" },
                { "Base.Vest_Hunting_Camo", "Base.Shirt_Denim", "Base.Trousers_CamoGreen", "Base.Shoes_HikingBoots" },
            },
        },
    },
    skills = {
        Butchering = { min = 5, max = 8 },
        Trapping = { min = 3, max = 6 },
        Cooking = { min = 2, max = 5 },
    },
    loadout = {
        kit = {
            bag = { pool = "bag.work" },
            meleeWeapon = { pool = "melee.tool", chance = "sandbox" },
            rangedWeapon = { pool = "ranged.rifle", chance = { base = "sandbox", add = 15 } },
            radio = { pool = "gear.radio", chance = 95 },
            medical = { pool = "medical.basic", preferredContainer = "bag", chance = 85 },
            water = { pool = "water.bottle", preferredContainer = "bag", chance = 100 },
            food = { pool = "food.fresh", preferredContainer = "bag", chance = 100 },
            pocket = { pool = "pocket.civilian", chance = 45 },
        },
    },
    extensions = {},
})
