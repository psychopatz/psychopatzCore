local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"

LexiconRegistry.RegisterDomain("items_and_gear", { owner = "PsychopatzCore", whenKeys = { "items_and_gearConcept" }, forms = { "noun", "phrase" }, kinds = { "item" }, severities = { "mild", "moderate", "severe" } })

local ENTRIES = {
    { canonical = "accessory", form = "noun", kind = "item", severity = "mild", aliases = { "accessories", "accessory", "jewellery", "jewelry" } },
    { canonical = "ammunition", form = "noun", kind = "item", severity = "mild", aliases = { "ammo", "ammunition", "bullet", "bullets", "rounds" } },
    { canonical = "bandage", form = "noun", kind = "item", severity = "mild", aliases = { "bandage", "bandages" } },
    { canonical = "battery", form = "noun", kind = "item", severity = "mild", aliases = { "batteries", "battery" } },
    { canonical = "building", form = "phrase", kind = "item", severity = "mild", aliases = { "building", "building items", "building supplies", "buildings" } },
    { canonical = "building_furniture", form = "phrase", kind = "item", severity = "mild", aliases = { "building_furniture", "furniture", "furniture items" } },
    { canonical = "carpentry_tool", form = "phrase", kind = "item", severity = "mild", aliases = { "carpentry tool", "carpentry tools", "carpentry_tool", "woodworking tool", "woodworking tools" } },
    { canonical = "clothing", form = "phrase", kind = "item", severity = "mild", aliases = { "clothes", "clothing", "clothing items" } },
    { canonical = "compost", form = "noun", kind = "item", severity = "mild", aliases = { "compost" } },
    { canonical = "container", form = "noun", kind = "item", severity = "mild", aliases = { "bag", "bags", "container", "containers" } },
    { canonical = "cooking_supply", form = "phrase", kind = "item", severity = "mild", aliases = { "cooking supplies", "cooking tools", "cooking utensils", "cooking_supply", "kitchen utensils" } },
    { canonical = "electronics", form = "phrase", kind = "item", severity = "mild", aliases = { "electronic items", "electronics" } },
    { canonical = "explosive", form = "noun", kind = "item", severity = "mild", aliases = { "explosive", "explosives", "grenade", "grenades" } },
    { canonical = "fertilizer", form = "noun", kind = "item", severity = "mild", aliases = { "fertilizer", "fertilizers" } },
    { canonical = "firearm", form = "noun", kind = "item", severity = "mild", aliases = { "firearm", "firearms", "gun", "guns" } },
    { canonical = "fishing_tool", form = "phrase", kind = "item", severity = "mild", aliases = { "fishing equipment", "fishing gear", "fishing tool", "fishing tools", "fishing_tool" } },
    { canonical = "flashlight", form = "noun", kind = "item", severity = "mild", aliases = { "flashlight", "flashlights" } },
    { canonical = "fuel", form = "noun", kind = "item", severity = "mild", aliases = { "fuel", "fuels", "gasoline", "petrol" } },
    { canonical = "gardening", form = "phrase", kind = "item", severity = "mild", aliases = { "garden supplies", "gardening", "gardening supplies" } },
    { canonical = "gardening_tool", form = "phrase", kind = "item", severity = "mild", aliases = { "garden tool", "garden tools", "gardening tool", "gardening tools", "gardening_tool" } },
    { canonical = "generator", form = "noun", kind = "item", severity = "mild", aliases = { "generator", "generators" } },
    { canonical = "handgun", form = "noun", kind = "item", severity = "mild", aliases = { "handgun", "handguns", "pistol", "pistols" } },
    { canonical = "liquid", form = "noun", kind = "item", severity = "mild", aliases = { "fluid", "fluids", "liquid", "liquids" } },
    { canonical = "literature", form = "noun", kind = "item", severity = "mild", aliases = { "book", "books", "literature", "magazine", "magazines" } },
    { canonical = "mechanics_tool", form = "phrase", kind = "item", severity = "mild", aliases = { "mechanic tool", "mechanic tools", "mechanics tool", "mechanics tools", "mechanics_tool" } },
    { canonical = "medicine", form = "phrase", kind = "item", severity = "mild", aliases = { "first aid", "medical supplies", "medicine", "medicines", "meds" } },
    { canonical = "melee_weapon", form = "phrase", kind = "item", severity = "mild", aliases = { "melee weapon", "melee weapons", "melee_weapon" } },
    { canonical = "memento", form = "noun", kind = "item", severity = "mild", aliases = { "keepsake", "keepsakes", "memento", "mementos", "souvenir", "souvenirs" } },
    { canonical = "metal", form = "noun", kind = "item", severity = "mild", aliases = { "metal", "metals" } },
    { canonical = "miscellaneous", form = "phrase", kind = "item", severity = "mild", aliases = { "misc", "misc items", "miscellaneous", "miscellaneous items" } },
    { canonical = "paper", form = "noun", kind = "item", severity = "mild", aliases = { "paper" } },
    { canonical = "protective_gear", form = "phrase", kind = "item", severity = "mild", aliases = { "armor", "armour", "helmet", "helmets", "protective equipment", "protective gear", "protective_gear" } },
    { canonical = "radio", form = "phrase", kind = "item", severity = "mild", aliases = { "radio", "radios", "walkie talkie" } },
    { canonical = "resource", form = "noun", kind = "item", severity = "mild", aliases = { "material", "materials", "resource", "resources" } },
    { canonical = "rifle", form = "noun", kind = "item", severity = "mild", aliases = { "rifle", "rifles" } },
    { canonical = "seed", form = "phrase", kind = "item", severity = "mild", aliases = { "seed", "seed packet", "seed packets", "seeds" } },
    { canonical = "shotgun", form = "noun", kind = "item", severity = "mild", aliases = { "shotgun", "shotguns" } },
    { canonical = "skill_book", form = "phrase", kind = "item", severity = "mild", aliases = { "skill book", "skill books", "skill_book" } },
    { canonical = "tool", form = "noun", kind = "item", severity = "mild", aliases = { "tool", "tools" } },
    { canonical = "weapon", form = "noun", kind = "item", severity = "mild", aliases = { "weapon", "weapons" } },
    { canonical = "weapon_part", form = "phrase", kind = "item", severity = "mild", aliases = { "gun part", "gun parts", "weapon part", "weapon parts", "weapon_part" } },
    { canonical = "wood", form = "noun", kind = "item", severity = "mild", aliases = { "lumber", "wood" } },
}

LexiconRegistry.RegisterPack("items_and_gear", "EN", ENTRIES, { owner = "PsychopatzCore" })

return true
