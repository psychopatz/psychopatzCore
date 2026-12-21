local Actors = require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "provisioner",
    label = "Provisioner",
    sourceMod = "PsychopatzCore",
    tags = { "civilian", "agriculture", "food" },
    visualProfile = "core_provisioner",
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        spawnOutfit = { male = "PNCCompanionMale", female = "PNCCompanionFemale" },
        variants = {
            male = {
                { "Base.Hat_StrawHat", "Base.Dungarees", "Base.Shirt_Lumberjack", "Base.Shoes_Wellies" },
                { "Base.Hat_Cowboy", "Base.Shirt_Denim", "Base.Trousers_Denim", "Base.Shoes_WorkBoots" },
                { "Base.Hat_BaseballCap", "Base.Tshirt_WhiteTINT", "Base.Dungarees", "Base.Shoes_Wellies" },
                { "Base.Hat_StrawHat", "Base.Shirt_Lumberjack_Green", "Base.Trousers_JeanBaggy", "Base.Shoes_HikingBoots" },
            },
            female = {
                { "Base.Hat_StrawHat", "Base.Dungarees", "Base.Shirt_Lumberjack", "Base.Shoes_Wellies" },
                { "Base.Hat_Cowboy", "Base.Shirt_Denim", "Base.Trousers_Denim", "Base.Shoes_WorkBoots" },
                { "Base.Hat_BandanaTied", "Base.Tshirt_WhiteTINT", "Base.Dungarees", "Base.Shoes_Wellies" },
                { "Base.Hat_Cowboy_Brown", "Base.Shirt_CropTopTINT", "Base.Shorts_ShortDenim", "Base.Shoes_WorkBoots" },
            },
        },
    },
    skills = {
        Agriculture = { min = 4, max = 7 },
        AnimalCare = { min = 2, max = 5 },
        Butchering = { min = 1, max = 4 },
        Strength = { min = 2, max = 5 },
    },
    loadout = {
        bagChoices = { "Base.Bag_Satchel", "Base.Bag_DuffelBag" },
        supplies = {
            { key = "farmer_radio", type = "Base.WalkieTalkie2", stack = 1, attachedSlot = "Walkie Belt Right" },
            { key = "farmer_bandage", type = "Base.Bandage", stack = 2, preferredContainer = "bag" },
            { key = "farmer_water", type = "Base.WaterBottle", stack = 1, preferredContainer = "bag" },
            { key = "farmer_cabbage", type = "Base.Cabbage", stack = 1, preferredContainer = "bag" },
            { key = "farmer_seed_bag", type = "Base.SeedBag", stack = 1, preferredContainer = "bag" },
        },
    },
    extensions = {},
})
