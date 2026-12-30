local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"

LexiconRegistry.RegisterDomain("medical_and_wounds", { owner = "PsychopatzCore", whenKeys = { "medicalConcept", "medicalKind" }, forms = { "noun", "verb", "phrase" }, kinds = { "wound", "infection", "treatment", "medication" }, severities = { "mild", "moderate", "severe" } })

local ENTRIES = {
    { canonical = "antibiotics", form = "noun", kind = "medication", severity = "moderate", aliases = { "amoxicillin", "antibiotics", "penicillin" } },
    { canonical = "antidepressants", form = "noun", kind = "medication", severity = "mild", aliases = { "antidepressants", "sleeping pills", "sleeping tablets", "vitamins" } },
    { canonical = "beta_blockers", form = "phrase", kind = "medication", severity = "mild", aliases = { "beta blockers", "beta-blockers", "beta_blockers" } },
    { canonical = "bitten", form = "noun", kind = "infection", severity = "severe", aliases = { "bite", "bitten", "chewed", "got bit", "tooth mark" } },
    { canonical = "bleeding", form = "noun", kind = "wound", severity = "severe", aliases = { "bleed", "bleeding", "blood loss", "gushing", "hemorrhage", "hemorrhaging", "oozing", "seeping" } },
    { canonical = "burn", form = "noun", kind = "wound", severity = "moderate", aliases = { "blistered", "burn", "burned", "burnt", "scald" } },
    { canonical = "deep_wound", form = "phrase", kind = "wound", severity = "severe", aliases = { "deep cut", "deep laceration", "deep wound", "deep_wound", "split open", "wide gash" } },
    { canonical = "disinfect", form = "verb", kind = "treatment", severity = "mild", aliases = { "alcohol wipe", "alcohol wipes", "antiseptic", "clean the wound", "cleanse", "disinfect", "iodine", "sanitize", "sterilize" } },
    { canonical = "fever", form = "noun", kind = "infection", severity = "severe", aliases = { "burning up", "chills", "fever", "feverish", "knox fever" } },
    { canonical = "food_poisoning", form = "phrase", kind = "infection", severity = "moderate", aliases = { "food poisoning", "food_poisoning", "nauseous", "queasy", "stomach bug" } },
    { canonical = "fracture", form = "noun", kind = "wound", severity = "severe", aliases = { "broken arm", "broken bone", "broken leg", "busted arm", "busted leg", "fracture", "sprain" } },
    { canonical = "hypothermia", form = "noun", kind = "wound", severity = "severe", aliases = { "freezing to death", "frostbite", "hypothermia" } },
    { canonical = "laceration", form = "noun", kind = "wound", severity = "moderate", aliases = { "gash", "laceration", "puncture", "sliced open" } },
    { canonical = "lodged_bullet", form = "phrase", kind = "wound", severity = "severe", aliases = { "bullet in me", "bullet wound", "gunshot wound", "lodged bullet", "lodged_bullet", "shrapnel" } },
    { canonical = "lodged_glass", form = "phrase", kind = "wound", severity = "moderate", aliases = { "broken glass cut", "glass in my", "glass shard", "lodged glass", "lodged_glass" } },
    { canonical = "painkillers", form = "noun", kind = "medication", severity = "mild", aliases = { "aspirin", "morphine", "painkiller", "painkillers", "pills", "tylenol" } },
    { canonical = "patch_up", form = "phrase", kind = "treatment", severity = "moderate", aliases = { "ace bandage", "band-aid", "compress", "dress the wound", "field dressing", "gauze", "patch me up", "patch up", "patch you up", "patch_up", "tourniquet" } },
    { canonical = "poultice", form = "noun", kind = "treatment", severity = "mild", aliases = { "comfrey poultice", "lemongrass", "plantain poultice", "poultice", "wild garlic" } },
    { canonical = "scratched", form = "noun", kind = "wound", severity = "mild", aliases = { "abrasion", "nicked", "scraped", "scratch", "scratched" } },
    { canonical = "splint", form = "noun", kind = "treatment", severity = "moderate", aliases = { "brace", "brace it", "cast", "set the bone", "splint" } },
    { canonical = "sterile_bandage", form = "phrase", kind = "treatment", severity = "mild", aliases = { "clean rag", "ripped sheets", "sterile bandage", "sterile_bandage", "sterilized bandage", "sterilized rag" } },
    { canonical = "stitch", form = "noun", kind = "treatment", severity = "moderate", aliases = { "sew it up", "sew up", "stitch", "stitches", "suture" } },
    { canonical = "suture_needle", form = "phrase", kind = "treatment", severity = "moderate", aliases = { "needle and thread", "suture holder", "suture needle", "suture_needle" } },
    { canonical = "tweezers", form = "noun", kind = "treatment", severity = "moderate", aliases = { "pull the bullet", "pull the glass", "tweezers" } },
    { canonical = "wound_infection", form = "phrase", kind = "infection", severity = "severe", aliases = { "festering", "infected wound", "sepsis", "septic", "wound infection", "wound_infection" } },
}

LexiconRegistry.RegisterPack("medical_and_wounds", "EN", ENTRIES, { owner = "PsychopatzCore" })

return true
