local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"

LexiconRegistry.RegisterDomain("consumables_and_food", { owner = "PsychopatzCore", whenKeys = { "consumables_and_foodConcept" }, forms = { "noun", "phrase" }, kinds = { "consumable" }, severities = { "mild", "moderate", "severe" } })

local ENTRIES = {
    { canonical = "baking_supply", form = "phrase", kind = "consumable", severity = "mild", aliases = { "baked goods", "baking ingredients", "baking supplies", "baking_supply" } },
    { canonical = "beer", form = "noun", kind = "consumable", severity = "mild", aliases = { "beer", "beers" } },
    { canonical = "beverage", form = "phrase", kind = "consumable", severity = "mild", aliases = { "beverage", "beverages", "drinks", "something to drink" } },
    { canonical = "candy", form = "noun", kind = "consumable", severity = "mild", aliases = { "candies", "candy", "sweets" } },
    { canonical = "cheese", form = "noun", kind = "consumable", severity = "mild", aliases = { "cheese", "cheeses" } },
    { canonical = "coffee", form = "phrase", kind = "consumable", severity = "mild", aliases = { "coffee", "coffee beans" } },
    { canonical = "egg", form = "noun", kind = "consumable", severity = "mild", aliases = { "egg", "eggs" } },
    { canonical = "food", form = "phrase", kind = "consumable", severity = "mild", aliases = { "food", "food stuff", "food stuffs", "foods", "foodstuff", "foodstuffs", "meal", "rations", "something to eat" } },
    { canonical = "fruit", form = "noun", kind = "consumable", severity = "mild", aliases = { "fruit", "fruits" } },
    { canonical = "herb", form = "noun", kind = "consumable", severity = "mild", aliases = { "herb", "herbs" } },
    { canonical = "juice", form = "noun", kind = "consumable", severity = "mild", aliases = { "juice", "juices" } },
    { canonical = "meat", form = "noun", kind = "consumable", severity = "mild", aliases = { "meat", "meats" } },
    { canonical = "milk", form = "noun", kind = "consumable", severity = "mild", aliases = { "milk" } },
    { canonical = "mushroom", form = "noun", kind = "consumable", severity = "mild", aliases = { "mushroom", "mushrooms" } },
    { canonical = "nut", form = "noun", kind = "consumable", severity = "mild", aliases = { "nut", "nuts" } },
    { canonical = "pet_food", form = "phrase", kind = "consumable", severity = "mild", aliases = { "animal food", "pet food", "pet_food" } },
    { canonical = "preserved_food", form = "phrase", kind = "consumable", severity = "mild", aliases = { "canned food", "canned goods", "preserved food", "preserved_food" } },
    { canonical = "seafood", form = "phrase", kind = "consumable", severity = "mild", aliases = { "fish", "sea foods", "seafood", "seafood stuff", "seafood stuffs", "seafoods", "shellfish" } },
    { canonical = "smoking_supply", form = "phrase", kind = "consumable", severity = "mild", aliases = { "cigarette", "cigarettes", "smoking supplies", "smoking_supply", "tobacco" } },
    { canonical = "snack", form = "noun", kind = "consumable", severity = "mild", aliases = { "snack", "snacks" } },
    { canonical = "soda", form = "phrase", kind = "consumable", severity = "mild", aliases = { "soda", "sodas", "soft drink", "soft drinks" } },
    { canonical = "spice", form = "noun", kind = "consumable", severity = "mild", aliases = { "seasoning", "spice", "spices" } },
    { canonical = "tea", form = "phrase", kind = "consumable", severity = "mild", aliases = { "tea", "tea leaves" } },
    { canonical = "vegetable", form = "noun", kind = "consumable", severity = "mild", aliases = { "vegetable", "vegetables", "veggies" } },
    { canonical = "water", form = "phrase", kind = "consumable", severity = "mild", aliases = { "drinking water", "water" } },
    { canonical = "wine", form = "noun", kind = "consumable", severity = "mild", aliases = { "wine", "wines" } },
}

LexiconRegistry.RegisterPack("consumables_and_food", "EN", ENTRIES, { owner = "PsychopatzCore" })

return true
