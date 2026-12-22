local Actors = require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "builder",
    label = "Builder",
    sourceMod = "PsychopatzCore",
    tags = { "civilian", "builder" },
    visualProfile = "core_builder",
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
        bagChoices = { "Base.Bag_DuffelBag", "Base.Bag_Satchel" },
        supplies = {
            { key = "builder_radio", type = "Base.WalkieTalkie2", stack = 1, attachedSlot = "Walkie Belt Right" },
            { key = "medical_bandage", type = "Base.Bandage", stack = 1, preferredContainer = "bag" },
            { key = "builder_nails", type = "Base.NailsBox", stack = 1, preferredContainer = "bag" },
            { key = "builder_plank", type = "Base.Plank", stack = 1, preferredContainer = "root" },
        },
    },
    extensions = {},
})
