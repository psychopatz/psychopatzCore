local Actors = require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "tech",
    label = "Tech Salvager",
    sourceMod = "PsychopatzCore",
    tags = { "civilian", "electronics" },
    visualProfile = "core_tech",
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        variants = {
            male = { { "Base.Vest_Hunting_Grey", "Base.Shirt_FormalWhite", "Base.Trousers_DefaultTEXTURE", "Base.Shoes_Black" } },
            female = { { "Base.Vest_Hunting_Grey", "Base.Shirt_FormalWhite", "Base.Trousers_DefaultTEXTURE", "Base.Shoes_Black" } },
        },
    },
    skills = {
        Electricity = { min = 5, max = 8 },
        Maintenance = { min = 2, max = 4 },
    },
    loadout = {
        bagChoices = { "Base.Bag_NormalHikingBag", "Base.Bag_Satchel" },
        supplies = {
            { key = "tech_radio", type = "Base.WalkieTalkie2", stack = 1, attachedSlot = "Walkie Belt Right" },
            { key = "tech_bandage", type = "Base.Bandage", stack = 1, preferredContainer = "bag" },
        },
    },
    extensions = {},
})
