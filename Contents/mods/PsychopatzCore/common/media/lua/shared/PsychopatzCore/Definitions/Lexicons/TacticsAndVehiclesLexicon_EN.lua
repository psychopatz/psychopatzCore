local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"

LexiconRegistry.RegisterDomain("tactics_and_vehicles", { owner = "PsychopatzCore", whenKeys = { "tacticsConcept", "tacticsKind" }, forms = { "noun", "verb", "phrase" }, kinds = { "vehicle", "maneuver", "fire_control", "stealth", "cover", "maintenance" }, severities = { "mild", "moderate", "severe" } })

local ENTRIES = {
    { canonical = "ambulance", form = "noun", kind = "vehicle", severity = "mild", aliases = { "ambulance", "ems van", "fire truck", "police cruiser", "squad car" } },
    { canonical = "ambush", form = "phrase", kind = "maneuver", severity = "severe", aliases = { "ambush", "bushwhack", "lying in wait", "waylay" } },
    { canonical = "barricade", form = "verb", kind = "cover", severity = "moderate", aliases = { "barricade", "blockade", "board up", "fortify" } },
    { canonical = "car", form = "noun", kind = "vehicle", severity = "mild", aliases = { "automobile", "car", "coupe", "jalopy", "ride", "sedan", "station wagon", "wheels" } },
    { canonical = "chokepoint", form = "noun", kind = "maneuver", severity = "moderate", aliases = { "bottleneck", "choke point", "chokepoint", "funnel them", "narrow hall" } },
    { canonical = "clear_building", form = "phrase", kind = "maneuver", severity = "moderate", aliases = { "check corners", "check upstairs", "clear the building", "clear upstairs", "clear_building", "sweep the house" } },
    { canonical = "cover_me", form = "phrase", kind = "cover", severity = "moderate", aliases = { "cover me", "cover_me", "got my six", "overwatch", "watch my back", "watch my six" } },
    { canonical = "distract", form = "phrase", kind = "maneuver", severity = "moderate", aliases = { "create a distraction", "distract", "draw them off", "herd them", "kite them", "lure them" } },
    { canonical = "engine", form = "noun", kind = "maintenance", severity = "moderate", aliases = { "alternator", "car battery", "engine", "muffler", "radiator", "spark plugs" } },
    { canonical = "flank", form = "phrase", kind = "maneuver", severity = "moderate", aliases = { "circle around", "cut them off", "flank", "go around", "pinch them" } },
    { canonical = "generator", form = "noun", kind = "maintenance", severity = "moderate", aliases = { "backup power", "fuel the generator", "generator", "genny", "refuel the generator" } },
    { canonical = "hold_fire", form = "phrase", kind = "fire_control", severity = "severe", aliases = { "cease fire", "ceasefire", "hold fire", "hold your fire", "hold_fire", "lower your gun", "stand down" } },
    { canonical = "hotwire", form = "verb", kind = "maintenance", severity = "moderate", aliases = { "hot-wire", "hotwire", "ignition", "jump-start", "jumpstart" } },
    { canonical = "melee_only", form = "phrase", kind = "fire_control", severity = "moderate", aliases = { "blunt weapons", "melee only", "melee_only", "no guns", "save ammo" } },
    { canonical = "perimeter", form = "phrase", kind = "cover", severity = "moderate", aliases = { "guard the gate", "hold the perimeter", "keep watch", "perimeter", "watch the door", "watch the perimeter" } },
    { canonical = "push", form = "phrase", kind = "maneuver", severity = "moderate", aliases = { "breach", "clear the room", "move up", "push", "push up", "sweep" } },
    { canonical = "regroup", form = "phrase", kind = "maneuver", severity = "moderate", aliases = { "form up", "on me", "rally", "regroup", "tighten up" } },
    { canonical = "retreat", form = "phrase", kind = "maneuver", severity = "severe", aliases = { "back off", "bail out", "bug out", "disengage", "evacuate", "fall back", "pull back", "retreat", "withdraw" } },
    { canonical = "siphon", form = "verb", kind = "maintenance", severity = "moderate", aliases = { "fuel tank", "gas can", "jerry can", "siphon", "siphon gas" } },
    { canonical = "stealth", form = "phrase", kind = "stealth", severity = "moderate", aliases = { "creep", "crouch", "keep low", "keep quiet", "prowl", "quietly", "skulk", "sneak", "stay quiet", "stealth" } },
    { canonical = "tire", form = "phrase", kind = "maintenance", severity = "moderate", aliases = { "car jack", "flat tire", "lug wrench", "spare tire", "suspension", "tire" } },
    { canonical = "trailer", form = "noun", kind = "vehicle", severity = "mild", aliases = { "box truck", "flatbed", "step van", "tow truck", "trailer" } },
    { canonical = "truck", form = "noun", kind = "vehicle", severity = "mild", aliases = { "cruiser", "hauler", "lorry", "pickup", "rig", "truck", "van" } },
    { canonical = "trunk", form = "noun", kind = "vehicle", severity = "mild", aliases = { "back seat", "backseat", "glovebox", "tailgate", "trunk" } },
}

LexiconRegistry.RegisterPack("tactics_and_vehicles", "EN", ENTRIES, { owner = "PsychopatzCore" })

return true
