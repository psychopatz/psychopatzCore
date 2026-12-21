local Actors = require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "guard.shotgun",
    label = "Guard (Shotgun)",
    sourceMod = "PsychopatzCore",
    role = "guard",
    tags = { "combat", "guard" },
    visualProfile = "core_guard_shotgun",
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        variants = {
            male = { { "Base.Hat_BalaclavaFace", "Base.Jacket_PaddedDOWN", "Base.Trousers_Padded", "Base.Shoes_BlackBoots" } },
            female = { { "Base.Hat_BalaclavaFace", "Base.Jacket_PaddedDOWN", "Base.Trousers_Padded", "Base.Shoes_BlackBoots" } },
        },
    },
    skills = {
        Aiming = { min = 3, max = 6 },
        Reloading = { min = 3, max = 5 },
    },
    loadout = {
        equipment = { primaryFullType = "Base.DoubleBarrelShotgun" },
        supplies = {
            { key = "guard_shotgun", type = "Base.DoubleBarrelShotgun", stack = 1, equipSlot = "primary", equippedSlot = "primary" },
            { key = "guard_shells", type = "Base.ShotgunShells", stack = 12, preferredContainer = "root" },
        },
    },
    extensions = {},
})
