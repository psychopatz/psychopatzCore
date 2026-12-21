local Actors = require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "general",
    label = "General",
    sourceMod = "PsychopatzCore",
    tags = { "civilian", "general" },
    visualProfile = "core_general",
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
        bagChoices = { "Base.Bag_Schoolbag", "Base.Bag_DuffelBag" },
        supplies = {
            { key = "general_radio", type = "Base.WalkieTalkie2", stack = 1, attachedSlot = "Walkie Belt Right" },
            { key = "general_bandage", type = "Base.Bandage", stack = 2, preferredContainer = "bag" },
            { key = "general_water", type = "Base.WaterBottle", stack = 1, preferredContainer = "bag" },
            { key = "general_crisps", type = "Base.Crisps", stack = 1, preferredContainer = "bag" },
        },
    },
    extensions = {},
})
