local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

Actors.Archetypes:Register({
    id = "mechanic",
    label = "Mechanic",
    sourceMod = "PsychopatzCore",
    tags = { "civilian", "mechanic", "fuel" },
    visualProfile = "core_mechanic",
    spawnWeight = 6,
    resourceWeights = { materials = 0.60, weapons = 0.20, water = 0.10, food = 0.10 },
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
        kit = {
            bag          = { pool = "bag.work" },
            meleeWeapon  = { pool = "melee.tool", chance = { base = "sandbox", add = 10, min = 75, max = 100 } },
            rangedWeapon = { pool = "ranged.sidearm", chance = "sandbox" },
            radio        = { pool = "gear.radio", chance = 100 },
            medical      = { pool = "medical.basic", preferredContainer = "bag", chance = 85 },
            water        = { pool = "water.bottle", preferredContainer = "bag", chance = 85 },
            food         = { pool = "food.snack", preferredContainer = "bag", chance = 75 },
            role_parts   = { item = "Base.EngineParts", stack = 1, preferredContainer = "bag", chance = 100 },
            pocket       = { pool = "pocket.mechanic", chance = 85 },
        },
    },
    extensions = {},
})
