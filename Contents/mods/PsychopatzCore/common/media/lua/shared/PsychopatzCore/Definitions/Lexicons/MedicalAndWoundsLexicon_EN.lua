local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"

LexiconRegistry.RegisterDomain("medical_and_wounds", { owner = "PsychopatzCore", whenKeys = { "medicalConcept", "medicalKind" }, forms = { "noun", "verb", "phrase" }, kinds = { "wound", "infection", "treatment", "medication" }, severities = { "mild", "moderate", "severe" } })

local ENTRIES = {
    { canonical = "bitten", form = "noun", kind = "infection", severity = "severe", aliases = { "bite", "bitten", "chewed", "got bit", "tooth mark" } },
    { canonical = "bleeding", form = "noun", kind = "wound", severity = "severe", aliases = { "bleed", "bleeding", "blood loss", "gushing", "hemorrhage", "hemorrhaging", "oozing", "seeping" } },
    { canonical = "burn", form = "noun", kind = "wound", severity = "moderate", aliases = { "burn", "burned", "burnt", "scald" } },
    { canonical = "disinfect", form = "verb", kind = "treatment", severity = "mild", aliases = { "alcohol wipe", "antiseptic", "clean the wound", "cleanse", "disinfect", "iodine", "sanitize", "sterilize" } },
    { canonical = "fracture", form = "noun", kind = "wound", severity = "severe", aliases = { "broken bone", "busted arm", "busted leg", "fracture", "sprain" } },
    { canonical = "laceration", form = "noun", kind = "wound", severity = "moderate", aliases = { "deep cut", "gash", "laceration", "puncture", "sliced open" } },
    { canonical = "painkillers", form = "noun", kind = "medication", severity = "mild", aliases = { "aspirin", "morphine", "painkiller", "painkillers", "pills", "tylenol" } },
    { canonical = "patch_up", form = "phrase", kind = "treatment", severity = "moderate", aliases = { "ace bandage", "band-aid", "compress", "dress the wound", "field dressing", "gauze", "patch me up", "patch up", "patch you up", "patch_up", "tourniquet" } },
    { canonical = "scratched", form = "noun", kind = "wound", severity = "mild", aliases = { "abrasion", "nicked", "scraped", "scratch", "scratched" } },
    { canonical = "splint", form = "noun", kind = "treatment", severity = "moderate", aliases = { "brace", "brace it", "cast", "set the bone", "splint" } },
    { canonical = "stitch", form = "noun", kind = "treatment", severity = "moderate", aliases = { "sew it up", "sew up", "stitch", "stitches", "suture" } },
}

LexiconRegistry.RegisterPack("medical_and_wounds", "EN", ENTRIES, { owner = "PsychopatzCore" })

return true
