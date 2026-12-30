local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"

LexiconRegistry.RegisterDomain("roles_and_relations", { owner = "PsychopatzCore", whenKeys = { "roleConcept", "relationKind" }, forms = { "noun", "phrase" }, kinds = { "leader", "medic", "trader", "guard", "hostile", "kin", "ally", "skill" }, severities = { "mild", "moderate", "severe" } })

local ENTRIES = {
    { canonical = "animal_care", form = "phrase", kind = "skill", severity = "mild", aliases = { "animal care", "animal husbandry", "animal_care", "livestock care", "milking cows", "rancher", "shearing sheep" } },
    { canonical = "blacksmithing", form = "noun", kind = "skill", severity = "mild", aliases = { "anvil work", "blacksmith", "blacksmithing", "forging", "metal forging", "smithy" } },
    { canonical = "brother", form = "noun", kind = "kin", severity = "mild", aliases = { "bro", "brother" } },
    { canonical = "buddy", form = "noun", kind = "ally", severity = "mild", aliases = { "buddy", "campmate", "crew", "mate", "pal", "squad" } },
    { canonical = "butchering", form = "noun", kind = "skill", severity = "mild", aliases = { "butcher", "butchering", "field dress", "skinning game" } },
    { canonical = "caravan_guard", form = "phrase", kind = "guard", severity = "moderate", aliases = { "caravan guard", "caravan_guard", "convoy guard", "escort guard" } },
    { canonical = "carpentry", form = "noun", kind = "skill", severity = "mild", aliases = { "barricading", "carpenter", "carpentry", "woodworking" } },
    { canonical = "carving", form = "noun", kind = "skill", severity = "mild", aliases = { "carve wood", "carving", "whittling", "wood carving" } },
    { canonical = "colonist", form = "noun", kind = "ally", severity = "mild", aliases = { "colonist", "colonists", "homesteader", "settler", "settlers" } },
    { canonical = "commander", form = "phrase", kind = "leader", severity = "moderate", aliases = { "commander", "lead guy", "lead woman", "leads this place", "running this place" } },
    { canonical = "father", form = "noun", kind = "kin", severity = "mild", aliases = { "dad", "father", "papa" } },
    { canonical = "first_aid", form = "phrase", kind = "skill", severity = "mild", aliases = { "field medicine", "first aid", "first_aid", "triage" } },
    { canonical = "foraging", form = "noun", kind = "skill", severity = "mild", aliases = { "forager", "foraging", "herb gathering", "herbalist", "scrounging" } },
    { canonical = "glassmaking", form = "noun", kind = "skill", severity = "mild", aliases = { "glassblowing", "glassmaker", "glassmaking", "smelt glass" } },
    { canonical = "guard", form = "noun", kind = "guard", severity = "moderate", aliases = { "guard", "guards", "lookout", "patrol", "sentries", "sentry", "watch", "watchman" } },
    { canonical = "gunsmith", form = "noun", kind = "guard", severity = "moderate", aliases = { "armorer", "gunsmith", "marksman", "sharpshooter" } },
    { canonical = "husband", form = "noun", kind = "kin", severity = "mild", aliases = { "husband" } },
    { canonical = "kid", form = "noun", kind = "kin", severity = "moderate", aliases = { "child", "children", "daughter", "kid", "kids", "son" } },
    { canonical = "knapping", form = "noun", kind = "skill", severity = "mild", aliases = { "flint knapping", "knap flint", "knapping", "stone knapping" } },
    { canonical = "leader", form = "noun", kind = "leader", severity = "moderate", aliases = { "boss", "captain", "chief", "in charge", "leader", "mayor", "shot caller" } },
    { canonical = "masonry", form = "noun", kind = "skill", severity = "mild", aliases = { "bricklaying", "masonry", "mortar work", "stonemason", "stonework" } },
    { canonical = "medic", form = "noun", kind = "medic", severity = "moderate", aliases = { "doc", "doctor", "healer", "medic", "nurse", "sawbones", "surgeon" } },
    { canonical = "metalworking", form = "noun", kind = "skill", severity = "mild", aliases = { "metalworking", "sheet metal", "welder", "welding" } },
    { canonical = "mother", form = "noun", kind = "kin", severity = "mild", aliases = { "mama", "mom", "mother" } },
    { canonical = "pottery", form = "noun", kind = "skill", severity = "mild", aliases = { "ceramics", "clay potter", "clay throwing", "kiln work", "pottery" } },
    { canonical = "raider", form = "noun", kind = "hostile", severity = "severe", aliases = { "bandit", "bandits", "looter", "looters", "marauder", "marauders", "raider", "raiders", "scav" } },
    { canonical = "scavenger", form = "noun", kind = "ally", severity = "mild", aliases = { "loot runner", "scavenger", "scavengers", "supply runner" } },
    { canonical = "scout", form = "noun", kind = "ally", severity = "mild", aliases = { "outrider", "pointman", "scout", "scouts" } },
    { canonical = "sister", form = "noun", kind = "kin", severity = "mild", aliases = { "sis", "sister" } },
    { canonical = "tailoring", form = "noun", kind = "skill", severity = "mild", aliases = { "patch clothes", "stitching clothes", "tailor", "tailoring" } },
    { canonical = "trader", form = "noun", kind = "trader", severity = "mild", aliases = { "dealer", "merchant", "quartermaster", "shopkeeper", "trader", "vendor" } },
    { canonical = "trapping", form = "noun", kind = "skill", severity = "mild", aliases = { "snare traps", "snaring", "trapper", "trapping" } },
    { canonical = "wife", form = "noun", kind = "kin", severity = "mild", aliases = { "partner", "spouse", "wife" } },
}

LexiconRegistry.RegisterPack("roles_and_relations", "EN", ENTRIES, { owner = "PsychopatzCore" })

return true
