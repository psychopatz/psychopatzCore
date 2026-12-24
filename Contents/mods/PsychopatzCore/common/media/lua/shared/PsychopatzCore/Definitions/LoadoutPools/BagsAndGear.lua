-- Self-registering bags, radio gear, and role pocket-flavor pools.
-- Never includes corpse-identity items (Base.IDcard / Base.Necklace_DogTag).

local LoadoutPools = require "PsychopatzCore/Actors/PsychopatzLoadoutPools"

LoadoutPools.RegisterPool("bag.civilian", {
    kind = "bag",
    entries = {
        { type = "Base.Bag_Schoolbag", weight = 6 },
        { type = "Base.Bag_DuffelBag", weight = 5 },
        { type = "Base.Bag_Satchel", weight = 4 },
        { type = "Base.Bag_NormalHikingBag", weight = 2 },
    },
    marketSense = {
        category = "Container",
        tag = "ContainerBag",
        maxPrice = 90,
        minCapacity = 10,
        excludeRarities = { "UltraRare", "Legendary" },
    },
})

LoadoutPools.RegisterPool("bag.work", {
    kind = "bag",
    entries = {
        { type = "Base.Bag_DuffelBag", weight = 6 },
        { type = "Base.Bag_Satchel", weight = 4 },
        { type = "Base.Bag_NormalHikingBag", weight = 4 },
    },
    marketSense = {
        category = "Container",
        tag = "ContainerBag",
        maxPrice = 110,
        minCapacity = 12,
        excludeRarities = { "UltraRare", "Legendary" },
    },
})

LoadoutPools.RegisterPool("bag.medical", {
    kind = "bag",
    entries = {
        { type = "Base.Bag_DoctorBag", weight = 6 },
        { type = "Base.Bag_Satchel", weight = 4 },
    },
})

LoadoutPools.RegisterPool("bag.tactical", {
    kind = "bag",
    entries = {
        { type = "Base.Bag_ALICEpack_Army", weight = 4 },
        { type = "Base.Bag_ALICEpack", weight = 5 },
        { type = "Base.Bag_BigHikingBag", weight = 4 },
        { type = "Base.Bag_DuffelBag", weight = 3 },
    },
    marketSense = {
        category = "Container",
        tag = "ContainerBag",
        maxPrice = 180,
        minCapacity = 16,
        excludeRarities = { "Legendary" },
    },
})

LoadoutPools.RegisterPool("gear.radio", {
    kind = "gear",
    entries = {
        { type = "Base.WalkieTalkie2", weight = 6, attachedSlot = "Walkie Belt Right" },
        { type = "Base.WalkieTalkie3", weight = 3, attachedSlot = "Walkie Belt Right" },
    },
})

LoadoutPools.RegisterPool("pocket.civilian", {
    kind = "pocket",
    entries = {
        { type = "Base.WristWatch_Left_ClassicBlack", weight = 4, wornSlot = "LeftWrist", onlyIfSlotEmpty = true },
        { type = "Base.HandTorch", weight = 4, preferredContainer = "bag" },
        { type = "Base.Matches", weight = 3, preferredContainer = "bag" },
        { type = "Base.Pen", weight = 2, preferredContainer = "bag" },
        { type = "Base.Tissue", weight = 2, preferredContainer = "bag" },
    },
})

LoadoutPools.RegisterPool("pocket.combat", {
    kind = "pocket",
    entries = {
        { type = "Base.HandTorch", weight = 5, preferredContainer = "bag" },
        { type = "Base.WristWatch_Left_DigitalBlack", weight = 4, wornSlot = "LeftWrist", onlyIfSlotEmpty = true },
        { type = "Base.Lighter", weight = 3, preferredContainer = "bag" },
        { type = "Base.Belt2", weight = 3, wornSlot = "Belt", onlyIfSlotEmpty = true },
    },
})

LoadoutPools.RegisterPool("pocket.medical", {
    kind = "pocket",
    entries = {
        { type = "Base.Tweezers", weight = 5, preferredContainer = "bag" },
        { type = "Base.SutureNeedle", weight = 4, preferredContainer = "bag" },
        { type = "Base.CottonBalls", weight = 3, preferredContainer = "bag" },
    },
})

LoadoutPools.RegisterPool("pocket.mechanic", {
    kind = "pocket",
    entries = {
        { type = "Base.Screwdriver", weight = 5, preferredContainer = "bag" },
        { type = "Base.DuctTape", weight = 4, preferredContainer = "bag" },
        { type = "Base.Torch", weight = 3, preferredContainer = "bag" },
    },
})

LoadoutPools.RegisterPool("pocket.fire", {
    kind = "pocket",
    entries = {
        { type = "Base.Lighter", weight = 6, preferredContainer = "bag" },
        { type = "Base.Matches", weight = 4, preferredContainer = "bag" },
    },
})

return true
