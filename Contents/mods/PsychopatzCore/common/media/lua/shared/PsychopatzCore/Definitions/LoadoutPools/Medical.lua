-- Self-registering medical supply loadout pools.

local LoadoutPools = require "PsychopatzCore/Actors/PsychopatzLoadoutPools"

LoadoutPools.RegisterPool("medical.basic", {
    kind = "medical",
    entries = {
        { type = "Base.Bandage", weight = 6, stack = 2, preferredContainer = "bag" },
        { type = "Base.AlcoholBandage", weight = 2, stack = 1, preferredContainer = "bag" },
        { type = "Base.RippedSheets", weight = 3, stack = 2, preferredContainer = "bag" },
    },
    marketSense = {
        category = "Medical",
        tag = "FirstAid",
        maxPrice = 45,
        excludeRarities = { "Rare", "UltraRare", "Legendary" },
    },
})

LoadoutPools.RegisterPool("medical.makeshift", {
    kind = "medical",
    entries = {
        { type = "Base.RippedSheets", weight = 7, stack = 2, preferredContainer = "bag" },
        { type = "Base.Bandage", weight = 3, stack = 1, preferredContainer = "bag" },
    },
})

LoadoutPools.RegisterPool("medical.field", {
    kind = "medical",
    entries = {
        { type = "Base.Bandage", weight = 5, stack = 3, preferredContainer = "bag" },
        { type = "Base.AlcoholBandage", weight = 4, stack = 2, preferredContainer = "bag" },
        { type = "Base.Disinfectant", weight = 3, stack = 1, preferredContainer = "bag" },
        { type = "Base.Pills", weight = 3, stack = 1, preferredContainer = "bag" },
        { type = "Base.SutureNeedle", weight = 2, stack = 1, preferredContainer = "bag" },
    },
    marketSense = {
        category = "Medical",
        tag = "FirstAid",
        maxPrice = 95,
        excludeRarities = { "UltraRare", "Legendary" },
    },
})

return true
