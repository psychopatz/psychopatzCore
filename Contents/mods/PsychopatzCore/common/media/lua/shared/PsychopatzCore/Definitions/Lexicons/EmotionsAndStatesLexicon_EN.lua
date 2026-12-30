local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"

LexiconRegistry.RegisterDomain("emotions_and_states", { owner = "PsychopatzCore", whenKeys = { "emotionConcept", "emotionFamily" }, forms = { "adj", "phrase" }, kinds = { "afraid", "angry", "sad", "tired", "positive", "suspicious", "defiant", "guilty" }, severities = { "mild", "moderate", "severe" } })

local ENTRIES = {
    { canonical = "angry", form = "adj", kind = "angry", severity = "mild", aliases = { "angry", "frustrated", "irritated", "mad", "upset" } },
    { canonical = "burnt out", form = "phrase", kind = "tired", severity = "moderate", aliases = { "burned out", "burnt out", "drained", "exhausted", "fried" } },
    { canonical = "dreading", form = "phrase", kind = "afraid", severity = "moderate", aliases = { "dreading", "filled with dread", "nerves shot", "on pins and needles" } },
    { canonical = "fed up", form = "phrase", kind = "angry", severity = "moderate", aliases = { "at my limit", "fed up", "had it up to here" } },
    { canonical = "freaked out", form = "phrase", kind = "afraid", severity = "moderate", aliases = { "freaked out", "freaking out", "losing it", "panicked", "panicking", "shaken up" } },
    { canonical = "grateful", form = "adj", kind = "positive", severity = "mild", aliases = { "grateful", "indebted to you", "owe you one", "thankful" } },
    { canonical = "guilty", form = "adj", kind = "guilty", severity = "moderate", aliases = { "ashamed", "blood on my hands", "guilty", "regretful", "remorseful" } },
    { canonical = "heartbroken", form = "adj", kind = "sad", severity = "severe", aliases = { "bereaved", "crestfallen", "crushed", "dejected", "desolate", "devastated", "grief-stricken", "gutted", "heartbroken", "torn up" } },
    { canonical = "homesick", form = "adj", kind = "sad", severity = "mild", aliases = { "homesick", "miss the old days", "missing home" } },
    { canonical = "hopeful", form = "adj", kind = "positive", severity = "mild", aliases = { "feeling better", "hanging in there", "hopeful", "optimistic" } },
    { canonical = "numb", form = "adj", kind = "sad", severity = "moderate", aliases = { "empty inside", "hollow", "numb" } },
    { canonical = "paranoid", form = "adj", kind = "suspicious", severity = "moderate", aliases = { "leery", "mistrustful", "paranoid", "shady", "sketchy", "suspicious", "wary" } },
    { canonical = "pissed", form = "adj", kind = "angry", severity = "moderate", aliases = { "enraged", "fuming", "incensed", "irate", "livid", "pissed", "pissed off", "seething", "steamed", "ticked off" } },
    { canonical = "proud", form = "phrase", kind = "positive", severity = "mild", aliases = { "held our own", "proud", "proud of us", "we pulled it off" } },
    { canonical = "relieved", form = "adj", kind = "positive", severity = "mild", aliases = { "huge relief", "reassured", "relieved", "thank god", "unburdened", "weight off" } },
    { canonical = "sad", form = "adj", kind = "sad", severity = "mild", aliases = { "depressed", "feeling blue", "feeling down", "lonely", "miserable", "sad" } },
    { canonical = "scared", form = "adj", kind = "afraid", severity = "mild", aliases = { "afraid", "anxious", "frightened", "scared", "stressed", "stressed out", "worried" } },
    { canonical = "sleep_deprived", form = "phrase", kind = "tired", severity = "moderate", aliases = { "barely awake", "dead on my feet", "need shut-eye", "sleep deprived", "sleep_deprived" } },
    { canonical = "spooked", form = "adj", kind = "afraid", severity = "mild", aliases = { "jumpy", "nervous", "on edge", "rattled", "skittish", "spooked" } },
    { canonical = "steadfast", form = "phrase", kind = "defiant", severity = "moderate", aliases = { "dug in deep", "holding the line", "stand our ground", "steadfast" } },
    { canonical = "stubborn", form = "phrase", kind = "defiant", severity = "moderate", aliases = { "not backing down", "over my dead body", "standing my ground", "stubborn", "won't break" } },
    { canonical = "terrified", form = "adj", kind = "afraid", severity = "severe", aliases = { "aghast", "horrified", "panic-stricken", "petrified", "scared stiff", "scared to death", "terrified" } },
    { canonical = "vengeful", form = "adj", kind = "angry", severity = "severe", aliases = { "make them pay", "out for blood", "vengeful" } },
    { canonical = "winded", form = "adj", kind = "tired", severity = "moderate", aliases = { "dog tired", "encumbered", "out of breath", "overencumbered", "winded", "worn out" } },
}

LexiconRegistry.RegisterPack("emotions_and_states", "EN", ENTRIES, { owner = "PsychopatzCore" })

return true
