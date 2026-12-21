local Actors = require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "guard.sidearm",
    label = "Guard (Sidearm)",
    sourceMod = "PsychopatzCore",
    role = "guard",
    tags = { "combat", "guard" },
    visualProfile = "core_guard_sidearm",
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        variants = {
            male = { { "Base.Hat_HardHat", "Base.Vest_HighViz", "Base.Trousers_Denim", "Base.Shoes_WorkBoots" } },
            female = { { "Base.Hat_HardHat", "Base.Vest_HighViz", "Base.Trousers_Denim", "Base.Shoes_WorkBoots" } },
        },
    },
    skills = {
        Aiming = { min = 3, max = 5 },
        Reloading = { min = 2, max = 5 },
    },
    loadout = {
        equipment = { primaryFullType = "Base.Pistol" },
        supplies = {
            { key = "guard_pistol", type = "Base.Pistol", stack = 1, equipSlot = "primary", equippedSlot = "primary" },
            { key = "guard_bullets", type = "Base.Bullets9mm", stack = 24, preferredContainer = "root" },
        },
    },
    extensions = {},
})
