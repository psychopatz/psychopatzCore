local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "provisioner",
    label = "Provisioner",
    sourceMod = "PsychopatzCore",
    tags = { "civilian", "agriculture", "food" },
    visualProfile = "core_provisioner",
    spawnWeight = 10,
    resourceWeights = { food = 0.50, water = 0.35, medical = 0.10, materials = 0.05 },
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
                { "Base.Hat_Cowboy", "Base.Shirt_CropTopTINT", "Base.Shorts_ShortDenim", "Base.Shoes_WorkBoots" },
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
        kit = {
            bag          = { pool = "bag.work" },
            meleeWeapon  = { pool = "melee.tool", chance = "sandbox" },
            rangedWeapon = { pool = "ranged.rifle", chance = { base = "sandbox", add = 10 } },
            radio        = { pool = "gear.radio", chance = 100 },
            medical      = { pool = "medical.basic", preferredContainer = "bag", chance = 90 },
            water        = { pool = "water.bottle", preferredContainer = "bag", chance = 100 },
            food         = { pool = "food.fresh", preferredContainer = "bag", chance = 100 },
            role_seeds   = { item = "Base.SeedBag", stack = 1, preferredContainer = "bag", chance = 100 },
            pocket       = { pool = "pocket.civilian", chance = 45 },
        },
    },
    extensions = {},
})
