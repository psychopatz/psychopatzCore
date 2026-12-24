-- Self-registering food and hydration loadout pools.

local LoadoutPools = require "PsychopatzCore/Actors/PsychopatzLoadoutPools"

LoadoutPools.RegisterPool("food.snack", {
    kind = "food",
    entries = {
        { type = "Base.Crisps", weight = 5, preferredContainer = "bag" },
        { type = "Base.Crisps2", weight = 4, preferredContainer = "bag" },
        { type = "Base.GranolaBar", weight = 5, preferredContainer = "bag" },
        { type = "Base.BeefJerky", weight = 3, preferredContainer = "bag" },
        { type = "Base.Peanuts", weight = 4, preferredContainer = "bag" },
        { type = "Base.Chocolate", weight = 3, preferredContainer = "bag" },
    },
    marketSense = {
        category = "Food",
        tag = "FoodNonPerishable",
        maxPrice = 25,
        excludeRarities = { "Rare", "UltraRare", "Legendary" },
    },
})

LoadoutPools.RegisterPool("food.canned", {
    kind = "food",
    entries = {
        { type = "Base.TinnedBeans", weight = 5, preferredContainer = "bag" },
        { type = "Base.TinnedSoup", weight = 5, preferredContainer = "bag" },
        { type = "Base.CannedCorn", weight = 4, preferredContainer = "bag" },
        { type = "Base.CannedPeas", weight = 4, preferredContainer = "bag" },
        { type = "Base.CannedChili", weight = 4, preferredContainer = "bag" },
        { type = "Base.TunaTin", weight = 3, preferredContainer = "bag" },
        { type = "Base.CannedSardines", weight = 3, preferredContainer = "bag" },
    },
    marketSense = {
        category = "Food",
        tag = "FoodNonPerishableCanned",
        maxPrice = 35,
        excludeRarities = { "Rare", "UltraRare", "Legendary" },
    },
})

LoadoutPools.RegisterPool("food.fresh", {
    kind = "food",
    entries = {
        { type = "Base.Cabbage", weight = 4, preferredContainer = "bag" },
        { type = "Base.Carrots", weight = 4, preferredContainer = "bag" },
        { type = "Base.Potato", weight = 4, preferredContainer = "bag" },
        { type = "Base.Apple", weight = 3, preferredContainer = "bag" },
    },
})

LoadoutPools.RegisterPool("water.bottle", {
    kind = "water",
    entries = {
        { type = "Base.WaterBottle", weight = 7, preferredContainer = "bag" },
        { type = "Base.WaterPopBottle", weight = 3, preferredContainer = "bag" },
    },
})

return true
