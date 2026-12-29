local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"

LexiconRegistry.RegisterDomain("tactics_and_vehicles", { owner = "PsychopatzCore", whenKeys = { "tacticsConcept", "tacticsKind" }, forms = { "noun", "verb", "phrase" }, kinds = { "vehicle", "maneuver", "fire_control", "stealth", "cover" }, severities = { "mild", "moderate", "severe" } })

local ENTRIES = {
    { canonical = "ambush", form = "phrase", kind = "maneuver", severity = "severe", aliases = { "ambush", "bushwhack", "lying in wait", "waylay" } },
    { canonical = "barricade", form = "verb", kind = "cover", severity = "moderate", aliases = { "barricade", "blockade", "board up", "fortify" } },
    { canonical = "car", form = "noun", kind = "vehicle", severity = "mild", aliases = { "automobile", "car", "coupe", "jalopy", "ride", "sedan", "station wagon", "wheels" } },
    { canonical = "cover_me", form = "phrase", kind = "cover", severity = "moderate", aliases = { "cover me", "cover_me", "got my six", "overwatch", "watch my back", "watch my six" } },
    { canonical = "flank", form = "phrase", kind = "maneuver", severity = "moderate", aliases = { "circle around", "cut them off", "flank", "go around", "pinch them" } },
    { canonical = "hold_fire", form = "phrase", kind = "fire_control", severity = "severe", aliases = { "cease fire", "ceasefire", "hold fire", "hold your fire", "hold_fire", "lower your gun", "stand down" } },
    { canonical = "push", form = "phrase", kind = "maneuver", severity = "moderate", aliases = { "breach", "clear the room", "move up", "push", "push up", "sweep" } },
    { canonical = "regroup", form = "phrase", kind = "maneuver", severity = "moderate", aliases = { "form up", "on me", "rally", "regroup", "tighten up" } },
    { canonical = "retreat", form = "phrase", kind = "maneuver", severity = "severe", aliases = { "back off", "bail out", "bug out", "disengage", "evacuate", "fall back", "pull back", "retreat", "withdraw" } },
    { canonical = "stealth", form = "phrase", kind = "stealth", severity = "moderate", aliases = { "creep", "crouch", "keep low", "keep quiet", "prowl", "quietly", "skulk", "sneak", "stay quiet", "stealth" } },
    { canonical = "truck", form = "noun", kind = "vehicle", severity = "mild", aliases = { "cruiser", "hauler", "lorry", "pickup", "rig", "truck", "van" } },
    { canonical = "trunk", form = "noun", kind = "vehicle", severity = "mild", aliases = { "back seat", "backseat", "glovebox", "tailgate", "trunk" } },
}

LexiconRegistry.RegisterPack("tactics_and_vehicles", "EN", ENTRIES, { owner = "PsychopatzCore" })

return true
