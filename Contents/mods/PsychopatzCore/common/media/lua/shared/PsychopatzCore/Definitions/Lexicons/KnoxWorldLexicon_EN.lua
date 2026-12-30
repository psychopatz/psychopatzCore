local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"

LexiconRegistry.RegisterDomain("knox_world", { owner = "PsychopatzCore", whenKeys = { "knoxPlace", "knoxEvent" }, forms = { "noun", "phrase" }, kinds = { "town", "event", "hazard", "landmark", "room" }, severities = { "mild", "moderate", "severe" } })

local ENTRIES = {
    { canonical = "blackout", form = "phrase", kind = "event", severity = "moderate", aliases = { "blackout", "grid died", "lights went out", "power out", "power shutoff" } },
    { canonical = "brandenburg", form = "noun", kind = "town", severity = "mild", aliases = { "brandenburg", "brandenburg riverfront" } },
    { canonical = "chopper", form = "noun", kind = "event", severity = "severe", aliases = { "chopper", "gunship", "heli", "helicopter" } },
    { canonical = "cold snap", form = "phrase", kind = "event", severity = "moderate", aliases = { "cold snap", "dead of winter", "heavy fog", "tropical storm" } },
    { canonical = "cortman medical", form = "phrase", kind = "landmark", severity = "mild", aliases = { "cortman clinic", "cortman medical" } },
    { canonical = "dixie trailer park", form = "phrase", kind = "town", severity = "mild", aliases = { "dixie mobile park", "dixie trailer park" } },
    { canonical = "echo creek", form = "phrase", kind = "town", severity = "mild", aliases = { "echo creek" } },
    { canonical = "ekron", form = "noun", kind = "town", severity = "mild", aliases = { "ekron", "ekron junction", "ekron town" } },
    { canonical = "fallas lake", form = "phrase", kind = "town", severity = "mild", aliases = { "doe valley", "fallas lake" } },
    { canonical = "farmhouse", form = "noun", kind = "room", severity = "mild", aliases = { "chicken coop", "farmhouse", "livestock barn" } },
    { canonical = "fire station", form = "phrase", kind = "room", severity = "mild", aliases = { "fire station", "firehouse" } },
    { canonical = "forge room", form = "phrase", kind = "room", severity = "mild", aliases = { "blacksmith forge", "forge room", "kiln room", "metalworking shop" } },
    { canonical = "fort knox", form = "phrase", kind = "landmark", severity = "severe", aliases = { "fort knox", "knox military base" } },
    { canonical = "fossoil", form = "noun", kind = "landmark", severity = "mild", aliases = { "fossoil", "gas 2 go" } },
    { canonical = "gigamart", form = "noun", kind = "landmark", severity = "mild", aliases = { "giga mart", "gigamart" } },
    { canonical = "gun store", form = "phrase", kind = "room", severity = "moderate", aliases = { "armory", "gun shop", "gun store" } },
    { canonical = "guns unlimited", form = "phrase", kind = "landmark", severity = "moderate", aliases = { "guns unlimited" } },
    { canonical = "hardware store", form = "phrase", kind = "room", severity = "mild", aliases = { "hardware store", "lumber yard", "tool shed" } },
    { canonical = "horde", form = "noun", kind = "hazard", severity = "severe", aliases = { "herd", "horde", "pack of dead", "swarm" } },
    { canonical = "irvington", form = "noun", kind = "town", severity = "mild", aliases = { "irvington", "irvington speedway" } },
    { canonical = "knox event", form = "phrase", kind = "event", severity = "severe", aliases = { "knox event", "knox infection", "knox virus" } },
    { canonical = "louisville", form = "noun", kind = "town", severity = "moderate", aliases = { "louisville", "the city" } },
    { canonical = "march ridge", form = "phrase", kind = "town", severity = "mild", aliases = { "march ridge" } },
    { canonical = "mccoy logging", form = "phrase", kind = "landmark", severity = "mild", aliases = { "mccoy logging", "mccoy lumber" } },
    { canonical = "muldraugh", form = "noun", kind = "town", severity = "mild", aliases = { "muld", "muldraugh" } },
    { canonical = "ohio river", form = "phrase", kind = "landmark", severity = "mild", aliases = { "dixie highway", "highway 31w", "ohio river", "the bridge" } },
    { canonical = "police station", form = "phrase", kind = "room", severity = "moderate", aliases = { "police station", "precinct", "sheriff station" } },
    { canonical = "riverside", form = "noun", kind = "town", severity = "mild", aliases = { "riverside" } },
    { canonical = "roadblock", form = "noun", kind = "hazard", severity = "severe", aliases = { "barricade", "checkpoint", "exclusion zone", "quarantine", "roadblock" } },
    { canonical = "root cellar", form = "phrase", kind = "room", severity = "mild", aliases = { "bomb shelter", "bunker", "root cellar", "storm cellar" } },
    { canonical = "rosewood", form = "noun", kind = "town", severity = "mild", aliases = { "rosewood" } },
    { canonical = "safehouse", form = "noun", kind = "room", severity = "mild", aliases = { "safe house", "safehouse", "watchtower" } },
    { canonical = "sirens", form = "noun", kind = "event", severity = "moderate", aliases = { "air raid", "alarm bell", "sirens" } },
    { canonical = "spiffo", form = "noun", kind = "landmark", severity = "mild", aliases = { "spiffo", "spiffo's", "spiffos" } },
    { canonical = "triple n", form = "phrase", kind = "event", severity = "mild", aliases = { "knox talk", "triple n", "triple-n", "wbln" } },
    { canonical = "valley station", form = "phrase", kind = "town", severity = "moderate", aliases = { "crossroads mall", "valley station" } },
    { canonical = "water shutoff", form = "phrase", kind = "event", severity = "moderate", aliases = { "dry taps", "pipes dry", "water died", "water out", "water shutoff" } },
    { canonical = "west point", form = "phrase", kind = "town", severity = "mild", aliases = { "west point", "westpoint" } },
}

LexiconRegistry.RegisterPack("knox_world", "EN", ENTRIES, { owner = "PsychopatzCore" })

return true
