local Actors = require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "quartermaster",
    label = "Quartermaster",
    sourceMod = "PsychopatzCore",
    tags = { "civilian", "logistics" },
    visualProfile = "core_quartermaster",
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        variants = {
            male = { { "Base.Jacket_Ranger", "Base.Trousers_Ranger", "Base.Shoes_ArmyBoots" } },
            female = { { "Base.Jacket_Ranger", "Base.Trousers_Ranger", "Base.Shoes_ArmyBoots" } },
        },
    },
    skills = {
        Strength = { min = 3, max = 6 },
        Maintenance = { min = 3, max = 6 },
        Carpentry = { min = 2, max = 4 },
    },
    loadout = {
        bagChoices = { "Base.Bag_ALICEpack", "Base.Bag_DuffelBag" },
        supplies = {
            { key = "qm_radio", type = "Base.WalkieTalkie2", stack = 1, attachedSlot = "Walkie Belt Right" },
            { key = "qm_bandage", type = "Base.Bandage", stack = 2, preferredContainer = "bag" },
        },
    },
    extensions = {},
})
