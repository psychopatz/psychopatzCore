local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"

LexiconRegistry.RegisterDomain("time_and_schedule", { owner = "PsychopatzCore", whenKeys = { "time_and_scheduleConcept" }, forms = { "noun", "verb", "phrase" }, kinds = { "temporal_anchor", "departure_verb", "politeness_marker", "eviction_marker" }, severities = { "mild", "moderate", "severe" } })

local ENTRIES = {
    { canonical = "before_dark", form = "phrase", kind = "temporal_anchor", severity = "mild", aliases = { "before dark", "before dusk", "before nightfall", "before sundown", "before_dark", "by sundown" } },
    { canonical = "eviction_imperative", form = "phrase", kind = "eviction_marker", severity = "moderate", aliases = { "clear out of here", "eviction_imperative", "get off my property", "get out of my base", "get out of my house", "you need to leave" } },
    { canonical = "head_out_schedule", form = "phrase", kind = "departure_verb", severity = "mild", aliases = { "head_out_schedule", "heading out soon", "hitting the road", "moving on", "pulling out" } },
    { canonical = "pack_up", form = "phrase", kind = "departure_verb", severity = "mild", aliases = { "break camp", "breaking camp", "pack up", "pack_up", "packing up", "rolling out", "saddling up" } },
    { canonical = "polite_release", form = "phrase", kind = "politeness_marker", severity = "mild", aliases = { "all set", "call off the meet", "cancel the rendezvous", "free to go", "polite_release", "safe travels" } },
    { canonical = "short_window", form = "phrase", kind = "temporal_anchor", severity = "mild", aliases = { "a bit longer", "a little longer", "any minute now", "extra hour", "fifteen minutes", "half an hour", "short_window" } },
    { canonical = "till_morning", form = "phrase", kind = "temporal_anchor", severity = "mild", aliases = { "till first light", "till morning", "till sunrise", "till_morning", "until dawn", "until morning" } },
}

LexiconRegistry.RegisterPack("time_and_schedule", "EN", ENTRIES, { owner = "PsychopatzCore" })

return true
