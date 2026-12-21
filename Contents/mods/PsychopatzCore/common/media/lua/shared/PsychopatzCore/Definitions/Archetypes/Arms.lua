local Actors = require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "arms",
    label = "Arms Dealer",
    sourceMod = "PsychopatzCore",
    tags = { "combat", "arms" },
    visualProfile = "core_arms",
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        variants = {
            male = { { "Base.Jacket_ArmyCamoGreen", "Base.Trousers_ArmyService", "Base.Shoes_ArmyBoots" } },
            female = { { "Base.Jacket_ArmyCamoGreen", "Base.Trousers_ArmyService", "Base.Shoes_ArmyBoots" } },
        },
    },
    skills = {
        Aiming = { min = 4, max = 7 },
        Reloading = { min = 3, max = 6 },
        Maintenance = { min = 2, max = 5 },
    },
    loadout = {
        bagChoices = { "Base.Bag_ALICEpack_Army", "Base.Bag_DuffelBag" },
        supplies = {
            { key = "arms_radio", type = "Base.WalkieTalkie2", stack = 1, attachedSlot = "Walkie Belt Right" },
            { key = "arms_bandage", type = "Base.Bandage", stack = 2, preferredContainer = "bag" },
        },
    },
    extensions = {},
})
