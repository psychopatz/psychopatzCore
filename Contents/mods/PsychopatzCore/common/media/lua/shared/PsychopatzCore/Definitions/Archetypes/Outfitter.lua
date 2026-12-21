local Actors = require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "outfitter",
    label = "Outfitter",
    sourceMod = "PsychopatzCore",
    tags = { "civilian", "tailor" },
    visualProfile = "core_outfitter",
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        variants = {
            male = { { "Base.Jacket_Padded", "Base.Trousers_DefaultTEXTURE", "Base.Shoes_Black" } },
            female = { { "Base.Jacket_Padded", "Base.Trousers_DefaultTEXTURE", "Base.Shoes_Black" } },
        },
    },
    skills = {
        Tailoring = { min = 4, max = 7 },
        Maintenance = { min = 2, max = 4 },
    },
    loadout = {
        bagChoices = { "Base.Bag_BigHikingBag", "Base.Bag_Satchel" },
        supplies = {
            { key = "outfitter_radio", type = "Base.WalkieTalkie2", stack = 1, attachedSlot = "Walkie Belt Right" },
            { key = "outfitter_bandage", type = "Base.Bandage", stack = 2, preferredContainer = "bag" },
        },
    },
    extensions = {},
})
