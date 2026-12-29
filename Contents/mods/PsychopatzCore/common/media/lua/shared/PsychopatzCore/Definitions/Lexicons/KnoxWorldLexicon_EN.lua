local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"

LexiconRegistry.RegisterDomain("knox_world", { owner = "PsychopatzCore", whenKeys = { "knoxPlace", "knoxEvent" }, forms = { "noun", "phrase" }, kinds = { "town", "event", "hazard", "landmark" }, severities = { "mild", "moderate", "severe" } })

local ENTRIES = {
    { canonical = "blackout", form = "phrase", kind = "event", severity = "moderate", aliases = { "blackout", "grid died", "lights went out", "power out", "power shutoff" } },
    { canonical = "chopper", form = "noun", kind = "event", severity = "severe", aliases = { "chopper", "gunship", "heli", "helicopter" } },
    { canonical = "horde", form = "noun", kind = "hazard", severity = "severe", aliases = { "herd", "horde", "pack of dead", "swarm" } },
    { canonical = "louisville", form = "noun", kind = "town", severity = "moderate", aliases = { "louisville", "the city" } },
    { canonical = "march ridge", form = "phrase", kind = "town", severity = "mild", aliases = { "march ridge" } },
    { canonical = "muldraugh", form = "noun", kind = "town", severity = "mild", aliases = { "muld", "muldraugh" } },
    { canonical = "ohio river", form = "phrase", kind = "landmark", severity = "mild", aliases = { "dixie highway", "highway 31w", "ohio river", "the bridge" } },
    { canonical = "riverside", form = "noun", kind = "town", severity = "mild", aliases = { "riverside" } },
    { canonical = "roadblock", form = "noun", kind = "hazard", severity = "severe", aliases = { "barricade", "checkpoint", "exclusion zone", "quarantine", "roadblock" } },
    { canonical = "rosewood", form = "noun", kind = "town", severity = "mild", aliases = { "rosewood" } },
    { canonical = "sirens", form = "noun", kind = "event", severity = "moderate", aliases = { "air raid", "alarm bell", "sirens" } },
    { canonical = "spiffo", form = "noun", kind = "landmark", severity = "mild", aliases = { "spiffo", "spiffo's", "spiffos" } },
    { canonical = "water shutoff", form = "phrase", kind = "event", severity = "moderate", aliases = { "dry taps", "pipes dry", "water died", "water out", "water shutoff" } },
    { canonical = "west point", form = "phrase", kind = "town", severity = "mild", aliases = { "west point", "westpoint" } },
}

LexiconRegistry.RegisterPack("knox_world", "EN", ENTRIES, { owner = "PsychopatzCore" })

return true
