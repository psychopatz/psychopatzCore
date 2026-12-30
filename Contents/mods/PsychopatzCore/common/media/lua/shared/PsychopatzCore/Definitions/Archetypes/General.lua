local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "general",
    label = "General",
    sourceMod = "PsychopatzCore",
    tags = { "civilian", "general" },
    visualProfile = "core_general",
    spawnWeight = 12,
    resourceWeights = { food = 0.28, water = 0.24, materials = 0.20, medical = 0.12, ammo = 0.08, weapons = 0.08 },
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        spawnOutfit = { male = "PNCCompanionMale", female = "PNCCompanionFemale" },
        variants = {
            male = {
                { "Base.Hat_BaseballCap", "Base.Tshirt_DefaultTEXTURE_TINT", "Base.Trousers_Denim", "Base.Shoes_Random" },
                { "Base.Hat_Beany", "Base.HoodieDOWN_WhiteTINT", "Base.Trousers_JeanBaggy", "Base.Shoes_TrainerTINT" },
                { "Base.Glasses_Aviators", "Base.Shirt_Lumberjack", "Base.Trousers_Black", "Base.Shoes_BlackBoots" },
                { "Base.Hat_VisorBlack", "Base.Vest_DefaultTEXTURE_TINT", "Base.Shorts_LongDenim", "Base.Shoes_Sandals" },
                { "Base.Hat_Cowboy", "Base.Tshirt_Rock", "Base.Trousers_Padded", "Base.Shoes_WorkBoots" },
            },
            female = {
                { "Base.Hat_BaseballCap", "Base.Tshirt_DefaultTEXTURE_TINT", "Base.Trousers_Denim", "Base.Shoes_Random" },
                { "Base.Hat_Beany", "Base.HoodieDOWN_WhiteTINT", "Base.Skirt_Knees", "Base.Shoes_TrainerTINT" },
                { "Base.Glasses_Aviators", "Base.Shirt_Lumberjack", "Base.Trousers_Black", "Base.Shoes_BlackBoots" },
                { "Base.Dress_Normal", "Base.Hat_SummerHat", "Base.Shoes_Sandals" },
                { "Base.Shirt_CropTopTINT", "Base.Shorts_ShortDenim", "Base.Shoes_Random" },
            },
        },
    },
    skills = {
        Strength = { min = 1, max = 4 },
        Fitness = { min = 1, max = 4 },
        Nimble = { min = 1, max = 3 },
        Sneaking = { min = 1, max = 3 },
    },
    loadout = {
        kit = {
            bag          = { pool = "bag.civilian" },
            meleeWeapon  = { pool = "melee.civilian", chance = "sandbox" },
            rangedWeapon = { pool = "ranged.sidearm", chance = "sandbox" },
            radio        = { pool = "gear.radio", chance = 100 },
            medical      = { pool = "medical.basic", preferredContainer = "bag", chance = 90 },
            water        = { pool = "water.bottle", preferredContainer = "bag", chance = 90 },
            food         = { pool = "food.snack", preferredContainer = "bag", chance = 80 },
            pocket       = { pool = "pocket.civilian", chance = 45 },
        },
    },
    extensions = {},
})
