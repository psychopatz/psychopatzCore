local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "builder",
    label = "Builder",
    sourceMod = "PsychopatzCore",
    tags = { "civilian", "builder" },
    visualProfile = "core_builder",
    spawnWeight = 10,
    resourceWeights = { materials = 0.65, weapons = 0.15, food = 0.10, water = 0.10 },
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        spawnOutfit = { male = "PNCCompanionMale", female = "PNCCompanionFemale" },
        variants = {
            male = {
                { "Base.Hat_HardHat", "Base.Vest_Foreman", "Base.Shirt_Workman", "Base.Trousers_JeanBaggy", "Base.Shoes_WorkBoots" },
                { "Base.Hat_HardHat", "Base.Vest_HighViz", "Base.Tshirt_WhiteTINT", "Base.Trousers_Denim", "Base.Shoes_WorkBoots" },
                { "Base.Hat_HardHat_Miner", "Base.Boilersuit", "Base.Shoes_WorkBoots" },
                { "Base.Hat_EarMuff_Protectors", "Base.Shirt_Denim", "Base.Trousers_Padded", "Base.Shoes_WorkBoots" },
            },
            female = {
                { "Base.Hat_HardHat", "Base.Vest_Foreman", "Base.Shirt_Workman", "Base.Trousers_JeanBaggy", "Base.Shoes_WorkBoots" },
                { "Base.Hat_HardHat", "Base.Vest_HighViz", "Base.Tshirt_WhiteTINT", "Base.Trousers_Denim", "Base.Shoes_WorkBoots" },
                { "Base.Hat_HardHat_Miner", "Base.Boilersuit", "Base.Shoes_WorkBoots" },
                { "Base.Hat_EarMuff_Protectors", "Base.Shirt_Denim", "Base.Trousers_Padded", "Base.Shoes_WorkBoots" },
            },
        },
    },
    skills = {
        Carpentry = { min = 4, max = 7 },
        Masonry = { min = 2, max = 5 },
        Strength = { min = 3, max = 6 },
        Maintenance = { min = 2, max = 5 },
    },
    loadout = {
        kit = {
            bag          = { pool = "bag.work" },
            meleeWeapon  = { pool = "melee.tool", chance = { base = "sandbox", add = 15, min = 75, max = 100 } },
            rangedWeapon = { pool = "ranged.sidearm", chance = "sandbox" },
            radio        = { pool = "gear.radio", chance = 100 },
            medical      = { pool = "medical.basic", preferredContainer = "bag", chance = 85 },
            water        = { pool = "water.bottle", preferredContainer = "bag", chance = 85 },
            food         = { pool = "food.canned", preferredContainer = "bag", chance = 75 },
            role_nails   = { item = "Base.NailsBox", stack = 1, preferredContainer = "bag", chance = 100 },
            role_plank   = { item = "Base.Plank", stack = 1, chance = 100 },
            pocket       = { pool = "pocket.civilian", chance = 40 },
        },
    },
    extensions = {},
})
