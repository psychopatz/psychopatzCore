local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "blacksmith",
    label = "Blacksmith",
    sourceMod = "PsychopatzCore",
    tags = { "civilian", "industrial", "craft" },
    visualProfile = "core_blacksmith",
    spawnWeight = 5,
    resourceWeights = { materials = 0.50, weapons = 0.40, ammo = 0.10 },
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        spawnOutfit = { male = "PNCCompanionMale", female = "PNCCompanionFemale" },
        variants = {
            male = {
                { "Base.Apron_Black", "Base.Shirt_Denim", "Base.Trousers_Denim", "Base.Gloves_LeatherGlovesBlack", "Base.Shoes_WorkBoots" },
                { "Base.Apron_Black", "Base.Tshirt_WhiteTINT", "Base.Dungarees", "Base.Shoes_WorkBoots" },
            },
            female = {
                { "Base.Apron_Black", "Base.Shirt_Denim", "Base.Trousers_Denim", "Base.Gloves_LeatherGlovesBlack", "Base.Shoes_WorkBoots" },
                { "Base.Apron_Black", "Base.Tshirt_WhiteTINT", "Base.Dungarees", "Base.Shoes_WorkBoots" },
            },
        },
    },
    skills = {
        Blacksmith = { min = 5, max = 8 },
        MetalWelding = { min = 3, max = 6 },
        Maintenance = { min = 3, max = 6 },
        Strength = { min = 4, max = 7 },
    },
    loadout = {
        kit = {
            bag = { pool = "bag.work" },
            meleeWeapon = { pool = "melee.tool", chance = "sandbox" },
            rangedWeapon = { pool = "ranged.sidearm", chance = { base = "sandbox", add = 5 } },
            radio = { pool = "gear.radio", chance = 95 },
            medical = { pool = "medical.basic", preferredContainer = "bag", chance = 85 },
            water = { pool = "water.bottle", preferredContainer = "bag", chance = 100 },
            food = { pool = "food.snack", preferredContainer = "bag", chance = 90 },
            pocket = { pool = "pocket.civilian", chance = 45 },
        },
    },
    extensions = {},
})
