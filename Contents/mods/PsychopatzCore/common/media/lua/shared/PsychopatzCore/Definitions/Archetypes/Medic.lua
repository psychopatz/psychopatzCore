local Actors = require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "medic",
    label = "Field Medic",
    sourceMod = "PsychopatzCore",
    tags = { "civilian", "medical" },
    visualProfile = "core_medic",
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        spawnOutfit = { male = "PNCCompanionMale", female = "PNCCompanionFemale" },
        variants = {
            male = {
                { "Base.Hat_SurgicalMask", "Base.JacketLong_Doctor", "Base.Shirt_FormalWhite", "Base.Trousers_Suit", "Base.Shoes_Black" },
                { "Base.Hat_SurgicalCap", "Base.Shirt_Scrubs", "Base.Trousers_Scrubs", "Base.Shoes_BlueTrainers" },
                { "Base.Hat_HeadMirrorUP", "Base.JacketLong_Doctor", "Base.Shirt_FormalWhite", "Base.Trousers_Black", "Base.Shoes_Black" },
                { "Base.Glasses_Reading", "Base.Tshirt_Scrubs", "Base.Trousers_Scrubs", "Base.Shoes_BlueTrainers" },
            },
            female = {
                { "Base.Hat_SurgicalMask", "Base.JacketLong_Doctor", "Base.Shirt_FormalWhite", "Base.Skirt_Knees", "Base.Shoes_Black" },
                { "Base.Hat_SurgicalCap", "Base.Shirt_Scrubs", "Base.Trousers_Scrubs", "Base.Shoes_BlueTrainers" },
                { "Base.Hat_HeadMirrorUP", "Base.JacketLong_Doctor", "Base.Shirt_FormalWhite", "Base.Trousers_Black", "Base.Shoes_Black" },
                { "Base.Glasses_Reading", "Base.Tshirt_Scrubs", "Base.Trousers_Scrubs", "Base.Shoes_BlueTrainers" },
            },
        },
    },
    skills = {
        FirstAid = { min = 5, max = 8 },
        Nimble = { min = 2, max = 4 },
        Sneaking = { min = 1, max = 3 },
        Fitness = { min = 1, max = 3 },
    },
    loadout = {
        bagChoices = { "Base.Bag_DoctorBag", "Base.Bag_Satchel" },
        supplies = {
            { key = "doctor_radio", type = "Base.WalkieTalkie2", stack = 1, attachedSlot = "Walkie Belt Right" },
            { key = "medical_bandage", type = "Base.Bandage", stack = 4, preferredContainer = "bag" },
            { key = "medical_disinfectant", type = "Base.Disinfectant", stack = 1, preferredContainer = "bag" },
            { key = "medical_pills", type = "Base.Pills", stack = 1, preferredContainer = "bag" },
        },
    },
    extensions = {},
})
