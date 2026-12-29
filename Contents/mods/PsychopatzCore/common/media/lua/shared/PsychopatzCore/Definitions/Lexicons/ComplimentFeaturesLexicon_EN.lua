local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"

LexiconRegistry.RegisterDomain("compliment_features", { owner = "PsychopatzCore", whenKeys = { "complimentKind", "complimentTerm" }, forms = { "noun", "adj", "phrase" }, kinds = { "gear", "skill", "character", "appearance" }, severities = { "mild", "moderate", "severe" } })

local ENTRIES = {
    { canonical = "brave", form = "adj", kind = "character", severity = "moderate", aliases = { "brave", "fearless", "gutsy", "tough as nails" } },
    { canonical = "coat", form = "phrase", kind = "gear", severity = "mild", aliases = { "coat", "good coat", "nice boots", "nice jacket", "sharp coat" } },
    { canonical = "cook", form = "phrase", kind = "skill", severity = "mild", aliases = { "best stew", "cook", "good cooking", "good meal", "great cook" } },
    { canonical = "fix", form = "phrase", kind = "skill", severity = "moderate", aliases = { "fix", "good hands", "good patch job", "good stitch work", "great mechanic", "handy" } },
    { canonical = "kind", form = "phrase", kind = "character", severity = "mild", aliases = { "decent folk", "generous", "good heart", "kind", "thoughtful" } },
    { canonical = "pack", form = "phrase", kind = "gear", severity = "mild", aliases = { "good rig", "good setup", "nice backpack", "pack", "solid pack" } },
    { canonical = "rifle", form = "phrase", kind = "gear", severity = "mild", aliases = { "good gun", "good rifle", "nice piece", "nice rifle", "rifle", "sweet rifle" } },
    { canonical = "sharp", form = "phrase", kind = "appearance", severity = "mild", aliases = { "cleaned up nice", "good look", "looking sharp", "nice haircut", "sharp" } },
    { canonical = "shot", form = "phrase", kind = "skill", severity = "moderate", aliases = { "deadeye", "good aim", "hell of a shot", "nice shot", "sharpshooter", "shot" } },
    { canonical = "steady", form = "phrase", kind = "character", severity = "moderate", aliases = { "cool head", "got grit", "nerves of steel", "reliable", "solid person", "stand-up", "steady" } },
}

LexiconRegistry.RegisterPack("compliment_features", "EN", ENTRIES, { owner = "PsychopatzCore" })

return true
