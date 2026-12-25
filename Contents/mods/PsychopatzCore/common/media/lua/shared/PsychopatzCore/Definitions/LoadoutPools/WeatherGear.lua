-- Self-registering dynamic weather dressing pools consumed by
-- PsychopatzCore.Actors.WeatherDressing (shared by live NPCs & portraits).

local LoadoutPools = require "PsychopatzCore/Actors/PsychopatzLoadoutPools"

LoadoutPools.RegisterPool("weather.rain", {
    kind = "weather",
    entries = {
        { id = "poncho_green", weight = 4, items = { { type = "Base.PonchoGreen", wornSlot = "Jacket" } } },
        { id = "poncho_yellow", weight = 4, items = { { type = "Base.PonchoYellow", wornSlot = "Jacket" } } },
        { id = "coat_army", weight = 3, items = { { type = "Base.Jacket_CoatArmy", wornSlot = "Jacket" } } },
    },
    marketSense = {
        category = "Clothing",
        tag = "Theme.Rain",
        minWaterResistance = 0.50,
        maxPrice = 120,
        excludeRarities = { "UltraRare" },
    },
})

LoadoutPools.RegisterPool("weather.rain.tactical", {
    kind = "weather",
    entries = {
        { id = "poncho_green", weight = 5, items = { { type = "Base.PonchoGreen", wornSlot = "Jacket" } } },
        { id = "coat_army", weight = 5, items = { { type = "Base.Jacket_CoatArmy", wornSlot = "Jacket" } } },
    },
    marketSense = {
        category = "Clothing",
        tag = "Theme.Rain",
        minWaterResistance = 0.50,
        maxPrice = 160,
        excludeRarities = { "UltraRare" },
    },
})

LoadoutPools.RegisterPool("weather.cold", {
    kind = "weather",
    entries = {
        {
            id = "padded_beany",
            weight = 5,
            items = {
                { type = "Base.Jacket_Padded", wornSlot = "Jacket" },
                { type = "Base.Hat_Beany", wornSlot = "Hat" },
                { type = "Base.Gloves_LeatherGloves", wornSlot = "Hands" },
            },
        },
        {
            id = "padded_winterhat",
            weight = 5,
            items = {
                { type = "Base.Jacket_PaddedDOWN", wornSlot = "Jacket" },
                { type = "Base.Hat_WinterHat", wornSlot = "Hat" },
                { type = "Base.Scarf_White", wornSlot = "Scarf" },
            },
        },
    },
    marketSense = {
        category = "Clothing",
        tag = "Theme.Winter",
        minInsulation = 0.55,
        maxPrice = 140,
        excludeRarities = { "UltraRare" },
    },
})

LoadoutPools.RegisterPool("weather.cold.tactical", {
    kind = "weather",
    entries = {
        {
            id = "tactical_winter",
            weight = 6,
            items = {
                { type = "Base.Jacket_PaddedDOWN", wornSlot = "Jacket" },
                { type = "Base.Hat_BalaclavaFace", wornSlot = "Hat" },
                { type = "Base.Gloves_LeatherGlovesBlack", wornSlot = "Hands" },
            },
        },
        {
            id = "army_winter",
            weight = 4,
            items = {
                { type = "Base.Jacket_ArmyCamoGreen", wornSlot = "Jacket" },
                { type = "Base.Hat_Beany", wornSlot = "Hat" },
                { type = "Base.Gloves_LeatherGloves", wornSlot = "Hands" },
            },
        },
    },
    marketSense = {
        category = "Clothing",
        tag = "Theme.Winter",
        minInsulation = 0.55,
        maxPrice = 180,
        excludeRarities = { "UltraRare" },
    },
})

-- Looters and combat guards automatically dress in tactical rain/cold gear.
LoadoutPools.RegisterOverride("core.weather.looter_tactical", {
    priority = 20,
    scope = { factionType = "looter" },
    weather = {
        rainPool = "weather.rain.tactical",
        coldPool = "weather.cold.tactical",
    },
})

LoadoutPools.RegisterOverride("core.weather.guard_tactical", {
    priority = 25,
    scope = { factionRole = "guard" },
    weather = {
        rainPool = "weather.rain.tactical",
        coldPool = "weather.cold.tactical",
    },
})

return true
