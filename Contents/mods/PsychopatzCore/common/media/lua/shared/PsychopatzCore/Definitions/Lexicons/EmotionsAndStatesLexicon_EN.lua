local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"

LexiconRegistry.RegisterDomain("emotions_and_states", { owner = "PsychopatzCore", whenKeys = { "emotionConcept", "emotionFamily" }, forms = { "adj", "phrase" }, kinds = { "afraid", "angry", "sad", "tired", "positive", "suspicious" }, severities = { "mild", "moderate", "severe" } })

local ENTRIES = {
    { canonical = "angry", form = "adj", kind = "angry", severity = "mild", aliases = { "angry", "frustrated", "irritated", "mad", "upset" } },
    { canonical = "burnt out", form = "phrase", kind = "tired", severity = "moderate", aliases = { "burned out", "burnt out", "drained", "exhausted", "fried" } },
    { canonical = "fed up", form = "phrase", kind = "angry", severity = "moderate", aliases = { "at my limit", "fed up", "had it up to here" } },
    { canonical = "freaked out", form = "phrase", kind = "afraid", severity = "moderate", aliases = { "freaked out", "freaking out", "losing it", "panicked", "panicking", "shaken up" } },
    { canonical = "heartbroken", form = "adj", kind = "sad", severity = "severe", aliases = { "bereaved", "crestfallen", "crushed", "dejected", "desolate", "devastated", "grief-stricken", "gutted", "heartbroken", "torn up" } },
    { canonical = "homesick", form = "adj", kind = "sad", severity = "mild", aliases = { "homesick", "miss the old days", "missing home" } },
    { canonical = "hopeful", form = "adj", kind = "positive", severity = "mild", aliases = { "feeling better", "hanging in there", "hopeful", "optimistic" } },
    { canonical = "numb", form = "adj", kind = "sad", severity = "moderate", aliases = { "empty inside", "hollow", "numb" } },
    { canonical = "paranoid", form = "adj", kind = "suspicious", severity = "moderate", aliases = { "leery", "mistrustful", "paranoid", "shady", "sketchy", "suspicious", "wary" } },
    { canonical = "pissed", form = "adj", kind = "angry", severity = "moderate", aliases = { "enraged", "fuming", "incensed", "irate", "livid", "pissed", "pissed off", "seething", "steamed", "ticked off" } },
    { canonical = "relieved", form = "adj", kind = "positive", severity = "mild", aliases = { "huge relief", "reassured", "relieved", "thank god", "unburdened", "weight off" } },
    { canonical = "sad", form = "adj", kind = "sad", severity = "mild", aliases = { "depressed", "feeling blue", "feeling down", "lonely", "miserable", "sad" } },
    { canonical = "scared", form = "adj", kind = "afraid", severity = "mild", aliases = { "afraid", "anxious", "frightened", "scared", "stressed", "stressed out", "worried" } },
    { canonical = "spooked", form = "adj", kind = "afraid", severity = "mild", aliases = { "jumpy", "nervous", "on edge", "rattled", "skittish", "spooked" } },
    { canonical = "terrified", form = "adj", kind = "afraid", severity = "severe", aliases = { "aghast", "horrified", "panic-stricken", "petrified", "scared stiff", "scared to death", "terrified" } },
}

LexiconRegistry.RegisterPack("emotions_and_states", "EN", ENTRIES, { owner = "PsychopatzCore" })

return true
