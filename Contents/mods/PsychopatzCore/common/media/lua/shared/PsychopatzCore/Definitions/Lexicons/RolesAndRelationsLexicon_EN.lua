local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"

LexiconRegistry.RegisterDomain("roles_and_relations", { owner = "PsychopatzCore", whenKeys = { "roleConcept", "relationKind" }, forms = { "noun", "phrase" }, kinds = { "leader", "medic", "trader", "guard", "hostile", "kin", "ally" }, severities = { "mild", "moderate", "severe" } })

local ENTRIES = {
    { canonical = "brother", form = "noun", kind = "kin", severity = "mild", aliases = { "bro", "brother" } },
    { canonical = "buddy", form = "noun", kind = "ally", severity = "mild", aliases = { "buddy", "campmate", "crew", "mate", "pal", "squad" } },
    { canonical = "commander", form = "phrase", kind = "leader", severity = "moderate", aliases = { "commander", "lead guy", "lead woman", "leads this place", "running this place" } },
    { canonical = "father", form = "noun", kind = "kin", severity = "mild", aliases = { "dad", "father", "papa" } },
    { canonical = "guard", form = "noun", kind = "guard", severity = "moderate", aliases = { "guard", "guards", "lookout", "patrol", "sentries", "sentry", "watch", "watchman" } },
    { canonical = "husband", form = "noun", kind = "kin", severity = "mild", aliases = { "husband" } },
    { canonical = "kid", form = "noun", kind = "kin", severity = "moderate", aliases = { "child", "children", "daughter", "kid", "kids", "son" } },
    { canonical = "leader", form = "noun", kind = "leader", severity = "moderate", aliases = { "boss", "captain", "chief", "in charge", "leader", "mayor", "shot caller" } },
    { canonical = "medic", form = "noun", kind = "medic", severity = "moderate", aliases = { "doc", "doctor", "healer", "medic", "nurse", "sawbones", "surgeon" } },
    { canonical = "mother", form = "noun", kind = "kin", severity = "mild", aliases = { "mama", "mom", "mother" } },
    { canonical = "raider", form = "noun", kind = "hostile", severity = "severe", aliases = { "bandit", "bandits", "looter", "looters", "marauder", "marauders", "raider", "raiders", "scav" } },
    { canonical = "sister", form = "noun", kind = "kin", severity = "mild", aliases = { "sis", "sister" } },
    { canonical = "trader", form = "noun", kind = "trader", severity = "mild", aliases = { "dealer", "merchant", "quartermaster", "shopkeeper", "trader", "vendor" } },
    { canonical = "wife", form = "noun", kind = "kin", severity = "mild", aliases = { "partner", "spouse", "wife" } },
}

LexiconRegistry.RegisterPack("roles_and_relations", "EN", ENTRIES, { owner = "PsychopatzCore" })

return true
