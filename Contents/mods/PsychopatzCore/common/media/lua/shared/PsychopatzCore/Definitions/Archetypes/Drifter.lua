local Actors = require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "drifter",
    label = "Drifter",
    sourceMod = "PsychopatzCore",
    tags = { "civilian", "scrap" },
    visualProfile = "core_drifter",
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        variants = {
            male = { { "Base.HoodieDOWN_GreenTINT", "Base.Trousers_JeanBaggy", "Base.Shoes_TrainerTINT" } },
            female = { { "Base.HoodieDOWN_GreenTINT", "Base.Trousers_JeanBaggy", "Base.Shoes_TrainerTINT" } },
        },
    },
    skills = {
        Sneaking = { min = 2, max = 4 },
        Nimble = { min = 1, max = 3 },
    },
    loadout = {
        bagChoices = { "Base.Bag_Schoolbag" },
        supplies = {
            { key = "drifter_bandage", type = "Base.Bandage", stack = 1, preferredContainer = "bag" },
        },
    },
    extensions = {},
})
