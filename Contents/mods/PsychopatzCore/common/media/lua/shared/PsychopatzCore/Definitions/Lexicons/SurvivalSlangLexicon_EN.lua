local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"

LexiconRegistry.RegisterDomain("survival_slang", { owner = "PsychopatzCore", whenKeys = { "slangConcept", "slangSeverity" }, forms = { "noun", "adj", "phrase", "expletive" }, kinds = { "zombies", "injury", "fatigue", "food", "ammo", "cigarettes", "weather" }, severities = { "mild", "moderate", "severe" } })

local ENTRIES = {
    { canonical = "banged up", form = "phrase", kind = "injury", severity = "moderate", aliases = { "banged up", "banged-up" } },
    { canonical = "biters", form = "noun", kind = "zombies", severity = "severe", aliases = { "biter", "biters" } },
    { canonical = "bitter cold", form = "phrase", kind = "weather", severity = "severe", aliases = { "bitter cold", "ice cold" } },
    { canonical = "bleeding out", form = "phrase", kind = "injury", severity = "severe", aliases = { "bleeding out" } },
    { canonical = "brass", form = "noun", kind = "ammo", severity = "moderate", aliases = { "brass", "slugs" } },
    { canonical = "chewed up", form = "phrase", kind = "injury", severity = "severe", aliases = { "chewed up", "chewed-up" } },
    { canonical = "chow", form = "noun", kind = "food", severity = "mild", aliases = { "chow" } },
    { canonical = "cigs", form = "noun", kind = "cigarettes", severity = "mild", aliases = { "cig", "ciggies", "cigs" } },
    { canonical = "dead tired", form = "phrase", kind = "fatigue", severity = "mild", aliases = { "dead tired", "dog tired" } },
    { canonical = "deadheads", form = "noun", kind = "zombies", severity = "moderate", aliases = { "deadhead", "deadheads" } },
    { canonical = "dry on ammo", form = "phrase", kind = "ammo", severity = "severe", aliases = { "dry on ammo", "out of lead" } },
    { canonical = "freezing", form = "adj", kind = "weather", severity = "severe", aliases = { "bone cold", "freezing", "frigid", "frosty", "frozen solid", "numbing" } },
    { canonical = "grub", form = "noun", kind = "food", severity = "mild", aliases = { "grub" } },
    { canonical = "hollowpoints", form = "noun", kind = "ammo", severity = "moderate", aliases = { "hollowpoints", "rounds" } },
    { canonical = "laid up", form = "phrase", kind = "injury", severity = "moderate", aliases = { "laid up" } },
    { canonical = "patched up", form = "phrase", kind = "injury", severity = "mild", aliases = { "patched up", "patched-up" } },
    { canonical = "pooped", form = "adj", kind = "fatigue", severity = "mild", aliases = { "bushed", "pooped", "zonked" } },
    { canonical = "pouring", form = "adj", kind = "weather", severity = "moderate", aliases = { "cloudburst", "downpour", "pouring", "pouring rain" } },
    { canonical = "rations", form = "noun", kind = "food", severity = "mild", aliases = { "c ration", "k ration", "provisions", "rations", "vittles" } },
    { canonical = "rotters", form = "noun", kind = "zombies", severity = "moderate", aliases = { "rotter", "rotters" } },
    { canonical = "running on fumes", form = "phrase", kind = "fatigue", severity = "severe", aliases = { "on fumes", "running on fumes" } },
    { canonical = "shamblers", form = "noun", kind = "zombies", severity = "mild", aliases = { "shambler", "shamblers" } },
    { canonical = "shells", form = "noun", kind = "ammo", severity = "moderate", aliases = { "buckshot", "shells" } },
    { canonical = "smokes", form = "noun", kind = "cigarettes", severity = "mild", aliases = { "smokes" } },
    { canonical = "soaked", form = "adj", kind = "weather", severity = "moderate", aliases = { "drenched", "soaked", "soaking wet", "sodden", "soggy", "waterlogged" } },
    { canonical = "starving", form = "adj", kind = "food", severity = "severe", aliases = { "emaciated", "famished", "ravenous", "starving" } },
    { canonical = "sweltering", form = "adj", kind = "weather", severity = "mild", aliases = { "roasting", "sweltering" } },
    { canonical = "walkers", form = "noun", kind = "zombies", severity = "moderate", aliases = { "walker", "walkers" } },
    { canonical = "wiped out", form = "phrase", kind = "fatigue", severity = "moderate", aliases = { "all in", "fatigued", "weary", "wiped out", "wiped-out" } },
    { canonical = "zeds", form = "noun", kind = "zombies", severity = "moderate", aliases = { "zed", "zeds" } },
}

LexiconRegistry.RegisterPack("survival_slang", "EN", ENTRIES, { owner = "PsychopatzCore" })

return true
