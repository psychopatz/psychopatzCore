local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "scavenger",
    label = "Scavenger",
    sourceMod = "PsychopatzCore",
    tags = { "scavenger", "survival" },
    visualProfile = "core_scavenger",
    spawnWeight = 12,
    resourceWeights = { materials = 0.30, food = 0.25, water = 0.20, ammo = 0.15, medical = 0.10 },
    appearance = {
        schemaVersion = 2, mode = "authored", authority = "authored",
        spawnOutfit = { male = "PNCHostileMale", female = "PNCHostileFemale" },
        variants = {
            male = {
                { "Base.Hat_Beany", "Base.PonchoGarbageBag", "Base.Trousers_JeanBaggy", "Base.Shoes_Slippers" },
                { "Base.Hat_GasMask", "Base.HoodieDOWN_WhiteTINT", "Base.Trousers_Crafted_Burlap", "Base.Shoes_Random" },
                { "Base.Hat_BalaclavaFace", "Base.Jacket_PaddedDOWN", "Base.Trousers_Padded", "Base.Shoes_BlackBoots" },
                { "Base.Hat_HeadSack_Burlap", "Base.Shirt_Crafted_DenimRandom", "Base.Trousers_Crafted_DenimRandom", "Base.Shoes_TrainerTINT" },
            },
            female = {
                { "Base.Hat_Beany", "Base.PonchoGarbageBag", "Base.Trousers_JeanBaggy", "Base.Shoes_Slippers" },
                { "Base.Hat_GasMask", "Base.HoodieDOWN_WhiteTINT", "Base.Skirt_Long_Crafted_Burlap", "Base.Shoes_Random" },
                { "Base.Hat_BalaclavaFace", "Base.Jacket_PaddedDOWN", "Base.Trousers_Padded", "Base.Shoes_BlackBoots" },
                { "Base.Hat_HeadSack_Burlap", "Base.Dress_Knees_Crafted_Denim", "Base.Shoes_TrainerTINT" },
            },
        },
    },
    skills = {
        Sneaking = { min = 3, max = 6 },
        Nimble = { min = 3, max = 6 },
        ShortBlade = { min = 2, max = 5 },
        Maintenance = { min = 1, max = 4 },
    },
    loadout = {
        kit = {
            bag          = { pool = "bag.civilian" },
            meleeWeapon  = { pool = "melee.combat", chance = { base = "sandbox", add = 15, min = 80, max = 100 } },
            rangedWeapon = { pool = "ranged.sidearm", chance = { base = "sandbox", add = 10 } },
            radio        = { pool = "gear.radio", chance = 90 },
            medical      = { pool = "medical.basic", preferredContainer = "bag", chance = 80 },
            water        = { pool = "water.bottle", preferredContainer = "bag", chance = 85 },
            food         = { pool = "food.snack", preferredContainer = "bag", chance = 80 },
            pocket       = { pool = "pocket.combat", chance = 55 },
        },
    },
    extensions = {},
})
