local Actors = require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "scavenger",
    label = "Scavenger",
    sourceMod = "PsychopatzCore",
    tags = { "scavenger", "survival" },
    visualProfile = "core_scavenger",
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        spawnOutfit = { male = "PNCHostileMale", female = "PNCHostileFemale" },
        variants = {
            male = {
                { "Base.Hat_Beany", "Base.PonchoGarbageBag", "Base.Trousers_JeanBaggy", "Base.Shoes_Slippers" },
                { "Base.Hat_GasMask", "Base.HoodieDOWN_WhiteTINT", "Base.Trousers_Crafted_Burlap", "Base.Shoes_Random" },
                { "Base.Hat_BalaclavaFace", "Base.Jacket_PaddedDOWN", "Base.Trousers_Padded", "Base.Shoes_BlackBoots" },
                { "Base.Hat_HeadSack_Burlap", "Base.Shirt_Crafted_DenimRandom", "Base.Trousers_Crafted_DenimRandom", "Base.Shoes_TrainerTINT" },
            },
            female = {
                { "Base.Hat_Beany", "Base.PonchoGarbageBag", "Base.Trousers_JeanBaggy", "Base.Shoes_Slippers" },
                { "Base.Hat_GasMask", "Base.HoodieDOWN_WhiteTINT", "Base.Skirt_Long_Crafted_Burlap", "Base.Shoes_Random" },
                { "Base.Hat_BalaclavaFace", "Base.Jacket_PaddedDOWN", "Base.Trousers_Padded", "Base.Shoes_BlackBoots" },
                { "Base.Hat_HeadSack_Burlap", "Base.Dress_Knees_Crafted_DenimRandom", "Base.Shoes_TrainerTINT" },
            },
        },
    },
    skills = {
        Sneaking = { min = 3, max = 6 },
        Nimble = { min = 3, max = 6 },
        ShortBlade = { min = 2, max = 5 },
        Maintenance = { min = 1, max = 4 },
    },
    loadout = {
        bagChoices = { "Base.Bag_Schoolbag", "Base.Bag_DuffelBag" },
        supplies = {
            { key = "scavenge_radio", type = "Base.WalkieTalkie2", stack = 1, attachedSlot = "Walkie Belt Right" },
            { key = "medical_bandage", type = "Base.Bandage", stack = 1, preferredContainer = "bag" },
            { key = "scavenge_water", type = "Base.WaterBottle", stack = 1, uses = 0, preferredContainer = "bag" },
            { key = "scavenge_food", type = "Base.Crisps", stack = 1, preferredContainer = "bag" },
        },
    },
    extensions = {},
})
