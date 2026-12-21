local Actors = require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "mechanic",
    label = "Mechanic",
    sourceMod = "PsychopatzCore",
    tags = { "civilian", "mechanic", "fuel" },
    visualProfile = "core_mechanic",
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        spawnOutfit = { male = "PNCCompanionMale", female = "PNCCompanionFemale" },
        variants = {
            male = {
                { "Base.Hat_BaseballCap_AmericanTire", "Base.Boilersuit", "Base.Shoes_WorkBoots" },
                { "Base.Hat_Bandana", "Base.Shirt_Workman", "Base.Dungarees", "Base.Shoes_WorkBoots" },
                { "Base.Hat_BaseballCap_Gas2Go", "Base.Tshirt_Gas2Go", "Base.Trousers_JeanBaggy", "Base.Shoes_BlackBoots" },
                { "Base.Hat_BaseballCap", "Base.Boilersuit_BlueRed", "Base.Shoes_WorkBoots" },
            },
            female = {
                { "Base.Hat_BaseballCap_AmericanTire", "Base.Boilersuit", "Base.Shoes_WorkBoots" },
                { "Base.Hat_BandanaTied", "Base.Shirt_Workman", "Base.Dungarees", "Base.Shoes_WorkBoots" },
                { "Base.Hat_BaseballCap_Fossoil", "Base.Tshirt_Fossoil", "Base.Trousers_Denim", "Base.Shoes_WorkBoots" },
                { "Base.Hat_BaseballCap", "Base.Boilersuit_BlueRed", "Base.Shoes_WorkBoots" },
            },
        },
    },
    skills = {
        Mechanics = { min = 5, max = 8 },
        Electrical = { min = 2, max = 5 },
        Maintenance = { min = 3, max = 6 },
        ShortBlunt = { min = 2, max = 4 },
    },
    loadout = {
        bagChoices = { "Base.Toolbox_Mechanic", "Base.Bag_DuffelBag" },
        supplies = {
            { key = "mechanic_radio", type = "Base.WalkieTalkie2", stack = 1, attachedSlot = "Walkie Belt Right" },
            { key = "mechanic_bandage", type = "Base.Bandage", stack = 1, preferredContainer = "bag" },
            { key = "mechanic_screwdriver", type = "Base.Screwdriver", stack = 1, preferredContainer = "bag" },
            { key = "mechanic_engine_parts", type = "Base.EngineParts", stack = 1, preferredContainer = "bag" },
        },
    },
    extensions = {},
})
